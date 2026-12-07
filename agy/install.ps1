#Requires -Version 7.0
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory, ParameterSetName = 'Workspace')][string]$WorkspaceRoot,
    [Parameter(Mandatory, ParameterSetName = 'Global')][switch]$Global
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'codex/scripts/skill-entry.ps1')

function Assert-DirectoryPath([string]$Path) {
    for ($directory = [IO.DirectoryInfo]::new($Path); $directory; $directory = $directory.Parent) {
        $item = Get-Item -LiteralPath $directory.FullName -Force -ErrorAction SilentlyContinue
        if ($item -and (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw "Expected a regular directory: $($directory.FullName)"
        }
    }
}

function Get-PackageInventory([string]$Path) {
    Assert-DirectoryPath $Path
    $inventory = @{}
    foreach ($item in Get-ChildItem -LiteralPath $Path -Recurse -Force) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked package entry: $($item.FullName)" }
        if (-not $item.PSIsContainer) {
            $relative = [IO.Path]::GetRelativePath($Path, $item.FullName)
            $inventory[$relative] = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash
        }
    }
    return $inventory
}

function Test-PackageInventory($Expected, $Actual) {
    if ($Expected.Count -ne $Actual.Count) { return $false }
    foreach ($file in $Expected.Keys) {
        if ($Expected[$file] -ne $Actual[$file]) { return $false }
    }
    return $true
}

