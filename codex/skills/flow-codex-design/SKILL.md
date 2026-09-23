---
name: flow-codex-design
description: 为 Codex 编排 Flow 领域发现与后续设计。首次根调用只创建领域模型并输出 DOMAIN_DRAFT，不在同一动作生成概要设计、OpenSpec 或其他方案产物；后续受验证阶段控制时使用。
---

# Codex Flow 设计

审核业务判断时先读取 `../flow-codex-core/references/design-challenge.md`，在现有审核中核对原始依据和可证伪输入；结构检查不得自动产生语义 PASS。

按 `../flow-codex-core/references/first-delivery.md` 保留独立预期和关键反例；业务场景在设计中前置，执行由实施者的项目测试承担。默认单对话分阶段自查，明确非独立审核；用户要求独立验证时才以取得独立结论作为对应条件，不能伪造。

质量要求：读取 ../flow-codex-core/assets/templates/engineering-quality.md 的「设计与验证、文档与汇报」。沿用现有结果与授权机制，不增加阶段。

读取 `../flow-codex-core/references/platform.md` 和 `references/openspec-readiness.md`。根模式先使用
core 的 `domain-model.md.tmpl` 完成领域发现；未经 domain verify，不生成方案设计产物。单对话可以执行语义自查，须标明 self；已授权独立审核时保持独立验证路径。

## 根模式

1. 按 `../flow-codex-core/references/git-conventions.md` 明确需求号、中文标题、英文短名和交期，用 init 生成目录及 change.json；已有需求读取或定点 adopt，不重命名。只询问讨论中缺失的信息。目录创建后按 `../flow-codex-core/references/conversation-links.md` 关联当前设计对话；这不改变 domain 门禁。
2. 读取根 Flow 配置和已有需求产物。
3. **除命名元数据外，只创建或修复领域模型**：读取 `../flow-codex-core/assets/templates/domain-model.md.tmpl`，在
   `.flow/changes/<change_name>/domain-model.md` 记录本 change 的 Decision ID、Fact ID、生效条件、
   不生效条件/反例、可定位 E1/E2 证据、冲突与未决问题。只覆盖会影响实现分支的决策点；不得扫描
   整个系统，且不得把概要设计、实现设想或 agent 推断作为领域事实证据。
4. 返回 `[FLOW_DOMAIN_RESULT] DOMAIN_DRAFT`，列出产物路径和未决问题，并明确提示
   `flow-codex-verify verify_mode=domain`。**立即停止**：不得在同一动作内生成概要设计、开发文档、
   task、发版记录、操作链路或 OpenSpec，不得自称 domain PASS 或 `DOMAIN_VERIFIED`。

当 `domain-model.md` 已存在但没有来自 `flow-codex-verify verify_mode=domain` 的完整
`[DOMAIN_VERIFY_RESULT] PASS`、`phase: DOMAIN_VERIFIED` 和同一 `domain_model_sha256` 结论时，保持
`DOMAIN_DRAFT` 并停止；不得以文档存在、用户催促或 agent 判断绕过该门禁。领域模型变更后，旧
指纹失效，必须重新执行 domain verify。

以下方案设计步骤仅在独立 domain verify 已确认 `DOMAIN_VERIFIED` 且指纹匹配后适用。

5. **查询 Apifox 已有接口**：如 Apifox MCP 可用，对涉及的接口（新增/修改）**必须**使用 `getStructureInfo`（`entityType=endpoint`，`projectId`）定位候选，再 `readEntityDetails` 读取定义——修改的查当前定义对比差异，新增的查命名冲突。**禁止**仅用 `listOpenApiEndpoints` 关键词搜代替上述步骤。Apifox 链接格式：`https://app.apifox.com/link/project/{projectId}/apis/api-{entityId}`。MCP 不可用时降级跳过并在 §3.2.4 Apifox 列标「待录入」。
5.5 **现状链路提取**（产出 `操作链路.md` 的 `as-built` 部分）。
   - 先读 `../flow-codex-core/assets/templates/操作链路.md.tmpl`。
   - 从需求涉及的**入口端**（小程序/H5/PC 页面、定时任务、上游 MQ）出发，用代码检索逐跳还原调用链：入口调了哪个接口 → 该接口由哪个可部署服务承载 → 它又调了谁。
   - 每个 `as-built` 步骤 **MUST** 记录 `文件:行` 或 `文件#符号` 级依据。
   - 前端/上游仓库不在根 `.flow/config.yaml` 时，向用户索取路径；拿不到则该行写 `未校验（原因）`。
   - **禁止**仅凭需求文档、概要设计或既有认知推导 `as-built` 行——这会使后续 §D 退化为设计自证。
   - 纯新建服务且无既有链路时，可无 `as-built` 行，但须在「未覆盖说明」写明。
