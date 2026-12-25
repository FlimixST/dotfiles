#!/usr/bin/env python3
import os
import socket
import subprocess
import sys

data = sys.stdin.read()
sock_path = os.path.join(
    os.environ.get("XDG_RUNTIME_DIR", "/tmp"),
    "hati-screencast-picker.sock",
)

try:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(sock_path)
    s.sendall(data.encode("utf-8") + b"\0")
    buf = b""
    while b"\n" not in buf:
        chunk = s.recv(4096)
        if not chunk:
            break
        buf += chunk
    s.close()
    choice = buf.split(b"\n", 1)[0].decode("utf-8", errors="replace")
    if choice:
        sys.stdout.write(choice + "\n")
        sys.exit(0)
    sys.exit(1)
except OSError:
    res = subprocess.run(
        ["fuzzel", "--dmenu", "-p", "Share: "],
        input=data,
        text=True,
    )
    sys.exit(res.returncode)
