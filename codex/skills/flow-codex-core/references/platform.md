# Codex 平台规则

## Flow Board（可选）

change 创建、接手、实施和交付前读取 [lifecycle-stages.md](lifecycle-stages.md)，统一四阶段、测试环境验收/用户接收、重开与归档中断语义。旧对话写入前重读当前安装规则，不沿用旧 completed 映射；feedback 不受该契约影响。

在已授权写入流程中创建/接手需求或反馈，以及权威 Flow 状态写入并回读后，按 [conversation-links.md](conversation-links.md) 维护关联并同步 Codex 对话标题与分区。只读入口不修改侧栏；辅助工具不可用不阻断 Flow 生命周期，标题和分区不能代替业务状态。

change 归档还须按 [archive-board.md](archive-board.md) 主动核对看板需求来源、状态和文档，并在长期集成/回收后回读。辅助工具失败时分别说明实际归档结果和未完成的看板核验；本地验证不能冒充看板读取成功。

## 工作站点

任意 Flow 阶段需要浏览器工作时，相对于当前公开 skill 目录读取 `../flow-codex-sites/SKILL.md`，先检索用户主目录 `.flow/worksites/README.md` 和对应操作。Edge 扩展控制优先，CDP 仅明确指定或具体能力缺失时备用。调用站点技能不启动 feedback，不增加流程阶段；查询结果返回原任务，保持原授权与运行预算。

## 资源位置

所有 Codex 模板均位于已安装的同级 skill 下：

`../flow-codex-core/assets/templates/`

入口路径相对于当前 `flow-codex-*` skill 目录；参考文件中的链接和明确相对路径按该参考文件所在目录解析。简称 core 的资源从同级 flow-codex-core 定位。不要使用 Claude 命令目录、Codex 用户主目录
命令目录或硬编码的用户 profile 路径。

## 提示词和 Skill 调用

- 流程需要另一个 skill 时，将该 skill 附带给子 agent，或要求 agent 读取已安装的 `SKILL.md`。
- 不要使用 Claude 专属内联调用语法。
- 需要用户选择时，在对话中提出一个简短问题。
- 工作包含多个步骤时使用任务计划，不要依赖 Claude 专属任务列表工具。

## Spec 粒度（铁律）

根 `task.md` 里的每个 `c{n}` **不是**「逻辑能力名」下的多仓 bundle，而是 **单仓库 OpenSpec change** 的唯一标识。必须同时满足：

| 维度 | 规则 |
|------|------|
| Git 仓库 | 恰好 1 个 |
| OpenSpec | 恰好 1 个 change 目录（`<repo>/openspec/changes/<spec-id>/`） |
| 派发 | 1 executor 处理上述一个 change；一次实施理想 1 commit，原范围修复允许后续提交，不因提交数新增 spec |
| task 开发顺序 | 每行括号内 **恰好 1 个服务名** |

**禁止**：`c4（service-a + service-b）`、一个根 c 下多个仓库各 commit、概要设计里一行 spec 绑多个 repo。

**跨仓必须 c 递增拆分**——同一业务能力涉及 register + aggregator + worker 时，应是 c3 @ register、c4 @ aggregator、c5 @ worker，而不是 c4 = register + aggregator。

格式权威：`../flow-codex-core/assets/templates/task-md-maintenance.md` §2.2。概要设计须产出 Spec | 服务 | 职责矩阵，每行恰好一个服务。

## 仓库安全

- 编辑前读取期望分支。分支不匹配时停止，不要静默 checkout。
- 编辑前读取 `git status --short`。存在未知历史改动时停止，除非用户已确认基线或选择隔离 worktree。
- 同一 Git 仓库的写入串行；worktree 隔离不隐含并发授权。
- 不要并发更新根追踪文件。

## OpenSpec 就绪检查

实现前执行：

```powershell
openspec instructions apply --change <spec-id> --json
```

OpenSpec 报告 blocked 状态时停止。proposal、design、delta specs 和 tasks 齐备，并且 apply 指令
可用后，设计才算完成。


需求开发按 [git-conventions.md](git-conventions.md) 执行：根 change.json 为身份来源，修改前 check-branch，新写提交用公共脚本并使用中文描述。发布集成及 Git 恢复按同文档的任务授权规则使用原生 Git，不强套单需求绑定；不安装阻断人工提交的 Git hook。feedback 调查本身不绑定需求，转入 fix-now 写代码时按非 Flow 或明确关联需求绑定。
