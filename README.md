# 赤砂行动（Red Sand）

一款 5v5 爆破模式的第一人称射击游戏，可以单机打机器人，也可以和朋友在局域网里联机（最多 10 人）。用 Godot 4.6.1 制作，玩法致敬经典战术射击，地图、音效和名称为原创；人物、武器和场景材质基于公开授权素材制作，来源见 [CREDITS.md](CREDITS.md)。

![赤砂小镇](docs/town.jpg)

| 北辰港 | 霜岭镇 |
|---|---|
| ![北辰港](docs/port.jpg) | ![霜岭镇](docs/frost.jpg) |

大战役：最多 50 对 50，过田野、破战壕、进街区（样板）：

![大战役](docs/war.jpg)

小队远征每一关都是一座没去过的镇子，墙还能炸开：

![由种子生成的镇子](docs/towns.jpg)

## 网页版

**直接玩：<https://zjujhl.github.io/red-sand/>**（电脑上的 Chrome 或 Edge）。

- 内容和 Windows 版相同，画面与声音按 Windows 版逐处调齐。第一次打开要下载约 50 MB，进游戏后会在后台再下约 45 MB 更清晰的贴图；以后都从浏览器缓存读取；其他地图选到时才下载。
- **单文件版**：在[发布页](https://github.com/zjujhl/red-sand/releases)下载 `RedSand-版本号.html`（约 200 MB），双击用浏览器打开。单机不需要联网。
- 联机用邀请码：一人“联机对战 → 创建房间 → 邀请朋友”，把邀请链接发给朋友；朋友打开后几秒内就会得到回应码（不用等游戏下载完），发回来，房主粘贴即连上。每位朋友用一张邀请，可以同时发出几张，慢慢传也没关系。两台电脑直接相连，不经过服务器；邀请码里有网络地址，请只发给认识的人。少数网络之间（部分公司网、手机热点）无法直连。只能和网页版一起玩，双方版本要相同。
- 帧率低时在“设置 → 画面”里先降渲染分辨率，再降画质；并确认浏览器开着“图形加速”。还是卡的话，在同一页做一次“画面测试”，再点“复制性能报告”，贴到[问题反馈](https://github.com/zjujhl/red-sand/issues)里。
- 需要键盘和鼠标，暂不支持手机和平板。

## Windows 版：下载与安装

在[发布页](https://github.com/zjujhl/red-sand/releases)下载，二选一（需要 64 位 Windows 10/11）：

- **RedSand-Setup.exe（推荐）**：约 8 MB 的联网安装程序。自动从发布页下载最新版（约 300 MB，断线会接着下）、核对 SHA-256、安装并建好快捷方式，不需要管理员权限。以后更新或卸载，打开开始菜单里的“更新或卸载”；更新只下载有变化的部分，不行时自动改为完整下载。
- **RedSand-版本号-windows.zip**：解压后双击 `RedSand.exe`。

安装程序和游戏都没有代码签名，Windows 提示“已保护你的电脑”时，点“更多信息 → 仍要运行”。

勾选“允许局域网联机通过防火墙”时，会请求一次管理员权限，添加名为 `RedSand LAN` 的入站规则：只放行这个游戏、只限本地子网、只限 UDP 24680–24692；卸载时一并移除。

网络连不上 GitHub 时，可以把别人下载好的 zip 和安装程序放在同一个文件夹：只要能查到版本信息，就会直接用这个 zip，不再下载。

## 玩法

- 进攻方在 A 或 B 包点安放炸药包（40 秒引爆），防守方阻止或拆除。
- 默认先赢 13 回合获胜，第 12 回合后攻守互换，12:12 进入加时；也可以选先赢 5、7 或 9 回合的短局。
- 双耳立体声：戴耳机可以听出前后、左右和上下，隔墙变闷、室内有回声、远处枪声音色不同；用音箱时可在设置里切换。
- 打中、爆头、击杀有提示音和准星标记（可在设置里关闭）；阵亡后显示对手、武器、距离和互相造成的伤害。
- 第一次玩可以点主菜单的“新手试玩”：一场简单的短局，边玩边提示操作。
- “大战役”（样板，测试中）：最多 50 对 50。地图分成一块块阵地，小地图上的黄线是战线；你是一班班长，带七个人，别的班自己打。阵亡后随下一批援兵上来，兵力打光就输，拿下指挥部就赢。被机枪扫射会抬不起头。人数可以在开始页调；网页版默认每边 25 人。
- “一镇一夜”（小队远征的一种，测试中）：四人小队在一座大镇子里打一整夜，中间不读图。电台、军火库、俘虏营、配电房、指挥部先打哪处自己定，前面做的事影响后面；天越来越黑，还会停电、堵撤离点。
- 精彩回放：每一关打完自动放一遍最精彩的一击，跟拍加慢动作，镜头不穿墙；联机时大家看同一段，按空格跳过，设置里能关。
- “小队远征”（测试中）：四人小队连打五关，以少打多。每关之前从两条路里挑一条（突袭、死守、拆弹、伏击、搜刮、营救），出发前选专长和武器，每关之后给自己挑强化，同一种打法凑够两三样还有额外好处；打到一半退出，下次可以接着打。路上会碰到通讯兵、猎手和盾兵，各有各的打法；最后一关的指挥官出发时就公布，前几关打得好能先削弱他。倒下的人 25 秒内能救，救不回来就不再回来，没赶上撤离的会被俘、以后还有机会救。可以一个人带三名机器人，也可以 2–4 个朋友一起打。
- 远征的每一关都是一座没去过的镇子：由种子现场生成，沙漠和雪山两种，六种建筑样式、早中晚三种天色。小地图上的橙色短杠是能炸开的墙。
- 远征的敌人会找掩体、互相掩护、绕侧、凑齐人再压上来，要做什么会喊出来，也有字幕。
- “每日远征”：每天一局，所有人的路线、敌情和指挥官都一样，第一次的成绩算数；打完复制成绩码发给朋友就能比分。成绩码只防抄错，不防作假。
- 远征里会碰到“夜间行动”：谁都看不远，手电和枪火会暴露位置。
- 打赢小队远征会解锁“加码”，一共五级，越往上敌人越难缠。
- 每回合开始可在出生点按 `B` 购买武器、护甲、投掷物；菜单里按 `R` 重复上次购买。
- 三张地图：沙漠小镇“赤砂小镇”，晨雾货运码头“北辰港”，夕阳下的雪山小镇“霜岭镇”。
- 投掷物：闪光弹、烟雾弹、高爆手雷，以及能封路的燃烧瓶（进攻方）和燃烧弹（防守方）；烟雾可以把火压灭。
- 可以用 F1–F5 指挥机器人队友；阵亡后可以接管还活着的队友继续打。
- 死亡竞赛：限时 5 / 10 / 15 分钟，阵亡 2 秒后重生，武器免费且随时可换，击杀最多者获胜。
- 训练场：弹药和资金无限，靶子可静止或移动，命中显示伤害数字。
- 机器人有简单、普通、困难三档，会选点、集结、扔投掷物、听声、回防、拆包、保枪和存钱，也会在无线电里说明打法、报敌人位置。你带炸药包时队友会跟着你。
- “生涯与挑战”记录累计战绩、个人纪录和 24 项挑战，数据只存在本机；用存档码可以备份，或在网页版与 Windows 版之间搬运。

## 局域网联机（Windows 版）

1. 一人点“局域网联机 → 创建房间”，选地图、模式和机器人。第一次会弹出 Windows 防火墙提示，请允许。
2. 同一网络的其他人打开“局域网联机”，点列表里的房间加入；搜不到时手动输入房主页面上显示的 IP。
3. 选边、准备，房主点“开始对局”。比赛开始后仍可加入；有人离开时由机器人接替。
4. 想一起打远征，把模式选成“小队远征”（最多 4 人），各自挑一个位置再出发；专长、武器和强化各挑各的，下一条路由大家投票。

所有人的游戏版本必须一致。房主电脑运行全部规则，关闭房间后比赛结束。按 `Y` 聊天。用到的端口：UDP 24680–24684（对局）、24690–24692（搜索房间）。

## 赛后数据

比赛结束后可查看计分板和“我的数据”：综合评分、每回合伤害、命中率、爆头率、各武器表现和每回合胜负。

默认按键如下，可以在“设置 → 按键”里全部改掉（每个动作最多两个键，支持鼠标侧键）：

| 按键 | 作用 | 按键 | 作用 |
|---|---|---|---|
| W A S D | 移动 | R | 换弹 |
| 空格 | 跳跃 | E | 拆包 / 捡枪 |
| Shift | 静步 | B | 购买菜单 |
| Ctrl 或 C（网页版为 C） | 蹲下 | G | 丢弃 |
| 鼠标左键 | 开火 / 投掷 / 安放 | 1–5、滚轮 | 切换武器 |
| 鼠标右键 | 开镜 / 重击 / 轻抛 | Q | 上一把武器 |
| Tab | 计分板 | Esc | 暂停 |
| F1 | 队友跟我来 | F2 / F3 | 队友去 A / B 点 |
| F4 | 队友原地防守 | F5 | 队友自由行动 |
| 远征中 F2 | 队员去守准星指的地方 | 远征中按住 E | 救人、拆弹、开补给箱、松绑 |
| F | 远征道具：遥控炸药（再按一次引爆） | V | 远征道具：侦察无人机 |
| X | 远征道具：迫击炮 | Z | 远征道具：同步开火 |
| T | 远征道具：诱饵 | 远征中 Tab | 小队情况与强化说明 |
| L | 远征天黑时开关手电 | 一镇一夜里 B | 挑强化 |
| 阵亡后 E | 接管正在观看的机器人队友 | Y | 联机聊天 |

## 从源码运行

安装 [Godot 4.6.1](https://godotengine.org/download)，导入本目录的 `project.godot`，按 F5。

导出 Windows 版（需先在编辑器里安装导出模板）：

```bash
godot --headless --path . --export-release Windows build/RedSand/RedSand.exe
```

生成网页版（需要 python3 的 numpy 与 Pillow，以及 vorbis-tools 里的 oggenc）：

```bash
sh tools/web/make.sh
```

## 发布新版本

1. 改 `project.godot` 里的 `config/version`，并在 `CHANGELOG.md` 写上同名的一节。
2. 推送到 `main`。GitHub Actions（`.github/workflows/release.yml`）会测试、导出、打包，自动发布 Release 并更新网页；版本已经发布过就不会重复发布，只改脚本时也会跑一遍测试。

本地打包用 `tools/release/pack.sh`。

## 代码结构

| 文件 | 内容 |
|---|---|
| `scripts/weapons.gd` | 武器数值、后坐力弹道。调平衡先看这里 |
| `scripts/character.gd` | 移动、射击、装备，玩家和机器人共用 |
| `scripts/cmd.gd` | 每帧操作输入。玩家和机器人都只产生它，联机时同步的也是它 |
| `scripts/game.gd` | 回合、经济、炸药包、伤害 |
| `scripts/bot.gd`、`team_brain.gd` | 机器人个体行为、队伍战术 |
| `scripts/map.gd`、`maps/` | 地图几何、灯光、导航、战术点位（每张图一个子类） |
| `scripts/human_rig.gd`、`character_model.gd` | 人物骨骼姿势与动作（全部由代码驱动） |
| `scripts/weapon_model.gd`、`viewmodel.gd` | 武器模型、第一人称手臂 |
| `scripts/dummy.gd` | 训练场靶子 |
| `scripts/settings.gd` | 设置存档与按键绑定 |
| `scripts/stats.gd`、`stats_view.gd` | 个人数据统计与赛后页面 |
| `scripts/expedition.gd`、`exp_game.gd`、`exp_jobs.gd`、`exp_gear.gd`、`exp_brain.gd`、`exp_state.gd`、`exp_hud.gd`、`exp_page.gd` | 小队远征：队伍与路线、关卡规则、各种任务、道具、双方行动、各台机器共用的状态、局内界面、菜单页 |
| `scripts/exp_town.gd`、`exp_pick.gd` | 一镇一夜：五处要地、守军上下场、警报消退、天色、意外、存档；局内挑强化 |
| `scripts/recorder.gd`、`replay.gd`、`replay_cam.gd`、`replay_view.gd` | 精彩回放：录像与挑选、照录像重演、找不穿墙的机位、播放画面 |
| `scripts/exp_tactics.gd` | 小队远征的敌人交火时怎么打：掩体、压制、绕侧、集合、炸墙、后撤 |
| `scripts/maps/plan.gd`、`gen.gd`、`gen_frost.gd`、`town_kit.gd`、`seeds.gd` | 由种子生成的镇子：布局、搭建、合格名单 |
| `scripts/career.gd`、`career_view.gd` | 生涯存档、挑战、存档码 |
| `scripts/hints.gd` | 新手试玩的操作提示 |
| `scripts/net.gd` | 联机：搜索房间、连接、房间状态、收发 |
| `scripts/net_host.gd`、`net_control.gd` | 房主：执行远程玩家的命令，发送快照与事件，延迟补偿 |
| `scripts/net_game.gd` | 加入者：本地预测与纠正、其他角色插值、播放事件 |
| `scripts/hud.gd`、`buy_menu.gd`、`menu.gd` | 界面 |
| `scripts/sfx.gd` | 音效播放：双耳方位、遮挡、混响 |
| `scripts/voice.gd` | 敌人喊话与队员报点：台词、嗓音与间隔 |
| `scripts/death_anim.gd` | 倒下的动作：按中弹部位、武器和地形选择 |
| `scripts/web.gd`、`rtc_peer.gd` | 网页版：按地图下载素材、锁鼠标；邀请码联机的连接 |
| `web/src/` | 网页版的网页部分：加载页、声音、邀请码、素材解压 |
| `web/engine/`、`tools/web/engine/` | 网页版引擎，以及它的补丁和编译脚本 |
| `tools/web/` | 网页版打包：分地图、转贴图格式、生成网址版与单文件版 |
| `tools/gen_sfx.py` | 音效生成 |
| `tools/voice/gen_voice.py` | 敌人与队员的喊话生成（Kokoro 语音合成） |
| `tools/art/build_arms.py`、`solve_grips.py` | 第一人称手臂的生成、每把枪的握姿求解 |
| `tools/installer/` | 联网安装程序（Go）。`tools/installer/build.sh` 生成 `build/RedSand-Setup.exe` |
| `tools/art/` | 人物、武器的减面与烘焙脚本（需要 Blender 的 bpy 模块和原始素材） |
| `tools/gi/` | 地图间接光烘焙。改了太阳、天空或材质底色后要重跑 `tools/gi/bake.sh` |

## 测试

```bash
godot --headless --path . res://tests/unit.tscn -- map=port        # 规则
godot --headless --fixed-fps 64 --path . res://tests/play.tscn     # 模拟真人按键走完整流程
godot --headless --fixed-fps 64 --path . res://tests/coop.tscn -- map=port   # 队友指令与训练场
godot --headless --fixed-fps 64 --path . res://tests/dm.tscn -- map=port secs=60     # 死亡竞赛、统计、按键绑定
godot --headless --path . res://tests/audio.tscn                   # 空间音频：录下混音结果，测量方位、遮挡、混响
godot --headless --path . res://tests/ui.tscn                      # 菜单、改键、结算流程
godot --headless --fixed-fps 64 --path . res://tests/hud.tscn       # 对局里的字有没有叠住、过时（加 -- shots=目录 截图）
godot --headless --fixed-fps 64 --path . res://tests/squad.tscn -- map=port   # 队友沟通、跟随、回防、保枪、守包
godot --headless --fixed-fps 64 --path . res://tests/exped.tscn                 # 小队远征的规则；加 -- flow 走一遍界面，加 -- sim=10 diff=1 让机器人自己打，再加 kind=ambush at=2 只打某一种任务，加 town 打一镇一夜
godot --headless --path . res://tests/career.tscn                  # 生涯存档与挑战、新手试玩、一键重买
godot --headless --path . res://tests/hitbox.tscn                  # 命中盒与模型是否对齐
tests/net.sh rules 2 lag=30 jit=15 loss=0.03                       # 联机：1 房主 + 2 加入者走完整流程（可模拟延迟、抖动、丢包）
godot --headless --fixed-fps 64 --path . res://tests/replay.tscn -- map=town secs=130      # 精彩回放：重演得准不准、镜头进不进墙；exp 或 town 换成远征
tests/net.sh exp 2 part=1 lag=40                                   # 联机：一起打远征（part=1 救人、接管、投票、重连；part=2 后三关与总结；part=3 真打；part=4 营救、搜刮和道具；part=5 一镇一夜）
tests/net.sh late 2                                                # 联机：比赛开始后加入
tests/net.sh rejoin 2                                              # 联机：掉线重连回原位、快速重进、移出玩家
tests/net.sh dm 2 secs=45 map=port                                 # 联机：预测、插值、命中判定的准确度
MAP=port tests/sims.sh /tmp/sims 10 "1 1" "1 2" "1 3"                       # 机器人对战统计（回合数、"难度 种子"）
(cd tools/installer && go test ./...)                              # 安装程序：断线续传、校验、增量更新、回滚、卸载；REAL=1 时另查真实发布页
node tools/web/smoke.js 网址 版本号 截图.png                        # 网页版：在浏览器里自动开一局（需要 Playwright 与 Chrome）
node tools/web/netsmoke.js 网址 截图目录 30                         # 网页版：两个浏览器走一遍邀请流程，30 秒后才交回回应码
tests/shots.sh /tmp/shots hold hud fight menu range                # 截图（Linux，需要 xvfb）
```

## 许可

第三方素材的作者与许可见 [CREDITS.md](CREDITS.md) 和 [assets/CREDITS_maps.md](assets/CREDITS_maps.md)，游戏内“素材致谢”页面也能看到。

界面字体为 Noto Sans SC 子集，采用 SIL Open Font License，见 `assets/fonts/OFL.txt`。
