# Flow Skill — Agent 入口（Cursor / Codex）

> **Cursor 用户以本文件为唯一项目 Agent 入口。** 给人读的完整框架见 [README.md](./README.md)。本文档供在本仓库或已安装 flow-codex skills 的业务项目中工作的 **AI Agent** 快速定位规则与技能。

---

## 你在哪工作？

| 场景 | 先读什么 | 使用什么 skills |
|------|----------|-----------------|
| **维护本仓库**（`skills`） | [MAINTENANCE.md](./MAINTENANCE.md) | 改 `codex/skills/`、`flow/templates/`；跑 `codex/validate.ps1` |
| **业务编排根目录**（`.flow/config.yaml` → `role: orchestrator`） | 当前 change 的 `概要设计.md`、`task.md`；开发文档规则见安装模板 `dev-doc-maintenance.md` | `flow-codex-design` · `assign` · `status` · `verify` · `test-design` · `test-assign` · `test` · `archive` · `change` · `hotfix` |
| **线上反馈调查**（`.flow/feedback/`，与 change 无关） | 当前 feedback 的 `反馈记录.md`、`调查报告.md` | `flow-codex-feedback` · `flow-codex-kb feedback/{id}` |
| **业务服务目录**（`role: executor`） | 根 `task.md`、服务 OpenSpec、`工作流程.md` | `flow-codex-receive` · `apply` ·（经根调度）`report` |

**维护 skills 仓库时不要读业务 change 里的开发文档来改 skill**；改开发文档规则请编辑 `flow/templates/dev-doc-maintenance.md` 等源文件（见 MAINTENANCE.md §0）。

不要混用 Claude 斜杠命令（`/flow:*`）与 Codex skills（`flow-codex-*`）。

---

## Codex 完整编排生命周期

```text
根：flow-codex-design
  → flow-codex-verify（verify_mode=design，§A+§C+§D+§E+§F.1–§F.3）无 ERROR
  → flow-codex-assign
  → 执行：flow-codex-receive → flow-codex-apply
  → 执行返回 REVIEW_REQUEST 并暂停
  → 根启动 flow-codex-review，回传 PASS / REJECT
  → 执行测试、提交，返回 REPORT_REQUEST
  → 根发放串行报告租约
  → 执行：flow-codex-report

业务 verify 全量 PASS 后 — 集成测试：
  flow-codex-test-design → flow-codex-test-verify design
  → flow-codex-test-assign
  → test-receive → test-apply → test-review → test-report
  → flow-codex-test-verify implementation → flow-codex-test
  → flow-codex-system-test（runner）→ flow-codex-test-verify result
  → flow-codex-verify（verify_mode=release，§A+§B+§F）→ archive
```

集成测试 spec 使用 `st-api-<change>`（config 中 `type: system-test` 服务仓），与业务 `c{n}` 分离。首次 `flow-codex-test-design` 可从 `flow/templates/system-test/` scaffold 测试仓。详见 `task-md-maintenance.md` §2.7。

**反馈闭环**（独立于上述 change 生命周期）：

```text
flow-codex-feedback（Intake → Discover → … → Conclude）
  → data-fix：工单 SQL → closed（默认不写 KB）
  → fix-now：直接改代码 →（可选）flow-codex-kb → closed
  → kb-only / 有稳定新规则：flow-codex-kb → closed
  → close
```

Discover 自动查已有 feedback、KB 选篇、`{root}/.flow/cdp` playbook（规范在 skill，产物不进 local_rag）。

详见 [flow/docs/schema.md](./flow/docs/schema.md) §12。feedback 不写 task.md、不走 hotfix 编排。

硬性规则（详见 [codex/PLAN.md](./codex/PLAN.md)、[codex/skills/flow-codex-core/references/platform.md](./codex/skills/flow-codex-core/references/platform.md)）：

