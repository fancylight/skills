---
name: flow-codex-env-regression
description: 为已部署的业务接口编写和运行 labor-api-regression 套件，在测试环境验收业务流程或在正式环境核验已登记的只读操作，将结果归入当前 Flow 需求。
---

# 已部署环境接口回归

先定位编排根、当前业务 change、目标环境与部署版本。读取需求的业务验收表、约定范围及已有用例。框架通常在编排根的 `labor-api-regression/`，以含 `pyproject.toml` 和 `labor_regression/cli.py` 的实际检出为准。技能包提供用法，Python 框架由项目维护。缺少检出时先定位项目已登记的工具路径，仍缺失则说明运行依赖；用例设计可继续。

1. **设计或修订用例。** 按业务目标、角色与改变结果的分支拆分。将已有 ID、业务预期、步骤及独立回读写入当前需求 `集成测试/test/` 或 `集成测试/prod/` 的 `接口回归用例.md`。新增或改变预期时复核受影响用例。[用例与报告](references/cases-and-evidence.md)
2. **接入与执行。** 在框架的业务套件目录实现绑定，通过本地 CLI 运行。已具备用例时直接选取当前范围。确认实际环境、项目、角色、写入授权及恢复方式；生产仅执行操作目录明确开放的只读项。使用框架会话调用接口，首次登录按需由用户完成，业务回归全程由代码执行。[框架接入与实跑](references/framework.md)
3. **交付。** 核对预期、实际、证据及清理结果。在同环境目录维护 `接口回归报告.md`，并同步需求根 `集成测试.md` 的两个环境汇总与直达链接。保留本机结果，按实际区分未运行、部分验证和外部缺口。[用例与报告](references/cases-and-evidence.md)

本机隔离环境、`st-api-*`、正式 runner 及 result verify 继续走 [flow-codex-test](../flow-codex-test/SKILL.md)。已部署环境的回归只提供对应环境与范围的验收证据。根负责人按 [阶段接收规则](../flow-codex-core/references/lifecycle-stages.md) 核对完整范围后处理需求状态。
