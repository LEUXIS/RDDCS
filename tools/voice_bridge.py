#!/usr/bin/env python3
"""
RealismoDinamico 1.0 — Voice & Tactical Commander Bridge (Zero-dependency stdlib)
Connects SRS 2.x audio capture + Whisper (ggml-small.en.bin via whisper-server or whisper-cli)
+ local Gemma 4 E4B (OpenAI-compat /inference/v1) to RD_Campaign.lua
(RealismoDinamico_Commands.d/ one-shot inbox files consumed by RD.ProcessWebCommands) and HoundTTS (radio_say).

Modes:
  1. One-shot text test:
       python tools/voice_bridge.py --side BLUE --text "Axeman, give me a front status"
  2. One-shot WAV (transcribes via whisper-server or whisper-cli + ggml-small.en.bin):
       python tools/voice_bridge.py --side BLUE --wav transmission.wav
  3. Watch folder for SRS PTT .wav clips:
       python tools/voice_bridge.py --side BLUE --watch-dir C:\\temp\\srs_rx
  4. HTTP bridge (POST /ask {"text": "...", "side": "BLUE"}):
       python tools/voice_bridge.py --http-port 8090
  5. Direct live SRS capture + Whisper + Gemma + HoundTTS loop:
       python tools/voice_bridge.py --srs --side BLUE --freq 124.0 --mod AM --whisper-url http://127.0.0.1:8178/inference
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Optional


def detect_saved_games() -> Path:
    env_dir = os.environ.get("DCS_SAVED_GAMES")
    if env_dir:
        return Path(env_dir)
    repo_root = Path(__file__).resolve().parent.parent
    if repo_root.parent.name.lower() == "missions":
        return repo_root.parent.parent
    for candidate in ("DCS.dcs_serverrelease", "DCS.server", "DCS"):
        p = Path.home() / "Saved Games" / candidate
        if (p / "Missions" / "Saves").exists():
            return p
    return Path.home() / "Saved Games" / "DCS"


def detect_whisper_bin() -> str:
    env_bin = os.environ.get("WHISPER_CLI_BIN")
    if env_bin and Path(env_bin).exists():
        return env_bin
    candidates = [
        Path.home() / "Desktop" / "whisper-cpp" / "Release" / "whisper-cli.exe",
        Path.home() / "Desktop" / "whisper-cpp" / "whisper-cli.exe",
        Path(r"C:\whisper.cpp\whisper-cli.exe"),
    ]
    for p in candidates:
        if p.exists():
            return str(p)
    return "whisper-cli.exe"


def detect_whisper_model() -> str:
    env_model = os.environ.get("WHISPER_MODEL_PATH")
    if env_model and Path(env_model).exists():
        return env_model
    candidates = [
        Path.home() / "Desktop" / "skyeye-windows-amd64-vulkan" / "ggml-small.en.bin",
        Path.home() / "Desktop" / "whisper-cpp" / "models" / "ggml-small.en.bin",
        Path("ggml-small.en.bin"),
    ]
    for p in candidates:
        if p.exists():
            return str(p)
    return "ggml-small.en.bin"


def detect_srs_eam_password(side: str) -> str:
    key = "EXTERNAL_AWACS_MODE_BLUE_PASSWORD" if side.upper() == "BLUE" else "EXTERNAL_AWACS_MODE_RED_PASSWORD"
    desktop = Path.home() / "Desktop"
    if desktop.exists():
        for srs_dir in sorted(desktop.glob("DCS-SimpleRadioStandalone*"), reverse=True):
            cfg = srs_dir / "Server" / "server.cfg"
            if cfg.exists():
                try:
                    for ln in cfg.read_text(encoding="utf-8", errors="replace").splitlines():
                        if ln.strip().startswith(key + "="):
                            return ln.split("=", 1)[1].strip()
                except OSError:
                    pass
    return ""


SAVED_GAMES = detect_saved_games()
DEFAULT_SAVE_PATH = SAVED_GAMES / "Missions" / "Saves" / "RealismoDinamico_RealismoDinamico1_0.json"
DEFAULT_CMD_PATH = SAVED_GAMES / "Missions" / "Saves" / "RealismoDinamico_Commands.json"
_LAST_CMD_ID = 0

DEFAULT_LLM_URL = "http://127.0.0.1:10100/inference/v1/chat/completions"
DEFAULT_LLM_MODEL = "gemma-e4b"

DEFAULT_WHISPER_PROMPT = (
    "Axeman, Uzi, Overlord, Magic, Ground Control, Logistics, "
    "Cherkessk, Mozdok, Beslan, Nalchik, Maykop, Sochi, Gudauta, Krasnodar, "
    "Mineralnye Vody, Kursavka, Zelenchukskaya, Suvorovskaya, Varcha, "
    "Sukhumi, Senaki, Vaziani, CAP, SAM, supply, convoy, status, repair, export, normal."
)

CALLSIGN_ALIASES = {
    "BLUE": [
        "axeman", "axe man", "ax man", "x-man", "ex-man", "ex man", "acts man",
        "ground control", "ground", "logistics", "command", "commander",
    ],
    "RED": [
        "uzi", "uzzie", "oozy", "ozzy", "ground control", "ground", "logistics",
        "command", "commander",
    ],
}

HALLUCINATION_EXACT = {
    "", ".", "...", "you", "thank you", "thank you.", "thanks.", "thanks for watching.",
    "bye.", "bye", "okay.", "ok.", "uh", "um", "hmm",
}

TOOLS_SPEC = [
    {
        "type": "function",
        "function": {
            "name": "transfer_supply",
            "description": "Dispatch a supply transfer from one friendly base to another friendly base.",
            "parameters": {
                "type": "object",
                "properties": {
                    "from_zone": {"type": "string", "description": "Exact source zone name from CAMPAIGN_SNAPSHOT"},
                    "to_zone": {"type": "string", "description": "Exact destination zone name from CAMPAIGN_SNAPSHOT"},
                    "amount": {"type": "integer", "description": "Supply amount (e.g. 3500)"},
                },
                "required": ["from_zone", "to_zone", "amount"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "set_base_mode",
            "description": "Change a friendly zone economy mode (Normal, Supply, Export).",
            "parameters": {
                "type": "object",
                "properties": {
                    "zone": {"type": "string", "description": "Exact zone name from CAMPAIGN_SNAPSHOT"},
                    "mode": {"type": "string", "enum": ["Normal", "Supply", "Export"]},
                },
                "required": ["zone", "mode"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "repair_sam",
            "description": "Queue SAM repair at a damaged friendly zone.",
            "parameters": {
                "type": "object",
                "properties": {"zone": {"type": "string", "description": "Exact zone name from CAMPAIGN_SNAPSHOT"}},
                "required": ["zone"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "launch_cap",
            "description": "Create a priority CAP mission over a friendly zone.",
            "parameters": {
                "type": "object",
                "properties": {"zone": {"type": "string", "description": "Exact zone name from CAMPAIGN_SNAPSHOT"}},
                "required": ["zone"],
            },
        },
    },
]


def load_campaign_snapshot(save_path: Path, side: str) -> str:
    if not save_path.exists():
        return json.dumps({"error": f"Save file not found: {save_path}"})
    try:
        data = json.loads(save_path.read_text(encoding="utf-8", errors="replace"))
    except Exception as exc:
        return json.dumps({"error": f"Failed to read save: {exc}"})

    side_id = 2 if side.upper() == "BLUE" else 1
    side_key = "blue" if side_id == 2 else "red"
    zones = data.get("zones") or {}

    friendly = []
    under_attack = []
    low_supply = []
    damaged_sams = []
    for name, z in zones.items():
        if z.get("owner") != side_id:
            continue
        entry = {
            "name": name,
            "kind": z.get("kind"),
            "supply": z.get("supply", 0),
            "hop": z.get("hop"),
            "mode": z.get("mode", "Normal"),
            "sam": z.get("samLevel", 0),
        }
        friendly.append(entry)
        if z.get("state") in ("THREATENED", "UNDER_ATTACK") or z.get("attackerName"):
            under_attack.append(name)
        if z.get("lowSupply"):
            low_supply.append(name)
        if z.get("samDamaged"):
            damaged_sams.append(name)

    friendly.sort(key=lambda x: (x.get("hop") if x.get("hop") is not None else 99, -x.get("supply", 0)))

    raas_raw = data.get("raasBattles") or []
    raas_iter = raas_raw.values() if isinstance(raas_raw, dict) else raas_raw
    raas_summary = []
    for b in raas_iter:
        if not isinstance(b, dict):
            continue
        tix = b.get("tickets") or {}
        raas_summary.append({
            "target": b.get("target"),
            "attacker": b.get("attacker"),
            "attackerSide": b.get("attackerSide"),
            "blueTickets": tix.get("blue"),
            "redTickets": tix.get("red"),
        })

    missions_raw = data.get("missions") or []
    missions_iter = missions_raw.values() if isinstance(missions_raw, dict) else missions_raw
    missions = []
    for m in missions_iter:
        if not isinstance(m, dict):
            continue
        if m.get("side") == side_id and m.get("state") in ("OPEN", "ACCEPTED", "AI_ACTIVE"):
            missions.append({
                "id": m.get("id"),
                "type": m.get("type"),
                "zone": m.get("zone"),
                "state": m.get("state"),
            })

    snapshot = {
        "coalition": side.upper(),
        "exportPool": (data.get("exportPool") or {}).get(side_key, 0),
        "friendlyZoneCount": len(friendly),
        "underAttack": under_attack[:8],
        "lowSupplyZones": low_supply[:8],
        "damagedSams": damaged_sams[:8],
        "frontlineZones": friendly[:12],
        "raasBattles": raas_summary[:6],
        "activeMissions": missions[:10],
    }
    return json.dumps(snapshot, ensure_ascii=False)


def inbox_dir_for(cmd_path: Path) -> Path:
    """Inbox folder consumed by RD_Campaign.lua (RD.GetCommandsInboxDir)."""
    return cmd_path.parent / (cmd_path.stem + ".d")


def append_commands(cmd_path: Path, new_cmds: list) -> None:
    """Queue commands as immutable one-shot files in the inbox directory.

    The old read-modify-write of a single JSON file raced with DCS clearing it
    ({"commands":[]}) and could drop commands written by another process (-Both).
    One unique file per batch with atomic os.replace is race-free.
    """
    if not new_cmds:
        return
    inbox = inbox_dir_for(cmd_path)
    inbox.mkdir(parents=True, exist_ok=True)

    # Microseconds keep ids exact in Lua doubles (< 2^53) for up to ~285 years.
    base_id = time.time_ns() // 1000
    global _LAST_CMD_ID
    next_id = max(base_id, _LAST_CMD_ID + 1)
    for idx, c in enumerate(new_cmds):
        c["id"] = next_id + idx
    _LAST_CMD_ID = next_id + len(new_cmds) - 1

    payload = json.dumps({"commands": new_cmds}, ensure_ascii=False)
    fd, tmp_name = tempfile.mkstemp(prefix="rd_cmd_", suffix=".tmp", dir=str(inbox))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(payload)
        final_name = f"cmd_{next_id:016d}_{os.getpid()}.json"
        os.replace(tmp_name, inbox / final_name)
    finally:
        if os.path.exists(tmp_name):
            try:
                os.remove(tmp_name)
            except OSError:
                pass


def clean_transcript(raw_text: str) -> str:
    # Remove whisper bracketed non-speech annotations like [BLANK_AUDIO], (static), [MUSIC]
    cleaned = re.sub(r"\[[^\]]*\]|\([^)]*\)", " ", raw_text or "")
    cleaned = " ".join(cleaned.split()).strip()
    if cleaned.lower() in HALLUCINATION_EXACT:
        return ""
    if len(cleaned) < 3:
        return ""
    return cleaned


def matches_callsign(text: str, side: str, custom_callsigns: Optional[list[str]] = None) -> bool:
    low = text.lower()
    aliases = custom_callsigns if custom_callsigns else CALLSIGN_ALIASES.get(side.upper(), [])
    for alias in aliases:
        a = alias.strip().lower()
        if not a:
            continue
        if re.search(r"\b" + re.escape(a) + r"\b", low):
            return True
    return False


def transcribe_wav_http(whisper_url: str, wav_path: Path, prompt: str = DEFAULT_WHISPER_PROMPT) -> str:
    boundary = f"----RDVoiceBridge{uuid.uuid4().hex}"
    wav_bytes = wav_path.read_bytes()
    parts = []

    def add_field(name: str, value: str) -> None:
        parts.append(
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="{name}"\r\n\r\n'
            f"{value}\r\n".encode("utf-8")
        )

    parts.append(
        f"--{boundary}\r\n"
        f'Content-Disposition: form-data; name="file"; filename="{wav_path.name}"\r\n'
        f"Content-Type: audio/wav\r\n\r\n".encode("utf-8")
        + wav_bytes
        + b"\r\n"
    )
    add_field("response_format", "json")
    add_field("temperature", "0.0")
    if prompt:
        add_field("prompt", prompt)
    parts.append(f"--{boundary}--\r\n".encode("utf-8"))
    body = b"".join(parts)

    req = urllib.request.Request(
        whisper_url,
        data=body,
        headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        raw = resp.read().decode("utf-8", errors="replace")
    try:
        parsed = json.loads(raw)
        return clean_transcript(parsed.get("text", ""))
    except json.JSONDecodeError:
        return clean_transcript(raw)


def transcribe_wav_cli(
    whisper_bin: str,
    model_path: str,
    wav_path: Path,
    threads: int = 6,
    prompt: str = DEFAULT_WHISPER_PROMPT,
) -> str:
    cmd = [
        whisper_bin,
        "-m", model_path,
        "-f", str(wav_path),
        "-t", str(threads),
        "-l", "en",
        "-nt",
        "-np",
    ]
    if prompt:
        cmd.extend(["--prompt", prompt])
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=45)
    if res.returncode != 0:
        raise RuntimeError(f"whisper.cpp failed ({res.returncode}): {res.stderr.strip()}")
    lines = [ln.strip() for ln in res.stdout.splitlines() if ln.strip()]
    return clean_transcript(" ".join(lines))


def transcribe_wav(
    wav_path: Path,
    whisper_url: Optional[str] = None,
    whisper_bin: Optional[str] = None,
    model_path: Optional[str] = None,
    threads: int = 6,
    prompt: str = DEFAULT_WHISPER_PROMPT,
) -> str:
    if whisper_url:
        return transcribe_wav_http(whisper_url, wav_path, prompt=prompt)
    return transcribe_wav_cli(
        whisper_bin or detect_whisper_bin(),
        model_path or detect_whisper_model(),
        wav_path,
        threads=threads,
        prompt=prompt,
    )


def sanitize_radio_text(text: str) -> str:
    cleaned = text.replace("*", "").replace("#", "").replace("`", "")
    cleaned = re.sub(r"\bCITY-", "", cleaned)
    cleaned = re.sub(r"\bFOB-", "FOB ", cleaned)
    cleaned = " ".join(cleaned.split())
    return cleaned.strip()


def clean_zone_spoken(name: Optional[str]) -> str:
    if not name:
        return "target zone"
    return re.sub(r"^(CITY|FOB)-", "", str(name)).replace("-", " ")


def format_action_readback(callsign: str, actions: list[dict]) -> str:
    phrases = []
    for a in actions:
        act = a.get("action")
        if act == "launch_cap":
            phrases.append(f"launching CAP over {clean_zone_spoken(a.get('zone'))}")
        elif act == "repair_sam":
            phrases.append(f"queueing SAM repair at {clean_zone_spoken(a.get('zone'))}")
        elif act == "set_mode":
            phrases.append(f"setting {clean_zone_spoken(a.get('zone'))} to {a.get('mode', 'Normal')} mode")
        elif act == "transfer_supply":
            phrases.append(
                f"dispatching {a.get('amount', 3500)} supply from "
                f"{clean_zone_spoken(a.get('from'))} to {clean_zone_spoken(a.get('to'))}"
            )
    if not phrases:
        return f"{callsign}, copy, executing command."
    return f"{callsign}, copy, " + ", and ".join(phrases) + "."


def call_gemma(
    llm_url: str,
    model: str,
    side: str,
    pilot_text: str,
    snapshot_json: str,
    use_tools: bool = True,
    reasoning_effort: str = "none",
) -> tuple[str, list]:
    callsign = "Axeman" if side.upper() == "BLUE" else "Uzi"
    system_prompt = (
        f"You are {callsign}, Ground & Logistics Control for {side.upper()} coalition in DCS World. "
        "When the pilot requests or orders an action (supply transfer, base mode change, SAM repair, or CAP launch), "
        "you MUST call the corresponding tool function using exact zone names from CAMPAIGN_SNAPSHOT — do not only acknowledge in text. "
        "For status questions or readbacks, reply in concise military radio brevity (1-2 short sentences, plain text, no markdown) using only facts in CAMPAIGN_SNAPSHOT."
    )
    body = {
        "model": model,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": f"CAMPAIGN_SNAPSHOT:\n{snapshot_json}\n\nPILOT_RADIO:\n{pilot_text}"},
        ],
        "temperature": 0.15,
        "max_tokens": 256 if reasoning_effort == "none" else 512,
    }
    if reasoning_effort:
        body["reasoning_effort"] = reasoning_effort
    if use_tools:
        body["tools"] = TOOLS_SPEC
        body["tool_choice"] = "auto"

    req = urllib.request.Request(
        llm_url,
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            data = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as err:
        err_body = err.read().decode("utf-8", errors="replace")
        if err.code in (400, 404, 422):
            if reasoning_effort and "reasoning" in err_body.lower():
                return call_gemma(llm_url, model, side, pilot_text, snapshot_json, use_tools=use_tools, reasoning_effort="")
            if use_tools:
                return call_gemma(llm_url, model, side, pilot_text, snapshot_json, use_tools=False, reasoning_effort=reasoning_effort)
        raise RuntimeError(f"LLM HTTP {err.code}: {err_body}") from err

    choice = (data.get("choices") or [{}])[0]
    msg = choice.get("message") or {}
    reply_text = sanitize_radio_text(msg.get("content") or "")
    actions = []

    for tc in msg.get("tool_calls") or []:
        fn = tc.get("function") or {}
        name = fn.get("name")
        try:
            args = json.loads(fn.get("arguments") or "{}")
        except Exception:
            args = {}
        if name == "transfer_supply":
            try:
                amount = int(float(args.get("amount", 3500)))
            except (TypeError, ValueError):
                amount = 3500
            actions.append({
                "action": "transfer_supply",
                "from": args.get("from_zone"),
                "to": args.get("to_zone"),
                "amount": amount,
            })
        elif name == "set_base_mode":
            actions.append({"action": "set_mode", "zone": args.get("zone"), "mode": args.get("mode")})
        elif name == "repair_sam":
            actions.append({"action": "repair_sam", "zone": args.get("zone")})
        elif name == "launch_cap":
            actions.append({"action": "launch_cap", "zone": args.get("zone")})

    if not reply_text and actions:
        reply_text = format_action_readback(callsign, actions)
    return reply_text, actions


def process_transmission(
    pilot_text: str,
    side: str,
    save_path: Path,
    cmd_path: Path,
    llm_url: str,
    model: str,
    role: str = "GROUND",
    dry_run: bool = False,
    reasoning_effort: str = "none",
) -> dict:
    snapshot = load_campaign_snapshot(save_path, side)
    reply_text, actions = call_gemma(
        llm_url,
        model,
        side,
        pilot_text,
        snapshot,
        reasoning_effort=reasoning_effort,
    )
    out_cmds = list(actions)
    if reply_text:
        out_cmds.append({
            "action": "radio_say",
            "side": side.upper(),
            "role": role,
            "text": reply_text,
        })
    if not dry_run and out_cmds:
        append_commands(cmd_path, out_cmds)
    return {"pilot": pilot_text, "reply": reply_text, "commands": out_cmds, "dry_run": dry_run}


def main() -> int:
    parser = argparse.ArgumentParser(description="RealismoDinamico Voice Bridge (SRS + Whisper + Gemma 4 E4B + HoundTTS)")
    parser.add_argument("--side", default="BLUE", choices=["BLUE", "RED"], help="Coalition side")
    parser.add_argument("--role", default="GROUND", choices=["GROUND", "AWACS"], help="RD.Radio channel role")
    parser.add_argument("--save-path", type=Path, default=DEFAULT_SAVE_PATH)
    parser.add_argument("--cmd-path", type=Path, default=DEFAULT_CMD_PATH)
    parser.add_argument("--llm-url", default=DEFAULT_LLM_URL)
    parser.add_argument("--model", default=DEFAULT_LLM_MODEL)
    parser.add_argument("--reasoning-effort", default="none", help="Gemma reasoning effort ('none' or 'high')")

    # Whisper options
    parser.add_argument("--whisper-url", default=None, help="whisper-server.exe URL (e.g. http://127.0.0.1:8178/inference)")
    parser.add_argument("--whisper-bin", default=detect_whisper_bin(), help="Path to whisper-cli.exe")
    parser.add_argument("--whisper-model", default=detect_whisper_model(), help="Path to ggml-small.en.bin")
    parser.add_argument("--whisper-threads", type=int, default=6, help="CPU threads for whisper-cli")

    # Modes
    parser.add_argument("--text", help="One-shot pilot text prompt")
    parser.add_argument("--wav", type=Path, help="One-shot WAV file to transcribe and process")
    parser.add_argument("--watch-dir", type=Path, help="Watch folder for incoming .wav PTT clips")
    parser.add_argument("--http-port", type=int, help="Run HTTP bridge on port (POST /ask)")
    parser.add_argument("--srs", action="store_true", help="Connect directly to SRS 2.x server and listen on target freq")

    # SRS options
    parser.add_argument("--srs-host", default="127.0.0.1", help="SRS server host")
    parser.add_argument("--srs-port", type=int, default=5002, help="SRS server port")
    parser.add_argument("--freq", type=float, default=124.0, help="SRS frequency in MHz (default 124.0)")
    parser.add_argument("--mod", default="AM", help="SRS modulation (AM/FM)")
    parser.add_argument("--eam-password", default=None, help="SRS EAM password (auto-detected from server.cfg if omitted)")
    parser.add_argument("--opus-dll", default=None, help="Path to SRS opus.dll")
    parser.add_argument("--rx-dir", type=Path, default=Path(tempfile.gettempdir()) / "rd_srs_rx", help="Temp dir for captured SRS WAV clips")
    parser.add_argument("--keep-wavs", action="store_true", help="Keep captured SRS WAV clips after transcription")
    parser.add_argument("--no-callsign-filter", action="store_true", help="Respond to all speech on channel without requiring callsign")
    parser.add_argument("--callsigns", default=None, help="Comma-separated callsign trigger aliases")
    parser.add_argument("--debug", action="store_true", help="Verbose debug logging")
    parser.add_argument("--dry-run", action="store_true", help="Do not write RealismoDinamico_Commands.json")
    args = parser.parse_args()

    custom_callsigns = [c.strip() for c in args.callsigns.split(",") if c.strip()] if args.callsigns else None

    if args.text:
        res = process_transmission(
            args.text, args.side, args.save_path, args.cmd_path,
            args.llm_url, args.model, args.role, args.dry_run, args.reasoning_effort
        )
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0

    if args.wav:
        t0 = time.monotonic()
        text = transcribe_wav(
            args.wav,
            whisper_url=args.whisper_url,
            whisper_bin=args.whisper_bin,
            model_path=args.whisper_model,
            threads=args.whisper_threads,
        )
        stt_ms = int((time.monotonic() - t0) * 1000)
        if not text:
            print(json.dumps({"wav": str(args.wav), "stt_ms": stt_ms, "pilot": "", "skipped": "no_speech"}, indent=2))
            return 0
        res = process_transmission(
            text, args.side, args.save_path, args.cmd_path,
            args.llm_url, args.model, args.role, args.dry_run, args.reasoning_effort
        )
        res["stt_ms"] = stt_ms
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0

    if args.srs:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from srs_capture import SRSAudioCapture

        eam_pw = args.eam_password if args.eam_password is not None else detect_srs_eam_password(args.side)
        require_callsign = not args.no_callsign_filter

        def handle_clip(wav_path: Path, meta: dict) -> None:
            t0 = time.monotonic()
            try:
                text = transcribe_wav(
                    wav_path,
                    whisper_url=args.whisper_url,
                    whisper_bin=args.whisper_bin,
                    model_path=args.whisper_model,
                    threads=args.whisper_threads,
                )
                stt_ms = int((time.monotonic() - t0) * 1000)
                if not text:
                    print(f"[voice_bridge] ({stt_ms}ms) {meta['sender']}: <no speech>", flush=True)
                    return

                print(f"[voice_bridge] ({stt_ms}ms) {meta['sender']}: {text!r}", flush=True)
                if require_callsign and not matches_callsign(text, args.side, custom_callsigns):
                    print(f"[voice_bridge] Ignored (no {args.side} callsign trigger)", flush=True)
                    return

                t1 = time.monotonic()
                res = process_transmission(
                    text, args.side, args.save_path, args.cmd_path,
                    args.llm_url, args.model, args.role, args.dry_run, args.reasoning_effort
                )
                llm_ms = int((time.monotonic() - t1) * 1000)
                act_names = [c.get("action") for c in res["commands"] if c.get("action") != "radio_say"]
                print(
                    f"[voice_bridge] ({llm_ms}ms) TX [{args.side} {args.role}]: "
                    f"{res['reply']!r} actions={act_names}",
                    flush=True,
                )
            except Exception as exc:
                print(f"[voice_bridge] Pipeline error on {wav_path.name}: {exc}", file=sys.stderr, flush=True)
            finally:
                if not args.keep_wavs:
                    try:
                        wav_path.unlink(missing_ok=True)
                    except OSError:
                        pass

        stt_desc = args.whisper_url or f"{args.whisper_bin} ({args.whisper_model})"
        print(
            f"[voice_bridge] Live SRS mode: {args.side} {args.freq:.3f} {args.mod} | "
            f"STT={stt_desc} | LLM={args.llm_url} | callsign_filter={require_callsign}",
            flush=True,
        )
        cap = SRSAudioCapture(
            host=args.srs_host,
            port=args.srs_port,
            side=args.side,
            freq_mhz=args.freq,
            modulation=args.mod,
            eam_password=eam_pw,
            opus_dll=args.opus_dll,
            out_dir=args.rx_dir,
            on_transmission=handle_clip,
            debug=args.debug,
        )
        try:
            cap.run_forever()
        except KeyboardInterrupt:
            return 0
        return 0

    if args.watch_dir:
        args.watch_dir.mkdir(parents=True, exist_ok=True)
        seen = set()
        require_callsign = not args.no_callsign_filter
        print(
            f"[voice_bridge] Watching {args.watch_dir} ({args.side} / {args.role}) -> {args.llm_url} "
            f"(callsign_filter={require_callsign})",
            flush=True,
        )
        while True:
            for wav in sorted(args.watch_dir.glob("*.wav")):
                if wav.name in seen:
                    continue
                seen.add(wav.name)
                try:
                    text = transcribe_wav(
                        wav,
                        whisper_url=args.whisper_url,
                        whisper_bin=args.whisper_bin,
                        model_path=args.whisper_model,
                        threads=args.whisper_threads,
                    )
                    if not text:
                        continue
                    if require_callsign and not matches_callsign(text, args.side, custom_callsigns):
                        print(f"[voice_bridge] {text!r} -> ignored (no callsign)", flush=True)
                        continue
                    res = process_transmission(
                        text, args.side, args.save_path, args.cmd_path,
                        args.llm_url, args.model, args.role, args.dry_run, args.reasoning_effort
                    )
                    print(f"[voice_bridge] {text!r} -> {res['reply']!r}", flush=True)
                except Exception as exc:
                    print(f"[voice_bridge] Error on {wav.name}: {exc}", file=sys.stderr, flush=True)
            time.sleep(0.5)

    if args.http_port:
        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                if self.path != "/ask":
                    self.send_error(HTTPStatus.NOT_FOUND)
                    return
                length = int(self.headers.get("Content-Length", "0"))
                body = json.loads(self.rfile.read(length).decode("utf-8"))
                side = body.get("side", args.side)
                role = body.get("role", args.role)
                res = process_transmission(
                    body["text"], side, args.save_path, args.cmd_path,
                    args.llm_url, args.model, role, args.dry_run, args.reasoning_effort
                )
                out = json.dumps(res, ensure_ascii=False).encode("utf-8")
                self.send_response(HTTPStatus.OK)
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(out)))
                self.end_headers()
                self.wfile.write(out)

            def log_message(self, fmt, *a):
                pass

        print(f"[voice_bridge] HTTP POST http://127.0.0.1:{args.http_port}/ask -> {args.llm_url}", flush=True)
        ThreadingHTTPServer(("127.0.0.1", args.http_port), Handler).serve_forever()
        return 0

    parser.print_help()
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
