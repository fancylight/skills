# Changelog

本文件记录 **Flow Skill 仓库**（skills 框架本身）的变更，不包含业务项目（如 glm）的需求 changelog。

格式基于 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.0.0/)。

---

## [Unreleased]

### 已部署环境接口回归

- Codex 与 AGY 新增 `flow-codex-env-regression`，复用项目的 Python 套件，在测试环境执行授权回归、在生产环境核验只读接口，并将结论和证据交回业务需求。
- 接口回归用例和报告按 `集成测试/test/`、`集成测试/prod/` 分环境归档，根 `集成测试.md` 统一索引并保留本机验证结论。

### 设计审核与本地集成测试

- 设计初审记录可核实的缺陷，复审按问题和本轮差异收口。主对话保留已裁决边界，按影响和证据选最小修法。
- 编码前在概要设计给出一页业务黑盒验收表，测试设计按稳定场景 ID 承接原始预期。
- Codex 与 AGY 共享 v2 常驻环境和批量测试入口。单服务定点更新，单次测试只清理当次夹具并保留原始证据。

### Antigravity App

- 新增从现有 `flow-codex-*` 生成 AGY App 插件的安装入口，支持隔离项目预览、项目安装和全局安装。插件复用 Flow 的 Git 校验、交付规则和测试脚本，按 App 能力处理浏览器和 Flow Board 对话关联。
- 提供 App 验收清单和 Flow Board 仓库的关联接口交接说明。

### Codex 文档与交付闭环

- 开发文档用总体时序说明多方调用、异步和分阶段提交，并列会产生不同结果的入口。概要设计前置当前接口、数据及技术决定，接手时按产物用途查阅。
- 正常变更和直接修改共用交付查证。`flow-artifacts.py --stage delivery --changed-api SERVICE METHOD PATH` 核对两份根文档的当前接口登记。交付反馈复用原记录，按实际证据区分首次与最终验收、测试耗时和用户介入。
- 阶段提交与真实 OpenSpec 归档回归使用可提交的编排子目录。夹具按当前 Git 命令的参数初始化和提交，仓库顶层 `/.flow` 仍按本地编排资料处理。

### Codex 开发文档模板与可读性

- 生成及回写使用同一模板。§2 需求分析的固定表格由 verify 和 check 只读校验。正文先交代业务全貌，再按主题组织页面行为、业务规则、接口和验收。
- 审核指出混杂段落、重复和防御性赘述的具体位置。保留影响业务结果、接入或断言的细节，章节用内容主题命名。

### Codex 需求统一四阶段（2026-11-04）

- completed 对应待发版，archived 对应已完成；统一实际实施、测试环境验收/用户接收及单对话交付入口。本地测试不单独推进，接收不伪造正式测试 PASS，不放宽归档独立门禁。
- 新归档使用 archive_pending 保护必要收尾中断，增加 begin/finish-archive 与受控 reopen；历史归档、旧测试证据及 controller 保持原读取，不批量改写或移动对话。
- 旧对话写入前重读本地阶段契约，核对可选看板契约和真实任务；标题、分区分别写入并回读，工具缺失分别报告。
- 验证：Codex规范及skill快速校验通过，状态脚本8项、安装事务13项及安装后检查通过；配套看板构建、201项回归及新STDIO契约v2通过。2026-11-04已安装到全局，175个包文件摘要一致，未修改hook。重庆两江案例17份证据摘要和临时副本8项离线回放通过，按用户明确处理多事项关联冲突后同步待发版。旧网页/MCP进程未重载，网页重启被自动审批拒绝；未执行真实归档收尾或独立模型前向评估。

### 归档 main 集成、工作区回收与授权复用（2026-11-03）

- Codex 归档明确独立根文档仓需求 worktree 先归档并提交，再合入文档 main，验证正式材料、证据和引用；保留非 Git、仅本地编排资料及用户指定目标的适用边界。
- 收尾清单复用已明确的 KB、推送、main 集成和回收授权，仅确认缺失或实质变化的范围。获批且符合条件的根、业务和测试需求 worktree 实际回收，逐项说明保留原因；多需求串行、同仓多 spec 按工作区去重，不删除分支。
- 正式材料集成后主动将 Flow Board 来源切到 main 等正式位置并回读，回收后再次核验，不依赖 archived 自动切换或删除后的回退；不把 task 状态当作整体收尾完成。
- 2026-11-03 安装到全局 skills，仅更新 archive/core；安装后交付检查通过，175 个包文件与候选包哈希一致，hookChanged=false。隔离安装事务 13 项及归档脚本 11 项回归通过；未执行真实业务归档。多对话统筹及侧栏同步时机调整仍为讨论方案，本次未实现。

### 本地 Flow 编排目录禁止入提交（2026-10-30）

