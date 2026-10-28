# Flow 归档看板核验交付验证

2026-10-23，北京时间约 14:15。review=self；当前请求未授权子 agent，以下规则审读由当前对话完成，不能当成独立模型行为评测。

## 实现路径与兼容依据

- 归档入口：`codex/skills/flow-codex-archive/SKILL.md` 及其 `agents/openai.yaml`；公共细则新增在 `flow-codex-core/references/archive-board.md`，由 `archive-closeout.md` 的既有节点调用。core 索引、platform、README 和 CHANGELOG 同步入口与能力边界。
- 现有缺口是归档流程未主动调用看板核对实际来源和文档；看板已具备 `list_roots`、`list_items`、`get_item`、`list_documents`、`read_document`、`select_workspace`，无需新增脚本、状态或后台刷新机制。只有归档写入流程允许按已确认身份调整来源偏好。
- 只读调查 `D:/code/self/flow-board` 的 `server/mcp.ts:43–120`、`server/types.ts:10–54`、`server/documents.ts:26–100`、`server/flow.ts:70–113,180–220` 及实际 MCP 响应。package/MCP 标示版本 0.1.0；调查时 Git HEAD 为 `b35f17221f260f16449fa33277e0f65eab0ef904`，以当时工作副本和实际接口为能力依据，不把版本号视作兼容保证。
- 已确认 `workspace.path` 指向 Flow 数据根；文档列表无绝对来源字段，正文返回 `sourcePath`；archive 位置会覆盖卡片状态，须另查 rawStatus 和 task 正文。文档接口仅支持目录内 Markdown，存在深度、数量、大小及符号链接边界。
- 原安装器 `codex/install.ps1` 经 `scripts/build-skill-package.ps1` 复制 skill/reference、共享模板并叠加 Codex 覆盖；候选包执行 `Test-FlowSkillPackage`，受管安装核对清单、备份和失败恢复。新 reference 自动进入包，无需更改安装器或共享模板；本次新增规则仅用于 Codex，旧 Claude 安装不变。

## 核验节点与失败处理自查

| 场景 | 当前规则要求；self 审读结论 |
|---|---|
| 编号对应多个需求、列表截断 | 精确需求目录身份消歧，缩小查询后再 get_item；不会把第一张卡片视为唯一对象 |
| 主目录是旧副本、另一 worktree 同名 | 对照实际 task/绑定/分支角色与真实 sourcePath；仅在正确可选来源唯一时 select_workspace 并重读，否则停止该需求移动/回收 |
| in_progress 且 spec 全勾选 | 沿原完成/测试门禁；归档请求不构成免测试授权，不直接跳 completed/archived |
| 卡片 archived、正文 completed | 当前需求不能通过归档后核验；既有脚本处理正常状态转换，不批量修历史或用看板 repair 跳生命周期 |
| 文件有名字但正文来自旧工作区 | 逐份核对 path、sourcePath 和本地原文；前后 get_item 来源须一致，变化时重读 |
| 文档或 SQL/证据并非每个需求都适用 | 复用当前交付范围和原门禁；不凭看板列表认定缺失材料不适用，不机械补齐全部历史文件 |
| 本地归档后仍待用户确认 | 收尾清单展示归档前/本地归档后结果；保留原 KB、push、回收统一确认，不提前宣称整体完成 |
| 长期集成与回收 | 回收前核验正式保留来源，回收后重新读取状态、列表和正文，当前权威引用不可指向被回收目录 |
| 看板不可用或只有 UI 旧显示 | 分开报告磁盘归档结果、MCP 核验和可见 UI；瞬态读取最多额外一次，不改状态来催刷新，不以本地可读冒充看板通过 |

以上是规则与授权边界审读，**模型行为评测 UNVERIFIED**；未执行另一个模型的完整归档流程，不以文本匹配或自查表作为模型语义 PASS。

## 已执行的确定性验证

环境：PowerShell 7.6.5、Python 3.14.3。skills 起始 HEAD `45da07d1a4145749b6737805ad9320e067cd6cf9`；起始有其他未提交文档修改，保留原样，临时候选包基于当前工作副本构建，不能把全部包差异算成本次变更。

| 执行 | 结果与实际断言 |
|---|---|
| `./codex/validate.ps1` | PASS，25 个 skill 规范检查，无 ERROR |
| skill-creator `quick_validate.py` | 源码与安装后的 archive/core 共 4 次 PASS；Python 默认 GBK 以 `-X utf8` 修正，PyYAML 6.0.3 仅安装到本次临时验证目录 |
| `./codex/tests/test-transactional-install.ps1 -EvidenceDir <临时证据>/transactional-install` | PASS，13 类场景：干净安装、幂等、未知目录保留、定制拒绝、复制失败/中断回滚、坏入口、缺脚本/引用拒绝、WhatIf、提升、配置保留和模板覆盖 |
| 最终源码再次安装到同一临时 target | PASS；备份、安装清单存在，hookChanged=false；清除的是前述回归有意加入的 assign 测试文本，非新增业务功能 |
| `./codex/tests/test-installed-delivery.ps1` | PASS，9 类检查覆盖入口、条件引用、脚本解析、产物盘点、工作区/归档 CLI、API payload、controller 只读和模板覆盖；新 reference 与调用链通过整包引用检查 |
| `py -3.14 -m unittest discover -s flow/scripts/tests -p test_flow_archive.py -v` | 11/11 PASS：最新 main/交付提交、squash 缺映射、实时远端与缺对象/超时、主工作区/脏或锁定工作区拒绝、保留引用、本地长期保留及只读性 |
| `py -3.14 -m unittest discover -s flow/scripts/tests -p test_flow_task_status.py -v` | 3/3 PASS：正常流转保留文档、移动目录前禁止 archived、非法状态转换无写入 |
| `git diff --check` | PASS；既有 Git autocrlf 提示不计为格式错误 |
| 起始修改保留与安装副本核对 | 14 份本次未涉及的起始修改文件哈希相同；README/CHANGELOG 相对起始副本只有本次追加；6 份本次 skill 文件与最终隔离安装副本哈希一致 |

