# Shared auxiliary paths. Missing artifactLayout preserves the legacy layout.
function Get-FlowArtifactLayout([string]$StatePath, $State = $null) {
    if ($null -ne $State) {
        if ($State.PSObject.Properties['artifactLayout']) { return [int]$State.artifactLayout }
        return 1
    }
    $absolute = [IO.Path]::GetFullPath($StatePath)
    $newBackup = Join-Path (Split-Path -Parent $absolute) ('.runtime/controller/' + [IO.Path]::GetFileName($absolute) + '.bak')
    if (Test-Path -LiteralPath $absolute -PathType Leaf) {
        try {
            $value = Get-Content -LiteralPath $absolute -Raw -Encoding utf8 | ConvertFrom-Json
            if ($value.PSObject.Properties['artifactLayout']) { return [int]$value.artifactLayout }
            return 1
        } catch { }
    }
    if ((Test-Path -LiteralPath $newBackup -PathType Leaf) -and (Test-Path -LiteralPath "$absolute.bak" -PathType Leaf)) {
        throw 'Backup layouts conflict; inspect the authoritative state before recovery. No history or budget was reset.'
    }
    foreach ($candidate in @($newBackup, "$absolute.bak")) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            try {
                $value = Get-Content -LiteralPath $candidate -Raw -Encoding utf8 | ConvertFrom-Json
                if ($value.PSObject.Properties['artifactLayout']) { return [int]$value.artifactLayout }
                return 1
            } catch { }
        }
    }
    if (Test-Path -LiteralPath $absolute) { return 1 }
    return 2
}

function Get-FlowArtifactPath {
    param([string]$StatePath,
        [ValidateSet('backup','controller-lock','execution-lock','inputs','runs','evidence','summary-json','summary-md')][string]$Kind,
        $State = $null, [switch]$Ensure)
    $absolute = [IO.Path]::GetFullPath($StatePath)
    $root = Split-Path -Parent $absolute
    $layout = Get-FlowArtifactLayout $absolute $State
    if ($layout -notin @(1,2)) { throw 'Unsupported Flow artifact layout' }
    $name = [IO.Path]::GetFileName($absolute)
    # Timeline-only observations can precede state initialization. Refresh an
    # existing legacy presentation without choosing its layout for new state/locks.
    if (-not (Test-Path -LiteralPath $absolute) -and $Kind -in @('summary-json','summary-md')) {
        $legacySummary = Join-Path $root $(if ($Kind -eq 'summary-json') { 'execution-summary.json' } else { 'execution-summary.md' })
        if (Test-Path -LiteralPath $legacySummary -PathType Leaf) { return $legacySummary }
    }
    if ($layout -eq 1) {
        $paths = @{backup="$absolute.bak";'controller-lock'="$absolute.controller.lock";'execution-lock'="$absolute.execution.lock";
            inputs=(Join-Path $root 'execution-evidence');runs=(Join-Path $root 'execution-evidence');evidence=(Join-Path $root 'execution-evidence');
            'summary-json'=(Join-Path $root 'execution-summary.json');'summary-md'=(Join-Path $root 'execution-summary.md')}
    } else {
        $paths = @{backup=(Join-Path $root ".runtime/controller/$name.bak");'controller-lock'=(Join-Path $root ".runtime/controller/$name.controller.lock");
            'execution-lock'=(Join-Path $root ".runtime/controller/$name.execution.lock");inputs=(Join-Path $root '.runtime/runs/inputs');
            runs=(Join-Path $root '.runtime/runs');evidence=(Join-Path $root 'evidence/execution');
            'summary-json'=(Join-Path $root 'records/execution-summary.json');'summary-md'=(Join-Path $root 'records/execution-summary.md')}
    }
    $result = [IO.Path]::GetFullPath($paths[$Kind])
    if ($Ensure) {
        $directory = if ($Kind -in @('inputs','runs','evidence')) { $result } else { Split-Path -Parent $result }
        [void][IO.Directory]::CreateDirectory($directory)
    }
    return $result
}

function Resolve-FlowEvidencePath([string]$StatePath, [string]$Path) {
    if (-not $Path -or (Test-Path -LiteralPath $Path -PathType Leaf)) { return $Path }
    $normalized = $Path.Replace('\','/')
    # A moved change may still record its original absolute evidence location.
    # Resolve only its known evidence subtree; callers still verify the saved hash.
    if ($normalized -match '(?:^|/)(evidence/execution|execution-evidence)/(.+)$') {
        $root = [IO.Path]::GetFullPath((Split-Path -Parent $StatePath)).TrimEnd('\','/')
        $candidate = [IO.Path]::GetFullPath((Join-Path $root ($matches[1] + '/' + $matches[2])))
        if ($candidate.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -and
            (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate }
    }
    return $Path
}

function Get-FlowDisplayedEvidence([string]$StatePath, $Evidence) {
    if ($Evidence -and $Evidence.PSObject.Properties['archive']) {
        $copy = $Evidence.PSObject.Copy()
        $copy.archive = Resolve-FlowEvidencePath $StatePath $Evidence.archive
        return $copy
    }
    return $Evidence
}
