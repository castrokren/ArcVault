param(
    [int]$Port = 11434,
    [int]$TimeoutSec = 90
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$stateDir = Join-Path $env:TEMP 'ollama-help'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$pidFile = Join-Path $stateDir 'tunnel.pid'
$urlFile = Join-Path $stateDir 'tunnel.url'
$logFile = Join-Path $stateDir 'cloudflared.log'

function Find-Cloudflared {
    $cmd = Get-Command cloudflared.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
        'C:\Program Files (x86)\cloudflared\cloudflared.exe',
        'C:\Program Files\cloudflared\cloudflared.exe')) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

function Test-Endpoint([string]$url) {
    try {
        $null = Invoke-RestMethod -Uri "$url/v1/models" -TimeoutSec 5
        return $true
    } catch { return $false }
}

function Stop-TrackedTunnel {
    if (-not (Test-Path $pidFile)) { return }
    $oldId = (Get-Content $pidFile -Raw).Trim()
    if ($oldId -match '^\d+$') {
        $oldProc = Get-Process -Id ([int]$oldId) -ErrorAction SilentlyContinue
        if ($oldProc -and $oldProc.ProcessName -like 'cloudflared*') {
            & taskkill.exe /PID $oldProc.Id /T /F | Out-Null
        }
    }
    Remove-Item -Force -ErrorAction SilentlyContinue $pidFile, $urlFile
}

# Reuse a tunnel that this skill started and that still answers.
if ((Test-Path $pidFile) -and (Test-Path $urlFile)) {
    $oldId = (Get-Content $pidFile -Raw).Trim()
    $oldProc = $null
    if ($oldId -match '^\d+$') { $oldProc = Get-Process -Id ([int]$oldId) -ErrorAction SilentlyContinue }
    if ($oldProc -and $oldProc.ProcessName -like 'cloudflared*') {
        $oldUrl = ''
        if (Test-Path $urlFile) { $oldUrl = (Get-Content $urlFile -Raw).Trim() }
        $alive = $false
        if ($oldUrl) {
            for ($i = 0; $i -lt 3; $i++) {
                if (Test-Endpoint $oldUrl) { $alive = $true; break }
                Start-Sleep -Seconds 1
            }
        }
        if ($alive) {
            Write-Output "Tunnel already running (PID $($oldProc.Id), reused)."
            Write-Output "Base URL: $oldUrl/v1"
            Write-Output 'API key: (empty)'
            exit 0
        }
    }
}

# Remove a stale tunnel from an earlier failed start.
Stop-TrackedTunnel

# Make sure Ollama answers locally first.
try { $null = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/api/tags" -TimeoutSec 3 }
catch { Write-Error "Ollama does not answer on port $Port. Run start-ollama.ps1 first."; exit 1 }

$exe = Find-Cloudflared
if (-not $exe) { Write-Error 'cloudflared.exe not found. Install it with: winget install Cloudflare.cloudflared'; exit 1 }

Remove-Item -Force -ErrorAction SilentlyContinue $logFile
$cmdLine = '"' + $exe + '" tunnel --url http://localhost:' + $Port +
    ' --http-host-header localhost:' + $Port +
    ' --logfile "' + $logFile + '" --loglevel info'
$startup = ([wmiclass]'Win32_ProcessStartup').CreateInstance()
$startup.ShowWindow = [uint16]0
$r = ([wmiclass]'Win32_Process').Create($cmdLine, $stateDir, $startup)
if ($r.ReturnValue -ne 0) { Write-Error "Could not start cloudflared (WMI code $($r.ReturnValue))."; exit 1 }
$newId = [int]$r.ProcessId
Set-Content -Path $pidFile -Value $newId -Encoding ascii
Write-Output "Started cloudflared (PID $newId, log $logFile)."

$deadline = (Get-Date).AddSeconds($TimeoutSec)
$url = $null
while (-not $url -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 500
    if (-not (Get-Process -Id $newId -ErrorAction SilentlyContinue)) { break }
    if (Test-Path $logFile) {
        $text = Get-Content $logFile -Raw -ErrorAction SilentlyContinue
        if ($text -match 'https://[a-z0-9-]+\.trycloudflare\.com') { $url = $Matches[0] }
    }
}

$ok = $false
if ($url) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if (Test-Endpoint $url) { $ok = $true; break }
        Start-Sleep -Seconds 1
    }
}

if (-not $ok) {
    Stop-TrackedTunnel
    if (-not $url) { Write-Error "No tunnel URL found. See $logFile." }
    else { Write-Error "Tunnel URL $url did not answer on /v1/models. The failed tunnel was stopped. See $logFile." }
    exit 1
}

Set-Content -Path $urlFile -Value $url -Encoding ascii
Write-Output "Tunnel URL: $url"
Write-Output "Base URL: $url/v1"
Write-Output 'API key: (empty)'
