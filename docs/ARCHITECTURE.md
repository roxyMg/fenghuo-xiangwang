# 烽火相望架构与接口约定

目标是让 A（zz）与 B（roxyMg）分别维护场景，同时把最难验证的传警、战斗、接应关系接起来。以组合场景和显式接口组织代码；共用配置写入 Resource，运行状态保存在场景节点中。Codex 按具体任务参与实现与验证。

## 已实现的基础

```text
YongchangMapLab                  当前 F5 默认开发入口，后续不进入发布版本
├── GameSession                  阶段、日数、工料与失守原因的唯一写入者
├── WorldTint                    按阶段调整地图昼夜色调
├── Level                        可复用地图；默认紧凑版，H 切原比例参考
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

`scenes/dev/` 精简为地图入口和回合控件两个场景。旧 `foundation_lab.tscn`、对应控制脚本与占位网格已移除，避免维护两套同用途的入口。回合规则可通过 `tests/test_game_session.gd` 独立检查，无需加载整张地图；地图接入通过 `tests/test_yongchang_session.gd` 检查。

路线预演默认跟随 `GameSession.day`，固定夜次只是查看器选项，不推动回合、资源或真实刷怪。重置整局重新载入地图入口，连同玩家、镜头、选择格与预演选项一起复位；Home 仅将玩家归位并切至东门视角。

地图比例切换也由现有查看器装配，不另建入口或 GameSession。默认使用 `yongchang_compact_graybox.tscn`；H 切换原比例 `yongchang_graybox.tscn`，不写入阶段、日数或工料。入口保留同一个 `RefugeCore` 运行实例：参考模式下将其暂存并隐藏，返回紧凑图时替换新烘焙副本，保持耐久、毁坏状态和信号连接。旧东门美术仅在原比例参考模式启用，紧凑模式隐藏并禁用材质对照，避免视觉层与新碰撞位置不一致。

已实现的调用：`start_night()`、`report_night_cleared()`、`advance_day()`、`try_spend_materials(amount)`、`report_core_destroyed()`、`reset_run()`；请求成功返回 true，非法阶段、重复终态或资源不足返回 false。外部代码通过 `phase_changed(phase, day)`、`materials_changed(amount)` 更新表现，不直接修改字段。`report_core_destroyed()` 记录 `failure_reason = "core_destroyed"` 并立即进入 `FINISHED`；重置清除失守原因。

初始工料 12、共 5 夜、总乡民 12、目标 8 人沿用 GDD 暂定值。每日收入 6 是工程占位参数，尚非平衡结论。Resource 只存配置，不能把当前耐久、当日资源或连接状态写回共享 `.tres`。

### 宗祠核心的运行状态

`RefugeCore` 把宗祠、收容院与义军旗台作为同一个核心设施，保存本局耐久；`health`、`is_destroyed`、`is_operational` 为只读 getter，`max_health = 100` 为开发占位上限。`take_damage(amount: int) -> bool` 供后续攻击方调用：非正伤害或已毁时返回 false，有效正伤害返回 true；发出 `health_changed(current: int, maximum: int)`，损毁只发送一次无参数的 `destroyed()` 信号。入口监听后调用 `GameSession.report_core_destroyed()`，设施本身不写入回合阶段或日数。失守时回合面板显示“城堡失守”，后续清夜或推进操作不应改写该终态；第五夜正常完成仍只是流程完成。

`GameSession.FAILURE_CORE_DESTROYED` 为 `"core_destroyed"` 常量，`failure_reason` 初始及重置值为空字符串。`report_core_destroyed() -> bool` 在已 `FINISHED` 时返回 false，其余阶段记录失守原因并进入 `FINISHED`。这样迟到的清场或重复损毁不会把已结束的一局改成别的结果。

旗台的 `network_role = "source"` 为传警主源身份，`grid_cell = Vector2i(4, 8)` 对应旗点 `(144, 272)`；原型 BuildManager 根据此格心和 `is_operational` 计算真实 BFS。12 人收容容量和院内位置仍为静态示意，院内后续路线不计救援。C 近景与 H 参考不能治疗或复活核心；重置整局重新建立状态。具体坐标和推演边界见[地图说明](YONGCHANG_MAP.md#宗祠避难院与保护核心)。

## M1 目标结构与职责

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

东侧扩图沿用32单位网格和同一Level接口，外图120×84格。新增地形可带style（salt_pan/rice_paddy/estuary/shore/dry_ground）仅影响显示，碰撞与建造仍由kind和精确多边形决定。props中无village字段的景观挂Level/Landscape，不改变原村Props和劳务选点；tree的blocking footprint同时进入碰撞与reserved禁建，dock只是装饰。view_regions由5项扩至8项，5/6/7键对应索引5/6/7。WaveManager照旧缓存独立Path2D，五条正式东来路线只延长旧岔口以前段，不改变夜次人数或旧内部点列。

| 模块 | 提供的接口或信号 | 调用方与约束 |
|---|---|---|
| Level | `world_to_cell(position) -> Vector2i`、`cell_to_world(cell) -> Vector2`、`is_buildable(cell) -> bool` | 单格 32×32，建筑按格心放置；所有系统共用一个网格原点 |
| RefugeCore（已实现） | `take_damage(amount: int) -> bool`；只读 `health`、`is_destroyed`、`is_operational`；`max_health`、`network_role`、`grid_cell: Vector2i`；`health_changed(current, maximum)`、`destroyed()` | 同一设施保存耐久，毁坏只通知一次；主源格为共享网格 (4, 8)；入口向 GameSession 上报，不由设施直接改阶段 |
| BuildManager（原型已实现） | `can_place(cell, kind: String) -> bool`、`try_place(cell, kind: String) -> bool`；`building_placed(building)`；`get_buildings()`、`rebuild_network()` | kind 为 `arrow/signal/outpost/barricade`，工料 5/3/4/3；只白天建造，拒马允许道路，其他塔不允许。BFS排除拒马，资金统一走GameSession |
| SignalNetwork | `register_node(node)`、`unregister_node(node)`、`rebuild()` | 设施放置、摧毁、重新启用后重算；禁止每帧全量 BFS |
| 信号节点 | `network_role`、`grid_cell`、`is_operational`；`set_connected(value)` | 中枢/中继/终端角色明确；网格距离转为格心欧氏距离 |
| DefenseBuilding | `set_connected(value)`、`take_damage(amount)` | 断联保留近距防守；基础数值不变，派生计算有效攻速和范围 |
| Enemy（原型已实现） | `take_damage(amount)`、`set_max_health(value, refill)`、`bind_gate_manager(manager)`、`bind_build_manager(Node)`；`health_changed`、`died(enemy)` | 路线推进前扫段检查门与拒马，停在最近阻挡前攻击，破坏后继续原动线。死亡只通知一次且不能调血复活；到核心后持续攻击，仍在存活表中等待击杀 |
| WaveManager（原型已实现） | `bind(session, level, core, actors_parent)`；`start_night(night: int) -> bool`；`night_cleared()`；`get_enemies()` | 只缓存 kind=enemy 且 spawn_enabled 不为 false 的路线；显式不出兵的测试线仍留在 Level。真实队列耗尽且存活为 0 才进入黎明；不读取固定预演 |
| GateController / GateManager（已实现） | `set_open(value)`、`take_damage(amount)`、只读状态及伤害信号；manager 的 `bind/get_gates/get_gate/get_blocking_gate/set_simulation_enabled` 和乡民通行接口（见下） | 5 个独立门、各 120 耐久；白天开，夜间 160 单位内遇袭关。乡民只在安全且近门时临时通行；实际门体对玩家/随从/敌军一致 |
| ScoutIntel（已实现） | `bind(session, level, manager)`、`set_level`、`set_simulation_enabled`、`get_revealed_route_ids`、`can_preview_route`、`get_outpost_status`；`intel_changed` | 白天，堡外合法哨站连通且覆盖 384 单位内本夜正式路线的城外线段，才揭示整路。网络/阶段/地图事件重算，断联撤回情报；开发预演必须显式开启 |
| PlayerController / 开发参数（已实现） | `take_damage`、`set_max_health`、`health/is_dead`；WaveManager 的 `set_enemy_max_health`、`enemy_health_setting_changed`；GameSession 的 `set_unlimited_materials`、`can_afford_materials`、`materials_mode_changed` | 玩家/敌人默认 100/12；F2 应用当前与后续敌人并补满，玩家倒地可开发起身，不覆盖核心结局。无限模式保留有限储备与阶段/地形/占位限制，默认和重开均关闭 |
| Villager（已实现） | 保留路径/藏屋/随队/受伤接口；`bind_day_labor(route,kind="labor",slot=0)`缓存全局短线，`is_working`只读查询 | WAITING沿缓存劳务线28单位/秒慢行，到点停1.8秒，H冻计时；不增加工料或撤离进度。入夜HIDDEN，出屋ESCORTING/待援，宗祠才收容；藏屋拒伤，身份tag保留 |
| EvacuationManager（已实现） | 保留bind/接应/快照接口；新增 `set_level(map)` 只重绑导航 | 四村12人，0.2秒检测；waiting+active+gate_waiting+road_waiting+hidden+escorting+escort_waiting+rescued+lost=total。白天只劳务不接应，夜间只活将士接人；黎明仅续行已出发者的宗祠路线。跨日/H保留，终局冻结 |
| Follower / TacticalNavigation（已实现） | `bind_navigation(map,gates=null,obstacles=null)`、`command_follow()->bool`、`command_guard(point)->bool`；`order_mode/guard_position/has_reached_guard_position/is_order_blocked/order_changed`；导航 `find_path/segment_clear` | FOLLOW沿玩家轨迹，脱离后避障归队；GUARD到点后留守射击。不可达命令拒绝并保留原状态。16单位格A*加扫圆体，只查询地形/门/拒马，角色互不阻挡；H保留，Home显式reset |
| Barricade / BuildManager（已实现） | `get_barricades/get_blocking_barricade(start,end,clearance=9)`、`can_remove/try_remove(cell)`；拒马 `segment_hit_fraction()`、`take_damage()`、`is_blocking` | kind=barricade，3 工料/48 耐久；真实物理阻挡与扫段查询，门桥/村口/宗祠预留区禁建，白天可无退款拆除。get_buildings含拒马作占位，get_defenses排除；network_role=none，不中继、不侦察、不接应 |

如果实现发现接口需要调整，先让上下游双方更新本表，再改调用方。不要为绕开依赖临时把所有节点变为 Autoload。

乡民通行专用接口为 `GateManager.request_civilian_passage(civilian, start, end) -> bool`、`get_civilian_blocking_gate(start, end)` 和 `release_civilian_passage(civilian)`，不要调用会主动触发敌警的 `get_blocking_gate()`。夜间近门 64 单位、无敌警时建立 0.75 秒可续通行记录；敌军近门时拒绝门外乡民，已在门洞者先离开。记录用弱引用，救援/死亡/退出/超时/重绑后清理，H 冻结。开门对双方实际生效。

未来袭民敌人统一通过 `get_attackable_villagers()` 或 `damageable_villagers` 获取目标；身份组 `villagers` 与 `faction="civilian"`、`target_tag="villager"` 不因藏屋丢失。可攻击组只含活着、露天、未到宗祠者，包括门内赶路者；藏屋和收容者拒绝伤害。当前普通敌人未增加袭民行为，乡民和敌人均无身体互阻。

障碍查询通过 `WaveManager.bind_build_manager(Node)` 注入现有和后续敌军。敌人/波次只保存 Node 接口，不反向引用 BuildManager 类型，避免 PlatformBattery/DefenseBuilding/WaveManager/BuildManager 形成场景预加载环。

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

`scenes/levels/yongchang_compact_graybox.tscn` 与原比例参考 `scenes/levels/yongchang_graybox.tscn` 共用 `YongchangGraybox` 接口：`world_to_cell`、`cell_to_world`、`is_buildable`。网格原点为地图本地 (0,0)，坐标转换的输入输出为全局世界坐标；两版均为 32 单位一格。仅原比例图采用一格 8m，紧凑图按玩法格数表达，不换算历史米数。地图实例通过 `layout_kind`、`map_bounds`、`fortress_bounds` 和 `pixels_per_metre` 区分布局与边界，紧凑图的 `pixels_per_metre` 为 0。`TerrainMask` 是带地形与禁建数据的 TileMapLayer；墙、水、路、桥、湿地、山麓、中枢预留位、村舍、集合预留区和图外均不能建造。

`Routes/` 和 `Markers/` 提供静态数据，Level 接口保持不变。Wave 按 kind/nights/spawn_enabled 生成，普通白天路线由 ScoutIntel 授权，固定夜次只供 F2 显式开发预演。陆门开口的原静态几何保持，运行 GateController 为四城门与瓮城外门提供门体和耐久；水闸、出耕小门沿用原静态规则。

紧凑图 `Platforms/` 保留 `facing`、`range`、`half_angle_degrees` 静态数据，`platform_covers()` 仍为原几何参考接口；本轮真实 `PlatformBattery` 已改为完整圆形索敌，F 显示当前有效圆形范围，不再受静态扇区限制。两瓮城射击点位置仍为 `(1024,560)`、`(1024,720)`，固定驻防点不能作为普通地面格建造。

`Level.get_refuge_core() -> RefugeCore` 返回紧凑图 `Level/RefugeCore`，原比例图返回 null。入口以 `lab.refuge_core` 持有同一个运行实例；H 参考模式下它暂时挂在入口下并隐藏，不让 Level 替换销毁本局耐久。后续系统应显式获得这个组件或入口传入的引用，不以历史图中的旧 `Core` Marker2D 创建第二个耐久拥有者。

紧凑图的四村静态数据位于 `Villages/North`、`South`、`NorthEast`、`SouthEast`，村节点下分 `Structures`（有碰撞的屋舍）、`Props`（装饰）和 `GroundMarks`（集合/传警预留标记）。每村元数据包含 `label`、`kind`、`capacity`、`route`、`basis`，以及地图本地 `Vector2` 坐标 `assembly`、`signal_site`、`entry`；调用方经 `Level.to_global()` 后用于全局位置。房屋 Polygon2D 的 `footprint: Rect2` 同样采用地图本地坐标，物理阻挡统一在 `Collisions/`。

四村 `capacity` 各为 3，总计 12，是运行出生批次读取的静态容量。`route` 分别关联 `VillagerNorth`、`VillagerSouth`、`VillagerEast`（东北村，保留旧 ID）和 `VillagerSouthEast`。路线从集合点止于相应城门内的 `entry`；北村和东北村经北门，南村经南门，东南村经瓮城外门及东门。`signal_site` 仅指向附近可建格，不自动创建信号节点。`VillagerSpawn` 保留为东北村集合点的兼容标记。EvacuationManager 负责实例化与终态统计，不把本局救援结果写回村节点或 JSON。新增村路与旧路相交时，`route_graph` 在交点拆分边，便于后续行为模块实际转入村路。各村坐标及地形推演边界见[地图说明](YONGCHANG_MAP.md#四村与城外疏散空间)。

`RefugeFromEast`、`RefugeFromNorth`、`RefugeFromSouth` 为入堡后通往收容院的路径，静态元数据仍为 `kind="refuge"`、`counts_as_rescue=false`，不独立产生第二次统计。EvacuationManager 依据村路端点匹配并拼接院路，再走到 Bedroll1..12 中心；统一由 Villager 在完整行程终点结算一次。2026-11-29 用户指定宗祠为最终点后，原门内 entry 已改为中途点。

关于自定义配置资源，见 Godot 官方[Resources](https://docs.godotengine.org/en/stable/tutorials/scripting/resources.html)。
