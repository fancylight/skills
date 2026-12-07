param([Parameter(Mandatory)][string]$SkillsRoot)

$ErrorActionPreference = 'Stop'
$core = 'flow-codex-core/references'
$templates = 'flow-codex-core/assets/templates'

function Edit-SkillText([string]$RelativePath, [System.Collections.IDictionary]$Replacements) {
    $path = Join-Path $SkillsRoot $RelativePath
    $content = [IO.File]::ReadAllText($path).Replace("`r`n", "`n")
    foreach ($source in $Replacements.Keys) {
        $sourceText = $source.Replace("`r`n", "`n")
        $index = $content.IndexOf($sourceText, [StringComparison]::Ordinal)
        if ($index -lt 0 -or $content.IndexOf($sourceText, $index + $sourceText.Length, [StringComparison]::Ordinal) -ge 0) {
            throw "AGY adaptation requires one matching passage in $RelativePath`: $sourceText"
        }
        $content = $content.Replace($sourceText, $Replacements[$source].Replace("`r`n", "`n"))
    }
    [IO.File]::WriteAllText($path, $content)
}

Edit-SkillText "$core/platform.md" ([ordered]@{
    '# Codex 平台规则' = '# Antigravity App 平台规则'
    '维护关联并同步 Codex 对话标题与分区。只读入口不修改侧栏；辅助工具不可用不阻断 Flow 生命周期，标题和分区不能代替业务状态。' = '维护 AGY 对话关联。只读入口仅查询。辅助工具不可用时按对话关联和归档核验规则报告，继续独立的 Flow 工作。'
    'Edge 扩展控制优先，CDP 仅明确指定或具体能力缺失时备用。' = '浏览器能力按 flow-codex-sites 的 App 规则选择。'
    '所有 Codex 模板均位于已安装的同级 skill 下：' = '从本插件的同级技能定位模板：'
    "不要使用 Claude 命令目录、Codex 用户主目录`n命令目录或硬编码的用户 profile 路径。" = '只使用插件内相对路径，不从其他宿主的安装目录查找技能或资源。'
    '流程需要另一个 skill 时，将该 skill 附带给子 agent，或要求 agent 读取已安装的 `SKILL.md`。' = '按技能名定位本插件的同级目录，读取相应 `SKILL.md` 后继续。默认当前对话串行；只有用户和项目规则授权、且 App 实际提供相应能力时才委派。'
    '不要使用 Claude 专属内联调用语法。' = '在多仓布局中进入服务前，显式读取编排根和目标服务仓的 `AGENTS.md`，再核对活动工作区、分支与授权。'
    '工作包含多个步骤时使用任务计划，不要依赖 Claude 专属任务列表工具。' = '工作包含多个步骤时使用当前宿主可用的任务计划。执行前确认可用的 Git、Python 3.11+、OpenSpec 和所需 PowerShell。按现有 runner 的实际要求选择运行环境。'
})

$gitPath = Join-Path $SkillsRoot "$core/git-conventions.md"
$gitRules = [IO.File]::ReadAllText($gitPath).Replace("`r`n", "`n")
$codexHookSection = [regex]::Match($gitRules, '(?ms)^## Codex hook 边界\n\n.*?(?=^归档移动身份后)')
if (-not $codexHookSection.Success) { throw 'AGY adaptation could not locate the Codex hook section.' }
Edit-SkillText "$core/git-conventions.md" ([ordered]@{
    $codexHookSection.Value = @'
## AGY App 的 Git 执行入口

在 AGY App 显式调用插件内 `assets/scripts/flow-git.py`。按本文件使用 `init`、`bind`、`prepare-worktree`、`check-branch` 等适用入口准备受管工作区。新写 Agent 提交通过 `check-commit`、`commit` 校验暂存范围和中文消息，交付时使用 `audit`。已明确的发布集成、Git 恢复与保留原消息的操作仍按上文边界使用原生 Git。安装包只提供对话元数据 Hook，Git 规则由 Agent 显式执行。

'@ + "`n"
    '不要求用户手动切分支来绕过 hook。' = '分支操作失败时按错误提示核对绑定和工作区。'
    'Hook 不再用旧 feature 绑定阻止 release 推送，也不代替推送授权。' = '发布集成按实际来源和目标引用核对，继续遵守推送授权。'
})

Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'conversation-links.md') -Destination (Join-Path $SkillsRoot "$core/conversation-links.md") -WhatIf:$false

