# Flow Board 对话关联与 Codex 侧栏同步

Flow Board 是可选的本地辅助工具。Flow 状态仍以根目录 `.flow/changes/{id}/task.md` 和 `.flow/feedback/{id}/调查报告.md` 为准；关联文件只记录对话，不推进阶段，也不影响任何 Flow 门禁。

## 关联当前对话

在事项的目录和身份文件创建后执行。只使用 Codex `SessionStart` hook 注入的当前 `session_id`，或用户明确给出的对话 ID；不要根据标题、最近时间或工作目录猜测。未拿到 ID、没有 `flow-board` 命令，或当前不在 Codex 桌面环境时，跳过并说明可在面板手动关联；不要阻断设计、调查或实施。

```powershell
flow-board link --root <根目录绝对路径> --kind change --id <change_name> --thread <当前session_id> --role design --platform codex --host local
flow-board link --root <根目录绝对路径> --kind feedback --id <feedback_id> --thread <当前session_id> --role feedback --platform codex --host local
```

接手同一需求的实施或集成测试对话，分别用 `--role implementation`、`--role test` 追加关联，不替换设计对话。同一对话同一事项重复调用是幂等的。Claude Code、Cursor 可在面板或命令行分别用 `--platform claude`、`--platform cursor` 关联已确认的对话 ID。

## 原生侧栏同步

change 先读取 [lifecycle-stages.md](lifecycle-stages.md)；可用时用 get_stage_contract 核对契约，再通过 MCP plan_section_move 或下述 CLI 获取计划。缺工具时保留待同步项，不猜关联；契约冲突时不执行侧栏写入。

在已授权写入流程中，创建/接手事项或权威状态写入并回读成功后，运行 `flow-board section-plan --root <根目录> --kind change|feedback --id <事项ID>` 获取最新状态、目标分区和已关联的本机 Codex 对话。只读 status/verify/check 不修改关联、标题或分区。面板服务没有原生标题或分区写入接口；由 Codex 应用工具执行。

archive 按 [archive-closeout.md](archive-closeout.md) 完成收尾验收后再同步；仅本地产物已移入 archive、仍待确认或推送/回收未完成时，不由 archived 状态提前宣称整体收尾完成。

先 `list_threads` 核对实际标题、section ID、thread ID 和 pinned 状态，按本次关联范围调整列表 limit；不要把一次有限清单未返回当作对话不存在。仅同步已关联、属于当前本机且未固定的对话；仍无法核对 ID、同一对话关联不同事项或事项状态未知时跳过并报告，不按标题猜绑定。

| 需求状态 | 标题状态标记 | 目标分区 |
|---|---|---|
| planning | `[设计中]` | `需求开发(设计中)` |
| in_progress | `[开发中]` | `需求开发(开发中)` |
| completed | `[待发版]` | `需求开发(待发版)` |
| archived（必要收尾完成） | `[已完成]` | `需求开发(已完成)` |

archive_pending=true 的新归档仍为待发版，不因目录已移动提前进入已完成。历史分区和未关联对话保持原位；仅同步本次获准处理、已核对接收及唯一关联的事项。置顶、跨主机和关联冲突沿原保护处理。

需求对话同步包含两个独立动作：

- 用 `set_thread_title(threadId, title)` 更新标题。已有明确需求状态标记则就地替换，保留原括号样式、业务名称、服务/角色标签和日期；不替换正文中的同名词。缺标记时在末尾日期前（无日期则在标题末尾）添加一个 `[状态]`。多个标记含义不明时报告歧义，不重写整段标题。目标标题与现有相同则跳过，重复归档不重复添加。示例：`[人员] 示例需求 [开发中] 2026-09-03` → `[人员] 示例需求 [已完成] 2026-09-03`。
- 用 `move_thread_to_sidebar_section` 移动分区；只有目标自定义分区缺失时才用 `create_sidebar_section` 创建一次。已在目标分区则跳过。反馈仍按原规则进入 `反馈调查`，本表不改变反馈标题。

分别检查两项所需工具并执行可用项，再用 `list_threads` 回读标题与分区。分别报告已同步/无需修改/缺工具/失败；移动成功不能代替标题更新成功。一项失败不撤销另一项或 Flow 状态，不归档、删除对话；缺工具时明确保留待同步项，不宣称全部完成。

手动拖动发生在 Codex 应用内，Flow 文档不会收到事件。读取原生 `list_threads` 后，可将其 JSON 结果保存为临时文件，再执行 `flow-board sidebar-import --file <临时文件>`；面板只缓存 section 名称、ID 与成员关系，显示观察时间和偏差。未重新观察时不得声称面板已感知手动移动。导入不调用真实 App Server 的 `thread/list`，也不更改对话、Flow 状态或分区。若设置定期观察，须由 Codex 原生工具执行此只读步骤，失败时保留旧观察时间。