- 每个 spec 对应单仓 OpenSpec change，一次实施尽量一个提交；原范围修复重开原 spec 并追加提交，不因已提交而新增 spec。
- 根 task 每个 c{n} = 1 git repo = 1 OpenSpec change；跨仓须 c 递增拆分
- 仅**不同仓库**之间可并行写入；同一仓库禁止并发写入 Agent
- 根追踪文件（`task.md` 等）**串行**更新，禁止并发 report
- 分支不匹配或 worktree 有未确认历史改动时 **停止**，不要静默 checkout
- 每个 OpenSpec change 须 apply-ready，且 `verify_mode=design`（§A+§C+§D+§E+§F.1–§F.3）无 ERROR 后，才能声明设计完成 / 派发；涉及 SQL 风险的 change 归档前还须 `verify_mode=release`（§A+§B+§F）无 ERROR

---

## Skill 清单

### 公开（编排 / 执行入口）

| Skill | 角色 | 说明 |
|-------|------|------|
| `flow-codex-init` | 根/执行 | 初始化 `.flow/` |
| `flow-codex-sites` | 任意阶段/独立 | Edge 优先，按个人平台与操作手册完成站点工作；不触发 feedback 建档 |
| `flow-codex-design` | 根/执行 | 设计阶段；根产出概要设计、开发文档、task、OpenSpec |
| `flow-codex-assign` | 根 | 派发 spec |
| `flow-codex-receive` | 执行 | 加载任务与协议 |
| `flow-codex-apply` | 执行 | OpenSpec 实现；返回 REVIEW_REQUEST |
| `flow-codex-report` | 执行 | 更新根 `task.md`（须报告租约） |
| `flow-codex-status` | 根 | 只读进度 |
| `flow-codex-verify` | 根 | 格式 §A；design 模式 §A+§C+§D+§E+§F.1–§F.3（assign 前）；全量 §A+§B（test 前）；release §A+§B+§F（archive 前） |
| `flow-codex-test-design` | 根 | 在业务 as-built revision 后设计 test-design / test-plan / manifest |
| `flow-codex-test-verify` | 根 | 只读验证测试设计、实现生命周期或运行结果 |
| `flow-codex-test-assign` | 根 | 向 system-test 仓派发 `st-api-*` |
| `flow-codex-test-receive` | 执行 | 加载 test-design + test-plan + manifest |
| `flow-codex-test-apply` | 执行 | 编写 JUnit / fixtures / test-support |
| `flow-codex-test-report` | 执行 | 更新 task.md st-api 条目（须报告租约） |
| `flow-codex-test` | 根 | implementation/result verify 门禁后编排 runner 并更新检查清单 |
| `flow-codex-system-test` | 根/执行 | system-test runner（orchestrated / standalone evidence） |
| `flow-codex-env-regression` | 根/业务执行 | 已部署测试环境接口回归、生产只读核验；将实测结论交回当前业务需求 |
| `flow-codex-change` | 根 | 需求变更 |
| `flow-codex-archive` | 根 | 归档 |
| `flow-codex-feedback` | 根/执行 | 线上反馈调查（Discover + 可选 data-fix；`.flow/feedback/`） |
| `flow-codex-kb` | 根/执行 | 知识库维护（change 或 `feedback/{id}` 入口） |
| `flow-codex-hotfix` | 根 | 热修通道（正式 assign 编排；非 feedback 默认路径） |

### 内部（由其他 skill 引用，非用户入口）

| Skill | 说明 |
|-------|------|
| `flow-codex-core` | 平台规则、checkpoint、模板路径 |
| `flow-codex-review` | 根调度的独立审核 Agent |

执行任何 `flow-codex-*` 前，按需读取 `flow-codex-core` 的 `references/platform.md` 与 `references/checkpoints.md`。

---

## 数据与模板

- **格式规范**：[flow/docs/schema.md](./flow/docs/schema.md)
- **模板源**：[flow/templates/](./flow/templates/)（安装时复制到 `flow-codex-core/assets/templates/`，并叠加 `flow/templates/codex/` 覆盖）
- **task.md 维护规则**：`flow/templates/task-md-maintenance.md`（含 §2.7 st-api）、`codex/skills/flow-codex-report/references/task-update-rules.md`、`codex/skills/flow-codex-test-report/references/task-update-rules.md`
- **业务项目文档边界**（概要设计 vs 开发文档）：业务 Flow 读安装模板 `dev-doc-maintenance.md`；skills 维护者读 [MAINTENANCE.md](./MAINTENANCE.md) §5 索引

