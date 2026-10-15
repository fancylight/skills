---
name: flow-codex-kb
description: 维护 Flow 知识库。支持 change 上下文或 feedback 调查报告。持久业务规则、坑点、已知问题、运维指引时使用。
---

# Codex Flow 知识库

读取根 `config.yaml` 的 `knowledge_base` 配置。针对持久业务规则、集成契约、运维指引和可复用坑点提出简短 diff。**先展示具体 diff；已有明确写入授权直接执行，缺授权时请求确认**。

跳过：纯格式调整、无复用价值的 typo、一次性已处理脏数据（feedback 模式可仅 closed 不写 KB）。

由 archive 调用时，缺内容授权的候选先返回 diff，纳入 core [archive-closeout.md](../flow-codex-core/references/archive-closeout.md) 的统一收尾确认；获批后写入、提交、推送核验及工作区回收按该清单执行，不重复请求同一授权。独立 KB/feedback 调用沿本技能原边界，不由归档规则扩大权限。

## 入口 A：change（现有）

**输入**：`change-name`（`.flow/changes/{change-name}/`）

**数据源**：实际需求目录（含已归档需求）的已验证领域事实、最终概要/存储设计、开发文档、实施与验收证据；report 建议必须落盘。必要时补查已关联原对话。

**步骤**：

1. 确认 KB 已启用
2. 读取 change 产物，提取可复用知识

**从概要设计提取（优先）**：
- 优先处理 `## 领域概念` 中 `来源: change`（或 `source: change`）且 `kb_action: 待沉淀` 的行
- 也审查实际证据支持的稳定规则、兼容契约及可复用坑点，不机械限定为词条表；一次性联调修正仍不沉淀。
- 写入 KB 功能域 `## 业务规则` 或术语子表；不复制 change 全文
- `来源: kb` 的词条：archive 时可做「实现是否违反 KB」抽检（可选，本 skill 不自动执行）

**不沉淀**：
- 联调修正、GLW/commit、一次性脏数据
- `kb_action: 无需`
- pass 决策表中纯流程临时约定（除非用户指定沉淀）

3. 按功能域合并候选并去重，以具体diff复用已有授权或请求确认后写入
4. 在根概要设计“知识沉淀处理”回写依据、目标及写入链接/无需理由/已同意的待办；若Git仓库按KB规范提交

## 入口 B：feedback（新增）

**输入**：`feedback/{feedback-id}`（例如 `feedback/2026-07-20-seal-status-mismatch`）

**数据源**：`.flow/feedback/{feedback-id}/调查报告.md`

**步骤**：

1. 确认 KB 已启用；未启用则停止并说明
2. 读取 `调查报告.md`；要求 `status=confirmed`（closed 前一步）
3. 按 `references/feedback-kb-rules.md` 提取清单，**用户确认后**写入 KB
4. 回写调查报告 frontmatter `kb_ref`
5. 更新 `.flow/feedback/_index.md` 对应行
6. 提示是否将 feedback `status=closed` 并填 `closed` 日期

若 `resolution=fix-now` 且 `fix_commit` 为空，写入 KB 前提醒：修复是否已完成。

## 双入口选择

| 用户意图 | 入口 |
|----------|------|
| 需求/spec 完成后的知识沉淀 | change |
| 线上反馈调查结论沉淀 | feedback/{id} |
