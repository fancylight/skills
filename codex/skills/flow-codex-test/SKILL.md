---
name: flow-codex-test
description: 编排 Flow 正式集成测试及结果验证；根需求另按测试环境验收或用户接收条件推进待发版。
---

# Codex Flow 集成测试编排

本阶段只读盘点、延期和根文件保存按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md)；只读入口不提交，写入/交付阶段只保存本次相关产物。


进入本技能先按 `../flow-codex-core/references/test-observation.md` 记录阶段 `preparation`；阶段切换、暂停、恢复与交付由 Agent 调用计时入口，运行细分由 runner 生成。计时异常只警告，不阻断测试。


用户已授权整理/切换现有工作目录并继续测试时，旧 controller 绑定不符由 Agent 按 test-execution-cycle.md 的 rebind 同步业务仓/测试仓；兼容无 execution 的旧状态，不重复确认，不先启动测试来获得迁移资格。仅真实仓库身份冲突、缺失产物或残留运行资源需要具体处理，不能把过时绑定当成用户目录错误。


旧执行预算耗尽后，用户新授权的设计/开发按 core/references/test-execution-cycle.md 的 revise / review-design 推进，读取 developmentNext；不得把旧 budget-exhausted 当成整个需求永久停止。原轮修复重跑仍受旧预算约束，设计/编码授权不隐含新运行预算。


正式测试先读取 `../flow-codex-core/references/test-execution-cycle.md`。已接入 execution 的需求使用 `flow-test.ps1 status`，按其 prepare/advance/resume 路径推进；以下旧 next/租约步骤仅用于尚未接入的需求。允许已审核的最小切片先正式运行，其余场景保持未验证；同一对话继续，不新增用户阶段。

已具备用例时，排障优先使用本地常驻池快验：`flow-test.ps1 env up -SystemTestRepo <repo> -Change <change>` 一次性拉起常驻服务，用 `flow-test.ps1 run -SystemTestRepo <repo> -Change <change> -ScenarioIds <id>` 快速复验单个失败场景；仅当业务服务构件变更时执行 `flow-test.ps1 env restart <serviceId>`，单纯修改测试夹具或本地基础数据时直接重跑 `run`。正式取证按已审核的切片或全量执行，且在同端口正式执行 `flow-test.ps1 advance` 前**必须先执行 `flow-test.ps1 env down`** 释放常驻端口，避免正式 runner 报端口占用，随后再完成 `advance` 与结果审核。

初始化后，当前有效授权从 controller `authorization.maxPhase` 及 grants 读取；manifest.testAuthorization 仅为初始授权。用户追加授权按 core/references/test-controller.md 的 grant-authorization 入账，不从 next 推断、不要求重复授权、不改 manifest 来伪造授权。

作为根编排 agent 执行。读取 core platform、`../flow-codex-core/references/test-controller.md` 与 `integration-test-result.md.tmpl`。

执行已有用例先读取 ../flow-codex-core/references/test-execution.md；复用适用的项目执行路径，不重新设计测试或维护环境。

## 尚未迁移的旧流程前置

已完成 rebind 的需求以 flow-test.ps1 status 返回的 prepare/resume 为准，不再套用本节旧 next 的 BLOCKED；prepare 仍检查执行授权，不会由目录迁移自动授权运行。以下仅用于未接入新入口的旧流程。

旧状态先经 flow-test.ps1 prepare/rebind 接入统一恢复入口。按 next 连续推进已授权动作；BLOCKED 必须区分可修复输入、授权不足及预算耗尽，不能直接结束整个任务；只有 COMPLETE 才输出全量完成。`VERIFY_ENVIRONMENT` 对 v2 resolved manifest 调用 core
`assets/scripts/validate-test-environment.ps1`；v1 继续消费认证 harness 的最小配置探针。只有结构化 PASS 才调用
`record-verifier -VerifyMode environment`；`RUN_ONCE` 才委托 system-test。

