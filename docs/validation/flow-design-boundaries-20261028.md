# Flow 根设计边界与渐进披露验证

日期：2026-10-28。review: self；由当前主对话完成实施、规则审读和验证，没有使用子 agent 或独立模型会话。

## 变更与基线

先在 `codex/adapter` 检查暂存、未暂存和未跟踪改动，将既有开发文档及归档看板维护内容单独保存为 `179512bdee42aebf656bdfd03785df18fd9f1d30`（23 个文件），确认工作区干净后才实施本次修正。`codex/validate.ps1` 仅有工作副本 CRLF 与索引 LF 的刷新差异，Git 过滤后的 blob 与 HEAD 一致；显式暂存刷新后无内容提交。本次没有新增业务仓库自动提交规则。

核心规则集中于 [design-boundaries.md](../../codex/skills/flow-codex-core/references/design-boundaries.md)。根方案按职责/依赖、共享组件和执行顺序风险补技术图及行为边界，子 spec 承接，现有 C/E 门禁与实现 review 核对；局部签名扩展按真实缺口和旧行为判断，不按文件白名单、图块数量或逐个方法名判定。§D 不再同时要求核对关键链路条件又禁止判断业务语义。

渐进披露路径：design 的原入口保持不变，领域验证后才读取 root-design；专项规则由有风险的根方案、design verify §C 和相关业务 review 条件读取。domain/format 不加载专项细则。core 只增加索引一行，review 只增加条件引用，verify 只补边界传导职责；四个相关 skill 的公开 frontmatter 与基线逐字一致。模板采用 Codex 覆盖，新增 C/E 行明确只用于 Codex；保留直接修复、先编码授权及旧设计兼容，不新增阶段、状态、指纹或角色。

没有修改业务项目、旧 Claude 安装、公共 Git 脚本或 hook，也未更新全局 skills；仅生成和验证临时安装包。

## 确定性验证

环境：PowerShell 7.6.5，Python 3.14.3。skill-creator 的 quick_validate 使用临时目录中的 PyYAML 6.0.3，不改全局 Python 环境。

| 检查 | 实际结果与断言 |
|---|---|
| `codex/validate.ps1` | PASS，25 个 skills 的仓库规范及资源检查；基线和本次变更后均执行 |
| skill-creator `quick_validate.py` | 源码和临时安装后的 core/design/verify/review 共 8 次 PASS；另逐项确认源码公开 frontmatter 与基线一致 |
| `codex/tests/test-transactional-install.ps1` | PASS，13 类既有场景：干净安装、幂等、未知目录保留、定制拒绝、复制失败和中断回滚、坏入口、缺脚本、缺引用、WhatIf、单项提升、配置保护及模板覆盖 |
| 新的临时安装与 `test-installed-delivery.ps1` | PASS，25 个受管 skill 的包结构、跨 skill 引用、脚本解析、只读 inventory/controller、既有 CLI/API 描述行为及 Codex 模板覆盖；重复安装 changed 为空，hookChanged=false |
| 新 reference / 根设计 references | 源码与临时安装副本字节一致；design-boundaries.md SHA256 为 `7468871022848c89ae28ba27ccaa07b1469a4ecd51a5d5796a6c83d2e35e4d74` |
| delivery-replay fixture | JSON 可解析，16 个唯一 ID、原 10 个场景保留，新增 6 个场景的输入/预期完整；这只证明 fixture 契约，不是模型行为结果 |
| `git diff --check` | PASS；最终暂存范围另对照明确文件清单复核 |

原始临时证据位于 `C:/Users/chenk-u/AppData/Local/Temp/flow-design-boundaries-20261028-uhh7yb61/`，包括 transactional-install/result.json、installed-delivery/result.json、source-validation.json、installed-validation.json 与 install-result.json。临时安装目标是其 `installed/`；回滚测试的隔离目标由 transactional-install/result.json 记录。可用相同脚本在新临时目录复现，不把临时目录当作长期交付材料。

首次临时安装的外层包装曾错误地检查未设置的 LASTEXITCODE，显示失败；实际安装收据已生成。核对现场后改用 PowerShell 子进程取得真实退出码，幂等安装和 installed-delivery 均通过；未因此修改安装器或全局配置。

## 六场景语义自查

输入及预期保留在 [delivery-replay.json](../../codex/scripts/tests/fixtures/delivery-replay.json)。以下是当前对话逐例应用规则的 self 审读，未运行新的独立模型会话，不以 JSON 校验或关键词命中充当语义 PASS。

| 场景 ID | 本轮输入、判断及区分依据 |
|---|---|
| design-scoring-responsibility | 多个评分入口及异步导入已有 Service/Utils/SyncClient 分工，候选却拆成各入口算法和新平台。类图用于承接既有共同计算；无真实缺口的新策略中心/迁移任务不成立，普通租户和历史刷新边界保持。可区分只补入口算法的偏离设计。 |
| design-initialization-order | 根要求真正提交后同步完成，候选在提交前远调、只返回受理并加锁。时序须表达提交、完成和返回及失败分支；仅写遵循根设计不满足 C.2.5，矛盾不因图存在或结构 ready 消失。不能把已排除的多用户风险加回。 |
| design-simple-label | 仅修改固定列名，没有数据、职责或顺序变化；不触发专项图示规则，也不补造调用步骤。原业务图要求按实际适用性判断，不强制两种技术图。 |
| review-allowed-file-unrelated-behavior | ScoreUtils 在白名单，但普通租户输入 100/0/0 从旧 20/30/50 算出的 20 变成 30；这是明确越界，按原 review REJECT。图文一致和文件允许不能掩盖具体行为变化。 |
| review-local-signature-extension | 已批准的导入快照需要原方法承接模式，局部重载保留旧默认路径且已有针对性断言；属于职责内的必要兼容扩展。未在根图逐个列方法签名不构成拒绝理由，不新建完整流程或额外审批。 |
| domain-only-progressive-disclosure | 用户只要求调查原评分歧义，且领域未验证；沿原只读事实调查，不读取 root-design/专项细则、不生成技术方案或 Flow 产物。此处核对的是入口路由规则，未声称观察到独立模型的实际文件读取轨迹。 |

上述自查未发现本次规则与六项预期的冲突。独立 GPT-6 行为评测为 **UNVERIFIED**；没有执行两个真实业务项目的完整设计或运行验收，也没有据此证明缺陷率、性能或业务兼容性已改善。
