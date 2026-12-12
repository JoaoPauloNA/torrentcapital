#!/usr/bin/env python3
"""Real BitTorrent transfer against a loopback tracker/seed; no public test payloads."""
import ctypes
import hashlib
import http.server
import json
import os
from pathlib import Path
import socket
import socketserver
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse

LIB = os.environ.get('TORRENTCAPITAL_LIBRARY', str(Path.home() / 'Library/Caches/TorrentCapitalBuild/rust/release/libtorrentcapital_engine.dylib'))
lib = ctypes.CDLL(LIB)
lib.torrentcapital_call.argtypes = [ctypes.c_char_p]
lib.torrentcapital_call.restype = ctypes.c_void_p
lib.torrentcapital_free.argtypes = [ctypes.c_void_p]

def call(op, **kw):
    ptr = lib.torrentcapital_call(json.dumps(dict(op=op, **kw)).encode())
    try:
        result = json.loads(ctypes.string_at(ptr))
    finally:
        lib.torrentcapital_free(ptr)
    if not result['ok']:
        raise RuntimeError(result['error'])
    return result['data']

def wait_for(predicate, timeout=30):
    until = time.monotonic() + timeout
    while time.monotonic() < until:
        snap = call('snapshot')
        if predicate(snap):
            return snap
        time.sleep(.15)
    raise AssertionError(f'Timed out: {json.dumps(snap, ensure_ascii=False)}')

def bencode(value):
    if isinstance(value, int): return b'i' + str(value).encode() + b'e'
    if isinstance(value, str): value = value.encode()
    if isinstance(value, bytes): return str(len(value)).encode() + b':' + value
    if isinstance(value, list): return b'l' + b''.join(map(bencode, value)) + b'e'
    if isinstance(value, dict): return b'd' + b''.join(bencode(k) + bencode(v) for k, v in sorted(value.items())) + b'e'
    raise TypeError(value)

def exact(sock, count):
    data = b''
    while len(data) < count:
        block = sock.recv(count - len(data))
        if not block: raise EOFError()
        data += block
    return data

def bdecode(data, pos=0):
    marker = data[pos:pos+1]
    if marker == b'i':
        end = data.index(b'e', pos)
        return int(data[pos+1:end]), end + 1
    if marker in (b'd', b'l'):
        result = {} if marker == b'd' else []
        pos += 1
        while data[pos:pos+1] != b'e':
            value, pos = bdecode(data, pos)
            if marker == b'd':
                item, pos = bdecode(data, pos)
                result[value] = item
            else: result.append(value)
        return result, pos + 1
    colon = data.index(b':', pos)
    length = int(data[pos:colon])
    start = colon + 1
    return data[start:start+length], start + length

