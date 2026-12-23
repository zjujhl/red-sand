// 安装流程与各页面内容。绘制在 ui_windows.go。
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"golang.org/x/sys/windows"
)

type page int

const (
	pgCheck page = iota
	pgReady
	pgWork
	pgDone
	pgError
	pgRemove
	pgRemoved
)

type app struct {
	mu      sync.Mutex
	page    page
	client  *http.Client
	flip    func()
	rel     *Release
	have    *Manifest // 已安装的版本
	dir     string
	desktop bool
	lan     bool
	phase   string
	done    int64
	total   int64
	marks   []mark // 最近几秒的下载进度，用来算速度
	msg     string
	note    string
	retry   func()
	cancel  context.CancelFunc
	safe    bool // 正在替换文件，先别退出
}

type mark struct {
	t time.Time
	n int64
}

func newApp() *app {
	a := &app{desktop: true, lan: true, dir: defaultDir()}
	a.client, a.flip = newClient()
	if self, err := os.Executable(); err == nil {
		here := filepath.Dir(self)
		os.Remove(filepath.Join(here, setupName+".old")) // 上次更新时自己正开着，没删掉
		if _, err := os.Stat(filepath.Join(here, gameExe)); err == nil {
			a.dir = here // 解压即玩的文件夹，直接在原地更新
		}
	}
	if d := installedDir(); d != "" && readManifest(a.dir) == nil {
		a.dir = d
	}
	a.look()
	return a
}

// 看看当前目录里装的是什么。
func (a *app) look() {
	if a.have = readManifest(a.dir); a.have != nil {
		_, err := os.Stat(desktopLink())
		a.desktop, a.lan = err == nil, a.have.Firewall
	}
}

func (a *app) set(f func()) {
	a.mu.Lock()
	f()
	a.mu.Unlock()
	repaint()
}

func (a *app) check() {
	ctx, cancel := context.WithCancel(context.Background())
	a.set(func() { a.page, a.cancel = pgCheck, cancel })
	go func() {
		defer cancel()
		var r *Release
		var err error
		for i := 0; i < 3; i++ {
			if r, err = findLatest(ctx, a.client); err == nil {
				break
			}
			a.flip()
		}
		if err != nil {
			a.fail("连不上 GitHub，查不到最新版本", err, a.check)
			return
		}
		a.set(func() { a.rel, a.page = r, pgReady })
	}()
}

func (a *app) fail(what string, err error, retry func()) {
	a.set(func() { a.page, a.msg, a.note, a.retry, a.safe = pgError, what, explain(err), retry, false })
}

func explain(err error) string {
	var he httpError
	var ue *url.Error
	var oe *net.OpError
	switch {
	case err == nil:
		return ""
	case errors.Is(err, errBadFile):
		return "文件没有通过校验，已经删除。可能是网络或代理改动了内容，换个网络再试。"
	case errors.Is(err, windows.ERROR_DISK_FULL), errors.Is(err, windows.ERROR_HANDLE_DISK_FULL):
		return "磁盘空间不够。"
	case errors.Is(err, fs.ErrPermission), errors.Is(err, windows.ERROR_SHARING_VIOLATION):
		return "没有写入权限，或者文件正被其他程序占用。换一个安装位置，或关掉游戏再试。"
	case errors.As(err, &he) && he.code == 403:
		return "GitHub 暂时拒绝了请求，过几分钟再试。"
	case errors.As(err, &he):
		return "GitHub 返回了错误 " + fmt.Sprint(he.code) + "，稍后再试。"
	case errors.As(err, &ue), errors.As(err, &oe), errors.Is(err, context.DeadlineExceeded), errors.Is(err, context.Canceled), errors.Is(err, io.ErrUnexpectedEOF):
		return "网络连接失败。检查网络，或换个时间、换个网络再试；已下载的部分会保留。"
	}
	return err.Error()
}

func (a *app) progress(d, t int64) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.done, a.total = d, t
	now := time.Now()
	if n := len(a.marks); n == 0 || now.Sub(a.marks[n-1].t) > 200*time.Millisecond {
		a.marks = append(a.marks, mark{now, d})
	}
	for len(a.marks) > 2 && now.Sub(a.marks[0].t) > 5*time.Second {
		a.marks = a.marks[1:]
	}
}

func (a *app) begin(s string) {
	a.set(func() { a.phase, a.done, a.total, a.marks = s, 0, 0, nil })
}

