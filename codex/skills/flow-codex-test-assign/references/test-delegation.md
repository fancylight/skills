# 已授权测试委派

仅项目允许且用户授权时读取。向 st-api 执行者附带 receive/apply/report 与 test-child-agent-prompt；完整传入 controller 的 ceiling、仓库、范围、capability 和审核身份。过时 fingerprint 的 agent 不恢复。执行者遵循 receive → apply → report；REVIEW_REQUEST 启动同级只读 review test 模式（设计路径包含 test-design、test-plan、manifest）。审核、静态实现校验和提交后发放唯一 REPORT_LEASE，等待 REPORT complete 再释放。根调度者不编写测试代码。
