# Flow Board 对话关联

事项状态以根目录的 Flow 文件为准。关联用于把已有需求或反馈与当前 AGY App 对话连接起来。只读 status、verify、check 不写关联。AGY App 不调用 Codex 标题、分区、聊天归档或侧栏观察接口。

在已授权写入流程中创建或接手事项后，按以下顺序执行：

1. 对照磁盘上的需求或反馈身份，使用 Flow Board MCP 的 `list_roots`、`list_items`、`get_item` 核对 `rootId`、`kind`、`itemId`、选中工作区和实际来源。仅在匹配唯一时继续。change 先读 [lifecycle-stages.md](lifecycle-stages.md)，结论使用磁盘的当前阶段规则。
2. 核对 `link_conversation` 的实际工具契约显式接受 `platform: antigravity`。`threadId` 只取 AGY App `SessionStart` 注入的当前 `conversationId`，或用户明确提供的当前对话 ID。Hook 没有注入时可用用户提供的 ID；来源冲突时先核实。不要按标题、时间、目录、环境变量名称或历史对话猜测。
3. 调用 `link_conversation`，传入上述 `rootId`、`kind`、`itemId`、`threadId` 和 `platform: antigravity`。按当前用途传 `role: design`、`implementation`、`test`、`feedback` 或 `other`。同一事项与对话复用原关联。用工具响应和 `get_item` 核对当前事项的关联；已有同一关联时无需重复写。

工具或平台值不可用、ID 缺失、来源有歧义时，报告对应原因并跳过关联，继续其余 Flow 工作。调用或回读失败如实报告。不得把 AGY 对话登记到其他平台，也不得为此推进或撤销需求阶段。正式归档仍按 [archive-board.md](archive-board.md) 核对看板来源、状态和文档。
