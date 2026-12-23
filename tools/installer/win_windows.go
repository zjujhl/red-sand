// Windows 相关的零碎：快捷方式、注册表、代理、防火墙、文件夹选择。
package main

import (
	"errors"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const (
	appName      = "赤砂行动"
	setupName    = "更新或卸载.exe"
	uninstallKey = `Software\Microsoft\Windows\CurrentVersion\Uninstall\RedSand`
	firewallRule = "RedSand LAN"
)

var (
	ole32    = windows.NewLazySystemDLL("ole32.dll")
	shell32  = windows.NewLazySystemDLL("shell32.dll")
	user32   = windows.NewLazySystemDLL("user32.dll")
	gdi32    = windows.NewLazySystemDLL("gdi32.dll")
	kernel32 = windows.NewLazySystemDLL("kernel32.dll")
	dwmapi   = windows.NewLazySystemDLL("dwmapi.dll")
)

func w(s string) *uint16 {
	p, _ := windows.UTF16PtrFromString(strings.ReplaceAll(s, "\x00", ""))
	return p
}

func known(id *windows.KNOWNFOLDERID) string { p, _ := windows.KnownFolderPath(id, 0); return p }

func defaultDir() string {
	return filepath.Join(known(windows.FOLDERID_LocalAppData), "Programs", "RedSand")
}

func cacheDir() string { return filepath.Join(known(windows.FOLDERID_LocalAppData), "RedSand-Setup") }

func menuDir() string { return filepath.Join(known(windows.FOLDERID_Programs), appName) }

func desktopLink() string { return filepath.Join(known(windows.FOLDERID_Desktop), appName+".lnk") }

// ---------- 代理：先用环境变量或系统代理，断线后在代理与直连之间切换 ----------

func newClient() (*http.Client, func()) {
	var direct atomic.Bool
	sys := systemProxy()
	t := &http.Transport{
		Proxy: func(r *http.Request) (*url.URL, error) {
			if direct.Load() {
				return nil, nil
			}
			if u, err := http.ProxyFromEnvironment(r); u != nil || err != nil {
				return u, err
			}
			return sys, nil
		},
		TLSHandshakeTimeout:   15 * time.Second,
		ResponseHeaderTimeout: 20 * time.Second,
		IdleConnTimeout:       30 * time.Second,
		ForceAttemptHTTP2:     true,
	}
	return &http.Client{Transport: t}, func() {
		direct.Store(!direct.Load())
		t.CloseIdleConnections()
	}
}

func systemProxy() *url.URL {
	k, err := registry.OpenKey(registry.CURRENT_USER, `Software\Microsoft\Windows\CurrentVersion\Internet Settings`, registry.QUERY_VALUE)
	if err != nil {
		return nil
	}
	defer k.Close()
	if on, _, err := k.GetIntegerValue("ProxyEnable"); err != nil || on == 0 {
		return nil
	}
	s, _, _ := k.GetStringValue("ProxyServer")
	return parseProxy(s)
}

// ---------- 已安装的版本 ----------

func installedDir() string {
	k, err := registry.OpenKey(registry.CURRENT_USER, uninstallKey, registry.QUERY_VALUE)
	if err != nil {
		return ""
	}
	defer k.Close()
	s, _, _ := k.GetStringValue("InstallLocation")
	if s == "" || readManifest(s) == nil {
		return ""
	}
	return s
}

func register(dir, version string, bytes int64) error {
	k, _, err := registry.CreateKey(registry.CURRENT_USER, uninstallKey, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	setup := filepath.Join(dir, setupName)
	for n, v := range map[string]string{
		"DisplayName": appName, "DisplayVersion": version, "Publisher": "zjujhl",
		"InstallLocation": dir, "DisplayIcon": setup, "UninstallString": `"` + setup + `" /uninstall`,
		"URLInfoAbout": "https://github.com/" + repo,
	} {
		if err := k.SetStringValue(n, v); err != nil {
			return err
		}
	}
	k.SetDWordValue("EstimatedSize", uint32(bytes>>10))
	k.SetDWordValue("NoModify", 1)
	return k.SetDWordValue("NoRepair", 1)
}

func unregister() { registry.DeleteKey(registry.CURRENT_USER, uninstallKey) }

// 正在运行的程序不能以写方式打开。
func gameRunning(dir string) bool {
	h, err := windows.CreateFile(w(filepath.Join(dir, gameExe)), windows.GENERIC_WRITE, windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE|windows.FILE_SHARE_DELETE, nil, windows.OPEN_EXISTING, 0, 0)
	if err == nil {
		windows.CloseHandle(h)
		return false
	}
	return errors.Is(err, windows.ERROR_SHARING_VIOLATION) || errors.Is(err, windows.ERROR_LOCK_VIOLATION) || errors.Is(err, windows.ERROR_USER_MAPPED_FILE)
}

func freeSpace(dir string) int64 {
	for { // 文件夹可能还不存在，往上找到存在的那一层
		if _, err := os.Stat(dir); err == nil {
			break
		}
		up := filepath.Dir(dir)
		if up == dir {
			return -1
		}
		dir = up
	}
	var n uint64
	if windows.GetDiskFreeSpaceEx(w(dir), &n, nil, nil) != nil {
		return -1
	}
	return int64(n)
}

func insideDir(dir string) bool {
	self, err := os.Executable()
	return err == nil && strings.EqualFold(filepath.Dir(self), filepath.Clean(dir))
}

// 把安装程序自己留一份在游戏目录里，用来更新和卸载。
func copySelf(dir string) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	to := filepath.Join(dir, setupName)
	if a, e := os.Stat(self); e == nil {
		if b, e := os.Stat(to); e == nil && os.SameFile(a, b) {
			return nil
		}
	}
	b, err := os.ReadFile(self)
	if err != nil {
		return err
	}
	if err := os.WriteFile(to+".tmp", b, 0o755); err != nil {
		return err
	}
	return os.Rename(to+".tmp", to)
}

// ---------- 快捷方式（COM IShellLinkW） ----------

type guid = windows.GUID

var (
	clsidShellLink  = guid{Data1: 0x00021401, Data4: [8]byte{0xC0, 0, 0, 0, 0, 0, 0, 0x46}}
	iidShellLinkW   = guid{Data1: 0x000214F9, Data4: [8]byte{0xC0, 0, 0, 0, 0, 0, 0, 0x46}}
	iidPersistFile  = guid{Data1: 0x0000010b, Data4: [8]byte{0xC0, 0, 0, 0, 0, 0, 0, 0x46}}
	clsidOpenDialog = guid{Data1: 0xDC1C5A9C, Data2: 0xE88A, Data3: 0x4dde, Data4: [8]byte{0xA5, 0xA1, 0x60, 0xF8, 0x2A, 0x20, 0xAE, 0xF7}}
	iidOpenDialog   = guid{Data1: 0xd57c7288, Data2: 0xd4ad, Data3: 0x4768, Data4: [8]byte{0xbe, 0x02, 0x9d, 0x96, 0x95, 0x32, 0xd9, 0x60}}
)

type comObj struct{ vtbl *[64]uintptr }

// 调用第 i 个虚函数，失败时返回错误。
func (o *comObj) call(i int, a ...uintptr) error {
	r, _, _ := syscall.SyscallN(o.vtbl[i], append([]uintptr{uintptr(unsafe.Pointer(o))}, a...)...)
	if int32(r) < 0 {
		return syscall.Errno(uint32(r))
	}
	return nil
}

func (o *comObj) release() { o.call(2) }

func create(cls, iid *guid) (*comObj, error) {
	var o *comObj
	r, _, _ := ole32.NewProc("CoCreateInstance").Call(uintptr(unsafe.Pointer(cls)), 0, 1, uintptr(unsafe.Pointer(iid)), uintptr(unsafe.Pointer(&o)))
	if int32(r) < 0 || o == nil {
		return nil, syscall.Errno(uint32(r))
	}
	return o, nil
}

// 在带 COM 的固定线程上执行。
func withCOM(f func() error) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	if windows.CoInitializeEx(0, windows.COINIT_APARTMENTTHREADED) == nil {
		defer windows.CoUninitialize()
	}
	return f()
}

