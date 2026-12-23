// Package delta 把发布包切成按内容划分、可以单独取用的小块，更新时只下载本机没有的块。
//
// 发布包仍是普通 zip：每个文件的 deflate 数据由许多互不依赖的段首尾相接而成，
// 任何解压软件都能直接解开；索引记下每一段在 zip 里的位置，配合 HTTP Range 就能只取其中几段。
package delta

import (
	"archive/zip"
	"bytes"
	"compress/flate"
	"compress/gzip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"hash/crc32"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"sort"
)

// 块的大小范围。改动这些值或 gear 表会让新旧版本切得不一样，下一次更新等于全量下载。
const (
	minChunk = 32 << 10
	maxChunk = 512 << 10
	mask     = (1<<17 - 1) << 40 // 平均再过 128 KB 遇到一个切点
)

var gear = func() (t [256]uint64) {
	x := uint64(0x9E3779B97F4A7C15)
	for i := range t { // splitmix64
		x += 0x9E3779B97F4A7C15
		z := x
		z = (z ^ z>>30) * 0xBF58476D1CE4E5B9
		z = (z ^ z>>27) * 0x94D049BB133111EB
		t[i] = z ^ z>>31
	}
	return
}()

func cut(b []byte) int {
	if len(b) <= minChunk {
		return len(b)
	}
	n := min(len(b), maxChunk)
	h := uint64(0)
	for i := minChunk - 64; i < n; i++ {
		h = h<<1 + gear[b[i]]
		if i >= minChunk && h&mask == 0 {
			return i + 1
		}
	}
	return n
}

// Split 依次把 r 切成块交给 f；块只在 f 返回前有效。
func Split(ctx context.Context, r io.Reader, f func(off int64, b []byte) error) error {
	buf := make([]byte, 4<<20)
	have, off, eof := 0, int64(0), false
	for {
		for !eof && have < len(buf) {
			n, err := r.Read(buf[have:])
			have += n
			if err == io.EOF {
				eof = true
			} else if err != nil {
				return err
			}
		}
		p := 0
		for p < have && (eof || have-p >= maxChunk) {
			if err := ctx.Err(); err != nil {
				return err
			}
			n := cut(buf[p:have])
			if err := f(off, buf[p:p+n]); err != nil {
				return err
			}
			p += n
			off += int64(n)
		}
		have = copy(buf, buf[p:have])
		if eof && have == 0 {
			return nil
		}
	}
}

type Chunk struct {
	SHA  string `json:"h"`
	Size int64  `json:"n"` // 原始大小
	Off  int64  `json:"o"` // 在 zip 里的位置
	Comp int64  `json:"c"` // 在 zip 里的大小
}

type File struct {
	Path   string  `json:"path"` // 相对安装目录，用 /
	Size   int64   `json:"size"`
	SHA    string  `json:"sha256"`
	Chunks []Chunk `json:"chunks"`
}

type Index struct {
	Zip   string `json:"zip"` // 对应的发布包
	Size  int64  `json:"size"`
	Files []File `json:"files"`
}

func sum(b []byte) string {
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:])
}

// ---------- 打包 ----------

// Pack 把 dir 里的 names 打成 zip，放在最外层目录 top 之下，返回索引。
func Pack(out, dir, top string, names []string) (*Index, error) {
	w, err := os.Create(out)
	if err != nil {
		return nil, err
	}
	defer w.Close()
	z := zip.NewWriter(w)
	x := &Index{Zip: filepath.Base(out)}
	for _, n := range names {
		f, err := packFile(z, filepath.Join(dir, filepath.FromSlash(n)), top+"/"+n)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", n, err)
		}
		f.Path = n
		x.Files = append(x.Files, *f)
	}
	if err := z.Close(); err != nil {
		return nil, err
	}
	if err := w.Close(); err != nil {
		return nil, err
	}
	// 数据的起点要等写完才知道
	r, err := zip.OpenReader(out)
	if err != nil {
		return nil, err
	}
	defer r.Close()
	for i, f := range r.File {
		at, err := f.DataOffset()
		if err != nil {
			return nil, err
		}
		for j := range x.Files[i].Chunks {
			x.Files[i].Chunks[j].Off = at
			at += x.Files[i].Chunks[j].Comp
		}
	}
	s, err := os.Stat(out)
	if err != nil {
		return nil, err
	}
	x.Size = s.Size()
	return x, nil
}

