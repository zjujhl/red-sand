# 素材致谢与许可

《赤砂行动》的人物、武器和场景使用了下列公开授权的素材，均经过减面、重新展开、重新上色、重新烘焙或拼合，与原作有差异。作者未对本游戏作任何背书。

## 需要署名的素材（CC BY 4.0，https://creativecommons.org/licenses/by/4.0/）

来自 MakeHuman 社区素材库和 OpenGameArt，均有改动（减面、改形、重新上色或只用一部分）。

| 用在哪里 | 原素材 | 作者 | 出处 |
|---|---|---|---|
| 战术背心 | Tactical Vest (male) | Mindfront | http://www.makehumancommunity.org/node/848 |
| 针织帽 | Knitted Hat 01 | Mindfront | http://www.makehumancommunity.org/node/745 |
| 作训帽 | Patrol Cap | Mindfront | http://www.makehumancommunity.org/node/841 |
| 靴子 | Shoes Biker Boots (male) | Mindfront | http://www.makehumancommunity.org/node/624 |
| 连体服、长裤 | Male Coveralls 1 | Elvaerwyn | http://www.makehumancommunity.org/node/2698 |
| 作训上衣（只用模型） | EMT / Rescue team jacket (male) | Elvaerwyn、punkduck | http://www.makehumancommunity.org/node/1953 |
| 面巾 | Bandana mask | culturalibre 改编 | http://www.makehumancommunity.org/node/2483 |
| 面巾的原作 | Bandana Mask | Tactical_Beard | https://sketchfab.com/3d-models/bandana-mask-1d39e7ae6b5748acb2ffddf420893f5a |
| 防毒面具 | Gas mask | Mathias_Gredal 改编 | http://www.makehumancommunity.org/node/2715 |
| 防毒面具的原作 | Russian GP-5 Gas Mask (Filter Damaged) | MattMakesSwords | https://sketchfab.com/3d-models/russian-gp-5-gas-mask-filter-damaged-a4cea22eddbf4e3fa7dd8d622642e635 |
| U45 手枪 | M1911A1 | JALdMIC | http://www.makehumancommunity.org/node/3004 |
| C9 冲锋枪（枪管加长、弹匣改短、贴图转换） | Bullpup Submachine Gun | Kutejnikov | https://opengameart.org/content/bullpup-submachine-gun |

## 公有领域素材（CC0 1.0，https://creativecommons.org/publicdomain/zero/1.0/ ，无需署名，在此致谢）

### 人物

- 人体基础模型、骨架、皮肤、眼睛：MakeHuman 项目与社区 http://www.makehumancommunity.org
- 手套：Gloves short，MargaretToigo http://www.makehumancommunity.org/node/1852
- 布料与皮革纹理：ambientCG Fabric030、Fabric048、Fabric062、Leather026、Leather037 https://ambientcg.com

### 武器（均为 CC0）

| 用在哪里 | 原素材 | 作者 | 出处 |
|---|---|---|---|
| K47 | AKM | LonesomeDucky | https://opengameart.org/content/akm |
| R4 | M4A1 Assault Rifle | nisu | https://opengameart.org/content/m4a1-assault-rifle |
| N96 | Bolt Action Rifle 7.62 | Mateusz Sadek | https://polyhaven.com/a/bolt_action_rifle_7_62 |
| N96 的瞄准镜 | Rifle Scope | LonesomeDucky | https://opengameart.org/content/rifle-scope |
| G9 | Service Pistol | Mateusz Sadek | https://polyhaven.com/a/service_pistol |
| 沙鹰 Hawk | Desert Eagle | SirDraco65 | https://opengameart.org/content/desert-eagle-0 |
| V10，以及消音器 | Micro Uzi | tamilami | https://opengameart.org/content/micro-uzi-untextured |
| S12 | Benelli M1 | Jean PFP | https://opengameart.org/content/benelli-m1 |
| 手雷 | Mk2 Grenade | LonesomeDucky | https://opengameart.org/content/mk2-grenade |
| 闪光弹、烟雾弹、燃烧弹 | High Poly Grenades | locarem | https://opengameart.org/content/high-poly-grenades-flashbang-frag-grenade-smoke-grenade-no-textures |
| 刀 | M9 Knife PBR | khairul169 | https://opengameart.org/content/m9-knife-pbr |
| 炸药包 | Plastic Bomb Pack | Yughues | https://opengameart.org/content/plastic-bomb-pack |
| 燃烧瓶的瓶身 | Wine Bottles 01 | Rico Cilliers、Jurita Burger | https://polyhaven.com/a/wine_bottles_01 |

### 场景

场景材质、道具与天空的逐项清单见 `assets/CREDITS_maps.md`。

## 字体与引擎

- 界面字体：Noto Sans SC 子集，SIL Open Font License 1.1，见 `assets/fonts/OFL.txt`
- 引擎：Godot Engine，MIT 许可 https://godotengine.org/license ；引擎及其内含组件的许可全文见游戏文件夹里的“第三方许可.txt”
- 安装程序：使用 Go 语言标准库与 golang.org/x/sys，BSD 3-Clause 许可，全文同上
- 音效由本项目的 `tools/gen_sfx.py` 合成
- 敌人与队员的喊话由 `tools/voice/gen_voice.py` 用开源语音合成模型 [Kokoro-82M-v1.1-zh](https://huggingface.co/hexgrad/Kokoro-82M-v1.1-zh)（Apache-2.0）生成并处理，不是真人录音
