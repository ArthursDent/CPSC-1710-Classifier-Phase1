"""Drive archive operations anchored to folder/file IDs, with private rclone auth."""
import configparser
import hashlib
import json
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone

PARENT_ID = '1hAuHNV5szuSRPIDEc8bzmiOTvXgmzy5N'
FIELDS = 'id,name,size,sha256Checksum,mimeType,parents'


def rate_limited(code, body):
    if code == 429:
        return True
    try:
        error = json.loads(body).get('error', {})
    except (ValueError, UnicodeError):
        return False
    return bool({item.get('reason') for item in error.get('errors', [])}
                & {'rateLimitExceeded', 'userRateLimitExceeded'})


def quota_backoff(name):
    print(json.dumps(dict(event='quota_cooldown', name=name, seconds=60)), flush=True)
    time.sleep(60)


class DriveArchive:
    def __init__(self, rclone, config, out, log):
        self.rclone, self.config, self.out, self.log = rclone, config, out, log
        self.external = (out / 'USE-CONNECTED-UPLOADER').exists()
        route = out / 'drive-routing.json'
        if route.exists():
            self.route = json.loads(route.read_text())
        else:
            roots = self.children(PARENT_ID, out.name)
            roots = [p for p in roots if p['mimeType'] == 'application/vnd.google-apps.folder']
            if len(roots) > 1:
                raise RuntimeError('Duplicate archive folders require explicit reconciliation')
            root = roots[0] if roots else self.folder(PARENT_ID, out.name)
            children = self.children(root['id'], 'shards')
            children = [p for p in children if p['mimeType'] == 'application/vnd.google-apps.folder']
            if len(children) > 1:
                raise RuntimeError('Duplicate shard folders require explicit reconciliation')
            shards = children[0] if children else self.folder(root['id'], 'shards')
            self.route = dict(parent_id=PARENT_ID, archive_id=root['id'], shards_id=shards['id'],
                              archive_url='https://drive.google.com/drive/folders/' + root['id'])
            route.write_text(json.dumps(self.route, indent=2))
        if self.route['parent_id'] != PARENT_ID:
            raise RuntimeError('Unexpected archive parent')
        if self.external:
            self.external_rows = json.loads((out / 'connected-provider-metadata.json').read_text())
            for receipt in (out / 'connected-upload-queue').glob('*.response.json'):
                self.external_rows.append(json.loads(receipt.read_text()))
            return  # Principal verifies provider metadata through the connected app.
        root = self.request('GET', '/files/' + self.route['archive_id'], params={'fields': FIELDS})
        if PARENT_ID not in root.get('parents', []):
            raise RuntimeError('Archive no longer belongs to selected folder')
        shards = self.request('GET', '/files/' + self.route['shards_id'], params={'fields': FIELDS})
        if self.route['archive_id'] not in shards.get('parents', []):
            raise RuntimeError('Unexpected shard parent')

    def token(self):
        config = configparser.RawConfigParser()
        config.read(self.config, encoding='utf-8-sig')
        token = json.loads(config['cleanup_archive']['token'])
        expiry = datetime.fromisoformat(token['expiry'].replace('Z', '+00:00'))
        if (expiry - datetime.now(timezone.utc)).total_seconds() < 90:
            result = subprocess.run([str(self.rclone), 'about', 'cleanup_archive:', '--json',
                                     '--config', str(self.config)], stdout=self.log, stderr=self.log)
            if result.returncode:
                raise RuntimeError('Private Drive credential refresh failed')
            config.read(self.config, encoding='utf-8-sig')
            token = json.loads(config['cleanup_archive']['token'])
        return token['access_token']

    def request(self, method, path, **kwargs):
        url = 'https://www.googleapis.com/drive/v3' + path
        if kwargs.get('params'):
            url += '?' + urllib.parse.urlencode(kwargs['params'])
        payload = json.dumps(kwargs['json']).encode('utf-8') if 'json' in kwargs else None
        for attempt in range(7):
            try:
                request = urllib.request.Request(url, data=payload, method=method,
                    headers={'Authorization': 'Bearer ' + self.token(), 'Content-Type': 'application/json'})
                with urllib.request.urlopen(request, timeout=120) as response:
                    return json.load(response)
            except urllib.error.HTTPError as exc:
                status = exc.code
                try:
                    body = json.load(exc).get('error', {})
                except (ValueError, UnicodeError):
                    body = {}
            except (urllib.error.URLError, TimeoutError, ConnectionError):
                if attempt == 6:
                    raise
                time.sleep(min(2 ** attempt, 32))
                continue
            reasons = {e.get('reason') for e in body.get('errors', [])}
            if status in {429, 500, 502, 503, 504} or reasons & {'rateLimitExceeded', 'userRateLimitExceeded'}:
                if status == 429 or reasons & {'rateLimitExceeded', 'userRateLimitExceeded'}:
                    quota_backoff('metadata request')
                else:
                    time.sleep(min(2 ** attempt, 32))
                continue
            raise RuntimeError(f'Drive {method} failed: HTTP {status}, {body.get("message", "")}')
        raise RuntimeError('Drive retry budget exhausted')

    def children(self, parent, name):
        if self.external:
            return [item for item in self.external_rows if item['name'] == name and parent in item.get('parents', [])]
        if "'" in name or '\\' in name:
            raise RuntimeError('Unsafe Drive filename')
        params = dict(q=f"'{parent}' in parents and name = '{name}' and trashed = false",
                      fields=f'files({FIELDS}),nextPageToken', pageSize=1000)
        items = []
        while True:
            result = self.request('GET', '/files', params=params)
            items.extend(result.get('files', []))
            if not result.get('nextPageToken'):
                return items
            params['pageToken'] = result['nextPageToken']

    def folder(self, parent, name):
        return self.request('POST', '/files', json=dict(name=name,
            mimeType='application/vnd.google-apps.folder', parents=[parent]), params={'fields': FIELDS})

    def verify(self, file_id, expected, size):
        if self.external:
            item = next(row for row in self.external_rows if row['id'] == file_id)
        else:
            item = self.request('GET', '/files/' + file_id, params={'fields': FIELDS})
        if item.get('sha256Checksum', '').lower() != expected or int(item.get('size', -1)) != size:
            raise RuntimeError('Remote file-ID checksum/size mismatch')
        return item

    def exchange(self, url, method, data, headers):
        parsed = urllib.parse.urlparse(url)
        if parsed.scheme != 'https' or parsed.hostname not in {'www.googleapis.com', 'upload.googleapis.com'}:
            raise RuntimeError('Unexpected resumable upload host')
        request = urllib.request.Request(url, method=method, data=data,
            headers={'Authorization': 'Bearer ' + self.token(), **headers})
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                return response.status, response.headers, response.read()
        except urllib.error.HTTPError as exc:
            return exc.code, exc.headers, exc.read()

    def resumable(self, path, parent, digest):
        # Session URLs are authorization material. Store them only beside the
        # excluded private credentials, never in the archive or transfer log.
        sessions = self.config.parent / 'upload-sessions-DO-NOT-UPLOAD'
        sessions.mkdir(exist_ok=True)
        key = hashlib.sha256((parent + '/' + path.name + '/' + digest).encode()).hexdigest()
        state_file = sessions / (key + '.json')
        total = path.stat().st_size

        def save(state):
            temporary = state_file.with_suffix('.tmp')
            temporary.write_text(json.dumps(state))
            temporary.replace(state_file)

        state = json.loads(state_file.read_text()) if state_file.exists() else None
        if state and (state['sha256'] != digest or state['size'] != total or state['parent'] != parent):
            raise RuntimeError('Upload session does not match staged bytes')
        if state and state.get('file_id'):
            return self.verify(state['file_id'], digest, total)
        if not state:
            url = 'https://www.googleapis.com/upload/drive/v3/files?' + urllib.parse.urlencode(
                {'uploadType': 'resumable', 'fields': FIELDS})
            metadata = json.dumps(dict(name=path.name, parents=[parent], mimeType='application/octet-stream')).encode()
            for attempt in range(7):
                try:
                    code, headers, body = self.exchange(url, 'POST', metadata,
                        {'Content-Type': 'application/json; charset=UTF-8',
                         'X-Upload-Content-Type': 'application/octet-stream',
                         'X-Upload-Content-Length': str(total)})
                except (OSError, urllib.error.URLError):
                    if attempt == 6:
                        raise
                    time.sleep(min(2 ** attempt, 32))
                    continue
                if code in (200, 201) and headers.get('Location'):
                    state = dict(url=headers['Location'], sha256=digest, size=total, parent=parent,
                                 name=path.name, received=0)
                    save(state)
                    break
                if code not in {403, 429, 500, 502, 503, 504}:
                    raise RuntimeError(f'Upload initiation failed: HTTP {code}')
                if rate_limited(code, body):
                    quota_backoff(path.name)
                elif code == 403:
                    raise RuntimeError('Upload initiation permission rejected; no retry')
                else:
                    time.sleep(min(2 ** attempt, 32))
            if not state:
                raise RuntimeError('Could not initiate resumable upload')

        def position():
            for attempt in range(7):
                try:
                    code, headers, body = self.exchange(state['url'], 'PUT', b'',
                        {'Content-Length': '0', 'Content-Range': f'bytes */{total}'})
                except (OSError, urllib.error.URLError):
                    if attempt == 6:
                        raise
                    time.sleep(min(2 ** attempt, 32))
                    continue
                if code in (200, 201):
                    return total, json.loads(body)
                if code == 308:
                    value = headers.get('Range', '')
                    return (int(value.split('-')[-1]) + 1 if value else 0), None
                if code in (404, 410):
                    raise RuntimeError('Resumable session expired; preserve state and start a fresh upload session explicitly')
                if code not in {403, 429, 500, 502, 503, 504}:
                    raise RuntimeError(f'Upload status failed: HTTP {code}')
                if rate_limited(code, body):
                    quota_backoff(path.name)
                elif code == 403:
                    raise RuntimeError('Upload status permission rejected; no retry')
                else:
                    time.sleep(min(2 ** attempt, 32))
            raise RuntimeError('Could not reconcile acknowledged upload bytes')

        offset, complete = position()
        last_report, failures = time.monotonic(), 0
        with path.open('rb') as stream:
            while not complete and offset < total:
                stream.seek(offset)
                chunk = stream.read(min(8 * 1024**2, total - offset))
                try:
                    code, headers, body = self.exchange(state['url'], 'PUT', chunk,
                        {'Content-Type': 'application/octet-stream', 'Content-Length': str(len(chunk)),
                         'Content-Range': f'bytes {offset}-{offset + len(chunk) - 1}/{total}'})
                    if code in (200, 201):
                        complete = json.loads(body)
                        offset = total
                    elif code == 308:
                        value = headers.get('Range', '')
                        acknowledged = int(value.split('-')[-1]) + 1 if value else 0
                        if not offset < acknowledged <= offset + len(chunk):
                            raise RuntimeError('Unexpected acknowledged upload range')
                        offset = acknowledged
                    else:
                        if rate_limited(code, body):
                            quota_backoff(path.name)
                        elif code == 403:
                            raise RuntimeError('Upload permission rejected; no retry')
                        raise OSError(f'Upload chunk returned HTTP {code}')
                    failures = 0
                except (OSError, urllib.error.URLError, ValueError):
                    failures += 1
                    if failures > 7:
                        raise RuntimeError('Upload paused after repeated network errors; acknowledged progress is retained privately')
                    time.sleep(min(2 ** failures, 32))
                    offset, complete = position()
                state['received'] = offset
                save(state)
                if time.monotonic() - last_report > 20:
                    print(json.dumps(dict(event='upload_progress', name=path.name,
                                          acknowledged_bytes=offset, total_bytes=total)), flush=True)
                    last_report = time.monotonic()
        if not complete or not complete.get('id'):
            offset, complete = position()
        if not complete or not complete.get('id'):
            raise RuntimeError('Upload did not return a completed file ID')
        item = self.verify(complete['id'], digest, total)
        if parent not in item.get('parents', []):
            raise RuntimeError('Completed upload has an unexpected parent')
        state['file_id'] = item['id']
        save(state)
        return item

    def upload(self, path, shard=False):
        with path.open('rb') as stream:
            digest = hashlib.file_digest(stream, 'sha256').hexdigest()
        parent = self.route['shards_id' if shard else 'archive_id']
        if self.external:
            queue = self.out / 'connected-upload-queue'
            queue.mkdir(exist_ok=True)
            key = hashlib.sha256((parent + '/' + path.name + '/' + digest).encode()).hexdigest()
            request = queue / (key + '.request.json')
            response = queue / (key + '.response.json')
            if path.stat().st_size > 96 * 1024**2:
                raise RuntimeError('Connected upload must fit one 96 MiB transport volume')
            if not request.exists():
                request.write_text(json.dumps(dict(path=str(path), parent=parent, name=path.name,
                    bytes=path.stat().st_size, sha256=digest), indent=2))
            print(json.dumps(dict(event='connected_upload_ready', request=str(request),
                                  name=path.name, bytes=path.stat().st_size)), flush=True)
            while not response.exists():
                time.sleep(1)
            # Windows may briefly lock a newly renamed connector receipt.
            for attempt in range(30):
                try:
                    item = json.loads(response.read_text())
                    break
                except PermissionError:
                    if attempt == 29:
                        raise
                    time.sleep(0.2)
            if (item.get('sha256Checksum') != digest or int(item.get('size', -1)) != path.stat().st_size
                    or parent not in item.get('parents', []) or not item.get('id')):
                raise RuntimeError('Connected-app verification receipt mismatch')
            with (self.out / 'file-id-receipts.jsonl').open('a', encoding='utf-8') as stream:
                stream.write(json.dumps(dict(name=path.name, id=item['id'], parent=parent,
                    bytes=path.stat().st_size, sha256=digest, transport='connected-app')) + '\n')
            return digest
        existing = self.children(parent, path.name)
        matching = [p for p in existing if p.get('sha256Checksum') == digest and int(p.get('size', -1)) == path.stat().st_size]
        if existing and not matching:
            raise RuntimeError('Refusing to replace different remote archive bytes: ' + path.name)
        if not matching:
            matching = [self.resumable(path, parent, digest)]
        if not matching:
            raise RuntimeError('Uploaded file not visible under expected folder ID')
        item = self.verify(matching[0]['id'], digest, path.stat().st_size)
        with (self.out / 'file-id-receipts.jsonl').open('a', encoding='utf-8') as stream:
            stream.write(json.dumps(dict(name=path.name, id=item['id'], parent=parent,
                                         bytes=path.stat().st_size, sha256=digest)) + '\n')
        return digest
