# 角色与建筑精灵图

## 2026-12-06：乡民、舟梯小队、田地景物与界面追加

`art/`现有48张用户提供的PNG。新增乡民三张、舟载／云梯组四张，余下为树、稻田、盐田、草垛、木柴篮、盐堆、晾谷架、四向木船、木梯及两张UI；原始文件保留。原作者、生成工具和对外发布许可仍以用户补充为准。本轮没有生成新的绘画原图。

| 来源 | 生产资源与接入位置 |
|---|---|
| `art/人物/乡民/` | `assets/art/actors/yongchang_units_01/villager.{png,tres}`；四村劳作、夜间接应及伐木往返代理共用动画和脚底锚点 |
| `art/人物/舟载队/`、`art/人物/云梯组/`、`art/景致/云梯.png` | `assets/art/enemies/yongchang_assault_01/`；六人舟左右行进／登陆、携梯四向、独立架设木梯，左向镜像派生在清单注明 |
| `art/景致/`中的树、田地与生产景物 | `assets/art/scenery/yongchang_scenery_02/`及`assets/art/terrain/yongchang_fields_01/`；按原地图地形和景物占位装配 |
| `art/景致/木质码头素材图集.png` | 新景物清单的`dock_long_horizontal`用于南村、东南村和河口；河口显示中心向南16单位，其他拼件保留可复用 |
| `art/主页/主页图.png` | `assets/art/ui/yongchang_ui_01/main_menu.png`；完整等比显示，真实开始／教程／退出按钮与画中按钮同变换，保留键盘操作 |
| `art/主页/建筑图标UI图.png` | 同目录五种`building_*.png`；替换底栏箭塔、虎蹲炮、拒马、信号塔、兵营图标，价格与交互仍由程序显示 |

新增工具分别为`tools/import_user_units.gd -- --only villager`、`tools/import_assault_art.gd`、`tools/import_ui_art.gd`、`python tools/import_scenery_art.py`。生产资源有源路径、SHA256、裁切边界及处理记录；景物PNG逐字节复制原图并通过AtlasTexture取区，人物／载具只切图和镜像，UI图标清除背景雾层但不重绘。原有九套人物无需重新准备。

田地铺层位于道路之后、墙屋之前，逐格避开道路、桥和非匹配地形；树木保留底部锚点。只移除截图圈出的`EstuaryReeds01`，岸边其他芦苇及码头上方渔网保留。六人小队直接采用自带六人的原画，不重复叠加旧乘员圆点；人数改为其他值时保留原装备与人数表现。载具保护、舟毁溺亡、梯毁释放、分支路径和乘员预设沿用原规则。

乡民是第十套人物，同样只有上下待机及左右行走／劳作动作，沿用现有统一站高。实际输入和画面检查见[工作流](WORKFLOW.md)。

## 2026-12-06：用户提供的人物、虎蹲炮与码头

本轮原图保存在`art/`，以`.gdignore`作为制作源归档，不重复导入或带入运行资源。首批23张PNG（七组人物各三张、虎蹲炮和码头各一张）保留，随后追加敌军弓手和鸟铳手各三张，当时为九组人物27张、连同建筑／码头共29张，最新追加见上节。用户授权整合进游戏；具体作者、生成平台和对外发布许可未提供，来源状态见[素材来源登记](ASSET_SOURCES.md)。此次仅整理、切分和接入原图，不将本批原图归为Codex本轮生成的美术。

人物生产资源放在 `assets/art/actors/yongchang_units_01/`，每组有同名 PNG 图集与 SpriteFrames `.tres`：

