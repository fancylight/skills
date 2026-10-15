param([Parameter(Mandatory)][string]$InstalledRoot, [Parameter(Mandatory)][string]$PythonPath,
      [Parameter(Mandatory)][string]$EvidenceDir)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $repo 'codex/scripts/skill-entry.ps1')
$managedNames = @(Get-ChildItem -LiteralPath (Join-Path $repo 'codex/skills') -Directory | Select-Object -ExpandProperty Name)
Test-FlowSkillPackage $InstalledRoot -SkillNames $managedNames
[void][IO.Directory]::CreateDirectory($EvidenceDir)
$scripts = Join-Path $InstalledRoot 'flow-codex-core/assets/scripts'
$change = Join-Path $EvidenceDir 'change'
[void][IO.Directory]::CreateDirectory($change)
foreach ($name in @('概要设计.md','开发文档.md','task.md','发版记录.md')) {
    [IO.File]::WriteAllText((Join-Path $change $name), '正文', [Text.UTF8Encoding]::new($false))
}
$before = @(Get-ChildItem -LiteralPath $change -File | ForEach-Object { $_.Name + ':' + (Get-FileHash $_.FullName).Hash }) -join ';'
$output = @(& $PythonPath (Join-Path $scripts 'flow-artifacts.py') --change-dir $change --stage design)
if ($LASTEXITCODE -ne 0 -or ($output -join "`n" | ConvertFrom-Json).result -ne 'PASS') { throw "Installed artifact check failed: $output" }
$after = @(Get-ChildItem -LiteralPath $change -File | ForEach-Object { $_.Name + ':' + (Get-FileHash $_.FullName).Hash }) -join ';'
if ($before -ne $after) { throw 'Installed inventory wrote documents' }
$output = @(& $PythonPath (Join-Path $scripts 'flow-git.py') prepare-worktree --help)
if ($LASTEXITCODE -ne 0 -or ($output -join "`n") -notmatch 'root-documents') { throw 'Installed worktree entry missing' }
foreach ($action in @('check-merge','check-push','check-cleanup')) {
    $output = @(& $PythonPath (Join-Path $scripts 'flow-archive.py') $action --help)
    if ($LASTEXITCODE -ne 0 -or ($output -join "`n") -notmatch '--repo') { throw "Installed archive entry missing: $action" }
}
$input = Join-Path $EvidenceDir 'api-input.json'
$candidate = Join-Path $EvidenceDir ('api-candidate-' + [guid]::NewGuid().ToString('N') + '.json')
$value = @{original=@{id=42;description='原说明';examples=@(@{id=1;value='保留'})};change=@{requirementId='GLW-93249';date='2026-10-12';summary='新增多选';compatibility='默认全部'}}
[IO.File]::WriteAllText($input, ($value | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
& $PythonPath (Join-Path $scripts 'apifox-description.py') --input $input --output $candidate
if ($LASTEXITCODE -ne 0) { throw 'Installed API description builder failed' }
$actual = Get-Content -LiteralPath $candidate -Raw -Encoding utf8 | ConvertFrom-Json
if ($actual.id -ne 42 -or $actual.examples[0].value -ne '保留' -or $actual.description -notmatch 'GLW-93249 本次变更' -or $actual.description -notmatch '原说明') { throw 'Installed API payload lost fields or history' }
$state = Join-Path $change 'automation-state.yaml'
$data = [ordered]@{schemaVersion=1;artifactLayout=2;phase='TEST_DESIGN_DRAFT';authorization=@{maxPhase='design'};integrityHash=''}
$sha = [Security.Cryptography.SHA256]::Create()
try { $data.integrityHash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($data | ConvertTo-Json -Depth 16 -Compress))) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
[IO.File]::WriteAllText($state, ($data | ConvertTo-Json -Depth 16), [Text.UTF8Encoding]::new($false))
$runtime = (Get-Process -Id $PID).Path
$output = @(& $runtime -NoProfile -File (Join-Path $scripts 'flow-test-controller.ps1') status -StatePath $state)
if ($LASTEXITCODE -ne 0 -or ($output -join "`n" | ConvertFrom-Json).phase -ne 'TEST_DESIGN_DRAFT' -or (Test-Path (Join-Path $change '.runtime'))) { throw 'Installed controller read-only smoke failed' }
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $repo 'flow/templates/codex') -File) {
    $target = Join-Path $InstalledRoot ('flow-codex-core/assets/templates/' + $file.Name)
    if ((Get-FileHash $target).Hash -ne (Get-FileHash $file.FullName).Hash) { throw "Installed template overlay differs: $($file.Name)" }
}
@{result='PASS';installedRoot=$InstalledRoot;checks=@('frontmatter','conditional-reference','script-parser','installed-inventory','installed-worktree-cli','installed-archive-cli','installed-api-description','installed-controller-readonly','template-overlays')} | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $EvidenceDir 'result.json') -Encoding utf8
Write-Output '[INSTALLED_DELIVERY_TEST] PASS'
