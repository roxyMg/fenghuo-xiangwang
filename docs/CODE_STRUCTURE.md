# 脚本索引与维护边界

2026-12-05规范整理时检索105份原脚本，新增审计工具后为106份；2026-12-06素材、昼夜表现、战场操作及远程桥水修复后为130份：游戏脚本56份、独立检查56份、工具18份。目录和命名继续采用[开发规范](DEVELOPMENT_STANDARD.md)，公开接口与本局状态归属见[架构](ARCHITECTURE.md)。

## 游戏代码

| 目录 | 数量 | 职责与主要入口 |
|---|---:|---|
| `scripts/core/` | 1 | `game_session.gd`独占阶段、日数、工料和结束原因 |
| `scripts/data/` | 4 | `session_rules.gd`、`assault_squad_definition.gd`保存配置；`wave_schedule.gd`纯验证波次；`defense_rules.gd`集中城防起测数值 |
| `scripts/actors/` | 7 | `combatant.gd`共享战斗基础，`player_controller.gd`玩家，`follower.gd`指令，`ground_soldier.gd`营兵，`villager.gd`乡民，`lumber_worker.gd`出耕工人，`unit_visual.gd`人物美术表现 |
| `scripts/actors/enemies/` | 8 | `route_enemy.gd`路线基础，`sword_raider.gd`近战，精锐／长枪／远程子类及`assault_carrier.gd`舟梯载具 |
| `scripts/buildings/` | 6 | 防御建筑、虎蹲炮、固定敌台、城门、兵营、拒马的实例行为 |
| `scripts/systems/` | 15 | 出兵、建造／传警、城门、前沿情报、城防升级／集火、接应、伐木、休整、单位间距、战术寻路、载具路线、弹道视线、镜头几何；`day_night_lighting.gd`全局昼夜与建筑点光分配，`dawn_recovery.gd`每夜结束一次恢复 |
| `scripts/levels/` | 4 | `yongchang_graybox.gd`静态地图查询和美术装配；`refuge_core.gd`宗祠耐久；`building_lamp.gd`单灯纯表现；`scenery_art.gd`田地与景物表现装配 |
| `scripts/ui/` | 5 | 主菜单、局外教程、暂停菜单、战斗底栏、`offscreen_enemy_warning.gd`屏外城门敌情；界面读取和请求系统，不复制玩法状态 |
| `scripts/dev/` | 6 | 战局装配入口、地图覆盖层、回合控件、F2调参、波次编辑器及美术查看器 |

`scenes/ui/main_menu.tscn`仍为F5入口，开始游戏加载现有`scenes/dev/yongchang_map_lab.tscn`。没有新增玩法入口、Autoload或运行必需插件。构造与装配留在父场景，规则继续留在对应系统；不按文件长度机械拆出相互依赖的管理器。

远程桥水专项为`tests/test_ranged_bridge.gd`，覆盖射程内跨水射击、射程外合法开火点、返线后重新选敌及长帧推进。`tools/import_user_units.gd`支持`--only`指定新素材，敌弓／鸟铳生产资源追加到既有目录；原七套资源保留。十套图集的比例与角色根节点缩放补偿由既有`UnitVisual`管理，不把碰撞或本局状态写入图集；映射见[精灵说明](ART_SPRITES.md)。

## 本轮规范化

- 展开单行getter、match和if，分开一行多语句，统一类型和局部名称、字典／算式空白，保持规则数值、路径、节点名和有效操作不变。
- `YongchangMapLab.get_build_control(action:String)->Button`按动作名返回现有控件，未知动作或尚未创建时返回null。底栏与入口不再用数字下标识别建筑；旧`build_buttons`数组保留原顺序，供已有检查兼容。
- 当前动作名为`arrow/signal/cancel/network/tiger/debug/barricade/demolish/barracks`。增加建筑时同步入口动作登记与底栏展示列表，不在多个脚本复制一组数字；0.24已用tiger替代outpost。
- 地图开关和底栏动作使用具名回调；驻防／护送共用位置指令准备流程；ScoutIntel共用波次提供者解绑；SessionDebugPanel在换绑、缺失Session和退出时统一处理信号与可用性。
- `tools/check.ps1`把检查名称和脚本路径放在两个有序清单，复用统一启动函数，保留原46组执行顺序、参数和失败处理。添加检查时改清单，不复制整条启动命令。

敌人不同兵种的攻击流程、测试中的独立SceneTree入口、地图生成与战斗寻路中的几何计算具有各自语义，保留其独立实现。地图场景、布局数据和美术不在本轮整理范围内。

## 自动体检与验证

运行无第三方依赖的只读脚本：

```powershell
python tools/audit_scripts.py --json .godot/checks/script_audit.json
```

它遍历`scripts/`、`tests/`、`tools/`中的GDScript、Python、PowerShell，检查UTF-8／LF／末尾换行、行尾空白、GDScript Tab缩进、文件／函数／信号／全局类命名、常见单行分支与多语句，以及代码和场景／资源中的字面脚本引用。Python额外做AST语法解析。报告列出全部文件、行数、函数数、超100字符行数和问题位置；大文件只作为信息，不因体量阻断检查。

体检不会改文件、运行地图生成器或加载场景。它是常见书写模式的检查器，不替代Godot解析器、实际运行或完整代码审查。修改后继续运行：

```powershell
tools/check.ps1 -GodotPath <本机Godot可执行文件路径>
```

检测到Python时，检查入口先执行体检；本机没有Python则明确提示跳过，继续Godot检查，不增加普通运行所需依赖。Godot仍负责GDScript导入、场景连线和运行规则。不要为普通检查加`-RebuildMap`，该参数会生成并覆盖地图。

审计JSON、逐文件本轮基线与临时探针在忽略目录`.godot/checks/`，不作为游戏依赖或提交的缓存。真实检查结果见[工作流](WORKFLOW.md)。

追加素材工具：`import_assault_art.gd`准备舟梯组与独立木梯，`import_ui_art.gd`准备主页与图标，`import_scenery_art.py`准备景物原图与Atlas区域。`test_supplied_world_art.gd`覆盖真实地图铺层、码头与乡民／载具，`test_dawn_and_arrow_rules.gd`覆盖黎明单次恢复、死亡边界和箭塔远程优先。
