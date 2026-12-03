# 角色与建筑精灵图 v0.1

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

2026-12-01 后续手绘位图试铺也按用户要求撤回，当前F5已恢复程序灰盒，F7试铺定位和相关整合检查已移除；用户参考图保留供后续美术方向讨论。旧小样1618项及手绘试铺1616项均为历史结果，不作为当前版本验收。
