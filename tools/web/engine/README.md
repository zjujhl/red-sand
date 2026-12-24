# 网页版引擎

`web/engine/` 里的 `red-sand.js` 和 `red-sand.wasm.gz` 是 Godot 4.6.1（MIT 许可）的网页导出模板，
源码打上本目录的 `engine.patch` 后由 `build.sh` 编译得到。

为什么不用官方模板：网页只能用 Godot 的“兼容”渲染器，它与 Windows 版的 Forward+ 有几处算法不同，画面会明显偏艳、偏平。补丁把它们改成一致：

- 材质与贴图在线性空间计算（官方在 sRGB 空间计算）
- 色调映射、辉光、调色在后处理里做，顺序与 Forward+ 相同；FXAA
- 环境光遮蔽换成与 Forward+ 同源的算法，并且主要压暗环境光
- 体积雾：Windows 版“高”画质的体积雾与光束，同一套光照模型，改为半分辨率逐像素步进
- 太阳阴影带距离相关的半影；每个像素只采样需要的那一级阴影
- 鼠标锁定、文件装载走 `web/src/loader.js`，去掉用不到的模块

升级 Godot 时：重新对照补丁、编译，再用 `tests/shots.gd` 的 `set=spots` 与 Windows 版逐机位比较。
