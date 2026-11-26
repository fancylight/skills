---
name: flow-codex-test-design
description: 为已交付业务代码设计 Flow 集成测试场景和执行契约；不编写测试代码。
---

# Codex Flow 集成测试设计

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。

声明、实现和审核存储就绪检查及恢复旧需求时，读取 [test-readiness.md](../flow-codex-core/references/test-readiness.md)，核对实际数据源、只读报告必需项和当前 worktree 受控认证能力。

先明确需求、当前业务基线与本次范围。业务用例从独立预期建立；用户仅要求用例讨论/预览时只处理该部分，不默认启动正式运行。

- 业务用例及判断：读取已有验收、当前 test-cases.yaml，按 core [design-challenge.md](../flow-codex-core/references/design-challenge.md)、first-delivery.md 和 engineering-quality.md 的测试部分补齐本次关键反例，自查标 self。
- 正式技术设计：读取 [design-workflow.md](references/design-workflow.md)、[manifest-checklist.md](references/manifest-checklist.md) 和所需模板。仅测试仓缺失时加载 [scaffold.md](references/scaffold.md)。
- controller 操作：按 core [test-controller.md](../flow-codex-core/references/test-controller.md) 和 [test-execution-cycle.md](../flow-codex-core/references/test-execution-cycle.md)；已接入需求先 flow-test.ps1 status，不手改/重建 state。新建时 initialize 绑定已提交设计及实际授权；旧预算不阻断新授权的设计开发，不隐含新运行预算。
- 工作区/提交：按 [git-conventions.md](../flow-codex-core/references/git-conventions.md) 复用业务与测试工作区，不另建运行副本；交付按 [root-artifacts.md](../flow-codex-core/references/root-artifacts.md) 保存相关正式产物。
- 计时：已进入正式测试生命周期时按 test-observation.md 记录，异常只警告。

技术设计承接 canonical test-cases.yaml，不反推预期迎合测试实现；提交设计不等于实现或运行通过。
