---
name: flow-codex-assign
description: 按依赖开始实施 Flow specs；默认单对话，明确授权时才委派。
---

# Codex Flow 派发

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。

Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

完整编排入口；不因用户只要求修复已有 spec 而自动派发。按 ../flow-codex-core/references/delivery.md 判断路径，默认当前对话串行。仅委派前核对项目规则与用户授权；不允许时继续单对话，不启动或恢复子 agent。只有已授权委派才读取 checkpoints.md、references/scheduler.md 和 child-agent-prompt.md。

## 派发前检查

先按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md) 识别已有先编码/后补文档授权；有授权则进入直接实施路径，记录待补而不要求完整 design PASS。常规路径适用下列检查。按 git-conventions.md prepare-worktree 准备/复用每仓需求工作区，使用真实路径；不再询问是否隔离。

单对话模式：按 core/references/delivery.md 完成范围、设计、依赖和分支检查，由当前执行者逐 spec 接收并实施；不制造租约中继或独立审核记录。

1. 要求根角色为 `orchestrator`，并明确提供 `change_name` 和选中的 specs。
2. 读取根追踪元数据和依赖状态；只有委派根调度者避免加载服务业务代码。
3. 对每个选中的服务仓库检查期望分支和干净基线。
4. 对本 change 执行 `flow-codex-verify`（`verify_mode=design`，覆盖 §A+§C+§D+§E+§F.1–§F.3）。ERROR 阻断；WARN 按报告中的确认清单处理。已确认且依据未变的项复用确认，只询问新增或变化项。
5. verify 后按 root-artifacts.md 检查并提交当前根设计基线；无变化不空提交。确认每个选中的 OpenSpec 均可 apply，遇到阻断 spec 时停止。
6. 只实施依赖就绪的 specs；同一 Git 仓库串行。

## 派发

首个 spec 已成功接收并真正进入实施时，在根 `task.md` 调用 core 的 `assets/scripts/flow-task-status.py set --task <task.md> --status in_progress`，随后 `check --status in_progress`；派发前的设计校验、阻断、仅生成计划或接收失败均不推进状态。已是 `in_progress` 时幂等。对话标题与分区同步在状态回读后按 platform.md 执行，侧栏失败不回滚 Flow 状态。

单对话依次 receive/apply 并按 delivery.md 收尾；已授权委派时才按 [scheduler.md](references/scheduler.md) 调度。正常返回/交接前按 root-artifacts.md 串行保存派发后的根修改，分别报告服务和根仓提交，再处理新解锁 specs。

仅委派模式的根调度者不实现服务代码；单对话由当前执行者完成实施和根文档收尾。
