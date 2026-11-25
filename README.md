# 烽火相望

以永昌堡抗倭与乡民避难为背景的 2D 俯视角即时策略塔防。使用 Godot 4.7.2、GDScript、Compatibility 渲染器，目标是 2026 年 12 月 6 日前交付 Windows Game Jam 版本。

当前处于 **M0 工程基础完成，M1 最小闭环待开发**。主场景是开发验证工具，可验证 WASD 移动、白天 → 夜晚 → 黎明、五夜流程和工料结算；还没有建造、战斗、传警网络或乡民系统。

GitHub：[代码仓库](https://github.com/roxyMg/fenghuo-xiangwang) · [开发看板](https://github.com/users/roxyMg/projects/2) · [开发任务](https://github.com/roxyMg/fenghuo-xiangwang/issues) · [里程碑](https://github.com/roxyMg/fenghuo-xiangwang/milestones)

仓库与看板均为私有，A、B 已具有相应开发权限。看板已导入 12 项任务，按 Todo → In Progress → Done 推进。当前先做 [T01 灰盒地图](https://github.com/roxyMg/fenghuo-xiangwang/issues/2)，A 同步准备 [T02 网格建造](https://github.com/roxyMg/fenghuo-xiangwang/issues/3) 和 [T03 传警网络](https://github.com/roxyMg/fenghuo-xiangwang/issues/4) 的独立验证场景。

## 从这里开始

1. 在 Godot 中导入根目录的 `project.godot`，用 F5 运行开发场景。
2. 阅读 [开发排期与任务](docs/DEVELOPMENT_PLAN.md)，选定本轮任务与验收标准。
3. 修改系统前阅读 [架构与接口约定](docs/ARCHITECTURE.md)。协作按 [开发工作流](docs/WORKFLOW.md) 进行。
4. 玩法基线保存在 [GDD v0.2](docs/GDD_V0_2.md)。新增玩法先讨论，不在实现时悄悄扩充范围。

团队为 **A：zz / wunendezhong（系统、集成、HUD 与教程）**、**B：roxyMg（战斗、接应、关卡与场景素材）**。Codex 按任务协助实现、排错、审查和运行验证，见 [团队分工与 AI 协作](docs/TEAM.md)。

## 运行检查

PowerShell 在项目根目录执行；每位成员使用自己机器的 Godot 路径：

```powershell
.\tools\check.ps1 -GodotPath 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
```

脚本先导入资源，再验证回合状态、重复结算、资源扣除和重开。场景与输入还要按工作流做一次运行检查。

## 目录

```text
data/rules/       可编辑规则资源；本轮内不改写共享资源
scenes/actors/    可复用角色场景
scenes/dev/       独立开发验证场景，不作为最终发布入口
scripts/core/    一局游戏的阶段与资源状态
scripts/data/    Resource 数据类型
scripts/actors/  角色行为
scripts/dev/     开发场景控制与占位绘制
tests/           可重复执行的关键规则检查
tools/           跨成员可用的检查脚本
docs/            策划基线、排期、架构、协作约定
```

后续目录随实际任务创建，不提前堆空脚本和管理器。`.tools/` 是本机 MCP 依赖；`.mcp/` 是运行检查产物；两者均不提交。`.codex/config.toml` 含本机路径，队友需按自己的环境配置。Godot MCP 是可选开发工具，游戏本身不依赖 Node.js 或 MCP。

目前尚未生成 Windows 导出包，需在 M1 末完成第一次真实导出，并在没有编辑器的环境验证。
