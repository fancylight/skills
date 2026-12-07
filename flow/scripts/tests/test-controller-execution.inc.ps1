# Controller contract tests. Synthetic runner receipts test state transitions;
# they are not evidence that a business scenario or semantic review passed.
# A data-level counterexample demonstrates why equal-ID fixtures are self-proving.
# These are generic ownership/resource concepts, not a variable-name checker.
$rows=@(@{id='expected';owner=101;resource=202},@{id='interference';owner=202;resource=303})
$expected=@($rows | Where-Object { $_.owner -eq 101 } | ForEach-Object { $_.id })
$incorrect=@($rows | Where-Object { $_.owner -eq 202 } | ForEach-Object { $_.id })
if (($expected -join ',') -eq ($incorrect -join ',')) {throw 'counterexample cannot distinguish the incorrect implementation'}
$selfProving=@(@{id='masked';owner=202;resource=202})
if (@($selfProving | Where-Object { $_.owner -eq $_.resource }).Count -ne 1) {throw 'self-proving fixture demonstration invalid'}
$slice=New-LeasedCase 'slice' 'slice-change'
$changeRoot=Join-Path $slice.repo 'changes/slice-change'
[void](New-Item -ItemType Directory -Force -Path (Join-Path $slice.repo 'scripts'))
Copy-Item -LiteralPath (Join-Path $harnessSource 'scripts/test-runtime-contract.ps1') -Destination (Join-Path $slice.repo 'scripts/test-runtime-contract.ps1')
Copy-Item -LiteralPath (Join-Path $harnessSource 'scripts/test-readiness-contract.ps1') -Destination (Join-Path $slice.repo 'scripts/test-readiness-contract.ps1')
$casesPath=Join-Path $changeRoot 'test-cases.yaml'
Set-Content -LiteralPath $casesPath -Value 'canonical fixture' -Encoding utf8
$caseHash=(Get-FileHash $casesPath -Algorithm SHA256).Hash.ToLowerInvariant()
@{kind='flow-test-cases-derived';source=@{path='test-cases.yaml';sha256=$caseHash};runnerFilters=@(@{id='first';filter='sample.Test#first'},@{id='second';filter='sample.Test#second'});failureObservability=@(@{id='first';testClass='sample.Test';testMethod='first'},@{id='second';testClass='sample.Test';testMethod='second'})} | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $changeRoot 'contract.json') -Encoding utf8
@{schemaVersion=2;fixtureSchema=@();testCasesContract=@{path='contract.json'}} | ConvertTo-Json | Set-Content (Join-Path $changeRoot 'manifest.yaml') -Encoding utf8
@{configurationFingerprint='config-a';executionContractHash='contract-a';fixtureSchema=@();configuration=@{targets=@()};suts=@();resources=@();probes=@()} | ConvertTo-Json | Set-Content (Join-Path $changeRoot 'resolved-manifest.json') -Encoding utf8
Invoke-Git $slice.repo @('add','.') | Out-Null
Invoke-Git $slice.repo @('commit','--quiet','-m','fixture') | Out-Null
Assert-Controller { & $controller execution -Action prepare -StatePath $slice.state -ScenarioIds first } $true 'bindingKey' 'prepare-slice'
$prepared=Get-Content $slice.state -Raw | ConvertFrom-Json
$deadline=$prepared.execution.deadlineUtc
Assert-Controller { & $controller execution -Action prepare -StatePath $slice.state -ScenarioIds second } $true 'bindingKey' 'idempotent-prepare'
if ((Get-Content $slice.state -Raw | ConvertFrom-Json).execution.deadlineUtc -ne $deadline) {throw 'prepare reset budget'}
Assert-Controller { & $controller start-run -StatePath $slice.state } $false 'ERROR_EXECUTION_ENTRY' 'legacy-cannot-bypass'
Assert-Controller { & $controller execution -Action start -StatePath $slice.state } $false 'ERROR_SLICE_NOT_READY' 'fields-do-not-award-review'
$reviewPath=Join-Path $root 'slice-review.json'
$review=@{bindingKey=$prepared.execution.key;review='self';reviewer='fixture';result='REJECT';scenarioIds=@('first');counterexample='Distinct identity values expose the incorrect comparison';waitCondition='Own correlated result';estimatedSeconds=1}
$review.dependencies=@{first=@{completeReviewed=$true;test=@('scripts/*','changes/slice-change/test-cases.yaml','changes/slice-change/manifest.yaml');sut=@('changes/*')}}
foreach($gate in @('design','implementation','environment')){$review[$gate]=@{result='PASS';summary='fixture review';evidencePaths=@($casesPath)}}
$review | ConvertTo-Json -Depth 8 | Set-Content $reviewPath -Encoding utf8
Assert-Controller { & $controller execution -Action review -StatePath $slice.state -ReportPath $reviewPath } $false 'ERROR_SLICE_REVIEW' 'semantic-reject-wins-over-complete-fields'
$review.result='PASS'
$review | ConvertTo-Json -Depth 8 | Set-Content $reviewPath -Encoding utf8
Assert-Controller { & $controller execution -Action review -StatePath $slice.state -ReportPath $reviewPath }
$environmentPath=Join-Path $root 'slice-environment.json'
function Write-SyntheticStaticReport {
    $resolvedFixture=Get-Content (Join-Path $changeRoot 'resolved-manifest.json') -Raw | ConvertFrom-Json
    . (Join-Path $harnessSource 'scripts/test-readiness-contract.ps1')
    $steps=@(Get-TestStaticCheckKeys $resolvedFixture | ForEach-Object { $parts=$_.Split('|'); @{stepId=$parts[0];resourceId=$parts[1];result='PASS'} })
    @{mode='environment';scope='static-prerequisites';runtimeReadiness='NOT_CHECKED';executionContractHash=$resolvedFixture.executionContractHash;result='PASS';testRevision=$binding.test;sutRevision=$binding.sut;harnessRevision=$binding.harness;configurationFingerprint=$binding.configuration;steps=$steps} | ConvertTo-Json -Depth 8 | Set-Content $environmentPath -Encoding utf8
}
$binding=$prepared.execution.binding
@{mode='environment';result='BLOCKED';testRevision=$binding.test;sutRevision=$binding.sut;harnessRevision=$binding.harness;configurationFingerprint=$binding.configuration;steps=@(@{result='BLOCKED';detail='missing artifact'})} | ConvertTo-Json -Depth 6 | Set-Content $environmentPath -Encoding utf8
Assert-Controller { & $controller execution -Action environment -StatePath $slice.state -ReportPath $environmentPath } $true 'BLOCKED' 'environment-failure-preserved'
Assert-Controller { & $controller execution -Action status -StatePath $slice.state } $true 'resume' 'environment-failure-next-action'
Assert-Controller { & $controller execution -Action review -StatePath $slice.state -ReportPath $reviewPath } $false 'ERROR_REPAIR_REQUIRED' 'review-cannot-clear-failure'
$envRepair=Join-Path $root 'environment-repair.json'
@{result='PASS';review='self';reason='restored missing artifact';evidencePaths=@($environmentPath)} | ConvertTo-Json | Set-Content $envRepair -Encoding utf8
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $envRepair } $true 'review-selected-slice' 'environment-repair-resumes'
Assert-Controller { & $controller execution -Action review -StatePath $slice.state -ReportPath $reviewPath }
Write-SyntheticStaticReport
Assert-Controller { & $controller execution -Action environment -StatePath $slice.state -ReportPath $environmentPath }
Assert-Controller { & $controller execution -Action start -StatePath $slice.state } $true 'runId' 'registered-slice'
Assert-Controller { & $controller execution -Action start -StatePath $slice.state } $false 'ERROR_SLICE_NOT_READY' 'no-duplicate-delivery'
$running=Get-Content $slice.state -Raw | ConvertFrom-Json
$active=$running.activeRun
[void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $active.evidence))
$rawRoot=Join-Path $changeRoot 'evidence'; [void][IO.Directory]::CreateDirectory($rawRoot)
$rawResult=Join-Path $rawRoot 'runtime.json'
@{readiness=@{schemaVersion=1;mode='runtime-readiness';result='PASS';runId=$active.runId;scenarioIds=@('first');configurationFingerprint='config-a';executionContractHash='contract-a';checks=@()}} | ConvertTo-Json -Depth 8 | Set-Content $rawResult -Encoding utf8
@{runId=$active.runId;flowRunId=$active.runId;executionKey=$active.executionKey;scenarioIds=@('first');status='PASS';classification='NONE';cleanup=@{succeeded=$true;retainedState=$false};counts=@{passed=1;failed=0;skipped=0;raw=$rawResult}} | ConvertTo-Json -Depth 8 | Set-Content $active.evidence -Encoding utf8
Assert-Controller { & $controller execution -Action finish -StatePath $slice.state -ReportPath $active.evidence } $true 'AWAITING_REVIEW' 'runner-not-semantic-pass'
$resultReview=Join-Path $root 'slice-result-review.json'
@{runId=$active.runId;bindingKey=$active.executionKey;review='self';reviewer='fixture';result='PASS';summary='fixture result review';evidencePaths=@($active.evidence)} | ConvertTo-Json -Depth 6 | Set-Content $resultReview -Encoding utf8
Assert-Controller { & $controller execution -Action result -StatePath $slice.state -ReportPath $resultReview } $true 'PENDING' 'partial-not-full-pass'
$summary=(& $controller execution -Action status -StatePath $slice.state | Out-String) | ConvertFrom-Json
if ($summary.complete -or $summary.scenarios[0].result -ne 'PASS' -or $summary.scenarios[1].result -ne 'PENDING') {throw 'slice leaked PASS to unrun scope'}
Assert-Controller { & $controller execution -Action start -StatePath $slice.state } $false 'ERROR_SLICE_NOT_READY' 'no-blind-rerun'
$repairPath=Join-Path $root 'slice-repair.json'
$repair=@{result='PASS';reason='Corrected unrelated fixture';review='self';evidencePaths=@($casesPath);impactAnalysis='Reviewed dependency map excludes the unrelated fixture';approvedScope=$true;reuse=@(@{scenarioId='first';runId=$active.runId;rationale='Explicit prior dependencies unchanged'})}
$repair | ConvertTo-Json -Depth 6 | Set-Content $repairPath -Encoding utf8
Set-Content (Join-Path $changeRoot 'fixture.txt') 'fixed' -Encoding utf8
  [void][IO.Directory]::CreateDirectory((Join-Path $slice.repo 'docs'))
  Set-Content (Join-Path $slice.repo 'docs/local-integration-playbook.md') 'Reviewed framework readiness and upgrade procedure' -Encoding utf8
