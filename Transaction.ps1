function Write-RuleFile([string]$Path,[string]$Content) {
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path)) | Out-Null
    [IO.File]::WriteAllText($Path,$Content,$encoding)
}
function Invoke-RuleTransaction([object[]]$Operations) {
    $snapshots = New-Object 'System.Collections.Generic.List[object]'
    foreach ($op in $Operations) {
        $exists = Test-Path -LiteralPath $op.Path -PathType Leaf
        $bytes = if ($exists) { [IO.File]::ReadAllBytes($op.Path) } else { $null }
        if ($op.Delete -and -not $exists) { continue }
        if (-not $op.Delete -and $exists -and [IO.File]::ReadAllText($op.Path) -ceq $op.Content) { continue }
        $snapshots.Add([pscustomobject]@{Operation=$op; Existed=$exists; Bytes=$bytes})
    }
    foreach ($s in $snapshots) {
        if ($s.Existed) {
            $backup = $s.Operation.Path + '.reqconfirm.' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffff') + '.bak'
            [IO.File]::WriteAllBytes($backup,$s.Bytes)
            Write-Output "Backup: $backup"
        }
    }
    $applied = New-Object 'System.Collections.Generic.List[object]'
    try {
        foreach ($s in $snapshots) {
            $applied.Add($s)
            if ($s.Operation.Delete) { Remove-Item -LiteralPath $s.Operation.Path -ErrorAction Stop }
            else { Write-RuleFile -Path $s.Operation.Path -Content $s.Operation.Content }
        }
    } catch {
        $failure = $_
        $restoreErrors = New-Object 'System.Collections.Generic.List[string]'
        for ($i=$applied.Count-1; $i -ge 0; $i--) {
            $s = $applied[$i]
            try {
                if ($s.Existed) { [IO.File]::WriteAllBytes($s.Operation.Path,$s.Bytes) }
                elseif (Test-Path -LiteralPath $s.Operation.Path -PathType Leaf) { Remove-Item -LiteralPath $s.Operation.Path -ErrorAction Stop }
            } catch { $restoreErrors.Add($s.Operation.Path + ': ' + $_.Exception.Message) }
        }
        if ($restoreErrors.Count) { throw ('Update failed; automatic rollback incomplete. Restore .bak files: ' + ($restoreErrors -join '; ') + '. Original failure: ' + $failure.Exception.Message) }
        throw ('Update failed; managed files rolled back. Backups retained. Original failure: ' + $failure.Exception.Message)
    }
}