开发文档面向测试和接手开发，正式设计交付完成业务规则、必要 Mermaid 图及验收场景；回写原位维护当前方案，代码变更和交付经过归既定工程记录。具体写法和图示适用性以安装模板为准，verify/check 按 `verify-checklist.md` §A.4 检查。

Codex 根方案涉及职责/依赖、共享组件或执行顺序风险时，按 [design-boundaries.md](codex/skills/flow-codex-core/references/design-boundaries.md) 维护适用技术图和行为边界，由子 spec、design verify 及实现 review 承接；领域调查不提前读取，不强制简单调整补两种图。

---

## 维护本仓库时

1. 读 [MAINTENANCE.md](./MAINTENANCE.md)
2. 改 Codex skill → 跑 `codex/validate.ps1`
3. 改共享模板 → 确认 Claude 侧（`.claude/` + `install.sh`）是否需同步
4. 更新 [CHANGELOG.md](./CHANGELOG.md)

Claude Code 完整指令见 [docs/claude-code.md](./docs/claude-code.md)（经 [CLAUDE.md](./CLAUDE.md) 路由）。

## Codex 灵活实施与交付

默认支持单对话依次完成全部阶段，不强制多对话。首轮质量及本地执行闭环见 codex/skills/flow-codex-core/references/first-delivery.md；独立预期不等于独立 agent，自查须如实标注。

需求实施先读 codex/skills/flow-codex-core/references/delivery.md。符合条件的原范围修复可直接实施；完整编排不隐含子 agent 授权。实施收尾自动使用 flow-codex-check，亦可单独只读调用。feedback 不受此入口影响。

本版新能力仅支持 Codex；Claude 保留旧版独立安装，不与新版共享运行资源。

集成测试实施中用户已批准缩小范围时，使用test-controller.md的record-scope-review保留新范围审核；无需重开对话或重置state，仍需代码与运行验收。

环境预检逐项验证resolved manifest中的服务版本；同仓多模块及跨仓依赖均使用已有指纹锁定，主业务仓仍须匹配controller。TCP探针兼容字面量与环境引用，不把未解析的端点误报为实际连接失败。


## Codex Git 规范维护

维护本仓库的 Git 规范读 codex/skills/flow-codex-core/references/git-conventions.md；本仓无业务需求号的维护提交使用 `<type> <中文描述>`，沿用当前已授权分支。框架脚本见 flow/scripts/flow-git.py，Codex hook 安装见 codex/scripts/install-git-hook.py；不向旧 Claude 安装传播，不安装 Git hook。

## Codex 需求工作区与阶段交付

服务首次准备从origin/main更新后创建需求worktree，同仓spec共用、续作复用；根Git可选，实际目录可不同于编排根。规则按相关skill按需加载，单对话自行实现和根文档收尾，不使用委派专用限制。根表设计/DDL和Apifox在普通设计交付中完成；明确先编码授权可延期，正式完成前补齐。正式扩展登记用途，运行辅助进.runtime；阶段检查只提交本次产物。新对话按需求文件接手归档并处理KB候选，worktree按需回收。详细规则在已安装core references/root-artifacts.md与apifox-contracts.md。

## Codex 需求四阶段

planning=设计中，in_progress=开发中，completed=待发版，archived=已完成。测试环境约定验证通过或用户明确接受当前范围后才可待发版；本地测试、提交、部署和 spec 完成不能单独推进。免单项测试不等于整体接收，不伪造正式测试 PASS。新归档以 archive_pending 标记必要收尾，历史不批量迁移。入口与兼容规则见 codex/skills/flow-codex-core/references/lifecycle-stages.md；旧对话授权写入前重读安装副本。
