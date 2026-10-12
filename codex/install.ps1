param(
    [string]$TargetDir = (Join-Path $env:USERPROFILE '.agents/skills'),
    [switch]$WhatIf,
    [switch]$InstallGitHook,
    [string]$PythonPath,
    [string]$CodexHome = $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }),
    [string]$ExpectedTargetDir,
    [string]$BackupDir,
    [Parameter(DontShow)][int]$SimulateFailureAfter = 0,
    [Parameter(DontShow)][int]$SimulateCopyFailureAt = 0
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/skill-entry.ps1')
$targetRoot = [IO.Path]::GetFullPath($TargetDir).TrimEnd('\','/')
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
if ((Test-Path -LiteralPath $targetRoot) -and ((Get-Item -LiteralPath $targetRoot -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Installation target must be a regular directory.' }
if ($SimulateFailureAfter -lt 0 -or $SimulateCopyFailureAt -lt 0 -or (($SimulateFailureAfter -or $SimulateCopyFailureAt) -and -not $targetRoot.StartsWith($tempRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase))) {
    throw 'Failure injection is permitted only in an isolated temporary target.'
}
if ($InstallGitHook) {
    if (-not $PythonPath -or -not (Test-Path -LiteralPath $PythonPath -PathType Leaf)) { throw '-InstallGitHook requires a verified Python 3.11+ executable.' }
    & $PythonPath -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)'
    if ($LASTEXITCODE -ne 0) { throw 'Flow Git requires Python 3.11+.' }
}

function Get-Inventory([string]$Directory) {
    $inventory = @{}
    if (-not (Test-Path -LiteralPath $Directory)) { return $inventory }
    $root = Get-Item -LiteralPath $Directory -Force
    if (-not $root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Unsafe skill directory: $Directory" }
    Get-ChildItem -LiteralPath $Directory -Recurse -Force | ForEach-Object {
        if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked content needs manual review: $($_.FullName)" }
        if ($_.FullName -notmatch '[\\/]__pycache__(?:[\\/]|$)' -and $_.Extension -ne '.pyc') {
            $relative = $_.FullName.Substring($root.FullName.Length + 1).Replace('\','/')
            if ($_.PSIsContainer) { $inventory[$relative + '/'] = 'DIRECTORY' }
            else { $inventory[$relative] = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }
        }
    }
    return $inventory
}
function Test-Inventory($Actual, $Expected) {
    if ($Actual.Count -ne $Expected.Count) { return $false }
    foreach ($key in $Actual.Keys) { if (-not $Expected.ContainsKey($key) -or $Expected[$key] -ne $Actual[$key]) { return $false } }
    return $true
}
function Get-ManagedPath([string]$Name) {
    if ($Name -notmatch '^flow-codex-[a-z0-9-]+$') { throw "Not a managed Flow skill: $Name" }
    $path = [IO.Path]::GetFullPath((Join-Path $targetRoot $Name))
    if (-not $path.StartsWith($targetRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw "Unsafe target: $path" }
    if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Linked target needs manual review: $path" }
    return $path
}

# Build and validate the complete package before inspecting or replacing live skills.
$transaction = Join-Path $tempRoot ('flow-install-' + [guid]::NewGuid().ToString('N'))
$candidate = Join-Path $transaction 'candidate'
[void][IO.Directory]::CreateDirectory($transaction)
& (Join-Path $PSScriptRoot 'scripts/build-skill-package.ps1') -TargetDir $candidate | Out-File (Join-Path $transaction 'build.log') -Encoding utf8
Test-FlowSkillPackage -Path $candidate
$package = @{}
$names = @(Get-ChildItem -LiteralPath $candidate -Directory | Sort-Object Name | Select-Object -ExpandProperty Name)
foreach ($name in $names) {
    $null = Get-ManagedPath $name
    $null = Read-FlowSkillEntry -Path (Join-Path $candidate "$name/SKILL.md") -Name $name
    $package[$name] = Get-Inventory (Join-Path $candidate $name)
}
if ($names.Count -eq 0) { throw 'Empty candidate package.' }
$receiptPath = Join-Path $targetRoot '.flow-codex-install.json'
$oldReceiptBytes = if (Test-Path -LiteralPath $receiptPath -PathType Leaf) { [IO.File]::ReadAllBytes($receiptPath) } else { $null }
$receipt = if ($null -ne $oldReceiptBytes) { [Text.Encoding]::UTF8.GetString($oldReceiptBytes).TrimStart([char]0xFEFF) | ConvertFrom-Json } else { $null }
$before = @{}; $changed = @()
foreach ($name in $names) {
    $path = Get-ManagedPath $name
    $before[$name] = Get-Inventory $path
    if (Test-Inventory $before[$name] $package[$name]) { continue }
    if (Test-Path -LiteralPath $path) {
        $expected = @{}
        if ($null -ne $receipt -and $receipt.skills.PSObject.Properties[$name]) {
            foreach ($property in $receipt.skills.$name.PSObject.Properties) { $expected[$property.Name] = $property.Value }
        } elseif ($ExpectedTargetDir -and (Test-Path -LiteralPath (Join-Path $ExpectedTargetDir $name) -PathType Container)) {
            $expected = Get-Inventory (Join-Path $ExpectedTargetDir $name)
        } else { throw "Existing installation has no trusted inventory: $path. Candidate retained at $candidate" }
        if (-not (Test-Inventory $before[$name] $expected)) { throw "Unknown or customized content in $path; preserved. Candidate: $candidate" }
    }
    $changed += $name
}
$unknown = @()
if (Test-Path -LiteralPath $targetRoot) {
    $unknown = @(Get-ChildItem -LiteralPath $targetRoot -Directory -Filter 'flow-codex-*' | Where-Object { $_.Name -notin $names } | Select-Object -ExpandProperty Name)
}
$plan = @{candidate=$candidate;target=$targetRoot;changed=$changed;preservedUnknown=$unknown;managed=$names}
$plan | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $transaction 'plan.json') -Encoding utf8
if ($WhatIf) { $plan | ConvertTo-Json -Depth 10; return }

$backup = if ($BackupDir) { [IO.Path]::GetFullPath($BackupDir).TrimEnd('\','/') } else { Join-Path $transaction 'backup' }
if ((Test-Path -LiteralPath $backup) -or $backup -eq $targetRoot -or $backup.StartsWith($targetRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or $targetRoot.StartsWith($backup + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw 'Backup must be a new directory outside the installation target.' }
[void][IO.Directory]::CreateDirectory($backup)
$before | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $backup 'before.json') -Encoding utf8
if ($null -ne $oldReceiptBytes) { [IO.File]::WriteAllBytes((Join-Path $backup 'receipt.json'), $oldReceiptBytes) }
foreach ($name in $changed) {
    $path = Get-ManagedPath $name
    if (Test-Path -LiteralPath $path) {
        Copy-Item -LiteralPath $path -Destination (Join-Path $backup $name) -Recurse -Force
        if (-not (Test-Inventory (Get-Inventory (Join-Path $backup $name)) $before[$name])) { throw "Backup verification failed: $name" }
    }
}
[void][IO.Directory]::CreateDirectory($targetRoot)
$touched = @()
try {
    foreach ($name in $changed) {
        $path = Get-ManagedPath $name
        if (-not (Test-Inventory (Get-Inventory $path) $before[$name])) { throw "Concurrent target change: $name" }
        $touched += $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
        if ($SimulateCopyFailureAt -and $touched.Count -eq $SimulateCopyFailureAt) { throw 'Simulated copy failure' }
        Copy-Item -LiteralPath (Join-Path $candidate $name) -Destination $path -Recurse -Force
        if ($SimulateFailureAfter -and $touched.Count -eq $SimulateFailureAfter) { throw 'Simulated interrupted installation' }
        if (-not (Test-Inventory (Get-Inventory $path) $package[$name])) { throw "Installation verification failed: $name" }
    }
    foreach ($name in $names) { if (-not (Test-Inventory (Get-Inventory (Get-ManagedPath $name)) $package[$name])) { throw "Package mismatch: $name" } }
    $receiptTemp = Join-Path $targetRoot ('.flow-codex-install-' + [guid]::NewGuid().ToString('N') + '.tmp')
    @{schemaVersion=1;installedAt=[DateTime]::UtcNow.ToString('o');skills=$package;backup=$backup} | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $receiptTemp -Encoding utf8
    Move-Item -LiteralPath $receiptTemp -Destination $receiptPath -Force
    if ($InstallGitHook) {
        & $PythonPath (Join-Path $PSScriptRoot 'scripts/install-git-hook.py') --codex-home $CodexHome --runtime-script (Join-Path $targetRoot 'flow-codex-core/assets/scripts/flow-git.py') --python $PythonPath
        if ($LASTEXITCODE -ne 0) { throw 'Flow Git hook installation failed.' }
    }
} catch {
    $failure = $_
    foreach ($name in $touched) {
        $path = Get-ManagedPath $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
        $saved = Join-Path $backup $name
        if (Test-Path -LiteralPath $saved) { Copy-Item -LiteralPath $saved -Destination $path -Recurse -Force }
        if (-not (Test-Inventory (Get-Inventory $path) $before[$name])) { throw "ROLLBACK FAILED: $name. Backup: $backup. Original failure: $failure" }
    }
    if ($null -ne $oldReceiptBytes) { [IO.File]::WriteAllBytes($receiptPath, $oldReceiptBytes) }
    elseif (Test-Path -LiteralPath $receiptPath) { Remove-Item -LiteralPath $receiptPath -Force }
    throw "Installation rolled back. Backup: $backup. Original failure: $failure"
}
@{result='PASS';candidate=$candidate;target=$targetRoot;changed=$changed;preservedUnknown=$unknown;backup=$backup;receipt=$receiptPath;hookChanged=[bool]$InstallGitHook} | ConvertTo-Json -Depth 10
