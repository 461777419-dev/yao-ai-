# GLOBAL-RULES.md and workflow-details.md are the only workflow sources.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$core = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'GLOBAL-RULES.md')).TrimEnd()
$detail = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'workflow-details.md')).TrimEnd()
$dir = Join-Path $PSScriptRoot 'requirement-confirmation'
[IO.Directory]::CreateDirectory($dir) | Out-Null
$entry = "---`nname: requirement-confirmation`ndescription: 启用需求确认时，先归纳复述再用原生选择工具确认，支持版本绑定、暂停恢复与用户指定模式。`n---`n`n" + $core + "`n`n复杂状态处理时按需阅读同目录 details.md；不在每轮重复读取。功能去重为可独立安装的规则，不授权自动清理现有技能。`n"
[IO.File]::WriteAllText((Join-Path $dir 'SKILL.md'), $entry, $utf8)
[IO.File]::WriteAllText((Join-Path $dir 'details.md'), $detail + "`n", $utf8)
