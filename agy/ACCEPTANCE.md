# Antigravity App 安装与验收

本清单交给运行在 AGY App 中的对话执行。使用 Windows 上可用的 PowerShell 7 和 Git。运行 Flow 用例时核对 Python 3.11+、OpenSpec 以及实际测试 runner 要求的 PowerShell 和项目依赖。从隔离工作区开始，应用各项检查所需的任务授权。只用本地 Git 远端和测试数据执行写入用例。

## 1. 安装与发现

在 `skills` 仓库中运行以下命令，将示例路径替换为已有的隔离项目目录：

```powershell
pwsh -NoProfile -File .\agy\install.ps1 -WorkspaceRoot 'C:\temp\flow-agy-sandbox' -WhatIf
pwsh -NoProfile -File .\agy\install.ps1 -WorkspaceRoot 'C:\temp\flow-agy-sandbox'
```

- 预览应返回 `Preview` 和目标路径，隔离项目中对应安装目录的内容不变。实际安装应返回 `Installed` 和 25 个技能。记录脚本输出和插件版本。
- 在 AGY App 打开隔离项目，从 Customizations 核对 Flow Skills 插件及全部 25 个技能。新开 App 对话调用 `flow-codex-status` 和一个流程技能。查看本次实际加载的 `SKILL.md` 路径，确认命中 `flow-agy` 插件，并从同一插件读取 core 引用、模板和脚本。只看到技能名单的结果单独记录。
- 对 `<隔离项目>/.agents/plugins/flow-agy` 记录相对文件路径和 SHA-256。重跑相同安装应返回 `Unchanged`，文件清单和摘要应一致。
- 仅在项目安装验收通过且需要跨项目使用时，另执行 `pwsh -NoProfile -File .\agy\install.ps1 -Global`。全局安装的目标为用户主目录下的 `.gemini/config/plugins/flow-agy`。

## 2. Flow 主链路

使用一条范围很小的沙箱需求。准备编排根、可写服务仓和测试仓，使用本地临时裸仓作为需要的 Git 远端。选一个可断言的本地 HTTP 行为，沿现有 Flow 入口执行设计与设计校验、实施与自查、受控提交、正式测试及归档。记录每一步实际调用的技能、文件、提交和可读原始证据。

- 涉及多个仓库时，先读取编排根和目标服务仓的 `AGENTS.md`。验证从插件所在项目进入服务目录后仍能解析同一插件资源。默认在当前对话串行执行。
- 用 `flow-git.py check-branch` 验证错误分支被拒绝。用 `check-commit` 或 `commit` 验证不合规消息被拒绝，核对失败前后 HEAD 与暂存范围。正确提交应有 `audit` 结果，业务、测试、文档提交应符合同一需求身份。
- 核对 `planning → in_progress → completed → archived` 每次写入及回读，尤其是本地测试通过不能单独进入待发版，`archive_pending` 期间仍为待发版。按原 Flow 规则满足沙箱约定的接收和发布条件后再归档。只执行本地用例时，将结论限定在沙箱环境和实际断言。
- 核对测试 controller 使用既有的授权、预算、版本锁和证据。报告 runner 的实际退出结果和业务断言。缺少任何正式运行条件时，记录阻塞点和已完成部分。

## 3. Codex 隔离

- 从适配前基线 `6fd3380` 和实际验收版本分别取得干净检出，使用同一 PowerShell 从各自源码运行 `codex/scripts/build-skill-package.ps1`，分别指定两个尚不存在的系统临时目录为 `-TargetDir`。比较两个包的完整相对文件清单和逐文件 SHA-256。应完全一致。
- 验收候选仍在工作区时，将本次候选改动复制到第二份干净检出，记录基线和复制范围，再执行比较。
- 在第 1 节安装前后，对本机 Codex 技能目录、配置文件和 Hook 文件以只读方式比较存在性、相对文件清单及 SHA-256。应一致。报告检查范围和差异状态，避免把配置正文或凭据写入验收报告。

## 4. App 外部能力

- **浏览器**。通过 App 实际可用的浏览器，在已授权测试环境完成一个与现有站点手册对应的只读操作。记录页面、登录态、关键断言和工具。缺少能力或登录态时报告原因。
- **Apifox**。按现有 Flow 接口规则检查已授权的测试项目，记录真实读取或写入回读结果及接口标识。沿用原有写入权限和缺失依赖的门禁。
- **Flow Board**。从已登记的沙箱事项验证来源和状态的只读查询。旧 MCP 未声明 `antigravity` 时，应跳过关联并继续主流程。升级后使用 App `SessionStart` 的 `conversationId`，或用户明确给定的当前对话 ID，对同一事项调用两次关联，核对回读只有一条 `antigravity` 关联。检查 AGY 没有调用 Codex 侧栏工具。若只验证了用户给定 ID，单独记录 Hook 未验证。

最终按每项提供 `PASS`、`FAIL`、`BLOCKED` 或 `NOT_RUN`，附 App 版本、仓库版本、实际工作区、输入、断言及证据位置。缺少工具或未执行的步骤写明原因和覆盖边界。

## Flow Board 仓库交接提示词

> 请在 Flow Board 仓库接入 Antigravity App 的对话关联。保留工作区已有改动，检查并扩展 MCP `link_conversation`、HTTP `/api/links`、看板关联表单与展示，以及现有 `flow-board link` 的平台枚举，新增 `antigravity`。沿用现有 `threadId` 字段保存 AGY 的 conversation ID，复用既有去重键、角色和存储版本。AGY 关联支持保存、展示、复制 ID 和移除。Codex 对话深链、分区观察和分区规划继续按现有 Codex 规则执行，Flow 状态仍由原有流程管理。请在隔离数据上验证 AGY 关联、重复提交、回读和移除，并回归既有三个平台及 Codex 分区行为。完成后回传提交 SHA、新 MCP 工具的实际参数契约和验证结果，供 AGY App 验收使用。