- Agent 的 check-commit/commit 拒绝仓库顶层 .flow 的新增、修改，包括显式允许路径；清理已误跟踪内容可仅提交删除并保留本地文件。flow 源码目录和其他目录内的必要测试夹具保持可提交，不新增 Git hook。
- 初始化通过本地 info/exclude 忽略 .flow，阶段保存明确其仅本地维护；review 同时核对暂存区与本需求累计差异，识别前次提交混入的编排资料。规则仅更新 Codex，保留既有业务文件和旧 Claude 安装。

### Agent 提交文件边界与用途审核（2026-10-30）

- Agent 的 check-commit/commit 读取 Git 暂存对象，对约定 .runtime 运行产物和可选精确允许/排除范围做轻量拦截；删除运行产物或排除文件可用于清理，JSON、二进制和脚本只提示审核，不按后缀或大小阻断。
- Codex review 按需核对非源码产物的用途、归属、真实测试消费及最小必要范围，并覆盖已确认基线以来的累计差异；发布辅助材料不因“测试需要”混入业务服务提交，保留必要原始格式夹具，不新增审核阶段、逐文件审批材料或 Git hook。

### 修复需求分支与反馈源码调查（2026-10-29）

- Flow 新需求支持 feature/bugfix 前缀，init 新增 --branch-prefix（默认 feature）；兼容已有合法 bugfix 元数据，保留完整分支、短名、交期与绑定身份校验。
- Codex feedback 在 IDEA 不可用或工程不匹配时直接用代码搜索与源码阅读继续调查，移除 GitNexus 授权提示，明确动态调用的证据边界；使用 Codex 模板覆盖，保留旧 Claude 规则与安装。
- 2026-10-29 安装至全局 skills，仅更新 core/feedback；30 项 Git 回归、13 项安装事务检查与安装后 2 项 bugfix 回归通过，安装文件与源码哈希一致。未重跑 GLM 业务调查。

### 根设计边界与渐进披露（2026-10-28）

- Codex 根方案按职责/依赖、共享组件及执行顺序风险提供类图或时序图，以源码和现有能力缺口支撑设计，明确允许变化、保持行为和兼容反例；不机械要求两种图、固定编号或新增机制。
- 共享 reference 由根方案、design verify 和业务实现 review 按需读取，领域调查不加载技术图细则；子 spec 承接适用根约束，审核检查实际行为而非只认文件白名单，保留必要局部兼容扩展和直接修复路径。
- 现有 C/E 门禁补齐根边界传导，统一 §D 结构检查与关键链路语义核验口径；仅复核本次受影响设计，不新增阶段、状态或公共 Git 行为。旧 Claude 与全局安装不变。

### 归档看板来源与文档核验（2026-10-23）

- Codex 归档复用 Flow Board 现有需求、工作区、文档列表及正文工具，先确认唯一需求和实际来源，再按交付范围核对状态、文档内容与引用。
- 本地归档后、长期材料集成后和回收后的原收尾节点回读；同时核对 task 正文，避免 archive 目录显示 archived 掩盖状态未完成或读到旧工作区。
- 区分生命周期、产物/绑定、刷新与服务读取故障；保持原测试、SQL、发布、合并及确认门禁，读取失败明确核验未完成，不增加状态、后台轮询或需求内核验文件。仅更新 Codex 规则，保留旧 Claude 独立安装。
- 2026-10-23 按用户授权安装至全局 skills；以已安装包对应发布源为基线，仅更新 archive/core 的六个归档文件，完成备份、安装清单、正文回读及安装后检查，保留其余 23 个 Flow skills。

### 行为范围审核与授权内连续设计（2026-10-21）

- 范围以最新明确要求、已确认业务边界和实现前基线为准，检查旧机制适用范围及实际行为变化；必要配套修改可继续，不以文件数量或公共代码修改判断过度设计，不以回写设计取得范围授权。
- 单对话 apply 自查复用现有 review 的适用检查并标 self，先查越界再查遗漏，在原「非目标」项记录具体行为依据；沿用直接修复、测试和既定交付记录，不增加审核阶段。
- 已授权完整设计在当前对话完成 domain/design verify，同步入口、默认提示词和领域模板，保留真实验证、指纹、ERROR/WARN 和预算约束；只读分析、草稿与测试设计不越过各自授权终点。仅更新 Codex 源规则，保留旧 Claude 独立安装。

### 开发文档业务表达与必要图示（2026-10-20）

- 模板及维护规范面向测试和接手开发，以业务场景、条件、行为和结果组织正文；必要技术契约、SQL 和上线依赖保留。
- 有连续业务步骤、分支或状态流转时提供 Mermaid 图；设计阶段完成业务说明及验收场景，回写同步规则、图示和预期，清理相反旧结论。
- 正文及附录禁止代码修改、提交、审核、测试和同步流水，历史与交付经过归既定记录；verify/check 增加业务可读性、必要图示和图文/验收一致性审查，不以文本或图块存在冒充语义通过。更新 Codex 源规则，保留旧 Claude 独立安装。