Edit-SkillText 'flow-codex-sites/SKILL.md' ([ordered]@{
    '在 Edge 中复用' = '在 Antigravity App 中复用'
    '旧 CDP 步骤不能覆盖本技能的工具优先级' = '按当前 App 可用能力核对旧操作步骤'
    '默认使用当前可用的 Edge 扩展控制工具，先读工具文档。用户明确指定 CDP，或 Edge 无法完成具体操作时才使用备用，记录具体缺口。不要默认启动调试端口，不假定工具支持任意 fetch、页面内部变量或网络抓取。' = '优先使用 AGY App 当前可用的浏览器能力，先核对目标页面、登录态和工具权限。仅在用户已授权且 App 能使用的情况下启用适用的 Chrome 或 CDP 备用方式。没有可用能力时报告未实测，继续独立工作。'
})
Edit-SkillText 'flow-codex-sites/references/maintenance.md' ([ordered]@{
    'Edge 操作实际走通后' = '在当前 App 浏览器实际走通后'
})
Edit-SkillText 'flow-codex-feedback/SKILL.md' ([ordered]@{
    '浏览器操作优先使用当前环境提供的 **Edge 控制工具**；CDP 仅在用户明确指定，或 Edge 控制不可用 / 无法完成所需操作时作为备用，具体选择规则见 `references/cdp.md`。' = '浏览器操作按 flow-codex-sites 的 App 能力规则执行，具体调查入口见 `references/cdp.md`。'
})
Edit-SkillText 'flow-codex-feedback/references/cdp.md' ([ordered]@{
    'CDP 步骤不覆盖 Edge 优先规则' = '在实际 App 浏览器能力下核对旧 CDP 步骤'
})
Edit-SkillText "$templates/cdp-playbook.md.tmpl" ([ordered]@{
    '优先使用当前环境的 Edge 控制工具，按工具说明确认可访问的标签页。' = '优先使用当前 App 提供的浏览器能力，按工具说明确认可访问的页面和登录态。'
    '仅在用户明确指定或 Edge 控制不可用 / 无法完成操作时填写所需准备，并记录原因。' = '仅在当前 App 具备能力且获得相应授权时使用，并记录所需准备和原因。'
    '写明 Edge 控制下的业务步骤' = '写明已验证的浏览器业务步骤'
})

Edit-SkillText 'flow-codex-init/SKILL.md' ([ordered]@{
    '使用 Codex config 模板' = '使用插件内 config 模板'
    '在已有 AGENTS.md 中幂等合并 assets/templates/flow-delivery-entry.md.tmpl 的 Codex 交付约定；不覆盖用户规则。' = '用 assets/templates/flow-delivery-entry.md.tmpl 补充缺失的 AGENTS.md 交付块。已有交付块和用户规则原样保留。'
    '在已有 AGENTS.md 中幂等合并同一交付约定；反馈调查不进入该约定。' = '补充缺失的 AGENTS.md 交付块，保留已有规则。反馈调查沿独立流程。'
})
Edit-SkillText "$templates/flow-delivery-entry.md.tmpl" ([ordered]@{
    '## Codex Flow 需求交付' = '## Flow 需求交付'
    '用户手动 Git 提交不受新增 Codex 检查限制。' = '用户仍按项目约定使用 Git。'
})
Edit-SkillText "$templates/onboarding.md.tmpl" ([ordered]@{
    '# Codex Flow 子 Agent 启动指南' = '# Flow 启动指南'
    @'
根 agent 通过 Codex 多 agent 工具派发执行 agent。执行 agent 不启动嵌套审核 agent：它在编码后
返回 `REVIEW_REQUEST`，由根 agent 启动同级只读审核 agent，再恢复原执行 agent。

多个服务可并行；同一仓库默认串行。根目录 `task.md` 更新必须通过报告租约串行执行。
'@ = '默认由当前对话串行承担根与执行职责，进入服务仓前先读取编排根及目标仓的 AGENTS.md。已授权且 App 支持委派时，才按 checkpoints 使用审核中继和报告租约。根目录 task.md 始终串行更新。'
    '根 agent 负责编排，不读取服务业务代码，不代替执行 agent 编码。' = '仅采用委派模式时，根 agent 负责调度，执行 agent 负责服务实现。'
    '## 三、执行 Agent 固定流程' = '## 三、委派模式的执行流程'
})
Edit-SkillText "$templates/工作流程.md.tmpl" ([ordered]@{
    '# {{service_name}} Codex Flow 工作流程' = '# {{service_name}} Flow 工作流程'
})

