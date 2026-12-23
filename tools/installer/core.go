// 赤砂行动安装程序：与界面无关的部分（查版本、下载、校验、解压、替换、卸载）。
package main

import (
	"archive/zip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"hash"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"redsand/installer/delta"
)

const (
	repo         = "zjujhl/red-sand"
	gameExe      = "RedSand.exe"
	manifestName = "install.json"
	setupName    = "更新或卸载.exe" // 发布包里带着的安装程序，用来更新和卸载
)

// 测试版用 -ldflags "-X main.apiBase=… -X main.webBase=…" 指向本地服务器。
var (
	apiBase = "https://api.github.com"
	webBase = "https://github.com"
)

var assetRe = regexp.MustCompile(`^RedSand-[0-9.]+-windows\.zip$`)

type Release struct {
	Version string // 不带 v
	File    string
	URL     string
	Size    int64
	SHA     string // 小写十六进制；查不到时为空
	Index   Asset  // 增量更新用的索引；没有时 URL 为空
}

type Asset struct {
	URL string
	SHA string
}

// 索引与发布包放在一起，名字对应。
func indexName(zip string) string { return strings.TrimSuffix(zip, "-windows.zip") + "-index.json.gz" }

type Progress func(done, total int64)

type httpError struct{ code int }

func (e httpError) Error() string { return fmt.Sprintf("服务器返回 %d", e.code) }

// ---------- 查找最新版 ----------

func get(ctx context.Context, c *http.Client, u string) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, "GET", u, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", "RedSand-Setup")
	r, err := c.Do(req)
	if err != nil {
		return "", err
	}
	defer r.Body.Close()
	if r.StatusCode != 200 {
		return "", httpError{r.StatusCode}
	}
	b, err := io.ReadAll(io.LimitReader(r.Body, 8<<20))
	return string(b), err
}

// 版本号比较：逐段按数字比。
func newer(a, b string) bool {
	x, y := strings.Split(a, "."), strings.Split(b, ".")
	for i := 0; i < max(len(x), len(y)); i++ {
		var m, n int
		if i < len(x) {
			m, _ = strconv.Atoi(x[i])
		}
		if i < len(y) {
			n, _ = strconv.Atoi(y[i])
		}
		if m != n {
			return m > n
		}
	}
	return false
}

