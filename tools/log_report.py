#!/usr/bin/env python3
"""Parse DCS World dcs.log files and generate a RealismoDinamico Gate Summary.

Zero-dependency Python 3 CLI tool.

Usage:
    python tools/log_report.py <path-to-dcs.log> [--json]
    python tools/log_report.py - [--json]
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Dict, List, TextIO, Tuple


# Matches DCS timestamp prefix e.g. "2026-12-06 15:41:18.123 INFO    SCRIPTING (Main): ..."
DCS_LINE_RE = re.compile(
    r"^(?P<ts>\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}(?:\.\d+)?)\s+"
    r"(?P<level>[A-Z]+)\s+"
    r"(?P<module>[^:]+):\s*(?P<msg>.*)$"
)

TAG_RE = re.compile(r"\[(RD|CAMPAIGN|MISSIONS)\]")
KV_RE = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)=(\"[^\"]*\"|\S+)")

# Mission lifecycle detection patterns
MISSION_EVENT_PATTERNS: List[Tuple[str, re.Pattern[str]]] = [
    ("dispatch", re.compile(r"\b(?:event=DISPATCH|dispatched|dispatching|AI\s+dispatch)\b", re.IGNORECASE)),
    ("completion", re.compile(r"\b(?:event=COMPLET(?:E|ED|ION)|completed|mission\s+complete|OnAfterSuccess)\b", re.IGNORECASE)),
    ("failure", re.compile(r"\b(?:event=FAIL(?:ED|URE)?|failed|mission\s+fail|OnAfterFailure)\b", re.IGNORECASE)),
    ("cancellation", re.compile(r"\b(?:event=CANCEL(?:LED|ED|LATION)?|cancel(?:led|ed)|aborted|invalidated|reopened)\b", re.IGNORECASE)),
]

AI_ACTIVE_RE = re.compile(r"\bAI_ACTIVE\b", re.IGNORECASE)
SEAD_ARM_RE = re.compile(
    r"\b(?:SEAD|ARM|HARM|KH-?58|KH-?31P|AGM-?88|anti-?radiation|emitter|radar\s+emission)\b",
    re.IGNORECASE,
)
AIRBASE_ALERT_RE = re.compile(
    r"\b(?:AIRBASE_ALERT|taxi[\w-]*blocked|parked[\w-]*blocked|taxiway\s+blocked|congestion\s+alert|stuck\s+aircraft)\b",
    re.IGNORECASE,
)
ECONOMY_TICK_RE = re.compile(r"\b(?:ECONOMY_TICK|EconomyTick|event=TICK|economy\s+tick)\b", re.IGNORECASE)
BUILD_QUEUE_RE = re.compile(r"\b(?:BUILD_QUEUE|build\s+queue|queued\s+build|build\s+complete|build\s+start)\b", re.IGNORECASE)
SUPPLY_MISSION_RE = re.compile(r"\b(?:SUPPLY_MISSION|supply\s+mission|RESUPPLY|physical\s+supply|supply\s+delivery)\b", re.IGNORECASE)
LOW_SUPPLY_RE = re.compile(r"\b(?:LOW_SUPPLY|low[\s_-]supply)\b", re.IGNORECASE)

LUA_ERROR_RE = re.compile(
    r"(?:Mission script error|stack traceback:|attempt to |bad argument #|LUA ERROR|SCRIPTING\b.*\bERROR\b|error in error handling)",
    re.IGNORECASE,
)
LUA_WARNING_RE = re.compile(
    r"(?:\bWARNING\b|\bWARN\b)",
    re.IGNORECASE,
)


def parse_kv(text: str) -> Dict[str, str]:
    """Extract key=value pairs from structured log messages."""
    result: Dict[str, str] = {}
    for key, val in KV_RE.findall(text):
        if len(val) >= 2 and val[0] == '"' and val[-1] == '"':
            val = val[1:-1]
        result[key] = val
    return result


def parse_log_stream(stream: TextIO, source_name: str) -> Dict[str, Any]:
    total_lines = 0
    matched_rd_lines = 0
    tag_counts: Counter[str] = Counter()

    mission_events: Dict[str, int] = {
        "dispatch": 0,
        "completion": 0,
        "failure": 0,
        "cancellation": 0,
    }
    mission_by_type: Dict[str, Counter[str]] = defaultdict(Counter)
    mission_by_reason: Dict[str, Counter[str]] = defaultdict(Counter)
    mission_details: List[Dict[str, Any]] = []

    ai_active_ticks = 0
    sead_arm_events: List[Dict[str, Any]] = []
    airbase_alerts: List[Dict[str, Any]] = []

    economy_counts: Dict[str, int] = {
        "ticks": 0,
        "build_queue": 0,
        "supply_missions": 0,
        "low_supply": 0,
    }
    economy_events: List[Dict[str, Any]] = []

    lua_errors: List[Dict[str, Any]] = []
    lua_warnings: List[Dict[str, Any]] = []

    for lineno, raw_line in enumerate(stream, start=1):
        total_lines += 1
        line = raw_line.rstrip("\r\n")

        m_dcs = DCS_LINE_RE.match(line)
        ts = m_dcs.group("ts") if m_dcs else ""
        level = m_dcs.group("level") if m_dcs else ""
        module = m_dcs.group("module").strip() if m_dcs else ""
        msg = m_dcs.group("msg") if m_dcs else line

        is_scripting = "SCRIPTING" in module.upper() or "SCRIPTING:" in line.upper()
        tags = TAG_RE.findall(line)
        is_rd_line = bool(tags)

        if is_rd_line:
            matched_rd_lines += 1
            for t in set(tags):
                tag_counts[t] += 1

        # Lua errors & warnings (captured across whole log for SCRIPTING/ERROR/RD lines)
        is_error_level = level == "ERROR"
        if is_error_level or (is_scripting and LUA_ERROR_RE.search(line)) or (
            not m_dcs and LUA_ERROR_RE.search(line)
        ):
            lua_errors.append(
                {
                    "line": lineno,
                    "timestamp": ts,
                    "module": module,
                    "message": msg.strip(),
                }
            )
        elif (level == "WARNING" and (is_scripting or is_rd_line)) or (
            is_rd_line and LUA_WARNING_RE.search(msg)
        ):
            lua_warnings.append(
                {
                    "line": lineno,
                    "timestamp": ts,
                    "module": module,
                    "message": msg.strip(),
                }
            )

        if not is_rd_line:
            continue

        kv = parse_kv(msg)
        m_type = kv.get("type") or kv.get("missionType") or "UNKNOWN"
        m_reason = kv.get("reason") or kv.get("state") or "unspecified"
        m_id = kv.get("missionId") or kv.get("id") or ""

        # 1. Mission lifecycle events (skip pure ECONOMY/AIRBASE_ALERT lines unless missionId= present)
        is_non_mission_domain = bool(
            re.search(r"\b(?:ECONOMY|AIRBASE_ALERT)\b", msg) and not m_id
        )
        is_mission_dispatch_line = False
        if not is_non_mission_domain:
            for category, pattern in MISSION_EVENT_PATTERNS:
                if pattern.search(msg):
                    if category == "dispatch":
                        is_mission_dispatch_line = True
                    mission_events[category] += 1
                    mission_by_type[category][m_type] += 1
                    mission_by_reason[category][m_reason] += 1
                    mission_details.append(
                        {
                            "line": lineno,
                            "timestamp": ts,
                            "category": category,
                            "missionId": m_id,
                            "type": m_type,
                            "state": kv.get("state", ""),
                            "reason": m_reason,
                            "raw": msg.strip(),
                        }
                    )
                    break

        # 2. AI_ACTIVE & SEAD/ARM events
        if AI_ACTIVE_RE.search(msg) and not is_mission_dispatch_line:
            ai_active_ticks += 1
        if SEAD_ARM_RE.search(msg):
            sead_arm_events.append(
                {
                    "line": lineno,
                    "timestamp": ts,
                    "missionId": m_id,
                    "message": msg.strip(),
                }
            )

        # 3. Airbase taxi/parked-blocked alerts
        if AIRBASE_ALERT_RE.search(msg):
            airbase_alerts.append(
                {
                    "line": lineno,
                    "timestamp": ts,
                    "base": kv.get("base", kv.get("airbase", "UNKNOWN")),
                    "blockedCount": kv.get("blockedCount", kv.get("count", "")),
                    "message": msg.strip(),
                }
            )

        # 4. Economy ticks / build queue / supply missions / low-supply transitions
        econ_hit = False
        if ECONOMY_TICK_RE.search(msg):
            economy_counts["ticks"] += 1
            econ_hit = True
        if BUILD_QUEUE_RE.search(msg):
            economy_counts["build_queue"] += 1
            econ_hit = True
        if SUPPLY_MISSION_RE.search(msg):
            economy_counts["supply_missions"] += 1
            econ_hit = True
        if LOW_SUPPLY_RE.search(msg):
            economy_counts["low_supply"] += 1
            econ_hit = True
        if econ_hit:
            economy_events.append(
                {
                    "line": lineno,
                    "timestamp": ts,
                    "zone": kv.get("zone", ""),
                    "mode": kv.get("mode", ""),
                    "message": msg.strip(),
                }
            )

    gate_status = "PASS" if len(lua_errors) == 0 else "FAIL (LUA ERRORS DETECTED)"

    return {
        "source": source_name,
        "gate_status": gate_status,
        "summary": {
            "total_lines": total_lines,
            "rd_lines": matched_rd_lines,
            "tags": dict(tag_counts),
            "lua_errors": len(lua_errors),
            "lua_warnings": len(lua_warnings),
            "ai_active_ticks": ai_active_ticks,
            "sead_arm_events": len(sead_arm_events),
            "airbase_alerts": len(airbase_alerts),
        },
        "missions": {
            "counts": mission_events,
            "by_type": {k: dict(v) for k, v in mission_by_type.items()},
            "by_reason": {k: dict(v) for k, v in mission_by_reason.items()},
            "details": mission_details,
        },
        "ai_and_sead": {
            "ai_active_ticks": ai_active_ticks,
            "sead_arm_events": sead_arm_events,
        },
        "airbase_alerts": airbase_alerts,
        "economy": {
            "counts": economy_counts,
            "events": economy_events,
        },
        "errors": lua_errors,
        "warnings": lua_warnings,
    }


def format_markdown(report: Dict[str, Any], max_items: int = 20) -> str:
    s = report["summary"]
    m = report["missions"]
    econ = report["economy"]

    lines: List[str] = [
        f"# RealismoDinamico Gate Summary — `{report['source']}`",
        "",
        f"- **Gate Status:** `{report['gate_status']}`",
        f"- **Total Lines Parsed:** {s['total_lines']} (`[RD]`/`[CAMPAIGN]`/`[MISSIONS]`: {s['rd_lines']})",
        f"- **Tag Breakdown:** {s['tags'] if s['tags'] else 'none'}",
        f"- **Lua Errors:** {s['lua_errors']} | **Warnings:** {s['lua_warnings']}",
        "",
        "## 1. Mission Lifecycle",
        f"- **Dispatches:** {m['counts']['dispatch']}",
        f"- **Completions:** {m['counts']['completion']}",
        f"- **Failures:** {m['counts']['failure']}",
        f"- **Cancellations / Reopens:** {m['counts']['cancellation']}",
    ]

    for category in ("dispatch", "completion", "failure", "cancellation"):
        by_type = m["by_type"].get(category)
        by_reason = m["by_reason"].get(category)
        if by_type or by_reason:
            lines.append(
                f"  - `{category}` — by type: {by_type or {}} | by reason: {by_reason or {}}"
            )

    lines.extend(
        [
            "",
            "## 2. AI Active & SEAD / ARM Telemetry",
            f"- **`AI_ACTIVE` State Ticks:** {s['ai_active_ticks']}",
            f"- **SEAD / ARM Events:** {s['sead_arm_events']}",
        ]
    )
    for ev in report["ai_and_sead"]["sead_arm_events"][:max_items]:
        lines.append(f"  - L{ev['line']} ({ev['timestamp']}): {ev['message']}")

    lines.extend(
        [
            "",
            "## 3. Airbase Congestion Alerts",
            f"- **Taxi / Parked-Blocked Alerts:** {s['airbase_alerts']}",
        ]
    )
    for al in report["airbase_alerts"][:max_items]:
        lines.append(
            f"  - L{al['line']} ({al['timestamp']}) [base={al['base']}]: {al['message']}"
        )

    lines.extend(
        [
            "",
            "## 4. Economy & Logistics",
            f"- **Economy Ticks:** {econ['counts']['ticks']}",
            f"- **Build Queue Events:** {econ['counts']['build_queue']}",
            f"- **Supply Missions:** {econ['counts']['supply_missions']}",
            f"- **Low-Supply Transitions:** {econ['counts']['low_supply']}",
        ]
    )
    for ev in econ["events"][:max_items]:
        lines.append(f"  - L{ev['line']} ({ev['timestamp']}): {ev['message']}")

    lines.extend(
        [
            "",
            "## 5. Lua Errors & Warnings",
            f"- **Errors:** {len(report['errors'])}",
        ]
    )
    for err in report["errors"][:max_items]:
        lines.append(f"  - L{err['line']} ({err['timestamp']}) [{err['module']}]: {err['message']}")

    lines.append(f"- **Warnings:** {len(report['warnings'])}")
    for warn in report["warnings"][:max_items]:
        lines.append(f"  - L{warn['line']} ({warn['timestamp']}) [{warn['module']}]: {warn['message']}")

    return "\n".join(lines) + "\n"


def main(argv: List[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Parse a DCS dcs.log and print a RealismoDinamico Gate Summary."
    )
    parser.add_argument(
        "log_path",
        help="Path to dcs.log (or '-' to read from stdin).",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="Output machine-readable JSON instead of Markdown.",
    )
    parser.add_argument(
        "--max-items",
        type=int,
        default=20,
        help="Maximum detail lines per section in Markdown output (default: 20).",
    )
    args = parser.parse_args(argv)

    if args.log_path == "-":
        report = parse_log_stream(sys.stdin, "<stdin>")
    else:
        path = Path(args.log_path)
        if not path.is_file():
            print(f"Error: log file not found: {path}", file=sys.stderr)
            return 2
        with path.open("r", encoding="utf-8", errors="replace") as fh:
            report = parse_log_stream(fh, str(path))

    if args.as_json:
        print(json.dumps(report, indent=2))
    else:
        print(format_markdown(report, max_items=args.max_items), end="")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
