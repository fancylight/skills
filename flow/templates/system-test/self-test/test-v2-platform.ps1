param([string]$ReportPath = '')
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$temp = Join-Path ([IO.Path]::GetTempPath()) ('flow-v2-test-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path (Join-Path $temp 'scripts') -Force)
$change = 'isolated-v2-contract'
$changeRoot = Join-Path $temp "changes/$change"
[void](New-Item -ItemType Directory -Path $changeRoot -Force)
function Write-Text($Path, $Text) {
    [void](New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force)
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}
foreach ($name in @('system-test.ps1','test-runtime-contract.ps1','test-readiness-contract.ps1')) {
    Copy-Item -LiteralPath (Join-Path $repo "scripts/$name") -Destination (Join-Path $temp "scripts/$name")
}
Write-Text (Join-Path $temp 'scripts/harness-certification.ps1') 'param($Command,$HarnessRoot,$CertificationPath); exit 0'
# This child only generates fixture reports; it never starts a service or contacts middleware.
$stub = @'
param($Command,$ResolvedManifestPath,$ExpectedFingerprint,$OutputPath,$StatePath,$SuiteTimeoutMs)
$mode=$env:FLOW_V2_FIXTURE_MODE
if ($SuiteTimeoutMs -ne 600000 -and $SuiteTimeoutMs -ne 1800000) { throw 'Timeout forwarding missing' }
if ($mode -eq 'timeout' -and $SuiteTimeoutMs -ne 1800000) { throw 'Explicit timeout not forwarded' }
if($mode -ne 'missing') {
  $xml='<testsuite><testcase classname="Fixture" name="one"/><testcase classname="Fixture" name="two"/></testsuite>'
  if($mode -eq 'skip'){$xml=$xml.Replace('name="two"/>','name="two"><skipped/></testcase>')}
  if($mode -eq 'fail'){$xml=$xml.Replace('name="two"/>','name="two"><failure message="fixture"/></testcase>')}
  if($mode -eq 'partial'){$xml='<testsuite><testcase classname="Fixture" name="one"/></testsuite>'}
  New-Item -ItemType Directory -Path $env:FLOW_TEST_REPORT_DIR -Force | Out-Null
  [IO.File]::WriteAllText((Join-Path $env:FLOW_TEST_REPORT_DIR 'TEST-Fixture.xml'),$xml)
}
[IO.File]::WriteAllText($OutputPath,'{"result":"PASS","failureCategory":"NONE","steps":[{"stepId":"cleanup-test-suite"}]}')
exit 0
'@
Write-Text (Join-Path $temp 'scripts/run-resolved-environment.ps1') $stub
Write-Text (Join-Path $changeRoot 'test-cases.yaml') '{}'
$sourceHash=(Get-FileHash (Join-Path $changeRoot 'test-cases.yaml')).Hash.ToLowerInvariant()
$contract=@{kind='flow-test-cases-derived';source=@{path='test-cases.yaml';sha256=$sourceHash};expectedTestMethodCount=2;runnerFilters=@(@{id='S1';filter='Fixture#one'},@{id='S2';filter='Fixture#two'});failureObservability=@(@{id='S1';testClass='Fixture';testMethod='one'},@{id='S2';testClass='Fixture';testMethod='two'})}
Write-Text (Join-Path $changeRoot 'test-cases.generated.json') ($contract|ConvertTo-Json -Depth 8)
Write-Text (Join-Path $changeRoot 'manifest.yaml') '{"schemaVersion":2,"testCasesContract":{"path":"test-cases.generated.json"}}'
Write-Text (Join-Path $changeRoot 'resolved-manifest.json') '{"sourceManifestSchemaVersion":2,"configurationFingerprint":"fixture","configuration":{"environmentFile":".env.local"},"runner":{"command":["fixture","${FLOW_TEST_FILTER}"]}}'
Write-Text (Join-Path $temp '.env.local') ''
$results=[System.Collections.Generic.List[object]]::new()
$oldMode=$env:FLOW_V2_FIXTURE_MODE
try {
  foreach($mode in @('normal','missing','skip','fail','partial')) {
    $env:FLOW_V2_FIXTURE_MODE=$mode
    $report=Join-Path $temp "$mode.json"
    $log=@(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $temp 'scripts/system-test.ps1') run -Change $change -Suite api -OrchRoot $temp -StructuredResultPath $report 2>&1)
    $code=$LASTEXITCODE
    Write-Text (Join-Path $temp "$mode.log") ($log -join "`n")
    if(-not(Test-Path $report)){throw "Missing dispatch result: $mode"}
    $r=Get-Content $report -Raw|ConvertFrom-Json
    $expected=if($mode -eq 'normal'){'PASS'}else{'FAIL'}
    if($r.status -ne $expected -or ($mode -eq 'normal' -and ($code -ne 0 -or $r.counts.passed -ne 2)) -or ($mode -ne 'normal' -and $code -eq 0) -or -not $r.fullSuite){throw "Incorrect dispatch result: $mode"}
    $results.Add(@{id="full-$mode";result='PASS'})
  }
  $env:FLOW_V2_FIXTURE_MODE='partial'
  $report=Join-Path $temp 'selected.json'
  $log=@(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $temp 'scripts/system-test.ps1') run -Change $change -Suite api -OrchRoot $temp -ScenarioIds S1 -StructuredResultPath $report 2>&1)
  if($LASTEXITCODE -ne 0){throw 'Selected dispatch failed'}
  $r=Get-Content $report -Raw|ConvertFrom-Json
  if($r.fullSuite -or $r.counts.passed -ne 1){throw 'Partial dispatch was promoted to full'}
  Write-Text (Join-Path $temp 'selected.log') ($log -join "`n")
  $results.Add(@{id='selected-remains-partial';result='PASS'})
  $env:FLOW_V2_FIXTURE_MODE='timeout'
  $report=Join-Path $temp 'timeout.json'
  $log=@(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $temp 'scripts/system-test.ps1') run -Change $change -Suite api -OrchRoot $temp -SuiteTimeoutMs 1800000 -StructuredResultPath $report 2>&1)
  if($LASTEXITCODE -ne 0){throw 'Explicit suite timeout dispatch failed'}
  $results.Add(@{id='explicit-timeout-forwarded';result='PASS'})
  # Execute the real cleanup parser with invalid state and no process IDs.
  foreach($value in @('{"schemaVersion":99,"processes":[]}','{"schemaVersion":1}','not-json')) {
    $state=Join-Path $temp 'invalid-state.json'
    Write-Text $state $value
    $output=Join-Path $temp ('cleanup-'+$results.Count+'.json')
    $log=@(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'scripts/run-resolved-environment.ps1') cleanup -StatePath $state -OutputPath $output 2>&1)
    if($LASTEXITCODE -eq 0 -or -not(Test-Path $state)){throw 'Invalid state was erased or accepted'}
    $results.Add(@{id=('invalid-state-'+$results.Count);result='PASS'})
  }
  $output=Join-Path $temp 'retained-state.json'
  $log=@(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'scripts/run-resolved-environment.ps1') run -ResolvedManifestPath (Join-Path $changeRoot 'resolved-manifest.json') -ExpectedFingerprint fixture -StatePath $state -OutputPath $output 2>&1)
  if($LASTEXITCODE -eq 0 -or [IO.File]::ReadAllText($state) -ne 'not-json'){throw 'New run overwrote retained state'}
  $results.Add(@{id='new-run-preserves-state';result='PASS'})
} finally { $env:FLOW_V2_FIXTURE_MODE=$oldMode }
$hashes=@('scripts/system-test.ps1','scripts/run-resolved-environment.ps1','scripts/test-runtime-contract.ps1','self-test/test-v2-platform.ps1') | ForEach-Object { @{path=$_;sha256=(Get-FileHash (Join-Path $repo $_)).Hash.ToLowerInvariant()} }
$summary=@{result='PASS';scope='isolated dispatch and cleanup contracts; no live SUT or middleware';artifacts=$temp;files=@($hashes);cases=@($results)}
if($ReportPath){Write-Text $ReportPath ($summary|ConvertTo-Json -Depth 6)}
$summary|ConvertTo-Json -Depth 6