func packFile(z *zip.Writer, path, name string) (*File, error) {
	in, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer in.Close()
	st, err := in.Stat()
	if err != nil {
		return nil, err
	}
	// 压缩好的数据先放临时文件：zip 的文件头要先写大小和 CRC
	tmp, err := os.CreateTemp(filepath.Dir(path), ".pack-*")
	if err != nil {
		return nil, err
	}
	defer os.Remove(tmp.Name())
	defer tmp.Close()
	type job struct {
		sha  string
		n    int
		data chan []byte
	}
	jobs := make(chan job, runtime.NumCPU()*2)
	werr := make(chan error, 1)
	f := &File{Size: st.Size()}
	comp := int64(0)
	go func() {
		var bad error
		for j := range jobs {
			b := <-j.data
			if bad == nil {
				_, bad = tmp.Write(b)
			}
			f.Chunks = append(f.Chunks, Chunk{SHA: j.sha, Size: int64(j.n), Comp: int64(len(b))})
			comp += int64(len(b))
		}
		werr <- bad
	}()
	crc, all, got := crc32.NewIEEE(), sha256.New(), int64(0)
	err = Split(context.Background(), in, func(_ int64, b []byte) error {
		crc.Write(b)
		all.Write(b)
		got += int64(len(b))
		j := job{sum(b), len(b), make(chan []byte, 1)}
		b = bytes.Clone(b)
		jobs <- j
		go func() { j.data <- deflate(b) }()
		return nil
	})
	close(jobs)
	if e := <-werr; err == nil {
		err = e
	}
	if err != nil {
		return nil, err
	}
	if got != st.Size() {
		return nil, errors.New("打包时文件变了")
	}
	end := []byte{1, 0, 0, 0xff, 0xff} // 空的结束段
	if _, err := tmp.Write(end); err != nil {
		return nil, err
	}
	if _, err := tmp.Seek(0, io.SeekStart); err != nil {
		return nil, err
	}
	h := &zip.FileHeader{Name: name, Method: zip.Deflate, Modified: st.ModTime(), CRC32: crc.Sum32(), CompressedSize64: uint64(comp) + uint64(len(end)), UncompressedSize64: uint64(got)}
	h.SetMode(0o644)
	h.Flags |= 0x800 // 文件名是 UTF-8。CreateRaw 不会自动标，不标的话 Windows 解压出来是乱码
	w, err := z.CreateRaw(h)
	if err != nil {
		return nil, err
	}
	f.SHA = hex.EncodeToString(all.Sum(nil))
	_, err = io.Copy(w, tmp)
	return f, err
}

// 每块用全新的压缩器，结尾按字节对齐但不写结束标记，因此能直接拼接，也能单独解开。
func deflate(b []byte) []byte {
	var o bytes.Buffer
	w, _ := flate.NewWriter(&o, 6)
	w.Write(b)
	w.Flush()
	return o.Bytes()
}

// Inflate 解开单独的一块并核对。
func Inflate(c Chunk, comp []byte) ([]byte, error) {
	b := make([]byte, c.Size)
	if _, err := io.ReadFull(flate.NewReader(bytes.NewReader(comp)), b); err != nil {
		return nil, err
	}
	if sum(b) != c.SHA {
		return nil, errors.New("数据块校验不对")
	}
	return b, nil
}

// ---------- 索引 ----------

func (x *Index) Encode() []byte {
	var o bytes.Buffer
	w, _ := gzip.NewWriterLevel(&o, 9)
	json.NewEncoder(w).Encode(x)
	w.Close()
	return o.Bytes()
}

// Decode 读索引，并检查各项数字前后一致。
func Decode(b []byte) (*Index, error) {
	g, err := gzip.NewReader(bytes.NewReader(b))
	if err != nil {
		return nil, err
	}
	x := &Index{}
	if err := json.NewDecoder(io.LimitReader(g, 64<<20)).Decode(x); err != nil {
		return nil, err
	}
	for _, f := range x.Files {
		n := int64(0)
		for _, c := range f.Chunks {
			if c.Size <= 0 || c.Size > maxChunk || c.Comp <= 0 || c.Comp > 2*maxChunk || c.Off < 0 || c.Off+c.Comp > x.Size || len(c.SHA) != 64 {
				return nil, errors.New("索引内容不正常")
			}
			n += c.Size
		}
		if n != f.Size || len(f.SHA) != 64 {
			return nil, errors.New("索引内容不正常")
		}
	}
	return x, nil
}

// ---------- 更新 ----------

type place struct {
	path string
	off  int64
}

// Range 是要下载的一段：zip 里的 [Off, Off+Len)。
type Range struct{ Off, Len int64 }

type Plan struct {
	x      *Index
	have   map[string]place
	Ranges []Range
	Down   int64 // 要下载多少
	Total  int64 // 装好后一共多大
}

// Scan 切开本机已有的文件，看看新版本里哪些块可以直接用；打不开的文件跳过。
func Scan(ctx context.Context, x *Index, paths []string, p func(done, total int64)) (*Plan, error) {
	want := map[string]bool{}
	pl := &Plan{x: x, have: map[string]place{}}
	for _, f := range x.Files {
		pl.Total += f.Size
		for _, c := range f.Chunks {
			want[c.SHA] = true
		}
	}
	total, done := int64(0), int64(0)
	for _, s := range paths {
		if i, err := os.Stat(s); err == nil && i.Mode().IsRegular() {
			total += i.Size()
		}
	}
	for _, s := range paths {
		f, err := os.Open(s)
		if err != nil {
			continue
		}
		Split(ctx, f, func(off int64, b []byte) error {
			if h := sum(b); want[h] {
				pl.have[h] = place{s, off}
			}
			done += int64(len(b))
			p(done, total)
			return nil
		})
		f.Close()
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
	}
	pl.ranges()
	return pl, nil
}