Invoke-Git $slice.repo @('add','.') | Out-Null
Invoke-Git $slice.repo @('commit','--quiet','-m','repair fixture') | Out-Null
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath -ScenarioIds first } $true 'PENDING' 'fixture-repair-resumes'
$reusedSummary=(& $controller execution -Action status -StatePath $slice.state | Out-String)|ConvertFrom-Json
if($reusedSummary.scenarios[0].result -ne 'PASS' -or $reusedSummary.complete){throw 'proven dependency reuse failed or became full PASS'}
@{configurationFingerprint='config-b';executionContractHash='contract-b';fixtureSchema=@();configuration=@{targets=@()};suts=@();resources=@();probes=@()}|ConvertTo-Json|Set-Content (Join-Path $changeRoot 'resolved-manifest.json') -Encoding utf8
Invoke-Git $slice.repo @('add','.')|Out-Null
Invoke-Git $slice.repo @('commit','--quiet','-m','repair configuration')|Out-Null
Assert-Controller { & $controller execution -Action review -StatePath $slice.state -ReportPath $reviewPath } $false 'ERROR_EXECUTION_DRIFT' 'old-review-cannot-cover-new-config'
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $false 'ERROR_UNPROVEN_REUSE' 'reuse-cannot-cross-environment'
$repair.Remove('reuse')
$repair|ConvertTo-Json -Depth 6|Set-Content $repairPath -Encoding utf8
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $true 'PENDING' 'configuration-repair-resumes'
Set-Content (Join-Path $slice.sut 'README.md') 'business repair' -Encoding utf8
Invoke-Git $slice.sut @('add','.')|Out-Null
Invoke-Git $slice.sut @('commit','--quiet','-m','business repair')|Out-Null
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $false 'ERROR_BUSINESS_REVIEW' 'business-change-needs-business-review'
$businessPath=Join-Path $root 'business-review.json'
@{result='PASS';review='self';sutRevision=(Invoke-Git $slice.sut @('rev-parse','HEAD')|Select-Object -First 1).Trim();evidencePaths=@($casesPath)}|ConvertTo-Json -Depth 6|Set-Content $businessPath -Encoding utf8
$repair.businessReviewPath=$businessPath
$repair|ConvertTo-Json -Depth 6|Set-Content $repairPath -Encoding utf8
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $true 'PENDING' 'reviewed-business-repair-resumes'
$resumed=Get-Content $slice.state -Raw | ConvertFrom-Json
if ($resumed.execution.deadlineUtc -ne $deadline -or $resumed.runs.Count -ne 1 -or $resumed.execution.review) {throw 'repair lost history/budget or retained stale review'}
$review.bindingKey=$resumed.execution.key
$review | ConvertTo-Json -Depth 8 | Set-Content $reviewPath -Encoding utf8
Assert-Controller { & $controller execution -Action review -StatePath $slice.state -ReportPath $reviewPath }
$binding=$resumed.execution.binding
Write-SyntheticStaticReport
Assert-Controller { & $controller execution -Action environment -StatePath $slice.state -ReportPath $environmentPath }
Assert-Controller { & $controller execution -Action start -StatePath $slice.state } $true 'runId' 'interruption-fixture-registered'
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $false 'ERROR_ACTIVE_RUN' 'interruption-needs-diagnosis'
$repair.interruptedRunDiagnosis='Synthetic process ended before receipt; no second delivery'
$repair.cleanupRestored=$true
$repair|ConvertTo-Json -Depth 6|Set-Content $repairPath -Encoding utf8
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $true 'review-selected-slice' 'interrupted-run-reconciled'
$resumed=Get-Content $slice.state -Raw | ConvertFrom-Json
if($resumed.activeRun -or $resumed.runs.Count -ne 2 -or $resumed.runs[-1].result -ne 'interrupted' -or $resumed.execution.deadlineUtc -ne $deadline){throw 'interruption lost history or reset budget'}
$resumed.execution.deadlineUtc=[DateTime]::UtcNow.AddSeconds(90).ToString('o')
if ($resumed.execution.PSObject.Properties['executionBudgetSeconds']) { $resumed.execution.consumedExecutionSeconds = [int]$resumed.execution.executionBudgetSeconds - 90 }
Re-sign-State $slice.state $resumed
Assert-Controller { & $controller execution -Action start -StatePath $slice.state } $false 'ERROR_BUDGET_EXHAUSTED' 'cleanup-reservation'
Assert-Controller { & $controller execution -Action prepare -StatePath $slice.state } $true 'budget-exhausted' 'entry-cannot-renew-budget'

