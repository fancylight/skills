# Codex 需求四阶段与接收

仅用于 change；feedback 不变。本文件是 skills 本地阶段契约，Flow Board 是可选读侧工具，不代替验收。

| 根状态 | 阶段 / 标题标记 | Codex 分区 |
|---|---|---|
| planning | 设计中 | 需求开发(设计中) |
| in_progress | 开发中 | 需求开发(开发中) |
| completed | 待发版 | 需求开发(待发版) |
| archived | 已完成 | 需求开发(已完成) |

## 实施与接收

调查与方案设计属于设计中。首次实际实施（包括单对话直接实施）时，用 core `assets/scripts/flow-task-status.py set --task TASK --status in_progress --expect planning`，再 `check --status in_progress`。仅接收任务、设计通过或获得编码授权不单独推进。已有正确状态不重复写入；领域草稿无 task 时不为展示提前建文件，先编码路径沿 root-artifacts.md 补齐产物，不补造设计 PASS。

编码、自查、本地单元/集成测试、测试环境验证及修复均属于开发中。进入待发版须当前范围实施完成、适用交付检查满足，并满足一项：

- agent 在测试环境完成约定范围验证并确认通过；核对部署版本、环境、输入、业务断言和证据，不以部署成功或健康检查代替。
- 用户明确确认测试通过或接受已告知的当前范围；结合真实对话确认意图，不要求重复表达已清楚的接收。

复用 task 检查清单及既定实施/验证记录，记日期、原话/消息引用或 agent 验证结论、业务版本、环境、实测范围及证据、未覆盖项及其处置、具体免测项目和后续归档条件。无需新增验收文件或 controller state。然后 `set --status completed --expect in_progress`、`check --status completed`，按 conversation-links.md 同步。只读 status/verify/check 不执行转换。

编译、本地测试（含正式 result verify PASS）、spec 全勾选、提交、部署均不能单独满足接收。一个 spec/切片完成不等于整个需求接收。“跳过本地集成测试”只免该项，不推定整体接收；“按现有测试环境结果接收并推进待归档”等明确指令可作为接收。未覆盖项已明确接受为非阻塞边界时保留未验证，不再自行升为必做；未批准退出的约定验证仍待完成。缩小范围须维护设计及验收范围，未实现项不能勾成已实施。

测试事实与业务接收分别记录：接收/免测不写成 runner/result verify PASS，不提升 authorization ceiling，不重置预算、失败、版本锁或历史。正式测试继续走原 controller；canonical 范围调整用适用的 record-scope-review 或 revise/resume。已有失败须解释对当前范围的影响，不能隐去。发布后未归档仍为待发版；不强制隔一天归档。

## 归档与中断

待发版不证明归档资格。保留正式测试适用性与明确免测、release verify、SQL 风险、生产发布、main 合入、清理及必要收尾门禁。一般用户接收不自动免除它们；仅不需要正式集成测试且已有明确免测决定时使用 archive 原例外，不为接收路径制造 controller/result PASS。正式运行的越权、违规和活动资源仍按原规则处理。

新归档移动根目录前执行 `begin-archive --task TASK --expect completed`，写入 `archive_pending: true`，status 保持 completed。移动后仍属待发版；按 archive-closeout.md 完成保存、获批推送、长期集成、回收及回读。必要收尾通过后在长期位置执行 `finish-archive --task TASK --status archived`，写 archived 日期并移除 pending，再保存最终状态并核验。最终保存/推送失败立即 `begin-archive --task TASK --reason <实际失败>` 恢复未完成标记，不同步已完成。跨文件、Git、远端和侧栏没有原子事务；恢复时核对实际结果，不重复成功操作。

archive_pending 是归档中断标记，不是第五阶段。看板契约 v2 仅对显式 true 且 rawStatus 为 completed/archived 的记录显示待发版并警告；无标记的历史 archive 保持原有读取规则。不批量加标记，仅当前归档或明确接手实际未完成的归档使用。旧连接不识别标记时报告兼容缺口，不声称阶段一致。

## 重开与兼容

原范围修复复用原 spec。按已批准原因调用 `reopen --task TASK --status planning|in_progress --expect OLD --reason <原因>`：业务/方案待重新确定回设计中，实施修复回开发中；脚本保留正文、追加阶段变更记录，执行者按 task 规则撤销受影响旧勾选，不改写旧提交。纯查阅或不影响接收的材料修订不自动重开。

已归档需求先核对身份、原日期、所有仓库、路径及目标冲突；获准后受控移回 changes 原名，再 reopen。脚本拒绝在 archive 内直接重开、覆盖目录或在 pending 收尾未处置时重开。原归档日期记入变更记录；真实新增范围沿 change 原规则处理。

历史 changes 的 completed/complete 显示待发版，不追认今日验收；历史 archive 即使仍写 completed 也不批量修正。旧证据按原环境、版本及范围读取，当前变化仅使受影响证据失效。旧 controller 不因阶段改名迁移、重置或重跑。

旧对话下次授权写入或同步前重读本文件、当前入口及 conversation-links.md，核对实际 task，不沿用旧映射。可用时读 get_stage_contract：v1 可用于普通四阶段，pending 归档要求 v2；工具缺失用本地契约，冲突则暂缓侧栏同步并报告。安装不保证已运行 agent 忘记旧上下文或 MCP 自动重连，不批量唤醒历史对话。
