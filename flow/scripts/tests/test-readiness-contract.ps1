$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../../templates/system-test/scripts/test-readiness-contract.ps1')
$resolved=[pscustomobject]@{fixtureSchema=@(@{id='one'},@{id='two'});configurationFingerprint='config';executionContractHash='contract'}
$report=[pscustomobject]@{schemaVersion=1;mode='runtime-readiness';configurationFingerprint='config';executionContractHash='contract';runId='run';scenarioIds=@('selected');result='PASS';checks=@()}
foreach($id in @('schema-one','schema-two')) { $report.checks+=@{id=$id;readOnly=$true;result='PASS';category='NONE';detail='metadata verified'} }
Assert-TestReadinessReport $resolved $report run @('selected')
function Expect-Rejected([scriptblock]$Action,[string]$Label) {
    $rejected=$false
    try { & $Action } catch { $rejected=$true }
    if (-not $rejected) { throw "Accepted invalid readiness: $Label" }
}
$valid=$report | ConvertTo-Json -Depth 8
$report.checks=@($report.checks[0]); Expect-Rejected { Assert-TestReadinessReport $resolved $report run @('selected') } 'missing check despite PASS'
$report=$valid | ConvertFrom-Json; $report.checks+=@($report.checks[0]); Expect-Rejected { Assert-TestReadinessReport $resolved $report run @('selected') } 'duplicate check'
$report=$valid | ConvertFrom-Json; $report.checks[0].result='BLOCKED'; $report.checks[0].category='DATA_SCHEMA_CONTRACT'; Expect-Rejected { Assert-TestReadinessReport $resolved $report run @('selected') } 'failed check despite PASS'
$report=$valid | ConvertFrom-Json; Expect-Rejected { Assert-TestReadinessReport $resolved $report other @('selected') } 'other run'
Expect-Rejected { Assert-TestReadinessReport $resolved $report run @('unselected') } 'other selection'
Expect-Rejected { Assert-TestFixtureSchema ([pscustomobject]@{}) -Required } 'missing declaration'
Assert-TestFixtureSchema ([pscustomobject]@{fixtureSchema=@()}) -Required
$schema=[pscustomobject]@{fixtureSchema=@([pscustomobject]@{id='table';engine='mysql';database='db';table='table';columns=@('id');dataSource=@{application='service';propertyPrefix='spring.datasource'};source=@{sut='service';paths=@('mapper.xml')};fixtureSource='fixture.py';uniqueConstraints=,@('id','scope')});configuration=@{targets=@(@{application='service'})};suts=@(@{id='service'});runner=@{prepare=@('python','fixture.py')}}
Assert-TestFixtureSchema $schema -Required
$schema.fixtureSchema[0].columns='id'; Expect-Rejected { Assert-TestFixtureSchema $schema -Required } 'columns string instead of array'
$schema.fixtureSchema[0].columns=@('id'); $schema.fixtureSchema[0].source.paths='mapper.xml'; Expect-Rejected { Assert-TestFixtureSchema $schema -Required } 'source paths string instead of array'
Write-Output '[READINESS_CONTRACT_TEST] PASS'
