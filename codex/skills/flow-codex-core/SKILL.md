---
name: flow-codex-core
description: Flow 内部规则、模板和脚本索引；仅由相关 skill 按需读取。
---

# Flow Codex 公共资源

本技能提供资源索引，不是业务流程入口。模板在 assets/templates/，公共脚本在 assets/scripts/；按当前任务读取。

| 本次操作 | 读取资源 |
|---|---|
| change 阶段、测试环境验收/用户接收、重开与归档中断 | [lifecycle-stages.md](references/lifecycle-stages.md) |
| 创建身份、Git工作区或提交 | references/git-conventions.md |
| 根产物、延期实施、阶段保存、接手/回收 | references/root-artifacts.md |
| 根方案涉及职责/依赖或执行顺序风险，及相关设计/实现边界核验 | [design-boundaries.md](references/design-boundaries.md)；领域调查不读取 |
| 归档或续接归档的合并核验、KB、push、回收与看板来源/文档核对 | references/archive-closeout.md、references/archive-board.md |
| 新增/修改接口文档 | references/apifox-contracts.md |
| 需求实施、原范围修复、交付 | references/delivery.md；关键预期按 first-delivery.md |
| 已授权多 agent 派发/审核/汇报 | references/checkpoints.md；当前项目必须允许委派 |
| 正式集成测试状态操作 | references/test-controller.md、test-execution-cycle.md |
| 已部署测试环境回归、生产只读接口核验与需求证据归档 | [flow-codex-env-regression](../flow-codex-env-regression/SKILL.md) |
| 浏览器工作或侧栏关联 | references/platform.md 对应节；不启动 feedback |

只读校验不要求补造派发/汇报历史；feedback 的独立规则不受 change 交付入口影响。平台特有约束见 references/platform.md，已有明确授权优先，不能由流程名称推导委派/发布权限。
