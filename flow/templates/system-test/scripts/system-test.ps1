[CmdletBinding()]
param(
  [Parameter(Position=0, Mandatory=$true)]
  [ValidateSet('doctor','up','run','down','cleanup','restart')]
  [string]$Command,
  [Parameter(Mandatory=$true)]
  [string]$Change,
  [ValidateSet('ui-mock','api','e2e','cdc','all')]
  [string]$Suite = 'all',
  [ValidateSet('orchestrated','standalone')]
  [string]$ExecutionMode = 'standalone',
  [string]$EnvFile = '.env.local',
  [string]$OrchRoot = '',
  [string]$HarnessCertificationPath = '',
  [string]$HarnessAdapterPath = '',
  [string]$HarnessSelfTestScenario = '',
  [string]$HarnessSelfTestToken = '',
  [string]$StructuredResultPath = '',
  [string]$ConfigurationFingerprint = '',
  [ValidateRange(1000, 1800000)]
  [int]$SuiteTimeoutMs = 600000,
  [string[]]$ScenarioIds,
  [string]$ManagedJavaHome = '',
  [switch]$HarnessSelfTest,
  [switch]$ResidentEnvironment,
  [string]$ServiceId
)

$ErrorActionPreference = 'Stop'
$invocationStarted = [datetime]::UtcNow
$explicitEnvFile = $PSBoundParameters.ContainsKey('EnvFile')
if ($ResidentEnvironment) {
  if ($ExecutionMode -ne 'standalone' -or $HarnessSelfTest -or $Command -eq 'cleanup') { throw 'Use the resident environment with standalone up, doctor, restart, down or run.' }
  if ($Change -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$' -or $Change.EndsWith('.')) { throw 'Invalid change directory name.' }
}
if (($Command -eq 'restart') -ne [bool]$ServiceId -or ($Command -eq 'restart' -and -not $ResidentEnvironment)) { throw 'Specify -ServiceId with resident restart only.' }
. (Join-Path $PSScriptRoot 'test-runtime-contract.ps1')
$hasScenarioSelection = $PSBoundParameters.ContainsKey('ScenarioIds')
if ($hasScenarioSelection -and @($ScenarioIds).Count -eq 0) { throw '[TEST_HARNESS] scenario selection requires a nonempty selection' }
if ($hasScenarioSelection -and $ExecutionMode -eq 'orchestrated') {
  if (-not $env:FLOW_EXECUTION_STATE) { throw '[TEST_HARNESS] formal slices require flow-test.ps1 and a registered active run' }
  $registeredRaw=Get-Content -LiteralPath $env:FLOW_EXECUTION_STATE -Raw -Encoding utf8
  $registered = if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $registeredRaw | ConvertFrom-Json -DateKind String } else { $registeredRaw | ConvertFrom-Json }
  $registeredHash=$registered.integrityHash
  $registered.integrityHash=''
  $sha=[Security.Cryptography.SHA256]::Create()
  try { $actualHash=-join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($registered | ConvertTo-Json -Depth 16 -Compress))) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
  $registered.integrityHash=$registeredHash
  if ($registeredHash -ne $actualHash -and $registeredHash -ne (Get-TestStateIntegrityHashFromRaw $registeredRaw)) { throw '[TEST_HARNESS] controller state integrity mismatch' }
  $active = $registered.activeRun
  if ($registered.phase -ne 'TEST_EXECUTING' -or $active.runId -ne $env:FLOW_EXECUTION_RUN -or $active.executionKey -ne $env:FLOW_EXECUTION_KEY -or $registered.changeName -ne $Change -or
      (@($active.scenarioIds | Sort-Object) -join ',') -ne (@($ScenarioIds | Sort-Object) -join ',') -or
      [IO.Path]::GetFullPath($active.evidence) -ne [IO.Path]::GetFullPath($StructuredResultPath)) { throw '[TEST_HARNESS] registered slice differs from invocation' }
  if ([DateTime]::UtcNow -ge [DateTime]::Parse($active.deadlineUtc).ToUniversalTime().AddSeconds(-120)) { throw '[TEST_HARNESS] execution budget exhausted' }
  $env:FLOW_EXECUTION_DEADLINE = [string]$active.deadlineUtc
}
$TestRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if ($hasScenarioSelection -and $ExecutionMode -eq 'orchestrated' -and [IO.Path]::GetFullPath($registered.repositories.systemTest).TrimEnd('\','/') -ne $TestRoot.TrimEnd('\','/')) { throw '[TEST_HARNESS] registered test repository differs from runner' }
if ([string]::IsNullOrWhiteSpace($OrchRoot)) {
  $OrchRoot = [Environment]::GetEnvironmentVariable('FLOW_ORCH_ROOT')
}
if ([string]::IsNullOrWhiteSpace($OrchRoot)) {
  $OrchRoot = (Resolve-Path (Join-Path $TestRoot '..')).Path
} else {
  $OrchRoot = (Resolve-Path $OrchRoot).Path
}
$RuntimeDir = Join-Path $TestRoot ".runtime\$Change"
$LogDir = Join-Path $RuntimeDir 'logs'
$StateFile = Join-Path $RuntimeDir 'state.json'
$SeedMarker = Join-Path $RuntimeDir 'data-seeded'
$FixtureMainClass = 'com.flow.systemtest.FixtureTool'
$ComposeFile = Join-Path $TestRoot 'infra\compose\system-test.yml'
$HarnessCertifier = Join-Path $PSScriptRoot 'harness-certification.ps1'

function Test-PathWithin([string]$Child, [string]$Parent) {
  $childPath = [IO.Path]::GetFullPath($Child)
  $parentPath = [IO.Path]::GetFullPath($Parent).TrimEnd('\','/')
  return $childPath.StartsWith($parentPath + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)
}

function Get-StringHash([string]$Value) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Value)) | ForEach-Object { $_.ToString('x2') }) }
  finally { $sha.Dispose() }
}

