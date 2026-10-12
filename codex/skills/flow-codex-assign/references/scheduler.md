# Codex Flow 调度器

## 状态机

```text
READY -> IMPLEMENTING -> REVIEWING -> FIXING -> REVIEWING
                                    -> TESTING -> COMMITTED -> REPORTING -> DONE
```

任何状态都可能进入 `FAILED`。失败后停止依赖当前 spec 的其他 specs。

## 并发规则

- 不同仓库中依赖就绪的 specs 可以并行执行。
- 同一仓库中的 specs 默认串行执行。
- 审核 agent 只读，可以并行运行。
- 汇报需要写入根 `task.md` 和 `发版记录.md`，必须串行执行。

## 根上下文预算

执行 agent 只返回 spec id、状态、变更文件、阻断问题、测试摘要、commit hash 和汇报完成状态。
根 agent 在派发过程中不读取业务代码或设计文档。

## 已授权委派

仅项目允许且当前用户授权委派时使用。工具不可调用先发现工具，为依赖就绪的每个 spec 附带 receive/apply/report 和 child-agent-prompt.md。执行者按 receive → apply → report 实施；REVIEW_REQUEST 由根启动同级只读 review 并中继结果，驳回上限和租约以 core checkpoints.md 为准。REPORT_REQUEST 只向一个执行者发放报告租约，等待 REPORT complete 再释放。根负责相关文档提交与最终 check。