func (a *app) install() {
	a.mu.Lock()
	r, dir, desktop, lan := a.rel, a.dir, a.desktop, a.lan
	ctx, cancel := context.WithCancel(context.Background())
	a.page, a.cancel, a.note = pgWork, cancel, ""
	a.mu.Unlock()
	a.begin("准备")
	go func() {
		defer cancel()
		if gameRunning(dir) {
			a.fail("游戏正在运行", errors.New("请先退出游戏，再点“重试”。"), a.install)
			return
		}
		if err := writable(dir); err != nil {
			a.fail("这个位置不能安装", err, a.home)
			return
		}
		what, err := a.run(ctx, r, dir)
		if ctx.Err() != nil {
			a.home()
			return
		}
		if err != nil {
			a.fail(what, err, a.install)
			return
		}
		a.finish(r, dir, desktop, lan)
	}()
}

// 下载、校验、解压。返回失败时要显示的标题。
func (a *app) run(ctx context.Context, r *Release, dir string) (string, error) {
	cache := cacheDir()
	if besideSelf(r) == "" {
		if err := a.update(ctx, r, dir); err == nil || ctx.Err() != nil {
			return "", err
		}
		// 增量更新不成就老老实实下载整个包
	}
	zip := besideSelf(r)
	own := zip == ""
	if !own {
		a.begin("校验安装包")
		if verify(ctx, zip, r, a.progress) != nil {
			own = true
		}
	}
	if own {
		if n := freeSpace(cache); n >= 0 && n < r.Size+(50<<20) {
			return "磁盘空间不够", fmt.Errorf("%s 盘至少需要 %s 空闲空间来存放下载的文件。", filepath.VolumeName(cache), mb(r.Size+(50<<20)))
		}
		a.begin("下载")
		var err error
		if zip, err = download(ctx, a.client, r, cache, a.progress, a.flip); err != nil {
			return "下载没有完成", err
		}
	}
	need, err := unpackedSize(zip)
	if err != nil {
		return "安装包打不开", err
	}
	if n := freeSpace(dir); n >= 0 && n < need+(50<<20) {
		return "磁盘空间不够", fmt.Errorf("安装位置至少需要 %s 空闲空间。", mb(need+(50<<20)))
	}
	if gameRunning(dir) {
		return "游戏正在运行", errors.New("请先退出游戏，再点“重试”。")
	}
	a.begin("安装")
	if _, err := install(ctx, zip, dir, r.Version, a.progress); err != nil {
		return "安装没有完成", err
	}
	if own {
		clearCache()
	}
	return "", nil
}

// 增量更新：只下载有变化的部分。任何一步不对都返回错误，已安装的文件保持原样。
func (a *app) update(ctx context.Context, r *Release, dir string) error {
	if _, err := os.Stat(filepath.Join(dir, gameExe)); err != nil {
		return err
	}
	a.begin("比较文件")
	pl, err := plan(ctx, a.client, r, dir, a.progress, a.flip)
	if err != nil {
		return err
	}
	if n := freeSpace(dir); n >= 0 && n < pl.Total+pl.Down+(50<<20) {
		return errors.New("磁盘空间不够")
	}
	a.begin("下载")
	part, err := downloadParts(ctx, a.client, r, pl, cacheDir(), a.progress, a.flip)
	if err != nil {
		return err
	}
	if gameRunning(dir) {
		return errors.New("游戏正在运行")
	}
	a.begin("安装")
	_, err = installParts(ctx, pl, part, dir, r.Version, a.progress)
	if ctx.Err() == nil { // 拼装失败说明下载的内容不对，留着也没用
		os.Remove(part)
	}
	if err == nil {
		clearCache()
	}
	return err
}

func (a *app) finish(r *Release, dir string, desktop, lan bool) {
	a.set(func() { a.phase, a.done, a.total, a.safe = "收尾", 1, 1, true })
	exe, setup := filepath.Join(dir, gameExe), filepath.Join(dir, setupName)
	var notes []string
	if _, err := os.Stat(setup); err != nil && copySelf(dir) != nil { // 新版发布包里已经带着
		notes = append(notes, "没能保留更新程序")
	}
	size := int64(0)
	if i, err := os.Stat(exe); err == nil {
		size = i.Size()
	}
	register(dir, r.Version, size)
	err := errors.Join(
		shortcut(filepath.Join(menuDir(), appName+".lnk"), exe, dir, setup, "启动"+appName),
		shortcut(filepath.Join(menuDir(), "更新或卸载.lnk"), setup, dir, setup, "更新或卸载"+appName))
	if desktop {
		err = errors.Join(err, shortcut(desktopLink(), exe, dir, setup, "启动"+appName))
	} else {
		os.Remove(desktopLink())
	}
	if err != nil {
		notes = append(notes, "快捷方式没有建好，可以在安装文件夹里直接运行 "+gameExe)
	}
	if m := readManifest(dir); m != nil && m.Firewall != lan {
		arg := "/firewall-remove"
		if lan {
			arg = "/firewall-add"
		}
		if elevate(window(), arg, exe) == nil {
			m.Firewall = lan
			m.save(dir)
		} else if lan {
			notes = append(notes, "防火墙没有设置。第一次创建房间时，\n请在 Windows 的弹窗里点“允许”")
		}
	}
	a.set(func() {
		a.safe, a.page, a.have, a.note = false, pgDone, readManifest(dir), strings.Join(notes, "；")
	})
}