| 原图目录 | 原图文件 | 生产资源名 | 游戏对象 |
|---|---|---|---|
| `art/人物/指挥官/` | `四视指挥官.png`、`向左图.png`、`向右弓箭指挥官精灵图.png` | `commander` | 玩家指挥官 |
| `art/人物/弓手/` | `四向弓手精灵图.png`、`向左图.png`、`向右图.png` | `archer` | 我方弓随从 |
| `art/人物/敌军弓手/` | `弓手战士四视图.png`、`向左图.png`、`向右图.png` | `enemy_archer` | 敌军弓手；敌种ID仍为`archer` |
| `art/人物/敌军鸟铳手/` | `四向图.png`、`向左图.png`、`向右图.png` | `matchlock_gunner` | 敌军鸟铳手 |
| `art/人物/长盾手/` | `四姿守卫图.png`、`向左动作图.png`、`向右动作图.png` | `shield` | 兵营长牌手 |
| `art/人物/长枪手/` | `明代村兵四视图角色设定.png`、`向左动作图.png`、`向右动作图.png` | `spear` | 兵营长枪兵 |
| `art/人物/刀手/` | `四向待机图.png`、`左向刀手七帧动作精灵图.png`、`向右行走与挥刀动作.png` | `sword_raider` | 普通持刀敌军 |
| `art/人物/敌军长枪手/` | `四向待机图.png`、`向左攻击图.png`、`向右攻击图.png` | `enemy_spearman` | 敌军长枪手 |
| `art/人物/精锐刀手/` | `四面立姿精灵图.png`、`向左剑术动作图.png`、`向右剑术动作图.png` | `elite_swordsman` | 善刀突击者 |

源动作图按透明轮廓逐帧切分。每张生产图集为 7 列 × 3 行，每帧 320×320。首行为四向待机，第二、三行分别为向左、向右动作，脚底锚点均为 `(160, 288)`。

九套人物共用一条地图比例。SpriteFrames的`render_scales`补偿各行切图差异，表现层乘以`0.50`后目标站立轮廓约高20.25世界单位，相当于0.63格。实际战局玩家／随从根节点为0.65缩放，`UnitVisual.get_render_scale(canvas)`只对纹理再作全局缩放补偿，使它们从原先约13.16恢复到与其他兵种一致的站高。人物根节点、碰撞、血条、战斗数值和动画帧组织不因此改变；图片继续按原脚底锚点绘制。

人物切分工具为 `tools/import_user_units.gd`，源图 SHA256、连通轮廓边界、脚底锚点和逐行缩放记录在 `assets/art/actors/yongchang_units_01/source_manifest.json`。按 alpha ≥ 0.5 提取主体连通轮廓并保留邻近抗锯齿边缘，去除敌军长枪手右向原图的半透明灰白底；不改原图。

工具可用`--only enemy_archer,matchlock_gunner`只更新指定的新来源，增量准备保留原七组PNG、`.tres`及既有清单记录。来源哈希、缩放值与逐行裁切记录以`source_manifest.json`为准，新原图同样保留；勿通过重生成旧七组来调整运行时显示比例。

SpriteFrames 提供 `idle_down/up/left/right`、`walk_left/right` 和 `attack_left/right`。行走使用动作图中间 4 帧并循环，攻击使用末尾 2 帧且不循环。原图没有独立的上下行走或上下攻击动画，不能称已具备全四向动作。

敌我弓手现使用不同图稿，保留原有阵营标记。鸟铳图稿已包含枪身，不再叠画旧程序枪身；枪口火光、烟雾、弹道和装填圈仍由现有远程规则绘制。乡民图稿见上方追加批次，其他没有对应图稿的对象继续沿用原表现。

本轮实机：[九类人物尺寸](media/ranged_units_20261206/standing-lineup.png)、[攻击姿态](media/ranged_units_20261206/attack-lineup.png)、[鸟铳桥头射击](media/ranged_units_20261206/gunner-firing.png)。

虎蹲炮使用 `art/建筑/虎蹲炮.png` 的四个朝向替换炮体，生产纹理为 `assets/art/buildings/yongchang_tiger_01/{up,right,down,left}.png`，现有点火、扇形射击、烟雾和状态反馈继续由游戏绘制。码头使用 `art/景致/木质码头素材图集.png` 的实际拼件，替换默认紧凑图中南村、东南村和河口三处码头装饰。采用的生产拼件为 `assets/art/scenery/yongchang_docks_01/dock_long_horizontal.png`，三处按原footprint宽度等比例显示；河口在本次追加中改为新清单拼件并视觉南移16单位。原图和未采用的转角、木桩等拼件保留；此次不把码头美术反推成新的通行区域或碰撞。