### 归档收尾统一确认与工作区回收（2026-10-15）

- 归档前核验业务交付与最新 origin/main 的包含关系，区别随后新增的归档提交；缺证据不冒充可归档。
- 根与子 spec 本地维护提交后，统一展示 KB diff、逐仓推送范围和回收清单确认；获批后完成 KB、推送回读、长期保留及安全回收，不逐命令重复询问。
- 新增只读归档 Git 检查工具，覆盖实际远端包含关系及工作区回收资格；根材料保留检查拒绝同一待回收 worktree 内的副本。仅更新 Codex，不改变独立 KB/feedback 权限。

### 集成测试真实就绪与受控认证（2026-10-13）

- v2 fixtureSchema 绑定实际配置数据源和锁定来源，进入 resolved 指纹；静态条件报告明确真实就绪尚未检查。
- prepare 先只读检查 MySQL/PG 表列约束及 Mongo 集合索引，逐项证据完整通过后才启动 SUT；controller 再核对运行绑定及必需项。
- 保留旧 14 项认证，新增实际 facade/controller/runner/finish 的隔离能力认证；环境准备前检查能力、解释器与依赖。
- 存量需求保留分支和历史，通过可移植框架提交、目标文件重新认证与 revise/review-design/resume 接纳；不自动续预算或启动业务集成。仅更新 Codex 运行资源。
- 版本接纳允许框架模板既有的操作手册与脚本、自测一同升级，其他文件继续受原实施范围门禁约束。

### 项目环境区分原生上传夹具（2026-10-12）

- 既有 Python 文件上传接收器由 runner 校验、启动和清理，不再错误要求 Docker 容器登记；中间件 managed 替代及 Docker 上传进程仍拒绝。增加对应回归检查。

### 产物布局与归档提交闭环（2026-10-12）

- 文件用途与位置分别检查；登记文件名不再放行顶层扩展布局，兼容约定交付、既定测试文件和存量进度/证据目录。
- 明确当前权威产物的整理与引用责任，assign 交接保存派发后修改，测试沿已有节点保存结果。
- 归档覆盖根目录移动、服务 OpenSpec 及主 specs 更新；逐个检查实际根/业务/测试工作区的提交和剩余文件，通过后才同步侧栏并报告整体完成。
- 盘点支持重复 workspace-repo 和 require-clean，保留旧需求范围输出；脚本保持只读，不替代工作区清单核对、业务审查或提交 audit。

### 修复需求对话标题状态同步（2026-10-12）

- 需求状态变化后同时维护关联对话标题与分区，完成和归档统一显示已完成；保留业务名称、角色标签和日期，重复执行不重复添加标记。
- 标题与分区分别回读和报告，工具缺失或一项失败不冒充全部同步成功；只读查询不修改侧栏。公共规则覆盖设计、开始实施、重开、完成与归档。

### Codex 渐进披露与需求交付（2026-10-12）

- 收敛入口描述、条件加载和重复Git说明；分离单对话与委派限制，保留适用质量门禁。
- 需求worktree幂等准备，服务首次fetch origin/main；根Git可选，归档后同身份绑定可更新。
- 根表设计/DDL、正式扩展布局、设计阶段Apifox同步与回读；明确先编码授权可延期但交付需补齐。
- 根产物阶段只读盘点、文件保存、接手归档及KB候选落盘；worktree仅按需回收。
- 新controller辅助布局兼容旧state；候选包先验证，受管安装备份、校验及失败恢复。


### Git Hook 职责收敛（2026-09-29）

- 移除分支、worktree、发布集成及恢复命令的统一拒绝，按当前任务授权使用原生 Git；release 不再被单个 feature 绑定阻塞。
- 保留新写提交的编号与中文格式入口；拣选保留源消息，进行中的集成允许 commit --no-edit。继续、中止和推送不再被旧分支绑定误挡，放行不代替用户授权。
- 增加临时仓库 release 拣选冲突、中止、续跑、消息保留及源目录不受影响的回归验证。

### Flow 状态与 Codex 分区核对（2026-09-29）

- 需求设计、实施、测试完成、范围重开及归档阶段明确维护 `task.md` 状态；新增受控状态更新脚本，拒绝跳级和在目录移动前标记归档。
- Flow Board 可保存 Codex 原生分区的只读观察结果，区分 Flow 建议位置、实际位置与过期数据，提示手动移动造成的偏差；支持定期导入观察结果。

### Flow Board 对话关联（2026-09-23）

- Codex 需求设计、反馈 Intake、业务与测试接收阶段可将可信当前对话 ID 追加到根 `.flow/board/conversations.json`；一事项支持多对话，不影响 Flow 状态与门禁。
- 可记录 Cursor 对话和显示标题，历史对话经人工核对后批量回填；需求卡片可跳转 Jira 并打开本地事项目录。
- 记录侧栏分区同步规则：以 Flow 文件为状态源，仅在 Codex 原生对话管理工具可用时移动已关联对话。

