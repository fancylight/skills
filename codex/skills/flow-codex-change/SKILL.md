---
name: flow-codex-change
description: 将已批准的需求变更应用到现有 Flow 产物和受影响的 OpenSpec 设计。初始设计后范围发生变化时使用。
---

# Codex Flow 需求变更

本阶段只读盘点、延期和根文件保存按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md)；只读入口不提交，写入/交付阶段只保存本次相关产物。


Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

按 `../flow-codex-core/references/first-delivery.md` 核对变动承诺的提供方、消费者、保存校验和最终输出，声明仍有效证据与必须重验范围。按原 spec 修复并在同一对话收尾，不因变化而强制新开对话。

质量要求：读取 ../flow-codex-core/assets/templates/engineering-quality.md 的「设计与验证、文档与汇报」。沿用现有结果与授权机制，不增加阶段。

读取 `../flow-codex-core/references/platform.md`。要求明确指定需求，写入前说明影响范围。更新根概要
设计、任务追踪、依赖关系和受影响服务的 OpenSpec 产物。重新检查受影响 specs 的 OpenSpec
readiness。读取 ../flow-codex-core/references/delivery.md：原范围修复按 task-md-maintenance.md §3.3 重开原 spec，只有新增范围才用 §3.4 新增 spec；保留旧 Git 提交，以后续提交修复。

需求变更影响 `开发文档.md` 时按 core `assets/templates/dev-doc-update-rules.md` 原位更新，并执行 §A.4 的格式与内容自查。

按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md) 重开：业务/方案需重定回 planning，实施修复回 in_progress；用 `flow-task-status.py reopen --task TASK --status TARGET --expect OLD --reason <已批准原因>` 并 check。已归档需求先核对身份、所有仓库及目标冲突，获准受控恢复到 changes 后才 reopen，不直接改 archive 内状态或覆盖历史。状态回读后按 platform.md 同步。

**新增 spec**：每个新 c 恰好一个 git 仓库；跨仓能力须拆成多个递增 c，禁止 `cN（service-a + service-b）`。写 task 开发顺序须符合 `task-md-maintenance.md` §2.2。

**链路同步**：接口新增、删除、路径、调用方或可见请求/响应变化时，同步概要设计当前接口节、开发文档和受影响的操作链路。新增或变更步骤标 `new`/`changed` 并填 `owning spec`，废弃步骤删除或标注。重跑 `flow-codex-verify` 的设计模式核对 §D/§E。实施后的实际差异统一按 `delivery.md` 收尾。

**SQL 契约同步**：变更新增/修改列表、分页、报表 SQL，或改变 JOIN / 选行 / 过滤逻辑时，**MUST** 同步更新根「数据访问契约」和受影响 OpenSpec；重跑 `flow-codex-verify`（`verify_mode=design`，含 §F.1–§F.3）确认无 ERROR。实现完成后重新设计 SQL 计划验证，归档前执行 `verify_mode=release`。

正式设计变化按需同步根存储契约和 Apifox 本需求说明块；正常再实施前保存已验证设计基线。
