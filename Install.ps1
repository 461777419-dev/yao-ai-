[CmdletBinding()]
param(
    [ValidateSet('Install','Uninstall','Diagnose')][string]$Action = 'Install',
    [ValidateSet('Codex','ClaudeCode','GeminiCLI','Cursor','Copilot','Windsurf','Cline','Roo')][string]$Target = 'Codex',
    [ValidateSet('User','Project')][string]$Scope = 'User',
    [ValidateSet('All','Confirmation','Reuse')][string]$Component = 'All',
    [string]$Root,
    [switch]$UpdateSkill
)
$ErrorActionPreference = 'Stop'
$packageVersion = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'VERSION')).Trim()
$utf8 = New-Object System.Text.UTF8Encoding($false)
if ($Scope -eq 'User' -and $Target -notin @('Codex','ClaudeCode','GeminiCLI')) { throw 'Use Project scope for this target, or configure global UI rules manually.' }
if (-not $Root) {
    if ($Scope -eq 'Project') { throw 'Project scope requires an existing -Root.' }
    $profileRoot = [Environment]::GetFolderPath('UserProfile')
    $Root = switch ($Target) {
        'Codex' { if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $profileRoot '.codex' } }
        'ClaudeCode' { Join-Path $profileRoot '.claude' }
        'GeminiCLI' { Join-Path $profileRoot '.gemini' }
    }
}
$Root = [IO.Path]::GetFullPath($Root)
if ($Scope -eq 'Project' -and -not (Test-Path -LiteralPath $Root -PathType Container)) { throw 'Project root does not exist.' }
$header = ''
$relative = switch ($Target) {
    'Codex' { 'AGENTS.md' }
    'ClaudeCode' { 'CLAUDE.md' }
    'GeminiCLI' { 'GEMINI.md' }
    'Cursor' { $header = "---`ndescription: Requirement workflow preferences`nalwaysApply: true`n---`n"; '.cursor/rules/requirement-confirmation.mdc' }
    'Copilot' { $header = "---`napplyTo: '**'`n---`n"; '.github/instructions/requirement-confirmation.instructions.md' }
    'Windsurf' { $header = "---`ntrigger: always_on`n---`n"; '.windsurf/rules/requirement-confirmation.md' }
    'Cline' { '.clinerules/requirement-confirmation.md' }
    'Roo' { '.roo/rules/requirement-confirmation.md' }
}
$notices = New-Object 'System.Collections.Generic.List[string]'
if ($Target -eq 'Codex' -and (Test-Path -LiteralPath (Join-Path $Root 'AGENTS.override.md') -PathType Leaf)) {
    if (-not [string]::IsNullOrWhiteSpace([IO.File]::ReadAllText((Join-Path $Root 'AGENTS.override.md')))) {
        $relative = 'AGENTS.override.md'
        $notices.Add('Non-empty AGENTS.override.md is active; AGENTS.md at this level is not used.')
    }
}
$rulePath = Join-Path $Root $relative
if (Test-Path -LiteralPath $rulePath -PathType Container) { throw "Expected a file: $rulePath" }
$existing = if (Test-Path -LiteralPath $rulePath) { [IO.File]::ReadAllText($rulePath) } else { '' }
function Get-Pattern([string]$Id) { '(?ms)^<!-- ' + [regex]::Escape($Id) + ':start -->\r?\n.*?^<!-- ' + [regex]::Escape($Id) + ':end -->[ \t]*(?:\r?\n|$)' }
function Get-Count([string]$Text,[string]$Id) {
    $count = [regex]::Matches($Text,(Get-Pattern $Id)).Count
    if (($Text.Contains("<!-- ${Id}:start -->") -or $Text.Contains("<!-- ${Id}:end -->")) -and $count -ne 1) { throw "Malformed or duplicated managed markers: $Id" }
    return $count
}
$null = Get-Count $existing 'requirement-confirmation'
$null = Get-Count $existing 'function-reuse'
$core = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'GLOBAL-RULES.md')).TrimEnd()
$reuse = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'FUNCTION-REUSE.md')).TrimEnd()
$skillDir = $null
if ($Target -in @('Codex','ClaudeCode')) {
    $skillRelative = if ($Scope -eq 'User') { 'skills/requirement-confirmation' } elseif ($Target -eq 'Codex') { '.agents/skills/requirement-confirmation' } else { '.claude/skills/requirement-confirmation' }
    $skillDir = Join-Path $Root $skillRelative
}
$sources = @{}
foreach ($name in @('SKILL.md','details.md')) { $sources[$name] = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "requirement-confirmation/$name")) }
if ($Action -eq 'Diagnose') {
    $block = [regex]::Match($existing,(Get-Pattern 'requirement-confirmation')).Value
    $version = if ($block -match 'v(\d+\.\d+)') { $Matches[1] } elseif ($block) { 'legacy' } else { 'not-installed' }
    $skillStatus = if (-not $skillDir) { 'not-applicable' } else { 'matching' }
    if ($skillDir) { foreach ($name in $sources.Keys) {
        $p = Join-Path $skillDir $name
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { $skillStatus = 'missing'; break }
        if ([IO.File]::ReadAllText($p) -cne $sources[$name]) { $skillStatus = 'different'; break }
    } }
    $outside = [regex]::Replace([regex]::Replace($existing,(Get-Pattern 'requirement-confirmation'),''),(Get-Pattern 'function-reuse'),'')
    $coreInstalled = [regex]::Replace([regex]::Replace($block,'\A<!-- requirement-confirmation:start -->\r?\n',''),'(?m)^<!-- requirement-confirmation:end -->[ \t]*\r?\n?\z','').TrimEnd()
    $reuseBlock = [regex]::Match($existing,(Get-Pattern 'function-reuse')).Value
    $reuseInstalled = [regex]::Replace([regex]::Replace($reuseBlock,'\A<!-- function-reuse:start -->\r?\n',''),'(?m)^<!-- function-reuse:end -->[ \t]*\r?\n?\z','').TrimEnd()
    if ($outside -match '直接执行|直接回答|不.*确认|无需.*确认') { $notices.Add('Possible competing preferences outside managed blocks; semantic review required.') }
    $notices.Add('Project/ancestor overrides and runtime tool availability are not exhaustively checked. Button persistence requires a live chat test.')
    [pscustomobject]@{ PackageVersion=$packageVersion; InstalledVersion=$version; RulePath=$rulePath; RuleMatchesPackage=($coreInstalled -ceq $core); ReuseMatchesPackage=($reuseInstalled -ceq $reuse); SkillDirectory=$skillDir; SkillStatus=$skillStatus; ConfirmationPresent=([bool]$block); ReusePresent=([bool]$reuseBlock -or $block.Contains('## 功能去重与复用')); Notices=@($notices.ToArray()) } | ConvertTo-Json -Depth 4
    return
}
$updated = $existing
# Migrate v1.3's nested reuse section to its own independently managed block.
$legacy = [regex]::Match($updated,(Get-Pattern 'requirement-confirmation'))
if ($legacy.Success -and $legacy.Value.Contains('## 功能去重与复用')) {
    $legacyReuse = [regex]::Match($legacy.Value,'(?ms)^## 功能去重与复用\r?\n.*?(?=^<!-- requirement-confirmation:end -->)').Value.TrimEnd()
    $stripped = $legacy.Value.Replace($legacyReuse,'')
    $updated = $updated.Substring(0,$legacy.Index) + $stripped + $updated.Substring($legacy.Index+$legacy.Length)
    if ((Get-Count $updated 'function-reuse') -eq 0) { $updated += "`n<!-- function-reuse:start -->`n$legacyReuse`n<!-- function-reuse:end -->`n" }
}
foreach ($id in @('requirement-confirmation','function-reuse')) {
    $selected = $Component -eq 'All' -or ($id -eq 'requirement-confirmation' -and $Component -eq 'Confirmation') -or ($id -eq 'function-reuse' -and $Component -eq 'Reuse')
    if (-not $selected) { continue }
    $pattern = Get-Pattern $id
    $count = Get-Count $updated $id
    if ($Action -eq 'Uninstall') { $updated = [regex]::Replace($updated,$pattern,''); continue }
    if ($header -and $existing -and -not $existing.Contains('<!-- requirement-confirmation:start -->') -and -not $existing.Contains('<!-- function-reuse:start -->')) { throw 'Unmanaged rule file exists; merge manually.' }
    $body = if ($id -eq 'requirement-confirmation') { $core } else { $reuse }
    $block = "<!-- ${id}:start -->`n$body`n<!-- ${id}:end -->`n"
    if ($count -eq 1) { $updated = [regex]::Replace($updated,$pattern,[System.Text.RegularExpressions.MatchEvaluator]{ param($m) $block }) }
    else { if (-not $updated) { $updated = $header }; $updated += "`n" + $block }
}
$operations = New-Object 'System.Collections.Generic.List[object]'
$deleteRule = $Action -eq 'Uninstall' -and ([string]::IsNullOrWhiteSpace($updated) -or ($header -and $updated.Trim() -ceq $header.Trim()))
$operations.Add([pscustomobject]@{Path=$rulePath; Content=$updated; Delete=$deleteRule})
if ($skillDir -and $Component -in @('All','Confirmation')) {
    foreach ($name in @('SKILL.md','details.md')) {
        $p = Join-Path $skillDir $name
        if (Test-Path -LiteralPath $p -PathType Container) { throw "Expected a skill file: $p" }
        $old = if (Test-Path -LiteralPath $p) { [IO.File]::ReadAllText($p) } else { $null }
        if ($Action -eq 'Install') {
            if ($null -ne $old -and $old -cne $sources[$name] -and -not $UpdateSkill) { throw 'Skill differs; review before using -UpdateSkill. Original files will be backed up.' }
            $operations.Add([pscustomobject]@{Path=$p; Content=$sources[$name]; Delete=$false})
        } elseif ($null -ne $old) {
            if ($old -ceq $sources[$name]) { $operations.Add([pscustomobject]@{Path=$p; Content=''; Delete=$true}) }
            else { Write-Warning "Customized file preserved: $p" }
        }
    }
}
. (Join-Path $PSScriptRoot 'Transaction.ps1')
Invoke-RuleTransaction -Operations $operations.ToArray()
Write-Output "$Action completed: $rulePath ($Component)"
Write-Output 'Open a new chat to test rule loading and buttons. Diagnose checks files only.'
