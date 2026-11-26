---
name: flow-codex-receive
description: 将唯一一个已分配的 Flow spec 加载到服务执行 agent 上下文中。在已分配服务任务开始时、设计或编码前使用。
---

# Codex Flow 接收任务

需求阶段与测试环境验收/用户接收按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md)；阶段名称不改变本入口权限和正式测试门禁。

本阶段只读盘点、延期和根文件保存按 core [root-artifacts.md](../flow-codex-core/references/root-artifacts.md)；只读入口不提交，写入/交付阶段只保存本次相关产物。


Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

读取 `../flow-codex-core/references/platform.md`。

## 输入

要求提供 `root_path`、`service_name`、`change_name` 和 `spec_id`。优先使用编排 agent 明确传入的
值；存在多个活跃需求时不要自行推断。

## 流程

1. 读取服务与根 `.flow/config.yaml`，从根 `task.md` 确认当前范围及版本，再读开发文档总览、概要设计的适用章节及所分配的 OpenSpec。
2. 按 core `root-artifacts.md` 查阅相关领域事实、操作链路、知识库和跨服务契约。
3. 确认当前执行 agent 只负责一个 spec，并检查期望分支。
   根 change 已存在时，按 `../flow-codex-core/references/conversation-links.md` 关联当前实施对话；不另建 change。
4. 确认 OpenSpec apply 指令可用。
5. 向进度文件追加 `[RECEIVE] complete`，并概述已接收范围。

遇到产物缺失、分配歧义、分支不匹配或 OpenSpec 指令阻断时停止。

实际服务路径从需求工作区与 git-conventions.md 核对；接收不重新创建已有 worktree，也不自动重置 main。
