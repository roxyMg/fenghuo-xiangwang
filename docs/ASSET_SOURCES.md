# 素材来源登记

由 B 维护，素材接入者补充记录。外部下载、队友提供和 AI 生成的素材在接入时登记，发布前确认使用依据。自制占位几何与程序绘制可按模块合并记录，无需逐个节点列出。

| 项目路径/范围 | 用途/使用范围 | 来源链接或生成工具 | 作者/提供者 | 许可名称、链接或使用依据 | 修改与当前状态 |
|---|---|---|---|---|---|
| 工作区根目录 `Gemini_Generated_Image_plf0yyplf0yyplf0.jfif` | 2026-12-01 美术改版的风格参考（人物与建筑素材设定图），仅用于取色与造型对照 | 用户提供的 Gemini 生成图片，存放在仓库之外，不打包、不入库 | 用户提供 | 仅供参考的内部资料，未再分发 | 2026-12-01 使用；未把图片本身复制进仓库或导出包 |
| `assets/art/actors/` 六张精灵图与 `character_frames.tres` | 平民 4 个变体、守城士兵（长枪/腰刀）2 个变体的四方向待机/行走/动作 | ZCode（GLM-5.4）编写 `tools/bake_art_sprites.gd` 与 `tools/art/figure_artist.gd`，Godot 4.7.2 无头栅格化程序生成的 SVG | 项目内 AI 辅助制作 | 无外部图像、字体或音频；程序生成的矢量图形 | 2026-11-30 生成 v0.1，2026-12-01 按用户第二张参考图改版为 v0.2（铁盔红缨、暗铁扎甲、腰刀替换弓手、收瘦比例）。扁平矢量风，未接入游戏，风格与角色比例待用户和 A/B 验收 |
| `assets/art/buildings/`、`assets/art/props/`、`data/art/sprites.json` | 突出炮台（石台木楼塔）、城门（三层）、宗祠、三种村庄合成图，民居、树木、风车、篱笆等生产道具与 32 单位地砖 | ZCode（GLM-5.4）编写 `tools/art/building_artist.gd`、`prop_artist.gd`、`svg_canvas.gd`，同一烘焙脚本生成 | 项目内 AI 辅助制作 | 无外部图像、字体或音频；程序生成的矢量图形 | 2026-11-30 生成 v0.1（48 张），2026-12-01 改版为 v0.2（50 张：深青屋顶与分段脊饰、奶油墙、朱红门扇、敌台改塔形，新增风车与篱笆）。占地对齐紧凑地图；盐田、风车与煎盐棚形制为示意，待用户验收 |
| `scenes/levels/yongchang_art_overlay.tscn`、`tools/bake_art_map_overlay.gd`、入口/角色/城门/驻军接入改动 | 素材进游戏：紧凑地图美术叠层（含石砌墙体段）、玩家/随从/乡民/倭寇精灵、五道门三层、十二敌台与四类自建设施、结局结算画面 | ZCode（GLM-5.4）编写叠层烘焙工具与接入代码；入口装配与隐藏灰盒视觉组由 `yongchang_map_lab.gd` 完成 | 项目内 AI 辅助制作 | 无新增外部素材；接的是上列程序生成图 | 2026-12-01 接入并补齐：倭寇变体、四类自建设施、横竖墙砖、结算面板。运行时规则、碰撞、路线、禁建仍由灰盒拥有；水面/道路仍灰盒，无 Y-sort 遮挡；平衡与手感待验收 |
| `docs/media/art_sprites_20261130/` 三张截图 | 美术查看室的实机记录 | 本机 Godot 4.7.2 运行 `scenes/dev/art_lab.tscn` 截取 | 项目内制作 | 画面内容为上述程序生成素材 | 2026-11-30 截取并目视检查；不代表已接入游戏 |
| `docs/media/art_sprites_20261201/` 三张截图 | 美术查看室的实机记录 | 本机 Godot 4.7.2 运行 `scenes/dev/art_lab.tscn` 截取 | 项目内制作 | 画面内容为上述程序生成素材 | 2026-12-01 截取并目视检查；不代表已接入游戏 |
| 东侧扩图的盐田/稻田/河口/树林/木埠及实机截图 | 东侧地形识别与玩法灰盒展示 | OpenAI Codex编写布局与Godot原生几何绘制；截图来自本机Godot运行 | 项目内AI辅助制作 | 无新增外部图像/字体/音频，沿用既有系统字体；程序生成的地形与景观 | 2026-11-30按用户选型接入；新增岸线/村外景观为玩法推演，未制作正式手绘地图或声称历史测绘复原 |
| Villager白天劳务动作、作业提示和接应面板 | 四村乡民白天村内往返/停留，夜间才可接应 | OpenAI Codex原生GDScript绘制和移动，复用现有村庄Props/地形 | 项目内AI辅助制作 | 无新增外部图片、字体文件或音频 | 2026-11-30接入；当前为程序占位劳作表现，不增加工料产出，正式角色动画待后续 |
| Follower指令界面、选中圆环/驻守十字、乡民藏屋和随队状态 | RTS选择与命令反馈、村庄昼夜接应状态 | OpenAI Codex原生GDScript与Control绘制，复用现有友军/乡民几何和村屋 | 项目内AI辅助制作 | 无新增外部图片、字体文件或音频 | 2026-11-30接入；藏屋为状态隐藏、出屋为程序移动，非新增人物动画，正式美术与体验待用户验收 |
| `scripts/buildings/barricade.gd` / `scenes/buildings/barricade.tscn`、全墙驻军标记及更新的接应HUD | 拒马架障/血条、十二敌台驻防、宗祠床位收容和等候反馈 | OpenAI Codex 原生程序绘制；复用既有十二敌台及宗祠床位；拒马原型见[《纪效新书》卷十五](https://www.shidianguji.com/book/NGJ892411999026990158521/chapter/1lvmy1pwmaoer) | 项目内 AI 辅助制作 | 无新增外部图像、字体文件或音频；史料用于器具类别参考 | 2026-11-29 接入，未生成或修改正式美术；成本/耐久/阻挡属玩法推演，不声称永昌堡当年具体使用过拒马。用户试玩与正式美术待验收 |
| `scripts/actors/villager.gd` / `scenes/actors/villager.tscn` 与接应HUD | 四村12名非战斗乡民、等候/撤离/安全/死亡颜色和入堡统计 | OpenAI Codex 编写 Godot 程序几何与 Control 界面，读取既有地图元数据 | 项目内 AI 辅助制作 | 无新增外部图片、字体文件或音频；程序占位几何 | 2026-11-29 接入接应闭环；黄色乡民与蓝色随从区别显示，身份与伤害接口独立，正式美术与体验待用户验收 |
| `docs/media/art_direction_20261129/yongchang_east_2d.png`、`yongchang_east_25d.png` | 永昌堡东门瓮城美术方向预览：2D 图作为已选定风格参考，2.5D 图保留作方向对照 | 2D：LibTV / Lib Image 2.6 Pro（`lib-image-2.6-s`），[生成画布](https://www.liblib.tv/canvas?projectId=6c06aeff5d824316a610d1e037435d45&spaceId=17932103)；2.5D：OpenAI 内置 ImageGen，具体模型版本未返回 | 用户提出对比需求，Codex 根据现有项目文档编排并生成 | 用户已明确允许将布局与美术文字描述发送至 LibTV；当前为 AI 生成概念参考，正式素材采用及发布使用依据由 A+B 后续核对 | 2026-11-29 生成两张位图，已目视核对，用户随后确认采用手绘俯视 2D 方向。LibTV 第二张因算力不足未受理，2.5D 改用内置工具完成；未修图、未接入运行资源。两图布局与细节有差异，门桥尺寸、通路及遮挡须按实际地图校准，不作为历史复原或游戏实机截图 |
| `scripts/buildings/gate_controller.gd`、哨站图形、角色血条及 `scripts/dev/combat_debug_panel.gd` | 五道门开合/耐久占位、前沿侦察标记和 F2 开发界面 | OpenAI Codex 编写 Godot 原生绘制与 Control UI | 项目内 AI 辅助制作 | 项目内程序几何和现有系统字体引用，无新增外部图像/字体文件/音频 | 2026-11-28 分阶段接入；门体复用原开口位置、未改底图。正式造型、UI 视觉和玩家手感待人工复核 |
| `scripts/buildings/platform_battery.gd`、信号状态灯与网络/射界显示 | 突出敌台驻军、方向、箭迹和连接反馈 | OpenAI Codex 编写原生 GDScript 绘制；复用现有敌台实体与防御场景 | 项目内 AI 辅助制作 | 项目内程序几何，无外部下载素材；沿用现有占位范围 | 2026-11-28 从静态射界标记接入真实弓弩驻军，未新增炮弹贴图或火炮型号；最终美术待团队复核 |
| `scripts/actors/enemies/route_enemy.gd`、玩家/随从与 `scripts/buildings/defense_building.gd` 程序绘制 | 红球敌军、蓝圈友军、箭迹与箭塔/信号塔原型占位 | OpenAI Codex 编写 GDScript 原生绘制；随从复用已有 player 场景，包括原有 Dirt 纹理 | 项目内 AI 辅助制作 | 项目内生成几何，未新增外部下载素材；随从复用的 Dirt SVG 沿用已有登记 | 2026-11-28 接入真实战斗；非正式美术，最终表现由 A/B 复核。历史设施建议另见战斗原型文档 |
| `data/maps/terrain_mask.svg` | 灰盒地形遮罩图集 | 仓库 `tools/generate_yongchang_layout.py` 生成，代码由 Codex 协助 | 项目内制作 | 项目生成占位图形；最终授权待团队确认 | 开发占位；历史依据另见地图文档 |
| 当前角色、地图程序绘制与原生几何节点 | 开发验证显示 | 仓库角色脚本与地图烘焙工具，Codex 协助编写 | 项目内制作 | 项目生成占位图形；最终授权待团队确认 | 无外部贴图；人工试玩复核待完成 |
| 紧凑图 `Villages/` 四村灰盒屋舍、集合地标、稻田与生产道具 | 北稻田、南河埠、东北盐户、东南农渔村的布局及疏散起点占位 | `tools/yongchang_compact_layout.py` 布局，`tools/bake_yongchang_map.gd` 生成原生 Polygon2D/Line2D；Codex 协助编写 | 项目内 AI 辅助制作 | 项目内生成占位几何，无外部下载贴图；最终资产授权由 A+B 确认 | 2026-11-27 增加，房屋有碰撞，道具为装饰；村址、规模和生产类型是玩法推演，非历史实测或正式美术 |
| 紧凑图 `RefugeCore` 宗祠避难院、义军旗台与收容区灰盒 | 堡内西北保护核心、主信号源位置和入堡后的收容场景 | `tools/yongchang_compact_layout.py` 布局，`tools/bake_yongchang_map.gd` 生成正堂、两厢房、院落、旗台及收容标记等原生几何；Codex 协助编写 | 项目内 AI 辅助制作 | 项目内生成占位几何，无外部下载图像；最终资产授权由 A+B 确认 | 2026-11-27 增加；设施位置、形制、5×8 格院落及 12 人容量均为玩法推演或静态示意，不声称历史宗祠复原；未改原比例图或旧东门美术 |
| `assets/art/terrain/` 下 `yongchang_tiles.svg`、`water.svg`、`dirt.svg`、`stone.svg`、`wall_top.svg`、`wall_face.svg` | 东门局部 TileMap 地表、田垄及精细道路/河岸/桥/墙的视觉材质 | OpenAI Codex 编写 SVG 矢量源；`tools/bake_yongchang_east_art.gd` 装配子场景 | 项目内 AI 辅助制作 | 项目内生成的 SVG 开发样例，无外部下载图像；最终资产授权由 A+B 确认 | 32 单位切片、8 类材质各 4 个变体及 5 张重复纹理；图集已修正为 Godot 可正确定位的 SVG 分组；完成本轮实际渲染检查，最终美术风格待人工确认 |

2026-11-30 水渠/路面修正：`tools/yongchang_compact_layout.py` 与 `tools/bake_yongchang_map.gd` 继续生成原生程序灰盒。新增引水/回水渠、过渠桥及并集道路轮廓由 OpenAI Codex 辅助编写，无新增外部图片、字体文件或音频；水利布局属玩法推演，历史技术依据及局限见[地图说明](YONGCHANG_MAP.md)。

字体若只通过 `SystemFont` 引用本机字体，不代表字体文件已随项目分发。以后打包字体文件时，另列实际路径、来源和许可。历史资料来源继续保存在 [YONGCHANG_MAP.md](YONGCHANG_MAP.md)，不与美术素材许可混记。

AI 使用的用途、生成范围和人工修改另汇总到 [AI 与素材声明登记](../AI_AND_ASSET_DECLARATION.md)，赛事交付状态见 [提交清单](SUBMISSION.md)。第三方代码与插件也需保留许可和来源记录；不以“网上下载”代替许可名称与链接。
