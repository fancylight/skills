[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

$scriptsRoot = Split-Path -Parent $PSScriptRoot
$controllerPath = Join-Path $scriptsRoot 'flow-test-controller.ps1'
$systemTestTemplate = Join-Path (Split-Path -Parent $scriptsRoot) 'templates/system-test/scripts/system-test.ps1'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('flow-p0-fixes-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Force -Path $tempRoot)

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

try {
    # =========================================================================
    # P0-1: Closed stdin with open parent pipe (returns exact exit code 0 and 7)
    # =========================================================================
    $eofFixture = Join-Path $tempRoot 'read-eof.ps1'
    @'
param([int]$Code = 0)
$null = [Console]::In.ReadToEnd()
Write-Output "EOF_OK_$Code"
exit $Code
'@ | Set-Content -LiteralPath $eofFixture -Encoding utf8

    # Extract Quote-ProcessArgument and Invoke-NonInteractivePowerShell from system-test.ps1
    $stText = Get-Content -LiteralPath $systemTestTemplate -Raw -Encoding utf8
    $fnMatch = [regex]::Match($stText, '(?s)(function Quote-ProcessArgument.*?return \[pscustomobject\]@\{ exitCode = \$exitCode; output = \$lines \}\r?\n\})')
    Assert-True $fnMatch.Success 'P0-1: Invoke-NonInteractivePowerShell found in system-test.ps1'
    $helperScript = Join-Path $tempRoot 'invoke-helper.ps1'
    (@'
param([string]$Fixture, [int]$Code)
'@ + "`n" + $fnMatch.Groups[1].Value + "`n" + @'
$res = Invoke-NonInteractivePowerShell -Arguments @('-File', $Fixture, '-Code', [string]$Code) -CaptureOutput
Write-Output ($res.output -join "`n")
exit $res.exitCode
'@) | Set-Content -LiteralPath $helperScript -Encoding utf8

    foreach ($code in @(0, 7)) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$helperScript`" -Fixture `"$eofFixture`" -Code $code"
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true   # Keep parent stdin pipe OPEN!
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        try {
            $outTask = $p.StandardOutput.ReadToEndAsync()
            $errTask = $p.StandardError.ReadToEndAsync()
            $exited = $p.WaitForExit(15000)
            Assert-True $exited "P0-1: child exited within 15s while parent held stdin open (code=$code)"
            $outText = $outTask.GetAwaiter().GetResult()
            Assert-True ($p.ExitCode -eq $code) "P0-1: exit code preserved (expected=$code actual=$($p.ExitCode))"
            Assert-True ($outText -match "EOF_OK_$code") "P0-1: child read EOF and wrote output (code=$code)"
        } finally {
            if (-not $p.HasExited) { $p.Kill() }
            $p.Dispose()
        }
    }
    Write-Host '[PASS] P0-1 closed stdin with open parent pipe (exit codes 0 and 7)'

    # P0-1b: pwsh -> WinPS 5.1 Get-FileHash works AND resident background grandchild does not block return
    Invoke-Expression $fnMatch.Groups[1].Value
    $residentFixture = Join-Path $tempRoot 'spawn-resident.ps1'
    $pidFile = Join-Path $tempRoot 'resident.pid'
    @"
`$h = (Get-FileHash -LiteralPath '$eofFixture' -Algorithm SHA256).Hash
`$bg = Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile -NonInteractive -Command Start-Sleep -Seconds 30' -WindowStyle Hidden -PassThru
`$bg.Id | Set-Content -LiteralPath '$pidFile' -Encoding ascii
Write-Output "HASH_OK:`$h"
exit 0
"@ | Set-Content -LiteralPath $residentFixture -Encoding utf8
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $resBg = Invoke-NonInteractivePowerShell -Arguments @('-File', $residentFixture) -CaptureOutput
    $sw.Stop()
    try {
        Assert-True ($resBg.exitCode -eq 0) "P0-1b: WinPS 5.1 Get-FileHash failed (exit=$($resBg.exitCode), out=$($resBg.output -join '; '))"
        Assert-True (($resBg.output -join "`n") -match 'HASH_OK:[0-9A-F]{64}') 'P0-1b: Get-FileHash produced SHA256'
        Assert-True ($sw.Elapsed.TotalSeconds -lt 15) "P0-1b: Invoke-NonInteractivePowerShell blocked on background grandchild ($($sw.Elapsed.TotalSeconds)s)"
    } finally {
        if (Test-Path -LiteralPath $pidFile) {
            $bgPid = [int](Get-Content -LiteralPath $pidFile -Raw).Trim()
            Stop-Process -Id $bgPid -Force -ErrorAction SilentlyContinue
        }
    }
    Write-Host '[PASS] P0-1b pwsh->WinPS5.1 Get-FileHash and non-blocking resident grandchild'

    # =========================================================================
    # P0-2: Structured credential detection + placeholder whitelist
    # =========================================================================
    $ctrlText = Get-Content -LiteralPath $controllerPath -Raw -Encoding utf8
    $secMatch = [regex]::Match($ctrlText, '(?s)(function Test-SensitivePlaceholder.*?function Test-SensitiveContent\[.*?\]\s*\{.*?\r?\n\})')
    # Extract via line markers
    $startIdx = $ctrlText.IndexOf('function Test-SensitivePlaceholder')
    $endIdx = $ctrlText.IndexOf('function Get-GitOutput')
    Assert-True ($startIdx -ge 0 -and $endIdx -gt $startIdx) 'P0-2: extracted sensitive detection functions'
    Invoke-Expression $ctrlText.Substring($startIdx, $endIdx - $startIdx)

    # Should ALLOW (false positives fixed + placeholders)
    $allowSamples = @(
        @{ label='prose-password'; obj=[pscustomobject]@{ rootCause='sddj13 password field was int' } },
        @{ label='prose-token'; obj=[pscustomobject]@{ rootCause='ownerToken CAS updated key' } },
        @{ label='text-stars'; obj=[pscustomobject]@{ msg='using password=*** for log' } },
        @{ label='text-redacted'; obj=[pscustomobject]@{ msg='using password=<redacted> for log' } },
        @{ label='text-envvar'; obj=[pscustomobject]@{ msg='using password=${DB_PASSWORD} in yaml' } },
        @{ label='text-quoted-stars'; obj=[pscustomobject]@{ msg='using password="***" in yaml' } },
        @{ label='field-redacted'; obj=[pscustomobject]@{ password='REDACTED'; nested=[pscustomobject]@{ secret='<redacted>' } } }
    )
    foreach ($s in $allowSamples) {
        $v = Find-SensitiveJsonViolation $s.obj '$' $false
        Assert-True ($null -eq $v) "P0-2 allow [$($s.label)] should pass, got: $($v | ConvertTo-Json -Compress)"
    }

    # Should BLOCK (real secrets, nested keys, arrays, short passwords, suffix after placeholder)
    $blockSamples = @(
        @{ label='nested-short-pw'; obj=[pscustomobject]@{ db=[pscustomobject]@{ password='123' } }; expectPath='$.db.password' },
        @{ label='array-private-key'; obj=[pscustomobject]@{ private_key=@('abc') }; expectPath='$.private_key[0]' },
        @{ label='text-short-pw'; obj=[pscustomobject]@{ note='password=root' }; expectPath='$.note' },
        @{ label='text-envvar-suffix'; obj=[pscustomobject]@{ note='password=${DB_PASSWORD}suffix' }; expectPath='$.note' },
        @{ label='text-bearer'; obj=[pscustomobject]@{ hdr='Bearer eyJhbGciOiJIUzI1NiJ9' }; expectPath='$.hdr' },
        @{ label='text-uri'; obj=[pscustomobject]@{ url='amqp://admin:123456@127.0.0.1/' }; expectPath='$.url' },
        @{ label='text-pem'; obj=[pscustomobject]@{ key='-----BEGIN RSA PRIVATE KEY-----' }; expectPath='$.key' }
    )
    foreach ($s in $blockSamples) {
        $v = Find-SensitiveJsonViolation $s.obj '$' $false
        Assert-True ($null -ne $v) "P0-2 block [$($s.label)] should be rejected"
        Assert-True ($v.path -eq $s.expectPath) "P0-2 block [$($s.label)] path expected=$($s.expectPath) actual=$($v.path)"
    }
    Write-Host '[PASS] P0-2 structured credential detection and placeholder whitelist (7 allow + 7 block)'

    # =========================================================================
    # P0-3: Pure execution budget helper (new vs legacy, 120s boundary)
    # =========================================================================
    $execText = Get-Content -LiteralPath (Join-Path $scriptsRoot 'controller-execution.ps1') -Raw -Encoding utf8
    $bStart = $execText.IndexOf('function Get-RemainingExecutionBudgetSeconds')
    $bEnd = $execText.IndexOf('function Assert-ExecutionTime')
    Assert-True ($bStart -ge 0 -and $bEnd -gt $bStart) 'P0-3: extracted Get-RemainingExecutionBudgetSeconds'
    Invoke-Expression $execText.Substring($bStart, $bEnd - $bStart)

    # New format: old wall-clock deadlineUtc in the past does NOT drain execution budget
    $newState = [pscustomobject]@{
        activeRun = $null
        execution = [pscustomobject]@{
            deadlineUtc = [DateTime]::UtcNow.AddHours(-2).ToString('o')
            executionBudgetSeconds = 1800
            consumedExecutionSeconds = 240
        }
    }
    $remNew = Get-RemainingExecutionBudgetSeconds $newState
    Assert-True ($remNew -eq 1560) "P0-3: new state remaining expected=1560 actual=$remNew"

    # Exactly 120s remaining -> boundary check (<= 120 blocks new work)
    $boundaryState = [pscustomobject]@{
        activeRun = $null
        execution = [pscustomobject]@{
            deadlineUtc = [DateTime]::UtcNow.AddMinutes(10).ToString('o')
            executionBudgetSeconds = 1800
            consumedExecutionSeconds = 1680
        }
    }
    Assert-True ((Get-RemainingExecutionBudgetSeconds $boundaryState) -eq 120) 'P0-3: exact 120s remaining'

    # Legacy format (no executionBudgetSeconds): uses wall-clock deadlineUtc
    $legacyState = [pscustomobject]@{
        activeRun = $null
        execution = [pscustomobject]@{
            deadlineUtc = [DateTime]::UtcNow.AddMinutes(-5).ToString('o')
        }
    }
    Assert-True ((Get-RemainingExecutionBudgetSeconds $legacyState) -eq 0) 'P0-3: legacy state respects wall-clock deadlineUtc'
    Write-Host '[PASS] P0-3 execution-only budget vs legacy wall-clock compatibility'

    Write-Host '[ALL P0 FIX REGRESSION TESTS PASS]'
} finally {
    if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
