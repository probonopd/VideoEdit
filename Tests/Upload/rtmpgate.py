#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""A stand-in for the server that takes a live stream, for the tests.

    rtmpgate.py --dir DIR --key KEY [--cert CERT.pem --certkey KEY.pem]

Listens on 127.0.0.1 (prints "PORT n"), with TLS when a certificate is
given. Each connection is handed to an FFmpeg of its own that receives RTMP
and writes DIR/got-<n>.flv, so a stream that is cut and made again leaves
several files. A stream whose key is not KEY is cut, as the real service
does. Commands on the standard input, one per line:

    stall     take nothing more from the streams (the connections stay)
    resume    take again
    cut       end all connections
    refuse    end every new connection at once
    accept    take new connections again

DIR/gate.json says what happened: for each connection the application name,
whether the key was right, and the bytes. The key itself is written nowhere.
Ends when its standard input ends.
"""
import argparse
import json
import os
import re
import socket
import ssl
import subprocess
import sys
import threading
import time

LOCK = threading.RLock()
S = {'stalled': False, 'refuse': False, 'connections': []}
LIVE = []


def save(args):
    with LOCK:
        text = json.dumps({'connections': S['connections'],
                           'stalled': S['stalled'], 'refuse': S['refuse']})
    path = os.path.join(args.dir, 'gate.json')
    with open(path + '.new', 'w') as f:
        f.write(text)
    os.replace(path + '.new', path)


def free_port():
    s = socket.socket()
    s.bind(('127.0.0.1', 0))
    port = s.getsockname()[1]
    s.close()
    return port


def serve(client, number, args):
    entry = {'number': number, 'app': None, 'key_ok': None, 'bytes': 0,
             'file': None, 'open': True}
    with LOCK:
        S['connections'].append(entry)
    port = free_port()
    name = os.path.join(args.dir, 'got-%d.flv' % number)
    receiver = subprocess.Popen(
        ['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-listen', '1',
         '-f', 'flv', '-i', 'rtmp://127.0.0.1:%d/live2' % port,
         '-c', 'copy', '-f', 'flv', name],
        stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    inner = None
    for _ in range(100):
        try:
            inner = socket.create_connection(('127.0.0.1', port), 0.2)
            break
        except OSError:
            time.sleep(0.05)
    if inner is None:
        client.close()
        receiver.kill()
        return
    inner.settimeout(None)
    entry['file'] = name
    with LOCK:
        LIVE.append((client, inner))
    done = threading.Event()

    def back():
        try:
            while not done.is_set():
                data = inner.recv(65536)
                if not data:
                    break
                client.sendall(data)
        except OSError:
            pass
        done.set()

    threading.Thread(target=back, daemon=True).start()
    seen = b''
    try:
        client.settimeout(0.2)
        while not done.is_set():
            with LOCK:
                stalled = S['stalled']
            if stalled:
                time.sleep(0.05)
                continue
            try:
                data = client.recv(65536)
            except (socket.timeout, ssl.SSLWantReadError):
                continue
            if not data:
                break
            entry['bytes'] += len(data)
            if entry['key_ok'] is None and len(seen) < 200000:
                seen += data
                app = re.search(rb'\x00\x03app\x02(..)', seen, re.S)
                if app and entry['app'] is None:
                    size = int.from_bytes(app.group(1), 'big')
                    entry['app'] = seen[app.end():app.end() + size].decode(
                        'latin-1')
                pub = re.search(rb'\x02\x00\x07publish\x00.{8}\x05\x02(..)',
                                seen, re.S)
                if pub:
                    size = int.from_bytes(pub.group(1), 'big')
                    key = seen[pub.end():pub.end() + size].decode('latin-1')
                    entry['key_ok'] = key == args.key
                    save(args)
                    if not entry['key_ok']:
                        break
            inner.sendall(data)
    except OSError:
        pass
    done.set()
    for s in (client, inner):
        try:
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        s.close()
    try:
        receiver.wait(5)
    except subprocess.TimeoutExpired:
        receiver.kill()
    entry['open'] = False
    with LOCK:
        LIVE[:] = [pair for pair in LIVE if pair[0] is not client]
    save(args)


def commands(args):
    for line in sys.stdin:
        word = line.strip()
        with LOCK:
            if word == 'stall':
                S['stalled'] = True
            elif word == 'resume':
                S['stalled'] = False
            elif word == 'refuse':
                S['refuse'] = True
            elif word == 'accept':
                S['refuse'] = False
            elif word == 'cut':
                for client, inner in list(LIVE):
                    for s in (client, inner):
                        try:
                            s.shutdown(socket.SHUT_RDWR)
                        except OSError:
                            pass
        save(args)
    os._exit(0)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--dir', required=True)
    parser.add_argument('--key', required=True)
    parser.add_argument('--cert')
    parser.add_argument('--certkey')
    args = parser.parse_args()
    context = None
    if args.cert:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(args.cert, args.certkey)
    listener = socket.socket()
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind(('127.0.0.1', 0))
    listener.listen(8)
    print('PORT %d' % listener.getsockname()[1], flush=True)
    save(args)
    threading.Thread(target=commands, args=(args,), daemon=True).start()

    def keep():
        while True:
            time.sleep(0.3)
            save(args)

    threading.Thread(target=keep, daemon=True).start()
    number = 0
    while True:
        client, _ = listener.accept()
        with LOCK:
            refuse = S['refuse']
        if refuse:
            client.close()
            continue
        if context is not None:
            try:
                client = context.wrap_socket(client, server_side=True)
            except (ssl.SSLError, OSError):
                # The other side did not believe the certificate.
                with LOCK:
                    S['connections'].append({'number': 0, 'app': None,
                                             'key_ok': None, 'bytes': 0,
                                             'file': None, 'open': False,
                                             'tls_failed': True})
                save(args)
                continue
        number += 1
        threading.Thread(target=serve, args=(client, number, args),
                         daemon=True).start()


if __name__ == '__main__':
    main()