### 工作站点公共能力（2026-09-21）

- 新增 flow-codex-sites：Edge 扩展优先，跨 Flow 阶段复用个人平台／操作手册，普通操作不创建 feedback。
- 个人资料独立于安装目录；支持成功后自动补齐、局部重定位、动态租户菜单和 GBP 多模块目录。旧 CDP 文档作为兼容资料。
- 安装测试覆盖重复安装、个人数据保留和回退边界。首批真实验证范围及登录缺口见 docs/sites-delivery-20260921.md，不以入口登记冒充操作通过。

### GLM 项目环境准备与运行前接入（2026-09-21）

- 新增项目 Docker 允许清单与 status/ensure 入口，仅按本次依赖复用或启动既有实例；禁止自动创建替代容器。
- flow-test 在静态预检前、新版 runtime 在业务投递前执行项目环境检查，保留原预算和配置中心/服务就绪检查；报告具体修复动作。
- 修正旧运行契约将探针失败等同用户授权不足的规则，保留真实权限边界。
- GLM 清单不接受私建 Kafka/huawei 容器；旧 standalone runner 升级及真实 Kafka 配置修复不冒称已完成。

### Added

- 测试 design 至交付的追加式计时接口，支持阶段、暂停恢复、介入原因、重复事件去重与中断未分类；不影响 controller 授权、预算或测试 PASS。
- 业务用例生成总览与具名明细表，兼容原字符串源；runner 收集实际断言埋点，无埋点时保持未知。

### Changed

- 范围与 controller 拒绝补充具体动作及恢复指引；移除测试 skills 的逐次编辑租约检查和探针失败一律等待人工要求。
- 业务仓无关文件可通过精确内容与构建影响证据排除，禁止用清理全仓解锁。静态环境预检明确不代表运行就绪，已有资源保留运行时身份核验后复用。

### Fixed

- 自测不再假定临时目录含空格；Maven 参数检查核对完整项目路径。自定义 ArtifactRoot 的报告与认证统一引用实际证据位置，保留隔离与证据哈希校验。

- 统一业务/测试 worktree 的 rebind 入口，兼容无 execution 的旧状态；复用既有整理并继续测试授权，同步当前 harness 路径，保留历史/预算并使旧结果失效，补齐迁移后继续审核与版本接纳的回归。

- 允许现有业务及测试 worktree 位于编排根目录外，默认不创建第三个运行副本；保留精确版本和仓内脚本/配置边界校验。revise 可核实同仓身份后切换主仓绑定，保留历史与预算。

- 分离旧测试执行预算与后续用户授权的设计/开发：新增 revise/review-design，保留运行门禁与历史；明确授权的新执行轮次记录独立预算历史，防止旧 budget-exhausted 永久阻断新需求。

- Flow Hook 统一写入 config.toml 的独立标记块，迁移旧版仅含 Flow 的 hooks.json 并保留备份，消除同层双来源提示；重复安装和撤销保留其他配置及信任/启停记录。

- 补齐 Codex Git 的 create-worktree 入口，支持明确的本地及远端跟踪基线，创建后绑定新工作目录并保留源目录状态；修复 Hook 拦截 worktree 却只提示 create-branch 的流程死路，增加真实临时仓回归。

- 修复 11 个 Codex 技能入口的 UTF-8 BOM，恢复 design、verify、review 及测试技能的可发现性；校验和安装共用原始字节检查，安装前拒绝不合格源文件，复制后复核入口，避免文本读取隐藏编码错误。

### Changed

- Codex 设计及实现审核要求原始依据与可证伪输入；新增正式测试切片与统一执行入口，沿用 controller 状态管理修复、历史证据、结果审核及30分钟总预算。runner 保留首个失败并单列清理问题；PowerShell 7 的状态读取保留原始日期字符串。

- 修复 Codex Git hook 阻断恢复已有需求分支却只提示 create-branch 的缺口：新增 switch-branch，校验目标绑定、本地分支和已跟踪改动，保留既有提交与无冲突的未跟踪测试证据；实际路径冲突（含被忽略文件）仍拒绝覆盖，补充恢复开发及拒绝不安全切换的回归测试。

- Codex 需求以 change.json 绑定编号、英文短名、初始交期及完整分支；中文提交规范覆盖业务、文档和测试。增加本地 Git 校验/提交/统计脚本及可撤销的 Codex PreToolUse 接线，保留手动 Git 和存量历史，不改变单对话流程。

- Codex环境预检兼容既有字面量TCP端点和多服务/多仓SUT拓扑：逐服务核对指纹绑定版本，并要求主业务仓与controller一致；不弱化缺失引用、连接失败或版本漂移的拒绝。

- Codex测试实施中支持已授权范围修订的定点设计审核记录；绑定真实提交、源摘要和退出场景，保留原阶段、lease、授权及历史，不绕过代码/环境/运行/结果门禁。

