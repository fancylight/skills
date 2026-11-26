---
name: flow-codex-status
description: 只读展示一个根需求的 Flow 进度。用户询问需求、服务、spec、审核、测试或汇报状态时使用。
---

# Codex Flow 状态

按 core [lifecycle-stages.md](../flow-codex-core/references/lifecycle-stages.md) 只读展示四阶段，completed 为待发版；显式 archive_pending=true 的未完成收尾仍为待发版，历史归档兼容读取。业务接收依据、未覆盖边界和正式 controller 测试结论分别汇总，不追认旧 completed 的今日验收，不修改关联、标题或分区。

读取根 `.flow/config.yaml`、明确指定需求的 `task.md` 和对应进度文件。不要编辑文件，也不要读取
服务业务代码。集成测试须分别汇总 authorization ceiling、当前阶段、review identity/round、external-evidence blocker、
设计 verify、配置探针、代码/report、implementation verify、runner、result verify 和完整 Flow 通过状态；不得将 runner PASS
显示为完整完成，或将设计 READY 显示为 PASS。