func (a *app) home() {
	a.set(func() { a.page = pgReady })
}

func (a *app) play() {
	if err := start(filepath.Join(a.dir, gameExe)); err != nil {
		a.fail("游戏没有启动", err, a.home)
		return
	}
	closeWindow()
}

func (a *app) remove() {
	dir := a.dir
	a.set(func() { a.page, a.safe = pgWork, true })
	a.begin("卸载")
	go func() {
		if gameRunning(dir) {
			a.fail("游戏正在运行", errors.New("请先退出游戏，再点“重试”。"), a.remove)
			return
		}
		m := readManifest(dir)
		if err := uninstall(dir); err != nil {
			a.fail("卸载没有完成", err, a.remove)
			return
		}
		for i := 0; i < 25; i++ { // 启动卸载的那个程序可能还没完全退出
			os.Remove(filepath.Join(dir, setupName+".old"))
			if err := os.Remove(filepath.Join(dir, setupName)); err == nil || errors.Is(err, fs.ErrNotExist) {
				break
			}
			time.Sleep(200 * time.Millisecond)
		}
		os.Remove(dir)
		os.Remove(desktopLink())
		os.Remove(filepath.Join(menuDir(), appName+".lnk"))
		os.Remove(filepath.Join(menuDir(), "更新或卸载.lnk"))
		os.Remove(menuDir())
		unregister()
		clearCache()
		note := ""
		if m != nil && m.Firewall && elevate(window(), "/firewall-remove") != nil {
			note = "防火墙规则“" + firewallRule + "”没有移除，可以在 Windows 防火墙设置里手动删除。"
		}
		if _, err := os.Stat(dir); err == nil {
			note += "文件夹里还有其他文件，已保留。"
		}
		a.set(func() { a.page, a.note, a.safe = pgRemoved, note, false })
	}()
}

// 安装程序旁边已经放着同一个版本的 zip 时直接用它，省去下载。
func besideSelf(r *Release) string {
	self, err := os.Executable()
	if err != nil {
		return ""
	}
	p := filepath.Join(filepath.Dir(self), r.File)
	if i, err := os.Stat(p); err != nil || i.Size() != r.Size || r.SHA == "" {
		return ""
	}
	return p
}

func clearCache() {
	l, _ := filepath.Glob(filepath.Join(cacheDir(), "RedSand-*.part"))
	for _, f := range l {
		os.Remove(f)
	}
	os.Remove(cacheDir())
}

func writable(dir string) error {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	p := filepath.Join(dir, ".test")
	if err := os.WriteFile(p, nil, 0o644); err != nil {
		return err
	}
	return os.Remove(p)
}

// 要删的文件夹里有自己，所以复制到临时目录再运行。
func uninstallCopy() error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	b, err := os.ReadFile(self)
	if err != nil {
		return err
	}
	old, _ := filepath.Glob(filepath.Join(os.TempDir(), "RedSand-Uninstall-*.exe"))
	for _, p := range old {
		os.Remove(p)
	}
	f, err := os.CreateTemp("", "RedSand-Uninstall-*.exe")
	if err != nil {
		return err
	}
	_, err = f.Write(b)
	if err = errors.Join(err, f.Close()); err != nil {
		return err
	}
	return start(f.Name(), "/uninstall-from", filepath.Dir(self))
}

func (a *app) askRemove() {
	if !insideDir(a.dir) {
		a.set(func() { a.page = pgRemove })
		return
	}
	if err := uninstallCopy(); err != nil {
		a.fail("无法启动卸载", err, a.home)
		return
	}
	closeWindow()
}

func main() {
	args := os.Args[1:]
	has := func(s string) bool { return len(args) > 0 && args[0] == s }
	switch {
	case has("/firewall-add") && len(args) == 2:
		os.Exit(firewall(true, args[1]))
	case has("/firewall-remove"):
		os.Exit(firewall(false, ""))
	case has("/uninstall"):
		if err := uninstallCopy(); err != nil {
			messageBox(0, "无法启动卸载："+err.Error(), 0x10)
			os.Exit(1)
		}
		return
	}
	from := has("/uninstall-from") && len(args) == 2
	if !firstInstance(!from) {
		return
	}
	a := newApp()
	if from {
		a.dir = args[1]
		if a.look(); a.have == nil {
			messageBox(0, "没有找到安装记录，可能已经卸载了。", 0x40)
			return
		}
		a.page = pgRemove
		show(a, nil)
		return
	}
	show(a, a.check)
}
