# 框架接入与实跑

从框架检出根执行下列 PowerShell 示例。现有框架需要 Windows、Edge 和 Python 3.11+。优先复用项目虚拟环境。首次安装按框架 README 创建 `.venv`，用 `uv pip install --python .venv/Scripts/python.exe -e .` 安装该检出。

```powershell
$py = '.\.venv\Scripts\python.exe'
& $py -X utf8 -m labor_regression suites
& $py -X utf8 -m labor_regression business sddj --help
& $py -X utf8 -m labor_regression business sddj list
```

## 接入新业务

`labor_regression/cli.py` 枚举 `suites/` 的 Python 包，并把剩余参数交给其 `entry.main(argv)`。新增 `suites/<业务英文名>/__init__.py` 和 `entry.py`，返回可区分成功、失败和阻塞的退出码。省略 `business <业务名>` 会分派到兼容入口 sddj。各套件的子命令以其 `--help` 为准。

- 参照 `suites/sddj/catalog.py` 将用例 ID、版本、步骤、角色和操作绑定到本业务实现。通过 `core/operations.py` 登记固定操作、输入、业务结果投影和读写副作用；看似查询但会初始化配置的操作按写处理。
- 用 `core/runner.py` 的 `Case`、`CaseStep`、`run_case` 表达角色、断言和清理。异步索引设置有限回读窗口，只重试查询。用 `core/suite.py` 的 `run_suite` 串行编排前置依赖，按同一项目和实体关联上一条的真实回执。
- 测试环境按实际项目加 `core/project_lock.py` 的项目锁，覆盖准备、执行、恢复及回读。参照 sddj 的 `bootstrap.py`、`lifecycle.py` 与 `core/resources.py` 用授权接口准备和释放样本。首次业务或同时比较多个状态时使用独立样本；允许复用时先查真实起始状态。写前保存原值，失败路径也恢复并回读。恢复失败即停止本轮同项目后续写入，记录待处理对象。
- 用离线测试覆盖成功回读、业务拒绝、范围不符、生产写阻断及失败恢复。用 `suites` 验证新包发现，再由 `business <业务名> --help` 核对入口。

## 身份与通道

PC 操作复用 `core/edge.py` 的专用 Edge 会话，由框架在受信源内使用 geipToken 和绑定上下文发起请求。按环境和角色使用 profile 别名。首次用套件的 `login` 绑定；已有专用登录态可用 `login --reuse`。业务角色需组织身份时加 `--bind-organization`，并核对目标项目。租户、分公司用 `core/scope.py` 根据可选组织树选择 `scope-tenant` 或 `scope-branch` 并重新验证身份、组织路径及与项目的关系。业务项目 ID 与组织 ID 分别核对。

sddj 中工人端身份与 PC 下游登记是两种测试范围。前者经受管工人会话验证本人绑定，后者仅证明授权的下游登记行为。教育通道按框架支持的项目授权签名调用，快捷鉴权限测试环境。按需求选择通道并在报告注明覆盖面，不导出登录态、密钥或完整请求头。

## 选择实际命令

以下是 sddj 已实现的入口。资料清单与会话别名由目标项目提供。先检查范围，执行写入时同时需要授权的隔离测试项目和写开关。

```powershell
$fixtures = Join-Path $env:LOCALAPPDATA 'LaborApiRegression/test/sddj-inputs/sddj-managed-resources.json'
& $py -X utf8 -m labor_regression business sddj sddj-suite --fixtures $fixtures --plan-only
# 已授权该测试项目的整套读写回归时执行
& $py -X utf8 -m labor_regression business sddj sddj-suite --fixtures $fixtures --allow-test-writes
```

单用例用 `business sddj run --env test --case <ID>`，按用例补 `--actor ROLE=[CHANNEL:]PROFILE`、`--fixture <文件>`，测试写操作显式加写开关。有特定范围的套件可用 `business sddj suite --env test --plan <计划文件>`。`--plan-only` 只检查本机资料，不能作为实跑结果。

正式环境在发版后、上线前使用已绑定的生产 profile。例如 `business sddj probe --env prod --profile <生产只读别名>` 只核对组件授权；如需验收组件应有的开关状态，应使用带明确预期的只读用例。执行前确认所用操作声明 `prod_allowed=True` 且实际无写副作用。生产不启用写开关，不运行测试套件的造数、清理或测试专用通道。