func shortcut(link, target, dir, icon, tip string) error {
	if err := os.MkdirAll(filepath.Dir(link), 0o755); err != nil {
		return err
	}
	return withCOM(func() error {
		l, err := create(&clsidShellLink, &iidShellLinkW)
		if err != nil {
			return err
		}
		defer l.release()
		str := func(s string) uintptr { return uintptr(unsafe.Pointer(w(s))) }
		if err := errors.Join(l.call(20, str(target)), l.call(9, str(dir)), l.call(7, str(tip)), l.call(17, str(icon), 0)); err != nil {
			return err
		}
		var f *comObj
		if err := l.call(0, uintptr(unsafe.Pointer(&iidPersistFile)), uintptr(unsafe.Pointer(&f))); err != nil {
			return err
		}
		defer f.release()
		return f.call(6, str(link), 1)
	})
}

// 选文件夹；取消返回空。
func pickFolder(owner uintptr) (path string) {
	withCOM(func() error {
		d, err := create(&clsidOpenDialog, &iidOpenDialog)
		if err != nil {
			return err
		}
		defer d.release()
		var opt uint32
		d.call(10, uintptr(unsafe.Pointer(&opt)))
		d.call(9, uintptr(opt|0x20|0x40)) // 只选文件夹、只要真实路径
		d.call(17, uintptr(unsafe.Pointer(w("选择安装位置"))))
		if err := d.call(3, owner); err != nil {
			return err
		}
		var it *comObj
		if err := d.call(20, uintptr(unsafe.Pointer(&it))); err != nil {
			return err
		}
		defer it.release()
		var p *uint16
		if err := it.call(5, 0x80058000, uintptr(unsafe.Pointer(&p))); err != nil {
			return err
		}
		path = windows.UTF16PtrToString(p)
		windows.CoTaskMemFree(unsafe.Pointer(p))
		return nil
	})
	return
}