# Expired execution must not freeze later explicitly authorized development.
$expired=(Get-Content $slice.state -Raw | ConvertFrom-Json).execution.deadlineUtc
$requestPath=Join-Path $root 'new-development.json'
@{grantedBy='user';requestRef='user/new-design';requestText='Design and implement the additional scenario; do not execute yet';reason='Newly authorized scope'}|ConvertTo-Json|Set-Content $requestPath -Encoding utf8
$entry=Join-Path (Split-Path -Parent $PSScriptRoot) 'flow-test.ps1'
Assert-Controller { & $entry revise -StatePath $slice.state -RepairPath $requestPath } $true 'review-design' 'expired-cycle-allows-new-design'
Set-Content (Join-Path $changeRoot 'test-design.md') 'Synthetic design for controller protocol test' -Encoding utf8
Set-Content (Join-Path $changeRoot 'test-plan.md') 'Synthetic plan; not a business semantic PASS' -Encoding utf8
Invoke-Git $slice.repo @('add','.')|Out-Null
Invoke-Git $slice.repo @('commit','--quiet','-m','new test design')|Out-Null
# Break runtime-only mapping. Design review must not call executable binding.
$resolvedFile=Join-Path $changeRoot 'resolved-manifest.json'
$resolvedBytes=[IO.File]::ReadAllBytes($resolvedFile)
[IO.File]::WriteAllText($resolvedFile,'incomplete runtime mapping')
$dev=(& $controller execution -Action status -StatePath $slice.state|Out-String)|ConvertFrom-Json
$designPath=Join-Path $root 'new-design-review.json'
$designReport=@{designKey=$dev.designBinding.key;testRevision=$dev.designBinding.test;sutRevision=$dev.designBinding.sut;result='PENDING';review='self';reviewer='protocol-fixture';summary='Synthetic protocol acceptance';counterexample='Different identities';evidencePaths=@($casesPath);staticValidation=@{result='PASS';evidencePaths=@($casesPath)}}
$designReport|ConvertTo-Json -Depth 6|Set-Content $designPath -Encoding utf8
Assert-Controller { & $controller execution -Action review-design -StatePath $slice.state -ReportPath $designPath } $false 'ERROR_DESIGN_REVIEW' 'structure-does-not-award-semantic-pass'
$designReport.result='PASS'
$designReport|ConvertTo-Json -Depth 6|Set-Content $designPath -Encoding utf8
Assert-Controller { & $entry review-design -StatePath $slice.state -ReviewPath $designPath } $true 'implement-then-resume' 'design-does-not-require-runtime-readiness'
[IO.File]::WriteAllBytes($resolvedFile,$resolvedBytes)
$repair.Remove('cleanupRestored');$repair.Remove('interruptedRunDiagnosis')
$repair|ConvertTo-Json -Depth 6|Set-Content $repairPath -Encoding utf8
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $true 'budget-exhausted' 'accept-current-version-without-running'
$dev=Get-Content $slice.state -Raw|ConvertFrom-Json
if($dev.execution.deadlineUtc -ne $expired -or $dev.runs.Count -ne 2 -or -not $dev.execution.development.accepted){throw 'development reset budget/history or failed to accept version'}
Assert-Controller { & $controller execution -Action start -StatePath $slice.state } $false 'ERROR_BUDGET_EXHAUSTED' 'development-is-not-execution-authorization'
# Changed design invalidates its review even if the previous execution was accepted.
Add-Content (Join-Path $changeRoot 'test-design.md') 'changed design' -Encoding utf8
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $false 'ERROR_DESIGN_REVIEW_REQUIRED' 'changed-design-needs-review'
Invoke-Git $slice.repo @('add','.')|Out-Null
Invoke-Git $slice.repo @('commit','--quiet','-m','reviewed design correction')|Out-Null
$dev=(& $controller execution -Action status -StatePath $slice.state|Out-String)|ConvertFrom-Json
$designReport.designKey=$dev.designBinding.key;$designReport.testRevision=$dev.designBinding.test
$designReport|ConvertTo-Json -Depth 6|Set-Content $designPath -Encoding utf8
Assert-Controller { & $controller execution -Action review-design -StatePath $slice.state -ReportPath $designPath } $true 'implement-then-resume' 'updated-design-reviewed'
$repair.budgetGrant=@{kind='new-cycle';grantedBy='user';requestRef='user/new-execution';requestText='Execute the reviewed scope with 30 minutes';minutes=30;developmentRequestRef='user/new-design'}
$repair|ConvertTo-Json -Depth 6|Set-Content $repairPath -Encoding utf8
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $true 'review-selected-slice' 'explicit-new-execution-cycle'
$dev=Get-Content $slice.state -Raw|ConvertFrom-Json
if(@($dev.execution.budgetHistory).Count -ne 1 -or $dev.execution.budgetHistory[0].deadlineUtc -ne $expired -or $dev.runs.Count -ne 2){throw 'new cycle lost old budget/history'}
Assert-Controller { & $controller execution -Action resume -StatePath $slice.state -ReportPath $repairPath } $false 'ERROR_BUDGET_GRANT' 'new-budget-authorization-not-replayable'

