# Local loopback-only fixture for the controlled certification.
function Write-Json([string]$Path, $Value) {
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { [void](New-Item -ItemType Directory -Path $parent -Force) }
    [IO.File]::WriteAllText($Path, ($Value | ConvertTo-Json -Depth 16), [Text.UTF8Encoding]::new($false))
}

function Initialize-Git([string]$Path) {
    [void](New-Item -ItemType Directory -Path $Path -Force)
    & git -C $Path init --quiet
    & git -C $Path config user.email runtime-v2@example.invalid
    & git -C $Path config user.name runtime-v2-tests
    & git -C $Path config core.autocrlf false
}

function Commit-All([string]$Path, [string]$Message) {
    & git -C $Path add .
    & git -C $Path commit --quiet -m $Message
    if ($LASTEXITCODE -ne 0) { throw "git commit failed: $Path" }
    return (& git -C $Path rev-parse HEAD).Trim().ToLowerInvariant()
}

function Get-FreePort {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    try { return ([Net.IPEndPoint]$listener.LocalEndpoint).Port } finally { $listener.Stop() }
}

function Test-PortAvailable([int]$Port) {
    $listener = $null
    try {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $Port)
        $listener.Start()
        return $true
    } catch { return $false } finally { if ($null -ne $listener) { try { $listener.Stop() } catch {} } }
}

$serverScript = @'
param(
    [ValidateSet('provider','sut')] [string]$Mode,
    [int]$Port,
    [string]$Application = 'sample-sut',
    [string]$Profile = 'dev',
    [ValidateSet('good','mismatch','missing','health-fail')] [string]$TargetMode = 'good',
    [switch]$NoEvidence,
    [string]$SensitiveValue = ''
)
$ErrorActionPreference = 'Stop'
if ($Mode -eq 'sut') {
    if (-not $NoEvidence) { Write-Output "CONFIG_CONSUMED $Application/$Profile" }
    if (-not [string]::IsNullOrWhiteSpace($SensitiveValue)) { Write-Output "credential=$SensitiveValue" }
}
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $Port)
$listener.Start()
try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $stream = $client.GetStream()
            $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII, $false, 1024, $true)
            $requestLine = $reader.ReadLine()
            while (-not [string]::IsNullOrEmpty($reader.ReadLine())) {}
            $path = if ($requestLine -match '^\S+\s+(\S+)') { $matches[1] } else { '/' }
            $status = 200
            $body = '{"status":"UP"}'
            if ($Mode -eq 'provider' -and $path -eq '/actuator/health' -and $TargetMode -eq 'health-fail') {
                $status = 503; $body = '{"status":"DOWN"}'
            } elseif ($Mode -eq 'provider' -and $path -eq "/$Application/$Profile") {
                if ($TargetMode -eq 'missing') { $status = 404; $body = '{"error":"missing"}' }
                elseif ($TargetMode -eq 'mismatch') { $body = '{"name":"wrong","profiles":["dev"],"propertySources":[]}' }
                else { $body = "{`"name`":`"$Application`",`"profiles`":[`"$Profile`"],`"propertySources`":[]}" }
            } elseif ($Mode -eq 'provider' -and $path -match '^/(sample-sut-[2-4])/dev$') {
                $body = "{`"name`":`"$($matches[1])`",`"profiles`":[`"dev`"],`"propertySources`":[]}"
            } elseif ($path -ne '/actuator/health') { $status = 404; $body = '{"error":"not-found"}' }
            $reason = if ($status -eq 200) { 'OK' } else { 'Not Found' }
            $bytes = [Text.Encoding]::UTF8.GetBytes($body)
            $header = "HTTP/1.1 $status $reason`r`nContent-Type: application/json`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n"
            $headerBytes = [Text.Encoding]::ASCII.GetBytes($header)
            $stream.Write($headerBytes, 0, $headerBytes.Length)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $client.Dispose() }
    }
} finally { $listener.Stop() }
'@

