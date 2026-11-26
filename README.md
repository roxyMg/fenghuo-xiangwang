# 烽火相望

以永昌堡抗倭与乡民避难为背景的 2D 俯视角即时策略塔防。使用 Godot 4.7.2、GDScript、Compatibility 渲染器，目标是 2026 年 12 月 6 日前交付 Windows Game Jam 版本。

当前处于 **M0 工程基础完成，M1 最小闭环待开发**。默认入口为 `scenes/dev/yongchang_map_lab.tscn`，在永昌堡地图中验证 WASD 移动、白天 → 夜晚 → 黎明、五夜流程和工料结算；还没有建造、战斗、传警网络或乡民系统。

永昌堡 **2D 全堡地形灰盒**：按 F5 直接进入，查看城墙、四门、瓮城、内外水系、周边关键地形与五夜路线预演。顶部按钮控制真实回合；“测试：本夜已清空”是开发用的手动结束夜晚入口。路线预演可跟随当前日数，也可独立选择第 1–5 夜，选择预演不改变回合或工料。`1–4` 切视角，`R` 路线，`G` 地形/禁建格，`I` 推演范围。外围建筑已省略，地形推演与史料边界见 [地图说明](docs/YONGCHANG_MAP.md)。地图本体在 `scenes/levels/yongchang_graybox.tscn`，提供 32 格建造接口、Path2D 与标记点，供后续系统接入。

`scenes/dev/` 只保留两个场景：`yongchang_map_lab.tscn` 是统一入口，`session_debug_panel.tscn` 是自动加载的回合控件，无需单独运行。原基础验证场景及其占位网格已移除，回合规则仍由共享的 `GameSession` 和独立检查脚本维护。

GitHub：[代码仓库](https://github.com/roxyMg/fenghuo-xiangwang) · [开发看板](https://github.com/users/roxyMg/projects/2) · [开发任务](https://github.com/roxyMg/fenghuo-xiangwang/issues) · [里程碑](https://github.com/roxyMg/fenghuo-xiangwang/milestones)

仓库与看板均为私有，A、B 已具有相应开发权限。看板已导入 12 项任务，按 Todo → In Progress → Done 推进。当前先做 [T01 灰盒地图](https://github.com/roxyMg/fenghuo-xiangwang/issues/2)，A 同步准备 [T02 网格建造](https://github.com/roxyMg/fenghuo-xiangwang/issues/3) 和 [T03 传警网络](https://github.com/roxyMg/fenghuo-xiangwang/issues/4) 的独立验证。

## 从这里开始

1. 在 Godot 中导入根目录的 `project.godot`，用 F5 运行永昌堡地图与回合验证场景。
2. 阅读 [开发排期与任务](docs/DEVELOPMENT_PLAN.md)，选定本轮任务与验收标准。
3. 开发前阅读 [开发规范](docs/DEVELOPMENT_STANDARD.md)，修改系统前查 [架构与接口约定](docs/ARCHITECTURE.md)，执行步骤见 [开发工作流](docs/WORKFLOW.md)。AI 协作另读取根目录 [AGENTS.md](AGENTS.md)。
4. 玩法基线保存在 [GDD v0.2](docs/GDD_V0_2.md)。新增玩法先讨论，不在实现时悄悄扩充范围。
5. 参赛交付按 [赛事提交清单](docs/SUBMISSION.md) 准备，AI 使用与赛前内容登记在 [声明记录](AI_AND_ASSET_DECLARATION.md)，素材明细在 [素材来源](docs/ASSET_SOURCES.md)。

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