6. 创建或修复 `.flow/changes/<change_name>/概要设计.md`、`开发文档.md`、`task.md`、`发版记录.md` 和 **`操作链路.md`**。
   - 生成 `开发文档.md` 前读取 `../flow-codex-core/assets/templates/dev-doc-maintenance.md` 与 `开发文档模板.md.tmpl`。
   - 生成 `概要设计.md` 前读取 `../flow-codex-core/assets/templates/overview-design.md.tmpl`。
   - 在概要设计的「领域事实引用」中列出已验证 Fact ID、影响 Decision ID、方案消费位置、正向要求和反例/禁止行为；业务规则、数据访问契约和验收项必须引用这些 Fact ID，不得新增未验证的业务推断。
   - 生成 `操作链路.md` 前读取 `../flow-codex-core/assets/templates/操作链路.md.tmpl`；在步骤 5.5 的 `as-built` 基础上补 `new` / `changed` 步骤，每步填 `owning spec`（与 Spec 矩阵一致）。
   - **概要设计必需内容**（可集中于正文之后的追溯部分；保留标题与语义，兼容原布局）：
     - `## 领域概念`、`## 歧义裁决`、`## 审核 pass / 写库决策表`（条件 mandatory）、`## 集成 / 联调范围`、`## 数据访问契约`（条件 mandatory）
     - 领域概念：先查 KB 功能域；有则 `来源: kb` + KB 引用，无则 `来源: change` + `kb_action: 待沉淀|无需`
     - 涉及合同、审核节点、预警类型、身份/权限码等必须先查 KB；不得用实现别名代替未定义词条
     - 子 OpenSpec 生成时 **MUST** 引用根领域概念词条名及已验证 Fact ID，声明对应实现分支、正向要求、反例/禁止行为和单元测试责任；禁止单独发明更模糊的同义表述
     - 新增或修改列表、分页、报表 SQL，或改变既有查询的 JOIN / 选行 / 过滤逻辑时，`数据访问契约` **MUST** 写出主表过滤键、每个 JOIN 的等值键、期望基数/选行语义、唯一性或索引依据、跨服务参考实现及偏离理由、列表 SQL 与分页 count 的 EXPLAIN 验收；没有此类查询时写「无」。
     - 相关服务 OpenSpec `design.md` **MUST** 带本次适用契约行及允许/禁止 SQL 形态；不得把 `max/min`、相关子查询或去重当作未定义的「最新」推断。跨服务同字段/同查询必须指定唯一参考服务或 SQL；偏离须在根契约和 OpenSpec 同时写明理由。
   - 开发文档各章节的设计阶段内容，按 `dev-doc-maintenance.md` §7 执行：需求与业务验收明确，实现章节先摘要/占位，接口只列本次新增/修改并按步骤 5 填实际 Apifox 链接或待录入；服务按可部署单元登记。禁止项和自包含要求以该模板为唯一来源。
   - §3.2.4 每条新增/修改接口必须在操作链路中找到调用方；缺失时质疑接口必要性，不为通过检查编造调用方。
7. **Spec 拆分铁律（最终阻断由 verify ERROR 判定；design 不得自声明可 assign）**——写 `task.md` 前**必须**读取 `../flow-codex-core/assets/templates/task-md-maintenance.md` §2.2 与 §3.1。
   - 在 `概要设计.md` 产出 **「Spec | 服务 | 职责 | 依赖」矩阵**（每行恰好一个服务；跨仓同能力须多行、c 递增）。
   - `task.md` 开发顺序必须符合 §2.2 格式：`{序号}. {spec-id}（{单一 service}，依赖 cX 或 —）`。
   - 写 task / 矩阵时若发现以下情况须**当场修正**（assign 门禁仍以 verify 为准）：
     - 某 c 的开发顺序行或矩阵行出现 `+`、顿号、多个服务名
     - 某 c 对应多个 OpenSpec change 目录或多个 git repo
     - 概要设计「开发顺序」仍按服务枚举而非 spec 矩阵驱动
8. 对每个服务 spec（每行矩阵 = 一个 OpenSpec change）使用已安装的 OpenSpec 流程生成 proposal、design、delta specs 和 tasks。
9. 对每个 spec 执行 OpenSpec readiness 检查，持续补齐设计，直到没有阻断项。
10. 提示用户或根 agent 执行 `flow-codex-verify`（`verify_mode=design`，覆盖 §A+§C+§D+§E）。**不得**自声明 design 完成或可 assign；**不得**输出 verify PASS 结论。
11. 返回 Spec 矩阵、spec 依赖图、apply-readiness 与已产出 artifact 清单（不含 verify 结论）。

## design 不做的事

- **不**替代 `flow-codex-verify`（§C/§D/§E 门禁由 verify 判定）
- **不**替编排人确认 WARN（assign 前由编排人对 verify 输出的确认清单逐项确认）
- **不**写入 KB（归 `flow-codex-kb` / archive 后沉淀）

## 服务模式

只创建或修复一个已分配的服务 spec。以内联执行 agent 运行且需要独立设计审核时，向根 agent
返回审核 checkpoint，不要尝试启动嵌套审核 agent。

生成的 OpenSpec 须与根 `概要设计.md` 领域概念一致；不一致时修复 OpenSpec 而非改根概念（根概念变更走 `flow-codex-change`）。子 spec 不得擅自改根领域概念。子 spec **不得**修改根 `操作链路.md`；发现链路与实际不符时向根 agent 报告，由 `flow-codex-change` 统一更新。
