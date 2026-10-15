# 归档收尾：提交、知识、推送与工作区回收

仅在 archive 或接手未完成归档时读取。沿用现有发布、测试和 SQL 门禁；默认当前对话串行处理，不新增生命周期状态、交接文件或 hook。

## 本地准备与一次确认

1. 从 task、config、基线和绑定核对实际根、业务、测试及 KB 工作区。先 fetch 最新业务 `origin/main`，用下述 `check-merge` 核验已交付业务提交，明确能否归档。核验对象是实施交付提交，不是随后新增的归档提交。squash/rebase 须另核对可信的交付映射，祖先关系未证明不能冒充通过；证据不足先停止目录归档。
2. 按 root-artifacts.md 维护根文档，归档匹配的业务/测试 OpenSpec changes 及主 specs，修订引用并逐仓本地提交。恢复执行先核对实际路径、状态和提交，不重复移动、不空提交。
3. KB 启用且要求归档审查时，调用 flow-codex-kb 形成具体 diff；已有内容写入授权可写入并提交，否则先准备 diff。无可复用新知识或 KB 未启用则记录理由。候选不能仅凭“待处理”当成完成。
4. 预检候选 worktree：身份和独占性、干净状态、controller/runner 及进程/租约是否结束、提交保留位置、正式材料和证据能否从回收范围外恢复。根无远端或已约定仅本地保存时，安排本地主工作区等长期位置，不索要远端地址。业务与 KB 按原仓保存，不复制整个仓库充作归档材料。

本地准备后在对话中展示一份收尾清单，**统一二次确认一次**，不为确认新增需求内 JSON/Markdown：

- 最新 main 合并证据、根与子 spec 已完成的文档维护及本地提交。
- KB 具体变更（已写入/待写入）或无需处理的依据，目标文件和提交。
- 逐仓 push 的 remote、目标分支及待推送提交范围。复用已核实的配置/上游，KB 可为 dev；没有目标时将建议放在本次确认中。根仅本地保存列为不适用。KB 已有其它待推送提交也须展示，不能默默夹带；已有“KB 全部 push”授权可复用。
- 待回收 worktree 的实际路径、保留引用及正式材料位置，以及因共享、活动资源等保留的工作区和原因。根、业务、测试、KB 均纳入盘点。

让用户确认执行、调整清单或暂缓推送/回收。“归档”请求授权上述本地准备，不等同于批准尚未展示的收尾清单。已明确批准当前具体清单就继续，不按命令重复询问；KB 内容、推送目标或删除范围实质变化再确认变化项，相同获批内容产生新提交号不重复确认。未获批准时保留可恢复的本地归档，明确“产物已归档，收尾待确认”，不 push、不回收，不宣称整体完成。

## 获批后的闭环

1. 应用获批 KB diff 并提交；根记录真实知识沉淀结果，补齐最终文档提交。独立 KB/feedback 的权限不因本规则扩大。
2. 推送获批的业务/测试归档及 KB 提交到指定目标，再用 `check-push` 核验实际远端包含最终提交。禁止 force、静默更换目标或以缓存 origin 引用冒充成功。失败逐仓报告，保留真实进度，先不回收工作区。
3. 先在根需求工作区回填 KB/push 结果，修复指向待删除路径的引用并提交；再将根归档、必要索引和证据集成到确认清单中的长期位置。源与保留目录中的正式材料应一致，不分别修订两份权威内容；仅本地根不 push。按已审查范围使用现有 Git 集成能力，不能整合无关需求、覆盖未知改动或自动 stash。长期位置必须在回收范围外，主工作区按集成角色核对，不强行切到需求 feature 分支。更新同需求绑定到长期 change.json；服务归档留在原仓提交与获批远端，不留唯一权威副本在待回收目录。
4. 最终记录写入并提交后，用 `flow-artifacts.py --stage archive --require-clean` 逐个检查实际根、业务、测试和 KB 工作区（`--workspace-repo` 可重复）。脚本不会发现漏仓；另外核对身份、分支及 audit。保留的共享主工作区有其他任务改动时报告边界，不能混提或删除来凑干净；受影响需求工作区未通过不能宣称整体完成。
5. 回收根工作区时运行 `flow-artifacts.py --change-dir <待回收根内的已归档需求目录> --stage cleanup --retained-at <长期需求目录>`，其 `--workspace-repo` 只传本次待回收工作区；长期保留工作区在上一项单独验收。对每个待回收 Git worktree 执行 `check-cleanup`，并完成资源、证据、独占性人工判断。全部必要推送/保留验证通过后才执行回收：应用受管工作区使用应用 archive_worktree；普通工作区使用非强制 `git worktree remove`。不删除主工作区、共享工作区、其他任务或分支，不用 force/手工递归删除绕过失败。回读原生 worktree 列表/应用附件确认结果。
6. 只读核对长期材料可读、提交可恢复、KB 处理、远端包含关系及回收结果，全部通过后同步关联对话标题与分区并报告整体归档完成。根 task 的 archived 只表示产物状态；有必要收尾未完成则明确列出，不把整体归档说成完成。最终根记录提交后只读验收，不为记录该提交自己的 SHA 循环写文件。

## 只读 Git 检查工具

core `assets/scripts/flow-archive.py`（Python 3.11+）：

```text
python SCRIPT check-merge --repo BUSINESS --commit DELIVERY_SHA [--commit DELIVERY_SHA]
python SCRIPT check-push --repo REPO --remote origin --branch APPROVED_BRANCH --commit FINAL_SHA
python SCRIPT check-cleanup --repo WORKTREE --retained-ref refs/heads/main
```

`check-merge` 默认 origin/main；`check-push` 必须指定目标分支。二者实时 ls-remote 读远端，仅在本地已有该远端对象时核验包含关系，缺对象先由调用方 fetch 后复核。`check-cleanup` 拒绝主工作区、锁、未提交/未跟踪文件及 HEAD 未被其它保留分支包含；`--retained-ref` 可重复，不能仅用待回收工作区自己的分支证明长期保留。远端保留引用仍需前面的实时远端验证。

输出 JSON；PASS=0、FAIL=1、UNVERIFIED=2。每个 Git 调用限时 30 秒，失败不无限重试。脚本不 fetch/push/commit/删除，不发现关联仓库，不证明业务映射、运行资源、材料引用或清单授权；这些由上述流程核对。