// ---------- 防火墙：用管理员权限重新运行自己 ----------

type shellExecuteInfo struct {
	size                          uint32
	mask                          uint32
	hwnd                          uintptr
	verb, file, params, directory *uint16
	show                          int32
	inst                          uintptr
	idList                        uintptr
	class                         *uint16
	key                           uintptr
	hotKey                        uint32
	icon                          uintptr
	process                       windows.Handle
}

func elevate(owner uintptr, args ...string) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	for i, a := range args {
		args[i] = syscall.EscapeArg(a)
	}
	e := shellExecuteInfo{mask: 0x40, hwnd: owner, verb: w("runas"), file: w(self), params: w(strings.Join(args, " "))}
	e.size = uint32(unsafe.Sizeof(e))
	return withCOM(func() error {
		if r, _, err := shell32.NewProc("ShellExecuteExW").Call(uintptr(unsafe.Pointer(&e))); r == 0 {
			return err
		}
		defer windows.CloseHandle(e.process)
		windows.WaitForSingleObject(e.process, 30000)
		var code uint32
		if err := windows.GetExitCodeProcess(e.process, &code); err != nil {
			return err
		}
		if code != 0 {
			return errors.New("防火墙设置没有成功")
		}
		return nil
	})
}

// 提权后的那一份只做这一件事：放行或移除。只允许本地子网访问游戏用到的 UDP 端口。
func firewall(add bool, exe string) int {
	sys, err := windows.GetSystemDirectory()
	if err != nil {
		return 1
	}
	run := func(args ...string) error {
		c := exec.Command(filepath.Join(sys, "netsh.exe"), append([]string{"advfirewall", "firewall"}, args...)...)
		c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
		return c.Run()
	}
	del := run("delete", "rule", "name="+firewallRule)
	if !add {
		if del != nil {
			return 1
		}
		return 0
	}
	if !filepath.IsAbs(exe) || !strings.EqualFold(filepath.Base(exe), gameExe) {
		return 1
	}
	if run("add", "rule", "name="+firewallRule, "dir=in", "action=allow", "protocol=UDP", "localport=24680-24692", "remoteip=localsubnet", "profile=any", "program="+exe) != nil {
		return 1
	}
	return 0
}

func openURL(u string) {
	shell32.NewProc("ShellExecuteW").Call(0, uintptr(unsafe.Pointer(w("open"))), uintptr(unsafe.Pointer(w(u))), 0, 0, 1)
}

func start(exe string, args ...string) error {
	c := exec.Command(exe, args...)
	c.Dir = filepath.Dir(exe)
	if err := c.Start(); err != nil {
		return err
	}
	return c.Process.Release()
}
