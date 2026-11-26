# 烽火相望架构与接口约定

目标是让 A（zz）与 B（roxyMg）分别维护场景，同时把最难验证的传警、战斗、接应关系接起来。以组合场景和显式接口组织代码；共用配置写入 Resource，运行状态保存在场景节点中。Codex 按具体任务参与实现与验证。

## 已实现的基础

```text
YongchangMapLab                  当前 F5 默认开发入口，后续不进入发布版本
├── GameSession                  阶段、日数、工料的唯一写入者
├── WorldTint                    按阶段调整地图昼夜色调
├── Level                        可复用永昌堡地图，不依赖验证 UI
├── Player                       独立 CharacterBody2D 场景
├── MapCamera                    地图查看与角色跟随
└── Interface                    独立 CanvasLayer，不受昼夜色调影响
    ├── MapOverlay               地图说明、地形与路线预演
    └── ReviewUI/SessionDebugPanel  回合按钮与状态读数

SessionRules Resource            五夜、初始工料、每日收入、网格尺寸与接应目标
```

`GameSession` 合并了原 GDD 中 GameManager、DayNightManager 和轻量 ResourceManager 的状态职责，减少三个管理器互相推进阶段的问题。这是实现拆分调整，玩法不变。当前无全局 Autoload；重开可销毁本局场景并重建，不让节点引用跨局残留。

地图入口使用共享的 `GameSession`，回合控件独立为 `scenes/dev/session_debug_panel.tscn`，由地图将本局实例传入。控件只调用阶段接口并监听状态信号，不另存一份日数或工料。“测试：本夜已清空”只供手动验证；接入 WaveManager 后应由真实清场条件调用 `report_night_cleared()`。

`scenes/dev/` 精简为地图入口和回合控件两个场景。旧 `foundation_lab.tscn`、对应控制脚本与占位网格已移除，避免维护两套同用途的入口。回合规则可通过 `tests/test_game_session.gd` 独立检查，无需加载整张地图；地图接入通过 `tests/test_yongchang_session.gd` 检查。

路线预演默认跟随 `GameSession.day`，固定夜次只是查看器选项，不推动回合、资源或真实刷怪。重置整局重新载入地图入口，连同玩家、镜头、选择格与预演选项一起复位；Home 仅将玩家归位并切至东门视角。

已实现的调用：`start_night()`、`report_night_cleared()`、`advance_day()`、`try_spend_materials(amount)`、`reset_run()`；请求成功返回 true，非法阶段或资源不足返回 false。外部代码通过 `phase_changed(phase, day)`、`materials_changed(amount)` 更新表现，不直接修改字段。

初始工料 12、共 5 夜、总乡民 12、目标 8 人沿用 GDD 暂定值。每日收入 6 是工程占位参数，尚非平衡结论。Resource 只存配置，不能把当前耐久、当日资源或连接状态写回共享 `.tres`。

## M1 目标结构与职责

以下为待实现的协作约定，不代表节点已经存在。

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

## 先约好的接口

| 模块 | 提供的接口或信号 | 调用方与约束 |
|---|---|---|
| Level | `world_to_cell(position) -> Vector2i`、`cell_to_world(cell) -> Vector2`、`is_buildable(cell) -> bool` | 单格 32×32，建筑按格心放置；所有系统共用一个网格原点 |
| BuildManager | `can_place(cell, definition) -> bool`、`try_place(cell, definition) -> bool`；`building_placed(building)` | 检查全部条件后再扣工料/占位；失败不改变经济和地图；永久建造仅白天 |
| SignalNetwork | `register_node(node)`、`unregister_node(node)`、`rebuild()` | 设施放置、摧毁、重新启用后重算；禁止每帧全量 BFS |
| 信号节点 | `network_role`、`grid_cell`、`is_operational`；`set_connected(value)` | 中枢/中继/终端角色明确；网格距离转为格心欧氏距离 |
| DefenseBuilding | `set_connected(value)`、`take_damage(amount)` | 断联保留近距防守；基础数值不变，派生计算有效攻速和范围 |
| Enemy | `take_damage(amount)`；`died(enemy)` | 死亡只通知一次，引用清理后释放；到核心时也要从存活表移除 |
| WaveManager | `start_night(config)`；`night_cleared()` | 出生队列耗尽且存活敌人数为 0 才发出，连接 GameSession 进入黎明 |
| GateController | `is_open`、`is_destroyed`；`state_changed()` | 玩家近距交互；乡民和敌军读取同一状态 |
| Villager | `set_guidance_available(value)`；`rescued(villager)`、`lost(villager)` | 固定路线；等待位置预先放好；两种终态互斥且只通知一次 |
| EvacuationManager | `start_night(config)`；`rescue_count_changed(total)` | 统计本夜与累计；黎明未入堡乡民暂留等待状态，下一夜继续，最终统一结算 |