func (pl *Plan) ranges() {
	seen := map[string]bool{}
	var l []Range
	for _, f := range pl.x.Files {
		for _, c := range f.Chunks {
			if _, ok := pl.have[c.SHA]; !ok && !seen[c.SHA] {
				seen[c.SHA] = true
				l = append(l, Range{c.Off, c.Comp})
			}
		}
	}
	sort.Slice(l, func(i, j int) bool { return l[i].Off < l[j].Off })
	// 隔得近的并成一次请求；段数太多就把“近”放宽
	for gap := int64(64 << 10); ; gap *= 2 {
		pl.Ranges, pl.Down = nil, 0
		for _, r := range l {
			if n := len(pl.Ranges); n > 0 && r.Off-pl.Ranges[n-1].Off-pl.Ranges[n-1].Len <= gap {
				pl.Ranges[n-1].Len = r.Off + r.Len - pl.Ranges[n-1].Off
			} else {
				pl.Ranges = append(pl.Ranges, r)
			}
		}
		if len(pl.Ranges) <= 48 {
			break
		}
	}
	for _, r := range pl.Ranges {
		pl.Down += r.Len
	}
}

// Names 是新版本的全部文件。
func (pl *Plan) Names() (l []string) {
	for _, f := range pl.x.Files {
		l = append(l, f.Path)
	}
	return
}

// ID 标识要下载的内容，用来判断上次下了一半的文件能不能接着用。
func (pl *Plan) ID() string {
	return sum([]byte(fmt.Sprint(pl.x.Zip, pl.x.Size, pl.x.Files[0].SHA, pl.Ranges)))[:16]
}

// Build 用本机的块和下载来的数据（各 Range 首尾相接）在 out 里拼出全部新文件，逐块、逐文件核对。
func (pl *Plan) Build(ctx context.Context, down, out string, p func(done, total int64)) error {
	src := map[string]*os.File{}
	defer func() {
		for _, f := range src {
			f.Close()
		}
	}()
	read := func(path string, off int64, n int64) ([]byte, error) {
		f := src[path]
		if f == nil {
			var err error
			if f, err = os.Open(path); err != nil {
				return nil, err
			}
			src[path] = f
		}
		b := make([]byte, n)
		_, err := f.ReadAt(b, off)
		return b, err
	}
	// 数据块在 zip 里的位置 -> 在下载文件里的位置
	base := make([]int64, len(pl.Ranges))
	for i := 1; i < len(base); i++ {
		base[i] = base[i-1] + pl.Ranges[i-1].Len
	}
	first := map[string]Chunk{} // 重复的块只下载了第一处
	done := int64(0)
	chunk := func(c Chunk) ([]byte, error) {
		if h, ok := pl.have[c.SHA]; ok {
			b, err := read(h.path, h.off, c.Size)
			if err == nil && sum(b) != c.SHA {
				err = errors.New("本机文件在更新时变了")
			}
			return b, err
		}
		if d, ok := first[c.SHA]; ok {
			c = d
		} else {
			first[c.SHA] = c
		}
		i := sort.Search(len(pl.Ranges), func(i int) bool { return pl.Ranges[i].Off > c.Off }) - 1
		if i < 0 {
			return nil, errors.New("缺少数据块")
		}
		b, err := read(down, base[i]+c.Off-pl.Ranges[i].Off, c.Comp)
		if err != nil {
			return nil, err
		}
		return Inflate(c, b)
	}
	one := func(f File) error {
		to := filepath.Join(out, filepath.FromSlash(f.Path))
		if err := os.MkdirAll(filepath.Dir(to), 0o755); err != nil {
			return err
		}
		w, err := os.OpenFile(to, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o755)
		if err != nil {
			return err
		}
		defer w.Close()
		all := sha256.New()
		for _, c := range f.Chunks {
			if err := ctx.Err(); err != nil {
				return err
			}
			b, err := chunk(c)
			if err != nil {
				return err
			}
			all.Write(b)
			if _, err := w.Write(b); err != nil {
				return err
			}
			done += int64(len(b))
			p(done, pl.Total)
		}
		if hex.EncodeToString(all.Sum(nil)) != f.SHA {
			return errors.New("拼好的文件校验不对：" + f.Path)
		}
		return w.Close()
	}
	for _, f := range pl.x.Files {
		if err := one(f); err != nil {
			return err
		}
	}
	return nil
}
