---
name: flow-codex-archive
description: 在验证和集成测试后归档已完成的 Flow 需求。用户要求完成或归档 Flow change 时使用。
---

# Codex Flow 归档

Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md) 从实际工作区接手并串行归档；可接收多个明确需求，不从聊天未归档推断完成。读取 [conversation-links.md](../flow-codex-core/references/conversation-links.md) 侧栏同步规则与
`../flow-codex-core/assets/templates/verify-checklist.md`。

## 前置

- 要求本 change 已执行 `flow-codex-verify` **发布 verify（§A+§B+§F）** 且**无 ERROR**（WARN 需用户确认）。**不**要求 archive 前再跑 §C/§D/§E；§F 的 SQL 风险契约和 EXPLAIN 证据缺失均阻断归档。
- 要求用户明确确认、集成测试通过、发版记录完整
- 集成测试：最近一次 `[TEST_VERIFY_RESULT] PASS` 且 `verify_mode: result`，并且 `.flow/changes/<change>/集成测试.md`
  一致；用户明示跳过只允许不需要集成测试的 change，不得将 standalone runner PASS 视为替代
- 集成测试状态中的 authorization ceiling 必须至少为 `result`；任何越级执行、scope violation、stale agent 恢复或
  `MAX_REJECT_ROUNDS` 后未经用户授权的 fingerprint 重置均阻断归档
- 核对期望分支和工作区；当前需求明确未保存产物先按阶段保存规则处理，分支不匹配或未知改动时停止归档，不静默 checkout
- KB启用且 review_on_archive=true 时核对概要设计的知识沉淀处理；候选应有写入引用、无需理由或用户同意的保留待办。批量候选按功能域合并具体diff；已有授权复用，未知不能默认为已处理。
- 首次归档前用 core 的 `assets/scripts/flow-task-status.py check --task <根 task.md> --status completed` 核对权威状态；仅在用户明确批准免集成测试、其它完成条件与 release verify 均满足时，才可先从 `in_progress` 设置 `completed` 并复核。不得从 `planning` 跳级归档。已在目标 archive 且状态 archived 时不重复移动或转换，核对各仓实际归档与提交后按相同最终验收幂等收尾；根 archived 不代表其他仓已完成。

归档根需求和匹配的服务 OpenSpec changes。根目录移到 archive 后，调用 `flow-task-status.py set --task <归档后 task.md> --status archived --expect completed`，确认 `archived`、`updated` 日期及目标路径均正确。按 root-artifacts.md 完成逐仓提交与全工作区最终验收后，才同步关联对话标题与分区并报告整体归档完成；侧栏两项分别报告，失败不撤销已验证的归档结果。

既有日期后缀目录可读取，新根归档保留 change_name，冲突不覆盖。各需求单独报告路径、各工作区提交/剩余文件、KB处理和失败项；任一步失败保留可恢复的真实进度，不宣称全部归档成功。默认不归档聊天或删除 worktree；明确要求清理时仍按 root-artifacts.md 验证长期保留材料、证据、提交及运行资源。