if ($HarnessSelfTest) {
  $expectedChange = '__flow_internal_harness_self_test__-' + $HarnessSelfTestScenario
  if ($ExecutionMode -ne 'standalone') { throw '[TEST_HARNESS] orchestrated mode cannot enable harness self-test' }
  if ([string]::IsNullOrWhiteSpace($HarnessSelfTestScenario) -or $Change -ne $expectedChange) { throw '[TEST_HARNESS] self-test requires its reserved internal change name' }
  $canonicalAdapter = [IO.Path]::GetFullPath((Join-Path $TestRoot 'self-test\harness-self-test-adapter.ps1'))
  $actualAdapter = if ([string]::IsNullOrWhiteSpace($HarnessAdapterPath)) { '' } else { [IO.Path]::GetFullPath($HarnessAdapterPath) }
  if ($actualAdapter -ne $canonicalAdapter -or -not (Test-Path -LiteralPath $canonicalAdapter -PathType Leaf)) { throw '[TEST_HARNESS] self-test adapter must be the exact canonical built-in adapter' }
  $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
  $markerPath = Join-Path $TestRoot '.harness-self-test-isolation.json'
  if (-not (Test-PathWithin $TestRoot $tempRoot) -or (Test-Path -LiteralPath (Join-Path $TestRoot '.git')) -or -not (Test-Path -LiteralPath $markerPath -PathType Leaf)) { throw '[TEST_HARNESS] self-test must run only in an isolated temporary harness copy' }
  try { $marker = Get-Content -LiteralPath $markerPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { throw '[TEST_HARNESS] self-test isolation marker is invalid' }
  if ($marker.schemaVersion -ne 1 -or $marker.harnessRoot -ne [IO.Path]::GetFullPath($TestRoot) -or [string]::IsNullOrWhiteSpace($HarnessSelfTestToken) -or $marker.tokenSha256 -ne (Get-StringHash $HarnessSelfTestToken)) { throw '[TEST_HARNESS] self-test isolation token is missing or invalid' }
  $manifestOutput = @(& $HarnessCertifier manifest -HarnessRoot $TestRoot 2>&1)
  if ($LASTEXITCODE -ne 0) { throw '[TEST_HARNESS] controlled harness manifest is unavailable' }
  try { $manifest = ($manifestOutput -join "`n") | ConvertFrom-Json } catch { throw '[TEST_HARNESS] controlled harness manifest is invalid' }
  $adapterRecord = @($manifest.files | Where-Object { $_.path -eq 'self-test/harness-self-test-adapter.ps1' })
  if ($adapterRecord.Count -ne 1 -or $manifest.harnessRevision -ne $marker.harnessRevision -or (Get-FileHash -LiteralPath $canonicalAdapter -Algorithm SHA256).Hash.ToLowerInvariant() -ne [string]$adapterRecord[0].sha256) { throw '[TEST_HARNESS] self-test adapter is not bound to the current harness revision' }
  if (-not [string]::IsNullOrWhiteSpace($HarnessCertificationPath)) { throw '[TEST_HARNESS] self-test cannot accept a business harness certification' }
} elseif (-not [string]::IsNullOrWhiteSpace($HarnessAdapterPath) -or -not [string]::IsNullOrWhiteSpace($HarnessSelfTestScenario) -or -not [string]::IsNullOrWhiteSpace($HarnessSelfTestToken)) {
  throw '[TEST_HARNESS] adapter injection is allowed only in explicit harness self-test mode'
}

function Quote-ProcessArgument([string]$Value) {
  if ($null -eq $Value -or $Value.Length -eq 0) { return '""' }
  if ($Value -notmatch '[\s"]') { return $Value }
  return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Invoke-NonInteractivePowerShell([string[]]$Arguments, [switch]$CaptureOutput) {
  $allArgs = @('-NoProfile', '-NonInteractive', '-InputFormat', 'None', '-ExecutionPolicy', 'Bypass') + @($Arguments)
  $argLine = (@($allArgs | ForEach-Object { Quote-ProcessArgument ([string]$_) }) -join ' ')
  $stdinFile = [IO.Path]::GetTempFileName()
  $stdoutFile = [IO.Path]::GetTempFileName()
  $stderrFile = [IO.Path]::GetTempFileName()
  $savedPsModulePath = $env:PSModulePath
  try {
    [IO.File]::WriteAllBytes($stdinFile, [byte[]]@())
    # Clear PowerShell 7 PSModulePath so Windows PowerShell 5.1 resolves built-in modules (e.g. Get-FileHash).
    if ($PSVersionTable.PSVersion.Major -ge 6) { Remove-Item Env:PSModulePath -ErrorAction SilentlyContinue }
    $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -WindowStyle Hidden -PassThru -RedirectStandardInput $stdinFile -RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile
    $null = $proc.Handle
    $proc.WaitForExit()
    $proc.Refresh()
    $exitCode = $proc.ExitCode
    $lines = @()
    foreach ($f in @($stdoutFile, $stderrFile)) {
      if (Test-Path -LiteralPath $f -PathType Leaf) {
        $text = Get-Content -LiteralPath $f -Raw -ErrorAction SilentlyContinue
        if ($text) { $lines += @($text -split "\r?\n" | Where-Object { $_ -ne '' }) }
      }
    }
  } finally {
    if ($null -ne $savedPsModulePath) { $env:PSModulePath = $savedPsModulePath }
    Remove-Item -LiteralPath $stdinFile, $stdoutFile, $stderrFile -Force -ErrorAction SilentlyContinue
  }
  if (-not $CaptureOutput) {
    foreach ($line in $lines) { Write-Host $line }
  }
  return [pscustomobject]@{ exitCode = $exitCode; output = $lines }
}

function Invoke-HarnessAdapter([string]$Operation, $Payload = $null) {
  if ([string]::IsNullOrWhiteSpace($HarnessAdapterPath)) { return $null }
  $payloadJson = if ($null -eq $Payload) { '{}' } else { $Payload | ConvertTo-Json -Depth 8 -Compress }
  $payloadBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($payloadJson))
  $res = Invoke-NonInteractivePowerShell -Arguments @('-File', $HarnessAdapterPath, '-Operation', $Operation, '-Scenario', $HarnessSelfTestScenario, '-TestRoot', $TestRoot, '-Change', $Change, '-RuntimeDir', $RuntimeDir, '-PayloadBase64', $payloadBase64) -CaptureOutput
  $output = $res.output
  $exitCode = $res.exitCode
  if ($exitCode -ne 0) {
    $message = ($output | ForEach-Object { [string]$_ } | Where-Object { $_ } | Select-Object -Last 1)
    if ([string]::IsNullOrWhiteSpace($message)) { $message = "[TEST_HARNESS] adapter operation failed: $Operation" }
    throw $message
  }
  return $output
}

function Assert-HarnessCertification {
  if (-not (Test-Path -LiteralPath $HarnessCertifier -PathType Leaf)) { throw '[TEST_HARNESS] certification verifier is missing' }
  $path = if ([string]::IsNullOrWhiteSpace($HarnessCertificationPath)) { Join-Path $TestRoot 'self-test\harness-certification.json' } else { $HarnessCertificationPath }
  & $HarnessCertifier verify -HarnessRoot $TestRoot -CertificationPath $path | Out-Null
  if ($LASTEXITCODE -ne 0) { throw '[TEST_HARNESS] harness revision is not certified' }
}

function Import-DotEnv([string]$Path) {
  if (-not (Test-Path $Path)) { return }
  foreach ($line in Get-Content $Path) {
    if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
    $pair = $line -split '=', 2
    [Environment]::SetEnvironmentVariable($pair[0].Trim(), $pair[1].Trim(), 'Process')
  }
}

function Expand-Value([string]$Value) {
  if ($null -eq $Value) { return $null }
  $Value.Replace('${TEST_ROOT}', $TestRoot).Replace('${ORCH_ROOT}', $OrchRoot).Replace('${GLM_ROOT}', $OrchRoot)
}

function Get-Manifest {
  $path = Join-Path $TestRoot "changes\$Change\manifest.yaml"
  if (-not (Test-Path $path)) { throw "Manifest not found: $path" }
  return Get-Content $path -Raw | ConvertFrom-Json
}

function Test-Tcp([string]$HostName, [int]$Port, [int]$TimeoutMs=1200) {
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $result = $client.BeginConnect($HostName, $Port, $null, $null)
    return $result.AsyncWaitHandle.WaitOne($TimeoutMs) -and $client.Connected
  } catch { return $false } finally { $client.Dispose() }
}

function Test-Http([string]$Url) {
  try { Invoke-WebRequest -UseBasicParsing -Uri $Url -TimeoutSec 3 | Out-Null; return $true } catch { return $false }
}

