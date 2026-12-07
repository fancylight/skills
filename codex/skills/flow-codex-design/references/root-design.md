# 方案设计

仅在 DOMAIN_VERIFIED 且领域指纹匹配后读取。沿核心 git-conventions.md 准备根/服务需求工作区；服务在写 OpenSpec 前以最新 origin/main 建立工作区。记录实际路径及基线；更新基线影响既有 Fact 时先回领域核验。

根方案涉及职责/依赖调整、共享组件扩展或事务/异步/跨服务先后顺序风险时，读取 core [design-boundaries.md](../../flow-codex-core/references/design-boundaries.md)，确定适用的类图、时序图及行为边界；在细化子 spec 前明确根约束。

5. **维护 Apifox 接口契约**：如 Apifox MCP 可用，对涉及的接口（新增/修改）**必须**使用 `getStructureInfo`（`entityType=endpoint`，`projectId`）定位候选，再 `readEntityDetails` 读取定义——修改的查当前定义对比差异，新增的查命名冲突。**禁止**仅用 `listOpenApiEndpoints` 关键词搜代替上述步骤。Apifox 链接格式：`https://app.apifox.com/link/project/{projectId}/apis/api-{entityId}`。方案确定后按 core 的 apifox-contracts.md 新建/更新并回读；普通实施须完成同步，明确先编码授权时登记延期。
5.5 **现状链路提取**（产出 `操作链路.md` 的 `as-built` 部分）。
   - 先读 `../../flow-codex-core/assets/templates/操作链路.md.tmpl`。
   - 从需求涉及的**入口端**（小程序/H5/PC 页面、定时任务、上游 MQ）出发，用代码检索逐跳还原调用链：入口调了哪个接口 → 该接口由哪个可部署服务承载 → 它又调了谁。
   - 每个 `as-built` 步骤 **MUST** 记录 `文件:行` 或 `文件#符号` 级依据。
   - 前端/上游仓库不在根 `.flow/config.yaml` 时，向用户索取路径；拿不到则该行写 `未校验（原因）`。
   - **禁止**仅凭需求文档、概要设计或既有认知推导 `as-built` 行——这会使后续 §D 退化为设计自证。
   - 纯新建服务且无既有链路时，可无 `as-built` 行，但须在「未覆盖说明」写明。
6. 按 core 的 root-artifacts.md 确定产物归属、完成根存储设计和开发文档 DDL。正式扩展在概要设计登记；不得交给服务补根表设计。创建或修复 `.flow/changes/<change_name>/概要设计.md`、`开发文档.md`、`task.md`、`发版记录.md` 和 **`操作链路.md`**。
   - 首次创建 `task.md` 的 frontmatter 必须写 `status: planning` 和当天 `updated`；按 core 的 `assets/scripts/flow-task-status.py check --task <task.md> --status planning` 复核，再按 core platform.md 同步关联对话标题与分区。领域草稿阶段仍不得提前创建 task。
   - 生成 `开发文档.md` 前读取 core `assets/templates/` 的 `开发文档模板.md.tmpl` 和 `dev-doc-maintenance.md`。按模板填写 §2 固定表格，在 §3 先交代全貌，再按主题展开规则、契约和验收。
   - 生成 `概要设计.md` 前读取 `../../flow-codex-core/assets/templates/overview-design.md.tmpl`。用正文维护当前技术决定，接口、数据和职责原位列清，领域依据和编排追溯集中后置。产物分工见 core `root-artifacts.md`。
   - 在概要设计的「领域事实引用」中列出已验证 Fact ID、影响 Decision ID、方案消费位置、正向要求和反例/禁止行为；业务规则、数据访问契约和验收项必须引用这些 Fact ID，不得新增未验证的业务推断。
   - 生成 `操作链路.md` 前读取 `../../flow-codex-core/assets/templates/操作链路.md.tmpl`；在步骤 5.5 的 `as-built` 基础上补 `new` / `changed` 步骤，每步填 `owning spec`（与 Spec 矩阵一致）。
   - **概要设计必需内容**（可集中于正文之后的追溯部分；保留标题与语义，兼容原布局）：
     - `## 领域概念`、`## 歧义裁决`、`## 审核 pass / 写库决策表`（条件 mandatory）、`## 集成 / 联调范围`、`## 数据访问契约`（条件 mandatory）
     - 领域概念：先查 KB 功能域；有则 `来源: kb` + KB 引用，无则 `来源: change` + `kb_action: 待沉淀|无需`
     - 涉及合同、审核节点、预警类型、身份/权限码等必须先查 KB；不得用实现别名代替未定义词条
     - 子 OpenSpec 生成时 **MUST** 引用根领域概念词条名及已验证 Fact ID，声明对应实现分支、正向要求、反例/禁止行为和单元测试责任；禁止单独发明更模糊的同义表述
     - 新增或修改列表、分页、报表 SQL，或改变既有查询的 JOIN / 选行 / 过滤逻辑时，`数据访问契约` **MUST** 写出主表过滤键、每个 JOIN 的等值键、期望基数/选行语义、唯一性或索引依据、跨服务参考实现及偏离理由、列表 SQL 与分页 count 的 EXPLAIN 验收；没有此类查询时写「无」。
     - 相关服务 OpenSpec `design.md` **MUST** 带本次适用契约行及允许/禁止 SQL 形态；不得把 `max/min`、相关子查询或去重当作未定义的「最新」推断。跨服务同字段/同查询必须指定唯一参考服务或 SQL；偏离须在根契约和 OpenSpec 同时写明理由。
   - 编码前在概要设计既有「验收标准」写一页纯业务黑盒验收表。每项给稳定场景 ID、明确初态和输入、用户操作、可见预期、业务依据和关键反例。预期从原需求、已确认口径或可核实样本推导，表内只写业务语言。带入当前设计评审，保留确定版本作为下游基线。
   - 开发文档按 `dev-doc-maintenance.md` §7 完成设计阶段的业务说明、数据语义、必要 Mermaid 图和可观察的验收场景；按 §5.6 判断图示适用性，操作链路不能代替业务图。讨论草稿可占位，正常设计交付不能仅留摘要等待实施后补。填实际 Apifox 链接、自包含 DDL 和可部署服务，回读证据留在既定记录，不写进业务正文。
   - 交付前执行 `verify-checklist.md` §A.4，包括实际运行 A.4.0。按检查项整理混杂段落、重复或防御性赘述，保留决定行为、接入和验收的细节。
   - §3.2.4 每条新增/修改接口必须在操作链路中找到调用方；缺失时质疑接口必要性，不为通过检查编造调用方。