炮和码头的切分工具为 `tools/import_user_structures.gd`，源图 SHA256 与裁剪矩形记录在 `assets/art/buildings/yongchang_tiger_01/extraction.json`。该工具只裁切透明边界，不重绘原图。

复现入口为 **F5 → 开始游戏**。人物移动、攻击和兵营出兵使用现有对象，虎蹲炮在原建造菜单中建造，三处码头仍在既有位置。切图检查、运行画面和未完成事项以本轮 [工作流记录](WORKFLOW.md) 为准，旧矢量素材查看室不代表本批图集已经验收。

## 2026-11-30：程序矢量素材（历史）

2026-11-30，ZCode 按用户要求生成第一版程序化矢量素材：平民与守城士兵的四方向精灵图，以及突出炮台、城门、宗祠和稻田、渔猎、盐田三种村庄。它们是**可直接使用的扁平矢量风**，不是手绘水彩：配色、构图和俯视角度取自用户提供的参考图，由代码生成墨线勾边的插画。接入手册与美术验收仍由 A+B 完成。

## 风格与约束

- 正交俯视 2D，上北下南；左上受光，右下投影。镜像的朝向不翻转光向。
- 逻辑比例 1 格 = 32 单位。素材按 4 倍分辨率出图，在引擎里按 0.25 显示；导入时开启多级贴图，缩小后线稿不发虚。
- 轮廓、配色、线宽和细节密度都是生成器参数，调整后重新生成，全套同步。

## 清单

### 人物：`assets/art/actors/`

| 文件 | 内容 |
|---|---|
| `civilian_indigo_sheet.png` | 靛蓝长衫，发髻 |
| `civilian_ochre_sheet.png` | 土黄短打，头巾，腰带 |
| `civilian_straw_sheet.png` | 灰袍，斗笠，持锄 |
| `civilian_porter_sheet.png` | 短打，扁担挑筐 |
| `soldier_spearman_sheet.png` | 红笠盔、带甲钉的胸甲、红腰带，红缨枪 |
| `soldier_archer_sheet.png` | 皂色盔，背箭筒，持弓 |
| `character_frames.tres` | SpriteFrames，含全部动画 |

- 每张图 7 列 × 4 行，每帧 48×56 逻辑像素（4 倍图上 192×224）。行依次为下、上、左、右；列依次为待机、行走 1–4、动作 1–2。
- 锚点是脚底中心，帧内逻辑坐标 (24, 51)，即 4 倍图上的 (96, 204)。AnimatedSprite2D 设 `centered = false`、`offset = (-96, -204)`、`scale = 0.25`，节点位置就是脚底。
- 动画名为 `<变体>_<动画>_<朝向>`：`idle` 1 帧；`walk` 4 帧、8 fps、循环；`action` 2 帧、5 fps、不循环。平民的 `action` 是抡锄，枪兵是突刺，弓兵是拉弓与放箭。
- 动作帧只有首尾两个姿势，没有中间帧；需要更顺滑时再补。

### 建筑与道具：`assets/art/buildings/`、`assets/art/props/`

| 类别 | 文件 |
|---|---|
| 民居 | `house_gray_tile_96x64`、`_back`（门在北侧）、`_awning`；`house_gray_tile_80x64`、`_back`；`shed_thatch_64x48`；`shed_salt_boiling`（带烟囱） |
| 突出炮台 | `bastion_64x64`、`bastion_48x48` |
| 城门（带门楼） | `gate_{south,north,side}_{upper,floor_closed,floor_open}` |
| 城门（无门楼，用于瓮城外门） | `wallgate_south_{upper,floor_closed,floor_open}` |
| 宗祠 | `ancestral_hall`（正堂）、`ancestral_wing`（厢房）、`flag_platform`（旗台）、`ancestral_complex`（160×256 整院） |
| 村庄 | `village_paddy`、`village_fisher`、`village_salt`，各为 352×256 的合成图 |
| 树木 | `tree_broadleaf`、`tree_broadleaf_small`、`tree_cypress`、`tree_willow`、`tree_bamboo` |
| 生产道具 | `haystack`、`straw_rack`、`salt_stack`、`boat`、`dock_36x60`、`dock_80x24`、`net_rack`、`fish_rack`、`baskets` |
| 地面砖（32×32 无缝） | `tile_paddy_flooded`、`tile_paddy_green`、`tile_paddy_gold`、`tile_vegetable`、`tile_salt_pan`、`tile_salt_dry` |

