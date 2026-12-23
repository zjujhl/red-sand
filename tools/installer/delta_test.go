package main

import (
	"archive/zip"
	"bytes"
	"context"
	"errors"
	"io"
	"math/rand"
	"net/http"
	"os"
	"path/filepath"
	"testing"

	"redsand/installer/delta"
)

func noise(seed int64, n int) []byte {
	b := make([]byte, n)
	rand.New(rand.NewSource(seed)).Read(b)
	return b
}

// 一个 12 MB 的“旧版本”，和中间插入、改动、删除过的“新版本”。
func versions() (old, new []byte) {
	old = noise(7, 12<<20)
	new = bytes.Join([][]byte{old[:3<<20], noise(8, 100<<10), old[3<<20 : 6<<20], noise(9, 50<<10), old[6<<20+70000 : 11<<20], bytes.Repeat([]byte("重复 "), 200000)}, nil)
	return
}

func put(t *testing.T, dir string, files map[string][]byte) {
	t.Helper()
	for n, b := range files {
		p := filepath.Join(dir, n)
		os.MkdirAll(filepath.Dir(p), 0o755)
		if err := os.WriteFile(p, b, 0o644); err != nil {
			t.Fatal(err)
		}
	}
}

// 服务器上放好新版本，本机装好旧版本。
func setup(t *testing.T, s *flaky) (r *Release, dir string, want map[string][]byte) {
	t.Helper()
	old, now := versions()
	want = map[string][]byte{gameExe: now, "使用说明.txt": []byte("新"), setupName: noise(3, 300<<10), "空.txt": {}}
	src := t.TempDir()
	put(t, src, want)
	out := filepath.Join(t.TempDir(), "RedSand-0.3.0-windows.zip")
	x, err := delta.Pack(out, src, "RedSand", []string{gameExe, "使用说明.txt", setupName, "空.txt"})
	if err != nil {
		t.Fatal(err)
	}
	if l, _ := os.ReadDir(src); len(l) != 4 {
		t.Fatal("打包留下了临时文件")
	}
	s.data, _ = os.ReadFile(out)
	s.idx = x.Encode()
	r = serve(t, s)
	dir = filepath.Join(t.TempDir(), "RedSand")
	put(t, dir, map[string][]byte{gameExe: old, "使用说明.txt": []byte("旧"), "多余.txt": []byte("x"), "我的.txt": []byte("别动"), setupName: noise(4, 300<<10)})
	(&Manifest{Version: "0.2.0", Files: []string{gameExe, "使用说明.txt", "多余.txt"}, Firewall: true}).save(dir)
	return
}

func same(t *testing.T, dir string, want map[string][]byte) {
	t.Helper()
	for n, b := range want {
		if g, err := os.ReadFile(filepath.Join(dir, n)); err != nil || !bytes.Equal(g, b) {
			t.Error("内容不对", n, err)
		}
	}
}

func TestPackIsPlainZip(t *testing.T) {
	s := &flaky{}
	r, _, want := setup(t, s)
	z, err := zip.NewReader(bytes.NewReader(s.data), int64(len(s.data)))
	if err != nil {
		t.Fatal(err)
	}
	for _, f := range z.File {
		if f.Flags&0x800 == 0 {
			t.Error("文件名没有标成 UTF-8，在 Windows 里解压会乱码", f.Name)
		}
		o, _ := f.Open()
		b, err := io.ReadAll(o) // 读到末尾会核对 CRC
		if err != nil || !bytes.Equal(b, want[f.Name[len("RedSand/"):]]) {
			t.Error(f.Name, err)
		}
	}
	// 老的整包安装流程照样能用
	p := filepath.Join(t.TempDir(), "a.zip")
	os.WriteFile(p, s.data, 0o644)
	dir := t.TempDir()
	m, err := install(context.Background(), p, dir, r.Version, nop)
	if err != nil {
		t.Fatal(err)
	}
	same(t, dir, want)
	for _, f := range m.Files {
		if f == setupName {
			t.Error("更新程序不该记进清单")
		}
	}
}

func TestDelta(t *testing.T) {
	for n, s := range map[string]*flaky{"正常": {}, "断线续传": {cut: 60 << 10}, "停住不动": {cut: 200 << 10, stall: true}, "开头报错": {errs: 2}, "读网页": {apiErr: true}} {
		t.Run(n, func(t *testing.T) {
			r, dir, want := setup(t, s)
			ctx := context.Background()
			pl, err := plan(ctx, http.DefaultClient, r, dir, nop, nil)
			if err != nil {
				t.Fatal(err)
			}
			cache, last := t.TempDir(), int64(0)
			part, err := downloadParts(ctx, http.DefaultClient, r, pl, cache, func(d, _ int64) { last = d }, nil)
			if err != nil {
				t.Fatal(err)
			}
			if last != pl.Down || pl.Down > 3<<20 || int64(s.sent) > pl.Down+int64(s.reqs)*64<<10 {
				t.Errorf("下载 %d，计划 %d，服务器发出 %d，整包 %d", last, pl.Down, s.sent, r.Size)
			}
			if _, err := installParts(ctx, pl, part, dir, r.Version, nop); err != nil {
				t.Fatal(err)
			}
			same(t, dir, want)
			same(t, dir, map[string][]byte{"我的.txt": []byte("别动")})
			if _, err := os.Stat(filepath.Join(dir, "多余.txt")); err == nil {
				t.Error("旧文件没有清掉")
			}
			if m := readManifest(dir); m.Version != "0.3.0" || !m.Firewall || len(m.Files) != 3 {
				t.Error(m)
			}
			// 再装一次：什么都不用下载；坏了一处就只补那一处
			if pl, err = plan(ctx, http.DefaultClient, r, dir, nop, nil); err != nil || pl.Down != 0 {
				t.Error("重装应当不用下载", err, pl.Down)
			}
			b := bytes.Clone(want[gameExe])
			b[5<<20] ^= 1
			put(t, dir, map[string][]byte{gameExe: b})
			if pl, err = plan(ctx, http.DefaultClient, r, dir, nop, nil); err != nil || pl.Down == 0 || pl.Down > 1<<20 {
				t.Error("修复", err, pl.Down)
			}
		})
	}
}

