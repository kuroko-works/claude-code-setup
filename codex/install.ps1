# Copies the Codex settings into the user's folders. Existing files are never overwritten.
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$codex = Join-Path $env:USERPROFILE '.codex'
$agentsHome = Join-Path $env:USERPROFILE '.agents'

function Copy-New([string]$from, [string]$to) {
    if (Test-Path -LiteralPath $to) { Write-Host "SKIP (already exists): $to"; return }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
    Copy-Item -LiteralPath $from -Destination $to
    Write-Host "OK: $to"
}

Copy-New (Join-Path $src 'AGENTS.md') (Join-Path $codex 'AGENTS.md')
Get-ChildItem (Join-Path $src 'skills') -Directory | ForEach-Object {
    Copy-New (Join-Path $_.FullName 'SKILL.md') (Join-Path $agentsHome ('skills\' + $_.Name + '\SKILL.md'))
}
Get-ChildItem (Join-Path $src 'agents') -File | ForEach-Object {
    Copy-New $_.FullName (Join-Path $codex ('agents\' + $_.Name))
}
Get-ChildItem (Join-Path $src 'hooks') -File | ForEach-Object {
    Copy-New $_.FullName (Join-Path $codex ('hooks\' + $_.Name))
}

$hooksJson = Join-Path $codex 'hooks.json'
if (Test-Path -LiteralPath $hooksJson) {
    Write-Host "SKIP (already exists): $hooksJson  -> add the hooks by hand (see README)"
} else {
    $run = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $codex 'hooks') + '\'
    $config = @{ hooks = @{ PreToolUse = @(
        @{ matcher = 'Bash'; hooks = @(@{ type = 'command'; command = $run + 'check-delete.ps1"' }) },
        @{ matcher = 'apply_patch'; hooks = @(@{ type = 'command'; command = $run + 'check-patch.ps1"' }) }
    ) } }
    [System.IO.File]::WriteAllText($hooksJson, ($config | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "OK: $hooksJson"
}
Write-Host ''
Write-Host 'Done. Restart Codex, then run /hooks and trust the two hooks.'
