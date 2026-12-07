# 已部署环境接口回归测试 Skill 提案（`flow-codex-env-regression`）

## 1. 背景与目标

现有 Flow 集成测试技能（`flow-codex-test*` / `flow-codex-system-test`）负责 manifest、正式 runner 和本机集成测试的交付门禁。本技能单独承接已部署环境的业务接口验收。

在 `glm` 项目中，通用劳务接口回归框架 `labor-api-regression` 已完成首版交付与归档（见 `glm/.flow/changes/archive/labor-api-regression-20261230/`，通过 82 项框架单测及山东电建一 16 PASS / 2 部分验证实跑）。

本提案新增一个独立、互补的 Flow Skill（建议命名 **`flow-codex-env-regression`**），让任意后端需求开发对话在部署到测试环境（或核验正式环境只读状态）后，能够按统一规范理解并使用该框架：
1. 按测试人员视角拆分业务并编写可审核的接口回归用例；
2. 以插件式目录在框架中新增/维护业务测试代码；
3. 纯本地代码一键实跑测试环境（读写回归）或正式环境（只读核验），严禁模型/Agent 在页面上反复点击；
4. 将用例与实跑报告规范归档到**当前业务需求目录**，通过当前需求的 task 检查清单对接验收与 Flow Board。

---

## 2. 与既有 Flow Skills 的边界

| 维度 | 既有 `flow-codex-test*` / `flow-codex-system-test` | 新增 `flow-codex-env-regression` |
| --- | --- | --- |
| 目标环境 | manifest 声明的集成测试环境 | 已部署测试环境（授权读写） / 正式环境（严格只读） |
| 代码落点 | `system-test` 仓 | 项目实际框架检出的 `labor_regression/suites/<业务>/` |
| 触发时机 | 代码合入/提测前的本机集成门禁 | 测试环境构建部署后的业务验收回归、需求迭代回归、正式只读核验 |
| 门禁关系 | 不替代、不修改现有本机集成门禁 | 互补关系；测试环境实跑通过记录为测试环境验收证据，不伪造本机 runner PASS |

---

## 3. Skill 必须让 Agent 掌握的核心知识

### 3.1 框架分层与目录约定（`labor-api-regression`）
- **通用底座层 `labor_regression/core/`**（业务开发不轻易改动，直接复用）：
  - `model.py` / `scope.py`：环境模型（`test` / `prod`）、租户/分公司/项目三级组织上下文；支持从单个已登录项目会话经 `orgTreeCompatibleBiz` 自动切换上级组织（`scope-tenant` / `scope-branch`），无需人工切页。
  - `edge.py` / `operations.py`：持久 Edge 无头会话，自动提取 `localStorage.geipToken` 携带 `Authorization: bearer <geipToken>` 与 `x-tenant-id` / `x-project-id` / `x-org-id`；正式环境仅运行明确登记为生产可用且实际无副作用的只读操作。
  - `worker.py`：支持下游服务直调模式（复用 PC 会话直调 `register-service`，无需维护脆弱的小程序工人 Token），也兼容显式注入工人 Token 走聚合网关。
  - `education.py`：支持开放网关 MD5 签名，测试环境同时内置 `open-service` 官方测试快捷鉴权（仅 `test` 生效，`prod` 严禁）。
  - `runner.py` / `suite.py` / `resources.py` / `report.py`：串行状态机、依赖编排、资源串行复用与自动清理恢复、真实环境 ES 回读自动轮询（解决异步索引延迟）、统一中文 Markdown + JSON 报告。
- **业务套件层 `labor_regression/suites/<业务名>/`**（新业务在此扩展，CLI 自动发现）：
  - 发现契约为 Python 包 `__init__.py` 与提供 `main(argv)` 的 `entry.py`；用 `python -m labor_regression business <业务> ...` 分派。按业务需要维护 `catalog.py`、操作/用例模块、 `lifecycle.py`（资源清理恢复）与 `bootstrap.py`（测试环境自动造数/生成受管清单）。
  - 现有标杆参考：`labor_regression/suites/sddj/`。

### 3.2 业务拆分与用例设计方法
1. **先拆大块 → 再拆小块 → 最后定每块粒度**（从测试人员“办成什么事”的视角拆分，而非按代码类/接口机械罗列）。
2. **预期来源优先级**：知识库与需求设计文档为主 → 前端页面代码还原交互与入参 → 后端代码确认服务端状态机、并发锁、非交互副作用与边界条件。
3. **用户审核契约**：沿用需求已审核的验收场景与稳定 ID，先产出可读的中文用例清单（编号、前置/角色/步骤、预期与回读证据），只让用户审“用例和结果”，不暴露无关实现细节。

