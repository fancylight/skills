---
name: flow-codex-design
description: 为 Flow 需求进行领域发现和方案设计；用于新需求设计或修订已有设计。
---

# Codex Flow 设计

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。

先确定本次需求和当前阶段，只问讨论中缺失的事实。用户明确先编码后补文档时按 core 的 root-artifacts.md 和 delivery.md 进入直接实施路径，不以此伪造设计通过。

调查、评估、讨论方案仅做只读分析；只要求领域发现或草稿时完成指定产物，不进入方案设计。完整需求设计在当前对话完成领域、domain verify、方案和 design verify；已授权实施时通过现有 assign／直接实施规则继续，不因阶段结束重新请示。仅设计测试不启动正式测试运行。

## 根模式

1. 身份及工作区按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；根 Git 可选，有 Git 默认准备/复用需求 worktree。创建身份后按 [conversation-links.md](../flow-codex-core/references/conversation-links.md) 关联对话，工具缺失不阻断。
2. 先创建/修复实际需求目录中的 domain-model.md，使用 core assets/templates/domain-model.md.tmpl；读取相关服务代码前准备该服务需求工作区，记录实际基线。领域模型记录影响实现分支的事实、条件/反例、证据和未决问题，领域验证前不生成方案。
3. 输出 `[FLOW_DOMAIN_RESULT] DOMAIN_DRAFT` 及路径；本轮包含方案设计时，在当前对话执行 flow-codex-verify verify_mode=domain，通过后继续。没有同一指纹的 `[DOMAIN_VERIFY_RESULT] PASS`、`phase: DOMAIN_VERIFIED` 和 `domain_model_sha256` 时保持草稿。领域变化使旧结论失效。
4. 领域验证通过后才读取 [root-design.md](references/root-design.md)，承接已验证 Fact ID，完成根设计、存储契约、服务 OpenSpec 和就绪检查。开发文档按 core 模板面向测试和接手开发，设计阶段完成业务规则、必要图示及验收说明；在当前对话实际执行 verify_mode=design，引用真实结果，不以设计自述冒充 verify PASS。

verify 保持只读；授权内的技术问题由设计职责修正，再重验受影响项。仅在未决业务选择、确实缺少权限或外部条件、需要扩大范围或违反明确约束、达到既有时间／重试／审核循环上限时暂停受影响工作，其他已授权工作继续。ERROR 不自行豁免，WARN 沿用现有确认机制，依据未变的已有确认复用。

## 按任务读取

- 设计判断及自查：core [design-challenge.md](../flow-codex-core/references/design-challenge.md)、engineering-quality.md 的设计部分；关键预期按 first-delivery.md，自查标 self。
- 本阶段产物、延期和保存：core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md)。
- 新增/修改接口：core [apifox-contracts.md](../flow-codex-core/references/apifox-contracts.md)；使用 getStructureInfo 后 readEntityDetails，普通实施前实际同步和回读。
- 服务 OpenSpec：只处理已分配 spec，按 [openspec-readiness.md](references/openspec-readiness.md)；承接根事实和存储契约，不擅改根概念或操作链路。

仅已授权委派才使用审核中继。design 不写 KB；来源和候选保留在根设计供 kb/归档处理。
