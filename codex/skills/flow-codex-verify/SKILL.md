---
name: flow-codex-verify
description: 只读核验 Flow 领域事实、设计或发布条件；用于对应阶段门禁和定点复核。
---

# Codex Flow 验证

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。 本入口只读，不写状态、标题或分区。

对实际需求目录和明确 verify_mode 只读核验，不修文档、提交、运行 SQL 或测试。领域模式指定 verify_mode=domain。使用 core assets/templates/verify-checklist.md 的对应章节；模式细则按需读取 [modes.md](references/modes.md)。

| 模式 | 适用检查 | 时机 |
|---|---|---|
| format（默认） | §A | 格式复核，未被调用方指定为门禁时不扩展范围 |
| domain | §G | DOMAIN_DRAFT 后；输出 DOMAIN_VERIFY_RESULT 和同一 domain_model_sha256 |
| design | §A+§C+§D+§E+§F.1–F.3 | 正常 assign 前；不检查发布完成度或运行时 EXPLAIN |
| full | §A+§B | 测试前 |
| release | §A+§B+§F | 归档前 |

所有包含 §A 的模式均按 checklist §A.4 执行开发文档验证。运行 A.4.0 核对 §2 表格，再按实际内容核对总览、归位、表达及图文一致性。

design 检查已验证 Fact ID 和适用根设计边界的传导、根存储设计、开发文档 DDL 和服务契约及 Apifox 同步；明确先编码授权时由 assign 转直接实施，不把延期当作 design PASS。domain 运行 validate-domain-artifact.ps1 后抽查原始事实，结构 PASS 不替代语义。

业务判断按 core [design-challenge.md](../flow-codex-core/references/design-challenge.md) 和 engineering-quality.md 当前适用部分；预期证据按 first-delivery.md。只要存在确证矛盾就不能通过，自查标 self，用户要求的独立审核不能冒充。

文件归属、DDL文本盘点和提交状态按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md)；只运行检查不写入。身份/Git读取按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)，不在本入口绑定或初始化。

输出 PASS/ERROR/WARN 及可定位依据、未覆盖项；ERROR 阻断当前对应门禁。design WARN 输出编排人确认清单；已确认且依据未变的事项复用确认，仅新增或变化项询问。缺证据不能以格式齐全判通过。