- Codex 集成测试先形成并审核业务用例，再设计运行/代码/夹具/观测；同一 canonical 源生成业务主体和技术附录，正式门禁拒绝纯技术映射。业务预览支持无技术字段，PowerShell 5.1/7 中文生成一致。新增 controller 追加用户授权和实施前设计重开/版本接纳入口，保留授权审计、旧审核与稳定基线，支持存量设计在原对话复核。

- Codex 首轮交付采用四项精简责任，明确单对话分阶段自查和可选委派，保留正式 Flow 状态与权限。增加项目本地命令执行/只读证据校验，复用 canonical 场景源，检查真实 JUnit、故障断言、构件与证据漂移；正式结果校验器可接入该检查。无 CI、后台服务或额外对话依赖。

- 全局短原则与 Flow 分阶段质量检查分层：共享工程质量约束覆盖复用、目标环境、必要复杂度、编码规范、真实验收和文档当前结论；Codex 与 Claude 入口引用同一来源。移除审核只检查设计一致性的限制，概要设计改为业务说明先行、追溯材料后置，兼容既有布局。
- Codex feedback 浏览器操作优先使用 Edge 控制工具，CDP 降为用户指定或 Edge 控制不可用 / 无法完成操作时的备用方式。保留 `.flow/cdp/` 手册兼容，通过 Codex 专属模板移除默认远程调试要求；Claude 不变。

### Added

- 独立 Java NeedBraces 检查器：固定 Checkstyle 14.1.0/JDK 21+，按指定文件与 Git 基线分离新增和历史违例；输出原始 XML 与 PASS/FAIL/UNVERIFIED/NOT_APPLICABLE，不修改业务 POM。新增真实工具回归及安装分发验证。

- **v2 standalone 场景选择与本地配置统一**：新增 canonical `-ScenarioIds` 精确过滤和本次 JUnit 报告校验，拒绝空选集、未知 ID、零匹配、越界或 skipped；部分结果 `fullSuite=false`，controller 拒绝将其登记全量 PASS。Git 忽略的 human 本地配置允许已有凭据，完整文件 SHA256 检测变化；日志脱敏后入独立 runs 证据目录。运行时增加 prepare/cleanup 契约、显式身份复用、按 SUT 关联配置证据、120 秒启动及 600 秒 suite 上限、PID/启动时间校验后的进程树清理。共享 helper 纳入 harness certification。

- **集成测试环境 v2 P3 隔离生命周期引擎**：新增 `run-resolved-environment.ps1`，消费锁定 fingerprint 的 resolved manifest，验证 provider target 身份和 SUT 配置消费证据，区分 managed 创建与健康实例复用，只清理本次创建的进程，并按 `CONFIG_INFRA` / `SUT_BUSINESS` 输出结构化结果；伪 provider/SUT/suite 自测覆盖正常、失败归因、复用所有权与敏感值脱敏。现有 v1 `system-test.ps1` 尚未切换。
- **集成测试环境 v2 P4 接线与迁移**：`system-test.ps1` 现按 manifest schema 保留 v1 或分派 v2，v2 强制 harness certification、controller fingerprint、resolved environment file，并输出结构化 evidence；运行所有权持久化 PID + start time，支持中断后的安全 cleanup。新增只写新文件的显式 migration-spec 迁移器，拒绝猜测 provider/SUT/evidence/runner 契约。
- **GLM P5 结构 shadow 与 Spring Config git backend**：provider service repo 与 configuration content repo 现分别锁定 revision；支持 git backend 的 `<configRoot>/<application>-<profile>.yml` target。真实 GLM committed snapshot 的配置敏感项被安全门禁阻断，临时引用化 clone resolver PASS。secret 检查补齐 `appSecret`、`secret-key` 与 CRLF 行尾回归；未启动真实服务或业务测试。

- **集成测试环境 v2 P2 preflight**：新增 `flow/scripts/validate-test-environment.ps1`，在
  `VERIFY_ENVIRONMENT` 阶段只读校验 controller/fingerprint、输入与 Git revision 漂移、配置 target、环境引用、managed
  executable/start script/端口，并执行 external TCP/HTTP probe；不启动 managed 服务。结构化 PASS 已通过隔离测试由现有
  controller 接受并推进 `TEST_ENVIRONMENT_VERIFIED`，BLOCKED 覆盖依赖不可用、端口占用、引用缺失和漂移场景。

- **集成测试环境 v2 P1 resolver**：新增 repo 级 environment descriptor 示例与
  `flow/scripts/resolve-test-environment.ps1`。resolver 在隔离 Git 仓中校验 provider/SUT revision、配置 target、
  managed/external 生命周期、结构化 probe、资源依赖环、路径越界和敏感值，生成确定性的
  `resolved-manifest.json` 与 `configurationFingerprint`；P1 尚未切换现有 runner。新增对应隔离 self-test，
  并接入 Codex/Claude 安装与仓库校验。

