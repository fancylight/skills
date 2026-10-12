# 委派执行者恢复

仅在项目允许且用户授权委派时使用，控制协议见 core checkpoints.md。

实现完成追加进度并返回 REVIEW_REQUEST；REVIEW_RESULT REJECT 后只修复审核问题并再次请求审核，PASS 后执行配置测试、提交当前 spec 文件并返回 REPORT_REQUEST。等待根发放报告租约再 report，不抢写根追踪。驳回和测试失败遵循已有上限；不能用新 agent 或新 fingerprint 绕过。
