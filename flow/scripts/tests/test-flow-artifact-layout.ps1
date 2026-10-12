$ErrorActionPreference = 'Stop'
$scripts = Split-Path -Parent $PSScriptRoot
. (Join-Path $scripts 'flow-artifact-paths.ps1')
$controller = Join-Path $scripts 'flow-test-controller.ps1'
$runtime = (Get-Process -Id $PID).Path
$temp = Join-Path ([IO.Path]::GetTempPath()) ('flow-layout-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temp)
function Signed-State([string]$Path, [int]$Layout) {
    $state = [ordered]@{schemaVersion=1;phase='TEST_DESIGN_DRAFT';authorization=@{maxPhase='design'};revisions=@{test='revision';sut='revision'};runs=@();history=@('preserve');integrityHash=''}
    if ($Layout -eq 2) { $state.artifactLayout = 2 }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $state.integrityHash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($state | ConvertTo-Json -Depth 16 -Compress))) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    [IO.File]::WriteAllText($Path, ($state | ConvertTo-Json -Depth 16), [Text.UTF8Encoding]::new($false))
}
function Files([string]$Root) { return @(Get-ChildItem -LiteralPath $Root -File -Recurse -Force | ForEach-Object { $_.FullName + ':' + (Get-FileHash $_.FullName).Hash }) -join "`n" }
try {
    $absent = Join-Path $temp 'absent/automation-state.yaml'
    $before = Files $temp
    $output = @(& $runtime -NoProfile -File $controller status -StatePath $absent 2>&1)
    if ($LASTEXITCODE -eq 0 -or (Files $temp) -ne $before -or (Test-Path (Split-Path -Parent $absent))) { throw 'Absent read-only status created files' }
    foreach ($layout in @(1,2)) {
        $state = Join-Path $temp "$layout/automation-state.yaml"
        Signed-State $state $layout
        if ((Get-FlowArtifactLayout $state) -ne $layout) { throw 'Layout selection failed' }
        $before = Files (Split-Path -Parent $state)
        foreach ($command in @('status','next')) {
            $output = @(& $runtime -NoProfile -File $controller $command -StatePath $state 2>&1)
            if ($LASTEXITCODE -ne 0) { throw "$command failed: $output" }
        }
        if ((Files (Split-Path -Parent $state)) -ne $before) { throw 'Read-only observation created auxiliary content' }
        $backup = Get-FlowArtifactPath $state backup -Ensure
        Copy-Item -LiteralPath $state -Destination $backup
        [IO.File]::WriteAllText($state, 'corrupt main')
        $before = Files (Split-Path -Parent $state)
        $output = @(& $runtime -NoProfile -File $controller status -StatePath $state 2>&1)
        if ($LASTEXITCODE -ne 0 -or ($output -join "`n") -notmatch 'preserve') { throw 'Signed backup not readable' }
        if ((Files (Split-Path -Parent $state)) -ne $before) { throw 'Read-only backup observation changed state' }
        $lockPath = Get-FlowArtifactPath $state controller-lock -Ensure
        $lock = [IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None')
        try {
            $output = @(& $runtime -NoProfile -File $controller block -StatePath $state -Reason test 2>&1)
            if ($LASTEXITCODE -eq 0 -or ($output -join "`n") -notmatch 'ERROR_STATE_BUSY') { throw 'Controller lock failed' }
        } finally { $lock.Dispose() }
    }
    foreach ($subtree in @('execution-evidence','evidence/execution')) {
        $source = Join-Path $temp ('move-' + [guid]::NewGuid().ToString('N'))
        $evidence = Join-Path $source "$subtree/receipt.json"
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $evidence))
        [IO.File]::WriteAllText($evidence, '{"result":"PASS"}')
        $hash = (Get-FileHash $evidence).Hash
        $archive = "$source-archive"
        Move-Item -LiteralPath $source -Destination $archive
        $resolved = Resolve-FlowEvidencePath (Join-Path $archive 'automation-state.yaml') $evidence
        if (-not $resolved.StartsWith($archive) -or (Get-FileHash $resolved).Hash -ne $hash) { throw 'Moved evidence failed to resolve' }
        $record = [pscustomobject]@{path='original';archive=$evidence;sha256=$hash}
        $displayed = Get-FlowDisplayedEvidence (Join-Path $archive 'automation-state.yaml') $record
        if ($displayed.archive -ne $resolved -or $record.archive -ne $evidence) { throw 'Display resolution altered canonical state evidence' }
        if ((Resolve-FlowEvidencePath (Join-Path $archive 'automation-state.yaml') "$source/$subtree/../../outside.json") -ne "$source/$subtree/../../outside.json") { throw 'Evidence traversal accepted' }
    }
    $mixed = Join-Path $temp 'mixed/automation-state.yaml'
    Signed-State $mixed 2
    Copy-Item -LiteralPath $mixed -Destination (Get-FlowArtifactPath $mixed backup -Ensure)
    Copy-Item -LiteralPath $mixed -Destination "$mixed.bak"
    [IO.File]::WriteAllText($mixed, 'corrupt main')
    $before = Files (Split-Path -Parent $mixed)
    $output = @(& $runtime -NoProfile -File $controller status -StatePath $mixed 2>&1)
    if ($LASTEXITCODE -eq 0 -or ($output -join "`n") -notmatch 'Backup layouts conflict' -or (Files (Split-Path -Parent $mixed)) -ne $before) { throw 'Ambiguous backups silently selected stale history' }
    Write-Output '[FLOW_ARTIFACT_LAYOUT_TEST] PASS: legacy/new, read-only, backup, locks, relocated evidence'
} finally {
    $absolute = [IO.Path]::GetFullPath($temp)
    if ($absolute.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()),[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $absolute -Leaf) -like 'flow-layout-*') { Remove-Item -LiteralPath $absolute -Recurse -Force }
}