首轮安装/回滚日志及结果位于本机临时目录：`C:/Users/chenk-u/AppData/Local/Temp/flow-archive-board-b07ca8f52e8d4f75829b2e4834e874cc/`。首轮隔离安装 target：`C:/Users/chenk-u/AppData/Local/Temp/flow-install-test-a324dfb1d0e44cacae2ca5942d45114b/target/`。首轮仅验证隔离安装；后续按用户明确授权完成下述全局发布，起始其他修改未混入发布。

## 全局安装与规则回读

2026-10-23，用户明确要求将本次归档增强安装到全局并核对规则。目标为 `C:/Users/chenk-u/.agents/skills`。

1. 全局 25 个受管 Flow skills 与原安装清单逐项一致。复用上次发布的隔离源，先证明其生成包与当前全局包完全一致；安装器、构建器及包检查器与当前仓库版本哈希相同。只向此发布源加入本次六个归档文件，未直接发布当前工作树。
2. 隔离安装及 `test-installed-delivery.ps1` PASS；全包对比确认仅六个文件变化。全局 WhatIf 仅计划更新 archive/core，候选包与隔离验证包一致。复用本轮已经通过且安装器未变化的 13 类事务安装/回滚回归，不重复故障注入到全局目录。
3. 使用原 `codex/install.ps1` 全局安装，返回 PASS、hookChanged=false。最终 25 个 skill 均与候选包及新安装清单一致；实际差异恰为以下六份文件，其余 23 个 skill 无变化：
   - `flow-codex-archive/SKILL.md`
   - `flow-codex-archive/agents/openai.yaml`
   - `flow-codex-core/SKILL.md`
   - `flow-codex-core/references/archive-closeout.md`
   - `flow-codex-core/references/archive-board.md`
   - `flow-codex-core/references/platform.md`
4. 六份文件与仓库本次源码哈希一致。全局安装后再次执行包引用/脚本及交付检查 PASS，archive/core 的 quick_validate 均 PASS。原两个 skill 备份及旧 receipt 与安装前一致；Codex config.toml/hooks.json 原有文件哈希未变化。
5. 直接读取全局归档入口、archive-board 和 archive-closeout 正文，确认归档前唯一需求/来源/状态/文档核验，本地归档后、长期保留后及回收后的回读，读取失败的未完成报告，以及原测试/SQL/合并门禁和回收清单确认均在安装副本中。worktree 回收仍要求长期材料可恢复、资源结束及独占性检查，通过后使用受管应用回收或非强制 Git remove。

备份及发布结果保留于 `C:/Users/chenk-u/.codex/backups/flow-archive-board-20261023-0407537a/`，包含原 skill、旧 receipt、安装返回、最终核对及交付检查结果。完整隔离构建/发布记录位于 `C:/Users/chenk-u/AppData/Local/Temp/flow-archive-global-0407537ade5944c6a633c5265fbacbac/`。本轮安装验证仍未执行真实业务需求归档或回收，模型行为与 UI 刷新未覆盖范围保持下文结论。

## 真实 MCP 只读证据

根 `6993c78056b3`（glm）。仅调用读取接口，没有 select_workspace、状态修复、目录移动、提交、推送或真实 worktree 回收。

1. `list_items(query=LED)` 返回两个需求，编号同为 glw-93411；以精确 ID `led-tenant-server-routing-20261010` 调用 get_item，确认选中 `1f82559534e1`、主工作区 `C:/Users/chenk-u/code/glm/.flow`、分支 main，来源为 `changes/archive/<itemId>/task.md`。status/rawStatus 均 archived、archivedLocation=true、warnings 为空；前后 get_item 来源一致。
2. list_documents 返回 7 份 Markdown。实际读取 task.md、开发文档.md、发版记录.md，返回来源均为同一正式归档目录；分别以返回 sourcePath 本地读取，原文精确比较全部一致（字符数 4523、8419、15442）。这证明本轮三份正文的来源与内容一致，未据此宣称完成该业务需求所有内容/引用的归档复审。
3. 历史反例 `ai-camera-attendance-clock-20260815`：get_item 为 status=archived、rawStatus=completed、archivedLocation=true，并有位置/状态警告；read_document(task.md) 确认正文 completed。证实不能只检查卡片 archived。本次未修复该历史需求。
4. read_document(path=`../../../config.yaml`) 返回 isError=true、“文件不属于该事项”；同需求不存在的 `../config.yaml` 返回“文件不存在”。本地可读不能推断看板可预览，也不能用越界路径回避接口边界。

## 未覆盖项

- 未执行真实业务归档、来源偏好写入、长期位置集成或回收；这些节点的 agent 行为仍需后续获授权的真实使用/模型回放验证。
- 未操作可见看板 UI、故障注入或服务重启；未证明 UI 已刷新、服务故障恢复、500 份/8 层/2 MiB 边界下的实际运行表现。这些限制由当前源码确认，规则要求如实报告未验证。
- 原有脚本测试证明其断言范围内的确定性门禁，不能替代业务验收、发布 SQL 审核、归档文档语义检查或模型行为评测。
