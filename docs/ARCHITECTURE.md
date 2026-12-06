# 烽火相望架构与接口约定

目标是让 A（zz）与 B（roxyMg）分别维护场景，同时把最难验证的传警、战斗、接应关系接起来。以组合场景和显式接口组织代码；共用配置写入 Resource，运行状态保存在场景节点中。Codex 按具体任务参与实现与验证。

## 桥头通行、拆除与屏外警示（2026-12-06）

### 本批素材与黎明恢复

`SceneryArt.apply(level)`仅装配紧凑图的静态表现，读取现有布局／Ground与来源清单。稻田和盐田按合法格铺在道路之后、城墙与房屋之前；各村及河口景物替换原几何。河口码头仅视觉南移16单位，单独隐藏`EstuaryReeds01`，不改水源、道路、码头占位或舟队落点。十类人物共用`UnitVisual`，乡民劳作与伐木代理读取实际位移驱动动画；六人载具组只画一套自带乘员的方向图，不创建可伤害乘员。可调乘员数量不为6时沿用原装备与人数标记。

`DawnRecovery.bind(session,buildings,gates,core,player,followers)`由现有战局装配，订阅`phase_changed`，每个日数首次进入DAWN时调用实例的`restore_health()->bool`。该接口只补足存活对象的当前血量，不改上限／升级／冷却，不复建已毁建筑，不取消0血将士的原恢复流程。followers为同一引用，兵营新出单位自动涵盖；H参考模式冻结且返回同一黎明不重复恢复，整局重开重新装配。无需新Autoload或配置资源状态。

`DefenseRules.ARROW_RANGE=256`为新建箭塔基础射程，原信号失联减半规则保留。`DefenseBuilding.get_attack_target()`先处理玩家集火区域，再按远程`RangedRaider`优先、同类最近排序；每个候选仍经存活、射程及可见性过滤。固定敌台不套用新优先级或射程，仍用各自升级配置。

`Follower._advance_rejoin()`只有距离满足且扫圆体可直达玩家时才结束归队，避免水渠两岸距离近却无路相接。`AllySpacingManager`对窄路被居中闲置GUARD阻挡的移动单位和玩家协同侧移；`can_yield_guard_to(point)`依据该次命令原点限制12单位位移，`record_guard_yield()`记录经物理移动后的实际守点，不累计漂移。玩家意图使用当前输入而非碰撞后归零的速度；文本输入时不让行。让行仍经地形、门、拒马扫圆体与真实碰撞；拦截中／前摇营兵不被挪动。

`BuildManager.can_remove(cell)/get_remove_refund(cell)/try_remove(cell)`扩展到本局购买登记中的五类部署设施，任意占位格均指向同一实例。记录实际支付成本，返料为`ceil(paid_cost * 0.6)`，免费建造返0。白天、紧凑图、模拟启用且建筑存活才允许；先销毁并同步清理占位／网络／购买记录，再通过`GameSession.try_refund_demolition(amount)->bool`写工料。资源信号重入不会重复退款；兵营沿用已出士兵独立、未出队列取消的生命周期。

`OffscreenEnemyWarning extends Control`由`BattleHud.bind()`装配，`bind(lab)`显式依赖现有战局；`refresh_now()/get_warnings()`只读当前状态，`collect_warnings(enemies, gate_positions, world_to_screen, frame, radius)`提供纯几何收集。默认`gate_alert_cells=8`，每0.2秒读`WaveManager.get_enemies()`，只统计屏外且在五道城门256单位内的存活可见实例，按四边合并。屏内／已撤退／已释放载具不计，未生成队列和保护乘员不读。坐标使用同一`map_rect()`与画布变换，底栏遮住的地图也算屏外；控件忽略鼠标，不改情报、阶段或战斗。

`UnitVisual`单次纹理绘制使用`assets/shaders/unit_outline.gdshader`，每实例材质跟随图集帧UV边界和显示尺度，避免串帧；保留世界光照与透明度。覆盖层只为选中者画目的地圈，远景标记有深浅边。箭塔在首次90%显示基础上再乘85%，最终为原76.5%，绘制矩形`Rect2(-24.48,-69.62,48.96,82.62)`保留底部y=13并设`z_index=6`；其他部署建筑及固定敌台保持原层级与逻辑。

远程桥边循环另由`RangedRaider`收口：`_can_pursue()`对射程内目标保留跨水射击；射程外先计算进入射程1单位的开火点，用9单位扫圆体验证可步行到达。`_advance_chase()`包括长帧推进都停在同一开火点，不沿近战目标点继续走向水边。不可达目标不反复触发离线追击→返线→立即重选，敌人继续独立进攻动线；原鸟铳1秒瞄准、3秒装填不变。真实桥／水及长帧回归在`tests/test_ranged_bridge.gd`。

## 昼夜光照与建筑灯火（2026-12-06）

`DayNightLighting extends Node2D`由共用战局装配，显式`bind(session, tint, level, manager, core, camera, visible_rect_provider)`；读取`GameSession.phase_changed`，独占既有`WorldTint`的表现更新，不修改阶段、工料、战斗或情报规则。首次绑定直接匹配当前阶段，后续约3秒过渡；入夜经过暖色黄昏，中途换阶段从当前颜色继续。`set_level()`在H换图时重建锚点，`set_simulation_enabled()`冻结过渡和灯火时钟；暂停同样冻结，终局保留当时环境色。退出或重新绑定时解除订阅。

`BuildingLamp extends Node2D`仅管理单灯表现，`configure(kind, radius, energy, ground_offset)`创建共享径向渐变软光纹理；`set_night_amount(amount, clock_seconds)`接收控制器统一的夜色强度与时钟，`set_local_light_active(active)`开关真实点光。每灯保留不受世界染色压暗的暖色灯窗／火点和淡光晕，控制器按可见范围与镜头距离分配默认12盏真实`PointLight2D`，不投射阴影，不改变渲染器配置或新增Autoload。

默认紧凑图存在`ConfirmedMapArt/Buildings`时，控制器读取`data/art/building_lamp_anchors.json`中的地图本地灯位，并核对overlay纹理路径。该只读表从已采用的[民居与宗祠排布记录](media/inner_housing_revision_20261204/generation.json)导出，包含宗祠院落5灯（含旗台）、城内6处民居与四村16处屋舍；加上12敌台，共39处静态灯位。没有对应美术时回退到既有宗祠／村屋`footprint`和`facing`、旗台网格的灰盒锚点；敌台始终从实例位置读取。灯节点独立于隐藏的灰盒几何。信号塔随`BuildManager.network_changed`增删灯位，塔顶火点与地面光池分别定位；损毁熄灯与传警连通状态相互独立。UI继续位于独立CanvasLayer。接口、参数和复现步骤见[昼夜光照说明](DAY_NIGHT_LIGHTING.md)。

## 用户素材表现接入（2026-12-06）

`UnitVisual extends RefCounted` 仅管理角色表现。`configure(kind, world_position, enemy=false)` 选择图集与阵营，`advance(delta, world_position, facing, attack_stage=0)` 用实际位移推进横向行走；瞬移不计作步行，静止时选择四向待机。`attack_stage` 的 0/1/2 分别是无攻击、前摇、出手；`draw_on(canvas, hit_flash, dead=false)` 在既有节点绘制，不新增碰撞体。`PlayerController._process()` 驱动我方表现，随从与营兵继承该更新；`SwordRaider`及其远程派生类驱动敌军表现。敌弓手和鸟铳手现分别使用`enemy_archer`与`matchlock_gunner`图集；敌弓手的敌种ID仍为`archer`，不改波次配置。鸟铳图稿自带枪身，不再叠画旧程序枪身，保留枪口火光、烟雾、弹道及装填圈。

`Combatant.shot_fired(world_position)` 只在合法实际射击后发出，由玩家/随从监听并调用 `UnitVisual.begin_shot()` 播放 0.24 秒弓箭动作。该信号不另行造成命中或伤害；攻击冷却、投射物和伤害结算仍使用原武器规则。

