[CmdletBinding(DefaultParameterSetName='Formal')]
param(
    [Parameter(Mandatory=$true,Position=0)] [ValidateSet('prepare','advance','resume','status','revise','review-design','rebind','timeline','env','run')] [string]$Command,
    [Parameter(ParameterSetName='Local',Position=1)] [ValidateSet('up','doctor','restart','down')] [string]$EnvironmentAction,
    [Parameter(ParameterSetName='Local',Position=2)] [string]$ServiceId,
    [Parameter(ParameterSetName='Formal',Position=1)] [string]$StatePath,
    [Parameter(ParameterSetName='Local')] [string]$SystemTestRepo,
    [Parameter(ParameterSetName='Local')] [string]$Change,
    [Parameter(ParameterSetName='Local')] [string]$OrchRoot,
    [Parameter(ParameterSetName='Local')] [string]$EnvFile,
    [Parameter(ParameterSetName='Local')] [string]$StructuredResultPath,
    [string[]]$ScenarioIds,
    [string]$ReviewPath,
    [string]$ResultReviewPath,
    [string]$RepairPath,
    [string]$ImportEvidencePath,
    [ValidateSet('enter','pause','resume','finish','summary')] [string]$TimelineAction='summary',
    [string]$Stage, [string]$Reason, [string]$EventId, [string]$Reference,
    [string]$Intervention, [string]$Outcome, [string]$CycleId, [string]$SessionId
)
$ErrorActionPreference='Stop'
if ($Command -in @('env','run')) {
    if (-not $SystemTestRepo -or -not $Change) { throw 'Local env and run require -SystemTestRepo and -Change.' }
    if ($Command -eq 'env' -and -not $EnvironmentAction) { throw 'Specify env up, doctor, restart <service>, or down.' }
    if (($EnvironmentAction -eq 'restart') -ne [bool]$ServiceId) { throw 'Specify a service ID only with env restart.' }
    if ($Command -eq 'run' -and $EnvironmentAction) { throw 'run does not take an environment action.' }
    if ($Command -eq 'env' -and $ScenarioIds) { throw 'Specify scenarios with run.' }
    $runner = Join-Path $SystemTestRepo 'scripts/system-test.ps1'
    if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) { throw "Test runner is missing: $runner" }
    $localParams = @{Change=$Change; Suite='api'; ExecutionMode='standalone'; ResidentEnvironment=$true}
    foreach ($option in @('OrchRoot','EnvFile','StructuredResultPath','ScenarioIds','ServiceId')) {
        if ($PSBoundParameters.ContainsKey($option)) { $localParams[$option] = $PSBoundParameters[$option] }
    }
    $runnerCommand = if ($Command -eq 'env') { $EnvironmentAction } else { 'run' }
    & $runner $runnerCommand @localParams
    exit $LASTEXITCODE
}
if (-not $StatePath) { throw "$Command requires -StatePath." }
. (Join-Path $PSScriptRoot 'flow-artifact-paths.ps1')
. (Join-Path $PSScriptRoot 'test-timeline.ps1')
if ($Command -eq 'timeline') {
    $observation=Invoke-TestTimeline -StatePath $StatePath -Action $TimelineAction -Stage $Stage -Reason $Reason -EventId $EventId -Reference $Reference -Intervention $Intervention -Outcome $Outcome -CycleId $CycleId -SessionId $SessionId
    $observation | ConvertTo-Json -Depth 12
    if($TimelineAction -ne 'summary' -and $observation){
        $presentationLock=$null
        try {
            $presentationLock=[IO.File]::Open((Get-FlowArtifactPath -StatePath $StatePath -Kind execution-lock -Ensure),'OpenOrCreate','ReadWrite','None')
            $directory=Split-Path -Parent ([IO.Path]::GetFullPath($StatePath))
            $summaryPath=Get-FlowArtifactPath -StatePath $StatePath -Kind summary-json
            if(Test-Path $summaryPath){
                $presentation=Get-Content $summaryPath -Raw | ConvertFrom-Json
                $presentation | Add-Member -NotePropertyName timeline -NotePropertyValue $observation -Force
                [IO.File]::WriteAllText($summaryPath,($presentation|ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
            }
            $markdownPath=Get-FlowArtifactPath -StatePath $StatePath -Kind summary-md
            if(Test-Path $markdownPath){
                $markdown=Get-Content $markdownPath -Raw -Encoding utf8
                $section=Get-TimelineMarkdown $observation
                $pattern='(?s)<!-- FLOW_TIMELINE:START -->.*?<!-- FLOW_TIMELINE:END -->'
                if($markdown -match $pattern){$markdown=[regex]::Replace($markdown,$pattern,[Text.RegularExpressions.MatchEvaluator]{param($match) $section})}
                else{$markdown+="`n$section"}
                [IO.File]::WriteAllText($markdownPath,$markdown,[Text.UTF8Encoding]::new($false))
            }
        }catch{Write-Warning "Timeline presentation not refreshed; testing may continue: $($_.Exception.Message)"}finally{if($presentationLock){$presentationLock.Dispose()}}
    }
    exit 0
}
$controller=Join-Path $PSScriptRoot 'flow-test-controller.ps1'
function Read-ExecutionJson([string]$Raw) {
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { return $Raw | ConvertFrom-Json -DateKind String }
    return $Raw | ConvertFrom-Json
}
function Write-ReviewInput([string]$Path,$Value) {
    if (-not $Path -or (Test-Path -LiteralPath $Path)) { return }
    [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path))
    [IO.File]::WriteAllText($Path,($Value|ConvertTo-Json -Depth 12),[Text.UTF8Encoding]::new($false))
}
function Invoke-Controller([string]$Action, [hashtable]$Extra=@{}) {
    $lines=@(& $controller execution -Action $Action -StatePath $StatePath @Extra)
    if ($LASTEXITCODE -ne 0 -or @($lines | Where-Object { "$_" -match '^\[FLOW_CONTROLLER\] ERROR' }).Count) { throw ($lines -join "`n") }
    return $lines
}
# Serialize the facade for the whole run. The lock is released by the OS on crash;
# the persisted activeRun prevents a second invocation from delivering input again.
$lockPath=Get-FlowArtifactPath -StatePath $StatePath -Kind execution-lock -Ensure:($Command -ne 'status')
$lock=$null
try {
    if ($Command -ne 'status') { $lock=[IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None') }
    switch ($Command) {
        'status' { $current=Read-ExecutionJson (Invoke-Controller 'status' | Out-String); $current | Add-Member -NotePropertyName timeline -NotePropertyValue (Invoke-TestTimeline -StatePath $StatePath) -Force; $current | ConvertTo-Json -Depth 18; break }
        'rebind' { Invoke-Controller 'rebind' @{ReportPath=$RepairPath}; break }
        'revise' { Invoke-Controller 'revise' @{ReportPath=$RepairPath}; break }
        'review-design' { Invoke-Controller 'review-design' @{ReportPath=$ReviewPath}; break }
        'prepare' { Invoke-Controller 'prepare' @{ScenarioIds=$ScenarioIds}; break }
        'resume' {
            if ($ImportEvidencePath) { Invoke-Controller 'import' @{EvidencePath=$ImportEvidencePath}; break }
            $state=Read-ExecutionJson (Get-Content -LiteralPath $StatePath -Raw -Encoding utf8)
            if ($state.activeRun) {
                if (Test-Path -LiteralPath $state.activeRun.evidence -PathType Leaf) { Invoke-Controller 'finish' @{ReportPath=[string]$state.activeRun.evidence}; break }
                if (-not $RepairPath) { throw "Active run $($state.activeRun.runId) has no final result. Inspect its owned resources and raw evidence; do not redeliver." }
            }
            Invoke-Controller 'resume' @{ReportPath=$RepairPath;ScenarioIds=$ScenarioIds}; break
        }
        'advance' {
            if ($ResultReviewPath) { Invoke-Controller 'result' @{ReportPath=$ResultReviewPath}; break }
            $candidate=Read-ExecutionJson (Get-Content -LiteralPath $StatePath -Raw -Encoding utf8)
            $remainingBudgetSeconds = if (-not $candidate.execution) { 0 } elseif ($candidate.execution.PSObject.Properties['executionBudgetSeconds']) {
                $consumed = if ($candidate.execution.PSObject.Properties['consumedExecutionSeconds']) { [int]$candidate.execution.consumedExecutionSeconds } else { 0 }
                $rem = [int]$candidate.execution.executionBudgetSeconds - $consumed
                if ($candidate.activeRun) { $rem -= [Math]::Max(0, [int]([DateTime]::UtcNow - [DateTime]::Parse($candidate.activeRun.startedAt).ToUniversalTime()).TotalSeconds) }
                [Math]::Max(0, $rem)
            } else { [Math]::Max(0, [int]([DateTime]::Parse($candidate.execution.deadlineUtc).ToUniversalTime() - [DateTime]::UtcNow).TotalSeconds) }
            if (-not $candidate.execution -or $remainingBudgetSeconds -le 120) { throw 'Execution budget exhausted; execution is blocked; authorized revise/review-design work, result review and owned-resource recovery remain available.' }
            $effectiveDeadlineUtc = if ($candidate.execution.PSObject.Properties['executionBudgetSeconds']) { [DateTime]::UtcNow.AddSeconds($remainingBudgetSeconds).ToString('o') } else { [string]$candidate.execution.deadlineUtc }
            if ($candidate.phase -in @('TEST_EXECUTED_FAIL','TEST_ENVIRONMENT_FAILED')) { throw 'Recorded failure requires resume with diagnosis and repair evidence before another attempt.' }
            $candidateRoot=Join-Path $candidate.repositories.systemTest "changes/$($candidate.changeName)"
            if ($ReviewPath) {
                $manifest=Read-ExecutionJson (Get-Content -LiteralPath (Join-Path $candidateRoot 'manifest.yaml') -Raw -Encoding utf8)
                $derivedPath=Join-Path $candidateRoot $manifest.testCasesContract.path
                $derived=Read-ExecutionJson (Get-Content -LiteralPath $derivedPath -Raw -Encoding utf8)
                $validation=@(& (Join-Path $PSScriptRoot 'validate-test-cases.ps1') -TestCasesPath (Join-Path $candidateRoot $derived.source.path) -Mode implementation -CanonicalRevision $derived.source.canonicalRevision -ManifestPath (Join-Path $candidateRoot 'manifest.yaml') -DerivedContractPath $derivedPath -TestPlanPath (Join-Path $candidateRoot 'test-plan.md') -JavaSourceRoot (Join-Path $candidate.repositories.systemTest 'backend-tests/src/test') -ScenarioIds @($candidate.execution.selected))
                if ($LASTEXITCODE -ne 0) { throw ($validation -join "`n") }
                Invoke-Controller 'review' @{ReportPath=$ReviewPath} | Out-Host
            }
            $candidate=Read-ExecutionJson (Get-Content -LiteralPath $StatePath -Raw -Encoding utf8)
            . (Join-Path $PSScriptRoot '../templates/system-test/scripts/test-runtime-contract.ps1')
            Assert-TestControlledCapability $candidate $StatePath $PSScriptRoot
            $dependencyResolved=Get-Content -LiteralPath (Join-Path $candidateRoot 'resolved-manifest.json') -Raw -Encoding utf8 | ConvertFrom-Json
            $dependencyDeadline=$env:FLOW_EXECUTION_DEADLINE
            try { $env:FLOW_EXECUTION_DEADLINE=$effectiveDeadlineUtc; Invoke-TestDependencyCheck $dependencyResolved }
            finally { $env:FLOW_EXECUTION_DEADLINE=$dependencyDeadline }
            # Also cover existing project runners: prepare before their static endpoint checks.
            $null=Invoke-Controller 'status'
            $projectHelper=Join-Path $PSScriptRoot '../templates/system-test/scripts/project-test-environment.ps1'
            if (Test-Path -LiteralPath $projectHelper) {
                . $projectHelper
                $resolvedPath=Join-Path $candidateRoot 'resolved-manifest.json'
                $projectResolved=Get-Content -LiteralPath $resolvedPath -Raw -Encoding utf8 | ConvertFrom-Json
                $projectPolicy=Find-ProjectEnvironmentPolicy $projectResolved
                if ($projectPolicy) {
                    if ($candidate.authorization.maxPhase -notin @('execution','result') -or $candidate.phase -notin @('TEST_IMPLEMENTATION_VERIFIED','TEST_ENVIRONMENT_VERIFIED') -or ($candidate.execution.development -and -not $candidate.execution.development.executionRequestRef)) { throw 'Project environment preparation requires current execution authorization and verified implementation.' }
                    $previousDeadline=$env:FLOW_EXECUTION_DEADLINE
                    try {
                        $env:FLOW_EXECUTION_DEADLINE=$effectiveDeadlineUtc
                        $preparation=Invoke-ProjectEnvironmentPrepare -Resolved $projectResolved -PolicyPath $projectPolicy -Ensure
                    } finally { $env:FLOW_EXECUTION_DEADLINE=$previousDeadline }
                    $preparationPath=Join-Path (Get-FlowArtifactPath -StatePath $StatePath -Kind inputs -Ensure) ('project-environment-'+[guid]::NewGuid().ToString('N')+'.json')
                    [IO.File]::WriteAllText($preparationPath,($preparation|ConvertTo-Json -Depth 12),[Text.UTF8Encoding]::new($false))
                    if ($preparation.result -ne 'INPUTS_ACCEPTED') { throw "Project environment needs targeted repair; see $preparationPath. No new run or business input was created." }
                }
            }
            if ($candidate.phase -eq 'TEST_IMPLEMENTATION_VERIFIED') {
                $environmentPath=Join-Path (Get-FlowArtifactPath -StatePath $StatePath -Kind inputs -Ensure) ('environment-'+[guid]::NewGuid().ToString('N')+'.json')
                $output=@(& (Join-Path $PSScriptRoot 'validate-test-environment.ps1') -ResolvedManifestPath (Join-Path $candidateRoot 'resolved-manifest.json') -StatePath $StatePath -OutputPath $environmentPath -VerifierId 'flow-test-preflight' -ControllerPath $controller)
                $environmentExit=$LASTEXITCODE
                Invoke-Controller 'environment' @{ReportPath=$environmentPath} | Out-Host
                if ($environmentExit -ne 0) { throw ($output -join "`n") }
            }
            $run=Read-ExecutionJson (Invoke-Controller 'start' | Out-String)
            $state=Read-ExecutionJson (Get-Content -LiteralPath $StatePath -Raw -Encoding utf8)
            $repo=[string]$state.repositories.systemTest
            $runner=Join-Path $repo 'scripts/system-test.ps1'
            $saved=@{}
            $values=@{FLOW_EXECUTION_STATE=[IO.Path]::GetFullPath($StatePath);FLOW_EXECUTION_RUN=[string]$run.runId;FLOW_EXECUTION_KEY=[string]$run.executionKey;FLOW_EXECUTION_DEADLINE=[string]$run.deadlineUtc}
            foreach ($key in $values.Keys) { $saved[$key]=[Environment]::GetEnvironmentVariable($key); [Environment]::SetEnvironmentVariable($key,$values[$key]) }
            $runnerError=$null
            try {
                $manifest=Get-Content -LiteralPath (Join-Path $repo "changes/$($state.changeName)/resolved-manifest.json") -Raw -Encoding utf8 | ConvertFrom-Json
                & $runner run -Change $state.changeName -Suite api -ExecutionMode orchestrated -ScenarioIds @($run.scenarioIds) -ConfigurationFingerprint $state.execution.binding.configuration -EnvFile $manifest.configuration.environmentFile -HarnessCertificationPath $state.harnessCertification.path -StructuredResultPath $run.evidence
            } catch { $runnerError=$_ } finally { foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key,$saved[$key]) } }
            # Even failed runs must be reconciled; missing output remains active.
            Invoke-Controller 'finish' @{ReportPath=[string]$run.evidence}
            if ($runnerError) { throw "Run failed and was recorded: $($runnerError.Exception.Message)" }
            break
        }
    }
} finally {
    if ($lock) {
        try {
            $summaryText=Invoke-Controller 'status' | Out-String
            $summary=Read-ExecutionJson $summaryText
            $timeline=Invoke-TestTimeline -StatePath $StatePath
            $summary | Add-Member -NotePropertyName timeline -NotePropertyValue $timeline -Force
            $summaryText=$summary | ConvertTo-Json -Depth 18
            if($summary.designReviewInputPath){
                Write-ReviewInput $summary.designReviewInputPath @{designKey=$summary.designBinding.key;testRevision=$summary.designBinding.test;sutRevision=$summary.designBinding.sut;result='PENDING';review='self';reviewer='current-agent';summary='';counterexample='';evidencePaths=@();staticValidation=@{result='PENDING';evidencePaths=@()}}
            }
            if ($summary.bindingKey) {
                $review=[ordered]@{bindingKey=$summary.bindingKey;scenarioIds=@($summary.selected);review='self';reviewer='current-agent';result='PENDING';counterexample='';waitCondition='';estimatedSeconds=0}
                foreach($gate in @('design','implementation','environment')){$review[$gate]=@{result='PENDING';summary='';evidencePaths=@()}}
                Write-ReviewInput $summary.reviewInputPath $review
                Write-ReviewInput $summary.repairInputPath @{result='PENDING';review='self';reason='';impactAnalysis='';approvedScope=$false;evidencePaths=@()}
                foreach($pending in @($summary.pendingResultReviews)){
                    Write-ReviewInput $pending.path @{runId=$pending.runId;bindingKey=$summary.bindingKey;review='self';reviewer='current-agent';result='PENDING';summary='';evidencePaths=@($pending.evidence)}
                }
            }
            $directory=Split-Path -Parent ([IO.Path]::GetFullPath($StatePath))
            [IO.File]::WriteAllText((Get-FlowArtifactPath -StatePath $StatePath -Kind summary-json -Ensure),$summaryText,[Text.UTF8Encoding]::new($false))
            $lines=@('# 当前集成测试执行摘要','','本文件由 flow-test.ps1 从唯一 controller state 生成；历史日志不改变当前结论。','',
                "截止时间（UTC）：$($summary.deadlineUtc)；剩余 $($summary.remainingSeconds) 秒。",'',
                '## 业务场景验证进度','','| 场景 | 当前结果 |','|---|---|')
            foreach ($row in @($summary.scenarios)) { $lines += "| $($row.id) | $($row.result) |" }
            $lines+=Get-TimelineMarkdown $timeline
            $first=@($summary.timings | Where-Object { $_.firstBusinessAssertionAt } | Sort-Object firstBusinessAssertionAt | Select-Object -First 1)
            $lines+=if($first.Count){"首次业务断言（UTC）：$($first[0].firstBusinessAssertionAt)"}else{'首次业务断言时间：未知（缺少实际断言埋点，不以启动时间替代）'}
            $lines+=@('','## 发现的问题','')
            foreach ($issue in @($summary.issues)) { $lines += "- $($issue.reason)" }
            $lines+=@('','## 各次运行耗时','')
            foreach ($timing in @($summary.timings)) {
                $lines += "- $($timing.runId)：$($timing.durationSeconds) 秒"
                foreach($stage in @($timing.stages)) { $lines += "- $($timing.runId) / $($stage.phase)：$($stage.seconds) 秒" }
            }
            $lines+=@('','## 当前阻断','',"执行动作：$($summary.next)；设计开发动作：$($summary.developmentNext)；需要清理：$($summary.cleanupRequired)；候选漂移：$($summary.candidateDrift)。",'',"全量已审核通过：$($summary.complete)。未执行、陈旧或未完成审核的场景均不计为通过。")
            [IO.File]::WriteAllText((Get-FlowArtifactPath -StatePath $StatePath -Kind summary-md -Ensure),($lines -join "`n"),[Text.UTF8Encoding]::new($false))
        } catch { Write-Warning "Current summary could not be generated: $($_.Exception.Message)" }
        $lock.Dispose()
    }
}