function New-Fixture([string]$Name, [string]$TargetMode = 'good', [bool]$EmitEvidence = $true, [int]$SuiteExit = 0, [string]$SensitiveValue = '', [int]$SuiteDelaySeconds = 0, [int]$SutCount = 1) {
    $orch = Join-Path $root $Name
    $testRepo = Join-Path $orch 'system-test'
    $providerRepo = Join-Path $orch 'config-provider'
    $sutRepo = Join-Path $orch 'sample-sut'
    Initialize-Git $providerRepo; Initialize-Git $sutRepo; Initialize-Git $testRepo
    $providerPort = Get-FreePort
    $sutPort = Get-FreePort

    [void](New-Item -ItemType Directory -Path (Join-Path $providerRepo 'src\main\resources') -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $providerRepo 'config\sample-sut') -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $providerRepo 'scripts') -Force)
    Set-Content -LiteralPath (Join-Path $providerRepo 'pom.xml') -Encoding utf8 -NoNewline -Value '<project />'
    Set-Content -LiteralPath (Join-Path $providerRepo 'src\main\resources\application-native.yml') -Encoding utf8 -NoNewline -Value 'spring: {}'
    Set-Content -LiteralPath (Join-Path $providerRepo 'config\sample-sut\application-dev.yml') -Encoding utf8 -NoNewline -Value 'feature: enabled'
    Set-Content -LiteralPath (Join-Path $providerRepo 'scripts\fake-http.ps1') -Encoding utf8 -NoNewline -Value $serverScript
    Set-Content -LiteralPath (Join-Path $providerRepo 'scripts\start-native.ps1') -Encoding utf8 -NoNewline -Value $serverScript
    $providerRevision = Commit-All $providerRepo 'provider fixture'

    Set-Content -LiteralPath (Join-Path $sutRepo 'README.md') -Encoding utf8 -NoNewline -Value 'sut fixture'
    Set-Content -LiteralPath (Join-Path $sutRepo 'fake-http.ps1') -Encoding utf8 -NoNewline -Value $serverScript
    $sutRevision = Commit-All $sutRepo 'sut fixture'

    [void](New-Item -ItemType Directory -Path (Join-Path $testRepo 'config\environments') -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $testRepo 'config\services\sample-sut') -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $testRepo 'changes\__flow_controlled_certification__') -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $testRepo 'scripts') -Force)
    $sutServerScript = $serverScript.Replace("[ValidateSet('provider','sut')] [string]`$Mode,", "[ValidateSet('provider','sut')] [string]`$Mode = 'sut',").Replace('[int]$Port,', "[int]`$Port = $sutPort,")
    if (-not $EmitEvidence) { $sutServerScript = $sutServerScript.Replace('[switch]$NoEvidence,', '[switch]$NoEvidence = $true,') }
    if (-not [string]::IsNullOrWhiteSpace($SensitiveValue)) { $sutServerScript = $sutServerScript.Replace("[string]`$SensitiveValue = ''", "[string]`$SensitiveValue = '$SensitiveValue'") }
    Set-Content -LiteralPath (Join-Path $testRepo 'config\services\sample-sut\start-system-test.ps1') -Encoding utf8 -NoNewline -Value $sutServerScript
    Set-Content -LiteralPath (Join-Path $testRepo 'scripts\run-suite.ps1') -Encoding utf8 -NoNewline -Value "Write-Output 'suite'; Start-Sleep -Seconds $SuiteDelaySeconds; exit $SuiteExit"

    $descriptor = [ordered]@{
        schemaVersion=1; id='local'; playbook='docs/local-integration-playbook.md'
        configurationProvider=[ordered]@{ kind='spring-config-native'; repository='${ORCH_ROOT}/config-provider'; baseUri="http://127.0.0.1:$providerPort"; configRoot='config'; serviceRef='config-provider' }
        resources=@([ordered]@{ id='config-provider'; kind='configuration-provider'; lifecycle='managed'; executable='powershell.exe'; arguments=@('-NoProfile','-ExecutionPolicy','Bypass','-File','scripts/start-native.ps1','-Mode','provider','-Port',[string]$providerPort,'-TargetMode',$TargetMode); workingDirectory='${ORCH_ROOT}/config-provider'; port=$providerPort; readinessProbe='provider-health'; identityProbe='provider-identity'; dependsOn=@() })
        probes=@(
            [ordered]@{ id='provider-identity'; stage='runtime'; kind='http'; method='GET'; url="http://127.0.0.1:$providerPort/sample-sut/dev"; expectStatus=200; expectBodyRegex='"name":"sample-sut"'; failureCategory='CONFIG_INFRA' },
            [ordered]@{ id='provider-health'; stage='runtime'; kind='http'; method='GET'; url="http://127.0.0.1:$providerPort/actuator/health"; expectStatus=200; failureCategory='CONFIG_INFRA' },
            [ordered]@{ id='sut-health'; stage='runtime'; kind='http'; method='GET'; url="http://127.0.0.1:$sutPort/actuator/health"; expectStatus=200; failureCategory='CONFIG_INFRA' }
        )
        evidenceContracts=@([ordered]@{ id='config-consumption'; kind='log-regex'; pattern='CONFIG_CONSUMED\s+sample-sut/dev' })
    }
    Write-Json (Join-Path $testRepo 'config\environments\local.json') $descriptor
    $manifest = [ordered]@{
        schemaVersion=2; stage='design'; fixtureSchema=@(); environment=[ordered]@{ id='local'; descriptor='config/environments/local.json' }
        configuration=[ordered]@{ environmentFile='.env.local'; ownership='human'; targets=@([ordered]@{ application='sample-sut'; profile='dev'; relativeFile='config/sample-sut/application-dev.yml'; endpoint='/sample-sut/dev'; sutEvidence=[ordered]@{ kind='log-pattern'; patternId='config-consumption' } }) }
        suts=@([ordered]@{ id='sample-sut'; repository='${ORCH_ROOT}/sample-sut'; revision=$sutRevision; lifecycle='managed'; startContract='config/services/sample-sut/start-system-test.ps1'; healthProbe='sut-health' })
        harness=[ordered]@{ revision=('b' * 64) }
        runner=[ordered]@{ workingDirectory='${TEST_ROOT}'; command=@('powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File','scripts/run-suite.ps1'); failureCategory='SUT_BUSINESS' }
    }
    $manifestPath = Join-Path $testRepo 'changes\__flow_controlled_certification__\manifest.json'
    for ($sutIndex = 2; $sutIndex -le $SutCount; $sutIndex++) {
        $extraId = "sample-sut-$sutIndex"
        $extraRepo = Join-Path $orch $extraId
        Initialize-Git $extraRepo
        Set-Content -LiteralPath (Join-Path $extraRepo 'README.md') -Value $extraId
        $extraRevision = Commit-All $extraRepo 'additional SUT fixture'
        $extraPort = Get-FreePort
        $extraConfig = Join-Path $providerRepo "config/$extraId"
        $extraStart = Join-Path $testRepo "config/services/$extraId"
        [void](New-Item -ItemType Directory -Path $extraConfig,$extraStart -Force)
        Set-Content -LiteralPath (Join-Path $extraConfig 'application-dev.yml') -Value 'feature: enabled'
        $extraScript = $sutServerScript.Replace("'sample-sut'", "'$extraId'").Replace("[int]`$Port = $sutPort,", "[int]`$Port = $extraPort,")
        Set-Content -LiteralPath (Join-Path $extraStart 'start-system-test.ps1') -Value $extraScript
        $manifest.configuration.targets += [ordered]@{ application=$extraId; profile='dev'; relativeFile="config/$extraId/application-dev.yml"; endpoint="/$extraId/dev"; sutEvidence=@{ kind='log-pattern'; patternId="consumption-$extraId" } }
        $manifest.suts += [ordered]@{ id=$extraId; repository=('${ORCH_ROOT}/' + $extraId); revision=$extraRevision; lifecycle='managed'; startContract="config/services/$extraId/start-system-test.ps1"; healthProbe="health-$extraId" }
        $descriptor.probes += [ordered]@{ id="health-$extraId"; stage='runtime'; kind='http'; url="http://127.0.0.1:$extraPort/actuator/health"; expectStatus=200; failureCategory='CONFIG_INFRA' }
        $descriptor.evidenceContracts += [ordered]@{ id="consumption-$extraId"; kind='log-regex'; pattern="CONFIG_CONSUMED\s+$extraId/dev" }
    }
    if ($SutCount -gt 1) {
        [void](Commit-All $providerRepo 'additional configuration targets')
        Write-Json (Join-Path $testRepo 'config/environments/local.json') $descriptor
    }
    Write-Json $manifestPath $manifest
    Set-Content -LiteralPath (Join-Path $testRepo '.env.local') -Encoding utf8 -NoNewline -Value $(if ([string]::IsNullOrWhiteSpace($SensitiveValue)) { '' } else { "FIXTURE_VALUE=$SensitiveValue" })
    [void](Commit-All $testRepo 'runtime design')
    $resolvedPath = Join-Path $testRepo 'changes\__flow_controlled_certification__\resolved-manifest.json'
    $resolveOutput = @(& $resolver -OrchRoot $orch -SystemTestRepo $testRepo -ManifestPath $manifestPath -OutputPath $resolvedPath 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "resolver failed: $($resolveOutput -join ' | ')" }
    $resolved = Get-Content -LiteralPath $resolvedPath -Raw -Encoding utf8 | ConvertFrom-Json
    return [pscustomobject]@{ orch=$orch; testRepo=$testRepo; providerRepo=$providerRepo; providerPort=$providerPort; sutPort=$sutPort; resolved=$resolvedPath; fingerprint=[string]$resolved.configurationFingerprint; report=(Join-Path $orch 'runtime-result.json') }
}