// 任何一步出错，已安装的文件都不能变。
func TestDeltaFailsClean(t *testing.T) {
	ctx := context.Background()
	intact := func(t *testing.T, dir string) {
		t.Helper()
		old, _ := versions()
		same(t, dir, map[string][]byte{gameExe: old, "使用说明.txt": []byte("旧"), "多余.txt": []byte("x")})
		if readManifest(dir).Version != "0.2.0" {
			t.Error("清单变了")
		}
		if _, err := os.Stat(filepath.Join(dir, ".new")); err == nil {
			t.Error("留下了 .new")
		}
	}
	t.Run("没有索引", func(t *testing.T) {
		r, dir, _ := setup(t, &flaky{})
		r.Index = Asset{}
		if _, err := plan(ctx, http.DefaultClient, r, dir, nop, nil); err == nil {
			t.Error()
		}
	})
	t.Run("索引被改过", func(t *testing.T) {
		s := &flaky{}
		r, dir, _ := setup(t, s)
		s.idx = append(bytes.Clone(s.idx), 0)
		if _, err := plan(ctx, http.DefaultClient, r, dir, nop, nil); !errors.Is(err, errBadFile) {
			t.Error(err)
		}
	})
	t.Run("变化太多", func(t *testing.T) {
		r, dir, _ := setup(t, &flaky{})
		put(t, dir, map[string][]byte{gameExe: noise(99, 12<<20)})
		if _, err := plan(ctx, http.DefaultClient, r, dir, nop, nil); !errors.Is(err, errNotWorth) {
			t.Error(err)
		}
	})
	t.Run("不支持分段", func(t *testing.T) {
		s := &flaky{noR: true}
		r, dir, _ := setup(t, s)
		pl, err := plan(ctx, http.DefaultClient, r, dir, nop, nil)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = downloadParts(ctx, http.DefaultClient, r, pl, t.TempDir(), nop, nil); !errors.Is(err, errNoRange) || s.reqs != 1 {
			t.Error(err, s.reqs)
		}
		intact(t, dir)
	})
	for n, f := range map[string]func(dir, part string){
		"下载的内容坏了": func(_, part string) {
			b, _ := os.ReadFile(part)
			b[len(b)/2] ^= 0xff
			os.WriteFile(part, b, 0o644)
		},
		"下载的内容少一截": func(_, part string) { os.Truncate(part, 1000) },
		"本机文件被删":   func(dir, _ string) { os.Remove(filepath.Join(dir, gameExe)) },
	} {
		t.Run(n, func(t *testing.T) {
			r, dir, _ := setup(t, &flaky{})
			pl, err := plan(ctx, http.DefaultClient, r, dir, nop, nil)
			if err != nil {
				t.Fatal(err)
			}
			part, err := downloadParts(ctx, http.DefaultClient, r, pl, t.TempDir(), nop, nil)
			if err != nil {
				t.Fatal(err)
			}
			f(dir, part)
			if _, err := installParts(ctx, pl, part, dir, r.Version, nop); err == nil {
				t.Fatal("应当失败")
			}
			if n != "本机文件被删" {
				intact(t, dir)
			}
		})
	}
	t.Run("取消", func(t *testing.T) {
		r, dir, _ := setup(t, &flaky{})
		pl, _ := plan(ctx, http.DefaultClient, r, dir, nop, nil)
		part, _ := downloadParts(ctx, http.DefaultClient, r, pl, t.TempDir(), nop, nil)
		c, cancel := context.WithCancel(ctx)
		_, err := installParts(c, pl, part, dir, r.Version, func(d, all int64) {
			if d > all/2 {
				cancel()
			}
		})
		if !errors.Is(err, context.Canceled) {
			t.Error(err)
		}
		intact(t, dir)
	})
}

func TestIndexPaths(t *testing.T) {
	for _, n := range []string{"../evil", `a\..\b`, "C:/x", manifestName} {
		s := &flaky{}
		r, dir, _ := setup(t, s)
		x, _ := delta.Decode(s.idx)
		x.Files[1].Path = n
		s.idx = x.Encode()
		r2, err := findLatest(context.Background(), http.DefaultClient)
		if err != nil {
			t.Fatal(err)
		}
		r = r2
		if _, err := plan(context.Background(), http.DefaultClient, r, dir, nop, nil); err == nil {
			t.Error("接受了", n)
		}
	}
}

// 真实发布：把旧包解开的文件夹更新到最新版。REAL=旧版本目录 go test -run RealDelta -v
func TestRealDelta(t *testing.T) {
	src := os.Getenv("REALDIR")
	if src == "" {
		t.Skip()
	}
	apiBase, webBase = "https://api.github.com", "https://github.com"
	ctx := context.Background()
	r, err := findLatest(ctx, http.DefaultClient)
	if err != nil {
		t.Fatal(err)
	}
	pl, err := plan(ctx, http.DefaultClient, r, src, nop, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("%s：整包 %s，只需下载 %s，分 %d 段", r.Version, mb(r.Size), mb(pl.Down), len(pl.Ranges))
	part, err := downloadParts(ctx, http.DefaultClient, r, pl, t.TempDir(), nop, nil)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := installParts(ctx, pl, part, src, r.Version, nop); err != nil {
		t.Fatal(err)
	}
}
