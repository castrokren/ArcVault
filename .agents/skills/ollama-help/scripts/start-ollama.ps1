param(
    [string]$Model = 'huihui_ai/qwen2.5-abliterate:3b',
    [int]$Port = 11434
)

$ErrorActionPreference = 'Stop'
$stateDir = Join-Path $env:TEMP 'ollama-help'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$pidFile = Join-Path $stateDir 'ollama.pid'
$logFile = Join-Path $stateDir 'ollama.log'
$base = "http://127.0.0.1:$Port"

function Test-Ollama {
    try {
        $r = Invoke-RestMethod -Uri "$base/api/tags" -TimeoutSec 3
        return $r
    } catch { return $null }
}

function Find-Ollama {
    $cmd = Get-Command ollama.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $p = Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'
    if (Test-Path $p) { return $p }
    return $null
}

$tags = Test-Ollama
if ($tags) {
    Write-Output "Ollama already answers on $base (reused)."
} else {
    $exe = Find-Ollama
    if (-not $exe) { Write-Error 'ollama.exe not found on PATH or in LOCALAPPDATA\Programs\Ollama.'; exit 1 }
    $cmdLine = 'cmd.exe /c "set OLLAMA_HOST=127.0.0.1:' + $Port + '&& "' + $exe + '" serve > "' + $logFile + '" 2>&1"'
    $startup = ([wmiclass]'Win32_ProcessStartup').CreateInstance()
    $startup.ShowWindow = [uint16]0
    $r = ([wmiclass]'Win32_Process').Create($cmdLine, $stateDir, $startup)
    if ($r.ReturnValue -ne 0) { Write-Error "Could not start ollama serve (WMI code $($r.ReturnValue))."; exit 1 }
    $newId = [int]$r.ProcessId
    Set-Content -Path $pidFile -Value $newId -Encoding ascii
    Write-Output "Started ollama serve (PID $newId, log $logFile)."
    $ok = $false
    for ($i = 0; $i -lt 120; $i++) {
        Start-Sleep -Milliseconds 500
        $tags = Test-Ollama
        if ($tags) { $ok = $true; break }
    }
    if (-not $ok) {
        & taskkill.exe /PID $newId /T /F | Out-Null
        Remove-Item -Force -ErrorAction SilentlyContinue $pidFile
        Write-Error "Ollama did not answer on $base. The start was stopped. See $logFile."
        exit 1
    }
}

# Pull the model only if it is missing.
$names = @()
if ($tags -and $tags.models) { $names = @($tags.models | ForEach-Object { $_.name }) }
if ($names -notcontains $Model) {
    $exe = Find-Ollama
    Write-Output "Model $Model not found. Pulling it now..."
    & $exe pull $Model
    if ($LASTEXITCODE -ne 0) { Write-Error "Pull of $Model failed."; exit 1 }
} else {
    Write-Output "Model $Model is present."
}

Write-Output "Local endpoint: $base"
Write-Output "Model ID: $Model"