1. 根角色为 `orchestrator`，并提供 `change_name`。
2. `flow-codex-verify` 全量 §A+§B 无 ERROR。
3. 当前轮 `[TEST_VERIFY_RESULT] PASS` 且 `verify_mode: implementation`；测试仓 revision 未漂移。
4. manifest 的 `configurationSource`、`requiredEndpoints`、`connectivityProbe`、`ownership` 已在 design verify 中核验；
   最近一次最小只读探针成功，且其 configuration/revision fingerprint 与 implementation verify 一致。
5. `controller.authorization.maxPhase` 为 `execution` 或 `result`，且为用户已明确授权；否则输出
   `next: STOP_AWAIT_USER_AUTHORIZATION`，不得委托 runner。
6. config 可解析 system-test 仓，且 manifest、test-design、test-plan、fixtures 存在。
7. 不接受 task 勾选、TEST_DESIGN READY、用户要求根代跑或 local-only 替代 implementation PASS。

## VERIFY_ENVIRONMENT

当 `changes/<change>/resolved-manifest.json` 存在且 `sourceManifestSchemaVersion=2`：

1. 以 canonical state path、resolved manifest、独立 `VerifierId` 和结构化 report path 调用
   `validate-test-environment.ps1`；
2. verifier 只读检查输入 hash、test/provider/SUT revision、配置 target、环境引用、managed executable/start script/端口，
   并只执行 descriptor 中 `stage=preflight` 的 external TCP/HTTP probe；
3. verifier BLOCKED/ERROR 时不启动服务或投递；记录失败并在原授权内诊断修复，经 resume 重验，预算不足则收尾；
4. verifier PASS 后，用 report 内完全一致的 test/SUT/harness revision 与 configuration fingerprint 调用 controller
   `record-verifier -VerifyMode environment`；
5. controller 推进到 `TEST_ENVIRONMENT_VERIFIED` 后可在当前对话继续 `RUN_ONCE`，无需另起一轮用户操作。

v1 manifest 没有 resolved manifest 时保持现有认证 harness 探针，不把 v2 verifier 结果伪造给旧配置契约。

v2 `RUN_ONCE` 由认证后的 `system-test.ps1` 按 schema 分派到 `run-resolved-environment.ps1`，并传入 controller state 中完全一致的
`ConfigurationFingerprint`。standalone PASS 仍不得提交为 canonical `record-run` 结果。

## 编排

1. 委托 `flow-codex-system-test`，明确 `execution_mode: orchestrated`，执行最小健康检查 → run；该 skill 写 evidence 与根
   `集成测试.md` 摘要，但不更新 task 完成状态。
2. runner 返回后，只有 ceiling=`result` 才运行 `flow-codex-test-verify result`，传入当前 manifest、业务/测试 revision
   和原始报告路径；仅为 `execution` 时保留 evidence 并输出 `next: STOP_AWAIT_USER_AUTHORIZATION`。
3. result PASS 才勾选 task 的“集成测试执行 PASS”。将结果模板内容写入根 `集成测试.md` 的本机集成测试区块，保留已有的测试环境与正式环境接口回归区块，并输出：

   正式结果 PASS 仅证明绑定范围的测试结果；是否推进根需求按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)。全部当前交付完成，并有约定测试环境验收通过或用户明确接收时才写 completed（待发版）。正式本地结果 PASS 或局部切片完成单独不足以推进；用户接收不补造本节 PASS、不提升 ceiling。实际测试环境验收或用户接收可沿该 reference 独立收口，无需假造本地 runner 记录。

```text
[INTEGRATION_TEST_RESULT] PASS
change_name: <name>
result_verify: PASS
```

4. runner FAIL 时，在 `record-run` 前完成失败 evidence index、原始报告和 failure report 的完整性检查；controller 随后进入
   `TEST_EXECUTED_FAIL`，`next=BLOCKED`，不得调用 result verifier。只有 confirmed 的 `SUT_BUSINESS` 可形成独立业务 Flow
   输入，其余类别只允许在归属仓形成新 revision；同一 revision 不得重跑。
5. runner 或 result verify FAIL/ERROR 时不得勾选 task、不得输出完成；保留 cleanup/阻断指引。

结果回写及 controller 收尾后，按 root-artifacts.md 保存本阶段根与测试仓产物，再报告各仓提交与剩余文件。

独立调试只能直接调用 system-test 的 `standalone`，其 PASS 不完成 Flow。
