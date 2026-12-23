# 赤砂行动（Red Sand）

一款 5v5 爆破模式的单机第一人称射击游戏，对手和队友都是机器人。用 Godot 4.6.1 制作，玩法致敬经典战术射击，地图、模型、音效和名称全部原创。

## 玩法

- 进攻方在 A 或 B 包点安放炸药包（40 秒引爆），防守方阻止或拆除。
- 先赢 13 回合获胜，第 12 回合后攻守互换，12:12 进入加时。
- 每回合开始可在出生点按 `B` 购买武器、护甲、投掷物。
- 机器人有简单、普通、困难三档，会选点、集结、扔投掷物、听声、回防、拆包和存钱。

| 按键 | 作用 | 按键 | 作用 |
|---|---|---|---|
| W A S D | 移动 | R | 换弹 |
| 空格 | 跳跃 | E | 拆包 / 捡枪 |
| Shift | 静步 | B | 购买菜单 |
| Ctrl 或 C | 蹲下 | G | 丢弃 |
| 鼠标左键 | 开火 / 投掷 / 安放 | 1–5、滚轮 | 切换武器 |
| 鼠标右键 | 开镜 / 重击 / 轻抛 | Q | 上一把武器 |
| Tab | 计分板 | Esc | 暂停 |

## 从源码运行

安装 [Godot 4.6.1](https://godotengine.org/download)，导入本目录的 `project.godot`，按 F5。

导出 Windows 版（需先在编辑器里安装导出模板）：

```bash
godot --headless --path . --export-release Windows build/RedSand/RedSand.exe
```

## 代码结构

| 文件 | 内容 |
|---|---|
| `scripts/weapons.gd` | 武器数值、后坐力弹道。调平衡先看这里 |
| `scripts/character.gd` | 移动、射击、装备，玩家和机器人共用 |
| `scripts/cmd.gd` | 每帧操作输入。玩家和机器人都只产生它，以后做联机时同步它 |
| `scripts/game.gd` | 回合、经济、炸药包、伤害 |
| `scripts/bot.gd`、`team_brain.gd` | 机器人个体行为、队伍战术 |
| `scripts/map.gd` | 地图几何、灯光、导航、战术点位 |
| `scripts/hud.gd`、`buy_menu.gd`、`menu.gd` | 界面 |
| `tools/gen_sfx.py` | 音效生成 |

## 测试

```bash
godot --headless --path . res://tests/unit.tscn                    # 规则
godot --headless --fixed-fps 64 --path . res://tests/play.tscn     # 模拟真人按键走完整流程
tests/sims.sh /tmp/sims 10 "1 1" "1 2" "1 3"                       # 机器人对战统计（回合数、"难度 种子"）
tests/shots.sh /tmp/shots hold hud fight menu views                # 截图（Linux，需要 xvfb）
```

## 许可

界面字体为 Noto Sans SC 子集，采用 SIL Open Font License，见 `assets/fonts/OFL.txt`。