如果实现发现接口需要调整，先让上下游双方更新本表，再改调用方。不要为绕开依赖临时把所有节点变为 Autoload。

## 传警计算约定

先收集中枢和可工作的中继，只在它们之间构图。距离不超过 5 格时连边，从中枢 BFS 得到有效信号源。再检查每个终端距任意有效信号源是否不超过 4 格。终端不加入 BFS，不能给另一个终端转发。普通地形暂不遮挡信号。

使用稳定节点身份和网格位置，不以场景树中的排序当作身份。失联后防御攻速乘 0.3、索敌半径乘 0.5；恢复时重新从原始配置计算，不在当前值上反复乘除。建造或销毁集中通知一次网络更新；重开时重新注册当前场景中的节点。

## 阶段与结算约定

```text
白天部署 → 玩家确认开始 → 夜间战斗
   ↑                         ↓ 出生结束且存活敌人清零
下一日准备 ← 确认结算 ← 黎明
                           ↓ 第五夜结束
                         结局界面
```

夜晚不能因计时到点或一小波间歇就结束。黎明先停止生成与攻击，再结算乡民、清除临时哨；确认次日时只发一次收入。M2 接入核心被摧毁的即时失败通道；存续到第五夜再依据接应人数给出完整胜利或守城结局。阶段进入 FINISHED 本身不等于获胜。

尚在等待的乡民跨日处理是本轮的实现约定，需要在首次闭环试玩时与关卡节奏一起确认；不得在黎明静默计为死亡。第五夜结束时仍未入堡者计为未接应，结局展示与已死亡人数分开。

## 后续数据资源

完成首个闭环后再引入 `BuildingDefinition`、`EnemyDefinition`、`NightDefinition`：用稳定字符串 ID 标识类型；数值、预制场景和波次放在 `data/`，运行中的血量/连接/进度放在实例上。第一版不引入外部数据库或复杂表格导入器。

美术尺寸先确定：逻辑格 32，角色碰撞与显示分开；精灵可换，角色根节点和交互接口保持稳定。地图使用 TileMapLayer 后，仍通过 Level 接口提供建造数据，不让 BuildManager 依赖某一张图层的节点路径。

### 已交付的 T01 地图接口

`scenes/levels/yongchang_graybox.tscn` 已提供 `world_to_cell`、`cell_to_world`、`is_buildable`，网格原点为地图本地 (0,0)，坐标转换的输入输出为全局世界坐标。32 单位一格；示意比例为一格 8m。`TerrainMask` 是带地形与禁建数据的 TileMapLayer；墙、水、路、桥、湿地、山麓、中枢预留位和图外均不能建造。

`Routes/` 的原生 Path2D、`Markers/` 的出生点/检查点/门/入堡点可独立引用；新增 `get_route`、`get_marker`、`route_is_available` 和精确几何查询 `is_walkable`。此图尚未注册真实信号中枢或接入 GateController；水闸碰撞和陆门开口只是静态几何。五夜配置仅用于预览，不驱动 GameSession。完整坐标、接口和历史推演边界见 [地图说明](YONGCHANG_MAP.md)。

关于自定义配置资源，见 Godot 官方[Resources](https://docs.godotengine.org/en/stable/tutorials/scripting/resources.html)。
