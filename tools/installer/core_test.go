package main

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

func makeZip(t *testing.T, files map[string]string) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), "a.zip")
	f, _ := os.Create(p)
	z := zip.NewWriter(f)
	for k, v := range files {
		w, err := z.Create(k)
		if err != nil {
			t.Fatal(err)
		}
		w.Write([]byte(v))
	}
	z.Close()
	f.Close()
	return p
}

func nop(int64, int64) {}

func tree(dir string) string {
	var s []string
	filepath.Walk(dir, func(p string, i os.FileInfo, _ error) error {
		if i != nil && !i.IsDir() && i.Name() != manifestName {
			r, _ := filepath.Rel(dir, p)
			b, _ := os.ReadFile(p)
			s = append(s, filepath.ToSlash(r)+"="+string(b))
		}
		return nil
	})
	return strings.Join(s, " ")
}

func TestNewer(t *testing.T) {
	for _, c := range []struct {
		a, b string
		w    bool
	}{{"0.10.0", "0.9.9", true}, {"0.3.0", "0.3.0", false}, {"0.3", "0.3.0", false}, {"0.3.1", "0.3", true}, {"0.2.9", "0.3.0", false}, {"1.0", "0.9.9", true}} {
		if newer(c.a, c.b) != c.w {
			t.Error(c)
		}
	}
}

func TestProxy(t *testing.T) {
	for in, want := range map[string]string{"127.0.0.1:7890": "http://127.0.0.1:7890", "http=a:1;https=b:2;socks=c:3": "http://b:2", "socks=c:3": "socks5://c:3", "socks=c:3;http=a:1": "http://a:1", "": ""} {
		got := ""
		if u := parseProxy(in); u != nil {
			got = u.String()
		}
		if got != want {
			t.Errorf("%q: %q != %q", in, got, want)
		}
	}
}

func TestInstallUpdateUninstall(t *testing.T) {
	ctx, dir := context.Background(), filepath.Join(t.TempDir(), "游戏 目录", "RedSand")
	a := makeZip(t, map[string]string{"RedSand/RedSand.exe": "v1", "RedSand/使用说明.txt": "读我", "RedSand/data/a.bin": "x"})
	if _, err := install(ctx, a, dir, "0.1.0", nop); err != nil {
		t.Fatal(err)
	}
	m := readManifest(dir)
	m.Firewall = true
	m.save(dir)
	os.WriteFile(filepath.Join(dir, "我的笔记.txt"), []byte("别删"), 0o644)
	b := makeZip(t, map[string]string{"RedSand/RedSand.exe": "v2", "RedSand/使用说明.txt": "新"})
	if _, err := install(ctx, b, dir, "0.2.0", nop); err != nil {
		t.Fatal(err)
	}
	if got := tree(dir); got != "RedSand.exe=v2 使用说明.txt=新 我的笔记.txt=别删" {
		t.Fatal(got)
	}
	if m = readManifest(dir); m.Version != "0.2.0" || !m.Firewall {
		t.Fatal(m)
	}
	if err := uninstall(dir); err != nil {
		t.Fatal(err)
	}
	if got := tree(dir); got != "我的笔记.txt=别删" {
		t.Fatal(got)
	}
	os.Remove(filepath.Join(dir, "我的笔记.txt"))
	if uninstall(dir) == nil {
		t.Fatal("没有清单也卸载了")
	}
	install(ctx, a, dir, "0.1.0", nop)
	if uninstall(dir) != nil {
		t.Fatal()
	}
	if _, err := os.Stat(dir); err == nil {
		t.Fatal("空目录没有删掉")
	}
}

func TestRollbackAndCancel(t *testing.T) {
	ctx, dir := context.Background(), t.TempDir()
	install(ctx, makeZip(t, map[string]string{"RedSand/RedSand.exe": "v1"}), dir, "1", nop)
	// blocked 是一个非空目录的 .old，改名会失败
	os.MkdirAll(filepath.Join(dir, "blocked.old", "x"), 0o755)
	os.WriteFile(filepath.Join(dir, "blocked"), []byte("旧"), 0o644)
	for i := 0; i < 5; i++ { // map 顺序随机，多跑几次覆盖先后两种情况
		if _, err := install(ctx, makeZip(t, map[string]string{"RedSand/RedSand.exe": "v2", "RedSand/blocked": "新"}), dir, "2", nop); err == nil {
			t.Fatal("应当失败")
		}
		if got := tree(dir); got != "RedSand.exe=v1 blocked=旧" || readManifest(dir).Version != "1" {
			t.Fatal(got)
		}
	}
	c, cancel := context.WithCancel(ctx)
	cancel()
	if _, err := install(c, makeZip(t, map[string]string{"RedSand/RedSand.exe": "v3"}), dir, "3", nop); !errors.Is(err, context.Canceled) {
		t.Fatal(err)
	}
	if got := tree(dir); got != "RedSand.exe=v1 blocked=旧" {
		t.Fatal(got)
	}
}

