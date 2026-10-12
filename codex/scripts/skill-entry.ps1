function Read-FlowSkillEntry {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)

    # Decode raw bytes: Get-Content silently removes the BOM that breaks discovery.
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) {
        throw "SKILL.md must use UTF-8 without BOM: $Path"
    }
    $utf8 = New-Object System.Text.UTF8Encoding($false, $true)
    $content = $utf8.GetString($bytes)
    $pattern = "(?s)^---\r?\nname: $([regex]::Escape($Name))\r?\ndescription: .+?\r?\n---"
    if ($content -notmatch $pattern) {
        throw "Invalid skill frontmatter or folder mismatch: $Path"
    }
    return $content
}

function Test-FlowSkillPackage {
    param([Parameter(Mandatory)][string]$Path, [string[]]$SkillNames = @())
    $root = [IO.Path]::GetFullPath($Path).TrimEnd('\','/')
    $directories = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -like 'flow-codex-*' -and (-not $SkillNames.Count -or $_.Name -in $SkillNames) })
    foreach ($name in $SkillNames) { if ($name -notin $directories.Name) { throw "Missing managed skill: $name" } }
    foreach ($directory in $directories) {
        $null = Read-FlowSkillEntry -Path (Join-Path $directory.FullName 'SKILL.md') -Name $directory.Name
        if (-not (Test-Path -LiteralPath (Join-Path $directory.FullName 'agents/openai.yaml') -PathType Leaf)) { throw "Missing agent metadata: $($directory.Name)" }
        # Resources are checked after templates and scripts have been overlaid.
        foreach ($file in Get-ChildItem -LiteralPath $directory.FullName -Recurse -File -Filter '*.md' | Where-Object { $_.FullName -notmatch '[\\/]assets[\\/]' }) {
            $text = Get-Content -LiteralPath $file.FullName -Raw -Encoding utf8
            foreach ($match in [regex]::Matches($text, '\]\(([^)]+)\)')) {
                $relative = $match.Groups[1].Value.Split('#')[0]
                if (-not $relative -or $relative -match '^(?:[a-z]+:|/|<)' -or $relative -match '[{}]') { continue }
                $resource = [IO.Path]::GetFullPath((Join-Path $file.DirectoryName $relative))
                if (-not $resource.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $resource)) { throw "Missing or external package resource in $($file.FullName): $relative" }
            }
        }
    }
    foreach ($file in $directories | Get-ChildItem -Recurse -File -Filter '*.ps1') {
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$errors)
        if ($errors.Count) { throw "Invalid package script: $($file.FullName): $($errors -join '; ')" }
    }
}
