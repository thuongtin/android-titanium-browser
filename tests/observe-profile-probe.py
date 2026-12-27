"""Observe actual packets from the Java probe with no network except loopback."""
import socket
import struct
import subprocess
import sys
import tempfile

assert socket.if_nameindex() == [(1, "lo")]
capture = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(3))
capture.bind(("lo", 0))
capture.settimeout(0.25)
with tempfile.TemporaryDirectory() as out:
    trace = out + "/connections"
    run = subprocess.run(["strace", "-f", "-e", "connect,sendto,sendmsg", "-o", trace,
                          *sys.argv[1:]], check=True, text=True, capture_output=True, timeout=30)
    ports = {int(s.split()[1]) for s in run.stdout.splitlines() if s.startswith("proxy ")}
    assert ports
    # Even an unsuccessful attempt may not produce a packet in this namespace.
    for line in open(trace, encoding="utf-8"):
        if "sa_family=AF_INET" in line:
            assert 'inet_addr("127.0.0.1")' in line and any(
                f"sin_port=htons({port})" in line for port in ports), "unexpected socket destination"
seen = set()
count = 0
while True:
    try:
        packet = capture.recv(65535)
    except socket.timeout:
        break
    if packet[12:14] == b"\x86\xdd":
        raise AssertionError("unexpected IPv6")
    if packet[12:14] != b"\x08\x00":
        continue
    assert packet[23] == 6, "non-TCP packet"
    assert packet[26:34] == socket.inet_aton("127.0.0.1") * 2
    offset = 14 + (packet[14] & 15) * 4
    pair = set(struct.unpack_from("!HH", packet, offset))
    assert pair & ports and not pair & {53, 443}
    seen |= pair & ports
    count += 1
assert seen == ports
print(f"PASS: {count} IPv4 loopback packets, only local proxy peers, no direct or DNS attempts.")