`UnitVisual.advance()` 以实际位移推进步行帧，并保留0.06秒移动宽限，避免高渲染帧率下两个物理更新之间闪回待机；该计时不推进玩法。近景不再叠绘旧玩家／随从圆点，远景保留符号。SpriteFrames的`render_scales`补偿各行切图差异，`get_render_scale(canvas)`再只对纹理补偿角色全局缩放，使玩家／随从0.65根缩放下的身体也约高20.25世界单位，而非原来的约13.16；不改根节点、碰撞、血条或战斗数值。九组图集仍按脚底锚点显示，提供四向待机和左右行走／攻击，上下移动沿用原动作选择，不宣称全四向行走／攻击。原七组PNG及`.tres`保留，新敌弓／鸟铳另增资源；映射见[精灵接入说明](ART_SPRITES.md#2026-12-06用户提供的人物虎蹲炮与码头)，敌我弓手各用专属图稿并保留阵营标记。

`TigerEmplacement` 按现有射击方向选择 `yongchang_tiger_01` 四向炮体图，点火/装填、散弹、炮烟及连通/血量反馈仍读原实例状态；显示方向不重写真实扇形判定。`YongchangGraybox._apply_dock_art()` 只参与默认紧凑图的既有美术装配，使用原码头 `metadata/footprint` 的中心和宽度显示横向拼件；隐藏几何子项但保留三处码头节点、元数据和原地图碰撞。原比例参考图不装配本批码头贴图，地图重建器和布局数据未因美术替换而变更。

## 虎蹲炮与城防升级（0.24）

新增`DefenseRules`集中配置建造费用／占位、虎蹲参数、敌台升级增量及宗祠技能。`TigerEmplacement extends DefenseBuilding`有独立点火／装填／扇形炮击生命周期，采用独立场景；基类`get_attack_target()`先逐个验证集火候选，再回退原最近目标。炮击先快照目标，保持载具保护及击沉／散开规则。弓随从的`Combatant.auto_attack()`也接入集火优先级，手动射击不变。

`BuildManager`删除outpost、加入tiger，主堡和实际瓮城并集默认供给城内terminal及全部既有PlatformBattery；外部信号塔以8格城边接入／中继，外部terminal需有效relay6格。`is_in_city/get_city_signal_regions/get_city_connection_point/can_connect_at`提供统一查询，核心毁则全断；信号塔只能城外建造。ScoutIntel改由有效城外signal侦察，状态接口为`get_relay_status()`。

`PlatformBattery.upgrade_level`保留实例等级，`get_upgrade_cost/apply_upgrade`请求增量；`RefugeCore.upgrade_level/focus_unlocked/apply_upgrade`解锁技能且不回血。新`DefenseCommand`显式绑定同一Session、Level、核心、BuildManager和WaveManager，独占升级交易及技能计时；`can_/try_upgrade_platform`、`can_/try_upgrade_refuge`、`can_prepare_focus/can_issue_focus/try_issue_focus`处理条件与失败，不让UI直接扣料。等级在实例，计时只在本局Command，配置不存运行状态。

WaveManager的`set_focus_area/clear_focus_area/get_focus_targets/get_focus_target`仅管理优先目标区域，不另计时。Command的`focus_active/center/time_left/cooldown_left`和`state_changed`供底栏／范围绘制；夜间施放、正常白天继续冷却、黎明清激活、H／暂停／终局冻结。根入口负责建筑点选、Z宗祠、右侧升级按钮与集火点选，阶段切换保留所选建筑。规则数值及操作见[城防升级](DEFENSE_UPGRADES.md)。

## 脚本职责与维护（2026-12-05）

2026-12-06：`GroundSoldier.SPEAR_MELEE_RANGE=96`使长枪覆盖标准盾后队形与一次常见避让；选敌／前摇结算仍共用原`_can_strike()`的距离和导航线段检查。三人没有共享运行状态或新增小队管理器，现有驻防／护送点位与拦截接口不变。

脚本目录、系统边界及只读体检入口见[脚本索引](CODE_STRUCTURE.md)。本轮保持现有场景与玩法；入口新增`get_build_control(action:String)->Button`，按动作名查询已创建的建造／工具控件，未知或未创建返回null。BattleHud通过此接口取得卡片和辅助按钮，不再依赖`build_buttons`数组下标；旧数组仍保留原顺序供已有整合检查使用。

SessionDebugPanel换绑时先解除旧Session的三类信号，空绑定禁用阶段按钮，退出清理订阅。ScoutIntel共用同一波次提供者解绑流程；地图开关用具名回调，驻防与护送共用位置指令准备。公开玩法接口和配置格式保持原约定。`tools/audit_scripts.py`只审计源码，不参与游戏运行；`tools/check.ps1`使用有序检查清单保持原46组执行顺序。

## 波次编辑与出兵配置（0.23）

编辑器运行时，共用战局装配 `SessionDebugPanel`、`CombatDebugPanel` 和 `WaveEditorPanel`。导出时由 `BattleHud` 显示阶段、工料和玩家回合按钮，通过同一 `GameSession` 请求转夜与次日。两种运行方式共用 `WaveManager` 和 `ScoutIntel` 的波次查询。场景重载时重新按 Godot 的 `editor` 特性装配界面。

`WaveEditorPanel` 可用 F2 中的按钮或 F4 打开，由战局管理暂停和关闭恢复。面板保存完整的可编辑草稿，`apply_draft()` 才调用 Wave 原子应用。JSON 保存和载入只处理草稿。默认保存到 `user://wave_profile.json`，也支持绝对 JSON 路径和可写的 `res://` 路径。新局由共用战局读取 `res://data/waves/default_wave_profile.json` 并用 `apply_wave_profile(profile, true)` 原子设为本局默认；五夜折合 11／14／30／60／80 人，重开和玩家导出包均自动采用。用户目录 JSON 仍只作开发草稿，不作为玩家运行依赖。操作、范围与格式见 [波次编辑器](wave_editor.md)。

`WaveSchedule extends RefCounted`只做配置验证及规范化，`normalize_rows(value,kinds,routes_by_kind)`、`normalize_profile(value,total_nights,kinds,routes_by_kind)`返回`ok/error`及成功后的复制数据，不保存本局状态。Profile为`{version:1,nights:[{night,rows}]}`，当前完整5夜且每夜恰好一次；row含`kind/route_id/count/interval/delay`。数量为1至100整数、批内间隔0.1至30秒、批前等待0至120秒，单夜出兵项合计不超过300，空rows允许空夜。未知兵种、停用路线和错误字段值拒绝整项或整份，JSON解码后的合法整数数字可规范化。

`WaveManager`独占已应用的本局配置与夜晚队列，新增`get_night_schedule/get_default_night_schedule`、`set_night_schedule/reset_night_schedule`、`can_edit_schedule`、`validate_wave_profile/normalize_wave_profile/apply_wave_profile(profile, as_default=false)`、`export_wave_profile/get_wave_profile`、`get_schedule_error`和`schedule_changed`信号。读取返回深拷贝；`validate_wave_profile()`只更新错误文本并返回是否有效，不改配置；`normalize_wave_profile()`纯验证并返回含`ok/error`及成功后复制、规范化Profile的结果，供UI导入草稿，不应用到本局。界面时间步进0.01秒，后端规范化及文件载入保留原合法精度。应用只允许紧凑图、模拟启用且真实Session为PREPARATION，完整验证后一次替换；夜晚开始把配置编译为独立队列，不受后续草稿变化影响。配置不存阶段、已生人数、计时或敌军实例，GameSession仍独占阶段、日数及工料写入。

`get_spawn_kind_options()`返回`id/label/group_size`，现有五类步兵及舟梯组之外兼容后续注册兵种；`get_spawn_route_options(kind)`只列启用缓存路。步兵可选全部四条正式路，不受该路原night元数据限制；舟梯首版仅`auto`，沿原各两支路交替。count载具按组，`get_night_enemy_composition()`继续按乘员与独立步兵统计人数，并保留出兵目标／组数字段；普通乘员原配置不变。`get_night_route_ids(night)`在无覆盖时保留原night元数据，有覆盖时取实际配置路线并去重，舟对应SouthAssault、梯对应EastAssault；ScoutIntel和R预览查询该接口，载具水路／攀墙段继续使用原运行绘制。

编译队列每项保存出生前等待：本批第一个为row.delay，余项为row.interval；上一批最后出生后直接开始下一批的delay。多个0延迟项可同一物理更新出生，顺序按配置保留，大delta不会重排。未设置整份默认的独立 WaveManager 仍保留旧程序队列与 spawn_interval 行为，用于既有独立规则验证；实际战局采用上述内置 JSON，默认导出逐项count1时首项delay0，其余delay为原spawn_interval，导出再应用保留时序。H冻结队列与计时，空夜仍走真实清夜条件，载具仍沿原原子释放和溺亡结算。首次绑定同物理帧载具规划全失败只延后到后续帧重试，避免缓存未注册物理的空结果；UI首次打开后才读取完整草稿，不在绑定同帧预计算五夜。

## 战斗底栏与镜头范围（0.22）

2026-12-05，`BattleHud`统一现有战局的常驻UI到底部，顶部为全宽地图。底栏标准高220逻辑像素，逻辑宽度小于1100时高240；`map_rect()`返回`Rect2(0,0,viewport_width,viewport_height-hud_height)`，F1隐藏后返回完整视口。回合／工料与下一阶段操作在左，五种建造卡和单位指令在中，当前选择／悬停与收容摘要在右，菜单与视图入口放低部细条；视图工具和F2按需展开。完整教程仍在主菜单，既有建造／单位命令和Session写入归属沿用。布局、颜色和卡片信息见[界面设计](battle_hud_design.md)。

`BattleHud.bind(lab)`沿用入口已有控件和回调，`layout_hud()`负责窗口与F1变化后的布局，`hud_height()->float`供入口计算地图可见区，`refresh()`刷新只读摘要，`get_input_blockers()->Array[Control]`返回底栏和已展开工具区域。入口把这些区域与开发覆盖层纳入地图输入判断，GUI上不启动框选或射击；从地图拖到GUI松手仍由原手势捕获结束。UI不持有另一份阶段、工料或单位命令状态。

`MapCameraBounds`为纯几何工具，输入当前Level的全局轴对齐地图矩形、完整视口尺寸和屏幕可见地图矩形。`minimum_zoom(world_bounds,map_rect)->float`使用`max(visible_width/world_width,visible_height/world_height)`，防止缩小到露出地图外。`constrain(desired,zoom,viewport_size,map_rect,world_bounds)->Dictionary`同时返回`position`和`zoom`；`constrain_position()`供已经采用正确倍率的位置约束调用，不能替代同时调整倍率。入口`_camera_world_bounds()`转换Level局部范围，`_apply_camera_bounds()`把返回的倍率及全局位置一起赋给Camera2D，再刷新滚动。

以屏幕点`S`反投影为`C+(S-V/2)/z`，合法镜头区间为`B.position-(R.position-V/2)/z`至`B.end-(R.end-V/2)/z`。当前Camera2D无旋转、正均匀缩放，地图范围为全局轴对齐矩形；HUD遮住的世界可在范围外，实际露出的地图四角均须在范围内。跟随、居中、键盘／中键平移、滚轮、视图按钮、F1、H和resize统一应用该约束。F1尽量保留查看中心及倍率，边界与最小倍率优先；不同长宽比的“战场总览”允许裁去部分地图再平移查看，不以空白留边来强行适配整张图。入口默认总览且`show_inference=false`，研究标注按原开关查看。

## 主界面与战局切换（0.21）

2026-12-03，F5入口改为`scenes/ui/main_menu.tscn`。`MainMenu`只构建标题、菜单和外置教程，不实例化GameSession或隐藏战局；`start_game()`通过`change_scene_to_file()`加载现有`scenes/dev/yongchang_map_lab.tscn`，由后者装配本局系统。`is_starting`防止重复开始，切换失败恢复按钮并显示错误。当前目标仍为开发地图，不代表正式发行战局或美术已完成。

`MainMenu.show_tutorial()/close_tutorial()`管理`TutorialGuide`与全屏遮罩，教程可见时禁用底层按钮。`TutorialGuide.open_guide()/close_guide()`和`closed`信号只控制三页可滚动说明及返回焦点，不读写本局状态。F3/Esc在主菜单管理教程；战局中的旧教程节点、自动弹出和F3入口均已删除，教程内容只在菜单组件维护。

战局的`set_pause_menu_visible(show_menu:bool)`切换`SceneTree.paused`；`PauseMenu`为独立CanvasLayer，使用`PROCESS_MODE_ALWAYS`让暂停按钮仍可响应，普通战局节点随树暂停。`resume_requested`恢复同一局，`menu_requested`调用`return_to_main_menu()`；底栏“游戏菜单”直接打开，空闲Esc也可打开，拖框／建造或指令点选／已有单位选择优先由Esc取消或清空。F1隐藏战局界面不隐藏独立PauseMenu。终局使用结果面板，结果页提供再开与回主菜单。

返回主菜单会先清除暂停状态，再切换场景并释放本局所有实例；重新开始创建新Session。整局重开继续重载战局，不经主菜单，不增加Autoload或跨局引用。原地图可单独F6运行，主界面和战局承担不同生命周期，不另建重复的玩法lab。

```text
MainMenu                         F5入口：开始游戏／操作教程／退出游戏
└── TutorialGuide                三页教程，不创建本局系统
        │ 开始游戏（替换整个菜单场景）
        ▼
YongchangMapLab                  现有开发地图与本局系统
├── GameSession                 本局阶段、日数与工料的唯一持有者
├── PauseMenu                   暂停期间仍响应继续／返回主界面
└── EndScreen                   终局再开／返回主界面
```

## 已实现的基础

2026-12-01 紧凑底模0.6统一为32单位 `Ground: TileMapLayer`：可见地表、地形查询与水面/山脊整格物理共用这一层；原多边形地面/路面/桥面不再叠画。打开G时通过 `set_mask_visible(true)` 按当前 `Ground` 重建 `TerrainMask` 调试投影，玩法规则始终直接查询 `Ground`，不做每帧全图轮询。`blocked_cells` 只记录真实固定设施占用，通过 `is_fixed_occupied(cell)` 单独查询；不再创建 `reserved` 地形或集合/传警虚构占地。建筑、城墙、门、敌台、宗祠、村屋和阻挡树仍是独立精细组件。编辑与生成规则见[地图说明](YONGCHANG_MAP.md#32-格地表与占地数据)。

2026-12-01历史：教程/结算曾在`YongchangMapLab`的`Interface/ReviewUI`内整合，当时F3打开战局指南；指南节点和F3入口已于0.21删除，现从主菜单查看教程。结果面板仍读取`GameSession.phase/day/failure_reason/rules`及`EvacuationManager.rescued_count/lost_count`，只在FINISHED展示，监听计数更新；完整胜利要求五夜完成并达到接应目标，核心失守优先。重开仍重载战局。原整合不接纳zz的美术改版，不引入SpriteFrames、KindSprite或ArtOverlay。

```text
YongchangMapLab                  当前战局／开发地图，0.21从主菜单开始加载
├── GameSession                  阶段、日数、工料与失守原因的唯一写入者
├── WorldTint                    按阶段调整地图昼夜色调
├── Level                        可复用地图；默认紧凑版，H 切原比例参考
│   ├── Ground                  紧凑图32单位地表、地貌数据与水/山脊物理
│   ├── TerrainMask             地形/静态可建性调试投影
│   └── RefugeCore              宗祠核心；参考图模式下由入口暂存同一实例
├── Player                       独立 CharacterBody2D 场景
├── MapCamera                    地图查看与角色跟随
└── Interface                    独立 CanvasLayer，不受昼夜色调影响
    ├── MapOverlay               地图说明、地形与路线预演
    └── ReviewUI/SessionDebugPanel  回合按钮与状态读数

SessionRules Resource            五夜、初始工料、每日收入、网格尺寸与接应目标
```

`GameSession` 合并了原 GDD 中 GameManager、DayNightManager 和轻量 ResourceManager 的状态职责，减少三个管理器互相推进阶段的问题。这是实现拆分调整，玩法不变。当前无全局 Autoload；重开可销毁本局场景并重建，不让节点引用跨局残留。

地图入口使用共享的 `GameSession`，回合控件独立为 `scenes/dev/session_debug_panel.tscn`，由地图将本局实例传入。控件只调用阶段接口并监听状态信号，不另存一份日数或工料。战斗原型已接入 WaveManager，由出生队列耗尽且敌军存活数为零的真实条件调用 `report_night_cleared()`；手动清夜按钮在入口隐藏，保留其方法供旧阶段检查使用。

2026-11-28 第一轮战斗装配新增 `CombatWorld`（敌军、两名随从与设施）、`WaveManager`、`BuildManager`，由现有入口显式传入同一个 Session、Level、RefugeCore。玩家/随从共用 `Combatant` 武器规则；信号 BFS 目前由轻量 BuildManager 负责，不另建 Autoload。旗台的全局位置根据核心 `grid_cell` 格心换算，不能使用核心根节点 `(0,0)` 作为信号或攻击位置。具体已实现接口、试玩和边界见 [战斗原型](COMBAT_PROTOTYPE.md)；下文 M1 结构仍包括后续城门、乡民、修复与完整结局目标。

同日后续修复：BuildManager 在绑定时注册主源并按 `Level.get_platforms()` 建立四个 `PlatformBattery` 固定驻军，作为传警终端接入同一 BFS。`get_buildings()` 保持只返回付费地面塔，新增 `get_platform_batteries()`、`get_defenses()`、`get_source_positions()`、`get_network_links()` 查询实例和只读快照；H 保留驻军实例与冷却，重开重建。固定驻军复制静态位置/面向，按扇形射界造成真实箭伤，不依赖被替换的 Level；连通射程为配置的 5 格，断联减半、攻速 30%，不充当中继。

2026-11-28 最新用户调整覆盖上一段的索敌/传警初值：突出敌台改 360° 索敌，中继连接距离 8 格、终端接收 6 格。入口另装配 `GateManager`（四城门与瓮城外门）、`ScoutIntel`（前沿情报）和 `CombatDebugPanel`（F2 当前局参数）。运行规则和复现以 [战斗原型](COMBAT_PROTOTYPE.md) 为准，本轮不重建底图。

2026-11-29 接应切片新增 `EvacuationManager`，在独立 `CombatWorld` 生成四村各 3 个 `Villager`。本系统独占激活、撤离和安全/损失计数，GameSession 仍独占阶段、工料。村口附近活将士 3 格或连通可用设施 4 格触发整村依序撤离；按用户后续要求，现将村路与堡内宗祠路拼接，到独立床位才结算一次，门内 entry 只作途中点。GateManager 负责夜间安全临时通行，BuildManager 提供拒马阻挡查询。H 冻结现有实例，不因替换 Level 重新刷人。既有十二敌台均有运行驻军，新增八台阵位由地图几何派生，不序列化或重建地图。

战局沿用地图场景和回合子控件，0.21新增独立主菜单负责局外导航；`art_lab.tscn`只作素材查看。旧`foundation_lab.tscn`、对应控制脚本与占位网格已移除，避免两套同用途玩法入口。回合规则通过`tests/test_game_session.gd`独立检查，地图接入通过`tests/test_yongchang_session.gd`检查。

路线预演默认跟随 `GameSession.day`，固定夜次只是查看器选项，不推动回合、资源或真实刷怪。重置整局重新载入地图入口，连同玩家、镜头、建造选择与预演选项一起复位；Home 仅将玩家归位并切至东门视角。0.6已取消常驻选格红框，建造模式仍显示合法性预览。

地图比例切换由现有查看器装配。默认的 `yongchang_compact_graybox.tscn` 在 3840×2688 紧凑布局上装配 `ConfirmedMapArt`，在 `(-768, -640)` 对齐地貌、道路与桥梁、城防、房屋与宗祠四层。四张纹理来自 `assets/`，作为场景脚本的资源依赖随游戏加载。原 `Ground` 继续提供地形查询与整格碰撞。H 查阅原比例图，T 在该图对照旧东门材质。往返复用同一个 `RefugeCore` 与建造实例，保留回合与设施状态。

普通建造实例按既有建造类型绘制对应手绘贴图，地面锚点取占地中心。箭塔显示约两格宽，拒马在直路上按路面横截面居中显示，实际占地和通行由 `BuildManager` 与碰撞组件查询。城门开口使用手绘门楼，关门和受损通过运行城门绘制。十二处固定驻军保留交战逻辑与状态标记。

已实现的调用：`start_night()`、`report_night_cleared()`、`advance_day()`、`try_spend_materials(amount)`、`report_core_destroyed()`、`reset_run()`；请求成功返回 true，非法阶段、重复终态或资源不足返回 false。外部代码通过 `phase_changed(phase, day)`、`materials_changed(amount)` 更新表现，不直接修改字段。`report_core_destroyed()` 记录 `failure_reason = "core_destroyed"` 并立即进入 `FINISHED`；重置清除失守原因。

2026-12-06 按提交前调整，初始工料 24、每日固定收入 12、伐木每人每趟 4；共 5 夜、总乡民 12、目标 8 人。数值仍需整局试玩验收。Resource 只存配置，不能把当前耐久、当日资源或连接状态写回共享 `.tres`。

### 宗祠核心的运行状态

`RefugeCore` 把宗祠、收容院与义军旗台作为同一个核心设施，保存本局耐久；`health`、`is_destroyed`、`is_operational` 为只读 getter，`max_health = 100` 为开发占位上限。`take_damage(amount: int) -> bool` 供后续攻击方调用：非正伤害或已毁时返回 false，有效正伤害返回 true；发出 `health_changed(current: int, maximum: int)`，损毁只发送一次无参数的 `destroyed()` 信号。入口监听后调用 `GameSession.report_core_destroyed()`，设施本身不写入回合阶段或日数。失守时回合面板显示“城堡失守”，后续清夜或推进操作不应改写该终态；第五夜正常完成仍只是流程完成。

`GameSession.FAILURE_CORE_DESTROYED` 为 `"core_destroyed"` 常量，`failure_reason` 初始及重置值为空字符串。`report_core_destroyed() -> bool` 在已 `FINISHED` 时返回 false，其余阶段记录失守原因并进入 `FINISHED`。这样迟到的清场或重复损毁不会把已结束的一局改成别的结果。

旗台的 `network_role = "source"` 为传警主源身份，`grid_cell = Vector2i(4, 8)` 对应旗点 `(144, 272)`；原型 BuildManager 根据此格心和 `is_operational` 计算真实 BFS。静态12人容量与床位供 EvacuationManager 读取，真实收容只在同一乡民到达完整路径的床位终点结算一次，院路自身不重复统计。C 近景与 H 参考不能治疗或复活核心；重置整局重新建立状态。具体坐标和推演边界见[地图说明](YONGCHANG_MAP.md#宗祠避难院与保护核心)。

## M1 目标结构与职责

2026-12-01历史：手绘外门与乡民试铺曾按用户要求撤回，zz源素材和F6美术查看室保留。当前地图美术接入以文首为准。`set_ui_hidden(hidden:bool)`切换Interface与地图可交互范围，F1在参数输入框获得焦点时仍可使用并释放文本焦点；不修改回合或暂停战斗。0.22起在镜头不越地图边界的前提下保留查看中心和倍率，必要时重夹位置或提高最小倍率。

以下为目标结构；已经接入的原型以文首和 [战斗原型](COMBAT_PROTOTYPE.md) 接口为准，其余节点仍待实现。

```text
Game                             A 负责装配、依赖注入和重开
├── GameSession                  阶段、经济、最终结果
├── World                        B 负责地图资源、路线与场景素材
│   ├── Level                    静态地形、可建造格、道路、出生点
│   ├── Buildings                设施实例
│   ├── Actors                   敌人、乡民、玩家
│   └── Routes                   Path2D 资源
├── BuildManager                 A：预览、合法性、占位、实例化
├── SignalNetwork                A：注册、BFS、连接状态、连线数据
├── WaveManager                  B：出生计划、存活计数、波次结束
├── EvacuationManager            B：乡民批次与安全/损失统计
└── HUD                          A：读状态、发出操作请求、教程与状态反馈
```

关卡提供数据，系统节点执行规则，HUD 发出请求。子场景不通过 `/root/Game/...` 查找别的系统；由 Game 把所需对象传给它，并连接结果信号。这与 Godot 的[场景组织建议](https://docs.godotengine.org/en/stable/tutorials/best_practices/scene_organization.html)一致。

2026-11-30：按用户后续修正，白天未接应者在村内劳务，不能新触发撤离；夜间未接应者藏屋，由近村口活将士叫出并真实跟队，建筑不再夜间叫人。藏屋者保留身份tag但不属露天攻击目标，宗祠仍是最终点。Follower独占跟随/驻守命令与路径，TacticalNavigation提供按需避障查询，不改敌军动线。H换Level后更新导航，保留玩家/随从位置、指令及乡民领队。

## 先约好的接口

村节点可选元数据 `day_work_paths: Array[PackedVector2Array]` 使用Level局部坐标，每条从村集合点之后的第一个拐点开始，到工作点结束。烘焙器原样保存，EvacuationManager按人员槽选线、转为全局坐标并逐段验证通行；有效时沿原拐点往返，无效时回退既有村内劳作选点。只用于白天WAITING劳务，不增加人数、工料或收容数。东北盐户三条路线共用上游窄桥，分别到盐田南岸。

紧凑图沿用32单位网格和同一Level接口，外图120×84格。`Ground` 的 `terrain` 表示地貌种类，`style`（salt_pan/rice_paddy/estuary/shore/dry_ground）只区分外观；water/ridge图块通过TileSet第1物理层阻挡，桥面不含水碰撞。实体的精细碰撞和固定占地分别维护，建筑脚下保留真实地貌；拒马也不得侵占固定设施。props中无village字段的景观挂 `Level/Landscape`；阻挡树的footprint进入实体碰撞和固定占地，dock等装饰不增加禁建。view_regions有8项，5/6/7键对应索引5/6/7。WaveManager继续缓存独立Path2D。2026-12-01撤下NorthAssault及其出生标记，保留四条正式东来路线，其他路线内部点列和夜次不变；截至0.15第五夜为东、南两路共10人，0.16改为两组六人载具共12人，见下文载具接口。

`tools/yongchang_tile_layout.py` 生成 `ground_types` 类型表、`ground_tiles` 展平三元组、`blocked_cells` 展平占地坐标，以及32像素切片的 `yongchang_ground_tiles.svg` 灰盒图集。`ground_collisions` 是由最终水面/山脊格合并出的诊断矩形，供生成校验使用；运行时不另建静态 `TileObstacle`，以便直接绘制Ground后规则、物理与显示同步。场景手调与生成器覆盖仍须二选一，普通检查不重建地图。

| 模块 | 提供的接口或信号 | 调用方与约束 |
|---|---|---|
| Level | `world_to_cell(position) -> Vector2i`、`cell_to_world(cell) -> Vector2`、`terrain_at(cell) -> String`、`is_walkable(position) -> bool`、`is_buildable(cell) -> bool`、`is_fixed_occupied(cell) -> bool` | 单格32×32，所有系统共用网格原点；紧凑图前三项地形/通行/可建查询以Ground为准，固定占地独立读取；历史图保留既有查询方式 |
| RefugeCore（已实现） | `take_damage(amount: int) -> bool`；只读 `health`、`is_destroyed`、`is_operational`；`max_health`、`network_role`、`grid_cell: Vector2i`；`health_changed(current, maximum)`、`destroyed()` | 同一设施保存耐久，毁坏只通知一次；主源格为共享网格 (4, 8)；入口向 GameSession 上报，不由设施直接改阶段 |
| BuildManager（原型已实现） | `can_place(cell, kind: String) -> bool`、`try_place(cell, kind: String) -> bool`；`building_placed(building)`；`get_buildings()`、`rebuild_network()` | kind为arrow/signal/outpost/barricade，工料5/3/4/3；只白天建造，拒马允许道路，其他塔不允许；都先排除Level固定占地和本局动态占位。BFS排除拒马，资金统一走GameSession |
| SignalNetwork | `register_node(node)`、`unregister_node(node)`、`rebuild()` | 设施放置、摧毁、重新启用后重算；禁止每帧全量 BFS |
| 信号节点 | `network_role`、`grid_cell`、`is_operational`；`set_connected(value)` | 中枢/中继/终端角色明确；网格距离转为格心欧氏距离 |
| DefenseBuilding | `set_connected(value)`、`take_damage(amount)` | 断联保留近距防守；基础数值不变，派生计算有效攻速和范围 |
| Enemy（原型已实现） | `take_damage(amount)`、`set_max_health(value, refill)`、`bind_gate_manager(manager)`、`bind_build_manager(Node)`；`health_changed`、`died(enemy)` | 路线推进前扫段检查门与拒马，停在最近阻挡前攻击，破坏后继续原动线。死亡只通知一次且不能调血复活；到核心后持续攻击，仍在存活表中等待击杀 |
| WaveManager（原型已实现） | `bind(session, level, core, actors_parent)`；`start_night(night: int) -> bool`；`night_cleared()`；`get_enemies()` | 只缓存 kind=enemy 且 spawn_enabled 不为 false 的路线；显式不出兵的测试线仍留在 Level。真实队列耗尽且存活为 0 才进入黎明；不读取固定预演 |
| GateController / GateManager（已实现） | `set_open(value)`、`take_damage(amount)`、只读状态及伤害信号；manager 的 `bind/get_gates/get_gate/get_blocking_gate/set_simulation_enabled` 和乡民通行接口（见下） | 5 个独立门、各 120 耐久；白天开，夜间 160 单位内遇袭关。乡民只在安全且近门时临时通行；实际门体对玩家/随从/敌军一致 |
| ScoutIntel（已实现） | `bind(session, level, manager)`、`set_level`、`set_simulation_enabled`、`get_revealed_route_ids`、`can_preview_route`、`get_outpost_status`；`intel_changed` | 白天，堡外合法哨站连通且覆盖 384 单位内本夜正式路线的城外线段，才揭示整路。网络/阶段/地图事件重算，断联撤回情报；开发预演必须显式开启 |
| PlayerController / 开发参数（已实现） | `take_damage`、`set_max_health`、`health/is_dead`；WaveManager 的 `set_enemy_max_health`、`enemy_health_setting_changed`；GameSession 的 `set_unlimited_materials`、`can_afford_materials`、`materials_mode_changed` | 玩家/敌人默认 100/12；F2 应用当前与后续敌人并补满，开发起身取消现有退场；正常负伤归队由0.18的AllyRecoveryManager管理，不覆盖核心结局。无限模式保留有限储备与阶段/地形/占位限制，默认和重开均关闭 |
| Villager（已实现） | 保留路径/藏屋/随队/受伤接口；`bind_day_labor(route,kind="labor",slot=0)`缓存全局短线，`is_working`只读查询 | WAITING沿缓存劳务线28单位/秒慢行，到点停1.8秒，H冻计时；不增加工料或撤离进度。入夜HIDDEN，出屋ESCORTING/待援，宗祠才收容；藏屋拒伤，身份tag保留 |
| EvacuationManager（已实现） | 保留bind/接应/快照接口；新增 `set_level(map)` 只重绑导航 | 四村12人，0.2秒检测；waiting+active+gate_waiting+road_waiting+hidden+escorting+escort_waiting+rescued+lost=total。白天只劳务不接应，夜间只活将士接人；黎明仅续行已出发者的宗祠路线。跨日/H保留，终局冻结 |
| Follower / TacticalNavigation（已实现） | `bind_navigation(map,gates=null,obstacles=null)`、`command_follow()->bool`、`command_guard(point)->bool`、`command_escort(point)->bool`；`order_mode/guard_position/has_reached_guard_position/is_order_blocked/order_changed`；导航 `find_path/segment_clear(...,ignore_gates=false)` | FOLLOW沿玩家轨迹，脱离后避障归队；GUARD到点防守；ESCORT由EvacuationManager管理集结、入祠和返程。不可达命令保留原状态。16单位格A*加扫圆体查询地形/门/拒马；0.20用AllySpacingManager另管本局我方互碰与目的地占用，不给敌军/乡民新增阻挡体。H保留，Home显式reset |
| Barricade / BuildManager（已实现） | `get_barricades/get_blocking_barricade(start,end,clearance=9)`、`can_remove/get_remove_refund/try_remove(cell)`；拒马 `segment_hit_fraction()`、`take_damage()`、`is_blocking` | kind=barricade，3工料/48耐久；真实物理阻挡与扫段查询，固定设施占地、门桥及本局已有占位禁建；村口按实际地形判断，白天拆除返实付费用60%向上取整。get_buildings含拒马作占位，get_defenses排除；network_role=none，不中继、不侦察、不接应 |

如果实现发现接口需要调整，先让上下游双方更新本表，再改调用方。不要为绕开依赖临时把所有节点变为 Autoload。

乡民通行专用接口为 `GateManager.request_civilian_passage(civilian, start, end) -> bool`、`get_civilian_blocking_gate(start, end)` 和 `release_civilian_passage(civilian)`，不要调用会主动触发敌警的 `get_blocking_gate()`。夜间近门 64 单位、无敌警时建立 0.75 秒可续通行记录；敌军近门时拒绝门外乡民，已在门洞者先离开。记录用弱引用，救援/死亡/退出/超时/重绑后清理，H 冻结。开门对双方实际生效。

敌人统一通过 `get_attackable_villagers()` 或 `damageable_villagers` 获取露天目标；身份组 `villagers` 与 `faction="civilian"`、`target_tag="villager"` 不因藏屋丢失。可攻击组只含活着、露天、未到宗祠者，包括门内赶路者；藏屋和收容者拒绝伤害。0.11普通持刀者会就近攻击合法目标，专门追民任务尚未实现；乡民和敌人均无身体互阻。

2026-11-30 普通持刀者接口：`SwordRaider extends RouteEnemy` 独立场景提供首个可复用敌种，正式Wave使用该场景，基础RouteEnemy继续负责旧路线/门障接口。`bind_combat_context(map,provider)`只重绑导航和本局目标源，不重置状态；WaveManager新增 `bind_combat_targets(player,followers,civilians)`、`set_level(map)`、`get_melee_targets()`、`is_melee_target_available(target)`、`get_melee_target_priority(target)`，通过结构接口避免敌种反向预加载村民/建筑场景。目标选择、追击、前摇和反向撤退由敌人实例保存；Wave拥有存活表及本夜 `withdrawn_count`，`withdrew`移除存活登记并独立计数，不发送死亡信号。路线和配置不保存局内状态。H冻结实例后替换导航引用，回到紧凑图续行。

0.12新增 `EliteSwordsman extends SwordRaider`。敌种各自提供身份、颜色和 `get_attack_description()`；精锐实例独占锁定方向、蓄势/冲刺/收势进度，不能写回配置。Wave的待出兵项改为私有 `{route,enemy_kind}` 队列，保留 `pending_count` 和 `get_enemies()`；`_spawn_enemy(route,enemy_kind="sword_raider")` 默认仍普通者。`get_night_enemy_composition(night)`返回 `ordinary/elite/total`，`elite_living_count`只读查询存活精锐；按实际路线配置以0/1/1/2/2名精锐替换普通者（12月1日撤下北门分压后），首轮普通、总人数不变。`set_enemy_max_health(value,apply_existing)`显式应用后绝对覆盖所有敌种及后续出生；未应用时使用普通12、精锐24的场景默认值。H只重绑上下文，不重建动作或重复出兵。

障碍查询通过 `WaveManager.bind_build_manager(Node)` 注入现有和后续敌军。敌人/波次只保存 Node 接口，不反向引用 BuildManager 类型，避免 PlatformBattery/DefenseBuilding/WaveManager/BuildManager 形成场景预加载环。

0.14新增 `Spearman extends SwordRaider` 独立敌种场景。`take_damage()`仅在接受有效非致死伤害且余血<=最大值15%时登记一次冲锋；实例拥有待发/已用、锁定方向、蓄势/位移/收招与回程状态。`configure()`开始新实例行程时重置，`bind_combat_context()`、H与开发补血不重置次数。只读 `charge_pending/charge_used/attack_phase/locked_direction/charge_distance/recovery_remaining` 供表现和检查，查询不修改状态。Wave的 `get_night_enemy_composition(night)` 增加 `spearman` 键，`spearman_living_count`返回存活长枪数；优先保留精锐槽，再从非首轮普通槽替换0/0/1/1/2人。默认普通12、精锐24、长枪22生命；显式F2继续绝对覆盖全部敌种。普通/精锐原攻击规则保持，长枪冲锋不写GameSession、地图或共享配置。

### 兵营、地面兵与占位（0.15）

统一尺寸和跨格设施测量以[建筑占位表](BUILDING_FOOTPRINTS.md)为准。BuildManager新增 `get_footprint_size(kind)->Vector2i`、`get_footprint_cells(anchor,kind)->Array[Vector2i]`、`get_footprint_rect(anchor,kind)->Rect2`（全局）、`get_building_at(cell)->DefenseBuilding`。`grid_cell`统一为西北anchor，`DefenseBuilding.footprint_size/get_occupied_cells()`描述本局完整占位；原1×1中心不变，3×3兵营在九格中心。合法性逐格检查后由GameSession一次扣款。兵营继承已有被动阻挡组件，`get_blocking_barricade()`兼容查询兵营与拒马；`get_barricades()/can_remove/try_remove`仍只处理木拒马。

`Barracks`独占已产数、待产计时和出生实例列表，提供 `bind_garrison_context(leader,wave,session,map,gates,build_manager,actors_parent,slot_base)->bool`、`set_level(map)`、`get_soldiers()`、`get_production_status()`及 `soldier_spawned(soldier: Follower)`。首次绑定后白天/黎明每0.8秒产1兵，一次仅1盾2枪；重复绑定或阵亡不补员。出口阻塞不消费人数，H禁碰撞并冻计时，重绑Level不重置队列，营毁已出生士兵继续战斗。兵营network_role为none，不进 `get_defenses()`、信号或侦察。

`GroundSoldier extends Follower`复用现有导航与跟随/驻守，拥有 `unit_kind/display_name/get_combat_status()`、近战前摇、方向盾伤与2敌拦截槽；其继承弓箭保持禁用。公开 `can_intercept()/can_intercept_enemy(enemy)/try_acquire_interception(enemy)/unregister_intercepted_enemy(enemy)/release_interceptions()`由长牌手拥有登记，敌军保存一个持有者引用。敌军的 `bind_interceptor(soldier)->bool/get_interceptor()/release_interceptor(soldier)`使用Node结构接口，避免Wave场景反向预加载士兵。冲锋扫段接触牌手后停下并结算一次有效伤害；近战伤害优先调用 `take_melee_damage(amount,attacker)`，其他目标沿用 `take_damage(amount)`。离岗、死亡或退出释放登记，原敌军锚点/路线进度保留，超容量可突破，乡民和友军不增加身体互阻。

地图入口监听出兵信号，将新兵加入原 `followers`、点选/Q/V/B/右键指令和Wave目标源。`EvacuationManager.add_follower(Node2D)->bool`只登记新领队，不重置12乡民或既有队伍。Wave遍历存活领队前先过滤已释放节点，避免将已释放引用传入有类型的目标接口。H和Home沿用现有状态规则，完整重开销毁兵营/营兵并恢复原两随从。

### 舟载登陆与携梯小组（0.16）

`AssaultSquadDefinition`是仅存配置的Resource，`data/enemies/boat_squad.tres`与`ladder_squad.tres`分别保存 `carrier_kind/passenger_kinds/max_health/speed/deploy_duration`。两组默认各6人，组合为4普通持刀者、1善刀突击者、1长枪手。`WaveManager.register_enemy_scene(kind,scene)->bool`扩展本局兵种注册表，拒绝空ID、非RouteEnemy场景或重复ID；以后在预设中引用已注册的新ID即可组合，不需要修改载具类。预设有效性先整组检查，未知ID不导致少刷乘员。

`AssaultCarrier extends RouteEnemy`提供 `configure_assault(transport_path:PackedVector2Array,core,definition)->bool`、`get_carrier_kind()/get_passenger_kinds()/get_transport_points()/get_target_radius()/allows_water_shots()`，以及 `carrier_kind/attack_phase/passenger_count/has_released`只读状态。点列为全局坐标副本。处于移动、架设或登陆准备时，只有载具实例登记在Wave目标表中，没有可单独受伤的隐藏乘员；定义不保存本局耐久、进度或已释放标记。携梯载具遇关闭门、拒马或兵营会停步按既有结构伤害节奏破障，仍不生成独立乘员。

载具只发一次 `squad_released(carrier,reason)`：正常为 `landed/climbed`，击破为 `destroyed`，自身不先发普通死亡或自行移出活表。Wave原子接管结果：舟被击破时 `drowned_count`一次增加全部乘员数，移除载具，不实例化落水敌人；梯被击破则在合法地面释放整组，沿真正城门路线推进，不继承攀墙能力。正常部署完成后先登记完整6名敌人，再注销载具，避免队列空档误触黎明；载具溢出伤害不传递给刚展开的敌人，各兵使用现有场景与独立血量。F2显式绝对血量覆盖继续作用于当前载具及后续展开士兵，不修改预设Resource。

正常释放前，载具同步询问 `WaveManager.can_release_carrier(carrier,reason)->bool`。Wave一次寻找完整合法落脚与陆路；新兵营、拒马或人员挡住落点时，载具保持可受伤、显示等候并重试，不消费队伍、不刷进障碍。完成释放后的短出舱/攀爬由Wave保存逐人过渡，元数据 `assault_entry_state`区分 `disembarking/climbing/dispersing`；这时人员已是独立可攻击目标，过渡结束才恢复其原有陆路AI。H同时冻结载具、待出队列、过渡时间和耐久，重绑Level不重发队伍；终局停止推进，整局重开清除载具、乘员和本夜溺亡数。

`AssaultRoutePlanner.create_plan(map,kind,routes,branch=0)`依据当前Ground与实际碰撞，运行时构造并缓存全局路径，不重建地图。每类branch为0/1：舟走南村码头/河口渠口，梯走瓮城北墙/东墙，详见[坐标表](ASSAULT_GROUPS.md#当前路线和夜次)。Wave按本局同类出兵次数交替选择整组支路，实例保留独立plan快照与`assault_route_label`，不是复制两组。舟沿连通水道抵岸接旧SouthAssault；梯行军停在外侧干岸，只有明确的架设段跨壕与墙，内落点再接旧EastAssault。提前破梯使用外侧回程及真实南外门，不使用梯段；不恢复NorthAssault或四条WallApproach测试线为正式出兵。

`AssaultCarrier.set_deployment_span(points)/get_deployment_span()`复制全局部署端点，用于架设和R线显示；`make_deployed_ladder(points)->Sprite2D`复用木梯贴图创建短暂可视梯段，Wave独占其通过计时、H冻结和清理。人员一经展开就是独立目标。活动舟线路径内的非阻挡装饰渔船仅在本夜隐藏，黎明、清局和H重绑恢复，地图资源不写回。

Wave新增 `get_carriers()/carrier_living_count/passenger_pending_count/drowned_count`、`get_combat_level()`和 `spawn_assault_group(kind)->bool`。`living_count/get_enemies()`表示当前可攻击目标，`pending_count`表示待生成出兵项；`passenger_pending_count`包含队列及载具内尚未展开的人数。`get_night_enemy_composition(night)`返回 `ordinary/elite/spearman/other/total/foot/boat_groups/ladder_groups/carried`，`total`按人员计数而非载具目标数。默认前3夜仍为3/6/4人；第4夜为1普通＋1精锐＋一舟6人，总8人、初始3目标；第5夜为舟6＋梯6，总12人、初始2目标。预设改人数时组合与总数随配置变化。

F2的“生成舟载组/生成携梯组”明确为开发增兵，只在真实NIGHT、紧凑图模拟启用且核心存活时调用 `spawn_assault_group()`，不读取固定预演夜次，所加队伍参与本夜活表及清场。`ProjectileVisibility.obstruction()`给舟及出舱/攀梯中的目标提供可越过水面图块的射线查询，同时保留城墙、屋舍、山脊及动态障碍遮挡；玩家/随从按载具的实际目标半径命中，不把全部陆上目标的遮挡规则一并放宽。其余玩法和当前验证记录见[战斗原型](COMBAT_PROTOTYPE.md)与[工作流](WORKFLOW.md)。

### 敌方弓手与鸟铳手（0.17）

`RangedRaider extends SwordRaider`复用既有全局路线副本、近身短刀、长牌拦截、有限追击归锚与非核心终点撤退；`Archer`和`MatchlockGunner`是独立敌种脚本/场景，稳定ID为`archer/matchlock_gunner`。远程参数导出为`ranged_damage/ranged_range/aim_duration/reload_duration/projectile_speed`，实例保存瞄准、锁向、有限速弹道、射后恢复/装填和烟火计时，`attack_phase`等只读查询供现有悬停与动作表现使用。`configure()`开始新行程时重置状态，H重绑上下文、F2补血不重置装填进度。

弓手默认16生命、6伤害、176射程、0.65秒瞄准及0.85秒射后恢复；鸟铳手默认18生命、14伤害、208射程、1秒瞄准及3秒装填。两者在瞄准时锁定方向，箭弹沿直线有限速推进，选弹道上第一个合法目标，一发至多命中一次；目标横移可躲开，不在发射后跟踪转向。射线通过`ProjectileVisibility`允许越过水面，城墙、山脊、屋舍、门、拒马等真实实体仍遮挡；命中时重新校验露天、存活与当前局身份。远程伤害走`take_damage()`，不误用只供近战的方向盾减伤；被长牌近身拦截时使用原短刀规则，不无限后撤。核心瞄准点沿用旗台`grid_cell`格心，门与拒马仍沿既有拆障逻辑处理；进入宗祠射程也不能阻止合法近身盾绑定，拦截期间不转射核心。H和终态同时停止瞄准、弹道、恢复/装填及效果计时，死亡中断动作，整局重开清除实例状态。

Wave内置两种场景，但不修改正式出兵预算或舟梯乘员预设。`spawn_developer_enemy(kind)->bool`只接收上述两个ID，要求真实NIGHT、紧凑图模拟启用且核心存活；沿缓存的`EastAssault`加入1个真实敌人，复用存活登记、血量覆盖、清场与重开。F2的两个独立“生成弓手/生成鸟铳手”按钮调用该接口，不读取路线预演夜次，不将开发增兵写回夜次配置。五夜总人数仍为3/6/4/8/12，舟梯各4普通＋1精锐＋1长枪不变；敌军配比按用户要求留待各敌种制作完后统一调整。`YongchangMapLab.describe_enemy(enemy)->String`提供只读说明，悬停复用同一格式：远程显示射击伤害/射程和动作，近战/载具保留原说明。F2内容放在可滚动区以适应新增按钮。操作与表现见[战斗原型](COMBAT_PROTOTYPE.md)，验证结果另记[工作流](WORKFLOW.md)。

### 获救乡民伐木与将士归队（0.18）

`EvacuationManager`在乡民首次进入`RESCUED`时记录实际`rescued_day`，跨日仍在路上的人员不提前计作获救。`get_rescued_records()->Array[Dictionary]`返回`worker_id/rescued_day/villager/home`的新快照，供生产读取，不改变原Villager终态、身份tag或收容计数。出工使用独立`LumberWorker`表现代理，原获救者暂隐，完成后恢复；代理不加入露天乡民或敌军目标表，不新增人口。

`LumberManager.bind(session,level,evacuation,container,gates=null,obstacles=null)`显式注入同一局依赖，拥有每日派工、缓存全局路径、出山/山中/返程进度和表现；提供`get_workers()/get_counts()/get_status_text()`、`set_level(map)`、`set_simulation_enabled(value)`及`counts_changed/delivery_completed(worker_id,amount)`。默认从获救后的下一个`PREPARATION`开始，每人每天一趟、每趟4工料。经北出耕口`(0,352)`与现有桥路，沿`(-144,352)→(-144,640)→(-400,640)→(-448,640)`至后山；路径逐段查询真实地形与动态门障，不能横穿西侧收集渠。山口淡出、山中停留12秒、淡入沿原路返回宗祠，完成返程才申请收入。提前入夜的未完成任务隐藏并冻结，下一白天续行，不跳过剩余路程和劳作；续行占用该日的一趟额度，避免在同一天补发旧趟后再出一趟。

工料唯一写入者仍是`GameSession`。`grant_lumber_delivery(worker_id:int,rescued_day:int,amount:int)->bool`只接受`PREPARATION`、合法正身份/工料和`day>rescued_day`，同一人同一天只支付一次；重复、过早或夜间回调返回false。`lumber_income_today/lumber_total_income`是只读收入，`lumber_delivered(worker_id,amount)`通知实际支付，重置清账，每日收入在推进新日时归零。原固定日收入仍保留；LumberManager只通过此接口领奖，不直接改`materials`。

`AllyRecoveryManager.bind(session,map,gates,obstacles,commander,followers,spawn_point)`管理同一批玩家/随从实例，营兵出生后调用`add_actor(actor)`登记，不创建替代士兵或触发兵营补员。`is_recovering(actor)/get_remaining(actor)/get_status(actor)`只读查询负伤退场、休整、归队点受阻和淡入阶段，另提供`set_spawn_point(point)/set_level(map)/set_simulation_enabled(enabled)`。从0血起计默认30秒，先随机向左或右安全移动最多36单位、用1.2秒淡出，遇墙水可停步淡出；死亡期间保持0血并停用战斗、接应与碰撞。计时到后在瓮城外门前`(896,944)`附近寻找分散合法点，门、墙、水、拒马、兵营或其他实体占用时等待重试；0.8秒淡入完成后恢复原最大血量和碰撞。玩家初始`PlayerSpawn`也在运行时移至该集结点，不改地图源数据或重建场景。

返场随从先在新位置下达有效驻守，再在玩家存活且通路可达时走路归队，不调用会瞬移至领队的`reset_following()`；玩家仍休整则驻守等待，玩家返回后继续尝试跟随，用户手动下的新命令优先。长牌负伤立即释放既有拦截。F2补满让活人退出退场记录并恢复显示/碰撞，不留隐藏的活人。H同时冻结伐木、归队计时和透明度，重绑Level不重置工作或恢复进度；终局停止推进，整局重开清理。入口应先切普通角色模拟、再切RecoveryManager，避免H返回重新启用退场中的身体；覆盖层同样尊重角色可见性/透明度，Home不搬动休整者。`SessionRules`/`default_session.tres`集中提供`lumber_materials_per_worker=2`、`lumber_away_seconds=12.0`、`ally_recovery_seconds=30.0`，入口将值传给对应管理器；资源不保存本局计时或收入。当前时间、收入为可调玩法起值，真实验证记录见[工作流](WORKFLOW.md)，具体试玩说明见[战斗原型](COMBAT_PROTOTYPE.md)。

### 单位框选与取消选择（0.19）

`YongchangMapLab`独占本入口的选择手势和`selected_followers`，选择索引仍引用现有`followers`，其中包含原随从与`GroundSoldier`；不在角色、配置资源或GameSession复制选中状态。选择只接受有效、存活、可见的本局实例，刷新时移除失效选择，地图圆环、人数和按钮共用同一集合，不选玩家、敌军或乡民。

框线与选中圈由入口下独立的`UnitSelectionCanvas`绘制，位于地图上方、普通面板下方，鼠标穿透；F1隐藏界面后仍保留这两项操作反馈。H参考图隐藏战斗世界时只取消手势，保留选择集合，返回紧凑图后再刷新存活/可见资格。

`_begin_unit_selection(point:Vector2,additive:bool)`、`_update_unit_selection(point:Vector2)`、`_finish_unit_selection(point:Vector2)`和`_cancel_unit_selection()`管理按下、移动、释放与取消；参数均为屏幕坐标。只读`selection_drag_active`表示已达到6屏幕像素阈值的框选，`selection_rect:Rect2`返回规范化的屏幕矩形，非框选时为空矩形，供界面表现及检查读取。手势仅在地图可操作区、未建造且未等待驻守点选时开始；移动和松手由入口捕获，越界端点夹到地图范围，取消不产生射击或指令。界面覆盖区拒绝地图点选，也不把被界面遮住的单位选入框。

普通框选替换集合，Shift框选追加；普通短点已选者只移除该人并保留其余，短点未选者替换集合，Shift短点切换个人。个人按钮及已全部选中的营兵组按钮可取消相应成员，Q始终幂等全选；无建造或驻防/护送点选时Esc清空，否则优先取消当前操作。空地短点在松手后才调用原`attack_at(global_position)`，拖框不射击、不下达驻防命令。选择本身不改变单位状态；0.19当时延后的状态交互已由0.20的V/B/N按钮与点选接入。试玩规则见[战斗原型](COMBAT_PROTOTYPE.md)。

### 我方小体积与护送命令（0.20）

`AllySpacingManager.bind(session,level,gates,obstacles,commander,followers)`仅配置本局玩家、随从和营兵：实例独立`CircleShape2D`按缩放换算为6世界单位半径，保留地形第1层检测，并加入我方第2层检测；不改共享PackedScene或敌军/乡民节点。营兵出生用`add_actor(actor)`，H用`set_level(level)/set_simulation_enabled(enabled)`。先装配Spacing再装配Recovery，使后者缓存并恢复当前实例的碰撞掩码；死亡/淡入保持0血且不参与分离，终局不推进。每物理帧在普通移动后做有限局部分离及接触侧让，通过实际身体运动和地形扫圆检查，不越墙水或关闭门。旧的同点驻防单位分开后同步其局部守点，避免被推开后反复回到重叠点；正常已到位的护送接应者不被挪走。

`find_free_destination(actor,point,reserved:Array[Vector2]=[],ignore_gates=false)->Vector2`返回附近可达、地形合法、未与其他活将士身体/驻防或护送目标冲突的全局点，失败为`Vector2.INF`；`formation_destinations(actors,point)->Array[Vector2]`按索引返回分散点。入口对每次成功命令加入`reserved`，多选与单选都走同一规则；原长牌在前、长枪在后的小队偏移保留。`ignore_gates=true`只供护送规划路径，点位本身仍不能落在门体内，实际行进始终检查门状态。导航新增的同名末参默认false，既有调用方行为不变。

`Follower.OrderMode`增加`ESCORT`；`command_escort(point)->bool`保存玩家指定的原接应点，不可达时不替换旧命令。`escort_position`为该原点，`guard_position`为当前行程目标；`has_reached_guard_position`覆盖GUARD和ESCORT到点。`escort_stage`为`assembling/to_refuge/unloading/returning`，`escort_count`为当前集结或批次剩余人数，`get_order_status()->String`提供实际状态文本。`set_escort_destination(point,stage)->bool`和`set_escort_activity(stage,count,paused=false,speed_limit=64.0)`只供本局接应系统推进行程；选择/HUD不复制护送状态。GroundSoldier复用这些接口，移动时不进行到点长牌拦截。

`EvacuationManager.refresh_escort_orders()`沿既有五Hz检测推进每名护送者自己的批次。只计`escort_leader`相同、存活未收容、已结束出屋延时且实际在接应者96单位内的乡民；达到默认`escort_minimum_villagers=3`且领队到点后，锁定该批并往`Villager.refuge_arrival`院前点行进。`bind_spacing_manager(manager:Node)`接入本局Spacing，挑选距院前点不超过40单位的合法停靠位置，无空位则保持集结等待重试，避免多名护送者卡在同一终点。`Villager.is_ready_for_escort/refuge_arrival`只读，`set_escort_slot(slot)`重排本批跟队间隔；未到队者不被算入出发名单。行军速度不高于64单位/秒或最慢乡民速度的90%，有人远落后/在门或拒马前等候时暂停领队。院前交接给乡民原`resume_refuge_route()`，保留独立床位及原终态记账，全批收容或死亡后返原接应点。`release_escort(leader=null)->bool`只释放符合的当前领队，保持乡民原身份、可攻击tag和待援状态，不刷新人、不加收容。

护送者倒地/成功改令/更改接应点后，原批未进入最终院路者待援，可由夜间附近活将士重新接手；不同时归属两队。`GateManager.request_escort_passage(leader,start,end)->bool`使护送者按原安全/威胁判断临时通行，危险时关闭并等待，实际移动不使用规划用的忽略门选项。白天不接应新劳作者，已有夜间批次跨日续行；H/终局冻结批次并保留原人口和命令。入口只对当前选中者执行V跟随、B驻防、N护送点选，按钮显示共同状态或混合指令，不修改未选单位。试玩规则与参数见[战斗原型](COMBAT_PROTOTYPE.md#小体积碰撞与护送指令020)。

## 传警计算约定

先收集中枢和可工作的中继（普通信号塔、前沿哨站），只在它们之间构图。按最新用户调整，距离不超过 **8 格**连边，BFS 得到有效源，再检查终端距任意有效源是否不超过 **6 格**。终端不转发，普通地形不遮挡信号。普通信号塔仅中继；哨站额外提供经过前沿位置/覆盖验证的白天情报，两者不等同。

使用稳定节点身份和网格位置，不以场景树中的排序当作身份。失联后防御攻速乘 0.3、索敌半径乘 0.5；恢复时重新从原始配置计算，不在当前值上反复乘除。建造或销毁集中通知一次网络更新；重开时重新注册当前场景中的节点。

## 阶段与结算约定

```text
白天部署 → 玩家确认开始 → 夜间战斗
   ↑                         ↓ 出生结束且存活敌人清零
下一日准备 ← 确认结算 ← 黎明
                           ↓ 第五夜结束
                         结局界面
```

夜晚不能因计时到点或一小波间歇就结束。原型已在黎明停止生成与攻击，确认次日时只发一次收入；到达旗台的敌人会持续攻击核心并触发即时失守。乡民结算、临时哨、按接应人数给出完整结局仍待 M2。阶段进入 FINISHED 本身不等于获胜。

尚在等待的乡民跨日处理是本轮的实现约定，需要在首次闭环试玩时与关卡节奏一起确认；不得在黎明静默计为死亡。第五夜结束时仍未入堡者计为未接应，结局展示与已死亡人数分开。

## 后续数据资源

完成首个闭环后再引入 `BuildingDefinition`、`EnemyDefinition`、`NightDefinition`：用稳定字符串 ID 标识类型；数值、预制场景和波次放在 `data/`，运行中的血量/连接/进度放在实例上。第一版不引入外部数据库或复杂表格导入器。

美术尺寸先确定：逻辑格 32，角色碰撞与显示分开；精灵可换，角色根节点和交互接口保持稳定。地图使用 TileMapLayer 后，仍通过 Level 接口提供建造数据，不让 BuildManager 依赖某一张图层的节点路径。

### 已交付的 T01 地图接口

`scenes/levels/yongchang_compact_graybox.tscn` 与原比例参考 `scenes/levels/yongchang_graybox.tscn` 共用 `YongchangGraybox` 公开接口。网格原点为地图本地(0,0)，`world_to_cell` 输入全局坐标，`cell_to_world` 返回全局格心；两版均为32单位一格。仅原比例图采用一格8m，紧凑图按玩法格数表达。地图实例通过 `layout_kind`、`map_bounds`、`fortress_bounds`、`pixels_per_metre` 区分布局与边界，紧凑图的 `pixels_per_metre` 为0。紧凑图以 `Ground` 为地表权威，固定设施占地保存在根节点的 `blocked_cells` 元数据；`TerrainMask` 仅作调试，打开G时从当前 `Ground` 重建投影。道路/桥/水/湿地/山麓/山脊本身不允许普通塔，真实建筑/整宗祠院落等占用格由 `is_fixed_occupied` 排除；不再为集合或传警位置预占空地。原比例参考保留其既有遮罩规则。

`Routes/` 和 `Markers/` 提供静态数据，Level 接口保持不变。Wave 按 kind/nights/spawn_enabled 生成，普通白天路线由 ScoutIntel 授权，固定夜次只供 F2 显式开发预演。陆门开口的原静态几何保持，运行 GateController 为四城门与瓮城外门提供门体和耐久；水闸、出耕小门沿用原静态规则。

紧凑图 `Platforms/` 保留 `facing`、`range`、`half_angle_degrees` 静态数据，`platform_covers()` 仍为原几何参考接口；本轮真实 `PlatformBattery` 已改为完整圆形索敌，F 显示当前有效圆形范围，不再受静态扇区限制。两瓮城射击点位置仍为 `(1024,560)`、`(1024,720)`，固定驻防点不能作为普通地面格建造。

`Level.get_refuge_core() -> RefugeCore` 返回紧凑图 `Level/RefugeCore`，原比例图返回 null。入口以 `lab.refuge_core` 持有同一个运行实例；H 参考模式下它暂时挂在入口下并隐藏，不让 Level 替换销毁本局耐久。后续系统应显式获得这个组件或入口传入的引用，不以历史图中的旧 `Core` Marker2D 创建第二个耐久拥有者。

紧凑图的四村静态数据位于 `Villages/North`、`South`、`NorthEast`、`SouthEast`，村节点下保留 `Structures`（有碰撞的屋舍）和 `Props`（装饰）；`GroundMarks` 不再绘制集合圈、三个人数槽和传警角标，四个村落 `Signal*` 预留Marker已删除。每村元数据保留 `label`、`kind`、`capacity`、`route`、`basis`，以及地图本地 `Vector2` 坐标 `assembly`、`signal_site`、`entry`；调用方经 `Level.to_global()` 后用于全局位置。房屋 Polygon2D 的 `footprint: Rect2` 同样采用地图本地坐标，物理阻挡统一在 `Collisions/`。

四村 `capacity` 各为3，总计12，是运行出生批次读取的静态容量。`route` 分别关联 `VillagerNorth`、`VillagerSouth`、`VillagerEast`（东北村，保留旧ID）和 `VillagerSouthEast`。静态路线从集合坐标止于相应城门内的 `entry` 途中点；北村和东北村经北门，南村经南门，东南村经瓮城外门及东门。`signal_site` 仅保留兼容的建议坐标，不创建节点、不占位、不承诺该格合法；放置时重新查询Level。`VillagerSpawn` 保留为东北村集合坐标的兼容标记。EvacuationManager 负责实例化与终态统计，不把本局救援结果写回村节点或JSON。村路与旧路相交时，`route_graph` 在交点拆分边。各村坐标及地形推演边界见[地图说明](YONGCHANG_MAP.md#四村与城外疏散空间)。

`RefugeFromEast`、`RefugeFromNorth`、`RefugeFromSouth` 为入堡后通往收容院的路径，静态元数据仍为 `kind="refuge"`、`counts_as_rescue=false`，不独立产生第二次统计。EvacuationManager 依据村路端点匹配并拼接院路，再走到 Bedroll1..12 中心；统一由 Villager 在完整行程终点结算一次。2026-11-29 用户指定宗祠为最终点后，原门内 entry 已改为中途点。

关于自定义配置资源，见 Godot 官方[Resources](https://docs.godotengine.org/en/stable/tutorials/scripting/resources.html)。