# Rebind an existing business worktree without copying code or accepting old evidence.
$targetSut=Join-Path $root 'business-development-worktree'
Invoke-Git $slice.sut @('worktree','add','--detach',$targetSut,'HEAD')|Out-Null
$beforeRebind=Get-Content $slice.state -Raw|ConvertFrom-Json
$rebind=@{grantedBy='user';requestRef='user/use-existing-worktree';requestText='Use the existing business development worktree';reason='No extra runtime copy';sutRepository=$slice.repo}
$rebind|ConvertTo-Json|Set-Content $requestPath -Encoding utf8
Assert-Controller { & $controller execution -Action revise -StatePath $slice.state -ReportPath $requestPath } $false 'ERROR_REPOSITORY_IDENTITY' 'unrelated-repository-cannot-replace-sut'
$rebind.sutRepository=$targetSut
$rebind|ConvertTo-Json|Set-Content $requestPath -Encoding utf8
Assert-Controller { & $controller execution -Action revise -StatePath $slice.state -ReportPath $requestPath } $true 'review-design' 'existing-business-worktree-rebound'
$afterRebind=Get-Content $slice.state -Raw|ConvertFrom-Json
if($afterRebind.repositories.sut -ne $targetSut -or $afterRebind.execution.deadlineUtc -ne $beforeRebind.execution.deadlineUtc -or $afterRebind.runs.Count -ne $beforeRebind.runs.Count -or $afterRebind.execution.development.accepted){throw 'rebind reset budget/history or granted executable acceptance'}