- **Claude 完整能力对齐 Codex（Phase 1–5）**：
  - **控制面 lease-v1**：`/flow:apply|assign|report|status` + 新增 `/flow:review`；`child-agent-prompt.md` 按 `protocol_version` 分支；缺省仍 legacy，新建 change design 写 `lease-v1`
  - **多模式 verify**：`format|domain|design|full|release`（+ 过渡 `legacy-api`）；design 强制 domain → DOMAIN_VERIFIED → 方案；assign/archive 门禁对齐
  - **集成测试全链**：`/flow:test-design|test-verify|test-assign|test-receive|test-apply|test-report|system-test`；`/flow:test` 改为 controller `next` 编排入口；`install.sh` 安装 `system-test/` 与 scripts
  - **feedback Discover/CDP** 对齐；`scripts/validate.js` 扩展 command↔skill stub、lease 词法、`flow/scripts` 存在性
  - 迁移清单：`docs/claude-lease-migration.md`
- **Phase 0 双宿主共享层（Claude 对齐预备）**：新增 `flow/docs/control-plane.md`（REVIEW/REPORT/test lease 词法 SoT）；`schema.md` / `config.yaml.tmpl` 增加可选 `protocol_version: legacy|lease-v1`（缺省 legacy）；宿主无关脚本迁至 `flow/scripts/`（validators + controller + 对应 tests/fixtures）；`codex/scripts/*.ps1` 保留过渡 shim；`install.sh` 安装 scripts + flow docs 且剔除 `templates/codex/`；`docs/claude-lease-migration.md`；ADR-002/005 与 `codex/PLAN.md` 改为 Claude 对齐中。

- **可验证集成测试控制器接入**：公开 test skills 统一读取 canonical controller state 与 `next`；实现派发、receive/apply/report 使用受控 lease，verifier 和 runner 只以绑定 revision/configuration 的结构化结果推进状态。持续 Goal 每轮只能执行 controller 返回的一个动作，不能自行跨级、提升授权、恢复或重跑。

- **集成测试 Flow 收口与配置停止**：移除独立运行前 skill 与 READY 凭据；设计阶段声明用户确认的配置来源、必需端点、
  最小只读探针和归属。implementation verify 保留静态检查；runner 仅在 implementation PASS、execution 授权、配置探针
  成功及 revision 一致时执行一次。失败统一停止分类，不自动修复配置、测试或业务仓。
- **集成测试失败归因与报告**：system-test runner 现在为每次运行生成统一 evidence index；FAIL 时收集原始报告和允许的
  日志/桩/数据库证据，生成脱敏 `failure-report.md`。失败项按配置、测试、数据契约、SUT 行为或未定性分类；证据不足只能
  标记 `UNDETERMINED`，同一 revision 不得重跑。

- **集成测试授权与范围硬门禁**：新增 `testAuthorization` ceiling（design / implementation / execution / result）、
  `validate-test-artifacts.ps1` 和 `test-scope-guard.ps1`。test-design/verify/assign/apply/test/system-test 现分别门禁
  授权、唯一 system-test 仓写入、静态实现校验、runner，以及 external-evidence BLOCKED、不可重置三轮 REJECT 和 stale
  capability fingerprint；模板、schema、status/archive 与结果记录同步。该变更不修改业务仓或自动修复外部证据。
  **迁移**：进行中的集成测试须补齐 `testAuthorization`、manifest `stage: "design"` 和 test-plan 的
  `system-test path:`，再重新执行对应阶段 verify。

