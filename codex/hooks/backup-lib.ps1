# Shared helpers for the check-delete / check-overwrite hooks (dot-sourced).
# Before a file is deleted or overwritten, copy it to ~/.codex/auto-backup/<date>/ and append one line to
# ~/.codex/auto-backup/log.jsonl (when, which session, what, why). Nothing is purged automatically.
# This file is ASCII only on purpose (PowerShell 5.1 misreads BOM-less UTF-8); Japanese text lives in backup-messages.json.

$script:Root = Join-Path $env:USERPROFILE '.codex\auto-backup'
$script:MaxBytes = 50MB
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)
$script:Msg = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'backup-messages.json'), $script:Utf8))

# Returns $null when the file can be backed up, otherwise a reason code (a key of "why" in backup-messages.json).
function Test-Backupable([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return 'missing' }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return 'notfile' }
    if ($path.StartsWith($script:Root, [StringComparison]::OrdinalIgnoreCase)) { return 'inbackup' }
    if ($path -match '(?i)(\\\.secrets\\|\.env$|\.env\.|credential|password|token|\.pem$|\.key$|id_rsa)') { return 'secret' }
    if ($path.StartsWith('\\')) { return 'network' }
    try {
        if ([System.IO.DriveInfo]::new($path.Substring(0, 1)).DriveType -eq 'Network') { return 'network' }
    } catch { return 'network' }
    if ((Get-Item -LiteralPath $path).Length -gt $script:MaxBytes) { return 'big' }
    return $null
}

# NAS evacuation: network files and local files over 50MB are copied to the evacuation
# folders on the NAS instead of asking. Returns the evacuation folder for the file, or $null when it cannot be
# evacuated (not a network/big file, over 2GB, the evacuation folder is unreachable, or the file is already in it).
# Secret-like files never get here (Test-Backupable returns 'secret' first), so they still ask.
$script:EvacRoot = $script:Msg.evac_root
$script:EvacMaxBytes = 2GB
function Get-EvacDir([string]$path, [string]$code) {
    if ($code -ne 'network' -and $code -ne 'big') { return $null }
    if (-not $script:EvacRoot -or -not (Test-Path -LiteralPath $script:EvacRoot)) { return $null }
    if ($path -like ('*\' + $script:Msg.evac_name + '\*')) { return $null }
    if ((Get-Item -LiteralPath $path).Length -gt $script:EvacMaxBytes) { return $null }
    $sub = if ($code -eq 'network') { $script:Msg.evac_dir_nas } else { $script:Msg.evac_dir_big }
    return (Join-Path $script:EvacRoot $sub)
}

function Short-Text([string]$s, [int]$max) {
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -gt $max) { return $s.Substring(0, $max) + '...' }
    return $s
}

# Reads the tail of the session transcript and returns the last user request and the last assistant remark.
# Used as the "why" when the tool call has no description (the Write tool never has one).
function Get-ContextReason([string]$transcript) {
    $result = @{ request = $null; note = $null }
    if (-not $transcript -or -not (Test-Path -LiteralPath $transcript)) { return $result }
    try {
        $fs = [System.IO.File]::Open($transcript, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $len = $fs.Length
        $take = [int][Math]::Min($len, 600KB)
        $null = $fs.Seek($len - $take, [System.IO.SeekOrigin]::Begin)
        $buf = New-Object byte[] $take
        $read = $fs.Read($buf, 0, $take)
        $fs.Close()
        $lines = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read) -split "`n"
        if ($len -gt $take) { $lines = @($lines | Select-Object -Skip 1) }
    } catch { return $result }
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if ($result.request -and $result.note) { break }
        $l = $lines[$i].Trim()
        if ($l.Length -lt 20 -or $l.Length -gt 300000 -or $l.Contains('"type":"tool_result"')) { continue }
        try { $o = $l | ConvertFrom-Json } catch { continue }
        $role = $o.message.role
        $c = $o.message.content
        $texts = @()
        if ($c -is [string]) {
            $texts += $c
        } else {
            foreach ($b in @($c)) { if ($b.type -eq 'text' -and $b.text) { $texts += [string]$b.text } }
        }
        if ($role -eq 'user' -and -not $result.request) {
            foreach ($t in $texts) {
                if (-not $t.TrimStart().StartsWith('<')) { $result.request = Short-Text $t 100; break }
            }
        } elseif ($role -eq 'assistant' -and -not $result.note -and $texts.Count -gt 0) {
            $result.note = Short-Text $texts[$texts.Count - 1] 100
        }
    }
    return $result
}

# Copies the file into the backup folder and logs it. Returns the backup path, or $null if the copy failed.
function Backup-File([string]$path, [string]$action, $data, [string]$tool, [string]$evacDir = '') {
    $now = Get-Date
    $base = if ($evacDir) { $evacDir } else { $script:Root }
    $dir = Join-Path $base ($now.ToString('yyyy-MM-dd'))
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $name = $now.ToString('HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '_' + (Split-Path -Leaf $path)
    $dest = Join-Path $dir $name
    Copy-Item -LiteralPath $path -Destination $dest -Force
    if (-not (Test-Path -LiteralPath $dest)) { return $null }
    $bytes = (Get-Item -LiteralPath $dest).Length
    if ($bytes -ne (Get-Item -LiteralPath $path).Length) { return $null }
    $ctx = Get-ContextReason $data.transcript_path
    $reason = $data.tool_input.description
    if (-not $reason) {
        if ($ctx.request -or $ctx.note) {
            $reason = $script:Msg.reason_from_context -f $ctx.request, $ctx.note
        } else {
            $reason = $script:Msg.no_reason
        }
    }
    $entry = [ordered]@{
        time       = $now.ToString('yyyy-MM-ddTHH:mm:ss')
        action     = $action
        tool       = $tool
        kind       = $(if ($evacDir) { 'evacuate' } else { 'backup' })
        target     = $path
        backup     = $dest
        bytes      = $bytes
        reason     = $reason
        request    = $ctx.request
        note       = $ctx.note
        command    = $data.tool_input.command
        cwd        = $data.cwd
        session_id = $data.session_id
        transcript = $data.transcript_path
    }
    [System.IO.File]::AppendAllText((Join-Path $script:Root 'log.jsonl'), ($entry | ConvertTo-Json -Compress) + "`n", $script:Utf8)
    return $dest
}

function Emit-Info([string]$text) {
    @{ systemMessage = $text } | ConvertTo-Json -Compress
}

function Emit-Ask([string]$hookText, [string]$reason) {
    @{
        systemMessage      = $hookText
        hookSpecificOutput = @{
            hookEventName            = 'PreToolUse'
            permissionDecision       = 'ask'
            permissionDecisionReason = $reason
        }
    } | ConvertTo-Json -Depth 5 -Compress
}

function Get-WhyText([string]$code) {
    $t = $script:Msg.why.$code
    if ($t) { return $t }
    return $code
}

# Codex does not support permissionDecision "ask" (it would let the command run), so block instead.
function Emit-Deny([string]$reason) {
    @{
        systemMessage      = $reason
        hookSpecificOutput = @{
            hookEventName            = 'PreToolUse'
            permissionDecision       = 'deny'
            permissionDecisionReason = $reason
        }
    } | ConvertTo-Json -Depth 5 -Compress
}
