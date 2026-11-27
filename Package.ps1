[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$OutputPath,
    [string]$WorkRoot = [IO.Path]::GetTempPath(),
    [switch]$RunInstallChecks
)
$ErrorActionPreference = 'Stop'
$OutputPath = [IO.Path]::GetFullPath($OutputPath)
if ([IO.Path]::GetExtension($OutputPath) -ne '.zip') { throw 'OutputPath must end in .zip.' }
if ((Test-Path -LiteralPath $OutputPath) -or (Test-Path -LiteralPath ($OutputPath + '.sha256'))) { throw 'Output already exists; choose a new path. Existing deliveries are preserved.' }
$version = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'VERSION')).Trim()
if ($version -notmatch '^\d+\.\d+(?:\.\d+)?$') { throw 'Invalid VERSION.' }
$allow = @('VERSION','GLOBAL-RULES.md','FUNCTION-REUSE.md','workflow-details.md','Build.ps1','Install.ps1','Transaction.ps1','Package.ps1','Check.ps1','README.md','VALIDATION.md','requirement-confirmation/SKILL.md','requirement-confirmation/details.md')
foreach ($file in $allow | Where-Object { $_ -notlike 'requirement-confirmation/*' }) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $file) -PathType Leaf)) { throw "Missing source: $file" }
}
# Optimize mechanically by regenerating outputs from canonical sources; never rewrite semantics.
& (Join-Path $PSScriptRoot 'Build.ps1')
$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($file in $allow) {
    $p = Join-Path $PSScriptRoot $file
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "Missing required file: $file" }
    if ([IO.Path]::GetExtension($p) -eq '.ps1') {
        $tokens=$null; $errors=$null
        [System.Management.Automation.Language.Parser]::ParseFile($p,[ref]$tokens,[ref]$errors) | Out-Null
        if ($errors.Count) { throw ("PowerShell syntax: $file : " + ($errors | Out-String)) }
    }
}
foreach ($file in @('GLOBAL-RULES.md','workflow-details.md','README.md')) {
    $content = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $file))
    if ($content.Split("`n")[0].TrimEnd() -notmatch ('v' + [regex]::Escape($version) + '$')) { throw "Version mismatch: $file" }
}
foreach ($file in @('GLOBAL-RULES.md','FUNCTION-REUSE.md','workflow-details.md')) {
    $lines = [IO.File]::ReadAllLines((Join-Path $PSScriptRoot $file))
    $duplicates = @($lines | Where-Object { $_.StartsWith('- ') } | Group-Object | Where-Object Count -gt 1)
    $paragraphs = [regex]::Split(($lines -join "`n").Trim(),'\n\s*\n')
    $duplicateParagraphs = @($paragraphs | Where-Object { $_ -notmatch '^#' } | Group-Object | Where-Object Count -gt 1)
    if ($duplicates.Count -or $duplicateParagraphs.Count) { throw "Duplicate rule or paragraph; consolidate source before packaging: $file" }
    if (($lines -join "`n") -match '\[TODO:|\[PLACEHOLDER') { throw "Unfinished source: $file" }
}
$core = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'GLOBAL-RULES.md')).TrimEnd()
$skill = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'requirement-confirmation/SKILL.md'))
$details = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'workflow-details.md')).TrimEnd() + "`n"
if (-not $skill.Contains($core) -or $skill -notmatch '\A---\r?\nname: requirement-confirmation\r?\ndescription: [^\r\n]+\r?\n---\r?\n' -or -not $skill.Contains('details.md')) { throw 'Generated skill metadata, core or details reference mismatch.' }
if ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'requirement-confirmation/details.md')) -cne $details) { throw 'Generated details differ from source.' }
foreach ($file in @('Install.ps1','Build.ps1')) {
    $content = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $file))
    foreach ($match in [regex]::Matches($content,'Join-Path \$PSScriptRoot ''([^'']+)''')) {
        if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $match.Groups[1].Value))) { throw "Missing local reference: $($match.Groups[1].Value)" }
    }
}
$work = Join-Path ([IO.Path]::GetFullPath($WorkRoot)) ('requirement-package-' + [guid]::NewGuid().ToString('N'))
$stage = Join-Path $work 'requirement-confirmation'
[IO.Directory]::CreateDirectory($stage) | Out-Null
if ($RunInstallChecks) { & (Join-Path $PSScriptRoot 'Check.ps1') -TestRoot (Join-Path $work 'installation-checks') }
foreach ($file in $allow) {
    $dest = Join-Path $stage $file
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest)) | Out-Null
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $dest
}
$installStatus = if ($RunInstallChecks) { 'passed (file-level integration checks)' } else { 'not run (packaging checks only)' }
$report = "# Package report v$version`n`n- Generated skill and details from canonical sources.`n- Included allowlisted files only; backups, temporary files and local configurations excluded.`n- Version, PowerShell syntax, duplicate rule/paragraph, metadata and local reference checks passed.`n- Install checks: $installStatus.`n- Semantic capability changes: none performed by packager; existing user-approved workflow retained.`n- Runtime button persistence and cross-platform model behavior: not verified.`n- manifest.json hashes every payload file except itself; outer .sha256 hashes the ZIP.`n"
[IO.File]::WriteAllText((Join-Path $stage 'PACKAGE-REPORT.md'),$report,$utf8)
$entries = @($allow + 'PACKAGE-REPORT.md' | Sort-Object | ForEach-Object {
    $p=Join-Path $stage $_
    [pscustomobject]@{Path=$_;Bytes=(Get-Item -LiteralPath $p).Length;SHA256=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash}
})
$manifest = [pscustomobject]@{Version=$version;Files=$entries} | ConvertTo-Json -Depth 5
[IO.File]::WriteAllText((Join-Path $stage 'manifest.json'),$manifest,$utf8)
$candidate = Join-Path $work 'candidate.zip'
Compress-Archive -LiteralPath $stage -DestinationPath $candidate -CompressionLevel Optimal
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($candidate)
try {
    if ($zip.Entries.Count -ne $entries.Count + 1) { throw 'Unexpected ZIP entry count.' }
    foreach ($entry in $entries) {
        $zipPath = 'requirement-confirmation/' + $entry.Path
        $matched = @($zip.Entries | Where-Object { $_.FullName.Replace('\','/') -ceq $zipPath })
        if ($matched.Count -ne 1 -or $matched[0].Length -ne $entry.Bytes) { throw "ZIP entry mismatch: $zipPath" }
        $stream=$matched[0].Open(); $sha=[Security.Cryptography.SHA256]::Create()
        try { $hash=([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','') } finally { $stream.Dispose(); $sha.Dispose() }
        if ($hash -cne $entry.SHA256) { throw "ZIP hash mismatch: $zipPath" }
    }
    $manifestEntry = @($zip.Entries | Where-Object { $_.FullName.Replace('\','/') -ceq 'requirement-confirmation/manifest.json' })
    if ($manifestEntry.Count -ne 1) { throw 'Missing manifest in ZIP.' }
    $reader=New-Object IO.StreamReader($manifestEntry[0].Open())
    try { if ($reader.ReadToEnd() -cne $manifest) { throw 'ZIP manifest changed.' } } finally { $reader.Dispose() }
} finally { $zip.Dispose() }
$checksum = (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash + '  ' + [IO.Path]::GetFileName($OutputPath) + "`n"
$candidateHash=Join-Path $work 'candidate.sha256'
[IO.File]::WriteAllText($candidateHash,$checksum,$utf8)
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($OutputPath)) | Out-Null
# Refuse overwrite; a failed checksum publication removes only the newly published ZIP.
try {
    [IO.File]::Move($candidate,$OutputPath)
    try { [IO.File]::Move($candidateHash,$OutputPath + '.sha256') }
    catch { [IO.File]::Delete($OutputPath); throw }
} catch { throw }
Write-Output "Package verified: $OutputPath"
Write-Output "Checksum: $OutputPath.sha256"