- **集成测试设计协议与独立 verify**：新增 `test-design.md.tmpl`、`test-plan.md.tmpl`、`test-verify-checklist.md` 和 `flow-codex-test-verify`；test-design 固定 SUT revision、拓扑、真实/桩、夹具、观测和覆盖策略，test-plan 固定 AC→场景→方法→断言。design / implementation / result 三次只读验证分别门禁派发、runner 和完成状态；standalone runner 不得完成 Flow，local-only 不得进入发布或 Goal complete。
- **SQL 数据访问门禁**：`overview-design.md.tmpl` 新增条件必填「数据访问契约」；`flow-codex-design` 向 OpenSpec 传导过滤键、JOIN、基数/选行、索引与参考实现。`flow-codex-review` 审查相关子查询、`max/min` 选行、跨表风险形态及 Mapper 契约测试。`verify_mode=design` 新增 §F.1–§F.3，`verify_mode=release` 新增 §F.4，归档前强制最终列表 SQL 与 PageHelper count 的只读 EXPLAIN evidence；集成测试/发版记录模板同步记录风险与回滚。`scripts/validate.js` 同步 `.claude/commands/flow` 路径并支持中文模板名。
- **集成测试框架模板 + test-design scaffold**：`flow/templates/system-test/`（Maven 双模块、`scripts/system-test.ps1`、FixtureTool 等）；`flow-codex-test-design` 步骤 0 在编排根缺失测试仓时从模板初始化并登记 `type: system-test`；`codex/install.ps1` 安装 `system-test/` 目录树；`task-md-maintenance` §2.7 / runtime-contract 按 config 动态解析服务名。
- **设计阶段操作链路 + verify §D/§E + assign 门禁**：新增 `flow/templates/操作链路.md.tmpl`（`as-built` 行须带 `文件:行` 证据）；`verify-checklist.md` 新增 §D（D.1.1/D.1.2/D.2.1/D.2.2/D.2.5）与 §E（Apifox、接口表范围、文档一致性）；`verify_mode=design` 扩展为 §A+§C+§D+§E；verify 报告含编排人 WARN 确认清单；`flow-codex-design` 新增步骤 3.5 现状链路提取、产出 `操作链路.md`、Apifox MCP 强制路径、去自检化；`flow-codex-assign` 门禁扩展到 §D/§E；`flow-codex-change` 接口变化时同步链路。缺链路默认 WARN（`journey_required: true` 升 ERROR）；Apifox 待录入默认 WARN（`apifox_required: true` 升 ERROR）。默认 format / 全量 verify（§A+§B）行为不变。**Claude 侧已对齐**（`/flow:design|verify|assign`，见 Unreleased Phase 1–5）。
- **`flow-codex-feedback` Discover + CDP playbook**：Intake 后自动查已有 feedback / KB 选篇 / `{root}/.flow/cdp`；新增 `references/cdp.md`、`discover-kb.md`、`flow/templates/cdp-playbook.md.tmpl`；报告支持 `remediation` 与 `resolution=data-fix`（数据修复说明三段式）；收紧 feedback→KB（默认不写）；`validate.ps1` 校验 feedback/CDP 资源路径。**Claude `/flow:feedback` 已对齐 Discover/CDP**。
- **设计阶段领域概念 + verify §C**：`overview-design.md.tmpl` 强制「领域概念 / 歧义裁决 / 审核 pass 决策表 / 集成范围」；`verify-checklist.md` 新增 §C；`flow-codex-verify` 支持 `verify_mode=design`（§A+§C）；`flow-codex-assign` 派发前强制 design verify；`flow-codex-kb` / `flow-codex-archive` 联动 `kb_action: 待沉淀`。默认 format / 全量 verify（§A+§B）行为不变。**Claude 侧 design/domain 已对齐**。
- **`flow-codex-feedback`** / **`/flow:feedback`** — 线上反馈调查，`.flow/feedback/` 独立目录（懒创建）；不修代码、不写 task.md
- **`flow-codex-kb` feedback 入口** / **`/flow:kb feedback/{id}`** — 从调查报告沉淀 KB
- 模板：`feedback-index.md.tmpl`、`feedback-record.md.tmpl`、`feedback-report.md.tmpl`、`feedback-kb-rules.md`
- `flow/docs/schema.md` §11 feedback 协议
- Claude：`.claude/commands/flow/feedback.md`、`.claude/commands/flow/kb.md`、`.claude/skills/flow-feedback/`

### Changed

- **Feedback Trace 工具选择**：Java 服务 / 模块优先使用 IDEA MCP；MCP 不可用时暂停并提示打开对应工程或明确授权 GitNexus，禁止静默回退。非 Java 保留原策略。规则迁至共享 `feedback-trace-rules.md`，Codex / Claude 同步引用，并校验模板存在性。
- **`flow-codex-kb`** / **`flow-kb`** — 双入口（change / feedback）；`references/feedback-kb-rules.md`
- `AGENTS.md` · `docs/claude-code.md` · `流程文档.md` · `codex/PLAN.md` — 反馈闭环文档

- **集成测试 Flow 工作流**（Codex）：业务 verify 全量 PASS 后
  - `flow-codex-test-design` — manifest / test-plan / fixtures 设计（system-test 服务）
  - `flow-codex-test-assign` — 派发 `st-api-<change>`（不动 `flow-codex-assign`）
  - `flow-codex-test-receive` · `test-apply` · `test-report` — 测试代码子 agent 链
  - `flow-codex-test` 重写 — 门禁 + 委托 system-test
- **`flow-codex-system-test`** — 迁入 skills 仓库；system-test runner 执行与 evidence
- `flow/templates/codex/test-child-agent-prompt.md`、`integration-test-result.md.tmpl`
- `task-md-maintenance.md` §2.7 st-api 格式与集成测试完成检查清单
- `flow-codex-review` test 模式（对照 test-plan + manifest）

### Changed

