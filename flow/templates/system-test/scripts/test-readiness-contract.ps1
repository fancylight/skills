# Shared schema/readiness contracts. These helpers perform no database or state writes.
function Get-ReadinessHash([string]$Text) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Assert-TestFixtureSchema($Manifest, [switch]$Required) {
    if ($Manifest.PSObject.Properties.Name -notcontains 'fixtureSchema') {
        if ($Required) { throw 'FIXTURE_SCHEMA_MISSING: declare fixtureSchema, including an explicit empty array when no storage is required' }
        return
    }
    if ($null -eq $Manifest.fixtureSchema -or $Manifest.fixtureSchema -isnot [array]) { throw 'FIXTURE_SCHEMA_INVALID: fixtureSchema must be an array' }
    $ids=@{}
    foreach ($item in @($Manifest.fixtureSchema)) {
        foreach ($field in @('id','engine','database','table')) {
            if ($item.$field -isnot [string] -or [string]::IsNullOrWhiteSpace($item.$field)) { throw "FIXTURE_SCHEMA_INVALID: $field must be a nonempty string" }
        }
        if ($item.source.paths -isnot [array] -or @($item.source.paths | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count) { throw 'FIXTURE_SCHEMA_INVALID: source.paths must be a nonempty string array' }
        if ($item.fixtureSource -isnot [string] -or $item.dataSource.application -isnot [string] -or $item.dataSource.propertyPrefix -isnot [string]) { throw 'FIXTURE_SCHEMA_INVALID: fixture and data source references must be strings' }
        if ($item.engine -ne 'mongodb' -and ($item.columns -isnot [array] -or @($item.columns | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count)) { throw 'FIXTURE_SCHEMA_INVALID: relational columns must be a nonempty string array' }
        if ($null -ne $item.uniqueConstraints -and $item.uniqueConstraints -isnot [array]) { throw 'FIXTURE_SCHEMA_INVALID: uniqueConstraints must be an array' }
        if (-not $item.id -or $item.id -notmatch '^[a-zA-Z0-9][a-zA-Z0-9_.-]*$' -or $ids.ContainsKey([string]$item.id)) { throw 'FIXTURE_SCHEMA_INVALID: missing or duplicate schema ID' }
        $ids[[string]$item.id]=$true
        if ($item.engine -notin @('mysql','postgresql','mongodb') -or -not $item.database -or -not $item.table) { throw "FIXTURE_SCHEMA_INVALID: engine/database/table required for $($item.id)" }
        if ($item.engine -eq 'postgresql' -and -not $item.schema) { throw "FIXTURE_SCHEMA_INVALID: PostgreSQL schema required for $($item.id)" }
        if (-not $item.dataSource.application -or -not $item.dataSource.propertyPrefix -or @($Manifest.configuration.targets | Where-Object application -eq $item.dataSource.application).Count -ne 1) { throw "FIXTURE_SCHEMA_INVALID: data source must identify one configuration target for $($item.id)" }
        if (-not $item.source.sut -or @($Manifest.suts | Where-Object id -eq $item.source.sut).Count -ne 1 -or @($item.source.paths | Where-Object { $_ }).Count -eq 0 -or -not $item.fixtureSource) { throw "FIXTURE_SCHEMA_INVALID: pinned SUT source and fixture source required for $($item.id)" }
        foreach ($path in @($item.source.paths)+@($item.fixtureSource)) {
            if ([IO.Path]::IsPathRooted([string]$path) -or ([string]$path).Replace('\','/').Split('/') -contains '..') { throw 'FIXTURE_SCHEMA_INVALID: source paths must be repository relative' }
        }
        if ($item.engine -eq 'mongodb') {
            if ($item.collectionPolicy -notin @('existing','create-on-write')) { throw "FIXTURE_SCHEMA_INVALID: Mongo collection policy required for $($item.id)" }
        } elseif (@($item.columns | Where-Object { $_ }).Count -eq 0) { throw "FIXTURE_SCHEMA_INVALID: relational columns required for $($item.id)" }
        if (@($item.columns | Sort-Object -Unique).Count -ne @($item.columns).Count) { throw 'FIXTURE_SCHEMA_INVALID: duplicate columns' }
        foreach ($constraint in @($item.uniqueConstraints)) {
            if ($constraint -isnot [array] -or $constraint.Count -eq 0 -or @($constraint | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0 -or @($constraint | Sort-Object -Unique).Count -ne $constraint.Count) { throw 'FIXTURE_SCHEMA_INVALID: uniqueConstraints must contain nonempty unique column arrays' }
        }
    }
    if (@($Manifest.fixtureSchema).Count -gt 0 -and @($Manifest.runner.prepare | Where-Object { $_ }).Count -eq 0) { throw 'FIXTURE_SCHEMA_INVALID: storage contracts require runner.prepare' }
}

function Get-TestReadinessCheckIds($Resolved) {
    return @($Resolved.fixtureSchema | ForEach-Object { 'schema-' + [string]$_.id } | Sort-Object)
}

function Assert-TestReadinessReport($Resolved, $Report, [string]$RunId, [string[]]$ScenarioIds) {
    if ($null -eq $Report -or $Report.schemaVersion -ne 1 -or $Report.mode -ne 'runtime-readiness' -or
        $Report.configurationFingerprint -ne $Resolved.configurationFingerprint -or $Report.executionContractHash -ne $Resolved.executionContractHash -or
        -not $RunId -or $Report.runId -ne $RunId -or
        (@($Report.scenarioIds | Sort-Object) -join ',') -ne (@($ScenarioIds | Sort-Object) -join ',')) { throw '[TEST_HARNESS] runtime readiness report binding mismatch' }
    $expected=@(Get-TestReadinessCheckIds $Resolved)
    $observed=@($Report.checks | ForEach-Object { [string]$_.id } | Sort-Object)
    if (($expected -join ',') -ne ($observed -join ',')) { throw '[TEST_HARNESS] runtime readiness checks are missing, duplicated or outside the contract' }
    foreach ($check in @($Report.checks)) {
        if ($check.readOnly -ne $true -or $check.result -notin @('PASS','BLOCKED','FAIL') -or -not $check.detail) { throw '[TEST_HARNESS] runtime readiness check is incomplete' }
        if ($check.result -ne 'PASS') {
            $category=if ($check.category -in @('CONFIG_INFRA','DATA_SCHEMA_CONTRACT','TEST_HARNESS')) { $check.category } else { 'UNDETERMINED' }
            throw "[$category] storage readiness failed; inspect preparation-report.json"
        }
        if ($check.category -ne 'NONE') { throw '[TEST_HARNESS] successful readiness check has a failure category' }
    }
    if ($Report.result -ne 'PASS') { throw '[TEST_HARNESS] runtime readiness did not pass' }
}

function Get-TestRequiredReferences($Resolved) {
    $names=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($probe in @($Resolved.probes | Where-Object stage -eq 'preflight')) {
        foreach ($key in @('hostRef','portRef','urlRef','connectionRef','clientRef')) { if ($probe.$key) { [void]$names.Add([string]$probe.$key) } }
    }
    foreach ($target in @($Resolved.configuration.targets | Where-Object { $_ })) {
        if (Test-Path -LiteralPath $target.absoluteFile -PathType Leaf) {
            $content=Get-Content -LiteralPath $target.absoluteFile -Raw -Encoding utf8
            foreach ($match in [regex]::Matches($content,'\$\{(?<name>[A-Z][A-Z0-9_]*)\}')) { [void]$names.Add($match.Groups['name'].Value) }
        }
    }
    return @($names | Sort-Object)
}

function Get-TestStaticCheckKeys($Resolved, [bool]$Execution=$true) {
    $keys=@('controller-binding|','resolved-contract-integrity|','system-test-revision|','resolved-manifest-scope|','input-manifest|','input-descriptor|','provider-revision|configuration-provider','configuration-revision|configuration-provider','environment-file|')
    foreach ($sut in @($Resolved.suts)) {
        $keys += "sut-revision|$($sut.id)","sut-start-contract|$($sut.id)"
        if ($Execution) { $keys += "sut-artifact|$($sut.id)" }
    }
    foreach ($target in @($Resolved.configuration.targets | Where-Object { $_ })) { $keys += "target-$($target.application)-$($target.profile)|" }
    foreach ($name in @(Get-TestRequiredReferences $Resolved)) { $keys += 'reference-' + (Get-ReadinessHash $name).Substring(0,12) + '|' }
    foreach ($resource in @($Resolved.resources | Where-Object lifecycle -eq 'managed')) { $keys += "managed-tool-$($resource.id)|$($resource.id)","managed-port-$($resource.id)|$($resource.id)" }
    foreach ($probe in @($Resolved.probes | Where-Object stage -eq 'preflight')) { $keys += "probe-$($probe.id)|$($probe.id)" }
    return @($keys | Sort-Object -Unique)
}

function Assert-TestStaticReport($Resolved,$Report) {
    if ($Report.result -ne 'PASS') { return } # Partial failure evidence is retained for diagnosis.
    if ($Report.scope -ne 'static-prerequisites' -or $Report.runtimeReadiness -ne 'NOT_CHECKED' -or $Report.executionContractHash -ne $Resolved.executionContractHash) { throw 'Static verification must not claim runtime readiness' }
    $observed=@($Report.steps | ForEach-Object { "$($_.stepId)|$($_.resourceId)" })
    if (@($observed | Sort-Object -Unique).Count -ne $observed.Count -or @($Report.steps | Where-Object result -ne 'PASS').Count) { throw 'Static PASS contains duplicate or unsuccessful checks' }
    foreach ($key in @(Get-TestStaticCheckKeys $Resolved)) { if ($key -notin $observed) { throw "Missing required static check: $key" } }
}

function Invoke-TestDependencyCheck($Resolved) {
    $check=@($Resolved.runner.check | Where-Object { $_ })
    if (-not $check.Count) { return }
    $remaining=30000
    if ($env:FLOW_EXECUTION_DEADLINE) { $remaining=[Math]::Min($remaining,([datetime]::Parse($env:FLOW_EXECUTION_DEADLINE).ToUniversalTime().AddSeconds(-120)-[datetime]::UtcNow).TotalMilliseconds) }
    if ($remaining -le 0) { throw '[TEST_HARNESS] execution budget exhausted before dependency check' }
    # Use the same reviewed environment as the runner; never print values or child output.
    $saved=@{}; $process=$null; $output=[IO.Path]::GetTempFileName(); $errorFile=[IO.Path]::GetTempFileName()
    try {
        $envPath=Join-Path $Resolved.runner.workingDirectory $Resolved.configuration.environmentFile
        foreach ($line in Get-Content -LiteralPath $envPath -Encoding utf8) {
            if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=') { $name=$Matches[1]; if (-not $saved.ContainsKey($name)) { $saved[$name]=[Environment]::GetEnvironmentVariable($name) }; [Environment]::SetEnvironmentVariable($name,$line.Substring($line.IndexOf('=')+1).Trim().Trim('"',"'")) }
        }
        $arguments=@($check | Select-Object -Skip 1 | ForEach-Object { if ($_ -match '"') { throw 'Dependency check tokens cannot contain embedded quotes' }; '"'+[string]$_+'"' })
        $process=Start-Process -FilePath $check[0] -ArgumentList $arguments -WorkingDirectory $Resolved.runner.workingDirectory -WindowStyle Hidden -PassThru -RedirectStandardOutput $output -RedirectStandardError $errorFile
        $null=$process.Handle
        if (-not $process.WaitForExit([int]$remaining)) { & taskkill.exe /PID $process.Id /T /F 2>$null | Out-Null; throw '[TEST_HARNESS] dependency check timed out' }
        $process.Refresh()
        if ($process.ExitCode -ne 0) { throw '[TEST_HARNESS] actual interpreter/import check failed; no environment preparation was started' }
    } finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name,$saved[$name]) }
        Remove-Item -LiteralPath $output,$errorFile -Force -ErrorAction SilentlyContinue
        if ($process) { $process.Dispose() }
    }
}

function Get-TestControlPlaneFiles([string]$Root) {
    foreach ($name in @('flow-test.ps1','flow-test-controller.ps1','controller-execution.ps1','controller-scope-review.ps1','flow-artifact-paths.ps1','test-timeline.ps1','validate-test-environment.ps1','validate-test-cases.ps1','test-scope-guard.ps1','resolve-test-environment.ps1')) {
        $path=Join-Path $Root $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Control plane file missing: $name" }
        [pscustomobject]@{path=$name;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
    }
}

function Test-ControlledCertificationIsolation($State,[string]$StatePath) {
    # Bootstrap only a reserved temporary test repository. Normal certification,
    # controller integrity, selection, runtime ownership and deadlines still apply.
    if ($State.changeName -ne '__flow_controlled_certification__' -or -not $env:FLOW_CONTROLLED_CERTIFICATION_ROOT -or -not $env:FLOW_CONTROLLED_CERTIFICATION_TOKEN) { return $false }
    $root=[IO.Path]::GetFullPath($env:FLOW_CONTROLLED_CERTIFICATION_ROOT).TrimEnd('\','/')
    $temporary=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar
    if (-not $root.StartsWith($temporary,[StringComparison]::OrdinalIgnoreCase)) { return $false }
    foreach ($path in @($StatePath,$State.repositories.systemTest,$State.repositories.sut,$State.harnessCertification.root)) {
        if (-not [IO.Path]::GetFullPath($path).StartsWith($root+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    $markerPath=Join-Path $root '.controlled-certification.json'
    if (-not (Test-Path -LiteralPath $markerPath -PathType Leaf)) { return $false }
    $marker=Get-Content -LiteralPath $markerPath -Raw -Encoding utf8 | ConvertFrom-Json
    if ($marker.tokenSha256 -ne (Get-ReadinessHash $env:FLOW_CONTROLLED_CERTIFICATION_TOKEN) -or $marker.statePath -ne [IO.Path]::GetFullPath($StatePath)) { return $false }
    foreach ($repo in @($State.repositories.systemTest,$State.repositories.sut)) {
        $common=@(& git -C $repo rev-parse --path-format=absolute --git-common-dir 2>$null)
        if ($LASTEXITCODE -ne 0 -or -not ([string]$common[0]).Replace('/', '\').StartsWith(($root+'\').Replace('/','\'),[StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    return $true
}

function Get-TestControlledRunnerVersion {
    if (-not $script:FlowControlledRunnerVersion) {
        $version=@(& powershell.exe -NoProfile -NonInteractive -InputFormat None -Command '$PSVersionTable.PSVersion.ToString()')
        if ($LASTEXITCODE -ne 0 -or $version.Count -ne 1) { throw 'HARNESS_UPGRADE_REQUIRED: runner runtime is unavailable' }
        $script:FlowControlledRunnerVersion=([string]$version[0]).Trim()
    }
    return $script:FlowControlledRunnerVersion
}

function Assert-TestControlledCapability($State,[string]$StatePath,[string]$ControlPlaneRoot) {
    if (Test-ControlledCertificationIsolation $State $StatePath) { return }
    $cert=Get-Content -LiteralPath $State.harnessCertification.path -Raw -Encoding utf8 | ConvertFrom-Json
    $proof=$cert.controlled
    # The caller checks actual files itself; a legacy/project verifier's PASS is insufficient.
    $harnessRoot=[IO.Path]::GetFullPath($State.harnessCertification.root).TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar
    $requiredFiles=@('scripts/system-test.ps1','scripts/run-resolved-environment.ps1','scripts/test-runtime-contract.ps1','scripts/test-readiness-contract.ps1','scripts/schema-readiness.py','scripts/harness-certification.ps1','scripts/collect-failure-evidence.ps1','self-test/invoke-controlled-self-test.ps1','self-test/controlled-fixture.ps1','self-test/invoke-harness-self-test.ps1','self-test/harness-self-test-adapter.ps1')
    foreach ($name in $requiredFiles) {
        if (@($cert.files | Where-Object path -eq $name).Count -ne 1) { throw 'HARNESS_UPGRADE_REQUIRED: incomplete controlled file inventory' }
    }
    foreach ($file in @($cert.files)) {
        $actual=[IO.Path]::GetFullPath((Join-Path $harnessRoot $file.path))
        if (-not $actual.StartsWith($harnessRoot,[StringComparison]::OrdinalIgnoreCase) -or (Get-FileHash -LiteralPath $actual -Algorithm SHA256).Hash.ToLowerInvariant() -ne $file.sha256) { throw 'HARNESS_UPGRADE_REQUIRED: actual harness files differ from certification' }
    }
    $computed=Get-ReadinessHash (@($cert.files | Sort-Object path | ForEach-Object { "$($_.path)`n$($_.sha256)" }) -join "`n")
    if ($computed -ne $cert.harnessRevision) { throw 'HARNESS_UPGRADE_REQUIRED: harness inventory revision mismatch' }
    if ($null -eq $proof -or $proof.result -ne 'PASS' -or 'orchestrated-readiness-v1' -notin @($proof.capabilities)) { throw 'HARNESS_UPGRADE_REQUIRED: certify the actual facade/controller/runner chain in this worktree before environment preparation; see test-execution-cycle.md' }
    $path=[IO.Path]::GetFullPath((Join-Path $State.harnessCertification.root $proof.reportPath))
    $root=[IO.Path]::GetFullPath($State.harnessCertification.root).TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar
    if (-not $path.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $proof.reportHash) { throw 'HARNESS_UPGRADE_REQUIRED: controlled certification evidence drifted' }
    $report=Get-Content -LiteralPath $path -Raw -Encoding utf8 | ConvertFrom-Json
    if ($report.result -ne 'PASS' -or $report.harnessRevision -ne $cert.harnessRevision -or $report.runtime.version -ne (Get-TestControlledRunnerVersion)) { throw 'HARNESS_UPGRADE_REQUIRED: incomplete controlled certification' }
    $required=@('facade-selected-run','identity-rejection','deadline-propagation','result-reconciliation','repeat-no-input','cleanup-owned','readiness-before-sut')
    foreach ($id in $required) { if (@($report.checks | Where-Object { $_.id -eq $id -and $_.result -eq 'PASS' }).Count -ne 1) { throw "HARNESS_UPGRADE_REQUIRED: missing controlled proof $id" } }
    foreach ($file in @(Get-TestControlPlaneFiles $ControlPlaneRoot)) {
        $match=@($report.controlPlaneFiles | Where-Object path -eq $file.path)
        if ($match.Count -ne 1 -or $match[0].sha256 -ne $file.sha256) { throw 'HARNESS_UPGRADE_REQUIRED: control plane changed; recertify with the installed scripts' }
    }
    foreach ($file in @($report.evidence)) {
        $evidencePath=[IO.Path]::GetFullPath((Join-Path $State.harnessCertification.root $file.path))
        if (-not $evidencePath.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or (Get-FileHash -LiteralPath $evidencePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $file.sha256) { throw 'HARNESS_UPGRADE_REQUIRED: controlled raw evidence drifted' }
    }
    if (@($report.evidence).Count -eq 0) { throw 'HARNESS_UPGRADE_REQUIRED: controlled raw evidence missing' }
}
