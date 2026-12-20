<#
.SYNOPSIS
  Starts the RealismoDinamico 1.0 Voice Commander stack on dds-vm:
    1. whisper-server.exe (ggml-small.en.bin kept hot in RAM on 127.0.0.1:8178)
    2. voice_bridge.py --srs (SRS 124.0 AM -> Whisper -> Gemma 4 E4B -> HoundTTS)

.EXAMPLE
  .\tools\start_voice_stack.ps1
  .\tools\start_voice_stack.ps1 -Side BLUE -Freq 124.0
  .\tools\start_voice_stack.ps1 -Both
#>
param(
    [ValidateSet("BLUE", "RED")]
    [string]$Side = "BLUE",
    [switch]$Both,
    [double]$Freq = 124.0,
    [string]$Mod = "AM",
    [string]$SrsHost = "127.0.0.1",
    [int]$SrsPort = 5002,
    [int]$WhisperPort = 8178,
    [int]$WhisperThreads = 6,
    [string]$WhisperServerExe = "C:\Users\leuxi\Desktop\whisper-cpp\Release\whisper-server.exe",
    [string]$WhisperModel = "C:\Users\leuxi\Desktop\skyeye-windows-amd64-vulkan\ggml-small.en.bin",
    [switch]$NoCallsignFilter,
    [switch]$SkipSkyEye,
    [string]$SkyEyeBlueDir = "C:\Users\leuxi\Desktop\skyeye-windows-amd64-vulkan",
    [string]$SkyEyeRedDir = "C:\Users\leuxi\Desktop\skyeye-windows-amd64-vulkan - Copy",
    [switch]$DebugMode
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$BridgePy = Join-Path $PSScriptRoot "voice_bridge.py"
$WhisperUrl = "http://127.0.0.1:$WhisperPort/inference"

if (-not (Test-Path $WhisperServerExe)) {
    throw "whisper-server.exe not found at $WhisperServerExe"
}
if (-not (Test-Path $WhisperModel)) {
    throw "Whisper model not found at $WhisperModel"
}

$whisperProc = $null
$skyEyeProcs = @()
$bridgeProcs = @()

function Ensure-SkyEye {
    param(
        [string]$ServiceName,
        [string]$Dir,
        [string]$Label
    )
    if (-not (Test-Path $Dir)) {
        Write-Warning "[voice_stack] SkyEye ($Label) directory not found: $Dir"
        return $null
    }
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.Status -ne "Running") {
            Write-Host "[voice_stack] Starting Windows service '$ServiceName' ($Label)..."
            try {
                Start-Service -Name $ServiceName -ErrorAction Stop
            } catch {
                Write-Warning "[voice_stack] Could not start service '$ServiceName' (run as Admin if needed): $($_.Exception.Message)"
            }
        } else {
            Write-Host "[voice_stack] SkyEye service '$ServiceName' ($Label) already running."
        }
        return $null
    }
    $exe = Join-Path $Dir "skyeye.exe"
    if (-not (Test-Path $exe)) {
        Write-Warning "[voice_stack] skyeye.exe not found in $Dir"
        return $null
    }
    $already = Get-CimInstance Win32_Process -Filter "Name='skyeye.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath -eq $exe }
    if ($already) {
        Write-Host "[voice_stack] SkyEye ($Label) already running."
        return $null
    }
    Write-Host "[voice_stack] Starting SkyEye ($Label) from $Dir..."
    return Start-Process -FilePath $exe -ArgumentList "--config-file", "config.yaml", "--whisper-model", "whisper.bin" -WorkingDirectory $Dir -NoNewWindow -PassThru
}

try {
    if (-not $SkipSkyEye) {
        if ($Both -or $Side -eq "BLUE") {
            $p = Ensure-SkyEye -ServiceName "skyeye" -Dir $SkyEyeBlueDir -Label "BLUE / Focus"
            if ($p) { $skyEyeProcs += $p }
        }
        if ($Both -or $Side -eq "RED") {
            $p = Ensure-SkyEye -ServiceName "skyeye-red" -Dir $SkyEyeRedDir -Label "RED / Wizard"
            if ($p) { $skyEyeProcs += $p }
        }
    }
    # Check if whisper-server is already listening on $WhisperPort
    $alreadyUp = $false
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $tcp.Connect("127.0.0.1", $WhisperPort)
        $tcp.Close()
        $alreadyUp = $true
    } catch {
        $alreadyUp = $false
    }

    if ($alreadyUp) {
        Write-Host "[voice_stack] Reusing existing whisper-server on 127.0.0.1:$WhisperPort"
    } else {
        Write-Host "[voice_stack] Starting whisper-server.exe ($WhisperModel) on 127.0.0.1:$WhisperPort..."
        $whisperArgs = @(
            "-m", "`"$WhisperModel`"",
            "--host", "127.0.0.1",
            "--port", "$WhisperPort",
            "-t", "$WhisperThreads",
            "-l", "en",
            "-nt",
            "-sns"
        )
        $whisperProc = Start-Process -FilePath $WhisperServerExe -ArgumentList $whisperArgs -NoNewWindow -PassThru
        # Wait until port is ready (up to 30s)
        $ready = $false
        for ($i = 0; $i -lt 60; $i++) {
            Start-Sleep -Milliseconds 500
            if ($whisperProc.HasExited) {
                throw "whisper-server.exe exited early with code $($whisperProc.ExitCode)"
            }
            try {
                $tcp = New-Object System.Net.Sockets.TcpClient
                $tcp.Connect("127.0.0.1", $WhisperPort)
                $tcp.Close()
                $ready = $true
                break
            } catch {}
        }
        if (-not $ready) {
            throw "Timed out waiting for whisper-server.exe on port $WhisperPort"
        }
        Write-Host "[voice_stack] whisper-server.exe ready at $WhisperUrl"
    }

    $sides = if ($Both) { @("BLUE", "RED") } else { @($Side) }
    foreach ($s in $sides) {
        $pyArgs = @(
            "`"$BridgePy`"",
            "--srs",
            "--side", $s,
            "--role", "GROUND",
            "--srs-host", $SrsHost,
            "--srs-port", "$SrsPort",
            "--freq", "$Freq",
            "--mod", $Mod,
            "--whisper-url", $WhisperUrl
        )
        if ($NoCallsignFilter) { $pyArgs += "--no-callsign-filter" }
        if ($DebugMode) { $pyArgs += "--debug" }

        if ($sides.Count -eq 1) {
            Write-Host "[voice_stack] Running voice_bridge.py ($s $Freq $Mod) in foreground. Press Ctrl+C to stop."
            & python @pyArgs
        } else {
            Write-Host "[voice_stack] Launching voice_bridge.py ($s $Freq $Mod)..."
            $p = Start-Process -FilePath "python" -ArgumentList $pyArgs -NoNewWindow -PassThru
            $bridgeProcs += $p
        }
    }

    if ($bridgeProcs.Count -gt 0) {
        Write-Host "[voice_stack] Both BLUE and RED bridges running. Press Ctrl+C to stop."
        Wait-Process -Id ($bridgeProcs | ForEach-Object { $_.Id })
    }
} finally {
    foreach ($p in $bridgeProcs) {
        if ($p -and -not $p.HasExited) {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        }
    }
    foreach ($p in $skyEyeProcs) {
        if ($p -and -not $p.HasExited) {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        }
    }
    if ($whisperProc -and -not $whisperProc.HasExited) {
        Write-Host "[voice_stack] Stopping whisper-server.exe..."
        Stop-Process -Id $whisperProc.Id -Force -ErrorAction SilentlyContinue
    }
}
