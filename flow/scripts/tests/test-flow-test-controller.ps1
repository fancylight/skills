param([switch]$ExecutionOnly, [switch]$LegacyArtifactLayout)
$ErrorActionPreference = 'Stop'
$controller = Join-Path (Split-Path -Parent $PSScriptRoot) 'flow-test-controller.ps1'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'flow-artifact-paths.ps1')
$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$harnessSource = Join-Path $repoRoot 'flow\templates\system-test'
$root = Join-Path ([IO.Path]::GetTempPath()) ('flow-controller-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root -Force | Out-Null
$harnessRoot = Join-Path $root 'harness self-test'
Copy-Item -LiteralPath $harnessSource -Destination $harnessRoot -Recurse
$harnessCertifier = Join-Path $harnessRoot 'scripts\harness-certification.ps1'
$harnessSelfTest = Join-Path $harnessRoot 'self-test\invoke-harness-self-test.ps1'
$harnessCertification = Join-Path $harnessRoot 'self-test\controller-certification.json'
$harnessSelfTestReport = Join-Path $harnessRoot 'self-test\controller-self-test.json'
& $harnessSelfTest -HarnessRoot $harnessRoot -ReportPath $harnessSelfTestReport -RuntimeExecutable 'powershell.exe'
& $harnessCertifier certify -HarnessRoot $harnessRoot -CertificationPath $harnessCertification -SelfTestReport $harnessSelfTestReport -HarnessVersion 'controller-test'
$controlledReport=Join-Path $harnessRoot 'self-test/controller-controlled.json'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $harnessRoot 'self-test/invoke-controlled-self-test.ps1') -HarnessRoot $harnessRoot -ControlPlaneRoot (Split-Path -Parent $PSScriptRoot) -CertificationPath $harnessCertification -ReportPath $controlledReport
if ($LASTEXITCODE -ne 0) { throw 'Controller fixture controlled certification failed' }
& $harnessCertifier certify -HarnessRoot $harnessRoot -CertificationPath $harnessCertification -SelfTestReport $harnessSelfTestReport -ControlledReport $controlledReport -HarnessVersion 'controller-test'
$harness = (& $harnessCertifier revision -HarnessRoot $harnessRoot | Select-Object -Last 1).Trim()