## 放置方式

`data/art/sprites.json` 由生成器写出，记录每张图的占地、图片尺寸和锚点，接入时不需要手量。

- 建筑与道具的锚点是占地的**前沿中点**。Sprite2D 设 `centered = false`、`offset = -anchor`、`scale = 0.25`，节点位置放在占地南边中点，即可与碰撞和禁建格对齐。
- 地面砖的锚点是左上角。
- 城门分三层：`floor_*` 画在角色之下，`upper` 画在角色之上。同一组的画布和锚点完全一致，直接叠放；`upper` 遮住门洞里角色的上半身，门洞本身保持透明。`side` 一组通用于东、西门，西门把 `floor_*` 水平翻转即可。
- 带正立面的建筑默认朝南。朝北的民居用 `_back` 版本；东西向的房屋没有单独制作。

## 重新生成

```bash
"<Godot 可执行文件>" --headless --path . --script res://tools/bake_art_sprites.gd
```

- 生成器在 `tools/art/`：`svg_canvas.gd` 负责写 SVG，`figure_artist.gd` 画人物，`building_artist.gd` 画建筑，`prop_artist.gd` 画道具与村庄。`tools/bake_art_sprites.gd` 维护素材清单，并输出 PNG、`character_frames.tres`、`sprites.json` 和开启多级贴图的 `.import` 描述。
- 生成后跑一次 `tools/check.ps1` 完成导入；其中 `tests/test_art_sprites.gd` 核对帧区域、尺寸、锚点、多级贴图和城门叠层。
- 生成器不依赖 Python、Node.js 或联网。已存在的 `.import` 只改多级贴图开关，保留 uid。

## 查看

在 Godot 里打开 `scenes/dev/art_lab.tscn` 按 F6：全部动画按朝向播放，建筑和道具摆在 32 格网格上并画出占地，城门按分层方式叠放并让角色站在门洞里。WASD 或方向键平移，滚轮缩放。它是检查工具，不是入口，F5 的主场景没有变。

实机截图：[人物](media/art_sprites_20261130/lab_characters.png)、[建筑与道具](media/art_sprites_20261130/lab_sprites.png)、[城门分层](media/art_sprites_20261130/lab_gates.png)。

## 已知边界

- 扁平矢量风与手绘参考图相比缺少笔触、水彩晕染和细节密度。要提升观感，可以在帧布局和锚点不变的前提下逐帧重绘。
- 村庄合成图自带地面，适合直接摆放；要与紧凑地图的地形严丝合缝时，用单体房屋和道具自行拼放。
- 盐田画成“卤水田 + 结盐田”，煎盐棚按煎盐传统画烟囱；形制是示意，不声称复原 1560 年的具体做法。匾额留空，未写入文字。
- 素材提交 `56bd5ca` / `d0ec5df` 没有改动玩法脚本、场景或地图；以下小样接入发生在该批素材提交之后。

## 首个游戏内小样

2026-11-30 曾将本批矢量素材试接到 `Villager_SouthEast_1` 和 `GateEast`；用户要求撤下该版后，已移除这次矢量试接、通道裁切 shader 和旧整合检查。上述源素材、生成器与 F6 查看室保留，当前没有把本批人物/城门图接到游戏运行对象。

2026-12-01 后续手绘位图试铺也按用户要求撤回，当时F5恢复程序灰盒，F7试铺定位和相关整合检查已移除；用户参考图保留供后续美术方向讨论。旧小样1618项及手绘试铺1616项均为历史结果，不作为当前版本验收。
