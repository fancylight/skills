# 静态条件与真实环境就绪

静态预检通过表示版本、配置引用、启动契约、构件和探针符合本次锁定输入。报告必须写 `scope: static-prerequisites`、`runtimeReadiness: NOT_CHECKED`，不得据此宣布数据库结构或业务链路可运行。controller 保留现有状态：静态条件通过后登记运行；runner 在配置中心就绪后核验真实存储，所有必需项通过才允许夹具写入、桩注册、SUT 启动和业务投递。

## 声明和实现

v2 manifest 的 `fixtureSchema` 为数组；不使用存储时显式声明 `[]`。每项包含唯一 `id`、`engine`（mysql/postgresql/mongodb）、`database`、`table`、`dataSource.application/propertyPrefix`、`source.sut/paths` 和 `fixtureSource`。application 必须对应配置 target；source 指向锁定 SUT 仓库中的迁移、实体或 mapper，fixtureSource 指向测试仓实际夹具代码，不能只引用未使用的 seed 文件。关系库必须声明全部使用列及必要 `uniqueConstraints`；PostgreSQL 还必须显式声明 schema。MongoDB 用 `collectionPolicy: existing|create-on-write` 与必要唯一索引表达契约，不把文档字段视作预先存在的列。

实施自查沿实际夹具、依赖查询、清理 SQL 和 Mongo 查询核对声明，不能只检查字段齐全。声明进入 resolved execution contract，与 resolver、静态 verifier、runtime 共同参与指纹；新增检查项必须重新 resolve 和审核。

复用 `runner.check` 检查真实解释器、依赖导入和参数入口；该命令不得连接数据库、创建业务输入或登记夹具。facade 在项目中间件准备前执行，runtime 入口也保留检查。`runner.prepare` 在配置中心就绪后先执行只读结构检查，可复用框架 `scripts/schema-readiness.py`，项目 connector 根据 resolved 的 application/profile 和 propertyPrefix 连接实际数据源，核对真实 database。不得执行 DDL、创建索引、打印或保存凭据。MySQL/PG 汇总全部缺表、列及必要约束，Mongo 按已声明集合策略检查索引。

prepare 必须在 `FLOW_TEST_EVIDENCE_DIR/preparation-report.json` 写结构化证据：`schemaVersion: 1`、`mode: runtime-readiness`、`result`、`configurationFingerprint`、`executionContractHash`、`runId`、`scenarioIds`、`checks`。每项 ID 为 `schema-<fixtureSchema.id>`，包含 `stage/readOnly/result/category/detail`。成功分类 NONE，连接/配置失败 CONFIG_INFRA，结构缺失 DATA_SCHEMA_CONTRACT，检查器错误 TEST_HARNESS。必需项由锁定契约推导，任何缺项、重复、失败或错绑均拒绝；退出码 0 和顶层 PASS 不能覆盖。只读检查全部通过后才可写入夹具和注册桩；失败清理不得首次初始化业务客户端或写数据。controller finish 再核对运行时证据。

Python 业务断言通过既有 `FLOW_TEST_METRIC` 行传递 `kind: assertion`、scenarioId、at；Java 子进程桥接必须保留这些行。只记录已执行的业务断言，prepare、连接、夹具断言不计入业务通过。未执行保持 NOT_EXECUTED，不伪造失败测试数。

## 认证和存量接入

旧 14 项认证继续证明其原入口。受控入口另要求 `orchestrated-readiness-v1`：在目标分支实际文件的临时副本上执行旧 self-test，再执行 `self-test/invoke-controlled-self-test.ps1 -HarnessRoot COPY -ControlPlaneRoot <core>/assets/scripts -CertificationPath LEGACY_CERT`，最后用 certifier 的 `-ControlledReport` 合并认证。保留实际 facade→controller→runner→finish 原始证据、调用链文件哈希和运行时版本；调用方核对能力与当前文件，缺能力或漂移在环境准备前返回 HARNESS_UPGRADE_REQUIRED。

隔离认证只在临时目录的独立 Git 仓与保留的认证 change 中运行，使用本地假服务；不能把认证夹具的授权、环境变量或标记用于业务运行。其 PASS 只证明框架协议，不是业务验收。

进行中需求保留当前分支和 worktree。先确认无 active run、待清理资源及未确认源码改动，再 cherry-pick 独立通用框架修复提交，按修改意图解决冲突并保留已有定制。需求 manifest/connector/证据适配单独提交；canonical 范围与 baseline 不因此缩小。认证必须重跑目标分支实际文件，记录框架来源提交、目标测试提交与文件指纹，不复制其他分支的 PASS。

接着通过原 controller `revise → review-design → resume` 接纳新 test/harness/configuration 绑定；目录未变不 rebind，不重建 state。旧认证、环境检查与受影响通过结果失效，历史证据保留；重复接入先核对来源提交与绑定，避免重复改动。预算已过期仍可在明确的新开发授权下接纳版本，但不补预算、不启动业务运行。真实集成执行必须有适用的运行授权。

其他需求恢复时按需接入；status 只读，runner 不自动更新代码或切换分支。安装与项目接入分别验证，安装沿用临时构建、校验和备份回滚；有活动运行时不替换该运行使用的脚本、不终止其他需求。默认 30 分钟、最后 120 秒清理预留不变；意外框架修补超过约 5 分钟应停止准备并报告具体缺口，不新增全局计时门禁。