function Assert-ManagedPlugin([string]$Path) {
    Assert-DirectoryPath $Path
    $manifestPath = Join-Path $Path 'plugin.json'
    $manifestFile = Get-Item -LiteralPath $manifestPath -Force -ErrorAction SilentlyContinue
    if (-not $manifestFile -or $manifestFile.PSIsContainer -or ($manifestFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Cannot identify a managed Flow plugin at $Path"
    }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding utf8 | ConvertFrom-Json
    if ($manifest.name -cne 'flow-agy' -or $manifest.author.name -cne 'Flow Skills' -or -not $manifest.version) {
        throw "Cannot identify a managed Flow plugin at $Path"
    }
    return $manifest
}

function Clear-PreviousPackage([string]$Path, [string]$RetiredPath) {
    [IO.Directory]::Move($Path, $RetiredPath)
    try { Remove-Item -LiteralPath $RetiredPath -Recurse -Force -WhatIf:$false } catch { Write-Warning "Retired plugin files remain at $RetiredPath. $_" }
}

if ($PSCmdlet.ParameterSetName -eq 'Global') {
    if (-not $Global) { throw 'Use -Global to install for the current user.' }
    $profileRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    if (-not $profileRoot) { throw 'The current user profile path is unavailable.' }
    $configRoot = Join-Path $profileRoot '.gemini/config'
} else {
    $workspace = Get-Item -LiteralPath $WorkspaceRoot -Force
    if ($workspace -isnot [IO.DirectoryInfo]) { throw 'WorkspaceRoot must be an existing filesystem directory.' }
    $configRoot = Join-Path $workspace.FullName '.agents'
}

$pluginRoot = Join-Path $configRoot 'plugins'
$target = Join-Path $pluginRoot 'flow-agy'
$backup = Join-Path $configRoot '.flow-agy-previous'
Assert-DirectoryPath $target
Assert-DirectoryPath $backup

$runId = [guid]::NewGuid().ToString('N')
$temp = Join-Path ([IO.Path]::GetTempPath()) "flow-agy-build-$runId"
$candidate = Join-Path $temp 'flow-agy'
$skills = Join-Path $candidate 'skills'
$incoming = Join-Path $configRoot ".flow-agy-incoming-$runId"
$lock = $null
$locked = $false
$incomingCreated = $false
[void][IO.Directory]::CreateDirectory($temp)
try {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'plugin') -Destination $candidate -Recurse -WhatIf:$false
    & {
        # Preview still builds the real candidate. ShouldProcess protects promotion only.
        $WhatIfPreference = $false
        & (Join-Path $repo 'codex/scripts/build-skill-package.ps1') -TargetDir $skills | Out-Null
    }
    $skillFiles = @(Get-ChildItem -LiteralPath $skills -Recurse -Force)
    foreach ($item in $skillFiles) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked package entry: $($item.FullName)" }
    }
    & (Join-Path $PSScriptRoot 'adapt-skills.ps1') -SkillsRoot $skills

    $skillNames = @(Get-ChildItem -LiteralPath (Join-Path $repo 'codex/skills') -Directory -Filter 'flow-codex-*' | Select-Object -ExpandProperty Name)
    if (-not $skillNames.Count) { throw 'No Flow skills were found.' }
    Test-FlowSkillPackage -Path $skills -SkillNames $skillNames
    foreach ($name in $skillNames) {
        # This skill is distributed byte-for-byte across both hosts.
        if ($name -eq 'flow-codex-env-regression') { continue }
        $agents = Join-Path $skills "$name/agents"
        Remove-Item -LiteralPath (Join-Path $agents 'openai.yaml') -WhatIf:$false
        if (-not (Get-ChildItem -LiteralPath $agents -Force)) { Remove-Item -LiteralPath $agents -WhatIf:$false }
    }
    foreach ($bytecode in $skillFiles.Where({ -not $_.PSIsContainer -and $_.Extension -eq '.pyc' })) {
        Remove-Item -LiteralPath $bytecode.FullName -Force -WhatIf:$false
    }
    foreach ($cache in ($skillFiles.Where({ $_.PSIsContainer -and $_.Name -eq '__pycache__' }) | Sort-Object FullName -Descending)) {
        Remove-Item -LiteralPath $cache.FullName -Recurse -Force -WhatIf:$false
    }
    $manifest = Assert-ManagedPlugin $candidate
    $inventory = Get-PackageInventory $candidate
    if (-not $PSCmdlet.ShouldProcess($target, 'Install Flow Skills for Antigravity App')) {
        [pscustomobject]@{ Result = 'Preview'; Target = $target; Version = $manifest.version; Skills = $skillNames.Count }
        return
    }

    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [BitConverter]::ToString($sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($target.ToUpperInvariant()))).Replace('-', '')
    } finally {
        $sha256.Dispose()
    }
    $lock = [Threading.Mutex]::new($false, "FlowAgyInstall-$key")
    try { $locked = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (-not $locked) { throw "Another Flow plugin installation is active for $target" }

    Assert-DirectoryPath $target
    Assert-DirectoryPath $backup
    [void][IO.Directory]::CreateDirectory($pluginRoot)
    if (Test-Path -LiteralPath $backup) {
        $null = Assert-ManagedPlugin $backup
        $null = Get-PackageInventory $backup
        if (Test-Path -LiteralPath $target) {
            $null = Assert-ManagedPlugin $target
            $null = Get-PackageInventory $target
            Clear-PreviousPackage $backup (Join-Path $configRoot ".flow-agy-retired-$runId-recovered")
        } else {
            [IO.Directory]::Move($backup, $target)
        }
    }

    $targetExists = Test-Path -LiteralPath $target
    if ($targetExists) {
        $null = Assert-ManagedPlugin $target
        if (Test-PackageInventory $inventory (Get-PackageInventory $target)) {
            [pscustomobject]@{ Result = 'Unchanged'; Target = $target; Version = $manifest.version; Skills = $skillNames.Count }
            return
        }
    }

    [void][IO.Directory]::CreateDirectory($incoming)
    $incomingCreated = $true
    Get-ChildItem -LiteralPath $candidate -Force | Copy-Item -Destination $incoming -Recurse -Force -WhatIf:$false
    if (-not (Test-PackageInventory $inventory (Get-PackageInventory $incoming))) { throw 'Plugin staging did not match the candidate.' }
    if ($targetExists) { [IO.Directory]::Move($target, $backup) }
    try {
        [IO.Directory]::Move($incoming, $target)
        $incomingCreated = $false
    } catch {
        if ($targetExists -and -not (Test-Path -LiteralPath $target)) {
            try { [IO.Directory]::Move($backup, $target) } catch { throw "Install and rollback failed. The previous plugin is at $backup. $_" }
        }
        throw
    }
    if ($targetExists) {
        try { Clear-PreviousPackage $backup (Join-Path $configRoot ".flow-agy-retired-$runId") } catch { Write-Warning "Previous plugin retained at $backup. $_" }
    }
    [pscustomobject]@{ Result = 'Installed'; Target = $target; Version = $manifest.version; Skills = $skillNames.Count }
} finally {
    if ($locked) { $lock.ReleaseMutex() }
    if ($lock) { $lock.Dispose() }
    if ($incomingCreated) { Remove-Item -LiteralPath $incoming -Recurse -Force -WhatIf:$false -ErrorAction Continue }
    Remove-Item -LiteralPath $temp -Recurse -Force -WhatIf:$false -ErrorAction Continue
}
