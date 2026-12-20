#!/usr/bin/env python3
"""
RealismoDinamico 1.0 — Zero-Dependency SRS 2.x Audio Capture Client
Connects to DCS-SimpleRadioStandalone (TCP + UDP) via External AWACS Mode (EAM),
tunes a target radio frequency (e.g. 124.0 AM), decodes incoming 16 kHz mono Opus
voice packets using SRS's own opus.dll via ctypes, and emits completed PTT
transmissions as 16 kHz 16-bit mono WAV files (or invokes a callback directly).
"""

from __future__ import annotations

import argparse
import base64
import ctypes
import json
import os
import socket
import struct
import sys
import threading
import time
import uuid
import wave
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable, Optional


SRS_VERSION = "2.4.1.0"
GUID_LENGTH = 22
HEADER_LEN = 6
FREQ_ENTRY_LEN = 10
FIXED_SEGMENT_LEN = 4 + 8 + 1 + GUID_LENGTH + GUID_LENGTH  # 57 bytes

MODULATION_MAP = {
    "AM": 0,
    "FM": 1,
    "INTERCOM": 2,
    "DISABLED": 3,
    "HAVEQUICK": 4,
    "SATCOM": 5,
    "MIDS": 6,
    "SINCGARS": 7,
}

# SRS TCP MessageType enum
MSG_UPDATE = 0
MSG_PING = 1
MSG_SYNC = 2
MSG_RADIO_UPDATE = 3
MSG_SERVER_SETTINGS = 4
MSG_CLIENT_DISCONNECT = 5
MSG_VERSION_MISMATCH = 6
MSG_EAM_PASSWORD = 7
MSG_EAM_DISCONNECT = 8

DEFAULT_BOT_NAMES = {
    "axeman",
    "uzi",
    "overlord",
    "magic",
    "focus",
    "skyeye",
    "houndtts",
    "rd-voice",
    "rd-axeman-rx",
    "rd-uzi-rx",
}


def find_opus_dll(explicit_path: Optional[str] = None) -> Path:
    candidates = []
    if explicit_path:
        candidates.append(Path(explicit_path))
    env_path = os.environ.get("SRS_OPUS_DLL")
    if env_path:
        candidates.append(Path(env_path))

    desktop = Path.home() / "Desktop"
    if desktop.exists():
        for srs_dir in sorted(desktop.glob("DCS-SimpleRadioStandalone*"), reverse=True):
            candidates.append(srs_dir / "Client" / "opus.dll")
            candidates.append(srs_dir / "ExternalAudio" / "opus.dll")

    candidates.extend([
        Path(r"C:\Program Files\DCS-SimpleRadio-Standalone\Client\opus.dll"),
        Path(r"C:\Program Files\DCS-SimpleRadio-Standalone\ExternalAudio\opus.dll"),
        Path("opus.dll"),
    ])

    for p in candidates:
        if p.exists():
            return p
    raise FileNotFoundError(
        "Could not locate SRS opus.dll. Pass --opus-dll <path-to-opus.dll>."
    )


