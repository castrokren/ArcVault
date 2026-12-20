$ErrorActionPreference = 'Stop'
$stateDir = Join-Path $env:TEMP 'ollama-help'

function Stop-Tracked([string]$pidFile, [string]$namePattern, [string]$label) {
    if (-not (Test-Path $pidFile)) { Write-Output "$label not running (no PID file)."; return }
    $tracked = (Get-Content $pidFile -Raw).Trim()
    $proc = $null
    if ($tracked -match '^\d+$') { $proc = Get-Process -Id ([int]$tracked) -ErrorAction SilentlyContinue }
    if ($proc -and $proc.ProcessName -like $namePattern) {
        & taskkill.exe /PID $proc.Id /T /F | Out-Null
        Write-Output "Stopped $label (PID $($proc.Id))."
    } else {
        Write-Output "$label was not running."
    }
    Remove-Item -Force -ErrorAction SilentlyContinue $pidFile
}

Stop-Tracked (Join-Path $stateDir 'tunnel.pid') 'cloudflared*' 'cloudflared'
Stop-Tracked (Join-Path $stateDir 'ollama.pid') 'cmd*' 'ollama'
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $stateDir 'tunnel.url')
Write-Output 'Session stopped.'
