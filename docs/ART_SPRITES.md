# 角色与建筑精灵图 v0.2

2026-11-30，ZCode 按用户要求生成第一版程序化矢量素材：平民与守城士兵的四方向精灵图，以及突出炮台、城门、宗祠和稻田、渔猎、盐田三种村庄。**2026-12-01 按用户提供的第二张参考图（Gemini 生成的素材设定图，文件在工作区根目录、不入库）整体改版为 v0.2**：配色转向图中的土黄布衣、暗铁扎甲与深青屋顶，人物收瘦约半头，士兵改为长枪与腰刀两类（原弓手移除），敌台改为石砌台座上加木构楼屋的塔形，新增帆式风车与篱笆，屋顶正脊加分段脊饰。它们是**可直接使用的扁平矢量风**，不是手绘水彩：配色、构图和俯视角度取自用户参考图，由代码生成墨线勾边的插画。接入手册与美术验收仍由 A+B 完成。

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
| `soldier_spearman_sheet.png` | 铁盔红缨、暗铁扎甲、红腰带，红缨枪 |
| `soldier_swordsman_sheet.png` | 铁盔红缨、暗铁扎甲，腰刀（收刀/举刀/劈砍） |
| `wokou_raider_sheet.png` | 倭寇：玄色短打、头巾、腰刀，无甲无缨，与守军明显区分 |
| `character_frames.tres` | SpriteFrames，含全部动画 |

- 每张图 7 列 × 4 行，每帧 48×56 逻辑像素（4 倍图上 192×224）。行依次为下、上、左、右；列依次为待机、行走 1–4、动作 1–2。
- 锚点是脚底中心，帧内逻辑坐标 (24, 51)，即 4 倍图上的 (96, 204)。AnimatedSprite2D 设 `centered = false`、`offset = (-96, -204)`、`scale = 0.25`，节点位置就是脚底。
- 动画名为 `<变体>_<动画>_<朝向>`：`idle` 1 帧；`walk` 4 帧、8 fps、循环；`action` 2 帧、5 fps、不循环。平民的 `action` 是抡锄，枪兵是突刺，刀兵是举刀与劈砍。
- 动作帧只有首尾两个姿势，没有中间帧；需要更顺滑时再补。

### 建筑与道具：`assets/art/buildings/`、`assets/art/props/`

| 类别 | 文件 |
|---|---|
| 民居 | `house_gray_tile_96x64`、`_back`（门在北侧）、`_awning`；`house_gray_tile_80x64`、`_back`；`shed_thatch_64x48`；`shed_salt_boiling`（带烟囱） |
| 突出炮台 | `bastion_64x64`、`bastion_48x48`：石砌台座、铺石台面、垛口、弩床与号旗，台座上是奶油墙面配朱红格扇的木构楼屋和深青瓦攒尖顶 |
| 自建设施 | `arrow_tower`（石基木楼箭塔）、`signal_tower`（信号旗杆与火盆）、`outpost_tower`（茅草瞭望棚与青旗）、`barricade`（交叉拒马与蒺藜刺，原型见战斗原型文档） |
| 城墙条带 | `tile_wall_h`、`tile_wall_v`（32 单位石砌条带，横竖各一，带垛口压顶），由地图叠层按布局 JSON 平铺填充 |
| 城门（带门楼） | `gate_{south,north,side}_{upper,floor_closed,floor_open}` |
| 城门（无门楼，用于瓮城外门） | `wallgate_south_{upper,floor_closed,floor_open}` |
| 宗祠 | `ancestral_hall`（正堂）、`ancestral_wing`（厢房）、`flag_platform`（旗台）、`ancestral_complex`（160×256 整院） |
| 村庄 | `village_paddy`、`village_fisher`、`village_salt`，各为 352×256 的合成图；盐田村含帆式风车，稻田与渔猎村含篱笆 |
| 树木 | `tree_broadleaf`、`tree_broadleaf_small`、`tree_cypress`、`tree_willow`、`tree_bamboo` |
| 生产道具 | `haystack`、`straw_rack`、`salt_stack`、`boat`、`dock_36x60`、`dock_80x24`、`net_rack`、`fish_rack`、`baskets`、`windmill`（帆式翻车风车）、`fence_32` |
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