class OpusDecoder16k:
    """Thin ctypes wrapper over SRS's native opus.dll (16 kHz mono PCM)."""

    def __init__(self, dll_path: Path, sample_rate: int = 16000, channels: int = 1):
        self.dll_path = Path(dll_path)
        self.sample_rate = sample_rate
        self.channels = channels
        self._lib = ctypes.CDLL(str(self.dll_path))

        self._lib.opus_decoder_create.argtypes = [
            ctypes.c_int,
            ctypes.c_int,
            ctypes.POINTER(ctypes.c_int),
        ]
        self._lib.opus_decoder_create.restype = ctypes.c_void_p

        self._lib.opus_decode.argtypes = [
            ctypes.c_void_p,
            ctypes.c_char_p,
            ctypes.c_int,
            ctypes.POINTER(ctypes.c_int16),
            ctypes.c_int,
            ctypes.c_int,
        ]
        self._lib.opus_decode.restype = ctypes.c_int

        self._lib.opus_decoder_destroy.argtypes = [ctypes.c_void_p]
        self._lib.opus_decoder_destroy.restype = None

    def decode_frames(self, frames: list[bytes]) -> bytes:
        err = ctypes.c_int(0)
        dec = self._lib.opus_decoder_create(self.sample_rate, self.channels, ctypes.byref(err))
        if not dec or err.value != 0:
            raise RuntimeError(f"opus_decoder_create failed with code {err.value}")

        # 120 ms max Opus frame at 16 kHz = 1920 samples; allocate extra headroom (5760)
        max_frame_samples = 5760
        pcm_buf = (ctypes.c_int16 * (max_frame_samples * self.channels))()
        out = bytearray()
        try:
            for payload in frames:
                if not payload:
                    continue
                n_samples = self._lib.opus_decode(
                    dec,
                    payload,
                    len(payload),
                    pcm_buf,
                    max_frame_samples,
                    0,
                )
                if n_samples > 0:
                    out.extend(ctypes.string_at(pcm_buf, n_samples * self.channels * 2))
        finally:
            self._lib.opus_decoder_destroy(dec)
        return bytes(out)


@dataclass
class VoicePacket:
    audio_bytes: bytes
    frequencies: list[tuple[float, int, int]]  # (freq_hz, mod, enc)
    unit_id: int
    packet_id: int
    hops: int
    relay_guid: str
    origin_guid: str


def decode_srs_voice_packet(data: bytes) -> Optional[VoicePacket]:
    if len(data) < HEADER_LEN + FIXED_SEGMENT_LEN:
        return None
    pkt_len, audio_len, freq_len = struct.unpack_from("<HHH", data, 0)
    if pkt_len != len(data):
        return None
    if HEADER_LEN + audio_len + freq_len + FIXED_SEGMENT_LEN != pkt_len:
        return None
    if freq_len % FREQ_ENTRY_LEN != 0:
        return None

    audio_bytes = data[HEADER_LEN : HEADER_LEN + audio_len]

    freqs = []
    f_start = HEADER_LEN + audio_len
    for off in range(f_start, f_start + freq_len, FREQ_ENTRY_LEN):
        freq_hz, mod, enc = struct.unpack_from("<dBB", data, off)
        freqs.append((freq_hz, mod, enc))

    fixed_start = pkt_len - FIXED_SEGMENT_LEN
    unit_id, packet_id, hops = struct.unpack_from("<IQB", data, fixed_start)
    relay_raw = data[fixed_start + 13 : fixed_start + 13 + GUID_LENGTH]
    origin_raw = data[fixed_start + 13 + GUID_LENGTH : pkt_len]
    relay_guid = relay_raw.decode("ascii", errors="replace")
    origin_guid = origin_raw.decode("ascii", errors="replace")

    return VoicePacket(
        audio_bytes=audio_bytes,
        frequencies=freqs,
        unit_id=unit_id,
        packet_id=packet_id,
        hops=hops,
        relay_guid=relay_guid,
        origin_guid=origin_guid,
    )


def make_srs_guid() -> str:
    return base64.urlsafe_b64encode(uuid.uuid4().bytes).decode("ascii").rstrip("=")


