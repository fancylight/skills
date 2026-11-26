---
name: flow-codex-archive
description: 在验证和集成测试后归档已完成的 Flow 需求，并核对 Flow Board 来源、状态和文档。用户要求完成或归档 Flow change 时使用。
---

# Codex Flow 归档

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。

Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

按 core [archive-closeout.md](../flow-codex-core/references/archive-closeout.md) 完成归档收尾；产物和提交复用 [root-artifacts.md](../flow-codex-core/references/root-artifacts.md)。可接收多个明确需求，不从聊天未归档推断完成。读取 [conversation-links.md](../flow-codex-core/references/conversation-links.md) 侧栏同步规则与
`../flow-codex-core/assets/templates/verify-checklist.md`。

主动按 [archive-board.md](../flow-codex-core/references/archive-board.md) 核对 Flow Board：归档前确认唯一需求、实际工作区、路径、状态及相关文档；本地归档、长期保留集成和回收后的既有节点重新读取。看板读取失败须明确核验未完成，不能以卡片状态或 spec 全勾选代替生命周期与正文验收。

## 前置

- 要求本 change 已执行 `flow-codex-verify` **发布 verify（§A+§B+§F）** 且**无 ERROR**（WARN 需用户确认）。**不**要求 archive 前再跑 §C/§D/§E；§F 的 SQL 风险契约和 EXPLAIN 证据缺失均阻断归档。
- 归档请求授权预检和本地文档/提交准备；未获授权的 KB、push、根文档 main 集成与回收范围在收尾前统一确认。用户已明确授权的目标和范围直接复用，准备并展示实际清单后执行，不重复确认。要求集成测试通过、发版记录完整。
- 目录归档前核验业务交付已合并到最新 origin/main，明确归档资格；具体证据及 squash/rebase 情况按 archive-closeout.md 处理。
- 集成测试：最近一次 `[TEST_VERIFY_RESULT] PASS` 且 `verify_mode: result`，并且 `.flow/changes/<change>/集成测试.md`
  一致；用户明示跳过只允许不需要集成测试的 change，不得将 standalone runner PASS 视为替代
- 适用正式集成测试路径的状态中 authorization ceiling 必须至少为 `result`；无正式 controller 的合规免测路径不补建 state。任何越级执行、scope violation、stale agent 恢复或
  `MAX_REJECT_ROUNDS` 后未经用户授权的 fingerprint 重置均阻断归档
- 核对期望分支和工作区；当前需求明确未保存产物先按阶段保存规则处理，分支不匹配或未知改动时停止归档，不静默 checkout
- KB启用且 review_on_archive=true 时审查候选并准备具体 diff，纳入统一确认；已有授权复用，未知不能默认为已处理。
- 首次归档前用 core 的 `assets/scripts/flow-task-status.py check --task <根 task.md> --status completed` 核对权威状态；in_progress 必须先满足 lifecycle-stages.md 的测试环境验收/用户接收，单项免测本身不足以写 completed，再独立核验本节归档条件。不得从 planning 跳级。已在 archive 的 completed+pending 从当前收尾续作；历史 archived 不重复移动，核对各仓实际提交，真实必要收尾未完才用 begin-archive 加 reason 标记，不批量追改历史。

归档根需求和匹配的业务/测试 OpenSpec changes。移动根目录前调用 `flow-task-status.py begin-archive --task <task.md> --expect completed` 并回读，status 仍为 completed、archive_pending 为 true；移入 archive 后不提前写 archived。按 archive-closeout.md 展示 KB、逐仓 push、根文档 main 集成及回收清单，复用既有授权；非 Git 根及仅本地资料沿原适用边界。必要收尾完成后在长期位置调用 finish-archive，保存最终状态并核验，失败按生命周期规则恢复 pending。全部必要项通过才同步已完成及报告整体完成；侧栏失败分别报告，不撤销已验证的业务归档。

既有日期后缀目录可读取，新根归档保留 change_name，冲突不覆盖。多个需求串行处理，工作区按实际路径去重；同仓多个 spec 共用的需求 worktree 不按 spec 分别删除，共享工作区按 archive-closeout.md 判断。各需求单独报告路径、提交、KB、push、根文档集成、看板最终来源、回收/保留及失败项；任一步失败保留可恢复进度，不宣称全部成功。不自动归档聊天或删除分支；获批清单内符合条件的 worktree 应完成回收，保留须逐项说明原因。