func TestBadZip(t *testing.T) {
	for _, n := range []string{"../evil", "RedSand/../../evil", "/abs", `RedSand/a\..\b`, "C:/x", "RedSand/install.json"} {
		dir := t.TempDir()
		if _, err := install(context.Background(), makeZip(t, map[string]string{"RedSand/RedSand.exe": "a", n: "b"}), dir, "1", nop); err == nil {
			t.Error("接受了", n)
		}
		if l, _ := os.ReadDir(dir); len(l) != 0 {
			t.Error("留下了文件", n)
		}
	}
	if _, err := install(context.Background(), makeZip(t, map[string]string{"RedSand/a": "a"}), t.TempDir(), "1", nop); err == nil {
		t.Error("没有主程序也装了")
	}
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, manifestName), []byte(`{"version":"1","files":["../keep"]}`), 0o644)
	keep := filepath.Join(filepath.Dir(dir), "keep")
	os.WriteFile(keep, nil, 0o644)
	uninstall(dir)
	if _, err := os.Stat(keep); err != nil {
		t.Error("清单里的越界路径被删了")
	}
}

func TestGameDir(t *testing.T) {
	d := t.TempDir()
	if gameDir(d) != filepath.Join(d, "RedSand") || gameDir(filepath.Join(d, "redsand")) != filepath.Join(d, "redsand") {
		t.Fatal()
	}
	(&Manifest{Version: "1"}).save(d)
	if gameDir(d) != d {
		t.Fatal()
	}
}

// 会断线、会限流、会发坏数据的服务器。
type flaky struct {
	data   []byte
	cut    int // 每次最多发这么多
	noR    bool
	reqs   int
	errs   int // 前几次直接 502
	stall  bool
	apiErr bool
	idx    []byte // 增量更新的索引
	sent   int    // 发布包一共发出去多少字节
}

func (s *flaky) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	sum := sha256.Sum256(s.data)
	sha := hex.EncodeToString(sum[:])
	host := "http://" + r.Host
	switch {
	case strings.HasPrefix(r.URL.Path, "/repos/"):
		if s.apiErr {
			w.WriteHeader(403)
			return
		}
		a := func(n, st string) string {
			return fmt.Sprintf(`{"name":%q,"size":%d,"state":%q,"digest":"sha256:%s","browser_download_url":"%s/f"}`, n, len(s.data), st, sha, host)
		}
		pkg := a("RedSand-0.3.0-windows.zip", "uploaded")
		if s.idx != nil {
			h := sha256.Sum256(s.idx)
			pkg += fmt.Sprintf(`,{"name":"RedSand-0.3.0-index.json.gz","size":%d,"state":"uploaded","digest":"sha256:%x","browser_download_url":"%s/idx"}`, len(s.idx), h, host)
		}
		fmt.Fprintf(w, `[{"tag_name":"v0.9.0","draft":true,"assets":[%s]},{"tag_name":"v0.8.0","assets":[%s]},{"tag_name":"v0.3.0","assets":[%s,%s]},{"tag_name":"v0.10.0","assets":[%s]}]`,
			a("RedSand-0.9.0-windows.zip", "uploaded"), a("RedSand-0.8.0-windows.zip", "starter"), a("RedSand-Setup.exe", "uploaded"), pkg, a("RedSand-Setup.exe", "uploaded"))
	case strings.HasSuffix(r.URL.Path, "/releases"):
		fmt.Fprint(w, `<a href="/x/releases/tag/v0.2.1"><a href="/x/releases/tag/v0.3.0">`)
	case strings.Contains(r.URL.Path, "/expanded_assets/v0.3.0"):
		if s.idx != nil {
			fmt.Fprintf(w, `<a href="/r/releases/download/v0.3.0/RedSand-0.3.0-index.json.gz">sha256:%x`, sha256.Sum256(s.idx))
		}
		fmt.Fprintf(w, `<a href="/r/releases/download/v0.3.0/RedSand-0.3.0-windows.zip">sha256:%s<a href="/r/releases/download/v0.3.0/RedSand-Setup.exe">sha256:%064d`, sha, 1)
	case r.URL.Path == "/idx" || strings.HasSuffix(r.URL.Path, "/RedSand-0.3.0-index.json.gz"):
		w.Write(s.idx)
	default:
		s.reqs++
		if s.reqs <= s.errs {
			w.WriteHeader(502)
			return
		}
		from, to := 0, len(s.data)
		if h := r.Header.Get("Range"); h != "" && !s.noR {
			ft := strings.Split(strings.TrimPrefix(h, "bytes="), "-")
			from, _ = strconv.Atoi(ft[0])
			if ft[1] != "" {
				to, _ = strconv.Atoi(ft[1])
				to++
			}
			w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", from, to-1, len(s.data)))
			w.WriteHeader(206)
		}
		b := s.data[from:to]
		s.sent += min(len(b), max(s.cut, 0)+len(b)*b2i(s.cut == 0))
		if s.cut > 0 && len(b) > s.cut {
			w.Write(b[:s.cut])
			w.(http.Flusher).Flush()
			if s.stall {
				<-r.Context().Done()
			}
			panic(http.ErrAbortHandler)
		}
		w.Write(b)
	}
}