def write_pcm16_wav(path: Path, pcm_bytes: bytes, sample_rate: int = 16000) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = path.with_suffix(".wav.tmp")
    with wave.open(str(tmp_path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm_bytes)
    os.replace(tmp_path, path)


@dataclass
class ActiveTransmission:
    origin_guid: str
    sender_name: str
    unit_id: int
    last_packet_id: int
    last_seen: float
    started_at: float
    frames: list[bytes] = field(default_factory=list)


class SRSAudioCapture:
    """Connects to SRS 2.x via EAM and captures decoded 16 kHz mono WAV transmissions."""

    def __init__(
        self,
        host: str = "127.0.0.1",
        port: int = 5002,
        side: str = "BLUE",
        freq_mhz: float = 124.0,
        modulation: str = "AM",
        eam_password: str = "",
        client_name: Optional[str] = None,
        opus_dll: Optional[str] = None,
        out_dir: Optional[Path] = None,
        on_transmission: Optional[Callable[[Path, dict], None]] = None,
        rx_gap_sec: float = 0.55,
        min_duration_sec: float = 0.65,
        max_duration_sec: float = 25.0,
        ignore_names: Optional[set[str]] = None,
        debug: bool = False,
    ):
        self.host = host
        self.port = int(port)
        self.side = side.upper()
        self.coalition = 2 if self.side == "BLUE" else 1
        self.freq_hz = float(freq_mhz) * 1_000_000.0
        self.mod_code = MODULATION_MAP[modulation.upper()]
        self.modulation = modulation.upper()
        self.eam_password = eam_password
        self.client_name = client_name or (f"RD-{self.side}-RX")
        self.guid = make_srs_guid()
        self.opus = OpusDecoder16k(find_opus_dll(opus_dll))
        self.out_dir = Path(out_dir) if out_dir else Path(os.environ.get("TEMP", ".")) / "rd_srs_rx"
        self.on_transmission = on_transmission
        self.rx_gap_sec = rx_gap_sec
        self.min_duration_sec = min_duration_sec
        self.max_duration_sec = max_duration_sec
        self.ignore_names = {n.lower() for n in (ignore_names or DEFAULT_BOT_NAMES)}
        self.ignore_names.add(self.client_name.lower())
        self.debug = debug

        self._stop = threading.Event()
        self._tcp: Optional[socket.socket] = None
        self._udp: Optional[socket.socket] = None
        self._clients_lock = threading.Lock()
        self._clients: dict[str, dict] = {}
        self._rx_lock = threading.Lock()
        self._active_rx: dict[str, ActiveTransmission] = {}
        self._clip_seq = 0

    def _client_info(self) -> dict:
        return {
            "ClientGuid": self.guid,
            "Name": self.client_name,
            "Coalition": self.coalition,
            "Seat": 0,
            "AllowRecord": True,
            "RadioInfo": {
                "name": "External AWACS",
                "pos": {"x": 0, "y": 0, "z": 0},
                "ptt": False,
                "radios": [
                    {
                        "enc": False,
                        "encKey": 0,
                        "freq": self.freq_hz,
                        "modulation": self.mod_code,
                        "secFreq": 0.0,
                        "retransmit": False,
                    }
                ],
                "control": 1,
                "selected": 0,
                "unit": "External AWACS",
                "unitId": 100000101 if self.coalition == 2 else 100000102,
                "simultaneousTransmission": False,
            },
        }

    def _send_tcp(self, msg_type: int, extra: Optional[dict] = None) -> None:
        if not self._tcp:
            return
        payload = {
            "Client": self._client_info(),
            "MsgType": msg_type,
            "Version": SRS_VERSION,
        }
        if extra:
            payload.update(extra)
        raw = (json.dumps(payload, separators=(",", ":")) + "\n").encode("utf-8")
        self._tcp.sendall(raw)

    def _send_udp_ping(self) -> None:
        if self._udp:
            self._udp.sendto(self.guid.encode("ascii"), (self.host, self.port))

    def _update_clients_from_msg(self, msg: dict) -> None:
        mtype = msg.get("MsgType")
        with self._clients_lock:
            if mtype == MSG_SYNC and isinstance(msg.get("Clients"), list):
                self._clients.clear()
                for c in msg["Clients"]:
                    if isinstance(c, dict) and c.get("ClientGuid"):
                        self._clients[c["ClientGuid"]] = c
            elif mtype in (MSG_UPDATE, MSG_RADIO_UPDATE) and isinstance(msg.get("Client"), dict):
                c = msg["Client"]
                if c.get("ClientGuid"):
                    self._clients[c["ClientGuid"]] = c
            elif mtype == MSG_CLIENT_DISCONNECT and isinstance(msg.get("Client"), dict):
                guid = msg["Client"].get("ClientGuid")
                if guid:
                    self._clients.pop(guid, None)

    def _tcp_loop(self) -> None:
        buf = b""
        assert self._tcp is not None
        self._tcp.settimeout(2.0)
        while not self._stop.is_set():
            try:
                chunk = self._tcp.recv(65536)
                if not chunk:
                    print("[srs_capture] TCP connection closed by SRS server", file=sys.stderr, flush=True)
                    self._stop.set()
                    return
                buf += chunk
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        msg = json.loads(line.decode("utf-8", errors="replace"))
                        self._update_clients_from_msg(msg)
                        if self.debug and msg.get("MsgType") not in (MSG_PING,):
                            c = msg.get("Client") or {}
                            print(
                                f"[srs_capture] TCP MsgType={msg.get('MsgType')} "
                                f"client={c.get('Name')} coal={c.get('Coalition')} "
                                f"total_clients={len(self._clients)}",
                                flush=True,
                            )
                    except Exception:
                        pass
            except socket.timeout:
                continue
            except OSError as exc:
                if not self._stop.is_set():
                    print(f"[srs_capture] TCP error: {exc}", file=sys.stderr, flush=True)
                self._stop.set()
                return

    def _ping_loop(self) -> None:
        while not self._stop.is_set():
            try:
                self._send_tcp(MSG_PING)
                self._send_udp_ping()
            except OSError as exc:
                if not self._stop.is_set():
                    print(f"[srs_capture] Ping error: {exc}", file=sys.stderr, flush=True)
                self._stop.set()
                return
            self._stop.wait(10.0)

    def _matches_channel(self, pkt: VoicePacket) -> bool:
        for freq_hz, mod, enc in pkt.frequencies:
            if abs(freq_hz - self.freq_hz) <= 1000.0 and mod == self.mod_code and enc == 0:
                return True
        return False

    def _is_ignored_sender(self, origin_guid: str) -> tuple[bool, str]:
        if origin_guid == self.guid:
            return True, self.client_name
        with self._clients_lock:
            c = self._clients.get(origin_guid)
        if not c:
            # Unknown ephemeral client (often external audio/HoundTTS after disconnect)
            return False, "Unknown"
        name = str(c.get("Name") or "Unknown")
        lower_name = name.strip().lower()
        for bot in self.ignore_names:
            if lower_name == bot or lower_name.startswith(bot + " ") or lower_name.startswith(bot + "-"):
                return True, name
        # Block opposite coalition explicitly (allow same coalition or spectator=0 if server forwarded)
        coal = c.get("Coalition", 0)
        if coal in (1, 2) and coal != self.coalition:
            return True, name
        return False, name

    def _udp_loop(self) -> None:
        assert self._udp is not None
        self._udp.settimeout(0.25)
        while not self._stop.is_set():
            try:
                data, _ = self._udp.recvfrom(65535)
            except socket.timeout:
                continue
            except OSError as exc:
                if not self._stop.is_set():
                    print(f"[srs_capture] UDP error: {exc}", file=sys.stderr, flush=True)
                # Signal run_forever() so the dead UDP socket triggers a reconnect
                self._stop.set()
                return

            if len(data) <= GUID_LENGTH:
                continue

            pkt = decode_srs_voice_packet(data)
            if not pkt or not pkt.audio_bytes:
                continue
            if not self._matches_channel(pkt):
                continue

            ignored, sender_name = self._is_ignored_sender(pkt.origin_guid)
            if ignored:
                if self.debug:
                    print(f"[srs_capture] Ignored packet from {sender_name} ({pkt.origin_guid})", flush=True)
                continue

            now = time.monotonic()
            with self._rx_lock:
                tx = self._active_rx.get(pkt.origin_guid)
                if tx is None:
                    tx = ActiveTransmission(
                        origin_guid=pkt.origin_guid,
                        sender_name=sender_name,
                        unit_id=pkt.unit_id,
                        last_packet_id=pkt.packet_id,
                        last_seen=now,
                        started_at=now,
                        frames=[pkt.audio_bytes],
                    )
                    self._active_rx[pkt.origin_guid] = tx
                    print(
                        f"[srs_capture] RX start: {sender_name} ({pkt.origin_guid[:8]}) "
                        f"on {self.freq_hz / 1e6:.3f} {self.modulation}",
                        flush=True,
                    )
                else:
                    if pkt.packet_id > tx.last_packet_id:
                        tx.last_packet_id = pkt.packet_id
                        tx.last_seen = now
                        if (now - tx.started_at) <= self.max_duration_sec:
                            tx.frames.append(pkt.audio_bytes)

    def _flush_loop(self) -> None:
        while not self._stop.is_set():
            time.sleep(0.1)
            now = time.monotonic()
            finished: list[ActiveTransmission] = []
            with self._rx_lock:
                for guid in list(self._active_rx.keys()):
                    tx = self._active_rx[guid]
                    if (now - tx.last_seen) >= self.rx_gap_sec or (now - tx.started_at) >= self.max_duration_sec:
                        finished.append(self._active_rx.pop(guid))

            for tx in finished:
                self._finalize_transmission(tx)

    def _finalize_transmission(self, tx: ActiveTransmission) -> None:
        # Re-check sender name in case TCP update arrived mid-transmission
        ignored, sender_name = self._is_ignored_sender(tx.origin_guid)
        if ignored:
            return
        if sender_name != "Unknown":
            tx.sender_name = sender_name

        try:
            pcm = self.opus.decode_frames(tx.frames)
        except Exception as exc:
            print(f"[srs_capture] Opus decode failed for {tx.sender_name}: {exc}", file=sys.stderr, flush=True)
            return

        duration_sec = len(pcm) / (16000.0 * 2.0)
        if duration_sec < self.min_duration_sec:
            if self.debug:
                print(
                    f"[srs_capture] Discarded short RX ({duration_sec:.2f}s < {self.min_duration_sec:.2f}s) "
                    f"from {tx.sender_name}",
                    flush=True,
                )
            return

        self._clip_seq += 1
        ts = time.strftime("%Y%m%d_%H%M%S")
        safe_sender = "".join(ch if ch.isalnum() else "_" for ch in tx.sender_name)[:24].strip("_") or "pilot"
        wav_path = self.out_dir / f"srs_{self.side.lower()}_{ts}_{self._clip_seq:04d}_{safe_sender}.wav"
        write_pcm16_wav(wav_path, pcm, sample_rate=16000)

        meta = {
            "side": self.side,
            "freq_mhz": self.freq_hz / 1e6,
            "modulation": self.modulation,
            "sender": tx.sender_name,
            "origin_guid": tx.origin_guid,
            "unit_id": tx.unit_id,
            "duration_sec": round(duration_sec, 2),
            "frames": len(tx.frames),
            "wav_path": str(wav_path),
        }
        print(
            f"[srs_capture] RX complete: {tx.sender_name} ({duration_sec:.2f}s, {len(tx.frames)} frames) -> {wav_path.name}",
            flush=True,
        )
        if self.on_transmission:
            try:
                self.on_transmission(wav_path, meta)
            except Exception as exc:
                print(f"[srs_capture] Callback error: {exc}", file=sys.stderr, flush=True)

    def connect(self) -> None:
        self._tcp = socket.create_connection((self.host, self.port), timeout=10.0)
        self._udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self._udp.bind(("0.0.0.0", 0))

        # 1. Initial SYNC
        self._send_tcp(MSG_SYNC)
        time.sleep(0.2)
        # 2. Authenticate External AWACS Mode if password provided
        if self.eam_password:
            self._send_tcp(MSG_EAM_PASSWORD, {"ExternalAWACSModePassword": self.eam_password})
            time.sleep(0.2)
        # 3. Publish tuned radio frequency
        self._send_tcp(MSG_RADIO_UPDATE)
        # 4. Register UDP endpoint with SRS server
        self._send_udp_ping()

        print(
            f"[srs_capture] Connected to SRS {self.host}:{self.port} as {self.client_name} "
            f"({self.side}, {self.freq_hz / 1e6:.3f} {self.modulation}, EAM={'ON' if self.eam_password else 'OFF'})",
            flush=True,
        )

    def run_forever(self) -> None:
        while True:
            self._stop.clear()
            threads = []
            try:
                self.connect()
                threads = [
                    threading.Thread(target=self._tcp_loop, name="srs-tcp", daemon=True),
                    threading.Thread(target=self._udp_loop, name="srs-udp", daemon=True),
                    threading.Thread(target=self._ping_loop, name="srs-ping", daemon=True),
                    threading.Thread(target=self._flush_loop, name="srs-flush", daemon=True),
                ]
                for t in threads:
                    t.start()
                while not self._stop.is_set():
                    time.sleep(0.5)
            except KeyboardInterrupt:
                self.close()
                self._join_threads(threads)
                raise
            except Exception as exc:
                print(f"[srs_capture] Connection error: {exc}", file=sys.stderr, flush=True)
            finally:
                self.close()
                self._join_threads(threads)
            print("[srs_capture] Reconnecting to SRS in 5s...", file=sys.stderr, flush=True)
            time.sleep(5.0)

    @staticmethod
    def _join_threads(threads, timeout: float = 3.0) -> None:
        current = threading.current_thread()
        for t in threads:
            if t is not current and t.is_alive():
                t.join(timeout=timeout)

    def close(self) -> None:
        self._stop.set()
        for sock in (self._tcp, self._udp):
            if sock:
                try:
                    sock.close()
                except OSError:
                    pass
        self._tcp = None
        self._udp = None


def main() -> int:
    parser = argparse.ArgumentParser(description="RealismoDinamico SRS 2.x Audio Capture (Zero-dependency)")
    parser.add_argument("--host", default="127.0.0.1", help="SRS server host")
    parser.add_argument("--port", type=int, default=5002, help="SRS server port")
    parser.add_argument("--side", default="BLUE", choices=["BLUE", "RED"])
    parser.add_argument("--freq", type=float, default=124.0, help="Frequency in MHz (default 124.0)")
    parser.add_argument("--mod", default="AM", choices=sorted(MODULATION_MAP.keys()))
    parser.add_argument("--eam-password", default="", help="External AWACS Mode password (e.g. 11 for BLUE, 22 for RED)")
    parser.add_argument("--name", default=None, help="SRS client display name")
    parser.add_argument("--opus-dll", default=None, help="Path to SRS opus.dll")
    parser.add_argument("--out-dir", type=Path, required=True, help="Output directory for captured 16kHz WAV clips")
    parser.add_argument("--rx-gap", type=float, default=0.55, help="Silence gap (sec) to mark PTT release")
    parser.add_argument("--min-duration", type=float, default=0.65, help="Minimum clip duration (sec)")
    parser.add_argument("--debug", action="store_true")
    args = parser.parse_args()

    cap = SRSAudioCapture(
        host=args.host,
        port=args.port,
        side=args.side,
        freq_mhz=args.freq,
        modulation=args.mod,
        eam_password=args.eam_password,
        client_name=args.name,
        opus_dll=args.opus_dll,
        out_dir=args.out_dir,
        rx_gap_sec=args.rx_gap,
        min_duration_sec=args.min_duration,
        debug=args.debug,
    )
    try:
        cap.run_forever()
    except KeyboardInterrupt:
        return 0
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
