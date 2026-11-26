param([Parameter(Mandatory)][string]$DocumentPath)

$ErrorActionPreference = 'Stop'
$templatePath = Join-Path $PSScriptRoot '../templates/开发文档模板.md.tmpl'

function Get-AnalysisSection([string]$Path) {
    $lines = @(Get-Content -LiteralPath $Path -Encoding utf8)
    $start = -1
    $end = $lines.Count
    $fence = ''
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($fence) {
            if ($line -match ('^ {0,3}' + [regex]::Escape($fence) + $fence[0] + '*\s*$')) { $fence = '' }
            continue
        }
        if ($line -match '^ {0,3}(`{3,}|~{3,})') { $fence = $Matches[1]; continue }
        if ($line -match '^ {0,3}##\s+2\s+需求分析\s*$') {
            if ($start -ge 0) { throw "${Path}:$($i + 1) 重复的 §2 需求分析。" }
            $start = $i
        } elseif ($start -ge 0 -and $end -eq $lines.Count -and $line -match '^ {0,3}#{1,2}\s+') {
            $end = $i
        }
    }
    if ($start -lt 0) { throw "${Path}: 缺少标题「## 2 需求分析」。" }
    $first = $start + 1
    while ($first -lt $end -and [string]::IsNullOrWhiteSpace($lines[$first])) { $first++ }
    while ($end -gt $first -and [string]::IsNullOrWhiteSpace($lines[$end - 1])) { $end-- }
    $body = if ($first -lt $end) { $lines[$first..($end - 1)] }
    return @{ Line = $first + 1; Lines = @($body | Where-Object { $null -ne $_ }) }
}

function Read-TwoCells([string]$Line, [string]$Location) {
    if ($Line -notmatch '^ {0,3}\|((?:\\.|[^\\|])*)\|((?:\\.|[^\\|])*)\|[ \t]*$') {
        throw "${Location}: §2 应使用连续的两列 Markdown 表格。"
    }
    return @($Matches[1].Trim(), $Matches[2].Trim())
}

try {
    $template = Get-AnalysisSection $templatePath
    $actual = Get-AnalysisSection $DocumentPath
    $header = Read-TwoCells $template.Lines[0] $templatePath
    if ($actual.Lines.Count -lt 2) { throw "${DocumentPath}:$($actual.Line) §2 缺少完整表格。" }
    $location = "${DocumentPath}:$($actual.Line)"
    $actualHeader = Read-TwoCells $actual.Lines[0] $location
    if ($actualHeader[0] -cne $header[0] -or $actualHeader[1] -cne $header[1]) {
        throw "${location}: §2 表头应为「$($header[0]) | $($header[1])」。"
    }
    $divider = Read-TwoCells $actual.Lines[1] "${DocumentPath}:$($actual.Line + 1)"
    if ($divider[0] -notmatch '^:?-{3,}:?$' -or $divider[1] -notmatch '^:?-{3,}:?$') {
        throw "${DocumentPath}:$($actual.Line + 1) §2 表头下需要 Markdown 分隔行。"
    }
    if ($actual.Lines.Count -ne $template.Lines.Count) {
        throw "${location}: §2 应仅包含模板的 $($template.Lines.Count - 2) 个分析项，各占一行。"
    }
    for ($i = 2; $i -lt $template.Lines.Count; $i++) {
        $location = "${DocumentPath}:$($actual.Line + $i)"
        $expected = (Read-TwoCells $template.Lines[$i] $templatePath)[0]
        $cells = Read-TwoCells $actual.Lines[$i] $location
        $label = $cells[0] -replace '^\*\*(.+)\*\*$', '$1'
        if ($label -cne $expected) { throw "${location}: §2 此行应为「$expected」，实际为「$label」。" }
        if ($cells[1] -match '^(?:TODO|TBD|待填写|待补充|待确认|[-—]+)?$') {
            throw "${location}: 请填写「$expected」的实际内容。无待确认事项时写「无」。"
        }
    }
} catch {
    Write-Output "[ERROR] A.4.0: $($_.Exception.Message)"
    exit 1
}

Write-Output '[PASS] A.4.0: §2 需求分析表结构符合模板。'
