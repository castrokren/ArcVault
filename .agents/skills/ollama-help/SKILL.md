---
name: ollama-help
description: "Start the local Ollama server (model huihui_ai/qwen2.5-abliterate:3b) and a public Cloudflare tunnel for one session, and stop both at the end. Use when the user says Ollama-help, asks to start or stop the local Ollama endpoint for Freebuff, or needs the public HTTPS Base URL."
version: 1.0.0
---

# Ollama-help

This skill runs Ollama and a Cloudflare quick tunnel for the current session only.
It does not install services, logon tasks or the Ollama desktop app.

Model: `huihui_ai/qwen2.5-abliterate:3b`
State folder: `%TEMP%\ollama-help\` (PID files, logs, tunnel URL)

## Start

Run the two scripts in this order, from the project root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .agents/skills/ollama-help/scripts/start-ollama.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .agents/skills/ollama-help/scripts/start-tunnel.ps1
```

- `start-ollama.ps1` reuses a server that already answers on port 11434. It pulls the model only if it is missing. It starts `ollama serve` hidden and waits for `http://127.0.0.1:11434/api/tags`.
- `start-tunnel.ps1` starts `cloudflared` hidden with `--http-host-header localhost:11434` (Ollama returns 403 to non-local Host headers). It reads the `https://*.trycloudflare.com` URL from the log and waits for `GET <url>/v1/models` = 200.

Then give the user these Freebuff provider values:

- Provider: Custom OpenAI-compatible
- Base URL: the `Base URL` line printed by `start-tunnel.ps1` (`https://<random>.trycloudflare.com/v1`)
- API key: empty
- Model ID: `huihui_ai/qwen2.5-abliterate:3b`

Tell the user two things:
1. The quick tunnel URL is public and changes each time it starts.
2. The 3B model is weak at tool calling.

## Stop

Run this when the session ends or the user asks to stop:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .agents/skills/ollama-help/scripts/stop.ps1
```

`stop.ps1` ends only the processes whose PIDs are in `%TEMP%\ollama-help\`. It does not touch other Ollama or cloudflared processes.

## Rules

- Do not create a service, a logon task or a scheduled job.
- Do not start the Ollama desktop app.
- Do not print or store API keys in the state folder.
- If a script fails, show its error text and the log path it prints.
