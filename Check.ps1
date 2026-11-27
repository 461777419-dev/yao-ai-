# File-level integration checks. Never writes to actual user settings.
param([Parameter(Mandatory=$true)][string]$TestRoot)
$ErrorActionPreference = 'Stop'
$packageVersion = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'VERSION')).Trim()
$TestRoot = [IO.Path]::GetFullPath($TestRoot)
if (Test-Path -LiteralPath $TestRoot) { throw 'Use a new test directory.' }
[IO.Directory]::CreateDirectory($TestRoot) | Out-Null
$installer = Join-Path $PSScriptRoot 'Install.ps1'
foreach ($target in @('Codex','ClaudeCode','GeminiCLI','Cursor','Copilot','Windsurf','Cline','Roo')) {
    $root = Join-Path $TestRoot $target
    [IO.Directory]::CreateDirectory($root) | Out-Null
    $missing = & $installer -Action Diagnose -Target $target -Scope Project -Root $root | ConvertFrom-Json
    if ($missing.InstalledVersion -ne 'not-installed' -or @(Get-ChildItem -LiteralPath $root -Force).Count) { throw "Diagnose mutated empty root: $target" }
    & $installer -Target $target -Scope Project -Root $root | Out-Null
    $report = & $installer -Action Diagnose -Target $target -Scope Project -Root $root | ConvertFrom-Json
    if ($report.InstalledVersion -ne $packageVersion -or -not $report.ReusePresent -or -not $report.RuleMatchesPackage -or -not $report.ReuseMatchesPackage) { throw "Install diagnostic mismatch: $target" }
    $before = @(Get-ChildItem -LiteralPath $root -Recurse -File | ForEach-Object { $_.FullName + ':' + (Get-FileHash -LiteralPath $_.FullName).Hash }) -join "`n"
    & $installer -Target $target -Scope Project -Root $root | Out-Null
    & $installer -Action Diagnose -Target $target -Scope Project -Root $root | Out-Null
    $after = @(Get-ChildItem -LiteralPath $root -Recurse -File | ForEach-Object { $_.FullName + ':' + (Get-FileHash -LiteralPath $_.FullName).Hash }) -join "`n"
    if ($before -cne $after) { throw "Reinstall or diagnosis changed files: $target" }
    & $installer -Action Uninstall -Target $target -Scope Project -Root $root -Component Confirmation | Out-Null
    $reuseOnly = & $installer -Action Diagnose -Target $target -Scope Project -Root $root | ConvertFrom-Json
    if ($reuseOnly.ConfirmationPresent -or -not $reuseOnly.ReusePresent) { throw "Independent confirmation uninstall failed: $target" }
    & $installer -Action Uninstall -Target $target -Scope Project -Root $root -Component Reuse | Out-Null
    if (Test-Path -LiteralPath $report.RulePath) { throw "Rule file not removed: $target" }
    Write-Output "PASS $target install, read-only diagnosis, idempotence, independent uninstall"
}
$legacyRoot = Join-Path $TestRoot 'legacy'
[IO.Directory]::CreateDirectory($legacyRoot) | Out-Null
$legacyPath = Join-Path $legacyRoot 'AGENTS.override.md'
$legacy = "# User custom instructions`n直接回答是旧偏好。`n<!-- requirement-confirmation:start -->`n## 旧需求确认`n保留确认`n## 功能去重与复用`n- 保留独有功能。`n<!-- requirement-confirmation:end -->`n"
[IO.File]::WriteAllText($legacyPath,$legacy)
[IO.File]::WriteAllText((Join-Path $legacyRoot 'AGENTS.md'),'base untouched')
& $installer -Target Codex -Root $legacyRoot -Component Confirmation | Out-Null
$migrated = [IO.File]::ReadAllText($legacyPath)
if (-not $migrated.StartsWith("# User custom instructions`n直接回答是旧偏好。`n") -or -not $migrated.Contains('- 保留独有功能。') -or ([regex]::Matches($migrated,'## 功能去重与复用')).Count -ne 1) { throw 'Legacy migration lost or duplicated reuse rules' }
if ([IO.File]::ReadAllText((Join-Path $legacyRoot 'AGENTS.md')) -cne 'base untouched') { throw 'Inactive base changed' }
$skillPath = Join-Path $legacyRoot 'skills/requirement-confirmation/SKILL.md'
[IO.File]::AppendAllText($skillPath,"`nCustom content")
$guarded = $false
try { & $installer -Target Codex -Root $legacyRoot | Out-Null } catch { if ($_.Exception.Message -notlike '*UpdateSkill*') { throw }; $guarded=$true }
if (-not $guarded -or [IO.File]::ReadAllText($legacyPath) -cne $migrated) { throw 'Customized skill overwrite guard failed' }
& $installer -Target Codex -Root $legacyRoot -UpdateSkill | Out-Null
$current = & $installer -Action Diagnose -Target Codex -Root $legacyRoot | ConvertFrom-Json
if ($current.SkillStatus -ne 'matching' -or $current.Notices.Count -lt 2) { throw 'Upgrade or conflict notices failed' }
Write-Output 'PASS legacy migration, override selection, preservation, customization guard and explicit upgrade'

# Exercise the actual transaction engine with a simulated write failure after partial mutation.
. (Join-Path $PSScriptRoot 'Transaction.ps1')
$rollbackRoot = Join-Path $TestRoot 'rollback'
[IO.Directory]::CreateDirectory($rollbackRoot) | Out-Null
$originalPath = Join-Path $rollbackRoot 'existing.txt'
$newPath = Join-Path $rollbackRoot 'new.txt'
[IO.File]::WriteAllBytes($originalPath,[byte[]]@(239,187,191,65,13,10))
$bytesBefore = [Convert]::ToBase64String([IO.File]::ReadAllBytes($originalPath))
$script:writeCalls=0
function Write-RuleFile([string]$Path,[string]$Content) {
    $script:writeCalls++
    [IO.File]::WriteAllText($Path,$Content)
    if ($script:writeCalls -eq 2) { throw 'simulated disk write failure' }
}
$rolledBack=$false
try {
    Invoke-RuleTransaction @(
        [pscustomobject]@{Path=$originalPath;Content='changed';Delete=$false},
        [pscustomobject]@{Path=$newPath;Content='new';Delete=$false}
    ) | Out-Null
} catch { if ($_.Exception.Message -notlike '*managed files rolled back*') { throw }; $rolledBack=$true }
if (-not $rolledBack -or (Test-Path -LiteralPath $newPath) -or [Convert]::ToBase64String([IO.File]::ReadAllBytes($originalPath)) -cne $bytesBefore) { throw 'Rollback did not restore exact bytes and remove newly written file' }
Write-Output 'PASS partial-write failure restores exact original bytes and removes new file'