function Invoke-Doctor($Manifest, [string[]]$Suites) {
  $errors = New-Object System.Collections.Generic.List[string]
  if (-not $Manifest.configuration -or [string]::IsNullOrWhiteSpace([string]$Manifest.configuration.source) -or [string]::IsNullOrWhiteSpace([string]$Manifest.configuration.ownership)) {
    $errors.Add('manifest configuration source and ownership are required')
  } else {
    if ([string]$Manifest.configuration.ownership -notin @('human','harness')) { $errors.Add('configuration ownership must be human or harness') }
    if ([IO.Path]::GetFullPath((Join-Path $TestRoot $EnvFile)) -ne [IO.Path]::GetFullPath((Join-Path $TestRoot ([string]$Manifest.configuration.source)))) {
      $errors.Add('requested EnvFile differs from the manifest configuration source')
    }
    if (@($Manifest.configuration.requiredEndpoints).Count -eq 0 -or $null -eq $Manifest.configuration.probes) { $errors.Add('configuration requiredEndpoints and probes are required') }
  }
  if (-not [string]::IsNullOrWhiteSpace($HarnessAdapterPath)) {
    Invoke-HarnessAdapter 'doctor' @{ suites=$Suites; ownership=[string]$Manifest.configuration.ownership } | Out-Null
    Write-Host "doctor passed through controlled harness adapter (orchRoot=$OrchRoot)"
    return
  }
  foreach ($tool in @('java.exe','mvn.cmd')) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { $errors.Add("tool not found: $tool") }
  }
  if ($Manifest.composeProfiles -and @($Manifest.composeProfiles).Count -gt 0) {
    if (-not (Get-Command docker.exe -ErrorAction SilentlyContinue)) { $errors.Add('tool not found: docker.exe (required by composeProfiles)') }
  }
  $requiredEnv = New-Object System.Collections.Generic.HashSet[string]
  foreach ($suiteName in $Suites) {
    $property = $Manifest.requiredEnvBySuite.PSObject.Properties[$suiteName]
    if ($property) { foreach ($name in $property.Value) { [void]$requiredEnv.Add([string]$name) } }
  }
  foreach ($name in $requiredEnv) {
    $value = [Environment]::GetEnvironmentVariable($name)
    if ([string]::IsNullOrWhiteSpace($value)) { $errors.Add("missing env: $name") }
    elseif (($name.EndsWith('_EXE') -or $name.EndsWith('_CLI')) -and -not (Test-Path $value)) { $errors.Add("file not found for $name`: $value") }
  }
  if (-not [string]::IsNullOrWhiteSpace($env:NODE14_EXE) -and (Test-Path $env:NODE14_EXE)) {
    $version = & $env:NODE14_EXE --version
    if ($version -notmatch '^v14\.') { $errors.Add("NODE14_EXE must be v14.x, actual: $version") }
  }
  if (-not [string]::IsNullOrWhiteSpace($env:NODE24_EXE) -and (Test-Path $env:NODE24_EXE)) {
    $version = & $env:NODE24_EXE --version
    if ($version -notmatch '^v24\.') { $errors.Add("NODE24_EXE must be v24.x, actual: $version") }
  }
  if ($Manifest.dependencies) {
    foreach ($dep in $Manifest.dependencies) {
      if (@($dep.suites | Where-Object { $Suites -contains $_ }).Count -eq 0) { continue }
      $ok = $false
      if ($dep.kind -eq 'tcp') {
        $ok = Test-Tcp ([Environment]::GetEnvironmentVariable($dep.hostEnv)) ([int][Environment]::GetEnvironmentVariable($dep.portEnv))
      } elseif ($dep.kind -eq 'tcpAddress') {
        $parts = ([Environment]::GetEnvironmentVariable($dep.addressEnv) -split ',')[0] -split ':'
        $ok = $parts.Length -eq 2 -and (Test-Tcp $parts[0] ([int]$parts[1]))
      } elseif ($dep.kind -eq 'http') {
        $ok = Test-Http ([Environment]::GetEnvironmentVariable($dep.urlEnv))
      }
      if (-not $ok) { $errors.Add("dependency unavailable: $($dep.name)") }
    }
  }
  if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Host "BLOCKER: $_" -ForegroundColor Red }
    $ownership = if ($Manifest.configuration -and $Manifest.configuration.ownership) { [string]$Manifest.configuration.ownership } else { 'human' }
    if ($ownership -eq 'human') { throw "[TEST_CONFIGURATION] BLOCKED; STOP_AWAIT_HUMAN_CONFIGURATION; doctor failed with $($errors.Count) blocker(s)" }
    throw "[TEST_HARNESS] platform-owned configuration failed with $($errors.Count) blocker(s)"
  }
  Write-Host "doctor passed: environment ready (orchRoot=$OrchRoot)"
}

function Start-Compose([string[]]$Profiles) {
  if (-not $Profiles -or $Profiles.Count -eq 0) { return }
  if (-not (Test-Path $ComposeFile)) {
    throw "composeProfiles declared but missing: $ComposeFile (add infra or clear composeProfiles)"
  }
  foreach ($profile in $Profiles) {
    $oldPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & docker compose -f $ComposeFile --profile $profile up -d 2>&1 | Out-Null
    $ErrorActionPreference = $oldPreference
    if ($LASTEXITCODE -ne 0) { throw "docker compose profile failed: $profile" }
  }
}

function Quote-Argument([string]$Value) {
  if ($Value -notmatch '[\s"]') { return $Value }
  return '"' + $Value.Replace('"', '\"') + '"'
}

function Convert-SpringBootRunArgument([string]$Value, [hashtable]$Environment) {
  $prefix = '-Dspring-boot.run.arguments='
  if (-not $Value.StartsWith($prefix, [StringComparison]::Ordinal)) { return $Value }
  $payload = $Value.Substring($prefix.Length).Trim()
  if ([string]::IsNullOrWhiteSpace($payload)) { return $null }
  foreach ($token in @($payload -split '\s+' | Where-Object { $_ })) {
    if ($token -notmatch '^--([^=]+)=(.*)$') {
      throw "[TEST_HARNESS] unsupported Spring Boot application argument: $token"
    }
    $name = $Matches[1].ToUpperInvariant().Replace('.', '_').Replace('-', '_')
    $Environment[$name] = $Matches[2]
  }
  return $null
}

function Resolve-ManagedJavaHome {
  if ([string]::IsNullOrWhiteSpace($ManagedJavaHome)) { return '' }
  $managedHomePath = [IO.Path]::GetFullPath($ManagedJavaHome)
  foreach ($executable in @('java.exe', 'javac.exe')) {
    if (-not (Test-Path -LiteralPath (Join-Path $managedHomePath "bin\$executable") -PathType Leaf)) {
      throw "[TEST_CONFIGURATION] BLOCKED; managed JDK is missing $executable`: $managedHomePath"
    }
  }
  return $managedHomePath
}

function Ensure-MavenServiceStartupArguments([string]$Executable, [System.Collections.Generic.List[string]]$Arguments) {
  $leaf = [IO.Path]::GetFileName($Executable).ToLowerInvariant()
  if ($leaf -notin @('mvn', 'mvn.cmd', 'mvn.exe')) { return }
  $goalIndex = $Arguments.IndexOf('spring-boot:run')
  if ($goalIndex -lt 0 -or $Arguments.Contains('-Dmaven.test.skip=true')) { return }
  $Arguments.Insert($goalIndex, '-Dmaven.test.skip=true')
}

