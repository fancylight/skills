param([Parameter(Mandatory)][string]$EvidenceDir)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$installer = Join-Path $repo 'codex/install.ps1'
$temp = Join-Path ([IO.Path]::GetTempPath()) ('flow-install-test-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temp)
[void][IO.Directory]::CreateDirectory($EvidenceDir)
$runtime = (Get-Process -Id $PID).Path
function Snapshot([string]$Path) {
    $value = @{}
    Get-ChildItem -LiteralPath $Path -Recurse -Force -File | ForEach-Object { $value[$_.FullName.Substring($Path.Length + 1)] = (Get-FileHash -LiteralPath $_.FullName).Hash }
    return $value
}
function Assert-Same($Before, $After, [string]$Name) {
    if ($Before.Count -ne $After.Count) { throw "$Name changed file count" }
    foreach ($key in $Before.Keys) { if ($Before[$key] -ne $After[$key]) { throw "$Name changed: $key" } }
}
function Install([string]$Script, [string]$Target, [string[]]$Extra = @(), [bool]$Pass = $true, [string]$Name='install') {
    $output = @(& $runtime -NoProfile -File $Script -TargetDir $Target @Extra 2>&1)
    $code = $LASTEXITCODE
    $output | Out-File (Join-Path $EvidenceDir "$Name.log") -Encoding utf8
    if (($code -eq 0) -ne $Pass) { throw "Unexpected $Name exit $code`: $($output -join '`n')" }
    if ($Pass) { return ($output -join "`n" | ConvertFrom-Json) }
    return ($output -join "`n")
}
$target = Join-Path $temp 'target'
$codex = Join-Path $temp 'codex-config'
[void][IO.Directory]::CreateDirectory($codex)
[IO.File]::WriteAllText((Join-Path $codex 'config.toml'), 'custom = true')
$initialConfig = Snapshot $codex
$result = Install $installer $target @('-CodexHome',$codex) $true 'clean'
$expectedSkills = (Get-ChildItem -LiteralPath (Join-Path $repo 'codex/skills') -Directory -Filter 'flow-codex-*').Name
if ((Compare-Object $expectedSkills $result.changed) -or $result.hookChanged) { throw 'Unexpected clean install scope' }
$skills = Snapshot (Join-Path $target 'flow-codex-core')
$repeat = Install $installer $target @('-CodexHome',$codex) $true 'repeat'
if ($repeat.changed.Count) { throw 'Repeated install changed package' }
Assert-Same $skills (Snapshot (Join-Path $target 'flow-codex-core')) 'repeat'
$unknown = Join-Path $target 'flow-codex-personal'
[void][IO.Directory]::CreateDirectory($unknown)
[IO.File]::WriteAllText((Join-Path $unknown 'user.md'), 'preserve unrelated content')
$repeat = Install $installer $target @() $true 'unknown'
if ($repeat.preservedUnknown -notcontains 'flow-codex-personal') { throw 'Unknown directory not reported' }
$custom = Join-Path $target 'flow-codex-assign/user.md'
[IO.File]::WriteAllText($custom, 'custom local resource')
$before = Snapshot $target
$null = Install $installer $target @() $false 'custom-refused'
Assert-Same $before (Snapshot $target) 'custom refusal'
Remove-Item -LiteralPath $custom

# Prepare a source copy for negative packages and distinct promotion content.
$source = Join-Path $temp 'source'
[void][IO.Directory]::CreateDirectory($source)
Copy-Item -LiteralPath (Join-Path $repo 'codex') -Destination $source -Recurse
Copy-Item -LiteralPath (Join-Path $repo 'flow') -Destination $source -Recurse
$copyInstaller = Join-Path $source 'codex/install.ps1'
$entry = Join-Path $source 'codex/skills/flow-codex-assign/SKILL.md'
Add-Content -LiteralPath $entry -Value "`nTest promotion content." -Encoding utf8
$entryBefore = [IO.File]::ReadAllBytes($entry)
$before = Snapshot $target
foreach ($case in @(@{name='copy-failure';flag='-SimulateCopyFailureAt'},@{name='interrupted';flag='-SimulateFailureAfter'})) {
    $failure = Install $copyInstaller $target @($case.flag,'1') $false $case.name
    if ($failure -notmatch 'rolled back') { throw 'Failure did not report verified rollback' }
    Assert-Same $before (Snapshot $target) $case.name
}
# Bad frontmatter, missing resource and linked missing reference all fail before touching target.
[IO.File]::WriteAllText($entry, 'invalid entry', [Text.UTF8Encoding]::new($false))
$null = Install $copyInstaller $target @() $false 'bad-entry'
Assert-Same $before (Snapshot $target) 'bad entry'
[IO.File]::WriteAllBytes($entry, $entryBefore)
$resource = Join-Path $source 'flow/scripts/flow-artifacts.py'
$resourceBytes = [IO.File]::ReadAllBytes($resource)
Remove-Item -LiteralPath $resource
$null = Install $copyInstaller $target @() $false 'missing-script'
Assert-Same $before (Snapshot $target) 'missing script'
[IO.File]::WriteAllBytes($resource, $resourceBytes)
Add-Content -LiteralPath $entry -Value '[missing](references/no-file.md)' -Encoding utf8
$null = Install $copyInstaller $target @() $false 'missing-reference'
Assert-Same $before (Snapshot $target) 'missing reference'
[IO.File]::WriteAllBytes($entry, $entryBefore)
$plan = Install $copyInstaller $target @('-WhatIf') $true 'whatif'
Assert-Same $before (Snapshot $target) 'whatif'
if ($plan.changed -notcontains 'flow-codex-assign') { throw 'WhatIf did not find promotion' }
$promoted = Install $copyInstaller $target @() $true 'promote'
if ($promoted.changed.Count -ne 1) { throw 'Promotion scope changed' }
Assert-Same $initialConfig (Snapshot $codex) 'configuration'
if ((Get-Content -LiteralPath (Join-Path $unknown 'user.md') -Raw) -ne 'preserve unrelated content') { throw 'Unknown content lost' }
$expectedOverride = Get-FileHash -LiteralPath (Join-Path $repo 'flow/templates/codex/overview-design.md.tmpl')
$installedOverride = Get-FileHash -LiteralPath (Join-Path $target 'flow-codex-core/assets/templates/overview-design.md.tmpl')
if ($expectedOverride.Hash -ne $installedOverride.Hash) { throw 'Codex template overlay mismatch' }
@{result='PASS';tests=@('clean','repeat','unknown','custom-refused','copy-failure','interrupted','bad-entry','missing-script','missing-reference','whatif','promote','configuration','template-overlay');target=$target;source=$source} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $EvidenceDir 'result.json') -Encoding utf8
Write-Output "[TRANSACTIONAL_INSTALL_TEST] PASS; retained isolated target: $target"