- `flow-codex-archive`：前置增加 `集成测试.md` PASS 或用户跳过
- `verify-checklist.md` §A.3：可选 st-api 行型检查
- `AGENTS.md` · `README.md` · `codex/PLAN.md` · `checkpoints.md`：集成测试生命周期文档
- `integration-test.md.tmpl`：标记废弃，改由 test-design + result 模板
- **开发文档 §4 规则收紧**（修复 report 回写踩坑）：`dev-doc-maintenance.md`、`dev-doc-update-rules.md`、`开发文档模板.md.tmpl`、`flow-codex-report`/`flow-codex-design`、Claude `/flow:report`/`/flow:design` + `flow-report`/`flow-design` skill、`verify-checklist.md`、`schema.md` §10
  - §4.1：服务名称 = 可部署/运行单元，多模块仓拆行，禁止用仓库名冒充服务
  - §4.2：DDL/SQL 直接写在本节（自包含），禁止「详见发版记录 / openspec / 本地路径」
  - §4.3：新增必须章节，只写业务验收语义；禁止测试类名、本机地址、commit/spec
  - 全文禁止本地路径依赖、类名堆砌、Flow 内部术语写入正文
- **Spec 粒度铁律**：`platform.md`、`flow-codex-design`、`task-md-maintenance.md`、`overview-design.md.tmpl`、`dev-doc-maintenance.md` — 根 task 每个 c = 1 repo = 1 OpenSpec change，禁止多仓 bundle；design 强制 Spec | 服务 matrix 与 task-md §2.2 格式
- **verify 分层**：`verify-checklist.md` 拆为 §A 产物格式（结构/格式，design 后可跑）与 §B 发布就绪（test/archive 全量）；Spec 粒度归入 §A；`flow-codex-verify` 说明双模式调用

### Added

- `README.md`：项目框架、双平台架构、目录说明、安装与文档索引
- `AGENTS.md`：Cursor/Codex Agent 入口（重写，替代过时版本）
- `CLAUDE.md`：Claude Code Agent 薄入口（重写，指向 README）
- `docs/claude-code.md`：Claude Code 完整 Agent 指令
- `MAINTENANCE.md`：双平台维护规范、文档边界、校验流程
- `CHANGELOG.md`：本文件
- `flow/templates/dev-doc-maintenance.md`：开发文档受众、必须/禁止项、阶段职责
- `flow/templates/dev-doc-update-rules.md`：report 阶段开发文档增量回写规则
- `flow/templates/verify-checklist.md`：发布就绪检查（verify/archive）
- `flow/docs/schema.md` §10：`开发文档.md` 字段规范

### Changed

- 文档职责拆分：README（人读框架）/ AGENTS（Codex Agent）/ CLAUDE（薄路由）/ MAINTENANCE（维护者）
- **方案 A**：`CLAUDE.md` 收成薄路由；Claude Code 完整指令迁至 `docs/claude-code.md`
- **开发文档规范**：重写 `开发文档模板.md.tmpl`（§3.2.1–3.2.4 结构；接口表迁至 §3.2.4）
- `flow-codex-design` / `flow:design`：design 阶段只写开发文档骨架，禁止照搬概要设计
- `flow-codex-report` / `flow:report`：report 回写 §3.2.2–3.2.4、§4.2；Apifox 同步读 §3.2.4
- `flow-codex-verify`：充实为发布就绪 + 产物规范检查（非跨服务契约）
- `flow-codex-archive` / `flow:archive`：归档前 verify-checklist 无 ERROR
- 澄清读者分工：`MAINTENANCE.md` 仅 skills 仓库维护；`flow/templates/dev-doc-*.md` 供业务 Flow Agent

### Removed

- 删除 AGENTS.md 中错误的 `.Codex/commands/flow` 路径描述及对不存在 `flow:feedback` 的引用

### Notes

- **破坏性**：新需求开发文档接口表在 **§3.2.4**（旧模板为 §3.2.2）；存量 change 不自动迁移

---

## [0.2.0] - 2026-06（估算）

### Added

- `codex/` 适配层：`flow-codex-*` skills、`install.ps1`、`validate.ps1`
- `codex/PLAN.md`：Codex 生命周期（根调度 review、串行 report 租约）
- 共享模板安装：`flow/templates/` → `flow-codex-core/assets/templates/` + `codex/` 覆盖

### Notes

- Claude Code 原版保留在 `.claude/` + `install.sh`
- 双平台共用 `.flow/` 协议与 OpenSpec

## Codex 灵活交付（Unreleased）

- 原范围修复重开 spec，允许后续 Git 提交；交付责任集中到 core/delivery，新增只读 flow-codex-check 与 Git 文件范围盘点。
- 根文档收尾及本地提交明确归根或直接实施者；新增项目入口模板，安装不自动迁移业务文件。
- 执行已有测试优先复用项目路径；feedback/apply 保持原行为，本版不适配 Claude。

验证（2026-09-11）：仅含本轮暂存改动的导出副本通过 `codex/validate.ps1`、`test-delivery-scope.py` 和临时安装；apply/feedback 文件与修改前逐文件一致。10 个冻结案例仅为回放输入与期望，GPT-6 / GPT-5.6 Sol 实际模型回放均为 UNVERIFIED，不能据此声明模型兼容。未覆盖全局技能安装及其他业务项目迁移。