### 3.3 编写与运行测试代码的硬性规则
1. **纯接口、全自动**：禁止用 UI 自动化、小程序开发者工具、浏览器人工点击扩展或让大模型逐步点页面来跑回归；全套实跑应由本地 Python CLI 一键完成；长观察窗口记录为待复核，沿用原轮次读取回执。
2. **资源自闭环**：
   - 测试环境写操作必须显式 `--allow-test-writes`，且严格限定在已授权的测试项目；
   - 需要“首次登记/多状态混批/重点人员”等新样本时，在已授权范围通过业务接口自动造数（如 `bootstrap.py` 调 `addWorker` 造普通/超龄新人），严禁要求人工批量准备几十个账号；
   - 支持同一测试资源串行复用，用例结束后自动退场/驳回/恢复配置并回读核验；恢复失败立即熔断同项目后续写入。
3. **异步/通知类后置验收**：消息提醒等异步观察用例放在套件末尾，不阻塞主业务链路；若测试环境缺少真实投递回执查询接口，如实标记阻塞缺口，严禁虚构本地文件假回执。
4. **失败分流原则**：实跑失败必须按真实接口返回分流为三类：
   - **真实产品 Bug**：保留可复现的脱敏接口摘要、断言与时间点，交回业务开发修复；
   - **测试脚本/断言/绑定问题**（如漏传参数、ES 未轮询、绑错组织层级）：在测试套件侧直接修正并复跑；
   - **外部环境/授权/基线缺口**（如项目授权到期、缺非灰度对照租户）：如实记录阻塞原因，不造假通过。

### 3.4 集成测试文档与报告归档规范

以当前业务需求 `.flow/changes/<需求目录>/` 为根。用例和报告使用固定文件名，按实际目标环境写入。

| 范围 | 用例 | 报告 |
| --- | --- | --- |
| 测试环境授权读写回归 | `集成测试/test/接口回归用例.md` | `集成测试/test/接口回归报告.md` |
| 正式环境发版后、上线前只读核验 | `集成测试/prod/接口回归用例.md` | `集成测试/prod/接口回归报告.md` |

- 根 `集成测试.md` 为统一总览。保留既有本机集成测试内容，原位维护「测试环境接口回归」和「正式环境接口回归」两节，汇总各自的实测范围与结论，为已有用例和报告提供相对链接。三种验证各有验收范围。未执行标「未运行」。
- 脱敏 JSON 摘要和明细保存于 `evidence/env-regression-<env>-<YYYY-MM-DD>/`，日期取本轮运行日期。同环境同日多轮按 `run_id` 保留，报告用相对链接定位。
- 在 `task.md` 的现有检查清单登记实测口径、计数、缺口和链接。部分验证单列，阶段转换按 core 的 lifecycle-stages.md 核对整项接收条件。

---

## 4. 实施与双端安装要求（Codex + Antigravity）

1. **Skill 源码与模板**：
   - 在 `codex/skills/flow-codex-env-regression/` 新增 `SKILL.md` 及必要 `references/`（如框架目录与鉴权速查、新业务接入模板、报告归档模板）；
   - 在 `codex/skills/flow-codex-core/` 相关路由/文档（及仓库 `README.md`、`AGENTS.md`、`CHANGELOG.md`）补充该 Skill 的触发入口与与本机测试 Skill 的边界说明。
2. **Codex 端校验与全局安装**：
   - 运行 `codex/validate.ps1` 校验全部技能结构与引用无误；
   - 运行 `codex/install.ps1` 完成 Codex 全局安装（`~/.agents/skills`）。
3. **Antigravity（AGY）端适配与全局安装**：
   - 由 `agy/install.ps1` 在候选副本内调用 `agy/adapt-skills.ps1` 生成/同步 `flow-agy` 插件包（确保包含新 Skill 及全部引用）；
   - 先在隔离检查或 `-WhatIf` 确认无误后，运行 `agy/install.ps1 -Global` 安装到 `~/.gemini/config/plugins/flow-agy`；
   - 保持 Codex 侧与 AGY 侧隔离，不破坏既有 `flow-codex-*` 技能与个人配置。

---

## 5. 验收标准

1. `codex/validate.ps1` 通过；
2. Codex 全局目录（`~/.agents/skills/flow-codex-env-regression`）与 AGY 全局插件目录（`~/.gemini/config/plugins/flow-agy/skills/flow-codex-env-regression`）均可发现新技能，全部相对文件路径及逐文件 SHA-256 一致，包含 `agents/openai.yaml`。
3. 任意后端开发对话加载该 Skill 后，无需翻阅历史聊天记录即可明确知道：框架在哪、如何新增 `suites/<biz>/`、如何无头复用 `geipToken`/三级组织/下游登记/`open-service` 鉴权、如何跑测试、以及如何将用例与报告归档到当前业务需求目录；
4. 验收通过后，将由山东电建一开发对话（`01a22f3f-46da-7792-9328-c96ee4e68b2a`）作为首个真实需求调用该 Skill 完成电建测试文档归位与剩余项闭环。