# A test-worktree migration must work for both old and execution-enabled states.
$legacy=New-LeasedCase 'legacy-rebind' 'legacy-rebind-change'
$embedded=Join-Path $legacy.repo 'platform'
Copy-Item -LiteralPath $harnessRoot -Destination $embedded -Recurse
Invoke-Git $legacy.repo @('add','.')|Out-Null
Invoke-Git $legacy.repo @('commit','--quiet','-m','embed tested harness')|Out-Null
$legacyState=Get-Content $legacy.state -Raw|ConvertFrom-Json
$legacyState.harnessCertification.root=$embedded
$legacyState.harnessCertification.path=Join-Path $embedded 'self-test/controller-certification.json'
Re-sign-State $legacy.state $legacyState
$legacyTarget=Join-Path $root 'legacy-test-worktree'
Invoke-Git $legacy.repo @('worktree','add','--detach',$legacyTarget,'HEAD')|Out-Null
$migrationPath=Join-Path $root 'repository-migration.json'
$migration=@{grantedBy='user';requestRef='user/organize-and-continue';requestText='Clean up the existing test worktree and continue testing';reason='Use the selected existing worktree';systemTestRepository=$legacyTarget}
$migration|ConvertTo-Json|Set-Content $migrationPath -Encoding utf8
Assert-Controller { & $entry rebind -StatePath $legacy.state -RepairPath $migrationPath } $true 'prepare' 'legacy-state-migrates-before-prepare'
$legacyState=Get-Content $legacy.state -Raw|ConvertFrom-Json
if($legacyState.repositories.systemTest -ne $legacyTarget -or $legacyState.execution){throw 'legacy rebind failed or silently started execution budget'}
if($legacyState.harnessCertification.root -ne (Join-Path $legacyTarget 'platform')){throw 'embedded harness root not migrated'}
& (Join-Path $legacyState.harnessCertification.root 'scripts/harness-certification.ps1') verify -HarnessRoot $legacyState.harnessCertification.root -CertificationPath $legacyState.harnessCertification.path | Out-Null
if($LASTEXITCODE -ne 0){throw 'relocated harness evidence no longer verifies'}
$legacyHash=(Get-FileHash $legacy.state).Hash
Assert-Controller { & $entry rebind -StatePath $legacy.state -RepairPath $migrationPath } $true 'prepare' 'rebind-idempotent'
if((Get-FileHash $legacy.state).Hash -ne $legacyHash){throw 'repeated rebind changed state'}
$testTarget=Join-Path $root 'selected-test-worktree'
Invoke-Git $slice.repo @('worktree','add','--detach',$testTarget,'HEAD')|Out-Null
$migration.systemTestRepository=$testTarget
$migration|ConvertTo-Json|Set-Content $migrationPath -Encoding utf8
$beforeMove=Get-Content $slice.state -Raw|ConvertFrom-Json
$busy=Get-Content $slice.state -Raw|ConvertFrom-Json
$busy.activeRun=@{runId='still-running'}
Re-sign-State $slice.state $busy
Assert-Controller { & $controller execution -Action rebind -StatePath $slice.state -ReportPath $migrationPath } $false 'ERROR_ACTIVE_RUN' 'active-run-cannot-be-detached'
Re-sign-State $slice.state $beforeMove
Assert-Controller { & $entry rebind -StatePath $slice.state -RepairPath $migrationPath } $true 'candidateDrift' 'execution-state-test-worktree-migrated'
$moved=Get-Content $slice.state -Raw|ConvertFrom-Json
if($moved.repositories.systemTest -ne $testTarget -or $moved.execution.deadlineUtc -ne $beforeMove.execution.deadlineUtc -or $moved.runs.Count -ne $beforeMove.runs.Count -or -not $moved.execution.repositoryBindingPending){throw 'migration changed budget/history or failed to invalidate current evidence'}
$designStatus=(& $controller execution -Action status -StatePath $slice.state|Out-String)|ConvertFrom-Json
$designReport.designKey=$designStatus.designBinding.key;$designReport.testRevision=$designStatus.designBinding.test;$designReport.sutRevision=$designStatus.designBinding.sut
$designReport|ConvertTo-Json -Depth 6|Set-Content $designPath -Encoding utf8
Assert-Controller { & $entry review-design -StatePath $slice.state -ReviewPath $designPath } $true 'implement-then-resume' 'review-continues-in-target-worktree'
$repair.Remove('budgetGrant')
$repair|ConvertTo-Json -Depth 6|Set-Content $repairPath -Encoding utf8
Assert-Controller { & $entry resume -StatePath $slice.state -RepairPath $repairPath } $true 'review-selected-slice' 'candidate-accepted-from-target-worktree'
$moved=Get-Content $slice.state -Raw|ConvertFrom-Json
if($moved.execution.repositoryBindingPending -or $moved.execution.binding.test -ne (Invoke-Git $testTarget @('rev-parse','HEAD')|Select-Object -First 1).Trim() -or $moved.execution.key -eq $beforeMove.execution.key){throw 'target binding/evidence invalidation incomplete'}

