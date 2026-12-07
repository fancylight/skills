---
name: flow-codex-system-test
description: 使用 system-test manifest runner 执行 Flow change 的 API/UI/E2E/CDC 测试并收集原始证据。可用于编排执行或 standalone 复现；runner PASS 不等同完整 Flow 完成。
---

# Codex Flow 系统测试执行

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。 spec/测试代码或一次运行完成不代表根需求已接收，不在此自动推进 completed。

## 本地常驻环境

用户授权本地执行已实现的 v2 用例时，使用同级 core 的 `assets/scripts/flow-test.ps1`。各命令传入 `-SystemTestRepo <测试工作区> -Change <需求>`，必要时传 `-OrchRoot <编排根>`。

1. 先备好项目底本、配置、启动脚本和启动期必需的外部桩。用 `env up` 选用已有中间件并启动服务，`env doctor` 检查当前实例的身份与健康。
2. 用 `run [-ScenarioIds <ID[]>]` 对就绪环境批量执行。沿用现有的用例准备、业务断言、原始报告和定向清理。记录实际首条业务断言耗时，未埋点记未知。
3. 服务构件改变后用 `env restart <服务 ID>` 只更新该服务，再重跑。同仓多模块或有未提交改动时，按实际构件影响选择要更新的服务。需要释放本需求的常驻进程时用 `env down`。

本地路径使用既有 resolved manifest 的拓扑和当前服务身份，结果为 standalone 证据。项目需接入支持常驻环境的同一版本 runner。下面的就绪认证及 controller 步骤适用于既有正式编排路径。

声明、实现和审核正式存储就绪检查及恢复旧需求时，读取 [test-readiness.md](../flow-codex-core/references/test-readiness.md)，核对实际数据源、只读报告必需项和当前 worktree 受控认证能力。

进入运行按 `../flow-codex-core/references/test-observation.md` 记录 execution，离开时记录下一阶段或暂停；计时异常不阻断执行。


用户已授权整理/切换现有工作目录并继续测试时，旧 controller 绑定不符由 Agent 按 test-execution-cycle.md 的 rebind 同步业务仓/测试仓；兼容无 execution 的旧状态，不重复确认，不先启动测试来获得迁移资格。仅真实仓库身份冲突、缺失产物或残留运行资源需要具体处理，不能把过时绑定当成用户目录错误。


业务服务默认直接从本次已有业务开发 worktree 构建和启动；测试代码使用已有测试仓 worktree。两者可以位于编排根目录外，不要求另建第三个“运行副本”。保留 manifest 明确路径、Git revision、构件指纹及启动契约校验。仅存在明确隔离需要且用户已授权时才增加副本，不能为满足目录限制复制代码。


正式测试先读取 `../flow-codex-core/references/test-execution-cycle.md`。已接入 execution 的需求使用 `flow-test.ps1 status`，按其 prepare/advance/resume 路径推进；以下旧 next/租约步骤仅用于尚未接入的需求。允许已审核的最小切片先正式运行，其余场景保持未验证；同一对话继续，不新增用户阶段。

初始化后，当前有效授权从 controller `authorization.maxPhase` 及 grants 读取；manifest.testAuthorization 仅为初始授权。用户追加授权按 core/references/test-controller.md 的 grant-authorization 入账，不从 next 推断、不要求重复授权、不改 manifest 来伪造授权。

质量要求：读取 ../flow-codex-core/assets/templates/engineering-quality.md 的「测试与排障」。沿用现有结果与授权机制，不增加阶段。

读取 core platform、`../flow-codex-core/references/test-controller.md`、runtime-contract 和 local-pitfalls。不得修改业务服务代码、整体 mock SUT，或操作 manifest
预留 ID 外的数据。

执行已有用例先读取 ../flow-codex-core/references/test-execution.md；复用适用的项目执行路径，不重新设计测试或维护环境。

## 输入与定位

要求 `change_name`、`testAuthorization` 和 design verify 已核验的配置契约。v2 使用 `environment`、
`configuration.targets/ownership/environmentFile`、`suts`、`runner` 和 resolved fingerprint；v1 保留 `configurationSource`、`requiredEndpoints`、`connectivityProbe`、`ownership` 旧契约。`suite` 可选。`execution_mode` 为
`orchestrated` 或 `standalone`，未由 `flow-codex-test` 委托时默认为 standalone。任何模式均不得绕过授权：
ceiling<execution 时拒绝运行和服务启动，说明缺少的授权。配置契约缺失/漂移或探针失败只拒绝依赖该配置的运行；在既有授权内修复、重新解析并复验，不将普通环境故障自动当成授权不足。解析根 config、概要设计、manifest、test-design、test-plan 与 system-test 仓。

