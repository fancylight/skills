---
name: flow-codex-test-assign
description: 向 system-test 仓派发 st-api 集成测试 spec。仅在当前轮 flow-codex-test-verify design PASS 后使用，不修改业务派发链路。
---

# Codex Flow 集成测试派发

本阶段只读盘点、延期和根文件保存按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md)；只读入口不提交，写入/交付阶段只保存本次相关产物。


进入本技能先按 `../flow-codex-core/references/test-observation.md` 记录阶段 `implementation`；阶段切换、暂停、恢复与交付由 Agent 调用计时入口，运行细分由 runner 生成。计时异常只警告，不阻断测试。


已接入 execution 且有 development 的后续开发，优先按 core/references/test-execution-cycle.md 的 revise / review-design / resume 推进；不套用下文旧 phase、派发租约或报告转换去阻断该路径。原授权范围、测试仓写入边界、代码审核和真实提交仍须满足；resume 不代表运行或结果 PASS。


正式测试先读取 `../flow-codex-core/references/test-execution-cycle.md`。已接入 execution 的需求使用 `flow-test.ps1 status`，按其 prepare/advance/resume 路径推进；以下旧 next/租约步骤仅用于尚未接入的需求。允许已审核的最小切片先正式运行，其余场景保持未验证；同一对话继续，不新增用户阶段。

Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

初始化后，当前有效授权从 controller `authorization.maxPhase` 及 grants 读取；manifest.testAuthorization 仅为初始授权。用户追加授权按 core/references/test-controller.md 的 grant-authorization 入账，不从 next 推断、不要求重复授权、不改 manifest 来伪造授权。

默认单对话按 core/references/test-controller.md 把真实测试租约交给当前执行者继续 receive/apply/report，不创建 agent；多 agent 派发仅在用户授权时使用。

读取 core platform 与 `../flow-codex-core/references/test-controller.md`；只有已授权委派才读取 checkpoints、scheduler、test-child-agent-prompt 和 [test-delegation.md](references/test-delegation.md)。

## 派发前检查

未接入 execution 的常规派发要求 controller `next=ISSUE_IMPLEMENTATION_LEASE`。通过 `issue-lease` 签发唯一 test-implementer lease，单对话交给当前执行者；不得自造 lease、allowlist 或 capability。

1. 根角色为 `orchestrator`，并提供 `change_name`。
2. `flow-codex-verify` 全量 §A+§B 无 ERROR。
3. 当前轮 `[TEST_VERIFY_RESULT] PASS` 且 `verify_mode: design`；其 SUT/test 仓 revision 与当前基线一致。
4. 当前 authorization ceiling（`controller.authorization.maxPhase`）为 `implementation`、`execution` 或 `result`，并有用户明确授权；缺失或
   `design` 时输出 `next: STOP_AWAIT_USER_AUTHORIZATION`，不得派发。
5. config 可解析 system-test 仓，且 manifest、test-design、test-plan、IDS、seed、cleanup 存在。
6. task 中 st-api 依赖的业务 spec 已完成；不得以 task checkbox 或 TEST_DESIGN READY 替代第 3 项。
7. 期望分支及 scoped-clean 基线成立；不明历史改动时停止。

## 派发

单对话依序 receive → apply → 自查 → report，不等待外部 REVIEW_REQUEST/REPORT_REQUEST 接收者，也不制造 REPORT_LEASE；controller 的真实写入租约与范围校验仍须满足。已授权委派按条件参考文件执行。当前执行者可写授权测试仓，不能修改业务服务。正常交接前按 root-artifacts.md 保存根派发记录。