func b2i(b bool) int {
	if b {
		return 1
	}
	return 0
}

func serve(t *testing.T, s *flaky) *Release {
	t.Helper()
	if s.data == nil {
		s.data = make([]byte, 3<<20)
		rand.New(rand.NewSource(1)).Read(s.data)
	}
	h := httptest.NewServer(s)
	t.Cleanup(h.Close)
	apiBase, webBase = h.URL, h.URL
	retryPause, stallTime = time.Millisecond, 300*time.Millisecond
	r, err := findLatest(context.Background(), http.DefaultClient)
	if err != nil {
		t.Fatal(err)
	}
	if r.Version != "0.3.0" || r.File != "RedSand-0.3.0-windows.zip" || r.Size != int64(len(s.data)) || len(r.SHA) != 64 {
		t.Fatalf("%+v", r)
	}
	s.reqs = 0
	return r
}

func check(t *testing.T, s *flaky, r *Release, dir string) {
	t.Helper()
	last := int64(0)
	p, err := download(context.Background(), http.DefaultClient, r, dir, func(d, _ int64) { last = d }, nil)
	if err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(p); !bytes.Equal(b, s.data) || last != r.Size {
		t.Fatal("内容不对")
	}
}

func TestDownload(t *testing.T) {
	for n, s := range map[string]*flaky{"正常": {}, "断线续传": {cut: 400 << 10}, "停住不动": {cut: 1 << 20, stall: true}, "开头报错": {errs: 5}, "接口限流": {apiErr: true}} {
		t.Run(n, func(t *testing.T) {
			r := serve(t, s)
			check(t, s, r, t.TempDir())
			if s.cut > 0 && s.reqs > len(s.data)/s.cut+1 {
				t.Error("没有接着下", s.reqs)
			}
		})
	}
	t.Run("上次的一半", func(t *testing.T) {
		s, dir := &flaky{}, t.TempDir()
		r := serve(t, s)
		os.WriteFile(filepath.Join(dir, r.File+"."+r.SHA[:16]+".part"), s.data[:1<<20], 0o644)
		check(t, s, r, dir)
	})
	t.Run("不支持续传", func(t *testing.T) {
		s, dir := &flaky{}, t.TempDir()
		r := serve(t, s)
		s.noR = true
		os.WriteFile(filepath.Join(dir, r.File+"."+r.SHA[:16]+".part"), s.data[:1<<20], 0o644)
		check(t, s, r, dir)
	})
	t.Run("上次的一半是坏的", func(t *testing.T) {
		s, dir := &flaky{}, t.TempDir()
		r := serve(t, s)
		os.WriteFile(filepath.Join(dir, r.File+"."+r.SHA[:16]+".part"), make([]byte, 1<<20), 0o644)
		check(t, s, r, dir)
	})
	t.Run("一直是坏的", func(t *testing.T) {
		s := &flaky{}
		r := serve(t, s)
		r.SHA = strings.Repeat("0", 64)
		if _, err := download(context.Background(), http.DefaultClient, r, t.TempDir(), nop, nil); !errors.Is(err, errBadFile) {
			t.Fatal(err)
		}
	})
	t.Run("一直连不上", func(t *testing.T) {
		s, flips := &flaky{errs: 999}, 0
		r := serve(t, s)
		if _, err := download(context.Background(), http.DefaultClient, r, t.TempDir(), nop, func() { flips++ }); err == nil || flips != maxFails-1 {
			t.Fatal(err, flips)
		}
	})
	t.Run("取消", func(t *testing.T) {
		s := &flaky{cut: 1 << 20, stall: true}
		r := serve(t, s)
		stallTime = time.Minute
		ctx, cancel := context.WithTimeout(context.Background(), 200*time.Millisecond)
		defer cancel()
		dir := t.TempDir()
		if _, err := download(ctx, http.DefaultClient, r, dir, nop, nil); err == nil {
			t.Fatal()
		}
		if l, _ := os.ReadDir(dir); len(l) != 1 {
			t.Fatal("没有保留下了一半的文件")
		}
	})
}

// 真实的 GitHub 发布页。REAL=1 go test -run Real
func TestReal(t *testing.T) {
	if os.Getenv("REAL") == "" {
		t.Skip()
	}
	apiBase, webBase = "https://api.github.com", "https://github.com"
	a, err := latestFromAPI(context.Background(), http.DefaultClient)
	if err != nil {
		t.Fatal(err)
	}
	b, err := latestFromWeb(context.Background(), http.DefaultClient)
	if err != nil {
		t.Fatal(err)
	}
	if *a != *b {
		t.Fatalf("接口与网页不一致\n%+v\n%+v", a, b)
	}
	t.Logf("%+v", a)
}