## 执行

orchestrated 模式先要求 controller `next=RUN_ONCE`，验证当前 harness certification 后调用 `start-run`；只有 controller 已原子持久化 `TEST_EXECUTING` 才运行 manifest 唯一命令。v2 manifest 调用 `system-test.ps1` 时必须把 active run 的 configuration fingerprint 作为 `-ConfigurationFingerprint` 传入。结束后要求 `next=AWAIT_RUN_RESULT`，以当前 active run 的 revision/configuration 和原始 evidence 调用一次 `record-run`。start/record 任一步失败都不运行或重跑。standalone 模式不写 controller state，也不完成 Flow。

v2 `-ScenarioIds` 支持 standalone smoke 或由 flow-test.ps1 登记的正式切片；仅从 `testCasesContract.path` 的 canonical 派生契约选取精确测试方法，
将 `${FLOW_TEST_FILTER}` 与 `${FLOW_TEST_REPORT_DIR}` 交给 runner 命令。空选集、未知 ID、零匹配、缺失或越界报告、skipped 均失败。
结果必须 `fullSuite=false`，不能登记全量 PASS。新证据写入 `evidence/runs/<run-id>/`，保留旧全量结果和控制状态。
配置中心是本地 dev 配置唯一来源；Git 忽略且 `ownership=human` 的本地文件允许已有凭据，完整文件摘要参与指纹，
日志脱敏后才能进入 evidence。测试夹具使用 `FLOW_RESOLVED_MANIFEST` 查找同一配置，不维护第二份连接凭据。
run 前必须执行项目环境准备（根 `.flow/test-environment.json`）；仅复用或启动明确允许的既有容器，ES/Kafka 等按本次依赖选择，禁止为隔离自行创建替代容器。无项目清单时外部中间件只执行只读探针。配置中心与所有必要服务继续通过 runner 的配置、身份、健康及消费者证据检查后才投递业务输入；无法确认的占用端口只拒绝对应启动，不停止独立工作。
WireMock 本次 mapping 的注册及响应验证放在 `runner.prepare`，失败立即阻断 SUT/业务执行；`runner.cleanup` 仅清理本次夹具。
服务启动默认 120 秒，业务 suite 默认 600 秒；启动适配器同步等待子进程，清理只针对已验证 PID/启动时间的本次进程树。

1. 在 ceiling>=execution 且 implementation PASS 后，在测试仓执行 scope guard（写入仅限 evidence；运行命令按
   health/service/api/runner 传入对应 `-Action test -CommandKind`），再执行设计声明的最小健康检查，
   以 `-ExecutionMode <execution_mode>` 执行 run；runner 管理启动、seed、测试、原始报告、evidence 和 cleanup。
2. 验证 required suite 无 skipped，原始 Surefire/Playwright 报告与 summary 的计数一致；缺原始报告或不一致即 FAIL。
3. 对设计声明的 SQL 风险，仅执行 plan 指定的最终列表 SQL/count 的只读 EXPLAIN；保存脱敏参数、时间、环境、阈值。
4. 无论 PASS 或 FAIL，都必须生成 evidence index、原始报告索引和脱敏后的日志/桩/数据库证据目录（v2 使用 `evidence/runs/<run-id>/`；v1 使用 `evidence/current/`）。
   FAIL 时还必须生成 `failure-report.md`：覆盖每个 failure/error 的场景、方法、分类、确定性、首个证据和建议动作；原始
   报告缺失时明确标记 unavailable 与 `UNDETERMINED`，不得猜测业务缺陷或泄露 secret。
5. orchestrated 结果将摘要镜像到根 `集成测试.md` 的本机集成测试区块，保留已有的测试环境与正式环境接口回归区块；standalone smoke 只保存本次证据，不覆盖全量摘要。不得修改 task、概要设计或推导 Flow 完成。ceiling=`execution` 时，结果只可
   标记为 runner evidence，`next: STOP_AWAIT_USER_AUTHORIZATION`；不得自动进入 result verify。

## 结果

```text
[SYSTEM_TEST_RESULT] PASS | FAIL | BLOCKED
change_name: <name>
execution_mode: orchestrated | standalone
flow_completed: false
suites: <comma-separated suites>
passed: <count>
failed: <count>
skipped: <count>
evidence: <absolute path>
sql_plan_evidence: <absolute path or none>
retained_state: true | false
cleanup_command: <command or none>
failure_report: <absolute path or none>
triage: CONFIG_INFRA | TEST_HARNESS | DATA_SCHEMA_CONTRACT | SUT_BUSINESS | UNDETERMINED
next: flow-codex-test-verify result | blocked
```
