# Codex PreToolUse hook (matcher: Bash). Backs up files before a plain delete command; blocks deletes it
# cannot back up. ASCII only; Japanese text lives in backup-messages.json.

$ErrorActionPreference = 'SilentlyContinue'
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'backup-lib.ps1')

$data = [Console]::In.ReadToEnd() | ConvertFrom-Json
$cmd = $data.tool_input.command

$isDelete = $cmd -and ($cmd -match '(?i)(^|[\s;&|({"''])(rm|ri|del|erase|rd|rmdir|Remove-Item)(\s|$)')
$isTemp = $cmd -and ($cmd -match '(?i)AppData[\\/]+Local[\\/]+Temp([\\/]|$)')

$isSelfCleanup = $false
if ($cmd -and $isDelete) {
    $deleteMatches = [regex]::Matches($cmd, '(?im)^\s*(?:rm(?:\s+-\S+)*|Remove-Item(?:\s+-\S+)*)\s+(?<path>"[^"]+"|''[^'']+''|\S+)\s*$')
    foreach ($m in $deleteMatches) {
        $p = $m.Groups['path'].Value.Trim('"', "'")
        if ($p) {
            $escaped = [regex]::Escape($p)
            if ($cmd -match "(?i)>\s*$escaped(\s|$)") {
                $isSelfCleanup = $true
            }
        }
    }
}

# Git Bash style (/c/Users/...) and Windows style paths -> full Windows path. Relative paths use the hook's cwd.
function ConvertTo-WinPath([string]$p, [string]$cwd) {
    $p = $p.Trim('"', "'")
    if ($p -match '^(\\\\|//)[^\\/]') {
        $p = '\\' + ($p.Substring(2) -replace '/', '\')
        return $p
    } elseif ($p -match '^/([a-zA-Z])/(.*)$') {
        $p = $Matches[1].ToUpper() + ':\' + ($Matches[2] -replace '/', '\')
    } elseif ($p -match '^[a-zA-Z]:[\\/]') {
        $p = $p -replace '/', '\'
    } elseif ($p.StartsWith('~') -or $p.StartsWith('/') -or $p.StartsWith('\\')) {
        return $null
    } else {
        if (-not $cwd) { return $null }
        $p = Join-Path $cwd ($p -replace '/', '\')
    }
    return [System.IO.Path]::GetFullPath($p)
}

# Parses a plain delete command. Returns @{ paths = <array>; why = $null } or @{ paths = $null; why = <reason code> }.
function Get-DeleteTargets([string]$command) {
    $c = $command -replace '(?i)-Confirm:\$false', ''
    if ($c -match '[\r\n;&|`$*?<>(){}\[\]]') { return @{ paths = $null; why = 'complex' } }
    $tokens = @([regex]::Matches($c.Trim(), '"[^"]*"|''[^'']*''|\S+') | ForEach-Object { $_.Value })
    if ($tokens.Count -lt 2 -or $tokens[0] -notmatch '(?i)^(rm|remove-item|ri|del)$') { return @{ paths = $null; why = 'complex' } }
    $paths = @()
    $i = 1
    while ($i -lt $tokens.Count) {
        $t = $tokens[$i]
        $l = $t.ToLower()
        if ($l -in '-f', '-v', '-force') {
            # harmless flags
        } elseif ($l -match '^-(r|rf|fr|recurse|rv|vr)$') {
            return @{ paths = $null; why = 'recursive' }
        } elseif ($l -in '-path', '-literalpath') {
            $i++
            if ($i -ge $tokens.Count) { return @{ paths = $null; why = 'complex' } }
            $paths += $tokens[$i]
        } elseif ($l -eq '-erroraction') {
            $i++
        } elseif ($t.StartsWith('-')) {
            return @{ paths = $null; why = 'unknown_flag' }
        } else {
            $paths += $t
        }
        $i++
    }
    if ($paths.Count -eq 0) { return @{ paths = $null; why = 'complex' } }
    return @{ paths = $paths; why = $null }
}

if ($isDelete -and -not $isTemp -and -not $isSelfCleanup) {
    $parsed = Get-DeleteTargets $cmd
    $why = $parsed.why
    $full = @()
    $evacDirs = @{}
    if (-not $why) {
        foreach ($p in $parsed.paths) {
            $w = ConvertTo-WinPath $p $data.cwd
            if (-not $w) { $why = 'missing'; break }
            $code = Test-Backupable $w
            if ($code) {
                $ev = Get-EvacDir $w $code
                if (-not $ev) { $why = $code; break }
                $evacDirs[$w] = $ev
            }
            $full += $w
        }
    }
    if (-not $why) {
        $dests = @()
        foreach ($w in $full) {
            $d = Backup-File $w 'delete' $data $data.tool_name $evacDirs[$w]
            if (-not $d) { $why = 'copy_failed'; break }
            $dests += $d
        }
        if (-not $why) {
            Emit-Info ($script:Msg.backed_up_delete -f ($dests -join ', '))
            exit 0
        }
    }
    Emit-Deny ($script:Msg.deny_delete -f $cmd, (Get-WhyText $why))
}

exit 0