function Start-ManagedServices($Manifest, [string[]]$Suites) {
  New-Item -ItemType Directory -Force $LogDir | Out-Null
  $state = @{ processes = @(); composeProfiles = @($Manifest.composeProfiles) }
  $state | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 $StateFile
  if (-not $Manifest.services) { return }
  foreach ($service in $Manifest.services) {
    if (@($service.suites | Where-Object { $Suites -contains $_ }).Count -eq 0) { continue }
    if (Test-Tcp '127.0.0.1' ([int]$service.port)) {
      if (-not $service.allowTcpHealth -and -not (Test-Http $service.healthUrl)) { throw "$($service.name) port $($service.port) is occupied but health check failed" }
      Write-Host "$($service.name) already listening on $($service.port); treating as external"
      continue
    }
    $exe = if ($service.executableEnv) { [Environment]::GetEnvironmentVariable($service.executableEnv) } else { $service.executable }
    if ([string]::IsNullOrWhiteSpace($exe)) { throw "executable missing for $($service.name)" }
    $argumentList = New-Object System.Collections.Generic.List[string]
    $managedEnvironment = @{}
    $managedJdk = Resolve-ManagedJavaHome
    if (-not [string]::IsNullOrWhiteSpace($managedJdk)) { $managedEnvironment.JAVA_HOME = $managedJdk }
    if ($service.argumentsEnvPrefix) { $argumentList.Add([Environment]::GetEnvironmentVariable($service.argumentsEnvPrefix)) }
    foreach ($arg in $service.arguments) {
      $converted = Convert-SpringBootRunArgument (Expand-Value $arg) $managedEnvironment
      if (-not [string]::IsNullOrWhiteSpace([string]$converted)) { $argumentList.Add($converted) }
    }
    if ($service.environment) {
      foreach ($property in $service.environment.PSObject.Properties) {
        $managedEnvironment[$property.Name] = Expand-Value ([string]$property.Value)
      }
    }
    Ensure-MavenServiceStartupArguments $exe $argumentList
    $stdout = Join-Path $LogDir "$($service.name).out.log"
    $stderr = Join-Path $LogDir "$($service.name).err.log"
    $argumentLine = (@($argumentList | ForEach-Object { Quote-Argument ([string]$_) }) -join ' ')
    $previousEnvironment = @{}
    foreach ($name in $managedEnvironment.Keys) {
      $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
      [Environment]::SetEnvironmentVariable($name, [string]$managedEnvironment[$name], 'Process')
    }
    try {
      $process = Start-Process -FilePath $exe -ArgumentList $argumentLine -WorkingDirectory (Expand-Value $service.workingDirectory) -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru -WindowStyle Hidden
    } finally {
      foreach ($name in $managedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name], 'Process')
      }
    }
    $state.processes += @{ name=$service.name; pid=$process.Id; port=$service.port }
    $state | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 $StateFile
    $ready = $false
    for ($i=0; $i -lt 240; $i++) {
      if ($process.HasExited) { throw "$($service.name) exited during startup; see $stderr" }
      if ((Test-Http $service.healthUrl) -or (Test-Tcp '127.0.0.1' ([int]$service.port))) { $ready = $true; break }
      Start-Sleep -Seconds 1
    }
    if (-not $ready) { throw "$($service.name) health check timed out; see $stdout" }
  }
}

function Invoke-Up($Manifest, [string[]]$Suites) {
  if (-not [string]::IsNullOrWhiteSpace($HarnessAdapterPath)) {
    Invoke-HarnessAdapter 'up' @{ suites=$Suites } | Out-Null
    return
  }
  Start-Compose @($Manifest.composeProfiles)
  Start-ManagedServices $Manifest $Suites
}

