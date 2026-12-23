#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""A stand-in for Google's sign-in and YouTube's upload on 127.0.0.1.

Used by the tests in this directory and for trying the application by hand
(make youtube_standin=yes). It never talks to anybody but the program under
test. It prints "PORT <n>" and ends when its standard input is closed.

POST /_control with JSON changes how it behaves; GET /_state tells what it
has seen. See the dictionary `S` for the names.
"""
import base64
import hashlib
import json
import socket
import sys
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

UNIT = 256 * 1024
UPLOAD = 'https://www.googleapis.com/auth/youtube.upload'
READ = 'https://www.googleapis.com/auth/youtube.readonly'
FORCE = 'https://www.googleapis.com/auth/youtube.force-ssl'

LOCK = threading.RLock()
TRACE = '--trace' in sys.argv
S = {
    # behaviour, set through /_control
    'consent': 'grant',        # grant | deny | wrong_state | ignore
    'grant_scopes': None,      # None: all that were asked; else a list
    'channel': {'id': 'UCstandin', 'title': 'Stand-in Channel'},
    'expires_in': 3600,
    'faults': {},              # name -> list of faults, used up one by one
    'processing': ['processing', 'succeeded'],
    'privacy_override': None,
    'put_delay': 0,            # seconds before a piece is read
    # what happened
    'auth_requests': [],
    'token_requests': [],
    'codes': {},               # code -> auth request
    'refresh_tokens': {},      # token -> scopes
    'access_tokens': {},       # token -> scopes
    'revoked': [],
    'sessions': {},            # id -> session
    'puts': [],                # (session, first, last, total, got)
    'inits': 0,
    'status_queries': 0,
    'thumbnails': [],
    'captions': [],
    'authorization_seen': [],  # paths that came with a bearer token
    'counter': 0,
    # live streaming
    'ingest': {'address': 'rtmp://127.0.0.1:1/live2', 'key': 'standin-key'},
    'stream_status': 'ready',  # what liveStreams.list says
    'life_cycle': None,        # None: what happened; else forced
    'live_streams': {},        # id -> what was inserted
    'live_broadcasts': {},     # id -> what was inserted, 'life', 'stream'
    'live_calls': [],          # 'POST liveStreams', ...
}


def new_id(prefix):
    with LOCK:
        S['counter'] += 1
        return '%s%d' % (prefix, S['counter'])


def take_fault(name):
    with LOCK:
        queue = S['faults'].get(name)
        if queue:
            return queue.pop(0)
    return None


def api_error(code, reason, message='stand-in'):
    return code, {'error': {'code': code, 'message': message,
                            'errors': [{'reason': reason, 'message': message,
                                        'domain': 'youtube.quota'}]}}


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *args):
        if TRACE:
            sys.stderr.write((args[0] % args[1:]) + '\n')

    # -- helpers ----------------------------------------------------------
    def answer(self, code, body=None, headers=None):
        data = b''
        if body is not None:
            data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=UTF-8')
        self.send_header('Content-Length', str(len(data)))
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        if not hasattr(self, 'kept_body'):
            length = int(self.headers.get('Content-Length') or 0)
            self.kept_body = self.rfile.read(length) if length else b''
        return self.kept_body

    def bearer(self):
        """The scopes of the token of this request, or None."""
        value = self.headers.get('Authorization') or ''
        if not value.startswith('Bearer '):
            return None
        with LOCK:
            S['authorization_seen'].append(self.path.split('?')[0])
            return S['access_tokens'].get(value[7:])

    def need(self, scope):
        """Answers 401 or 403 itself and returns False when not allowed."""
        scopes = self.bearer()
        if scopes is None:
            self.answer(*api_error(401, 'authError', 'Invalid Credentials'))
            return False
        if scope not in scopes:
            self.answer(*api_error(403, 'insufficientPermissions'))
            return False
        return True

    def fault(self, name):
        """Plays the next fault of that name; True when it answered."""
        fault = take_fault(name)
        if fault is None:
            return False
        kind = fault.get('kind', 'status')
        if kind == 'status':
            self.body()
            code = fault['code']
            headers = {}
            if 'retry_after' in fault:
                headers['Retry-After'] = str(fault['retry_after'])
            if 'reason' in fault:
                self.answer(*api_error(code, fault['reason']), headers=headers)
            else:
                self.answer(code, fault.get('body'), headers=headers)
            return True
        if kind == 'drop':
            # Not a byte is read; the connection just ends.
            self.close_connection = True
            self.connection.shutdown(socket.SHUT_RDWR)
            return True
        return False

    # -- sign-in ------------------------------------------------------------
    def parse_request(self):
        # One handler serves all requests of a connection.
        self.__dict__.pop('kept_body', None)
        return super().parse_request()

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        if url.path == '/o/oauth2/v2/auth':
            return self.authorize(query)
        if self.live('GET', url, query):
            return
        if url.path == '/_state':
            with LOCK:
                return self.answer(200, json.loads(json.dumps(S, default=str)))
        if url.path == '/youtube/v3/channels':
            if self.fault('channels'):
                return
            if not self.need(READ):
                return
            with LOCK:
                channel = S['channel']
            items = []
            if channel:
                items = [{'id': channel['id'],
                          'snippet': {'title': channel['title']}}]
            return self.answer(200, {'items': items})
        if url.path == '/youtube/v3/videos':
            if not self.need(READ):
                return
            with LOCK:
                steps = S['processing']
                step = steps.pop(0) if len(steps) > 1 else steps[0]
            status = {'uploadStatus': 'uploaded', 'privacyStatus': 'private'}
            if step == 'succeeded':
                status['uploadStatus'] = 'processed'
            if step == 'rejected':
                status['uploadStatus'] = 'rejected'
                status['rejectionReason'] = 'duplicate'
            return self.answer(200, {'items': [{
                'id': query.get('id'), 'status': status,
                'processingDetails': {'processingStatus':
                                      'processing' if step == 'rejected' else step}}]})
        if url.path.startswith('/watch/'):
            return self.answer(200, b'a video would play here')
        self.answer(404, {'error': 'no such page'})

    def authorize(self, query):
        problems = []
        for name in ('client_id', 'redirect_uri', 'scope', 'state',
                     'code_challenge'):
            if not query.get(name):
                problems.append('missing ' + name)
        if query.get('response_type') != 'code':
            problems.append('response_type')
        if query.get('code_challenge_method') != 'S256':
            problems.append('code_challenge_method')
        redirect = query.get('redirect_uri', '')
        if not redirect.startswith('http://127.0.0.1:') or redirect.endswith('/'):
            problems.append('redirect_uri is not a loopback address')
        if not 43 <= len(query.get('code_challenge', '')) <= 128:
            problems.append('code_challenge length')
        with LOCK:
            S['auth_requests'].append({'query': query, 'problems': problems})
            consent = S['consent']
        if problems:
            return self.answer(400, {'problems': problems})
        code = new_id('code-')
        with LOCK:
            S['codes'][code] = query
        fields = {'state': query['state'], 'code': code}
        if consent == 'deny':
            fields = {'state': query['state'], 'error': 'access_denied'}
        elif consent == 'wrong_state':
            fields['state'] = 'forged'
        elif consent == 'ignore':
            return self.answer(200, b'the page was closed')
        target = redirect + '/?' + urllib.parse.urlencode(fields)

        # The stand-in is the browser as well: it follows the redirect
        # itself, so that the test needs no browser.
        def follow():
            try:
                page = urllib.request.urlopen(target, timeout=30).read()
            except Exception as error:  # the page of a refusal is a 400
                page = getattr(error, 'read', lambda: b'')()
            with LOCK:
                S['last_page'] = page.decode('utf-8', 'replace')
        threading.Thread(target=follow, daemon=True).start()
        self.answer(200, b'redirecting')

    def token(self):
        form = dict(urllib.parse.parse_qsl(self.body().decode()))
        with LOCK:
            S['token_requests'].append(dict(form))
        if self.fault('token'):
            return
        if form.get('grant_type') == 'authorization_code':
            with LOCK:
                asked = S['codes'].pop(form.get('code'), None)
            if asked is None:
                return self.answer(400, {'error': 'invalid_grant',
                                         'error_description': 'Bad code'})
            digest = hashlib.sha256(form.get('code_verifier', '').encode()).digest()
            challenge = base64.urlsafe_b64encode(digest).rstrip(b'=').decode()
            if challenge != asked['code_challenge'] \
                    or form.get('redirect_uri') != asked['redirect_uri'] \
                    or form.get('client_id') != asked['client_id']:
                return self.answer(400, {'error': 'invalid_grant',
                                         'error_description': 'PKCE'})
            with LOCK:
                scopes = S['grant_scopes']
                if scopes is None:
                    scopes = asked['scope'].split(' ')
                refresh = new_id('refresh-')
                access = new_id('access-')
                S['refresh_tokens'][refresh] = scopes
                S['access_tokens'][access] = scopes
                life = S['expires_in']
            return self.answer(200, {'access_token': access, 'expires_in': life,
                                     'refresh_token': refresh,
                                     'scope': ' '.join(scopes),
                                     'token_type': 'Bearer'})
        if form.get('grant_type') == 'refresh_token':
            with LOCK:
                scopes = S['refresh_tokens'].get(form.get('refresh_token'))
                if scopes is None:
                    return self.answer(400, {
                        'error': 'invalid_grant',
                        'error_description': 'Token has been expired or revoked.'})
                access = new_id('access-')
                S['access_tokens'][access] = scopes
                life = S['expires_in']
            return self.answer(200, {'access_token': access, 'expires_in': life,
                                     'scope': ' '.join(scopes),
                                     'token_type': 'Bearer'})
        self.answer(400, {'error': 'unsupported_grant_type'})

    def revoke(self):
        form = dict(urllib.parse.parse_qsl(self.body().decode()))
        if self.fault('revoke'):
            return
        token = form.get('token')
        with LOCK:
            known = S['refresh_tokens'].pop(token, None)
            S['revoked'].append(token)
            if known is not None:
                S['access_tokens'].clear()
        self.answer(200 if known is not None else 400, {})

    # -- live streaming -----------------------------------------------------
    def live(self, method, url, query):
        """Answers a request of the Live API; False when it is none."""
        name = url.path[len('/youtube/v3/'):]
        if not name.startswith(('liveStreams', 'liveBroadcasts')):
            return False
        with LOCK:
            S['live_calls'].append('%s %s' % (method, name))
        if self.fault('live ' + method + ' ' + name) or self.fault('live'):
            return True
        body = self.body()
        if not self.need(FORCE):
            return True
        with LOCK:
            if name == 'liveStreams' and method == 'POST':
                stream = json.loads(body.decode())
                ident = new_id('stream')
                S['live_streams'][ident] = stream
                stream = dict(stream, id=ident)
                stream['cdn'] = dict(stream.get('cdn', {}), ingestionInfo={
                    'streamName': S['ingest']['key'],
                    'ingestionAddress': 'rtmp://unused.invalid/live2',
                    'rtmpsIngestionAddress': S['ingest']['address']})
                return self.answer(200, stream) or True
            if name == 'liveStreams' and method == 'GET':
                known = query.get('id') in S['live_streams']
                items = [{'id': query.get('id'), 'status': {
                    'streamStatus': S['stream_status'],
                    'healthStatus': {'status': 'good'}}}] if known else []
                return self.answer(200, {'items': items}) or True
            if name == 'liveStreams' and method == 'DELETE':
                gone = S['live_streams'].pop(query.get('id'), None)
                if gone is None:
                    return self.answer(*api_error(404, 'liveStreamNotFound')) or True
                return self.answer(204) or True
            if name == 'liveBroadcasts' and method == 'POST':
                broadcast = json.loads(body.decode())
                status = broadcast.get('status') or {}
                if 'privacyStatus' not in status:
                    return self.answer(*api_error(400, 'privacyStatusRequired')) or True
                if 'scheduledStartTime' not in (broadcast.get('snippet') or {}):
                    return self.answer(*api_error(400, 'scheduledStartTimeRequired')) or True
                ident = new_id('broadcast')
                broadcast['life'] = 'created'
                broadcast['stream'] = None
                S['live_broadcasts'][ident] = broadcast
                answer = json.loads(json.dumps(broadcast))
                answer['id'] = ident
                if S['privacy_override']:
                    answer['status']['privacyStatus'] = S['privacy_override']
                return self.answer(200, answer) or True
            broadcast = S['live_broadcasts'].get(query.get('id'))
            if name == 'liveBroadcasts' and method == 'GET':
                items = []
                if broadcast is not None:
                    life = S['life_cycle'] or broadcast['life']
                    items = [{'id': query.get('id'), 'status': {
                        'lifeCycleStatus': life, 'recordingStatus': 'recording'}}]
                return self.answer(200, {'items': items}) or True
            if broadcast is None:
                return self.answer(*api_error(404, 'liveBroadcastNotFound')) or True
            if name == 'liveBroadcasts' and method == 'DELETE':
                del S['live_broadcasts'][query.get('id')]
                return self.answer(204) or True
            if name == 'liveBroadcasts/bind' and method == 'POST':
                if query.get('streamId') not in S['live_streams']:
                    return self.answer(*api_error(404, 'liveStreamNotFound')) or True
                broadcast['stream'] = query.get('streamId')
                broadcast['life'] = 'ready'
                return self.answer(200, {'id': query.get('id')}) or True
            if name == 'liveBroadcasts/transition' and method == 'POST':
                life = S['life_cycle'] or broadcast['life']
                if query.get('broadcastStatus') != 'complete' or life != 'live':
                    return self.answer(*api_error(403, 'invalidTransition')) or True
                broadcast['life'] = 'complete'
                S['life_cycle'] = None
                return self.answer(200, {'id': query.get('id'), 'status': {
                    'lifeCycleStatus': 'complete'}}) or True
        self.answer(*api_error(404, 'notFound'))
        return True

    def do_DELETE(self):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        if self.live('DELETE', url, query):
            return
        self.answer(*api_error(404, 'notFound'))

    # -- upload -------------------------------------------------------------
    def do_POST(self):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        if self.live('POST', url, query):
            return
        if url.path == '/token':
            return self.token()
        if url.path == '/revoke':
            return self.revoke()
        if url.path == '/_control':
            change = json.loads(self.body().decode())
            with LOCK:
                for name, value in change.items():
                    if name == 'expire_access_tokens':
                        S['access_tokens'].clear()
                    elif name == 'revoke_all':
                        S['refresh_tokens'].clear()
                        S['access_tokens'].clear()
                    else:
                        S[name] = value
            return self.answer(200, {})
        if url.path == '/upload/youtube/v3/videos':
            with LOCK:
                S['inits'] += 1
            if self.fault('init'):
                return
            body = self.body()
            if not self.need(UPLOAD):
                return
            if query.get('uploadType') != 'resumable':
                return self.answer(*api_error(400, 'badRequest'))
            video = json.loads(body.decode())
            total = int(self.headers.get('X-Upload-Content-Length') or -1)
            if total < 0 or not self.headers.get('X-Upload-Content-Type'):
                return self.answer(*api_error(400, 'badRequest', 'X-Upload'))
            if 'privacyStatus' not in video.get('status', {}):
                return self.answer(*api_error(400, 'invalidVideoMetadata',
                                              'no privacyStatus'))
            session = new_id('session-')
            with LOCK:
                S['sessions'][session] = {'video': video, 'total': total,
                                          'received': 0, 'sha': hashlib.sha256(),
                                          'done': False, 'id': None,
                                          'content_type':
                                          self.headers.get('X-Upload-Content-Type')}
            port = self.server.server_address[1]
            return self.answer(200, None, {
                'Location': 'http://127.0.0.1:%d/upload/session/%s' % (port, session)})
        if url.path == '/upload/youtube/v3/thumbnails/set':
            if self.fault('thumbnail'):
                return
            body = self.body()
            if not self.need(UPLOAD):
                return
            with LOCK:
                S['thumbnails'].append({'video': query.get('videoId'),
                                        'size': len(body),
                                        'type': self.headers.get('Content-Type'),
                                        'jpeg': body[:2] == b'\xff\xd8'})
            return self.answer(200, {'kind': 'youtube#thumbnailSetResponse'})
        if url.path == '/upload/youtube/v3/captions':
            if self.fault('captions'):
                return
            body = self.body()
            if not self.need(FORCE):
                return
            kind = self.headers.get('Content-Type') or ''
            boundary = kind.split('boundary=')[-1].encode()
            parts = body.split(b'--' + boundary)
            if not kind.startswith('multipart/related') or len(parts) != 4:
                return self.answer(*api_error(400, 'contentRequired'))
            snippet = json.loads(parts[1].split(b'\r\n\r\n', 1)[1].decode())
            text = parts[2].split(b'\r\n\r\n', 1)[1].rsplit(b'\r\n', 1)[0]
            with LOCK:
                S['captions'].append({'snippet': snippet['snippet'],
                                      'text': text.decode('utf-8')})
            return self.answer(200, {'id': 'caption1'})
        self.answer(404, {'error': 'no such page'})

    def do_PUT(self):
        url = urllib.parse.urlsplit(self.path)
        if not url.path.startswith('/upload/session/'):
            return self.answer(404, {})
        name = url.path.rsplit('/', 1)[1]
        with LOCK:
            session = S['sessions'].get(name)
        content_range = self.headers.get('Content-Range') or ''
        length = int(self.headers.get('Content-Length') or 0)
        asking = content_range.startswith('bytes */')
        if asking:
            with LOCK:
                S['status_queries'] += 1
        if self.fault('query' if asking else 'put'):
            return
        if session is None:
            self.body()
            return self.answer(404, {})
        if self.bearer() is None:
            self.body()
            return self.answer(*api_error(401, 'authError', 'Invalid Credentials'))
        if asking:
            return self.progress(session)
        try:
            span, total = content_range[len('bytes '):].split('/')
            first, last = (int(x) for x in span.split('-'))
            total = int(total)
        except ValueError:
            self.body()
            return self.answer(*api_error(400, 'badRequest', 'Content-Range'))
        problem = None
        if total != session['total'] or last - first + 1 != length:
            problem = 'the range does not fit the length'
        elif first != session['received']:
            problem = 'the piece does not begin where the last one ended'
        elif last + 1 != total and length % UNIT != 0:
            problem = 'a piece that is not a multiple of 256 KiB'
        if problem:
            self.body()
            return self.answer(*api_error(400, 'badRequest', problem))

        with LOCK:
            delay = S['put_delay']
        if delay:
            time.sleep(delay)
        cut = take_fault('cut')
        wanted = length if cut is None else min(length, cut['after'])
        got = 0
        while got < wanted:
            data = self.rfile.read(min(65536, wanted - got))
            if not data:
                break
            got += len(data)
            with LOCK:
                # Like the real one, whole units of what arrived are kept.
                session['pending'] = session.get('pending', b'') + data
        with LOCK:
            pending = session.pop('pending', b'')
            keep = len(pending) if got == length else len(pending) // UNIT * UNIT
            session['sha'].update(pending[:keep])
            session['received'] += keep
            S['puts'].append([name, first, last, total, got])
        if cut is not None or got < length:
            self.close_connection = True
            try:
                self.connection.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            return
        self.progress(session)

    def progress(self, session):
        with LOCK:
            received = session['received']
            total = session['total']
            if received >= total:
                if not session['done']:
                    session['done'] = True
                    session['id'] = new_id('video')
                    session['sha256'] = session['sha'].hexdigest()
                privacy = S['privacy_override'] or \
                    session['video']['status']['privacyStatus']
                return self.answer(201, {
                    'kind': 'youtube#video', 'id': session['id'],
                    'status': {'uploadStatus': 'uploaded',
                               'privacyStatus': privacy}})
        headers = {}
        if received > 0:
            headers['Range'] = 'bytes=0-%d' % (received - 1)
        self.answer(308, None, headers)


def main():
    server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    server.daemon_threads = True
    print('PORT %d' % server.server_address[1], flush=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    sys.stdin.read()


if __name__ == '__main__':
    main()
