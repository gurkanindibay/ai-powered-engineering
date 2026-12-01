"""Minimal server-side WebSocket (RFC 6455) helpers for the control console.

Only what the cockpit needs: the opening handshake, unfragmented text frames
from the server, and handling of ping/pong/close frames from the client.
"""

from __future__ import annotations

import base64
import hashlib
import struct

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

OP_TEXT = 0x1
OP_CLOSE = 0x8
OP_PING = 0x9
OP_PONG = 0xA

MAX_CLIENT_FRAME_BYTES = 4096


def accept_key(client_key: str) -> str:
    """Compute the Sec-WebSocket-Accept value for a client key."""
    digest = hashlib.sha1((client_key + WS_GUID).encode("ascii")).digest()  # noqa: S324 - mandated by RFC 6455
    return base64.b64encode(digest).decode("ascii")


def encode_frame(opcode: int, payload: bytes = b"") -> bytes:
    """Encode one unmasked, final server frame."""
    header = bytes([0x80 | opcode])
    length = len(payload)
    if length < 126:
        header += bytes([length])
    elif length < 65536:
        header += bytes([126]) + struct.pack(">H", length)
    else:
        header += bytes([127]) + struct.pack(">Q", length)
    return header + payload


def encode_text(text: str) -> bytes:
    return encode_frame(OP_TEXT, text.encode("utf-8"))


def read_frame(rfile) -> tuple[int, bytes] | None:  # noqa: ANN001 - file-like object
    """Read one client frame; return (opcode, payload) or None on EOF or abuse."""
    head = rfile.read(2)
    if len(head) < 2:
        return None
    opcode = head[0] & 0x0F
    masked = bool(head[1] & 0x80)
    length = head[1] & 0x7F
    if length == 126:
        ext = rfile.read(2)
        if len(ext) < 2:
            return None
        length = struct.unpack(">H", ext)[0]
    elif length == 127:
        ext = rfile.read(8)
        if len(ext) < 8:
            return None
        length = struct.unpack(">Q", ext)[0]
    if not masked or length > MAX_CLIENT_FRAME_BYTES:
        return None  # clients must mask; the cockpit never expects big messages
    mask = rfile.read(4)
    data = rfile.read(length) if length else b""
    if len(mask) < 4 or len(data) < length:
        return None
    return opcode, bytes(b ^ mask[i % 4] for i, b in enumerate(data))
