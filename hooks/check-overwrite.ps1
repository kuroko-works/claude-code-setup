# PreToolUse hook for the Write tool.
# When the target file already exists, copy it to ~/.claude/auto-backup first (logged in log.jsonl)
# and let the write go ahead. If it cannot be backed up (network, secret-like, over 50MB, ...), fall back to
# the permission prompt (permissionDecision: ask). See backup-lib.ps1.
# ASCII only on purpose (PowerShell 5.1 misreads BOM-less UTF-8); Japanese text lives in backup-messages.json.

$ErrorActionPreference = 'SilentlyContinue'
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'backup-lib.ps1')

$data = [Console]::In.ReadToEnd() | ConvertFrom-Json
$path = $data.tool_input.file_path

if ($path -and (Test-Path -LiteralPath $path)) {
    $full = (Resolve-Path -LiteralPath $path).ProviderPath
    $why = Test-Backupable $full
    $evac = ''
    if ($why) {
        $evac = Get-EvacDir $full $why
        if ($evac) { $why = $null }
    }
    if (-not $why) {
        $dest = Backup-File $full 'overwrite' $data 'Write' $evac
        if ($dest) {
            Emit-Info ($script:Msg.backed_up_overwrite -f $dest)
            exit 0
        }
        $why = 'copy_failed'
    }
    Emit-Ask ($script:Msg.hook_overwrite -f $full) ($script:Msg.ask_overwrite -f $full, (Get-WhyText $why))
}

exit 0