7. **Spec 拆分铁律（最终阻断由 verify ERROR 判定；未实际执行并通过不得声明可 assign）**——写 `task.md` 前**必须**读取 `../../flow-codex-core/assets/templates/task-md-maintenance.md` §2.2 与 §3.1。
   - 在 `概要设计.md` 产出 **「Spec | 服务 | 职责 | 依赖」矩阵**（每行恰好一个服务；跨仓同能力须多行、c 递增）。
   - `task.md` 开发顺序必须符合 §2.2 格式：`{序号}. {spec-id}（{单一 service}，依赖 cX 或 —）`。
   - 写 task / 矩阵时若发现以下情况须**当场修正**（assign 门禁仍以 verify 为准）：
     - 某 c 的开发顺序行或矩阵行出现 `+`、顿号、多个服务名
     - 某 c 对应多个 OpenSpec change 目录或多个 git repo
     - 概要设计「开发顺序」仍按服务枚举而非 spec 矩阵驱动
8. 对每个服务 spec（每行矩阵 = 一个 OpenSpec change）使用已安装的 OpenSpec 流程生成 proposal、design、delta specs 和 tasks；承接适用的根图/段落及职责、顺序和旧行为约束，不自行扩大范围。
9. 对每个 spec 执行 OpenSpec readiness 检查，持续补齐设计，直到没有阻断项。
10. 在当前对话执行 `flow-codex-verify`（`verify_mode=design`），适用检查以该 skill 及其 checklist 为准。verify 保持只读，需修正时回设计职责处理并重验受影响项；沿用现有 ERROR/WARN 规则和预算。未实际执行并通过不得声明 design 完成或可 assign；执行后引用真实结果，自查标 self，不冒充独立审核。

   - 主对话以原需求和已确认取舍为准。把意见按「有据必修」「业务取舍待裁决」「有据关闭」处理。先判断问题成立及阻断依据，再复用现有机制选最小修法。需要改变已确认业务口径或扩大承诺时，将问题和可选修法交用户裁决。对尚缺依据的意见指出证据缺口，适用的 ERROR 不自行豁免。
   - 用户要求跨对话审核时，在原设计和已有审核结论中交接原需求及证据、已定业务口径和非目标、当前设计版本、未关闭问题及本轮差异。复审沿用问题编号和原裁决，按 verify 的设计复审范围收口。
11. 按 root-artifacts.md 盘点本阶段产物，正常 assign 再保存已验证设计基线。返回 Spec 矩阵、spec 依赖图、apply-readiness、已产出 artifact 清单及实际 verify 结论和未覆盖项；只做设计时在此收尾，已授权实施时按现有入口继续。