function Invoke-Git([string]$Repository, [string[]]$Arguments) {
    $output = @(& git -C $Repository @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "git command failed: $($Arguments -join ' ')`n$($output -join [Environment]::NewLine)" }
    return $output
}
function New-GitFixture([string]$Path, [string]$ChangeName) {
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    Invoke-Git $Path @('init', '--quiet') | Out-Null
    Invoke-Git $Path @('config', 'user.email', 'controller-tests@example.invalid') | Out-Null
    Invoke-Git $Path @('config', 'user.name', 'controller-tests') | Out-Null
    Invoke-Git $Path @('config', 'core.autocrlf', 'false') | Out-Null
    Set-Content -LiteralPath (Join-Path $Path 'README.md') -Value 'baseline' -Encoding utf8
    Invoke-Git $Path @('add', '.') | Out-Null
    Invoke-Git $Path @('commit', '--quiet', '-m', 'baseline') | Out-Null
    $baseline = (Invoke-Git $Path @('rev-parse', 'HEAD') | Select-Object -First 1).Trim()
    $changeDir = Join-Path $Path "changes\$ChangeName"
    New-Item -ItemType Directory -Path $changeDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $changeDir 'design.md') -Value 'design' -Encoding utf8
    Invoke-Git $Path @('add', '.') | Out-Null
    Invoke-Git $Path @('commit', '--quiet', '-m', 'design') | Out-Null
    $design = (Invoke-Git $Path @('rev-parse', 'HEAD') | Select-Object -First 1).Trim()
    [pscustomobject]@{ path = $Path; change = $ChangeName; baseline = $baseline; design = $design }
}
function Commit-Implementation([string]$Repository, [string]$ChangeName, [bool]$IncludeOutOfScope = $false, [string]$FileName = 'test.java') {
    $changeDir = Join-Path $Repository "changes\$ChangeName"
    Set-Content -LiteralPath (Join-Path $changeDir $FileName) -Value ('implementation-' + [guid]::NewGuid().ToString('N')) -Encoding utf8
    if ($IncludeOutOfScope) { Set-Content -LiteralPath (Join-Path $Repository 'outside.txt') -Value 'out-of-scope' -Encoding utf8 }
    Invoke-Git $Repository @('add', '.') | Out-Null
    Invoke-Git $Repository @('commit', '--quiet', '-m', 'implementation') | Out-Null
    return (Invoke-Git $Repository @('rev-parse', 'HEAD') | Select-Object -First 1).Trim()
}
function Get-DiffFixture([string]$Repository, [string]$Baseline, [string]$Current) {
    $changed = @(Invoke-Git $Repository @('diff', '--name-only', '--diff-filter=ACDMRTUXB', $Baseline, $Current) | ForEach-Object { $_.Trim().Replace('\','/') } | Where-Object { $_ })
    $diffText = (@(Invoke-Git $Repository @('diff', '--no-ext-diff', '--binary', '--full-index', $Baseline, $Current)) -join "`n")
    $bytes = [Text.Encoding]::UTF8.GetBytes($diffText); $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = (-join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') })) } finally { $sha.Dispose() }
    [pscustomobject]@{ changedFiles = @($changed | Sort-Object -Unique); diffHash = $hash }
}
 $script:assertCount = 0
function Assert-Controller([scriptblock]$Call, [bool]$ExpectPass = $true, [string]$Marker = 'PASS', [string]$Name = 'controller') {
    $script:assertCount++
    if ($Name -eq 'controller') { $Name = "controller-$script:assertCount" }
    $output = & $Call 2>&1
    $ok = @($output | Where-Object { $_ -match '^\[FLOW_CONTROLLER\] ERROR' }).Count -eq 0
    if ($ok -ne $ExpectPass -or -not (@($output | Where-Object { $_ -match [regex]::Escape($Marker) }).Count -gt 0)) { throw "Unexpected controller result ($Name): $($output -join [Environment]::NewLine)" }
}
function Write-VerifierReport([string]$Path, [string]$Mode, [string]$Identity, [string]$Test, [string]$Sut, [string]$Harness, [string]$Config, [string]$Summary = 'verification passed', [string]$Base = '') {
    $report = [ordered]@{ result='PASS'; mode=$Mode; verifierId=$Identity; testRevision=$Test; sutRevision=$Sut; harnessRevision=$Harness; configurationFingerprint=$Config; summary=$Summary }
    if ($Base) { $report.implementationBaseRevision = $Base }
    $report | ConvertTo-Json | Set-Content -LiteralPath $Path -Encoding utf8
}
function Re-sign-State([string]$Path, $StateObject) {
    $StateObject.integrityHash = ''
    $bytes = [Text.Encoding]::UTF8.GetBytes(($StateObject | ConvertTo-Json -Depth 16 -Compress)); $sha = [Security.Cryptography.SHA256]::Create()
    try { $StateObject.integrityHash = (-join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') })) } finally { $sha.Dispose() }
    $StateObject | ConvertTo-Json -Depth 16 | Set-Content -LiteralPath $Path -Encoding utf8
}
function Write-Grant([string]$Path, [string]$Change, [string]$Previous, [string]$Ceiling, [string]$Test, [string]$Sut, [string]$Config='config-a') {
    @{schemaVersion=1;grantedBy='user';requestRef='fixture-user-turn';requestText='Proceed through the explicitly named test phase';changeName=$Change;previousCeiling=$Previous;ceiling=$Ceiling;testRevision=$Test;sutRevision=$Sut;harnessRevision=$harness;configurationFingerprint=$Config} | ConvertTo-Json | Set-Content -LiteralPath $Path -Encoding utf8
}
function Use-LegacyArtifactLayout([string]$Path) {
    if (-not $LegacyArtifactLayout) { return }
    $newBackup = Get-FlowArtifactPath $Path backup
    $value = Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json
    $value.PSObject.Properties.Remove('artifactLayout')
    Re-sign-State $Path $value
    Copy-Item -LiteralPath $Path -Destination "$Path.bak" -Force
    if (Test-Path -LiteralPath $newBackup -PathType Leaf) { Remove-Item -LiteralPath $newBackup -Force }
}
function New-LeasedCase([string]$Name, [string]$ChangeName = 'sample-change', [string]$Authorization = 'result', [int]$LeaseMinutes = 30) {
    $repo = Join-Path $root "$Name-system"; $sut = Join-Path $root "$Name-sut"; $state = Join-Path $root "$Name-state.json"
    $fixture = New-GitFixture $repo $ChangeName; $sutFixture = New-GitFixture $sut ($Name + '-sut')
    $designReport = Join-Path $root ('design-' + [guid]::NewGuid().ToString('N') + '.json')
    Write-VerifierReport $designReport 'design' 'verifier-a' $fixture.design $sutFixture.design $harness 'config-a'
    $grantPath = Join-Path $root ($Name + '-grant.json')
    Write-Grant $grantPath $ChangeName 'none' $Authorization $fixture.design $sutFixture.design
    Assert-Controller { & $controller initialize -ReportPath $grantPath -StatePath $state -ChangeName $ChangeName -SystemTestRepo $repo -SutRepo $sut -TestBaselineRevision $fixture.baseline -TestRevision $fixture.design -SutRevision $sutFixture.design -HarnessRevision $harness -HarnessRoot $harnessRoot -HarnessCertificationPath $harnessCertification -ConfigurationFingerprint config-a -Authorization $Authorization }
    Use-LegacyArtifactLayout $state
    Assert-Controller { & $controller record-verifier -StatePath $state -VerifyMode design -TestRevision $fixture.design -SutRevision $sutFixture.design -HarnessRevision $harness -ConfigurationFingerprint config-a -ReportPath $designReport -VerifierId verifier-a }
    if ($Authorization -eq 'design') {
        Assert-Controller { & $controller issue-lease -StatePath $state -TestRevision $fixture.design -SutRevision $sutFixture.design -HarnessRevision $harness -ConfigurationFingerprint config-a -Role test-implementer -AgentId agent-a } $false 'ERROR_AUTHORIZATION' "$Name-authorization-ceiling"
    } else {
        Assert-Controller { & $controller issue-lease -StatePath $state -TestRevision $fixture.design -SutRevision $sutFixture.design -HarnessRevision $harness -ConfigurationFingerprint config-a -Role test-implementer -AgentId agent-a -LeaseMinutes $LeaseMinutes }
    }
    [pscustomobject]@{ repo=$repo; sut=$sut; state=$state; fixture=$fixture; sutFixture=$sutFixture; designReport=$designReport; sutRevision=$sutFixture.design; harness=$harness; config='config-a' }
}
if ($ExecutionOnly) {
    try {
        . (Join-Path $PSScriptRoot 'test-controller-execution.inc.ps1')
        Write-Output '[CONTROLLER_EXECUTION_TEST] PASS'
    } finally {
        if ([IO.Path]::GetFullPath($root).StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()),[StringComparison]::OrdinalIgnoreCase)) { Remove-Item -LiteralPath $root -Recurse -Force }
    }
    exit 0
}
try {
    $system = Join-Path $root 'system-test'; $sut = Join-Path $root 'sut'; $state = Join-Path $root 'automation-state.json'
    $fixture = New-GitFixture $system 'sample-change'; $sutFixture = New-GitFixture $sut 'sample-sut'
    $designReport = Join-Path $root 'design.json'; $implementationReport = Join-Path $root 'implementation.json'; $environmentReport = Join-Path $root 'environment.json'; $resultReport = Join-Path $root 'result.json'; $scope = Join-Path $root 'scope.json'; $evidence = Join-Path $root 'evidence'; New-Item -ItemType Directory -Path $evidence -Force | Out-Null
    $config = 'config-a'; $sutRevision = $sutFixture.design

    # Real lifecycle: design commit -> initialize -> lease -> implementation commit -> accept.
    Write-VerifierReport $designReport 'design' 'verifier-a' $fixture.design $sutRevision $harness $config
    $grantPath = Join-Path $root 'initial-grant.json'
    Write-Grant $grantPath 'sample-change' 'none' 'execution' $fixture.design $sutRevision $config
    Assert-Controller { & $controller initialize -ReportPath $grantPath -StatePath $state -ChangeName sample-change -SystemTestRepo $system -SutRepo $sut -TestBaselineRevision $fixture.baseline -TestRevision $fixture.design -SutRevision $sutRevision -HarnessRevision $harness -HarnessRoot $harnessRoot -HarnessCertificationPath $harnessCertification -ConfigurationFingerprint $config -Authorization execution }
    Use-LegacyArtifactLayout $state
    $initialized = Get-Content $state -Raw | ConvertFrom-Json
    if ($initialized.revisions.designRevision -ne $fixture.design -or $initialized.revisions.testBaseRevision -ne $fixture.design) { throw 'initialize did not lock design/test base revision' }
    Assert-Controller { & $controller record-verifier -StatePath $state -VerifyMode design -TestRevision $fixture.design -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath $designReport -VerifierId verifier-a }
    Assert-Controller { & $controller issue-lease -StatePath $state -TestRevision $fixture.design -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -Role test-implementer -AgentId agent-a }
    $lease = (Get-Content $state -Raw | ConvertFrom-Json).leases[0]
    if ($lease.implementationBaseRevision -ne $fixture.design) { throw 'lease did not record implementation base revision' }
    if ($lease.agentId -ne 'agent-a' -or -not $lease.active -or [string]::IsNullOrWhiteSpace([string]$lease.leaseId)) {
        throw "lease identity was not persisted: $($lease | ConvertTo-Json -Depth 6 -Compress)"
    }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Role test-implementer -Capabilities write-test-artifact -TargetPath (Join-Path $system 'changes/sample-change/test.java') }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Role test-implementer -Capabilities start-service -TargetPath (Join-Path $system 'changes/sample-change/test.java') } $false 'ERROR_CAPABILITY_FORBIDDEN' 'forbidden-capability'
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'backend-tests/src/test/foo/sample-change/Test.java') }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'backend-tests/src/test/sample-change/Test.java') }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'backend-tests/pom.xml') }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'test-support/src/main/java/sample-change/MongoSupport.java') }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'config/local/sample-change/application.yml') }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'infra/wiremock/sample-change/mapping.json') }
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'backend-tests/src/test/java/other-change/Test.java') } $false 'ERROR_SCOPE' 'other-change-test-path'
    Assert-Controller { & $controller validate-lease -StatePath $state -LeaseId $lease.leaseId -AgentId agent-a -Capabilities write-test-artifact -TargetPath (Join-Path $system 'README.md') } $false 'ERROR_SCOPE' 'repository-root-file'
    $implementationRevision = Commit-Implementation $system 'sample-change'
    $diff = Get-DiffFixture $system $fixture.design $implementationRevision
    Write-VerifierReport $implementationReport 'implementation' 'verifier-a' $implementationRevision $sutRevision $harness $config 'implementation verification passed' $fixture.design
    @{ result='PASS'; baselineRevision=$fixture.design; currentRevision=$implementationRevision; repository=[IO.Path]::GetFullPath($system); changedFiles=$diff.changedFiles; diffHash=$diff.diffHash; scopePass=$false } | ConvertTo-Json | Set-Content -LiteralPath $scope -Encoding utf8
    @{ result='PASS'; testRevision=$implementationRevision; implementationBaseRevision=$fixture.design; scopePass=$false } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $root 'implementation-result.json') -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $state -ProposedTestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath (Join-Path $root 'implementation-result.json') -ScopeGuardReportPath $scope }
    $accepted = Get-Content $state -Raw | ConvertFrom-Json
    if ($accepted.revisions.test -ne $implementationRevision -or $accepted.scopeVerification.baselineRevision -ne $fixture.design) { throw 'accept-result did not atomically advance test revision from lease base' }
    $preRepairRevision = $implementationRevision
    $changeDir = Join-Path $system 'changes/sample-change'
    Set-Content -LiteralPath (Join-Path $changeDir 'test-cases.generated.json') -Value '{"kind":"derived"}' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $changeDir 'test-plan.md') -Value '<!-- FLOW_TEST_CASES_GENERATED:START -->generated<!-- FLOW_TEST_CASES_GENERATED:END -->' -Encoding utf8
    Invoke-Git $system @('add', '.') | Out-Null
    Invoke-Git $system @('commit', '--quiet', '-m', 'repair derived artifacts') | Out-Null
    $implementationRevision = (Invoke-Git $system @('rev-parse', 'HEAD') | Select-Object -First 1).Trim()
    $repairReport = Join-Path $root 'derived-repair.json'
    [ordered]@{ result='PASS'; mode='implementation'; baselineRevision=$preRepairRevision; testRevision=$implementationRevision; canonicalRevision=$fixture.baseline } | ConvertTo-Json | Set-Content -LiteralPath $repairReport -Encoding utf8
    Assert-Controller { & $controller repair-derived-artifacts -StatePath $state -ProposedTestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath $repairReport }
    $repaired = Get-Content $state -Raw | ConvertFrom-Json
    if ($repaired.revisions.test -ne $implementationRevision -or $repaired.scopeVerification.kind -ne 'derived-artifact-repair') { throw 'repair-derived-artifacts did not advance the locked test revision' }
    Write-VerifierReport $implementationReport 'implementation' 'verifier-a' $implementationRevision $sutRevision $harness $config 'implementation verification passed' $fixture.design
    Assert-Controller { & $controller record-verifier -StatePath $state -VerifyMode implementation -TestRevision $fixture.design -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath $implementationReport -VerifierId verifier-a } $false 'ERROR_REVISION_DRIFT' 'old-test-revision-verifier'
    Assert-Controller { & $controller record-verifier -StatePath $state -VerifyMode implementation -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath $implementationReport -VerifierId verifier-a }
    Write-VerifierReport $environmentReport 'environment' 'verifier-a' $implementationRevision $sutRevision $harness $config
    Assert-Controller { & $controller record-verifier -StatePath $state -VerifyMode environment -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath $environmentReport -VerifierId verifier-a }
    Assert-Controller { & $controller start-run -StatePath $state -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config }
    $partialEvidence = Join-Path $evidence 'partial-index.md'
    Set-Content -LiteralPath $partialEvidence -Value 'fullSuite: false' -Encoding utf8
    Assert-Controller { & $controller record-run -StatePath $state -RunResult pass -EvidencePath $partialEvidence -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config } $false 'ERROR_PARTIAL_RUN' 'partial-run-cannot-complete-flow'
    Assert-Controller { & $controller record-run -StatePath $state -RunResult pass -EvidencePath $evidence -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config }
    $beforeResultGrant = Get-Content $state -Raw | ConvertFrom-Json
    Write-Grant $grantPath 'sample-change' 'execution' 'result' $implementationRevision $sutRevision $config
    Assert-Controller { & $controller grant-authorization -StatePath $state -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -Authorization result -ReportPath $grantPath }
    $afterResultGrant = Get-Content $state -Raw | ConvertFrom-Json
    if (($beforeResultGrant.runs | ConvertTo-Json -Depth 16) -ne ($afterResultGrant.runs | ConvertTo-Json -Depth 16) -or $beforeResultGrant.phase -ne $afterResultGrant.phase) { throw 'result authorization altered recorded run or phase' }
    Write-VerifierReport $resultReport 'result' 'verifier-a' $implementationRevision $sutRevision $harness $config
    Assert-Controller { & $controller record-verifier -StatePath $state -VerifyMode result -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath $resultReport -VerifierId verifier-a }
    $final = Get-Content $state -Raw | ConvertFrom-Json
    if ($final.phase -ne 'TEST_RESULT_VERIFIED' -or $final.runs[0].testRevision -ne $implementationRevision) { throw 'downstream lifecycle did not bind accepted test revision' }
    if ((Get-Content $state -Raw) -match 'verification passed|password|token|connectionstring') { throw 'unsafe verifier data entered state' }
    Assert-Controller { & $controller start-run -StatePath $state -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config } $false 'ERROR_RUN_DUPLICATE' 'duplicate-run-after-result'
    Assert-Controller { & $controller start-run -StatePath $state -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint wrong-config } $false 'ERROR_CONFIGURATION_DRIFT' 'runner-configuration-drift'
    $uncertifiedState = Join-Path $root 'uncertified-state.json'
    Assert-Controller { & $controller initialize -StatePath $uncertifiedState -ChangeName uncertified -SystemTestRepo $system -SutRepo $sut -TestBaselineRevision $fixture.baseline -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision unknown-harness -HarnessRoot $harnessRoot -HarnessCertificationPath $harnessCertification -ConfigurationFingerprint $config -Authorization result } $false 'ERROR_HARNESS_UNCERTIFIED' 'uncertified-harness-revision'

    # Authorization and revision-lock negatives.
    $ceiling = New-LeasedCase 'ceiling' 'ceiling-change' 'design'
    Assert-Controller { & $controller record-verifier -StatePath $ceiling.state -VerifyMode implementation -TestRevision $ceiling.fixture.design -SutRevision $ceiling.sutRevision -HarnessRevision $ceiling.harness -ConfigurationFingerprint $ceiling.config -ReportPath $implementationReport -VerifierId verifier-a } $false 'ERROR_AUTHORIZATION' 'authorization-ceiling'

    $noRevision = New-LeasedCase 'no-revision'
    $emptyDiff = Get-DiffFixture $noRevision.repo $noRevision.fixture.design $noRevision.fixture.design
    $noScope = Join-Path $root 'no-revision-scope.json'; $noResult = Join-Path $root 'no-revision-result.json'
    @{ result='PASS'; baselineRevision=$noRevision.fixture.design; currentRevision=$noRevision.fixture.design; repository=$noRevision.repo; changedFiles=@(); diffHash=$emptyDiff.diffHash } | ConvertTo-Json | Set-Content $noScope -Encoding utf8
    @{ result='PASS'; testRevision=$noRevision.fixture.design; implementationBaseRevision=$noRevision.fixture.design } | ConvertTo-Json | Set-Content $noResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $noRevision.state -ProposedTestRevision $noRevision.fixture.design -SutRevision $noRevision.sutRevision -HarnessRevision $noRevision.harness -ConfigurationFingerprint $noRevision.config -ReportPath $noResult -ScopeGuardReportPath $noScope } $false 'ERROR_NO_IMPLEMENTATION_REVISION' 'no-new-revision'

    $notHead = New-LeasedCase 'not-head'
    $first = Commit-Implementation $notHead.repo 'sample-change'; $second = Commit-Implementation $notHead.repo 'sample-change' $false 'test-2.java'; $notHeadDiff = Get-DiffFixture $notHead.repo $notHead.fixture.design $first
    $notHeadScope = Join-Path $root 'not-head-scope.json'; $notHeadResult = Join-Path $root 'not-head-result.json'
    @{ result='PASS'; baselineRevision=$notHead.fixture.design; currentRevision=$first; repository=$notHead.repo; changedFiles=$notHeadDiff.changedFiles; diffHash=$notHeadDiff.diffHash } | ConvertTo-Json | Set-Content $notHeadScope -Encoding utf8
    @{ result='PASS'; testRevision=$first; implementationBaseRevision=$notHead.fixture.design } | ConvertTo-Json | Set-Content $notHeadResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $notHead.state -ProposedTestRevision $first -SutRevision $notHead.sutRevision -HarnessRevision $notHead.harness -ConfigurationFingerprint $notHead.config -ReportPath $notHeadResult -ScopeGuardReportPath $notHeadScope } $false 'ERROR_REVISION_DRIFT' 'proposed-not-head'

    $nonDesc = New-LeasedCase 'non-descendant'; Invoke-Git $nonDesc.repo @('checkout', '--quiet', $nonDesc.fixture.baseline) | Out-Null; Set-Content (Join-Path $nonDesc.repo 'unrelated.txt') 'unrelated' -Encoding utf8; Invoke-Git $nonDesc.repo @('add', '.') | Out-Null; Invoke-Git $nonDesc.repo @('commit', '--quiet', '-m', 'unrelated') | Out-Null; $unrelated = (Invoke-Git $nonDesc.repo @('rev-parse', 'HEAD') | Select-Object -First 1).Trim()
    $nonDiff = Get-DiffFixture $nonDesc.repo $nonDesc.fixture.design $unrelated
    $nonScope = Join-Path $root 'non-desc-scope.json'; $nonResult = Join-Path $root 'non-desc-result.json'
    @{ result='PASS'; baselineRevision=$nonDesc.fixture.design; currentRevision=$unrelated; repository=$nonDesc.repo; changedFiles=$nonDiff.changedFiles; diffHash=$nonDiff.diffHash } | ConvertTo-Json | Set-Content $nonScope -Encoding utf8
    @{ result='PASS'; testRevision=$unrelated; implementationBaseRevision=$nonDesc.fixture.design } | ConvertTo-Json | Set-Content $nonResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $nonDesc.state -ProposedTestRevision $unrelated -SutRevision $nonDesc.sutRevision -HarnessRevision $nonDesc.harness -ConfigurationFingerprint $nonDesc.config -ReportPath $nonResult -ScopeGuardReportPath $nonScope } $false 'ERROR_REVISION_ANCESTRY' 'non-descendant'

    foreach ($kind in @('unstaged','staged','untracked')) {
        $dirty = New-LeasedCase "dirty-$kind"; $dirtyRevision = Commit-Implementation $dirty.repo 'sample-change'; $dirtyDiff = Get-DiffFixture $dirty.repo $dirty.fixture.design $dirtyRevision
        if ($kind -eq 'unstaged') { Add-Content (Join-Path $dirty.repo 'changes/sample-change/test.java') 'dirty' }
        elseif ($kind -eq 'staged') { Set-Content (Join-Path $dirty.repo 'changes/sample-change/staged.java') 'staged' -Encoding utf8; Invoke-Git $dirty.repo @('add', '.') | Out-Null }
        else { Set-Content (Join-Path $dirty.repo 'untracked.txt') 'untracked' -Encoding utf8 }
        $dirtyScope = Join-Path $root "$kind-scope.json"; $dirtyResult = Join-Path $root "$kind-result.json"
        @{ result='PASS'; baselineRevision=$dirty.fixture.design; currentRevision=$dirtyRevision; repository=$dirty.repo; changedFiles=$dirtyDiff.changedFiles; diffHash=$dirtyDiff.diffHash } | ConvertTo-Json | Set-Content $dirtyScope -Encoding utf8
        @{ result='PASS'; testRevision=$dirtyRevision; implementationBaseRevision=$dirty.fixture.design } | ConvertTo-Json | Set-Content $dirtyResult -Encoding utf8
        Assert-Controller { & $controller accept-result -StatePath $dirty.state -ProposedTestRevision $dirtyRevision -SutRevision $dirty.sutRevision -HarnessRevision $dirty.harness -ConfigurationFingerprint $dirty.config -ReportPath $dirtyResult -ScopeGuardReportPath $dirtyScope } $false 'ERROR_SCOPE_WORKTREE_DIRTY' "dirty-$kind"
    }

    $out = New-LeasedCase 'out-of-scope'; $outRevision = Commit-Implementation $out.repo 'sample-change' $true; $outDiff = Get-DiffFixture $out.repo $out.fixture.design $outRevision; $outScope = Join-Path $root 'out-scope.json'; $outResult = Join-Path $root 'out-result.json'
    @{ result='PASS'; baselineRevision=$out.fixture.design; currentRevision=$outRevision; repository=$out.repo; changedFiles=$outDiff.changedFiles; diffHash=$outDiff.diffHash } | ConvertTo-Json | Set-Content $outScope -Encoding utf8
    @{ result='PASS'; testRevision=$outRevision; implementationBaseRevision=$out.fixture.design } | ConvertTo-Json | Set-Content $outResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $out.state -ProposedTestRevision $outRevision -SutRevision $out.sutRevision -HarnessRevision $out.harness -ConfigurationFingerprint $out.config -ReportPath $outResult -ScopeGuardReportPath $outScope } $false 'ERROR_SCOPE' 'out-of-scope-diff'

    $fake = New-LeasedCase 'fake-scope'; $fakeRevision = Commit-Implementation $fake.repo 'sample-change'; $fakeDiff = Get-DiffFixture $fake.repo $fake.fixture.design $fakeRevision; $fakeScope = Join-Path $root 'fake-scope.json'; $fakeResult = Join-Path $root 'fake-result.json'
    @{ result='PASS'; scopePass=$true } | ConvertTo-Json | Set-Content $fakeScope -Encoding utf8; @{ result='PASS'; testRevision=$fakeRevision; implementationBaseRevision=$fake.fixture.design } | ConvertTo-Json | Set-Content $fakeResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $fake.state -ProposedTestRevision $fakeRevision -SutRevision $fake.sutRevision -HarnessRevision $fake.harness -ConfigurationFingerprint $fake.config -ReportPath $fakeResult -ScopeGuardReportPath $fakeScope } $false 'ERROR_SCOPE' 'forged-scope-pass'
    @{ result='PASS'; baselineRevision=$fake.fixture.design; currentRevision=$fakeRevision; repository=$fake.repo; changedFiles=$fakeDiff.changedFiles; diffHash=('0' * 64) } | ConvertTo-Json | Set-Content $fakeScope -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $fake.state -ProposedTestRevision $fakeRevision -SutRevision $fake.sutRevision -HarnessRevision $fake.harness -ConfigurationFingerprint $fake.config -ReportPath $fakeResult -ScopeGuardReportPath $fakeScope } $false 'ERROR_SCOPE_DIFF_HASH' 'diff-hash-mismatch'

    $sutDrift = New-LeasedCase 'sut-drift'; Set-Content (Join-Path $sutDrift.sut 'drift.txt') 'drift' -Encoding utf8; Invoke-Git $sutDrift.sut @('add', '.') | Out-Null; Invoke-Git $sutDrift.sut @('commit', '--quiet', '-m', 'sut drift') | Out-Null
    Assert-Controller { & $controller issue-lease -StatePath $sutDrift.state -TestRevision $sutDrift.fixture.design -SutRevision $sutDrift.sutRevision -HarnessRevision $sutDrift.harness -ConfigurationFingerprint $sutDrift.config -Role test-implementer -AgentId agent-a } $false 'ERROR_REVISION_DRIFT' 'sut-head-drift'

    $secretRepo = Join-Path $root 'secret-system'; $secretSut = Join-Path $root 'secret-sut'; $secretFixture = New-GitFixture $secretRepo 'safe-change'; $secretSutFixture = New-GitFixture $secretSut 'safe-sut-change'; $secretState = Join-Path $root 'secret-state.json'; $secretReport = Join-Path $root 'verifier-input.json'; Write-VerifierReport $secretReport 'design' 'verifier-a' $secretFixture.design $secretSutFixture.design $harness $config 'password=must-not-enter-state'; Assert-Controller { & $controller initialize -StatePath $secretState -ChangeName safe-change -SystemTestRepo $secretRepo -SutRepo $secretSut -TestBaselineRevision $secretFixture.baseline -TestRevision $secretFixture.design -SutRevision $secretSutFixture.design -HarnessRevision $harness -HarnessRoot $harnessRoot -HarnessCertificationPath $harnessCertification -ConfigurationFingerprint $config -Authorization design }; Assert-Controller { & $controller record-verifier -StatePath $secretState -VerifyMode design -TestRevision $secretFixture.design -SutRevision $secretSutFixture.design -HarnessRevision $harness -ConfigurationFingerprint $config -ReportPath $secretReport -VerifierId verifier-a } $false 'ERROR_SECRET_INPUT' 'secret-summary'
    $secretText = Get-Content $secretState -Raw; if ($secretText -match '(?i)password|token|connectionstring') { throw 'secret appeared in state' }

    $expired = New-LeasedCase 'expired' 'expired-change' 'result' -1; $expiredLease = (Get-Content $expired.state -Raw | ConvertFrom-Json).leases[0]
    Assert-Controller { & $controller validate-lease -StatePath $expired.state -LeaseId $expiredLease.leaseId -AgentId agent-a -Role test-implementer -Capabilities read -TargetPath (Join-Path $expired.repo 'changes/expired-change/test.java') } $false 'ERROR_LEASE_INVALID' 'expired-lease'

    # A real runner failure must become terminal BLOCKED for the current revision.
    $runFail = New-LeasedCase 'runner-fail' 'runner-fail-change'; $runFailRevision = Commit-Implementation $runFail.repo 'runner-fail-change'; $runFailDiff = Get-DiffFixture $runFail.repo $runFail.fixture.design $runFailRevision
    $runFailScope = Join-Path $root 'runner-fail-scope.json'; $runFailResult = Join-Path $root 'runner-fail-implementation.json'; $runFailImplementationReport = Join-Path $root 'runner-fail-verify-implementation.json'; $runFailEnvironmentReport = Join-Path $root 'runner-fail-verify-environment.json'; $runFailResultReport = Join-Path $root 'runner-fail-verify-result.json'; $runFailEvidence = Join-Path $root 'runner-fail-evidence'; New-Item -ItemType Directory -Path $runFailEvidence -Force | Out-Null
    @{ result='PASS'; baselineRevision=$runFail.fixture.design; currentRevision=$runFailRevision; repository=$runFail.repo; changedFiles=$runFailDiff.changedFiles; diffHash=$runFailDiff.diffHash } | ConvertTo-Json | Set-Content $runFailScope -Encoding utf8
    @{ result='PASS'; testRevision=$runFailRevision; implementationBaseRevision=$runFail.fixture.design } | ConvertTo-Json | Set-Content $runFailResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $runFail.state -ProposedTestRevision $runFailRevision -SutRevision $runFail.sutRevision -HarnessRevision $runFail.harness -ConfigurationFingerprint $runFail.config -ReportPath $runFailResult -ScopeGuardReportPath $runFailScope }
    Write-VerifierReport $runFailImplementationReport 'implementation' 'verifier-a' $runFailRevision $runFail.sutRevision $runFail.harness $runFail.config 'implementation passed' $runFail.fixture.design
    Assert-Controller { & $controller record-verifier -StatePath $runFail.state -VerifyMode implementation -TestRevision $runFailRevision -SutRevision $runFail.sutRevision -HarnessRevision $runFail.harness -ConfigurationFingerprint $runFail.config -ReportPath $runFailImplementationReport -VerifierId verifier-a }
    Write-VerifierReport $runFailEnvironmentReport 'environment' 'verifier-a' $runFailRevision $runFail.sutRevision $runFail.harness $runFail.config
    Assert-Controller { & $controller record-verifier -StatePath $runFail.state -VerifyMode environment -TestRevision $runFailRevision -SutRevision $runFail.sutRevision -HarnessRevision $runFail.harness -ConfigurationFingerprint $runFail.config -ReportPath $runFailEnvironmentReport -VerifierId verifier-a }
    Assert-Controller { & $controller next -StatePath $runFail.state } $true 'next: RUN_ONCE' 'next-before-run'
    Assert-Controller { & $controller start-run -StatePath $runFail.state -TestRevision $runFailRevision -SutRevision $runFail.sutRevision -HarnessRevision $runFail.harness -ConfigurationFingerprint $runFail.config }
    Assert-Controller { & $controller next -StatePath $runFail.state } $true 'next: AWAIT_RUN_RESULT' 'next-during-run'
    Assert-Controller { & $controller record-run -StatePath $runFail.state -RunResult fail -EvidencePath $runFailEvidence -TestRevision $runFailRevision -SutRevision $runFail.sutRevision -HarnessRevision $runFail.harness -ConfigurationFingerprint $runFail.config }
    Assert-Controller { & $controller next -StatePath $runFail.state } $true 'next: BLOCKED' 'next-after-run-fail'
    Write-VerifierReport $runFailResultReport 'result' 'verifier-a' $runFailRevision $runFail.sutRevision $runFail.harness $runFail.config
    Assert-Controller { & $controller record-verifier -StatePath $runFail.state -VerifyMode result -TestRevision $runFailRevision -SutRevision $runFail.sutRevision -HarnessRevision $runFail.harness -ConfigurationFingerprint $runFail.config -ReportPath $runFailResultReport -VerifierId verifier-a } $false 'ERROR_VERIFIER_REVISION' 'result-after-run-fail'
    Assert-Controller { & $controller start-run -StatePath $runFail.state -TestRevision $runFailRevision -SutRevision $runFail.sutRevision -HarnessRevision $runFail.harness -ConfigurationFingerprint $runFail.config } $false 'ERROR_RUN_DUPLICATE' 'rerun-after-run-fail'

    # A cleaned TEST_HARNESS failure may move to a new certified harness-only revision and must re-enter implementation verification.
    $retryHarness = Join-Path $root 'retry harness'
    Copy-Item -LiteralPath $harnessRoot -Destination $retryHarness -Recurse
    Add-Content -LiteralPath (Join-Path $retryHarness 'scripts\system-test.ps1') -Value '# certified harness repair'
    $retrySelfTest = Join-Path $retryHarness 'self-test\invoke-harness-self-test.ps1'
    $retrySelfTestReport = Join-Path $retryHarness 'self-test\retry-self-test.json'
    $retryCertifier = Join-Path $retryHarness 'scripts\harness-certification.ps1'
    $retryCertification = Join-Path $retryHarness 'self-test\retry-certification.json'
    & $retrySelfTest -HarnessRoot $retryHarness -ReportPath $retrySelfTestReport -RuntimeExecutable 'powershell.exe'
    & $retryCertifier certify -HarnessRoot $retryHarness -CertificationPath $retryCertification -SelfTestReport $retrySelfTestReport -HarnessVersion 'controller-retry-test'
    $retryHarnessRevision = (& $retryCertifier revision -HarnessRoot $retryHarness | Select-Object -Last 1).Trim()
    New-Item -ItemType Directory -Path (Join-Path $runFail.repo 'scripts') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $retryHarness 'scripts\system-test.ps1') -Destination (Join-Path $runFail.repo 'scripts\system-test.ps1')
    New-Item -ItemType Directory -Path (Join-Path $runFail.repo 'self-test') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $runFail.repo 'self-test\certification.marker') -Value $retryHarnessRevision -Encoding utf8
    Invoke-Git $runFail.repo @('add', 'scripts', 'self-test') | Out-Null
    Invoke-Git $runFail.repo @('commit', '--quiet', '-m', 'certified harness repair') | Out-Null
    $retryRevision = (Invoke-Git $runFail.repo @('rev-parse', 'HEAD') | Select-Object -First 1).Trim()
    $failedRunnerReport = Join-Path $runFailEvidence 'runner-result.json'
    @{ status='FAIL'; classification='TEST_HARNESS'; cleanup=@{ succeeded=$true; retainedState=$false } } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $failedRunnerReport -Encoding utf8
    Assert-Controller { & $controller retry-harness-failure -StatePath $runFail.state -ProposedTestRevision $retryRevision -SutRevision $runFail.sutRevision -HarnessRevision $retryHarnessRevision -HarnessRoot $retryHarness -HarnessCertificationPath $retryCertification -ConfigurationFingerprint $runFail.config -ReportPath $failedRunnerReport }
    Assert-Controller { & $controller next -StatePath $runFail.state } $true 'next: VERIFY_IMPLEMENTATION' 'next-after-certified-harness-repair'
    $retryState = Get-Content -LiteralPath $runFail.state -Raw | ConvertFrom-Json
    if ($retryState.runs.Count -ne 1 -or $retryState.runs[0].result -ne 'fail' -or $retryState.revisions.test -ne $retryRevision -or $retryState.revisions.harness -ne $retryHarnessRevision) { throw 'harness retry did not preserve failure history or bind new revisions' }

    # A cleaned startup/configuration failure may repair only this change's test infrastructure and must keep SUT/harness/config locked.
    $infraFail = New-LeasedCase 'infra-fail' 'infra-fail-change'; $infraRevision = Commit-Implementation $infraFail.repo 'infra-fail-change'; $infraDiff = Get-DiffFixture $infraFail.repo $infraFail.fixture.design $infraRevision
    $infraScope = Join-Path $root 'infra-fail-scope.json'; $infraResult = Join-Path $root 'infra-fail-implementation.json'; $infraImplementationReport = Join-Path $root 'infra-fail-verify-implementation.json'; $infraEnvironmentReport = Join-Path $root 'infra-fail-verify-environment.json'; $infraEvidence = Join-Path $root 'infra-fail-evidence'; New-Item -ItemType Directory -Path $infraEvidence -Force | Out-Null
    @{ result='PASS'; baselineRevision=$infraFail.fixture.design; currentRevision=$infraRevision; repository=$infraFail.repo; changedFiles=$infraDiff.changedFiles; diffHash=$infraDiff.diffHash } | ConvertTo-Json | Set-Content $infraScope -Encoding utf8
    @{ result='PASS'; testRevision=$infraRevision; implementationBaseRevision=$infraFail.fixture.design } | ConvertTo-Json | Set-Content $infraResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $infraFail.state -ProposedTestRevision $infraRevision -SutRevision $infraFail.sutRevision -HarnessRevision $infraFail.harness -ConfigurationFingerprint $infraFail.config -ReportPath $infraResult -ScopeGuardReportPath $infraScope }
    Write-VerifierReport $infraImplementationReport 'implementation' 'verifier-a' $infraRevision $infraFail.sutRevision $infraFail.harness $infraFail.config
    Assert-Controller { & $controller record-verifier -StatePath $infraFail.state -VerifyMode implementation -TestRevision $infraRevision -SutRevision $infraFail.sutRevision -HarnessRevision $infraFail.harness -ConfigurationFingerprint $infraFail.config -ReportPath $infraImplementationReport -VerifierId verifier-a }
    Write-VerifierReport $infraEnvironmentReport 'environment' 'verifier-a' $infraRevision $infraFail.sutRevision $infraFail.harness $infraFail.config
    Assert-Controller { & $controller record-verifier -StatePath $infraFail.state -VerifyMode environment -TestRevision $infraRevision -SutRevision $infraFail.sutRevision -HarnessRevision $infraFail.harness -ConfigurationFingerprint $infraFail.config -ReportPath $infraEnvironmentReport -VerifierId verifier-a }
    Assert-Controller { & $controller start-run -StatePath $infraFail.state -TestRevision $infraRevision -SutRevision $infraFail.sutRevision -HarnessRevision $infraFail.harness -ConfigurationFingerprint $infraFail.config }
    Assert-Controller { & $controller record-run -StatePath $infraFail.state -RunResult fail -FailureCategory TEST_HARNESS -EvidencePath $infraEvidence -TestRevision $infraRevision -SutRevision $infraFail.sutRevision -HarnessRevision $infraFail.harness -ConfigurationFingerprint $infraFail.config }
    $infraFixtureDir = Join-Path $infraFail.repo 'changes/infra-fail-change/fixtures'; New-Item -ItemType Directory -Path $infraFixtureDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $infraFixtureDir 'local-overlay.yml') -Value 'spring.main.allow-bean-definition-overriding: true' -Encoding utf8
    Invoke-Git $infraFail.repo @('add', '.') | Out-Null; Invoke-Git $infraFail.repo @('commit', '--quiet', '-m', 'repair local test overlay') | Out-Null
    $infraRetryRevision = (Invoke-Git $infraFail.repo @('rev-parse', 'HEAD') | Select-Object -First 1).Trim(); $infraRunnerReport = Join-Path $infraEvidence 'runner-result.json'
    @{ status='FAIL'; classification='TEST_HARNESS'; cleanup=@{ succeeded=$true; retainedState=$false } } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $infraRunnerReport -Encoding utf8
    Assert-Controller { & $controller retry-test-infra-failure -StatePath $infraFail.state -ProposedTestRevision $infraRetryRevision -SutRevision $infraFail.sutRevision -HarnessRevision $infraFail.harness -ConfigurationFingerprint $infraFail.config -ReportPath $infraRunnerReport }
    $infraRetryState = Get-Content -LiteralPath $infraFail.state -Raw | ConvertFrom-Json
    if ($infraRetryState.phase -ne 'TEST_IMPLEMENTED' -or $infraRetryState.revisions.test -ne $infraRetryRevision -or $infraRetryState.scopeVerification.kind -ne 'test-infrastructure-repair') { throw 'test infrastructure retry did not preserve locks and re-enter implementation verification' }

    $atomic = New-LeasedCase 'atomic'; $atomicRevision = Commit-Implementation $atomic.repo 'sample-change'; $atomicDiff = Get-DiffFixture $atomic.repo $atomic.fixture.design $atomicRevision; $atomicScope = Join-Path $root 'atomic-scope.json'; $atomicResult = Join-Path $root 'atomic-result.json'; @{ result='PASS'; baselineRevision=$atomic.fixture.design; currentRevision=$atomicRevision; repository=$atomic.repo; changedFiles=$atomicDiff.changedFiles; diffHash=$atomicDiff.diffHash } | ConvertTo-Json | Set-Content $atomicScope -Encoding utf8; @{ result='PASS'; testRevision=$atomicRevision; implementationBaseRevision=$atomic.fixture.design } | ConvertTo-Json | Set-Content $atomicResult -Encoding utf8
    Assert-Controller { & $controller accept-result -StatePath $atomic.state -ProposedTestRevision $atomicRevision -SutRevision $atomic.sutRevision -HarnessRevision $atomic.harness -ConfigurationFingerprint $atomic.config -ReportPath $atomicResult -ScopeGuardReportPath $atomicScope -SimulateWriteFailure } $false 'ERROR_ATOMIC_WRITE' 'accept-write-failure'
    $atomicBefore = (Get-Content $atomic.state -Raw | ConvertFrom-Json).revisions.test; if ($atomicBefore -ne $atomic.fixture.design) { throw 'failed atomic accept changed state' }

    . (Join-Path $PSScriptRoot 'test-controller-design-authorization.inc.ps1')
    . (Join-Path $PSScriptRoot 'test-controller-scope-review.inc.ps1')
    . (Join-Path $PSScriptRoot 'test-controller-execution.inc.ps1')

    Add-Content -LiteralPath (Join-Path $harnessRoot 'scripts\system-test.ps1') -Value '# mutation invalidates certification'
    Assert-Controller { & $controller start-run -StatePath $state -TestRevision $implementationRevision -SutRevision $sutRevision -HarnessRevision $harness -ConfigurationFingerprint $config } $false 'ERROR_HARNESS_UNCERTIFIED' 'stale-harness-certification'

    # Backup recovery and corrupted-state guard.
    $tampered = Get-Content $state -Raw | ConvertFrom-Json; $tampered.phase = 'TEST_EXECUTING'; $tampered | ConvertTo-Json -Depth 16 | Set-Content $state -Encoding utf8
    Assert-Controller { & $controller status -StatePath $state } $true 'TEST_RESULT_VERIFIED' 'backup-recovery'
    $backupPath = Get-FlowArtifactPath $state backup
    Set-Content $state '{ bad json' -Encoding utf8; Set-Content $backupPath '{ bad backup' -Encoding utf8
    Assert-Controller { & $controller status -StatePath $state } $false 'ERROR_STATE_CORRUPT' 'corrupt-state'
    Write-Output 'flow-test-controller tests passed'
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