# Archive only the root documentation/state, preserving service repos and immutable evidence.
$archivedRoot = Join-Path $root 'changes/archive/slice-change'
[void][IO.Directory]::CreateDirectory($archivedRoot)
$archivedState = Join-Path $archivedRoot 'automation-state.yaml'
Copy-Item -LiteralPath $slice.state -Destination $archivedState
$sourceEvidence = Get-FlowArtifactPath $slice.state evidence
$archivedEvidence = Get-FlowArtifactPath $archivedState evidence
[void][IO.Directory]::CreateDirectory((Split-Path -Parent $archivedEvidence))
Copy-Item -LiteralPath $sourceEvidence -Destination $archivedEvidence -Recurse
$hiddenEvidence = "$sourceEvidence-hidden"
Move-Item -LiteralPath $sourceEvidence -Destination $hiddenEvidence
try {
    $stateHash = (Get-FileHash $archivedState).Hash
    $summary = (& $controller execution -Action status -StatePath $archivedState | Out-String) | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0 -or $summary.deadlineUtc -ne $moved.execution.deadlineUtc -or (Get-FileHash $archivedState).Hash -ne $stateHash) { throw 'Archive observation changed budget/state or failed' }
    $record = Get-FlowDisplayedEvidence $archivedState $moved.runs[0].evidence
    if (-not (Test-Path -LiteralPath $record.archive) -or (Get-FileHash $record.archive).Hash.ToLowerInvariant() -ne $moved.runs[0].evidence.sha256) { throw 'Archived runner evidence no longer verifies' }
} finally { Move-Item -LiteralPath $hiddenEvidence -Destination $sourceEvidence }
Write-Output '[CONTROLLER_ARCHIVE_LAYOUT_TEST] PASS'
