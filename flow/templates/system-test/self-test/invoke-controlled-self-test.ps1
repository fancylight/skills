[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)] [string]$HarnessRoot,
    [Parameter(Mandatory=$true)] [string]$ControlPlaneRoot,
    [Parameter(Mandatory=$true)] [string]$CertificationPath,
    [string]$ReportPath='',
    [string]$ArtifactRoot='',
    [string]$RuntimeExecutable='powershell.exe'
)
$ErrorActionPreference='Stop'
$HarnessRoot=(Resolve-Path $HarnessRoot).Path
$ControlPlaneRoot=(Resolve-Path $ControlPlaneRoot).Path
$temporary=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')+'\'
if (-not $HarnessRoot.StartsWith($temporary,[StringComparison]::OrdinalIgnoreCase) -or (Test-Path (Join-Path $HarnessRoot '.git'))) { throw 'Use an isolated temporary copy of the target harness' }
if (-not $ReportPath) { $ReportPath=Join-Path $HarnessRoot 'self-test/controlled-self-test.json' }
. (Join-Path $HarnessRoot 'scripts/test-runtime-contract.ps1')
. (Join-Path $HarnessRoot 'self-test/controlled-fixture.ps1')
$root=Join-Path ([IO.Path]::GetTempPath()) ('flow-controlled-'+[guid]::NewGuid().ToString('N'))
$resolver=Join-Path $ControlPlaneRoot 'resolve-test-environment.ps1'
$controller=Join-Path $ControlPlaneRoot 'flow-test-controller.ps1'
$facade=Join-Path $ControlPlaneRoot 'flow-test.ps1'
if (-not $ArtifactRoot) { $ArtifactRoot=Join-Path $HarnessRoot ('self-test/controlled-artifacts-'+[guid]::NewGuid().ToString('N')) }
$artifactRoot=[IO.Path]::GetFullPath($ArtifactRoot)
if (-not $artifactRoot.StartsWith($HarnessRoot.TrimEnd('\','/')+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Controlled evidence must remain inside the isolated harness' }
[void][IO.Directory]::CreateDirectory($artifactRoot)
$certifier=Join-Path $HarnessRoot 'scripts/harness-certification.ps1'
& $certifier verify -HarnessRoot $HarnessRoot -CertificationPath $CertificationPath | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Legacy certification must pass first' }
$revision=(& $certifier revision -HarnessRoot $HarnessRoot | Select-Object -Last 1).Trim()
$controlPlaneFiles=@(Get-TestControlPlaneFiles $ControlPlaneRoot)
$checks=@(); $sequence=0; $completed=$false
function Invoke-Checked([string]$Script,[string[]]$Tokens,[bool]$Expected=$true) {
    $script:sequence++
    $out=Join-Path $artifactRoot ("call-$sequence.log")
    $old=$ErrorActionPreference; $ErrorActionPreference='Continue'
    try { $lines=@(& $RuntimeExecutable -NoProfile -ExecutionPolicy Bypass -File $Script @Tokens 2>&1); $code=$LASTEXITCODE }
    finally { $ErrorActionPreference=$old }
    [IO.File]::WriteAllText($out,($lines -join "`n"),[Text.UTF8Encoding]::new($false))
    if (($code -eq 0) -ne $Expected) { throw "Controlled call failed: $Script $($Tokens -join ' '); see $out" }
    return ($lines -join "`n")
}
function Assert-Proof([bool]$Condition,[string]$Id) {
    if (-not $Condition) { throw "Controlled assertion failed: $Id" }
    $script:checks+=@{id=$Id;result='PASS'}
}
$savedRoot=$env:FLOW_CONTROLLED_CERTIFICATION_ROOT; $savedToken=$env:FLOW_CONTROLLED_CERTIFICATION_TOKEN
try {
    $legacyRejected=$false
    try { Assert-TestControlledCapability ([pscustomobject]@{changeName='legacy';harnessCertification=@{root=$HarnessRoot;path=$CertificationPath}}) '' $ControlPlaneRoot }
    catch { $legacyRejected=$_.Exception.Message -match 'HARNESS_UPGRADE_REQUIRED' }
    Assert-Proof $legacyRejected 'legacy-capability-rejection'
    foreach ($variant in @('selected','missing-readiness')) {
        $fixture=New-Fixture $variant
        foreach ($item in Get-ChildItem $HarnessRoot -Force) { Copy-Item -LiteralPath $item.FullName -Destination $fixture.testRepo -Recurse -Force }
        $change='__flow_controlled_certification__'
        $changeRoot=Join-Path $fixture.testRepo "changes/$change"
        $manifestPath=Join-Path $changeRoot 'manifest.yaml'
        $manifest=Get-Content (Join-Path $changeRoot 'manifest.json') -Raw | ConvertFrom-Json
        $manifest.harness.revision=$revision
        $manifest | Add-Member testAuthorization @{ceiling='execution';grantedBy='user'}
        $manifest | Add-Member testCasesContract @{path='contract.json'}
        $manifest.runner.command=@('powershell.exe','-NoProfile','-File','scripts/run-selected.ps1','-Filter','${FLOW_TEST_FILTER}','-ReportDirectory','${FLOW_TEST_REPORT_DIR}')
        $startPath=Join-Path $fixture.testRepo 'config/services/sample-sut/start-system-test.ps1'
        $start=Get-Content $startPath -Raw
        $start=$start.Replace("[ValidateSet('provider','sut')]", "[switch]`$ValidateOnly,`n    [ValidateSet('provider','sut')]")
        $start=$start.Replace("`$ErrorActionPreference = 'Stop'", "`$ErrorActionPreference = 'Stop'`nif (`$ValidateOnly) { exit 0 }")
        Set-Content $startPath $start -Encoding utf8
        $suite=@'
param([string]$Filter,[string]$ReportDirectory)
$ErrorActionPreference='Stop'
if ($Filter -ne 'example.ControlledTest#first') { throw 'wrong selection' }
[void][IO.Directory]::CreateDirectory($ReportDirectory)
Add-Content (Join-Path $env:FLOW_TEST_EVIDENCE_DIR 'input-count.txt') 'one synthetic input'
@{deadline=$env:FLOW_EXECUTION_DEADLINE;runId=$env:FLOW_RUN_ID;scenarioIds=$env:FLOW_SCENARIO_IDS} | ConvertTo-Json | Set-Content (Join-Path $env:FLOW_TEST_EVIDENCE_DIR 'observed.json')
Set-Content (Join-Path $ReportDirectory 'TEST-example.ControlledTest.xml') '<testsuite><testcase classname="example.ControlledTest" name="first" /></testsuite>'
'@
        Set-Content (Join-Path $fixture.testRepo 'scripts/run-selected.ps1') $suite -Encoding utf8
        if ($variant -eq 'missing-readiness') {
            $manifest.fixtureSchema=@(@{id='required-table';engine='mysql';database='fixture';table='required_table';columns=@('id');uniqueConstraints=@();dataSource=@{application='sample-sut';propertyPrefix='fixture'};source=@{sut='sample-sut';paths=@('README.md')};fixtureSource='scripts/run-selected.ps1'})
            $manifest.runner | Add-Member prepare @('powershell.exe','-NoProfile','-File','scripts/prepare-fixture.ps1')
            $prepare=@'
$resolved=Get-Content $env:FLOW_RESOLVED_MANIFEST -Raw | ConvertFrom-Json
@{schemaVersion=1;mode='runtime-readiness';result='PASS';configurationFingerprint=$resolved.configurationFingerprint;executionContractHash=$resolved.executionContractHash;runId=$env:FLOW_RUN_ID;scenarioIds=@($env:FLOW_SCENARIO_IDS.Split(','));checks=@()} | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $env:FLOW_TEST_EVIDENCE_DIR 'preparation-report.json')
exit 0
'@
            Set-Content (Join-Path $fixture.testRepo 'scripts/prepare-fixture.ps1') $prepare -Encoding utf8
        }
        Write-Json $manifestPath $manifest
        $caseYaml="schemaVersion: 1`nscenarios:`n"
        foreach ($id in @('first','second')) {
            $caseYaml+=@"
  - id: $id
    acceptance: AC-1
    required: true
    suite: api
    integration: Y
    testClass: example.ControlledTest
    testMethod: $id
    reportClass: example.ControlledTest
    filter: example.ControlledTest#$id
    externalEvidence: []
    setup:
      fixtures: [loopback]
    action:
      method: POST
      path: /synthetic
    assertions:
      response: [selected-completes]
      database: [no-storage]
      sideEffects: [selected-only]
    cleanup: [owned-processes]
    observability:
      correlationField: X-Test-Scenario
      allowedEvidence: [runtime-result.json]

"@
        }
        Set-Content (Join-Path $changeRoot 'test-cases.yaml') $caseYaml -Encoding utf8
        Set-Content (Join-Path $changeRoot 'test-plan.md') "# Isolated framework certification`n<!-- FLOW_TEST_CASES_GENERATED:START -->`n<!-- FLOW_TEST_CASES_GENERATED:END -->" -Encoding utf8
        $javaRoot=Join-Path $fixture.testRepo 'backend-tests/src/test/java/example'
        [void][IO.Directory]::CreateDirectory($javaRoot)
        Set-Content (Join-Path $javaRoot 'ControlledTest.java') 'package example; public class ControlledTest { @Test @TestScenarioId("first") void first() {} @Test @TestScenarioId("second") void second() {} }' -Encoding utf8
        $baseline=Commit-All $fixture.testRepo 'isolated controlled fixture'
        $null=Invoke-Checked (Join-Path $ControlPlaneRoot 'validate-test-cases.ps1') @('-TestCasesPath',"$changeRoot/test-cases.yaml",'-CanonicalRevision',$baseline,'-ManifestPath',$manifestPath,'-DerivedContractPath',"$changeRoot/contract.json",'-TestPlanPath',"$changeRoot/test-plan.md",'-Generate')
        [void](Commit-All $fixture.testRepo 'generated selection contract')
        $null=Invoke-Checked $resolver @('-OrchRoot',$fixture.orch,'-SystemTestRepo',$fixture.testRepo,'-ManifestPath',$manifestPath,'-OutputPath',$fixture.resolved)
        $head=Commit-All $fixture.testRepo 'locked runtime contract'
        $resolved=Get-Content $fixture.resolved -Raw | ConvertFrom-Json
        $sut=Join-Path $fixture.orch 'sample-sut'; $sutHead=(& git -C $sut rev-parse HEAD).Trim()
        $statePath=Join-Path $fixture.orch 'automation-state.json'
        $certRelative=[IO.Path]::GetFullPath($CertificationPath).Substring($HarnessRoot.Length+1)
        $fixtureCert=Join-Path $fixture.testRepo $certRelative
        $grantPath=Join-Path $fixture.orch 'grant.json'
        Write-Json $grantPath @{schemaVersion=1;grantedBy='user';requestRef='isolated-certification';requestText='Run only local framework fixtures';changeName=$change;previousCeiling='none';ceiling='execution';testRevision=$head;sutRevision=$sutHead;harnessRevision=$revision;configurationFingerprint=$resolved.configurationFingerprint}
        $null=Invoke-Checked $controller @('initialize','-StatePath',$statePath,'-ReportPath',$grantPath,'-ChangeName',$change,'-SystemTestRepo',$fixture.testRepo,'-SutRepo',$sut,'-TestBaselineRevision',$baseline,'-TestRevision',$head,'-SutRevision',$sutHead,'-HarnessRevision',$revision,'-HarnessRoot',$fixture.testRepo,'-HarnessCertificationPath',$fixtureCert,'-ConfigurationFingerprint',$resolved.configurationFingerprint,'-Authorization','execution')
        $env:FLOW_CONTROLLED_CERTIFICATION_ROOT=$root
        $env:FLOW_CONTROLLED_CERTIFICATION_TOKEN=[guid]::NewGuid().ToString('N')
        Write-Json (Join-Path $root '.controlled-certification.json') @{tokenSha256=(Get-ReadinessHash $env:FLOW_CONTROLLED_CERTIFICATION_TOKEN);statePath=$statePath}
        $null=Invoke-Checked $facade @('prepare','-StatePath',$statePath,'-ScenarioIds','first')
        $state=Get-Content $statePath -Raw | ConvertFrom-Json
        $deadline=$state.execution.deadlineUtc
        $review=@{bindingKey=$state.execution.key;scenarioIds=@('first');review='self';reviewer='controlled-fixture';result='PASS';counterexample='The second method must not be selected';waitCondition='selected XML exists';estimatedSeconds=15}
        foreach ($gate in @('design','implementation','environment')) { $review[$gate]=@{result='PASS';summary='Isolated framework fixture, not business acceptance';evidencePaths=@("$changeRoot/test-cases.yaml")} }
        $reviewPath=Join-Path $fixture.orch 'review.json'; Write-Json $reviewPath $review
        if ($variant -eq 'selected') {
            $identity=Invoke-Checked (Join-Path $fixture.testRepo 'scripts/system-test.ps1') @('run','-Change',$change,'-ExecutionMode','orchestrated','-ScenarioIds','first','-HarnessCertificationPath',$fixtureCert) $false
            Assert-Proof ($identity -match 'ORCHESTRATED|registered|controller|FLOW_EXECUTION') 'identity-rejection'
        }
        $null=Invoke-Checked $facade @('advance','-StatePath',$statePath,'-ReviewPath',$reviewPath) ($variant -eq 'selected')
        $state=Get-Content $statePath -Raw | ConvertFrom-Json
        $run=@($state.runs)[-1]
        $receipt=Get-Content $run.evidence.path -Raw | ConvertFrom-Json
        $runtime=Get-Content $receipt.counts.raw -Raw | ConvertFrom-Json
        $evidenceDir=Split-Path -Parent $receipt.counts.raw
        if ($variant -eq 'selected') {
            Assert-Proof ($receipt.status -eq 'PASS' -and $receipt.counts.passed -eq 1 -and -not $receipt.fullSuite -and $receipt.scenarioIds[0] -eq 'first') 'facade-selected-run'
            $observed=Get-Content (Join-Path $evidenceDir 'observed.json') -Raw | ConvertFrom-Json
            Assert-Proof ($observed.deadline -eq $deadline -and $state.execution.deadlineUtc -eq $deadline -and $observed.runId -eq $receipt.runId) 'deadline-propagation'
            Assert-Proof (-not $state.activeRun -and $run.runId -eq $receipt.flowRunId -and $run.result -eq 'pass') 'result-reconciliation'
            $null=Invoke-Checked $facade @('advance','-StatePath',$statePath) $false
            $after=Get-Content $statePath -Raw | ConvertFrom-Json
            Assert-Proof (@(Get-Content (Join-Path $evidenceDir 'input-count.txt')).Count -eq 1 -and $after.execution.deadlineUtc -eq $deadline -and $after.runs.Count -eq 1) 'repeat-no-input'
            Assert-Proof ($receipt.cleanup.succeeded -and -not $receipt.cleanup.retainedState -and (Test-PortAvailable $fixture.providerPort) -and (Test-PortAvailable $fixture.sutPort)) 'cleanup-owned'
        } else {
            Assert-Proof ($receipt.status -ne 'PASS' -and $receipt.classification -eq 'TEST_HARNESS' -and -not (Test-Path (Join-Path $evidenceDir 'input-count.txt')) -and @($runtime.steps | Where-Object phase -eq 'sut-start').Count -eq 0) 'readiness-before-sut'
        }
        Copy-Item -LiteralPath $evidenceDir -Destination (Join-Path $artifactRoot $variant) -Recurse -Force
        Copy-Item -LiteralPath $statePath -Destination (Join-Path $artifactRoot "$variant-state.json") -Force
    }
    $runtimeVersion=(& $RuntimeExecutable -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' | Select-Object -Last 1).Trim()
    if (($controlPlaneFiles | ConvertTo-Json -Compress) -ne (@(Get-TestControlPlaneFiles $ControlPlaneRoot) | ConvertTo-Json -Compress)) { throw 'Control plane changed during certification; repeat against a stable revision' }
    $inventory=@(Get-ChildItem $artifactRoot -Recurse -File | ForEach-Object { @{path=$_.FullName.Substring($HarnessRoot.Length+1).Replace('\','/');sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()} })
    Write-Json $ReportPath @{schemaVersion=1;result='PASS';capabilities=@('orchestrated-readiness-v1');harnessRevision=$revision;runtime=@{executable=$RuntimeExecutable;version=$runtimeVersion;runnerFileVersion=(Get-Item (Get-Command powershell.exe).Source).VersionInfo.FileVersion};controlPlaneFiles=$controlPlaneFiles;checks=$checks;evidence=$inventory}
    $completed=$true
    Write-Output '[CONTROLLED_HARNESS_SELF_TEST] PASS'
} finally {
    $env:FLOW_CONTROLLED_CERTIFICATION_ROOT=$savedRoot; $env:FLOW_CONTROLLED_CERTIFICATION_TOKEN=$savedToken
    # Retain the isolated fixture on failure for diagnosis. Never remove business repositories.
    if ($completed) {
        if ([IO.Path]::GetFullPath($root).StartsWith($temporary,[StringComparison]::OrdinalIgnoreCase)) { Remove-Item -LiteralPath $root -Recurse -Force }
    } else { Write-Output "controlled fixture: $root" }
}