Edit-SkillText 'flow-codex-assign/SKILL.md' ([ordered]@{
    '对话标题与分区同步在状态回读后按 platform.md 执行，侧栏失败不回滚 Flow 状态。' = '状态回读后的关联处理按 platform.md 执行。'
})
Edit-SkillText 'flow-codex-apply/SKILL.md' ([ordered]@{
    'Git写操作按 [git-conventions.md]' = "进入服务仓前按 [platform.md](../flow-codex-core/references/platform.md) 读取编排根与服务仓的 AGENTS.md。`n`nGit写操作按 [git-conventions.md]"
})
Edit-SkillText 'flow-codex-design/references/root-design.md' ([ordered]@{
    '同步关联对话标题与分区' = '处理 AGY 对话关联'
})
Edit-SkillText 'flow-codex-archive/SKILL.md' ([ordered]@{
    '侧栏同步规则' = '对话关联规则'
    '全部必要项通过才同步已完成及报告整体完成；侧栏失败分别报告，不撤销已验证的业务归档。' = '全部必要项通过才报告整体完成。对话关联结果按平台规则单独记录。'
})
Edit-SkillText "$core/archive-closeout.md" ([ordered]@{
    '应用受管工作区使用应用 archive_worktree；普通工作区使用非强制 `git worktree remove`。' = '应用受管工作区按 AGY App 的可用能力处理，无法核对或回收时保留并报告。普通工作区使用非强制 `git worktree remove`。'
    '成功后只读回读看板 archived、路径及正文，再同步已完成。' = '成功后只读回读看板 archived、路径及正文。'
})
Edit-SkillText "$core/archive-board.md" ([ordered]@{
    '获批收尾结束后、侧栏同步和整体完成报告前' = '获批收尾结束后、整体完成报告前'
})
Edit-SkillText "$core/root-artifacts.md" ([ordered]@{
    'Flow 状态、侧栏标题与分区、聊天归档和工作区回收分别报告' = '分别报告 Flow 状态、对话关联与工作区回收'
})
Edit-SkillText "$core/lifecycle-stages.md" ([ordered]@{
    @'
| 根状态 | 阶段 / 标题标记 | Codex 分区 |
|---|---|---|
| planning | 设计中 | 需求开发(设计中) |
| in_progress | 开发中 | 需求开发(开发中) |
| completed | 待发版 | 需求开发(待发版) |
| archived | 已完成 | 需求开发(已完成) |
'@ = @'
| 根状态 | 阶段 |
|---|---|
| planning | 设计中 |
| in_progress | 开发中 |
| completed | 待发版 |
| archived | 已完成 |
'@
    '冲突则暂缓侧栏同步并报告' = '契约冲突则暂缓关联写入并报告'
})

# References in generated project templates remain usable from either host.
foreach ($template in Get-ChildItem -LiteralPath (Join-Path $SkillsRoot $templates) -File -Filter '*.tmpl') {
    $content = [IO.File]::ReadAllText($template.FullName)
    if ($content.Contains('$flow-codex-')) {
        [IO.File]::WriteAllText($template.FullName, $content.Replace('$flow-codex-', 'flow-codex-'))
    }
}