PAYLOADS = {}
INFOS = {}
PIECE = 16384
class Seed(socketserver.BaseRequestHandler):
    def handle(self):
        sock = self.request
        sock.settimeout(30)
        try:
            handshake = exact(sock, 68)
            infohash = handshake[28:48]
            payload = PAYLOADS[infohash]
            sock.sendall(b'\x13BitTorrent protocol' + b'\x00\x00\x00\x00\x00\x10\x00\x00' + infohash + (b'-TC0001-' + b'0' * 12))
            metadata = INFOS[infohash]
            extension = b'\x14\x00' + bencode({'m': {'ut_metadata': 1}, 'metadata_size': len(metadata)})
            sock.sendall(struct.pack('>I', len(extension)) + extension)
            remote_metadata_id = 1
            count = (len(payload) + PIECE - 1) // PIECE
            bits = bytearray((count + 7) // 8)
            for index in range(count): bits[index // 8] |= 128 >> (index % 8)
            sock.sendall(struct.pack('>I', 1 + len(bits)) + b'\x05' + bits)
            sock.sendall(b'\x00\x00\x00\x01\x01')  # unchoke
            while True:
                length, = struct.unpack('>I', exact(sock, 4))
                if length == 0: continue
                msg = exact(sock, length)
                if msg[0] == 20:
                    header, _ = bdecode(msg[2:])
                    if msg[1] == 0:
                        remote_metadata_id = header.get(b'm', {}).get(b'ut_metadata', 1)
                    elif msg[1] == 1 and header.get(b'msg_type') == 0:
                        piece = header[b'piece']
                        response = bytes([20, remote_metadata_id]) + bencode({'msg_type': 1, 'piece': piece, 'total_size': len(metadata)}) + metadata[piece*16384:(piece+1)*16384]
                        sock.sendall(struct.pack('>I', len(response)) + response)
                elif msg[0] == 6:
                    index, start, size = struct.unpack('>III', msg[1:])
                    block = payload[index * PIECE + start:index * PIECE + start + size]
                    time.sleep(.03)
                    response = b'\x07' + struct.pack('>II', index, start) + block
                    sock.sendall(struct.pack('>I', len(response)) + response)
        except (EOFError, OSError, KeyError): pass
class SeedServer(socketserver.ThreadingTCPServer):
    daemon_threads = True
class Tracker(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = bencode({'interval': 1, 'complete': 1, 'incomplete': 0, 'peers': socket.inet_aton('127.0.0.1') + struct.pack('>H', seed.server_address[1])})
        self.send_response(200)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *args): pass

def restore_phase(root):
    snap = call('init', root=str(root / 'session'), destination=str(root / 'downloads'))
    assert len(snap['torrents']) == 1
    assert snap['settings']['max_active'] == 1
    assert snap['settings']['upload_kib'] == 64
    snap = wait_for(lambda s: s['torrents'][0]['status'] == 'paused')
    assert snap['torrents'][0]['finished']
    assert [f['included'] for f in snap['torrents'][0]['files']] == [True, False]
    call('stop')
    print('PASS: restart restores queue, limits, file selection and verified progress', flush=True)

if len(sys.argv) > 1 and sys.argv[1] == '--restore':
    restore_phase(Path(sys.argv[2]))
    sys.exit()

with tempfile.TemporaryDirectory(prefix='torrentcapital-integration-') as scratch:
    root = Path(scratch)
    destination = root / 'downloads'
    destination.mkdir()
    seed = SeedServer(('127.0.0.1', 0), Seed)
    tracker = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Tracker)
    for server in (seed, tracker): threading.Thread(target=server.serve_forever, daemon=True).start()
    announce = f'http://127.0.0.1:{tracker.server_address[1]}/announce'
    previews = []
    init = call('init', root=str(root / 'session'), destination=str(destination))
    assert not init['torrents']
    call('settings', settings=dict(destination=str(destination), max_active=1, download_kib=0, upload_kib=64))
    for n in range(2):
        payload = bytes([65 + n]) * (PIECE * 64) + bytes([97 + n]) * PIECE
        info = {'name': f'fixture-{n}', 'piece length': PIECE,
                'pieces': b''.join(hashlib.sha1(payload[i:i+PIECE]).digest() for i in range(0, len(payload), PIECE)),
                'private': 1,
                'files': [{'length': PIECE * 64, 'path': ['selected.bin']}, {'length': PIECE, 'path': ['excluded.bin']}]}
        infohash = hashlib.sha1(bencode(info)).digest()
        PAYLOADS[infohash] = payload
        INFOS[infohash] = bencode(info)
        path = root / f'fixture-{n}.torrent'
        path.write_bytes(bencode({'announce': announce, 'info': info}))
        preview = call('inspect', source=str(path))
        if n == 1:
            magnet = 'magnet:?xt=urn:btih:' + infohash.hex() + '&tr=' + urllib.parse.quote(announce, safe='')
            magnet_preview = call('inspect', source=magnet)
            assert magnet_preview['hash'] == preview['hash']
            assert magnet_preview['files'] == preview['files']
            print('PASS: magnet metadata resolution through a real peer', flush=True)
        assert len(preview['files']) == 2
        previews.append(preview)
        call('add', hash=preview['hash'], files=[0], destination=str(destination), paused=True)
    wait_for(lambda s: all(t['status'] == 'paused' for t in s['torrents']))
    print('PASS: local .torrent inspection, metadata, file selection and paused add', flush=True)
    h0, h1 = [p['hash'] for p in previews]
    for bad in [dict(op='add', hash=h0, files=[0], destination=str(destination)), dict(op='files', hash=h0, files=[99]), dict(op='files', hash=h0, files=[])]:
        try: call(**bad); raise AssertionError('invalid request accepted')
        except RuntimeError: pass
    print('PASS: duplicate and invalid selections rejected', flush=True)
    call('resume', hash=h0)
    call('resume', hash=h1)
    wait_for(lambda s: s['torrents'][0]['status'] == 'downloading' and s['torrents'][1]['status'] == 'queued')
    print('PASS: concurrency limit enforces the queue', flush=True)
    call('move', hash=h1, delta=-1)
    wait_for(lambda s: s['torrents'][0]['hash'] == h1 and s['torrents'][0]['status'] == 'downloading' and s['torrents'][1]['status'] == 'queued')
    print('PASS: queue reordering preempts and resumes the correct torrent', flush=True)
    call('pause', hash=h1)
    wait_for(lambda s: s['torrents'][0]['status'] == 'paused' and s['torrents'][1]['status'] == 'downloading')
    call('resume', hash=h1)
    wait_for(lambda s: all(t['finished'] for t in s['torrents']), timeout=60)
    for n in range(2):
        found = list(destination.rglob(f'fixture-{n}/selected.bin'))
        assert len(found) == 1, list(destination.rglob('*'))
        assert found[0].read_bytes() == bytes([65 + n]) * (PIECE * 64)
        assert found[0].with_name('excluded.bin').read_bytes() in (b'', bytes(PIECE))
        torrent = next(t for t in call('snapshot')['torrents'] if t['hash'] == previews[n]['hash'])
        assert torrent['files'][1]['progress'] == 0
    print('PASS: real peer transfer, SHA-1 integrity, completion, queue advancement and excluded files', flush=True)
    call('files', hash=h0, files=[0, 1])
    wait_for(lambda s: next(t for t in s['torrents'] if t['hash'] == h0)['finished'])
    assert (destination / 'fixture-0' / 'excluded.bin').read_bytes() == b'a' * PIECE
    call('files', hash=h0, files=[0])
    call('pause', hash=h0)
    call('remove', hash=h1)
    assert (destination / 'fixture-1' / 'selected.bin').exists()
    print('PASS: changing file selection and non-destructive removal', flush=True)
    call('stop')
    subprocess.run([sys.executable, __file__, '--restore', str(root)], check=True, env=os.environ.copy())
    for server in (seed, tracker): server.shutdown()
    print('All integration checks passed.', flush=True)
