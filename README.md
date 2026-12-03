# 烽火相望

2026-12-02（0.20）：随从和营兵可按所选单位执行**跟随[V]、驻防[B]、护送[N]**，驻防/护送再点地图指定位置。护送者在接应点集结本队至少3名乡民，再自动带往宗祠，送达后回原点等候下一批。玩家与将士加入小范围互碰和分开站位，不增加敌军/乡民的阻挡。按钮显示当前状态，混选可分别保留不同指令。详见[操作说明](docs/COMBAT_PROTOTYPE.md#小体积碰撞与护送指令020)。

2026-12-02（0.19）：**左拖框选**随从和营兵，**Shift拖框追加**；再次点击已选单位取消该人，**Esc清空**，Q全选。营兵组按钮也可再次点击取消。空地短点松手射击，拖框不射击；F1全图仍显示选中圈。0.20在此基础上补齐单位状态指令。详见[操作说明](docs/COMBAT_PROTOTYPE.md#单位框选与取消选择019)。

2026-12-01：按用户要求撤回手绘试铺，恢复程序灰盒；拆除东排水渠北侧公路桥及两岸连接路，停用北门分压出兵，第五夜由15人降为10人。盐户村新增通往上方盐田的窄小道，3名乡民白天沿小道往返。**F1** 或底栏“隐藏界面”可切换纯地图画面，再按F1恢复。详见[地图说明](docs/YONGCHANG_MAP.md#北侧撤桥与盐田劳作小道2026-12-01)。

2026-11-30 东侧前沿扩展：外图向东增加32格至120×84格，南侧河口与木码头、中段水网田路、北缘盐田疏林接入现有四村。敌军东出生点同步外移，堡城、村庄与宗祠位置保留。F5后按5看前沿、6看河口、7看盐田；仍为程序灰盒，新增岸线与地形均属玩法推演。

2026-11-30：夜间未接应乡民藏屋，需活玩家/随从近村口带人，出屋后跟接应者到宗祠；白天只在村内劳作，新的接应仅限夜间。随从支持点选、Shift多选、右键地面前往驻守、右键玩家或V恢复跟随，Q全选，B点选驻守。H保留指令与位置。详见[操作说明](docs/COMBAT_PROTOTYPE.md#随从跟随与驻守)。

以永昌堡抗倭与乡民避难为背景的 2D 俯视角即时策略塔防。使用 Godot 4.7.2、GDScript、Compatibility 渲染器，目标是 2026 年 12 月 6 日前交付 Windows Game Jam 版本。

当前已接入 **M1 战斗、城门、侦察与宗祠接应原型**。F5 默认运行 `scenes/dev/yongchang_map_lab.tscn`：两名随从、红球敌军、十二处 360° 驻军、箭塔/信号塔/哨站/拒马、五道门耐久与真实攻门。四村各3名乡民，接应后经城门走到宗祠的12个独立床位才收容；危险门口或拒马前等候。拒马可堵道路，敌军会拆障，白天也可主动拆除。F2 可调血量和开开发无限工料；完整结局与袭民敌人待后续。详见 [试玩说明](docs/COMBAT_PROTOTYPE.md)。

永昌堡 **2D 紧凑玩法灰盒**：按 F5 直接进入，堡内范围按 24×40 格、瓮城按 8×10 格起测，保留四门、两河与十二敌台；东门附近增加四处固定驻防标记及侧射范围预览。城外设置北稻田、南河埠、东北盐户、东南农渔四村的屋舍、生产场景、集合点与疏散路线，每村预留 3 人。堡内西北设置宗祠避难院，包含正堂、两侧厢房、收容区和院前义军旗台；宗祠与旗台为同一个保护核心，受损耐久归零后上报城堡失守。逻辑格仍为 32 单位，紧凑版采用玩法比例，不换算历史米数。`1–4` 分别查看四村总览、东门近村、北村田路、南村河埠，`C` 查看避难院近景，`R` 路线，`F` 射界，`G` 地形/禁建格，`I` 推演范围，`H` 切回原比例参考；参考模式下可用 `T` 查看已有东门材质样例。

顶部按钮控制真实回合。传警按中继8格、终端6格连通，哨站额外侦察敌情；普通白天R受情报限制，F2可显式预演。乡民白天劳务，不因将士或连通设施靠近而撤离；夜间由近村口3格的活将士叫出随队；最终只在宗祠床位结算一次，跨日保留，H冻结，重开恢复12人。拒马不触发接应，3工料/48耐久，阻挡双方；敌军打坏后沿原动线继续。乡民身份和可攻击tag独立，未来袭民敌人有专用目标列表。地图历史与推演边界见 [地图说明](docs/YONGCHANG_MAP.md)。

`scenes/dev/` 的入口只有 `yongchang_map_lab.tscn`，`session_debug_panel.tscn` 是它自动加载的回合控件，无需单独运行；`art_lab.tscn` 是美术查看室（F6），只用于检查生成的精灵图。原基础验证场景及其占位网格已移除，回合规则仍由共享的 `GameSession` 和独立检查脚本维护。

GitHub：[代码仓库](https://github.com/roxyMg/fenghuo-xiangwang) · [开发看板](https://github.com/users/roxyMg/projects/2) · [开发任务](https://github.com/roxyMg/fenghuo-xiangwang/issues) · [里程碑](https://github.com/roxyMg/fenghuo-xiangwang/milestones)

仓库与看板均为私有，A、B 已具有相应开发权限。看板已导入 12 项任务，按 Todo → In Progress → Done 推进。当前先做 [T01 灰盒地图](https://github.com/roxyMg/fenghuo-xiangwang/issues/2)，A 同步准备 [T02 网格建造](https://github.com/roxyMg/fenghuo-xiangwang/issues/3) 和 [T03 传警网络](https://github.com/roxyMg/fenghuo-xiangwang/issues/4) 的独立验证。

## 从这里开始

操作指南已接入当前入口：F5 初始显示，**F3** 或页脚按钮打开，F3 / Esc 关闭；**F1** 保留隐藏／恢复整个界面。第五夜结算或核心失守后显示结果与“再开一局”，分开列出收容、损失和未收容人数。本轮仅选择性整合队友的教程/结算功能，保持当前本地美术与玩法，不接入其素材改版和地图美术叠层。详见 [试玩说明](docs/COMBAT_PROTOTYPE.md)。

1. 在 Godot 中导入根目录的 `project.godot`，用 F5 运行永昌堡地图与回合验证场景。
2. 阅读 [开发排期与任务](docs/DEVELOPMENT_PLAN.md)，选定本轮任务与验收标准。
3. 开发前阅读 [开发规范](docs/DEVELOPMENT_STANDARD.md)，修改系统前查 [架构与接口约定](docs/ARCHITECTURE.md)，执行步骤见 [开发工作流](docs/WORKFLOW.md)。AI 协作另读取根目录 [AGENTS.md](AGENTS.md)。
4. 玩法基线保存在 [GDD v0.2](docs/GDD_V0_2.md)。新增玩法先讨论，不在实现时悄悄扩充范围。
5. 参赛交付按 [赛事提交清单](docs/SUBMISSION.md) 准备，AI 使用与赛前内容登记在 [声明记录](AI_AND_ASSET_DECLARATION.md)，素材明细在 [素材来源](docs/ASSET_SOURCES.md)。
6. 程序生成的人物精灵图、建筑与道具见 [精灵图说明](docs/ART_SPRITES.md)；在 Godot 里按 F6 打开 `scenes/dev/art_lab.tscn` 查看。

官网要求 AtomGit 仓库与对应版本材料，GitHub 用于日常协作。当前尚未建立 AtomGit 交付记录，也未生成正式发行包；正式声明模板开放后需进一步核对。具体要求与材料状态以提交清单为准。

团队为 **A：zz / wunendezhong（系统、集成、HUD 与教程）**、**B：roxyMg（战斗、接应、关卡与场景素材）**。Codex 按任务协助实现、排错、审查和运行验证，见 [团队分工与 AI 协作](docs/TEAM.md)。

## 运行检查

PowerShell 在项目根目录执行；每位成员使用自己机器的 Godot 路径：

```powershell
.\tools\check.ps1 -GodotPath 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
```

脚本先导入资源，再验证回合状态、重复结算、资源扣除、地图门桥通行、路线连续性与夜次配置，以及地图中的回合按钮、预演隔离和整局重开。场景与输入还要按工作流做一次运行检查。

## 目录

```text
data/rules/       可编辑规则资源；本轮内不改写共享资源
data/art/         生成精灵图的清单：占地、尺寸与锚点
assets/art/       程序生成的人物精灵图、建筑与道具贴图
scenes/actors/    可复用角色场景
scenes/levels/    地图、地形、路线与标记
scenes/dev/       独立开发验证场景，不作为最终发布入口
scripts/core/    一局游戏的阶段与资源状态
scripts/data/    Resource 数据类型
scripts/actors/  角色行为
scripts/levels/  地图数据与几何接口
scripts/dev/     开发场景控制与占位绘制
tests/           可重复执行的关键规则检查
tools/           跨成员可用的检查脚本
docs/            策划基线、排期、架构、协作约定
```

后续目录随实际任务创建，不提前堆空脚本和管理器。`.tools/` 是本机 MCP 依赖；`.mcp/` 是运行检查产物；两者均不提交。`.codex/config.toml` 含本机路径，队友需按自己的环境配置。Godot MCP 是可选开发工具，游戏本身不依赖 Node.js 或 MCP。

目前尚未生成 Windows 导出包，需在 M1 末完成第一次真实导出，并在没有编辑器的环境验证。