## 运行时接入（2026-12-01）

素材已接进 F5 入口的紧凑地图：

- **地图叠层**：`tools/bake_art_map_overlay.gd` 读取紧凑布局 JSON 与素材清单，烘焙独立视觉子场景 `scenes/levels/yongchang_art_overlay.tscn`（房屋、敌台、宗祠整院、道具、树、多边形田地的 UV 平铺地砖，以及按墙体段平铺的石砌条带）。入口 `yongchang_map_lab.gd` 在紧凑图上挂载它并隐藏灰盒的 `Villages`、`RefugeCore/Structures` 与整组 `Fortifications`；`TerrainMask`、`Collisions`、`Routes`、`Markers` 与灰盒水面、道路保持原样。
- **角色**：玩家（刀兵）与随从（枪兵）由 `player_controller.gd`/`follower.gd` 挂 AnimatedSprite2D，按移动方向播 idle/walk；乡民由 `villager.gd` 按村分配变体（北村持锄、南村挑担、东北村靛蓝、东南村短打），待机/行走/等待/收容/死亡用染色区分；倭寇敌军由 `route_enemy.gd` 播 `wokou_raider`，受击闪白保留。血条全部保留在角色脚本绘制。
- **城门**：`gate_controller.gd` 按 `gate_id` 装三层素材（地面层在角色之下、门楼在角色之上，西门水平镜像），开门/关门/破损切换地面层纹理；耐久条保留。
- **自建设施与驻军**：`DefenseBuilding._ready` 按 `tower_kind` 挂对应精灵（箭塔/信号塔/哨站/拒马），`PlatformBattery` 保持 `draw_body = false` 读取叠层里的敌台素材；射程环、驻军蓝点与耐久条保留。
- **结局结算画面**：回合进入 FINISHED 时入口弹出结算面板——核心被毁显示“失守”，第五夜按收容人数显示“胜利（满 8 人）”或“守城完成（接应不足）”，附收容/损失统计与“再开一局”按钮。

**仍在灰盒的部分**：水面、道路、桥梁、地表底色（无对应素材）；玩家自建预览与落位表现不变。角色与建筑之间暂无 Y-sort 遮挡（角色总是画在房屋之上），样段阶段再按地图说明约定排序范围。

实机截图：[全图](media/art_integration_20261201/game_overview.png)、[东村](media/art_integration_20261201/game_east_village.png)、[东门](media/art_integration_20261201/game_gate_east.png)、[宗祠](media/art_integration_20261201/game_refuge.png)、[石墙](media/art_completion_20261201/demo_wall_close.png)、[夜间倭寇](media/art_completion_20261201/demo_night.png)、[结算画面](media/art_completion_20261201/demo_end2.png)。

## 查看

在 Godot 里打开 `scenes/dev/art_lab.tscn` 按 F6：全部动画按朝向播放，建筑和道具摆在 32 格网格上并画出占地，城门按分层方式叠放并让角色站在门洞里。WASD 或方向键平移，滚轮缩放。它是检查工具，不是入口，F5 的主场景没有变。

素材架截图：[人物](media/art_sprites_20261201/lab_characters.png)、[建筑与道具](media/art_sprites_20261201/lab_sprites.png)、[城门分层](media/art_sprites_20261201/lab_gates.png)。

## 已知边界

- 扁平矢量风与两张手绘参考图相比缺少笔触、水彩晕染和细节密度；动作帧只有首尾两帧，需要更顺滑时再补。
- 村庄合成图自带地面，适合直接摆放；要与紧凑地图的地形严丝合缝时，用单体房屋和道具自行拼放。
- 盐田画成“卤水田 + 结盐田”，帆式风车按传统翻车意象绘制；形制是示意，不声称复原 1560 年的具体做法。匾额留空，未写入文字。
- 士兵只有长枪与腰刀两类；守城设施里的弓弩由建筑自身表现，角色不再持弓。
- 本轮没有改动任何玩法脚本、场景或地图，也没有把这些素材接入游戏：角色和建筑在游戏里仍是程序占位绘制。
