# Apifox 接口契约维护

仅在本需求新增/修改接口时读取。design 在方案确定后同步接口文档，report 按实际实现收敛；用户明确先编码后补文档时沿 root-artifacts.md 记录延期。同步修改属于已授权接口设计工作，不重复请求同一授权；不向无关项目写入。

## 定位、写入和回读

从已登记项目/分支/目录读取 getStructureInfo(entityType=endpoint)，再 readEntityDetails 获取完整定义。新增先核对 method/path 冲突，createHttpEndpoint；修改沿用原接口 ID，updateHttpEndpoint。需要保留原始示例等转换遗漏项时使用 getHttpEndpoint 原始定义核对。不得仅靠关键词列表推断接口。MCP 不可用、写入或回读失败时普通实施保持阻断，明确失败项；授权延期时登记待补而非成功。

只改变本次字段和说明，保留未受影响的参数、约束、响应码、示例、operationId、公共 schema 和目录归属。JSON requestBody 使用 jsonSchema（type=application/json、parameters=[]、properties 中写字段）。不为局部变化重导入整个项目；局部 import 必须含原有必要定义并回读，防止示例被清空。同步后逐接口核对说明、字段/缺省/边界及示例，回写开发文档实际链接 https://app.apifox.com/link/project/{projectId}/apis/api-{entityId}。

工作中的完整快照和候选 payload 属于临时材料；同步回执属于正式证据，记录需求号、接口 ID/method/path、设计状态、实际回读结果及必要摘要/hash，不保存凭据。位置、存量兼容和引用修订按 [root-artifacts.md](root-artifacts.md)，不按每轮创建平行回执。

## 说明格式与更新

按需求号识别变更块。同一需求直接修订原块并更新日期；新需求修改旧接口，在顶部新增该需求块，保留其他需求记录和既有说明。原始内容没有“既有接口说明”标题时可包入一次，不能反复嵌套或替旧需求改写历史。新增接口不需要空的既有说明。

多次修订需机械合并说明时，可用 assets/scripts/apifox-description.py --input <.runtime中的输入JSON> --output <新候选JSON>。输入为 original 原定义与 change（requirementId/date/summary/compatibility，rows为item/before/after，可选status）；只生成本地候选，除description外原字段原样保留。该工具不替代接口schema设计、MCP同步或回读，不覆盖已有快照。

```markdown
## GLW-XXXXX 本次变更（YYYY-MM-DD，设计中、尚未实施/部署）

本次变化的业务目的。

| 项目 | 原行为 | 本次调整 |
|---|---|---|
| 请求/响应字段 | ... | ... |
| 默认值与边界 | ... | ... |
| 业务行为 | ... | ... |

### 接入与兼容

调用顺序、字段用法、旧客户端与历史数据兼容；只展开本次相关内容。

## 既有接口说明

保留原说明。
```

字段目录和示例使用接口的结构化定义，说明表聚焦变化及调用方需要做的事。无变化的行不为凑格式填写。需求号用于稳定定位，日期不是新版本身份。实施/部署状态按实际证据更新，提交或受理成功不能冒充已部署/已执行。