// 先问 GitHub 接口；接口连不上或限流时改读网页。
func findLatest(ctx context.Context, c *http.Client) (*Release, error) {
	r, err := latestFromAPI(ctx, c)
	if err == nil {
		return r, nil
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	if r, err2 := latestFromWeb(ctx, c); err2 == nil {
		return r, nil
	}
	return nil, err
}

// 游戏目前都以“预发布”发布，/releases/latest 查不到，所以读完整列表。
func latestFromAPI(ctx context.Context, c *http.Client) (*Release, error) {
	s, err := get(ctx, c, apiBase+"/repos/"+repo+"/releases?per_page=30")
	if err != nil {
		return nil, err
	}
	var list []struct {
		Tag    string `json:"tag_name"`
		Draft  bool   `json:"draft"`
		Assets []struct {
			Name   string `json:"name"`
			Size   int64  `json:"size"`
			State  string `json:"state"`
			Digest string `json:"digest"`
			URL    string `json:"browser_download_url"`
		} `json:"assets"`
	}
	if err := json.Unmarshal([]byte(s), &list); err != nil {
		return nil, err
	}
	var best *Release
	for _, r := range list {
		v := strings.TrimPrefix(r.Tag, "v")
		if r.Draft || best != nil && !newer(v, best.Version) {
			continue
		}
		for _, a := range r.Assets {
			if a.State == "uploaded" && assetRe.MatchString(a.Name) {
				best = &Release{Version: v, File: a.Name, URL: a.URL, Size: a.Size, SHA: digest(a.Digest)}
			}
		}
		if best == nil || best.Version != v {
			continue
		}
		for _, a := range r.Assets {
			if a.State == "uploaded" && a.Name == indexName(best.File) {
				best.Index = Asset{a.URL, digest(a.Digest)}
			}
		}
	}
	if best == nil {
		return nil, errors.New("发布页上没有可下载的游戏包")
	}
	return best, nil
}

func digest(s string) string {
	s = strings.ToLower(strings.TrimPrefix(s, "sha256:"))
	if len(s) != 64 {
		return ""
	}
	return s
}

var (
	tagRe = regexp.MustCompile(`/releases/tag/v([0-9.]+)`)
	shaRe = regexp.MustCompile(`sha256:([0-9a-f]{64})`)
)

func latestFromWeb(ctx context.Context, c *http.Client) (*Release, error) {
	page := webBase + "/" + repo + "/releases"
	s, err := get(ctx, c, page)
	if err != nil {
		return nil, err
	}
	v := ""
	for _, m := range tagRe.FindAllStringSubmatch(s, -1) {
		if v == "" || newer(m[1], v) {
			v = m[1]
		}
	}
	if v == "" {
		return nil, errors.New("发布页上没有版本")
	}
	r := &Release{Version: v, File: "RedSand-" + v + "-windows.zip"}
	r.URL = page + "/download/v" + v + "/" + r.File
	// 附件列表里每个文件后面跟着它自己的校验值
	if s, err = get(ctx, c, page+"/expanded_assets/v"+v); err != nil {
		return nil, err
	}
	sha := func(file string) (string, bool) {
		_, after, ok := strings.Cut(s, "/download/v"+v+"/"+file+`"`)
		if i := strings.Index(after, "/releases/download/"); i >= 0 {
			after = after[:i]
		}
		if m := shaRe.FindStringSubmatch(after); m != nil {
			return m[1], ok
		}
		return "", ok
	}
	ok := false
	if r.SHA, ok = sha(r.File); !ok {
		return nil, errors.New("发布页上没有可下载的游戏包")
	}
	if h, ok := sha(indexName(r.File)); ok {
		r.Index = Asset{page + "/download/v" + v + "/" + indexName(r.File), h}
	}
	req, _ := http.NewRequestWithContext(ctx, "GET", r.URL, nil)
	req.Header.Set("Range", "bytes=0-0")
	req.Header.Set("User-Agent", "RedSand-Setup")
	q, err := c.Do(req)
	if err != nil {
		return nil, err
	}
	q.Body.Close()
	_, n, _ := strings.Cut(q.Header.Get("Content-Range"), "/")
	if r.Size, _ = strconv.ParseInt(n, 10, 64); q.StatusCode != 206 || r.Size <= 0 {
		return nil, httpError{q.StatusCode}
	}
	return r, nil
}

// ---------- 下载 ----------

var (
	stallTime  = 25 * time.Second // 这么久收不到数据就重连
	retryPause = time.Second
	maxFails   = 8 // 连续这么多次一点数据都没收到才放弃
)

var (
	errBadFile = errors.New("下载的文件与发布页的校验值不一致")
	errNoRange = errors.New("服务器不支持只取一部分")
)

// 下载到 dir，返回完整且通过校验的文件。中断后保留 .part，下次接着下。
// onFail 在每次断线后调用，用来切换代理或直连。
func download(ctx context.Context, c *http.Client, r *Release, dir string, p Progress, onFail func()) (string, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	id := r.SHA
	if id == "" {
		id = fmt.Sprintf("%016d", r.Size)
	}
	part := filepath.Join(dir, r.File+"."+id[:16]+".part")
	for bad := 1; ; bad++ {
		if err := retrying(ctx, maxFails, onFail, func() (int64, error) { return fetch(ctx, c, r, part, p) }); err != nil {
			return "", err
		}
		err := verify(ctx, part, r, nil)
		if err == nil {
			return part, nil
		}
		if !errors.Is(err, errBadFile) {
			return "", err
		}
		os.Remove(part)
		if bad == 2 {
			return "", err
		}
	}
}

// 反复调用 step 直到成功；连续 limit 次一点数据都没收到才放弃。
func retrying(ctx context.Context, limit int, onFail func(), step func() (int64, error)) error {
	fails := 0
	for {
		n, err := step()
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if err == nil || errors.Is(err, errNoRange) {
			return err
		}
		var pe *os.PathError
		if errors.As(err, &pe) { // 磁盘写不进去，重试没有意义
			return err
		}
		if n > 0 {
			fails = 0
		}
		if fails++; fails >= limit {
			return err
		}
		if onFail != nil {
			onFail()
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(min(time.Duration(fails)*retryPause, 6*retryPause)):
		}
	}
}

// 从 .part 的末尾接着下，返回这次收到的字节数。
func fetch(ctx context.Context, c *http.Client, r *Release, part string, p Progress) (int64, error) {
	f, err := os.OpenFile(part, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	have, err := f.Seek(0, io.SeekEnd)
	if err != nil {
		return 0, err
	}
	if have > r.Size {
		have = 0
	}
	if have == r.Size {
		p(have, r.Size)
		return 0, nil
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	stall := time.AfterFunc(stallTime, cancel)
	defer stall.Stop()
	req, err := http.NewRequestWithContext(ctx, "GET", r.URL, nil)
	if err != nil {
		return 0, err
	}
	req.Header.Set("User-Agent", "RedSand-Setup")
	if have > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", have))
	}
	q, err := c.Do(req)
	if err != nil {
		return 0, err
	}
	defer q.Body.Close()
	switch {
	case q.StatusCode == 206 && strings.HasPrefix(q.Header.Get("Content-Range"), fmt.Sprintf("bytes %d-", have)):
	case q.StatusCode == 200:
		have = 0 // 服务器不支持续传，从头来
	default:
		return 0, httpError{q.StatusCode}
	}
	if err := f.Truncate(have); err != nil {
		return 0, err
	}
	if _, err := f.Seek(have, io.SeekStart); err != nil {
		return 0, err
	}
	got, buf := int64(0), make([]byte, 256<<10)
	for {
		n, err := q.Body.Read(buf)
		if n > 0 {
			stall.Reset(stallTime)
			if have+got+int64(n) > r.Size {
				f.Truncate(0)
				return got, errors.New("服务器发来的数据比预期多")
			}
			if _, err := f.Write(buf[:n]); err != nil {
				return got, err
			}
			got += int64(n)
			p(have+got, r.Size)
		}
		if err == io.EOF {
			if have+got != r.Size {
				return got, io.ErrUnexpectedEOF
			}
			return got, nil
		}
		if err != nil {
			return got, err
		}
	}
}

// ---------- 增量更新 ----------

var errNotWorth = errors.New("变化太多，不如整个下载")

// 读索引，再切开已经装好的文件，算出要下载哪些部分。
func plan(ctx context.Context, c *http.Client, r *Release, dir string, p Progress, onFail func()) (*delta.Plan, error) {
	if r.Index.URL == "" || r.Index.SHA == "" {
		return nil, errors.New("这个版本没有索引")
	}
	s := ""
	err := retrying(ctx, 3, onFail, func() (n int64, err error) {
		s, err = get(ctx, c, r.Index.URL)
		return
	})
	if err != nil {
		return nil, err
	}
	if h := sha256.Sum256([]byte(s)); hex.EncodeToString(h[:]) != r.Index.SHA {
		return nil, errBadFile
	}
	x, err := delta.Decode([]byte(s))
	if err != nil {
		return nil, err
	}
	if x.Zip != r.File || x.Size != r.Size {
		return nil, errors.New("索引与发布包对不上")
	}
	// 新版本里的文件名加上安装记录里的
	names, seen := []string{}, map[string]bool{}
	exe := false
	add := func(f string) error {
		if !safeRel(f) {
			return fmt.Errorf("索引里有不正常的文件：%q", f)
		}
		if k := strings.ToLower(f); !seen[k] {
			seen[k] = true
			names = append(names, filepath.Join(dir, filepath.FromSlash(f)))
		}
		return nil
	}
	for _, f := range x.Files {
		if err := add(f.Path); err != nil {
			return nil, err
		}
		exe = exe || f.Path == gameExe
	}
	if !exe {
		return nil, errors.New("索引里没有 " + gameExe)
	}
	if m := readManifest(dir); m != nil {
		for _, f := range m.Files {
			add(f)
		}
	}
	pl, err := delta.Scan(ctx, x, names, p)
	if err != nil {
		return nil, err
	}
	if pl.Down > r.Size*7/10 {
		return nil, errNotWorth
	}
	return pl, nil
}

// 下载计划里的各段，首尾相接存成一个文件；中断后下次接着下。内容在拼装时逐块核对。
func downloadParts(ctx context.Context, c *http.Client, r *Release, pl *delta.Plan, dir string, p Progress, onFail func()) (string, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	part := filepath.Join(dir, r.File+"."+pl.ID()+".part")
	return part, retrying(ctx, maxFails/2, onFail, func() (int64, error) { return fetchParts(ctx, c, r, pl, part, p) })
}

func fetchParts(ctx context.Context, c *http.Client, r *Release, pl *delta.Plan, part string, p Progress) (int64, error) {
	f, err := os.OpenFile(part, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	have, err := f.Seek(0, io.SeekEnd)
	if err != nil {
		return 0, err
	}
	if have > pl.Down {
		if have, err = 0, f.Truncate(0); err != nil {
			return 0, err
		}
		f.Seek(0, io.SeekStart)
	}
	p(have, pl.Down)
	got, base := int64(0), int64(0)
	for _, g := range pl.Ranges {
		if skip := have + got - base; skip < g.Len {
			n, err := fetchRange(ctx, c, r, g.Off+skip, g.Len-skip, f, func(n int64) { p(have+got+n, pl.Down) })
			if got += n; err != nil {
				return got, err
			}
		}
		base += g.Len
	}
	return got, nil
}

func fetchRange(ctx context.Context, c *http.Client, r *Release, off, size int64, w io.Writer, p func(int64)) (int64, error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	stall := time.AfterFunc(stallTime, cancel)
	defer stall.Stop()
	req, err := http.NewRequestWithContext(ctx, "GET", r.URL, nil)
	if err != nil {
		return 0, err
	}
	req.Header.Set("User-Agent", "RedSand-Setup")
	want := fmt.Sprintf("bytes %d-%d/%d", off, off+size-1, r.Size)
	req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", off, off+size-1))
	q, err := c.Do(req)
	if err != nil {
		return 0, err
	}
	defer q.Body.Close()
	if q.StatusCode == 200 || q.StatusCode == 206 && q.Header.Get("Content-Range") != want {
		return 0, errNoRange
	}
	if q.StatusCode != 206 {
		return 0, httpError{q.StatusCode}
	}
	n, err := copyCtx(ctx, w, io.LimitReader(q.Body, size), func(n int64) {
		stall.Reset(stallTime)
		p(n)
	})
	if err == nil && n != size {
		err = io.ErrUnexpectedEOF
	}
	return n, err
}

// 用本机已有的部分和下载来的部分拼出新版本，再换上。
func installParts(ctx context.Context, pl *delta.Plan, part, dir, version string, p Progress) (*Manifest, error) {
	return replace(dir, version, func(stage string) ([]string, error) {
		return pl.Names(), pl.Build(ctx, part, stage, p)
	})
}

func verify(ctx context.Context, path string, r *Release, p Progress) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	var h hash.Hash = sha256.New()
	n, err := copyCtx(ctx, h, f, func(d int64) {
		if p != nil {
			p(d, r.Size)
		}
	})
	if err != nil {
		return err
	}
	if n != r.Size || r.SHA != "" && hex.EncodeToString(h.Sum(nil)) != r.SHA {
		return errBadFile
	}
	return nil
}

func copyCtx(ctx context.Context, w io.Writer, r io.Reader, p func(int64)) (int64, error) {
	buf, n := make([]byte, 1<<20), int64(0)
	for {
		if err := ctx.Err(); err != nil {
			return n, err
		}
		k, err := r.Read(buf)
		if k > 0 {
			if _, err := w.Write(buf[:k]); err != nil {
				return n, err
			}
			n += int64(k)
			p(n)
		}
		if err == io.EOF {
			return n, nil
		}
		if err != nil {
			return n, err
		}
	}
}

// ---------- 安装 ----------

type Manifest struct {
	Version  string   `json:"version"`
	Files    []string `json:"files"` // 相对路径，用 /
	Firewall bool     `json:"firewall"`
}

func readManifest(dir string) *Manifest {
	b, err := os.ReadFile(filepath.Join(dir, manifestName))
	if err != nil {
		return nil
	}
	m := &Manifest{}
	if json.Unmarshal(b, m) != nil || m.Version == "" {
		return nil
	}
	return m
}

func (m *Manifest) save(dir string) error {
	b, _ := json.MarshalIndent(m, "", "  ")
	tmp := filepath.Join(dir, manifestName+".tmp")
	if err := os.WriteFile(tmp, b, 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, filepath.Join(dir, manifestName))
}

// 只接受留在目标目录里的普通相对路径。
func safeRel(s string) bool {
	return s != "" && !strings.ContainsAny(s, `\:`) && filepath.IsLocal(filepath.FromSlash(s)) && s != "." && !strings.EqualFold(s, manifestName)
}

type zipEntry struct {
	f   *zip.File
	rel string
}

// 去掉压缩包里最外层的 RedSand/ 目录。
func entries(z *zip.Reader) (list []zipEntry, total int64, err error) {
	exe := false
	for _, f := range z.File {
		if strings.HasSuffix(f.Name, "/") {
			continue
		}
		rel := strings.TrimPrefix(f.Name, "RedSand/")
		if !safeRel(rel) || !f.Mode().IsRegular() {
			return nil, 0, fmt.Errorf("压缩包里有不正常的文件：%q", f.Name)
		}
		exe = exe || rel == gameExe
		total += int64(f.UncompressedSize64)
		list = append(list, zipEntry{f, rel})
	}
	if !exe {
		return nil, 0, errors.New("压缩包里没有 " + gameExe)
	}
	return
}

func unpackedSize(path string) (int64, error) {
	z, err := zip.OpenReader(path)
	if err != nil {
		return 0, err
	}
	defer z.Close()
	_, n, err := entries(&z.Reader)
	return n, err
}

// 先在 .new 里准备好全部文件，再逐个改名换上；中途失败就换回原来的文件。
func install(ctx context.Context, zipPath, dir, version string, p Progress) (*Manifest, error) {
	z, err := zip.OpenReader(zipPath)
	if err != nil {
		return nil, err
	}
	defer z.Close()
	list, total, err := entries(&z.Reader)
	if err != nil {
		return nil, err
	}
	return replace(dir, version, func(stage string) (files []string, err error) {
		done := int64(0)
		for _, e := range list {
			to := filepath.Join(stage, filepath.FromSlash(e.rel))
			if err := os.MkdirAll(filepath.Dir(to), 0o755); err != nil {
				return nil, err
			}
			if err := extract(ctx, e.f, to, func(n int64) { p(done+n, total) }); err != nil {
				return nil, err
			}
			done += int64(e.f.UncompressedSize64)
			files = append(files, e.rel)
		}
		return
	})
}

func replace(dir, version string, fill func(stage string) ([]string, error)) (*Manifest, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	stage := filepath.Join(dir, ".new")
	if err := os.RemoveAll(stage); err != nil { // 上次中断留下的
		return nil, err
	}
	defer os.RemoveAll(stage)
	files, err := fill(stage)
	if err != nil {
		return nil, err
	}
	m := &Manifest{Version: version}
	for _, f := range files { // 更新程序可能正开着，卸载时单独处理，不记进清单
		if f != setupName {
			m.Files = append(m.Files, f)
		}
	}
	old := readManifest(dir)
	if err := swap(stage, dir, files); err != nil {
		return nil, err
	}
	if old != nil {
		m.Firewall = old.Firewall
		keep := map[string]bool{}
		for _, f := range files {
			keep[strings.ToLower(f)] = true
		}
		for _, f := range old.Files { // 新版本不再需要的文件
			if safeRel(f) && !keep[strings.ToLower(f)] {
				removeFile(dir, f)
			}
		}
	}
	return m, m.save(dir)
}

func extract(ctx context.Context, f *zip.File, to string, p func(int64)) error {
	r, err := f.Open()
	if err != nil {
		return err
	}
	defer r.Close()
	w, err := os.OpenFile(to, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o755)
	if err != nil {
		return err
	}
	if _, err = copyCtx(ctx, w, r, p); err != nil { // 读到末尾时 zip 会核对 CRC
		w.Close()
		return err
	}
	return w.Close()
}

func swap(stage, dir string, files []string) (err error) {
	type step struct{ to, bak string }
	var done []step
	defer func() {
		for i := len(done) - 1; i >= 0; i-- {
			s := done[i]
			if err == nil {
				if s.bak != "" {
					os.Remove(s.bak)
				}
				continue
			}
			os.Remove(s.to)
			if s.bak != "" {
				os.Rename(s.bak, s.to)
			}
		}
	}()
	for _, f := range files {
		to := filepath.Join(dir, filepath.FromSlash(f))
		if err = os.MkdirAll(filepath.Dir(to), 0o755); err != nil {
			return
		}
		s := step{to: to}
		if _, e := os.Lstat(to); e == nil {
			s.bak = to + ".old"
			os.Remove(s.bak)
			if err = os.Rename(to, s.bak); err != nil {
				return
			}
		}
		done = append(done, s)
		if err = os.Rename(filepath.Join(stage, filepath.FromSlash(f)), to); err != nil {
			return
		}
	}
	return
}

// 删除一个文件，并顺手删掉因此变空的子目录。
func removeFile(dir, rel string) error {
	p := filepath.Join(dir, filepath.FromSlash(rel))
	err := os.Remove(p)
	if errors.Is(err, os.ErrNotExist) {
		err = nil
	}
	for d := filepath.Dir(p); len(d) > len(dir); d = filepath.Dir(d) {
		if os.Remove(d) != nil {
			break
		}
	}
	return err
}

// 只删清单里记着的文件；目录里还有别的东西就留下目录。
func uninstall(dir string) error {
	m := readManifest(dir)
	if m == nil {
		return errors.New("这个文件夹里没有安装记录")
	}
	var first error
	for _, f := range m.Files {
		if safeRel(f) {
			if err := removeFile(dir, f); err != nil && first == nil {
				first = err
			}
		}
	}
	if first != nil {
		return first // 保留清单，可以再试一次
	}
	if err := os.Remove(filepath.Join(dir, manifestName)); err != nil {
		return err
	}
	os.Remove(dir)
	return nil
}

// 用户选的是普通文件夹时，在里面单独建一个 RedSand，避免和别的文件混在一起。
func gameDir(picked string) string {
	picked = filepath.Clean(picked)
	if strings.EqualFold(filepath.Base(picked), "RedSand") || readManifest(picked) != nil {
		return picked
	}
	return filepath.Join(picked, "RedSand")
}

// ---------- 代理 ----------

// 解析 Windows 系统代理设置："host:port" 或 "http=a:1;https=b:2;socks=c:3"。
func parseProxy(s string) *url.URL {
	scheme, addr := "http", strings.TrimSpace(s)
	if strings.Contains(s, "=") {
		addr = ""
		for _, kv := range strings.Split(s, ";") {
			k, v, _ := strings.Cut(strings.TrimSpace(kv), "=")
			switch strings.ToLower(k) {
			case "https":
				scheme, addr = "http", v
			case "http":
				if addr == "" || scheme == "socks5" {
					scheme, addr = "http", v
				}
			case "socks":
				if addr == "" {
					scheme, addr = "socks5", v
				}
			}
		}
	}
	if addr == "" {
		return nil
	}
	if !strings.Contains(addr, "://") {
		addr = scheme + "://" + addr
	}
	u, err := url.Parse(addr)
	if err != nil || u.Host == "" {
		return nil
	}
	return u
}

func mb(n int64) string {
	if n < 10<<20 {
		return fmt.Sprintf("%.1f MB", float64(n)/(1<<20))
	}
	return fmt.Sprintf("%d MB", (n+(1<<19))>>20)
}
