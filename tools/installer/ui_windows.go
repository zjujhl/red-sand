// 窗口与绘制：一张背景图，上面自己画文字、按钮和进度条。
package main

import (
	"bytes"
	_ "embed"
	"fmt"
	"image/jpeg"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

//go:embed background.jpg
var backgroundJPG []byte

const (
	winW, winH = 800, 460 // 96 DPI 下的客户区

	cText = 0xf0ebe0
	cDim  = 0xa39e96
	cAcc  = 0xf2943d
	cBad  = 0xf26650
	cGood = 0x8cd96b
	cDark = 0x14110f
	cBtn  = 0x2c2926
	cHot  = 0x3b3733
	cLine = 0x4a4641
)

const (
	left  = 1
	mid   = 2
	right = 4
	wrap  = 8
	path  = 16
)

type rect struct{ l, t, r, b int32 }

func (r rect) has(x, y int32) bool { return x >= r.l && x < r.r && y >= r.t && y < r.b }

type kind int

const (
	kPrimary kind = iota
	kNormal
	kCheck
)

type button struct {
	r     rect // 96 DPI 坐标
	text  string
	kind  kind
	on    bool
	click func()
}

type wndClassEx struct {
	size, style               uint32
	proc                      uintptr
	clsExtra, wndExtra        int32
	inst, icon, cursor, brush uintptr
	menu, class               *uint16
	small                     uintptr
}

type msg struct {
	hwnd    uintptr
	message uint32
	wp, lp  uintptr
	time    uint32
	x, y    int32
	_       uint32
}

type paintStruct struct {
	hdc   uintptr
	erase int32
	r     rect
	_     [40]byte
}

type bitmapInfo struct {
	size                 uint32
	w, h                 int32
	planes, bits         uint16
	compression, imgSize uint32
	_                    [4]uint32
	_                    [4]byte
}

var ui struct {
	a       *app
	hwnd    uintptr
	dpi     int32
	buttons []button
	hot     int
	down    int
	focus   int
	keys    bool // 用过键盘才显示焦点框
	bg      []byte
	bgW     int32
	bgH     int32
	fonts   map[[2]int32]uintptr
	first   func()
	lock    windows.Handle
}

func proc(name string) *windows.LazyProc { return user32.NewProc(name) }

var (
	pDefProc     = proc("DefWindowProcW")
	pInvalidate  = proc("InvalidateRect")
	pBeginPaint  = proc("BeginPaint")
	pEndPaint    = proc("EndPaint")
	pFillRect    = proc("FillRect")
	pDrawText    = proc("DrawTextW")
	pSetPos      = proc("SetWindowPos")
	pPost        = proc("PostMessageW")
	pSetCursor   = proc("SetCursor")
	pLoadCursor  = proc("LoadCursorW")
	pTrack       = proc("TrackMouseEvent")
	pSelect      = gdi32.NewProc("SelectObject")
	pDelete      = gdi32.NewProc("DeleteObject")
	pBrush       = gdi32.NewProc("CreateSolidBrush")
	pTextColor   = gdi32.NewProc("SetTextColor")
	pCreateFont  = gdi32.NewProc("CreateFontW")
	pStretchDIB  = gdi32.NewProc("StretchDIBits")
	pStretchMode = gdi32.NewProc("SetStretchBltMode")
)

func window() uintptr { return ui.hwnd }

func repaint() {
	if ui.hwnd != 0 {
		pInvalidate.Call(ui.hwnd, 0, 0)
	}
}

func closeWindow() { pPost.Call(ui.hwnd, 0x10, 0, 0) }

func messageBox(owner uintptr, s string, flags uintptr) int {
	r, _, _ := proc("MessageBoxW").Call(owner, uintptr(unsafe.Pointer(w(s))), uintptr(unsafe.Pointer(w(appName+" 安装程序"))), flags)
	return int(r)
}

// 保证只开一个。已经开着时把它叫到前面来；它正在退出时等它退完。
func firstInstance(raise bool) bool {
	for i := 0; i < 25; i++ {
		m, err := windows.CreateMutex(nil, false, w("RedSand-Setup"))
		if err != windows.ERROR_ALREADY_EXISTS {
			ui.lock = m
			return true
		}
		windows.CloseHandle(m)
		if h, _, _ := proc("FindWindowW").Call(uintptr(unsafe.Pointer(w("RedSandSetup"))), 0); h != 0 && raise && visible(h) {
			proc("ShowWindow").Call(h, 9)
			proc("SetForegroundWindow").Call(h)
			return false
		}
		time.Sleep(200 * time.Millisecond)
	}
	return false
}

func visible(h uintptr) bool { r, _, _ := proc("IsWindowVisible").Call(h); return r != 0 }

func px(v int32) int32 { return (v*ui.dpi + 48) / 96 }

func (r rect) px() rect { return rect{px(r.l), px(r.t), px(r.r), px(r.b)} }

func show(a *app, first func()) {
	runtime.LockOSThread()
	ui.a, ui.first, ui.hot, ui.down, ui.fonts = a, first, -1, -1, map[[2]int32]uintptr{}
	img, err := jpeg.Decode(bytes.NewReader(backgroundJPG))
	if err != nil {
		panic(err)
	}
	b := img.Bounds()
	ui.bgW, ui.bgH = int32(b.Dx()), int32(b.Dy())
	ui.bg = make([]byte, 0, b.Dx()*b.Dy()*4)
	for y := b.Min.Y; y < b.Max.Y; y++ {
		for x := b.Min.X; x < b.Max.X; x++ {
			r, g, bl, _ := img.At(x, y).RGBA()
			ui.bg = append(ui.bg, byte(bl>>8), byte(g>>8), byte(r>>8), 0)
		}
	}
	inst, _, _ := kernel32.NewProc("GetModuleHandleW").Call(0)
	icon := func(px uintptr) uintptr { h, _, _ := proc("LoadImageW").Call(inst, 1, 1, px, px, 0); return h }
	arrow, _, _ := pLoadCursor.Call(0, 32512)
	cls := w("RedSandSetup")
	wc := wndClassEx{proc: syscall.NewCallback(wndProc), inst: inst, icon: icon(48), small: icon(16), cursor: arrow, class: cls}
	wc.size = uint32(unsafe.Sizeof(wc))
	proc("RegisterClassExW").Call(uintptr(unsafe.Pointer(&wc)))
	const style = 0x00CA0000 // 标题栏、系统菜单、最小化
	ui.dpi = 96
	if p := proc("GetDpiForSystem"); p.Find() == nil {
		d, _, _ := p.Call()
		ui.dpi = int32(d)
	}
	ww, wh := outer(style)
	sw, _, _ := proc("GetSystemMetrics").Call(0)
	sh, _, _ := proc("GetSystemMetrics").Call(1)
	h, _, e := proc("CreateWindowExW").Call(0, uintptr(unsafe.Pointer(cls)), uintptr(unsafe.Pointer(w(appName+" 安装程序"))), style,
		uintptr(max(0, (int32(sw)-ww)/2)), uintptr(max(0, (int32(sh)-wh)/2)), uintptr(ww), uintptr(wh), 0, 0, inst, 0)
	if h == 0 {
		panic(e)
	}
	ui.hwnd = h
	dark := int32(1)
	if p := dwmapi.NewProc("DwmSetWindowAttribute"); p.Find() == nil {
		p.Call(h, 20, uintptr(unsafe.Pointer(&dark)), 4)
	}
	if p := proc("GetDpiForWindow"); p.Find() == nil {
		if d, _, _ := p.Call(h); int32(d) != ui.dpi && d != 0 {
			ui.dpi = int32(d)
			ww, wh = outer(style)
			pSetPos.Call(h, 0, 0, 0, uintptr(ww), uintptr(wh), 0x16)
		}
	}
	proc("ShowWindow").Call(h, 1)
	proc("SetForegroundWindow").Call(h)
	proc("SetTimer").Call(h, 1, 100, 0)
	if first != nil {
		first()
	}
	var m msg
	for {
		r, _, _ := proc("GetMessageW").Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(r) <= 0 {
			return
		}
		proc("TranslateMessage").Call(uintptr(unsafe.Pointer(&m)))
		proc("DispatchMessageW").Call(uintptr(unsafe.Pointer(&m)))
	}
}

func outer(style uintptr) (int32, int32) {
	r := rect{0, 0, px(winW), px(winH)}
	if p := proc("AdjustWindowRectExForDpi"); p.Find() == nil {
		p.Call(uintptr(unsafe.Pointer(&r)), style, 0, 0, uintptr(ui.dpi))
	} else {
		proc("AdjustWindowRectEx").Call(uintptr(unsafe.Pointer(&r)), style, 0, 0)
	}
	return r.r - r.l, r.b - r.t
}

func wndProc(h, m, wp, lp uintptr) uintptr {
	x, y := int32(int16(lp)), int32(int16(lp>>16))
	switch uint32(m) {
	case 0x0F: // WM_PAINT
		paint(h)
		return 0
	case 0x14: // 不擦背景，避免闪烁
		return 1
	case 0x113: // WM_TIMER
		ui.a.mu.Lock()
		moving := ui.a.page == pgWork || ui.a.page == pgCheck
		ui.a.mu.Unlock()
		if moving {
			repaint()
		}
		return 0
	case 0x200: // WM_MOUSEMOVE
		if n := hit(x, y); n != ui.hot {
			ui.hot = n
			repaint()
			t := struct {
				size, flags uint32
				hwnd        uintptr
				hover       uint32
			}{24, 2, h, 0}
			pTrack.Call(uintptr(unsafe.Pointer(&t)))
		}
		return 0
	case 0x2A3: // WM_MOUSELEAVE
		ui.hot = -1
		repaint()
		return 0
	case 0x20: // WM_SETCURSOR
		if lp&0xffff == 1 && ui.hot >= 0 {
			c, _, _ := pLoadCursor.Call(0, 32649)
			pSetCursor.Call(c)
			return 1
		}
	case 0x201: // 按下
		ui.down, ui.keys = hit(x, y), false
		repaint()
		return 0
	case 0x202: // 松开
		n := hit(x, y)
		d := ui.down
		ui.down = -1
		repaint()
		if n >= 0 && n == d {
			ui.buttons[n].click()
		}
		return 0
	case 0x100: // WM_KEYDOWN
		n := len(ui.buttons)
		switch wp {
		case 0x09: // Tab
			if n > 0 {
				s, _, _ := proc("GetKeyState").Call(0x10)
				step := 1
				if int16(s) < 0 {
					step = n - 1
				}
				if ui.keys {
					ui.focus = (ui.focus + step) % n
				}
				ui.keys = true
				repaint()
			}
		case 0x0D, 0x20: // 回车、空格
			if lp&(1<<30) == 0 && ui.focus < n {
				ui.buttons[ui.focus].click()
			}
		case 0x1B:
			closeWindow()
		}
		return 0
	case 0x2E0: // WM_DPICHANGED
		ui.dpi = int32(wp & 0xffff)
		r := (*rect)(ptr(lp))
		pSetPos.Call(h, 0, uintptr(r.l), uintptr(r.t), uintptr(r.r-r.l), uintptr(r.b-r.t), 0x14)
		repaint()
		return 0
	case 0x10: // WM_CLOSE
		if !mayClose() {
			return 0
		}
	case 0x02: // WM_DESTROY
		windows.CloseHandle(ui.lock) // 窗口没了就可以再开一个，不等进程收尾
		proc("PostQuitMessage").Call(0)
		return 0
	}
	r, _, _ := pDefProc.Call(h, m, wp, lp)
	return r
}

// 系统消息里的指针。绕一下是为了不触发 vet 对 uintptr 转换的误报。
func ptr(p uintptr) unsafe.Pointer { return *(*unsafe.Pointer)(unsafe.Pointer(&p)) }

func mayClose() bool {
	a := ui.a
	a.mu.Lock()
	working, safe, down := a.page == pgWork, a.safe, a.phase == "下载"
	a.mu.Unlock()
	if !working {
		return true
	}
	if safe {
		messageBox(ui.hwnd, "马上就好，请稍等。", 0x40)
		return false
	}
	s := "安装还没有完成，确定退出吗？"
	if down {
		s = "正在下载，确定退出吗？\n已下载的部分会保留，下次打开会接着下。"
	}
	if messageBox(ui.hwnd, s, 0x24) != 6 {
		return false
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.safe {
		return false
	}
	if a.cancel != nil {
		a.cancel()
	}
	return true
}

func hit(x, y int32) int {
	for i, b := range ui.buttons {
		if b.r.px().has(x, y) {
			return i
		}
	}
	return -1
}

// ---------- 绘制 ----------

type canvas struct{ dc uintptr }

func bgr(c uint32) uintptr { return uintptr(c>>16&0xff | c&0xff00 | c&0xff<<16) }

func (c canvas) fill(r rect, col uint32) {
	b, _, _ := pBrush.Call(bgr(col))
	q := r.px()
	pFillRect.Call(c.dc, uintptr(unsafe.Pointer(&q)), b)
	pDelete.Call(b)
}

func (c canvas) frame(r rect, col uint32) {
	b, _, _ := pBrush.Call(bgr(col))
	q := r.px()
	proc("FrameRect").Call(c.dc, uintptr(unsafe.Pointer(&q)), b)
	pDelete.Call(b)
}

func font(size, weight int32) uintptr {
	k := [2]int32{px(size), weight}
	if f := ui.fonts[k]; f != 0 {
		return f
	}
	f, _, _ := pCreateFont.Call(uintptr(-k[0]), 0, 0, 0, uintptr(weight), 0, 0, 0, 1, 0, 0, 5, 0, uintptr(unsafe.Pointer(w("Microsoft YaHei UI"))))
	ui.fonts[k] = f
	return f
}

func (c canvas) text(r rect, s string, size, weight int32, col uint32, mode int) {
	if s == "" {
		return
	}
	old, _, _ := pSelect.Call(c.dc, font(size, weight))
	pTextColor.Call(c.dc, bgr(col))
	flags := uintptr(0x800) // 不把 & 当快捷键
	if mode&wrap != 0 {
		flags |= 0x10 | 0x2000
	} else {
		flags |= 0x20 | 0x4 | 0x8000
	}
	if mode&path != 0 {
		flags = flags&^0x8000 | 0x4000
	}
	if mode&mid != 0 {
		flags |= 1
	}
	if mode&right != 0 {
		flags |= 2
	}
	q := r.px()
	u := windows.StringToUTF16(s)
	pDrawText.Call(c.dc, uintptr(unsafe.Pointer(&u[0])), uintptr(len(u)-1), uintptr(unsafe.Pointer(&q)), flags)
	pSelect.Call(c.dc, old)
}

func paint(h uintptr) {
	var ps paintStruct
	dc, _, _ := pBeginPaint.Call(h, uintptr(unsafe.Pointer(&ps)))
	defer pEndPaint.Call(h, uintptr(unsafe.Pointer(&ps)))
	cw, ch := px(winW), px(winH)
	mem, _, _ := gdi32.NewProc("CreateCompatibleDC").Call(dc)
	bmp, _, _ := gdi32.NewProc("CreateCompatibleBitmap").Call(dc, uintptr(cw), uintptr(ch))
	old, _, _ := pSelect.Call(mem, bmp)
	pStretchMode.Call(mem, 4)
	bi := bitmapInfo{size: 40, w: ui.bgW, h: -ui.bgH, planes: 1, bits: 32}
	pStretchDIB.Call(mem, 0, 0, uintptr(cw), uintptr(ch), 0, 0, uintptr(ui.bgW), uintptr(ui.bgH), uintptr(unsafe.Pointer(&ui.bg[0])), uintptr(unsafe.Pointer(&bi)), 0, 0xCC0020)
	gdi32.NewProc("SetBkMode").Call(mem, 1)
	c := canvas{mem}
	ui.a.mu.Lock()
	b := ui.a.draw(c)
	ui.a.mu.Unlock()
	if len(b) != len(ui.buttons) {
		ui.focus = 0
		for i := range b {
			if b[i].kind == kPrimary {
				ui.focus = i
			}
		}
	}
	ui.buttons = b
	for i, b := range ui.buttons {
		c.button(b, i == ui.hot, i == ui.down && i == ui.hot, ui.keys && i == ui.focus)
	}
	gdi32.NewProc("BitBlt").Call(dc, 0, 0, uintptr(cw), uintptr(ch), mem, 0, 0, 0xCC0020)
	pSelect.Call(mem, old)
	pDelete.Call(bmp)
	gdi32.NewProc("DeleteDC").Call(mem)
}

func (c canvas) button(b button, hot, down, focus bool) {
	r := b.r
	if b.kind == kCheck {
		k := rect{r.l, r.t + (r.b-r.t-18)/2, r.l + 18, r.t + (r.b-r.t+18)/2}
		c.fill(k, cBtn)
		if hot || focus {
			c.frame(k, cAcc)
		} else {
			c.frame(k, cLine)
		}
		if b.on {
			c.fill(rect{k.l + 4, k.t + 4, k.r - 4, k.b - 4}, cAcc)
		}
		c.text(rect{r.l + 28, r.t, r.r, r.b}, b.text, 14, 400, cText, left)
		return
	}
	bg, fg, line, weight := uint32(cBtn), uint32(cText), uint32(cLine), int32(400)
	if b.kind == kPrimary {
		bg, fg, line, weight = cAcc, cDark, cAcc, 700
		if hot {
			bg = 0xffa957
		}
		if down {
			bg = 0xd57f2f
		}
	} else if down {
		bg = 0x24211f
	} else if hot {
		bg = cHot
	}
	c.fill(r, bg)
	if focus {
		line = cText
	}
	c.frame(r, line)
	size := int32(15)
	if b.kind == kPrimary {
		size = 16
	}
	c.text(r, b.text, size, weight, fg, mid)
}

// ---------- 页面 ----------

const (
	mL = 44
	mR = 476
)

func (a *app) draw(c canvas) (bs []button) {
	c.text(rect{mL, 34, mR, 92}, appName, 42, 700, cText, left)
	line := func(s string, col uint32) { c.text(rect{mL, 94, mR, 120}, s, 15, 400, col, left) }
	big := func(s string, col uint32) { c.text(rect{mL, 176, mR, 210}, s, 22, 700, col, left) }
	para := func(s string, col uint32) { c.text(rect{mL, 218, mR, 340}, s, 14, 400, col, wrap) }
	add := func(l, w int32, s string, k kind, f func()) int32 {
		bs = append(bs, button{r: rect{l, 380, l + w, 422}, text: s, kind: k, click: f})
		return l + w + 12
	}
	switch a.page {
	case pgCheck:
		line("正在查找最新版本"+strings.Repeat(".", int(time.Now().UnixMilli()/400%4)), cDim)
		if a.have != nil {
			add(mL, 150, "直接启动游戏", kNormal, a.play)
		}
	case pgReady:
		a.drawReady(c, line, add, &bs)
	case pgWork:
		a.drawWork(c, line, add)
	case pgDone:
		line("版本 "+a.have.Version, cDim)
		big("安装完成", cGood)
		s := "从桌面或开始菜单启动。\n更新或卸载：打开开始菜单里的“更新或卸载”。"
		if !a.desktop {
			s = strings.Replace(s, "桌面或", "", 1)
		}
		para(s, cText)
		c.text(rect{mL, 274, mR, 350}, a.note, 14, 400, cAcc, wrap)
		add(add(mL, 200, "开始游戏", kPrimary, a.play), 110, "关闭", kNormal, closeWindow)
	case pgError:
		big(a.msg, cBad)
		para(a.note, cText)
		x := add(mL, 150, "重试", kPrimary, a.retry)
		if a.rel == nil || a.phase == "下载" {
			x = add(x, 150, "打开下载页", kNormal, func() { openURL("https://github.com/" + repo + "/releases") })
		}
		if a.rel == nil && a.have != nil {
			add(x, 108, "启动游戏", kNormal, a.play)
		} else if a.rel != nil {
			add(x, 108, "返回", kNormal, a.home)
		}
	case pgRemove:
		line("已安装 "+a.have.Version, cDim)
		big("卸载赤砂行动？", cText)
		para("会删除游戏文件和快捷方式。你的设置和按键会保留。\n\n"+a.dir, cText)
		add(add(mL, 150, "卸载", kPrimary, a.remove), 110, "取消", kNormal, closeWindow)
	case pgRemoved:
		big("已卸载", cGood)
		para(a.note, cText)
		add(mL, 150, "关闭", kPrimary, closeWindow)
	}
	return
}

func (a *app) drawReady(c canvas, line func(string, uint32), add func(int32, int32, string, kind, func()) int32, bs *[]button) {
	r := a.rel
	verb := "安装"
	switch {
	case a.have == nil:
		line(fmt.Sprintf("最新版本 %s  ·  下载 %s", r.Version, mb(r.Size)), cDim)
	case newer(r.Version, a.have.Version):
		verb = "更新"
		how := "下载 " + mb(r.Size)
		if r.Index.URL != "" {
			how = "只下载有变化的部分"
		}
		line(fmt.Sprintf("已安装 %s，有新版本 %s  ·  %s", a.have.Version, r.Version, how), cAcc)
	default:
		verb = ""
		line("已安装 "+a.have.Version+"，是最新版本", cGood)
	}
	c.text(rect{mL, 164, mR, 184}, "安装位置", 13, 400, cDim, left)
	box := rect{mL, 190, mR, 226}
	if a.have == nil {
		box.r = mR - 92
		*bs = append(*bs, button{r: rect{mR - 80, 190, mR, 226}, text: "更改", kind: kNormal, click: a.pick})
	}
	c.fill(box, cDark)
	c.frame(box, cLine)
	c.text(rect{box.l + 12, box.t, box.r - 12, box.b}, a.dir, 14, 400, cText, path)
	if verb != "" {
		*bs = append(*bs,
			button{r: rect{mL, 246, mR, 276}, text: "创建桌面快捷方式", kind: kCheck, on: a.desktop, click: func() { a.set(func() { a.desktop = !a.desktop }) }},
			button{r: rect{mL, 280, mR, 310}, text: "允许局域网联机通过防火墙", kind: kCheck, on: a.lan, click: func() { a.set(func() { a.lan = !a.lan }) }})
		if a.lan && (a.have == nil || !a.have.Firewall) {
			c.text(rect{mL + 28, 310, mR, 330}, "安装结束时，Windows 会请你确认一次", 13, 400, cDim, left)
		}
		x := add(mL, 200, verb, kPrimary, a.install)
		if a.have != nil {
			add(x, 130, "启动游戏", kNormal, a.play)
		}
		return
	}
	x := add(mL, 200, "开始游戏", kPrimary, a.play)
	x = add(x, 110, "重新安装", kNormal, a.install)
	add(x, 86, "卸载", kNormal, a.askRemove)
}

func (a *app) drawWork(c canvas, line func(string, uint32), add func(int32, int32, string, kind, func()) int32) {
	if a.rel != nil {
		line("版本 "+a.rel.Version, cDim)
	}
	f := 0.0
	if a.total > 0 {
		f = float64(a.done) / float64(a.total)
	}
	c.text(rect{mL, 206, mR, 240}, "正在"+strings.TrimPrefix(a.phase, "正在"), 20, 700, cText, left)
	if a.total > 1 {
		c.text(rect{mL, 206, mR, 240}, fmt.Sprintf("%d%%", int(f*100)), 20, 700, cAcc, right)
	}
	c.fill(rect{mL, 250, mR, 260}, cBtn)
	c.fill(rect{mL, 250, mL + int32(f*(mR-mL)), 260}, cAcc)
	if a.phase == "下载" && a.total > 0 {
		s := mb(a.done) + " / " + mb(a.total)
		n := len(a.marks)
		if n > 1 {
			dt := time.Since(a.marks[0].t).Seconds()
			v := float64(a.done-a.marks[0].n) / dt
			switch {
			case dt > 1 && v < 1024:
				s += "  ·  等待网络…"
			case dt > 1:
				s += fmt.Sprintf("  ·  %.1f MB/s  ·  还要%s", v/(1<<20), left2(float64(a.total-a.done)/v))
			}
		}
		c.text(rect{mL, 268, mR, 292}, s, 14, 400, cDim, left)
	}
	if !a.safe && a.cancel != nil {
		cancel := a.cancel
		add(mL, 110, "取消", kNormal, cancel)
	}
}

func left2(s float64) string {
	switch {
	case s < 60:
		return fmt.Sprintf(" %d 秒", int(s)+1)
	case s < 3600:
		return fmt.Sprintf(" %d 分钟", int(s/60)+1)
	}
	return "一小时以上"
}

func (a *app) pick() {
	if p := pickFolder(ui.hwnd); p != "" {
		a.set(func() {
			a.dir = filepath.Clean(gameDir(p))
			a.look()
		})
	}
}