function Invoke-Data([string]$RelativeOrAbsoluteSql, [string]$Database = '') {
  $sqlPath = if ([System.IO.Path]::IsPathRooted($RelativeOrAbsoluteSql)) {
    $RelativeOrAbsoluteSql
  } else {
    Join-Path $TestRoot (Expand-Value $RelativeOrAbsoluteSql)
  }
  if (-not (Test-Path $sqlPath)) { throw "SQL fixture not found: $sqlPath" }
  $db = if ([string]::IsNullOrWhiteSpace($Database)) { $env:MYSQL_DATABASE } else { $Database }
  if ([string]::IsNullOrWhiteSpace($db)) { throw 'MYSQL_DATABASE is required for SQL fixtures (or pass database in manifest seed item)' }
  Write-Host "seed/cleanup: $sqlPath (database=$db)"
  $pom = Join-Path $TestRoot 'pom.xml'
  & mvn.cmd -q -f $pom -pl test-support `
    "-Dexec.mainClass=$FixtureMainClass" `
    "-Dexec.args=$sqlPath $db" `
    exec:java
  if ($LASTEXITCODE -ne 0) { throw "SQL fixture failed: $sqlPath" }
}

function Invoke-Seeds($Manifest) {
  if (-not $Manifest.data) { return }
  if (-not [string]::IsNullOrWhiteSpace($HarnessAdapterPath)) {
    Invoke-HarnessAdapter 'seed' $Manifest.data | Out-Null
    return
  }
  if ($Manifest.data.PSObject.Properties.Name -contains 'seeds' -and $Manifest.data.seeds) {
    foreach ($item in @($Manifest.data.seeds)) {
      if ($item -is [string]) {
        Invoke-Data (Expand-Value $item)
      } else {
        $file = Expand-Value ([string]$item.file)
        $database = if ($item.PSObject.Properties.Name -contains 'database') { [string]$item.database } else { '' }
        Invoke-Data $file $database
      }
    }
    return
  }
  if ($Manifest.data.seed) {
    Invoke-Data (Expand-Value ([string]$Manifest.data.seed))
  }
}

function Invoke-WireMockReload() {
  if (-not [string]::IsNullOrWhiteSpace($HarnessAdapterPath)) {
    Invoke-HarnessAdapter 'wiremock-reload' @{} | Out-Null
    return
  }
  $base = $env:WIREMOCK_ADMIN_BASE
  if ([string]::IsNullOrWhiteSpace($base)) {
    $wm = $env:WIREMOCK_BASE_URL
    if ([string]::IsNullOrWhiteSpace($wm)) { return }
    $base = ($wm -replace '/__admin/.*$', '') + '/__admin'
  }
  $mapDir = Join-Path $TestRoot 'infra\wiremock\mappings'
  if (-not (Test-Path $mapDir)) { return }
  try {
    Invoke-RestMethod -Method POST "$base/mappings/reset" -TimeoutSec 3 | Out-Null
  } catch {
    Write-Host "wiremock reload skipped (admin unreachable): $($_.Exception.Message)"
    return
  }
  Get-ChildItem $mapDir -Filter *.json | ForEach-Object {
    $body = Get-Content $_.FullName -Raw -Encoding UTF8
    Invoke-RestMethod -Method POST "$base/mappings" -ContentType 'application/json; charset=utf-8' -Body $body -TimeoutSec 5 | Out-Null
  }
  Write-Host "wiremock mappings reloaded from $mapDir"
}

function Invoke-CleanupData($Manifest) {
  if (-not $Manifest.data) { return }
  if (-not [string]::IsNullOrWhiteSpace($HarnessAdapterPath)) {
    Invoke-HarnessAdapter 'cleanup' $Manifest.data | Out-Null
    return
  }
  if ($Manifest.data.PSObject.Properties.Name -contains 'cleanups' -and $Manifest.data.cleanups) {
    foreach ($item in @($Manifest.data.cleanups)) {
      if ($item -is [string]) {
        Invoke-Data (Expand-Value $item)
      } else {
        $file = Expand-Value ([string]$item.file)
        $database = if ($item.PSObject.Properties.Name -contains 'database') { [string]$item.database } else { '' }
        Invoke-Data $file $database
      }
    }
    return
  }
  if ($Manifest.data.cleanup) {
    Invoke-Data (Expand-Value ([string]$Manifest.data.cleanup))
  }
}

function Invoke-Suite([string]$Name, $Manifest) {
  if ($Name -eq 'ui-mock' -or $Name -eq 'e2e') {
    $uiDir = Join-Path $TestRoot 'ui-tests'
    if (-not (Test-Path $uiDir)) { throw "ui-tests/ missing; cannot run suite $Name" }
    if ([string]::IsNullOrWhiteSpace($env:NODE24_EXE)) { throw 'NODE24_EXE required for ui-mock/e2e' }
    Push-Location $uiDir
    try {
      $playwright = Join-Path $uiDir 'node_modules\@playwright\test\cli.js'
      if (-not (Test-Path $playwright)) { throw 'Playwright dependencies are not installed; run npm install in ui-tests' }
      & $env:NODE24_EXE $playwright test --project=$Name
      if ($LASTEXITCODE -ne 0) { throw "$Name suite failed" }
    } finally { Pop-Location }
  } elseif ($Name -eq 'api') {
    $mvnArgs = @('-f', (Join-Path $TestRoot 'pom.xml'), '-pl', 'backend-tests', '-am', 'test')
    $filter = $null
    if ($Manifest.PSObject.Properties.Name -contains 'apiTestFilter' -and -not [string]::IsNullOrWhiteSpace([string]$Manifest.apiTestFilter)) {
      $filter = [string]$Manifest.apiTestFilter
    }
    if (-not [string]::IsNullOrWhiteSpace($filter)) {
      $mvnArgs += "-Dtest=$filter", '-Dsurefire.failIfNoSpecifiedTests=false'
      Write-Host "api suite filtered by apiTestFilter: $filter"
    } else {
      Write-Host 'api suite: no apiTestFilter; running all backend-tests'
    }
    if (-not [string]::IsNullOrWhiteSpace($HarnessAdapterPath)) {
      Invoke-HarnessAdapter 'suite' @{ name=$Name; arguments=$mvnArgs } | Out-Null
    } else {
      & mvn.cmd @mvnArgs
      if ($LASTEXITCODE -ne 0) { throw '[TEST_HARNESS] Maven API suite failed' }
    }
  } elseif ($Name -eq 'cdc') {
    $cdc = Join-Path $TestRoot 'scripts\cdc-smoke.ps1'
    if (-not (Test-Path $cdc)) { throw 'scripts/cdc-smoke.ps1 missing; cannot run cdc suite' }
    & $cdc -EnvFile $EnvFile
    if ($LASTEXITCODE -ne 0) { throw 'cdc suite failed' }
  }
}

function Get-GitRevision([string]$Path) {
  try {
    $revision = (& git -C $Path rev-parse HEAD 2>$null).Trim()
    if (-not [string]::IsNullOrWhiteSpace($revision)) { return $revision }
  } catch { }
  return 'unavailable'
}

function Get-ApiCounts {
  $reportDir = Join-Path $TestRoot 'backend-tests\target\surefire-reports'
  $reports = @(Get-ChildItem -LiteralPath $reportDir -Filter 'TEST-*.xml' -File -ErrorAction SilentlyContinue)
  if ($reports.Count -eq 0) { throw "Surefire raw reports missing: $reportDir" }
  $tests = 0; $failed = 0; $skipped = 0
  foreach ($report in $reports) {
    [xml]$xml = Get-Content -LiteralPath $report.FullName -Raw -Encoding UTF8
    $tests += [int]$xml.testsuite.tests
    $failed += [int]$xml.testsuite.failures + [int]$xml.testsuite.errors
    $skipped += [int]$xml.testsuite.skipped
  }
  return @{ passed = $tests - $failed - $skipped; failed = $failed; skipped = $skipped; raw = $reportDir }
}

function Reset-ApiReports {
  $reportDir = Join-Path $TestRoot 'backend-tests\target\surefire-reports'
  if (Test-Path $reportDir) {
    Get-ChildItem -LiteralPath $reportDir -Filter 'TEST-*.xml' -File -ErrorAction SilentlyContinue |
      Remove-Item -Force
  }
}

function Assert-RequiredEvidence($Manifest) {
  foreach ($relativePath in @($Manifest.requiredEvidence)) {
    $path = Join-Path $TestRoot (Expand-Value ([string]$relativePath))
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "[TEST_HARNESS] required raw evidence missing: $relativePath" }
  }
}

function Get-FailureClassification([string]$Message, [string]$Status) {
  if ($Status -eq 'PASS') { return 'NONE' }
  if ($Message -match '^\[TEST_CONFIGURATION\]') { return 'CONFIG_INFRA' }
  if ($Message -match '^\[FIXTURE_ASSERTION\]') { return 'FIXTURE_ASSERTION' }
  if ($Message -match '^\[SUT_BUSINESS\]') { return 'SUT_BUSINESS' }
  if ($Message -match '^\[DATA_SCHEMA_CONTRACT\]') { return 'DATA_SCHEMA_CONTRACT' }
  return 'TEST_HARNESS'
}

function Write-Summary([string]$Status, [string[]]$Suites, [hashtable]$Counts, [string]$Message='', [bool]$CleanupFailed=$false) {
  $evidenceDir = Join-Path $TestRoot "changes\$Change\evidence"
  New-Item -ItemType Directory -Force $evidenceDir | Out-Null
  $summary = Join-Path $evidenceDir 'summary.md'
  $retained = if ($CleanupFailed) { 'true' } else { 'false' }
  $cleanup = if ($CleanupFailed) { ".\scripts\system-test.ps1 cleanup -Change $Change" } else { 'none' }
  $manifestPath = Join-Path $TestRoot "changes\$Change\manifest.yaml"
  $manifestHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $manifestPath).Hash
  $testRevision = Get-GitRevision $TestRoot
  $businessRevisions = if ($Manifest.PSObject.Properties.Name -contains 'businessRevisions') { $Manifest.businessRevisions | ConvertTo-Json -Compress } else { 'not-declared' }
  $summaryMessage = if ($Status -eq 'FAIL') { 'see evidence/current/failure-report.md' } else { 'none' }
  $classification = Get-FailureClassification $Message $Status
  @"
# System Test Result

- status: $Status
- change_name: $Change
- execution_mode: $ExecutionMode
- flow_completed: false
- suites: $($Suites -join ',')
- generated_at: $([DateTime]::Now.ToString('s'))
- manifest_hash: $manifestHash
- test_revision: $testRevision
- business_revisions: $businessRevisions
- raw_reports: $($Counts.raw)
- passed: $($Counts.passed)
- failed: $($Counts.failed)
- skipped: $($Counts.skipped)
- classification: $classification
- retained_state: $retained
- cleanup_command: $cleanup
- message: $summaryMessage
"@ | Set-Content -Encoding UTF8 $summary
  $collector = Join-Path $PSScriptRoot 'collect-failure-evidence.ps1'
  if (-not (Test-Path -LiteralPath $collector)) { throw "Failure evidence collector missing: $collector" }
  $collectorArguments = @('-File',$collector,'-TestRoot',$TestRoot,'-Change',$Change,'-Status',$Status,'-Suites') + @($Suites)
  if (-not [string]::IsNullOrEmpty($Message)) { $collectorArguments += '-Message', $Message }
  $collectorArguments += '-Passed', [string]$Counts.passed, '-Failed', [string]$Counts.failed, '-Skipped', [string]$Counts.skipped
  $collectorRes = Invoke-NonInteractivePowerShell -Arguments $collectorArguments
  if ($collectorRes.exitCode -ne 0) { throw 'Failure evidence collection failed.' }
  Write-Host "[SYSTEM_TEST_RESULT] $Status"
  Write-Host "change_name: $Change"
  Write-Host "execution_mode: $ExecutionMode"
  Write-Host 'flow_completed: false'
  Write-Host "suites: $($Suites -join ',')"
  Write-Host "passed: $($Counts.passed)"
  Write-Host "failed: $($Counts.failed)"
  Write-Host "skipped: $($Counts.skipped)"
  Write-Host "evidence: $summary"
  Write-Host "retained_state: $retained"
  Write-Host "cleanup_command: $cleanup"
  Write-Host "classification: $classification"
  $indexPath = Join-Path $evidenceDir 'current\index.md'
  if (-not [string]::IsNullOrWhiteSpace($StructuredResultPath)) {
    $resultDirectory = Split-Path -Parent $StructuredResultPath
    if (-not (Test-Path -LiteralPath $resultDirectory)) { [void](New-Item -ItemType Directory -Path $resultDirectory -Force) }
    $phase = if ($Status -eq 'PASS') { 'RUNNER_COMPLETED' } elseif ($Status -eq 'BLOCKED') { 'RUNNER_BLOCKED' } else { 'RUNNER_FAILED' }
    $structured = [ordered]@{
      schemaVersion=1; scenario=$HarnessSelfTestScenario; status=$Status; exitCode=$(if ($Status -eq 'PASS') { 0 } else { 1 })
      phase=$phase; classification=$classification; rawEvidencePath=$indexPath
      cleanup=[ordered]@{ attempted=$true; succeeded=(-not $CleanupFailed); retainedState=$CleanupFailed; command=$cleanup }
      counts=[ordered]@{ passed=$Counts.passed; failed=$Counts.failed; skipped=$Counts.skipped; raw=$Counts.raw }
    }
    [IO.File]::WriteAllText($StructuredResultPath, ($structured | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
  }
}

function Invoke-ReliableCleanup($Manifest) {
  $errors = @()
  try {
    if (Test-Path $SeedMarker) { Invoke-CleanupData $Manifest; Remove-Item $SeedMarker -Force }
  } catch { $errors += $_.Exception.Message }
  try { Invoke-Down } catch { $errors += $_.Exception.Message }
  if ($errors.Count -gt 0) { throw "[TEST_HARNESS] cleanup failed: $($errors -join '; ')" }
}

function Invoke-Down {
  if (Test-Path $StateFile) {
    $state = Get-Content $StateFile -Raw | ConvertFrom-Json
    foreach ($item in $state.processes) {
      $process = Get-Process -Id $item.pid -ErrorAction SilentlyContinue
      if ($process) { Stop-Process -Id $item.pid -Force }
    }
    if ($state.composeProfiles -and (Test-Path $ComposeFile)) {
      foreach ($profile in $state.composeProfiles) {
        & docker compose -f $ComposeFile --profile $profile down
      }
    }
    Remove-Item $StateFile -Force
  }
}

function Invoke-V2Command($Manifest) {
  $selection = $null
  if ($hasScenarioSelection) {
    if ($Command -ne 'run') { throw '[TEST_HARNESS] ScenarioIds is valid only for run' }
    $selection = Get-TestScenarioSelection (Join-Path $TestRoot "changes\$Change") ([string]$Manifest.testCasesContract.path) $ScenarioIds
  }
  if ($HarnessSelfTest) { throw '[TEST_HARNESS] v2 manifest is not valid for the legacy harness self-test adapter' }
  $runtimeRunner = Join-Path $PSScriptRoot 'run-resolved-environment.ps1'
  if (-not (Test-Path -LiteralPath $runtimeRunner -PathType Leaf)) { throw '[TEST_HARNESS] v2 lifecycle runner is missing' }
  $residentArgs = @()
  if ($ResidentEnvironment) {
    $poolPath = Join-Path $RuntimeDir 'resident-environment'
    $residentArgs = @('-PoolPath', $poolPath, '-OrchRoot', $OrchRoot)
  }
  $resolvedPath = Join-Path $TestRoot "changes\$Change\resolved-manifest.json"
  if (-not (Test-Path -LiteralPath $resolvedPath -PathType Leaf)) { throw '[TEST_HARNESS] v2 resolved manifest is missing' }
  try { $resolved = Get-Content -LiteralPath $resolvedPath -Raw -Encoding utf8 | ConvertFrom-Json }
  catch { throw '[TEST_HARNESS] v2 resolved manifest is invalid' }
  if ([int]$resolved.sourceManifestSchemaVersion -ne 2 -or [string]::IsNullOrWhiteSpace([string]$resolved.configurationFingerprint)) {
    throw '[TEST_HARNESS] v2 resolved manifest contract is invalid'
  }
  $expectedFingerprint = if ([string]::IsNullOrWhiteSpace($ConfigurationFingerprint)) { [string]$resolved.configurationFingerprint } else { $ConfigurationFingerprint }
  if ($ExecutionMode -eq 'orchestrated' -and [string]::IsNullOrWhiteSpace($ConfigurationFingerprint)) {
    throw '[TEST_HARNESS] orchestrated v2 run requires the controller configuration fingerprint'
  }
  if ($expectedFingerprint -ne [string]$resolved.configurationFingerprint) { throw '[TEST_HARNESS] v2 configuration fingerprint differs from the authorized run' }
  if ((-not $ResidentEnvironment -or $explicitEnvFile) -and
      [IO.Path]::GetFullPath((Join-Path $TestRoot $EnvFile)) -ne [IO.Path]::GetFullPath((Join-Path $TestRoot ([string]$resolved.configuration.environmentFile)))) {
    throw '[TEST_CONFIGURATION] BLOCKED; requested environment file differs from resolved manifest'
  }

  if ($ResidentEnvironment -and $Command -ne 'run') {
    if ($ServiceId) { $residentArgs += @('-ServiceId', $ServiceId) }
    $resEnv = Invoke-NonInteractivePowerShell -Arguments (@('-File', $runtimeRunner, '-Command', $Command, '-ResolvedManifestPath', $resolvedPath, '-ExpectedFingerprint', $expectedFingerprint, '-OutputPath', (Join-Path $poolPath "$Command.json")) + @($residentArgs))
    if ($resEnv.exitCode -ne 0) { throw "[CONFIG_INFRA] resident environment $Command failed" }
    return
  }
  $runId = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8)
  $evidenceCurrent = Join-Path $TestRoot "changes\$Change\evidence\runs\$runId"
  [void](New-Item -ItemType Directory -Path $evidenceCurrent -Force)
  $runtimeResult = Join-Path $evidenceCurrent 'runtime-result.json'
  $runtimeState = if ($ResidentEnvironment) { Join-Path $poolPath 'run-owned.json' } else { Join-Path $RuntimeDir 'v2-owned-processes.json' }

  if ($Command -in @('down','cleanup')) {
    $resClean = Invoke-NonInteractivePowerShell -Arguments @('-File', $runtimeRunner, '-Command', 'cleanup', '-OutputPath', $runtimeResult, '-StatePath', $runtimeState)
    if ($resClean.exitCode -ne 0) { throw '[CONFIG_INFRA] v2 cleanup could not stop all owned processes' }
    Write-Host '[SYSTEM_TEST_CLEANUP] PASS'
    return
  }
  if ($Command -eq 'up') { throw '[TEST_HARNESS] v2 lifecycle is atomic; use run instead of up' }
  if ($Command -eq 'doctor') {
    Write-Host '[TEST_CONFIGURATION] UNVERIFIED'
    Write-Host "configuration_fingerprint: $expectedFingerprint"
    Write-Host 'next: use the canonical environment verifier before orchestrated run'
    return
  }

  if (-not $ResidentEnvironment) { Assert-HarnessCertification }
  if ($null -eq $selection -and $Manifest.testCasesContract.path) {
    $selection = Get-TestFullSelection (Join-Path $TestRoot "changes\$Change") ([string]$Manifest.testCasesContract.path)
  }
  $runEnvironment = @{
    FLOW_RUN_ID=$runId; FLOW_TEST_EVIDENCE_DIR=$evidenceCurrent; FLOW_RESOLVED_MANIFEST=$resolvedPath
    FLOW_TEST_REPORT_DIR=(Join-Path $evidenceCurrent 'junit'); FLOW_TEST_FILTER=''; FLOW_SCENARIO_IDS=''
  }
  if ($null -ne $selection) {
    $runEnvironment.FLOW_TEST_FILTER = $selection.filter
    if ($hasScenarioSelection) { $runEnvironment.FLOW_SCENARIO_IDS = ($selection.scenarioIds -join ',') }
    [IO.File]::WriteAllText((Join-Path $evidenceCurrent 'selection.json'), ($selection | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    if ((@($resolved.runner.command) -join ' ') -notmatch '\$\{FLOW_TEST_FILTER\}') { throw '[TEST_HARNESS] selected runner must consume the canonical FLOW_TEST_FILTER token' }
  }
  $savedEnvironment = @{}
  try {
    foreach ($key in $runEnvironment.Keys) { $savedEnvironment[$key] = [Environment]::GetEnvironmentVariable($key); [Environment]::SetEnvironmentVariable($key, $runEnvironment[$key]) }
    $runtimeCommand = if ($ResidentEnvironment) { 'run-ready' } else { 'run' }
    $resRun = Invoke-NonInteractivePowerShell -Arguments (@('-File', $runtimeRunner, '-Command', $runtimeCommand, '-ResolvedManifestPath', $resolvedPath, '-ExpectedFingerprint', $expectedFingerprint, '-OutputPath', $runtimeResult, '-StatePath', $runtimeState, '-SuiteTimeoutMs', [string]$SuiteTimeoutMs) + @($residentArgs))
    $runtimeExit = $resRun.exitCode
  } finally { foreach ($key in $savedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($key, $savedEnvironment[$key]) } }
  if (-not (Test-Path -LiteralPath $runtimeResult -PathType Leaf)) { throw '[TEST_HARNESS] v2 lifecycle runner did not produce a structured result' }
  try { $runtimeReport = Get-Content -LiteralPath $runtimeResult -Raw -Encoding utf8 | ConvertFrom-Json }
  catch { throw '[TEST_HARNESS] v2 lifecycle result is invalid' }
  $firstAssertion = $null
  $secondsToFirstAssertion = $null
  if ($ResidentEnvironment -and @($runtimeReport.businessMetrics | Where-Object kind -eq 'assertion').Count) {
    $firstAssertion = @($runtimeReport.businessMetrics | Where-Object kind -eq 'assertion' | ForEach-Object { [datetimeoffset]$_.at } | Sort-Object)[0]
    $secondsToFirstAssertion = [Math]::Round(($firstAssertion.UtcDateTime - $invocationStarted).TotalSeconds, 3)
  }
  $status = if ($runtimeExit -eq 0 -and [string]$runtimeReport.result -eq 'PASS') { 'PASS' } elseif ([string]$runtimeReport.failureCategory -eq 'CONFIG_INFRA') { 'BLOCKED' } else { 'FAIL' }
  $passed = if ($status -eq 'PASS') { 1 } else { 0 }
  $failed = if ($status -eq 'PASS') { 0 } else { 1 }
  $skipped = 0
  $reportAvailability = 'RUNNER_RESULT'
  if ($null -ne $selection) {
    $passed = 0; $failed = 0
    $hasReports = Test-Path -LiteralPath $runEnvironment.FLOW_TEST_REPORT_DIR -PathType Container
    $reportAvailability = if (@($runtimeReport.steps | Where-Object { $_.stepId -eq 'cleanup-test-suite' }).Count -eq 0) { 'NOT_EXECUTED' } else { 'UNAVAILABLE' }
    try {
      if ($hasReports -or $status -eq 'PASS') {
        $counts = Get-SelectedTestResults $selection $runEnvironment.FLOW_TEST_REPORT_DIR -AllowNonPassing
        $passed = $counts.passed; $failed = $counts.failed; $skipped = $counts.skipped
        $reportAvailability = 'VERIFIED'
        if ($failed -gt 0 -or $skipped -gt 0) {
          $status = 'FAIL'
          if ([string]$runtimeReport.failureCategory -eq 'NONE') { $runtimeReport.failureCategory = if ($skipped -gt 0) { 'TEST_HARNESS' } else { 'SUT_BUSINESS' } }
        }
      }
    } catch {
      $status = 'FAIL'; $passed = 0; $failed = 0; $reportAvailability = 'INVALID'
      $runtimeReport.failureCategory = 'TEST_HARNESS'
      [IO.File]::WriteAllText((Join-Path $evidenceCurrent 'selection-failure.txt'), $_.Exception.Message, [Text.UTF8Encoding]::new($false))
    }
  }
  $indexPath = Join-Path $evidenceCurrent 'index.md'
  @"
# System Test Evidence Index

- schema: v2
- status: $status
- change_name: $Change
- execution_mode: $ExecutionMode
- configuration_fingerprint: $expectedFingerprint
- classification: $($runtimeReport.failureCategory)
- runtime_result: runtime-result.json
- passed: $passed
- failed: $failed
- skipped: $skipped
- report_availability: $reportAvailability
- flow_completed: false
- fullSuite: $(-not $hasScenarioSelection)
- scenarioIds: $($ScenarioIds -join ',')
"@ | Set-Content -LiteralPath $indexPath -Encoding utf8
  if (-not [string]::IsNullOrWhiteSpace($StructuredResultPath)) {
    $structuredParent = Split-Path -Parent ([IO.Path]::GetFullPath($StructuredResultPath))
    if (-not (Test-Path -LiteralPath $structuredParent -PathType Container)) { [void](New-Item -ItemType Directory -Path $structuredParent -Force) }
    $cleanupCommand = if ($ResidentEnvironment) { ".\scripts\system-test.ps1 down -ResidentEnvironment -Change $Change" } else { ".\scripts\system-test.ps1 cleanup -Change $Change" }
    $finishedUtc = [DateTime]::UtcNow
    $structured = [ordered]@{
      schemaVersion=1; status=$status; exitCode=$(if ($status -eq 'PASS') { 0 } else { 1 }); phase=$(if ($status -eq 'PASS') { 'RUNNER_COMPLETED' } else { 'RUNNER_FAILED' })
      runId=$runId; flowRunId=$env:FLOW_EXECUTION_RUN; executionKey=$env:FLOW_EXECUTION_KEY
      finishedAt=$finishedUtc.ToString('o'); elapsedSeconds=[Math]::Max(0, [int]($finishedUtc - $invocationStarted).TotalSeconds)
      primaryFailure=$runtimeReport.primaryFailure
      classification=[string]$runtimeReport.failureCategory; rawEvidencePath=$indexPath; configurationFingerprint=$expectedFingerprint
      fullSuite=(-not $hasScenarioSelection); scenarioIds=@($selection.scenarioIds); flow_completed=$false
      cleanup=[ordered]@{ attempted=$true; succeeded=(-not (Test-Path -LiteralPath $runtimeState) -and @($runtimeReport.steps | Where-Object { $_.phase -eq 'cleanup' -and $_.result -ne 'PASS' }).Count -eq 0); retainedState=(Test-Path -LiteralPath $runtimeState); command=$cleanupCommand }
      counts=[ordered]@{ passed=$passed; failed=$failed; skipped=$skipped; expectedMethodCount=$(if ($selection) { $selection.expectedMethodCount } else { $null }); observedTests=($passed + $failed + $skipped); reportAvailability=$reportAvailability; raw=$runtimeResult }
    }
    if ($ResidentEnvironment) {
      $structured.firstBusinessAssertionAt = if ($firstAssertion) { $firstAssertion.ToString('o') } else { $null }
      $structured.secondsToFirstBusinessAssertion = $secondsToFirstAssertion
    }
    [IO.File]::WriteAllText([IO.Path]::GetFullPath($StructuredResultPath), ($structured | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
  }
  Write-Host "[SYSTEM_TEST_RESULT] $status"
  Write-Host "change_name: $Change"
  Write-Host "execution_mode: $ExecutionMode"
  Write-Host 'flow_completed: false'
  Write-Host 'suites: resolved-manifest-runner'
  Write-Host "passed: $passed"
  Write-Host "failed: $failed"
  Write-Host "skipped: $skipped"
  Write-Host "evidence: $indexPath"
  Write-Host "classification: $($runtimeReport.failureCategory)"
  if ($ResidentEnvironment) {
    $assertionTime = if ($null -eq $secondsToFirstAssertion) { 'unknown' } else { $secondsToFirstAssertion }
    Write-Host "seconds_to_first_business_assertion: $assertionTime"
  }
  if ($status -ne 'PASS') { throw "[$($runtimeReport.failureCategory)] v2 system-test run did not pass" }
}

if ($ResidentEnvironment -and $Command -eq 'down') {
  $poolPath = Join-Path $RuntimeDir 'resident-environment'
  $resDown = Invoke-NonInteractivePowerShell -Arguments @('-File', (Join-Path $PSScriptRoot 'run-resolved-environment.ps1'), '-Command', 'down', '-PoolPath', $poolPath, '-OutputPath', (Join-Path $poolPath 'down.json'))
  if ($resDown.exitCode -ne 0) { throw '[CONFIG_INFRA] resident environment cleanup failed' }
  exit 0
}

$manifest = Get-Manifest
if ($ResidentEnvironment -and [int]$manifest.schemaVersion -ne 2) { throw '[TEST_HARNESS] resident environment requires a v2 manifest' }
if ($hasScenarioSelection -and [int]$manifest.schemaVersion -ne 2) { throw '[TEST_HARNESS] ScenarioIds requires a v2 canonical manifest' }
if ([int]$manifest.schemaVersion -eq 2) {
  if ($hasScenarioSelection -and $ExecutionMode -eq 'orchestrated') {
    if ($Command -ne 'run') { throw '[TEST_HARNESS] registered slice is only valid for run' }
    $marker=[IO.Path]::GetFullPath($StructuredResultPath)+'.started'
    [void](New-Item -ItemType Directory -Path (Split-Path -Parent $marker) -Force)
    try { $markerStream=[IO.File]::Open($marker,'CreateNew','Write','None'); $markerStream.Dispose() }
    catch { throw '[TEST_HARNESS] this registered run was already dispatched; reconcile evidence, never redeliver' }
  }
  Invoke-V2Command $manifest
  exit 0
}
if (-not $manifest.configuration -or [string]::IsNullOrWhiteSpace([string]$manifest.configuration.source)) {
  throw '[TEST_CONFIGURATION] BLOCKED; STOP_AWAIT_HUMAN_CONFIGURATION; manifest configuration source is missing'
}
$declaredConfigurationSource = [IO.Path]::GetFullPath((Join-Path $TestRoot ([string]$manifest.configuration.source)))
$requestedConfigurationSource = [IO.Path]::GetFullPath((Join-Path $TestRoot $EnvFile))
if ($declaredConfigurationSource -ne $requestedConfigurationSource) {
  throw '[TEST_CONFIGURATION] BLOCKED; STOP_AWAIT_HUMAN_CONFIGURATION; requested configuration source differs from manifest'
}
Import-DotEnv $declaredConfigurationSource
$requestedSuites = if ($Suite -eq 'all') {
  if ($manifest.defaultSuites) { @($manifest.defaultSuites) } else { @('api') }
} else { @($Suite) }

switch ($Command) {
  'doctor' { Invoke-Doctor $manifest $requestedSuites }
  'up' {
    if ($manifest.composeProfiles) { Start-Compose @($manifest.composeProfiles); Start-Sleep -Seconds 2 }
    Invoke-Doctor $manifest $requestedSuites
    Invoke-Up $manifest $requestedSuites
  }
  'down' { Invoke-Down }
  'cleanup' {
    if (Test-Path $SeedMarker) { Invoke-CleanupData $manifest; Remove-Item $SeedMarker -Force }
    Invoke-Down
  }
  'run' {
    $suites = $requestedSuites
    $counts = @{ passed = 0; failed = 0; skipped = 0; raw = 'not-applicable' }
    try {
      if (-not $HarnessSelfTest) { Assert-HarnessCertification }
      if ($suites.Count -eq 1 -and $suites[0] -eq 'cdc') {
        Invoke-Suite 'cdc' $manifest
      } else {
        if ($suites -contains 'api') { Reset-ApiReports }
        if ($manifest.composeProfiles) { Start-Compose @($manifest.composeProfiles); Start-Sleep -Seconds 2 }
        Invoke-Doctor $manifest $suites
        Invoke-WireMockReload
        Invoke-Up $manifest $suites
        if (($suites -contains 'api') -or ($suites -contains 'e2e')) {
          Invoke-Seeds $manifest
          New-Item -ItemType File -Force $SeedMarker | Out-Null
        }
        foreach ($name in $suites) { Invoke-Suite $name $manifest }
        if ($suites -contains 'api') { $counts = Get-ApiCounts }
        else { $counts.passed = $suites.Count }
        Assert-RequiredEvidence $manifest
        Invoke-ReliableCleanup $manifest
      }
      Write-Summary 'PASS' $suites $counts
    } catch {
      $message = $_.Exception.Message
      $cleanupFailed = $false
      if ($suites -contains 'api') {
        try { $counts = Get-ApiCounts } catch { $counts.failed = 1; $counts.raw = 'missing' }
      } else { $counts.failed = 1 }
      try { Invoke-ReliableCleanup $manifest } catch { $cleanupFailed = $true; $message = "$message; $($_.Exception.Message)" }
      $status = if ($message -match '^\[TEST_CONFIGURATION\] BLOCKED') { 'BLOCKED' } else { 'FAIL' }
      Write-Summary $status $suites $counts $message $cleanupFailed
      throw
    }
  }
}
