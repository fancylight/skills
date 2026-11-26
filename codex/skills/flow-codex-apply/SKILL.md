---
name: flow-codex-apply
description: 实施已接收的 Flow spec 并完成自查、测试和交付。
---

# Codex Flow 编码

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。

Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

质量要求：读取 ../flow-codex-core/assets/templates/engineering-quality.md 的「实现与审核」。沿用现有结果与授权机制，不增加阶段。

按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md) 处理工作目录、延期和文档收尾；仅已授权委派时读取 checkpoints.md。

## 实现

单对话模式按 `../flow-codex-core/references/first-delivery.md` 执行：当前执行者完成本 spec 后，按 [flow-codex-review](../flow-codex-review/SKILL.md) 的适用检查做只读自查并标明 self，再测试、提交和维护根文档。复用上下文中的需求、BaseRevision、spec 和实际 diff，不重复索取已有输入。跨层风险尽早运行项目小链路，原范围修复只重验受影响部分，不为自查补造 assign、report 或设计产物。

自查、测试及最终结论沿用既有交付记录，不增加报告文件或审核轮次。必要测试证据缺失时如实保留未验证；测试完成后更新同一交付结论，不将自查包装为独立审核。

1. 要求明确提供 `change_name` 和 `spec_id`。
2. 编辑前重新检查期望分支和干净基线。
3. 只对当前 spec 执行已安装的 OpenSpec apply 流程。
4. 实现完成后按 delivery.md 自查、测试、提交和根文档收尾；有明确先编码授权时复用该文档的直接路径。

仅已授权委派时读取 [delegated-apply.md](references/delegated-apply.md)，使用 REVIEW_REQUEST/REPORT_REQUEST 中继和串行 report；单对话不等待中继或调用要求租约的 report。
