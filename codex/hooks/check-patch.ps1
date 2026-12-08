# Codex PreToolUse hook (matcher: apply_patch). Backs up every existing file the patch updates, deletes or
# overwrites; blocks the patch when a file cannot be backed up. ASCII only.

$ErrorActionPreference = 'SilentlyContinue'
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'backup-lib.ps1')

$data = [Console]::In.ReadToEnd() | ConvertFrom-Json
$patch = [string]$data.tool_input.command
$found = [regex]::Matches($patch, '(?m)^\*\*\* (?<op>Update File|Delete File|Add File|Move to): (?<path>.+?)\r?$')
$dests = @()
foreach ($m in $found) {
    $p = $m.Groups['path'].Value.Trim() -replace '/', '\'
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $data.cwd $p }
    $full = [System.IO.Path]::GetFullPath($p)
    if (-not (Test-Path -LiteralPath $full)) { continue }
    $why = Test-Backupable $full
    $evac = ''
    if ($why) {
        $evac = Get-EvacDir $full $why
        if ($evac) { $why = $null }
    }
    if (-not $why) {
        $action = if ($m.Groups['op'].Value -eq 'Delete File') { 'delete' } else { 'overwrite' }
        $dest = Backup-File $full $action $data 'apply_patch' $evac
        if ($dest) { $dests += $dest; continue }
        $why = 'copy_failed'
    }
    Emit-Deny ($script:Msg.deny_patch -f $full, (Get-WhyText $why))
    exit 0
}
if ($dests.Count -gt 0) { Emit-Info ($script:Msg.backed_up_overwrite -f ($dests -join ', ')) }
exit 0
