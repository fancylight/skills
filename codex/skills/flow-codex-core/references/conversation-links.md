# Flow Board 对话关联与 Codex 分区

Flow Board 是可选的本地辅助工具。Flow 状态仍以根目录 `.flow/changes/{id}/task.md` 和 `.flow/feedback/{id}/调查报告.md` 为准；关联文件只记录对话，不推进阶段，也不影响任何 Flow 门禁。

## 关联当前对话

在事项的目录和身份文件创建后执行。只使用 Codex `SessionStart` hook 注入的当前 `session_id`，或用户明确给出的对话 ID；不要根据标题、最近时间或工作目录猜测。未拿到 ID、没有 `flow-board` 命令，或当前不在 Codex 桌面环境时，跳过并说明可在面板手动关联；不要阻断设计、调查或实施。

```powershell
flow-board link --root <根目录绝对路径> --kind change --id <change_name> --thread <当前session_id> --role design --platform codex --host local
flow-board link --root <根目录绝对路径> --kind feedback --id <feedback_id> --thread <当前session_id> --role feedback --platform codex --host local
```

接手同一需求的实施或集成测试对话，分别用 `--role implementation`、`--role test` 追加关联，不替换设计对话。同一对话同一事项重复调用是幂等的。Claude Code、Cursor 可在面板或命令行分别用 `--platform claude`、`--platform cursor` 关联已确认的对话 ID。

## 原生侧栏分区

当 Flow 状态变化后，运行 `flow-board section-plan --root <根目录> --kind change|feedback --id <事项ID>` 获取最新状态、目标分区和已关联的本机 Codex 对话。仅在 Codex 应用提供 `list_threads`、`create_sidebar_section`、`move_thread_to_sidebar_section` 工具时执行；面板服务没有公开的原生分区写入接口。需求 `planning` → `需求开发(设计中)`，`in_progress` → `需求开发(开发中)`，`completed/archived` → `需求开发(已完成)`；反馈三种状态都在 `反馈调查`。

先 `list_threads` 核对 section ID、每个 thread ID 和 pinned 状态；缺少目标自定义分区时创建一次。只移动已关联、属于当前本机且未固定的对话；ID 查不到、同一对话关联了不同事项、目标分区未知时跳过并报告，不猜测。移动失败不改变 Flow 状态，不归档或删除对话。若工具不可用，将建议分区留给面板显示，不声称已同步。

手动拖动发生在 Codex 应用内，Flow 文档不会收到事件。读取原生 `list_threads` 后，可将其 JSON 结果保存为临时文件，再执行 `flow-board sidebar-import --file <临时文件>`；面板只缓存 section 名称、ID 与成员关系，显示观察时间和偏差。未重新观察时不得声称面板已感知手动移动。导入不调用真实 App Server 的 `thread/list`，也不更改对话、Flow 状态或分区。若设置定期观察，须由 Codex 原生工具执行此只读步骤，失败时保留旧观察时间。
