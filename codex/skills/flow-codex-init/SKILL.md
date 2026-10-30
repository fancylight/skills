---
name: flow-codex-init
description: 初始化根编排目录或服务的 Flow 元数据；用于初始化 Flow 或注册服务。
---

# Codex Flow 初始化

Git写操作按 [git-conventions.md](../flow-codex-core/references/git-conventions.md)；只读任务不绑定或切换工作区。

读取 `../flow-codex-core/references/platform.md`。使用
`../flow-codex-core/assets/templates/`.

生成的仓库顶层 `.flow/` 资料仅保存在本地，不暂存或提交；已有 Git 仓库按 git-conventions.md 登记本地忽略，误跟踪内容的清理须保留本地文件。

## 根模式

1. 探测候选服务仓库，只询问缺失的配置值。
2. 使用 Codex config 模板默认的 `agent_git: flow-v1`、完整 branch_pattern 与中文提交规范；不在项目配置写固定 task_id。渲染 `.flow/config.yaml`、`.flow/onboarding.md`、`.flow/services.md` 和知识库文档。
3. 将根项目角色标记为 `orchestrator`。在已有 AGENTS.md 中幂等合并 assets/templates/flow-delivery-entry.md.tmpl 的 Codex 交付约定；不覆盖用户规则。
4. 探测结果有歧义时，写入前展示待创建文件和候选服务。

## 服务模式

1. 要求提供根目录绝对路径、服务名、spec 工具、测试命令、分支规范、审核配置和知识库配置。
2. 渲染服务 `.flow/config.yaml` 和 `.flow/工作流程.md`，在已有 AGENTS.md 中幂等合并同一交付约定；反馈调查不进入该约定。
3. 将服务注册到根 `.flow/config.yaml` 和 `.flow/services.md` 前，先请求确认。

没有明确确认时，不要覆盖已有 Flow 元数据。
