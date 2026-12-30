"""Publish only the metadata used by EAC. Never follow URLs from input data."""
import argparse
import json
from pathlib import Path
import re
import sys
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
GROUPS = {
    'spotify': ('Kochan29k/spotify-anticensor-addons', 'data/merged.json', 'data/spotify-matches.json'),
    'legacy': ('Hazzz895/FckCensorData', 'README.md', 'list_v2.json'),
    'community': ('fcensor-data/FkCensorData', 'README.md', 'list_v2.json'),
}
KEY = re.compile(r'[0-9]{1,15}')
LINK = re.compile(r'https://raw\.githubusercontent\.com/(?:Hazzz895/FckCensorData|fcensor-data/FkCensorData_[0-9]+)/refs/heads/main/tracks/([0-9]{1,15})')
LIMIT = 4_000_000


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def read(url):
    request = urllib.request.Request(url, headers={'User-Agent': 'EAC-Catalog/1'})
    with urllib.request.build_opener(NoRedirect).open(request, timeout=25) as response:
        data = response.read(LIMIT + 1)
        require(response.status == 200 and response.url == url and 0 < len(data) <= LIMIT, 'invalid response')
        return data


def pick(obj, *fields):
    return {key: obj[key] for key in fields if key in obj}


def label(value):
    return isinstance(value, str) and 0 < len(value) <= 512 and '://' not in value


def labels(items):
    return isinstance(items, list) and len(items) <= 100 and all(label(item) for item in items)


def spotify(rows, matches):
    ids = set()
    for row in rows:
        hit = LINK.fullmatch(row['url'])
        require(hit and hit[1] == row['id'] and row['id'] not in ids, 'invalid row')
        require(label(row['t']) and row['a'] and labels(row['a']) and labels(row.get('v', [])),
                'invalid title or credits')
        require(type(row.get('duration_ms', 0)) is int, 'invalid duration')
        ids.add(row['id'])
    for pair in matches:
        require(re.fullmatch('[a-zA-Z0-9]{22}', pair['spotify_id']) and
                KEY.fullmatch(pair['yandex_id']) and label(pair['status']) and
                label(pair['spotify_title']) and labels(pair['artists']), 'invalid match')
    return ([pick(r, 'id', 't', 'a', 'v', 'url', 'duration_ms') for r in rows],
            [pick(m, 'spotify_id', 'spotify_title', 'artists', 'yandex_id', 'status') for m in matches])


def credits(readme, html):
    # Rebuild just the title/artist tokens understood by EACCommunityRows and
    # EACCommunityAlbums. No README narrative, artwork, markup or scripts.
    pattern = (r'href="https://music[.]yandex[.]ru/(track|album|artist)/[0-9]+">[^<]+</a>'
               if html else r'\[(?:[^|\n]|\\[|]){1,512}?\]\(https://music[.]yandex[.]ru/(track|album|artist)/[0-9]+\)')
    token = re.compile(pattern)
    sep = '</tr>' if html else '\n'
    out = []
    for line in readme.split(sep):
        if len(line) > 8192 or ('ru/album/' not in line and 'ru/track/' not in line):
            continue
        hits = list(token.finditer(line))
        if any(m[1] in ('track', 'album') for m in hits):
            out.append(' '.join(m[0] for m in hits))
    return sep.join(out)


def community(readme, manifest, html):
    sources = []
    for source in manifest['sources']:
        stores = []
        for store in source['tracksStorages']:
            template = store['urlTemplate'].removeprefix('https://')
            require(template.endswith('/tracks/%%') and
                    LINK.fullmatch('https://' + template.replace('%%', '1')), 'invalid template')
            keys = [pick(k, 'id', 'durationMs') if isinstance(k, dict) else k for k in store.get('trackIds', [])]
            keys.extend(store.get('tracks', {}).keys())
            for k in keys:
                if isinstance(k, dict):
                    require(type(k.get('durationMs', 0)) is int, 'invalid duration')
                require(KEY.fullmatch(str(k['id'] if isinstance(k, dict) else k)), 'invalid key')
            stores.append({'urlTemplate': template, 'trackIds': keys})
        albums = {k: {'volumes': [[pick(t, 'id') if isinstance(t, dict) else t for t in disc]
                                  for disc in a['volumes']]}
                  for k, a in source.get('albums', {}).items() if a.get('volumes')}
        tracks = {k: {'title': t['title'], 'artists': [pick(a, 'name') if isinstance(a, dict) else a
                                                       for a in t['artists']]}
                  for k, t in source.get('tracks', {}).items() if t.get('title') and t.get('artists')}
        for key, album in albums.items():
            require(KEY.fullmatch(key) and all(KEY.fullmatch(str(t['id'] if isinstance(t, dict) else t))
                    for disc in album['volumes'] for t in disc), 'invalid album')
        for key, track in tracks.items():
            require(KEY.fullmatch(key) and label(track['title']) and
                    labels([a['name'] if isinstance(a, dict) else a for a in track['artists']]), 'invalid credits')
        sources.append({'albums': albums, 'tracks': tracks, 'tracksStorages': stores})
    return credits(readme, html), {'sources': sources}


def counts(group, pair):
    first, second = pair
    if group == 'spotify':
        confirmed = {r['spotify_id'] for r in second if r['status'].startswith('verified_') or r['status'] == 'Подтверждено'}
        return len(first), len(confirmed)
    return (first.count('ru/track/'),
            sum(len(st['trackIds']) for g in second['sources'] for st in g['tracksStorages']),
            sum(len(g['albums']) for g in second['sources']))


def snapshot(group, output, fixtures=None):
    repo, path1, path2 = GROUPS[group]
    # Pin both files to the same commit, even if main changes mid-request.
    sha = json.loads(read(f'https://api.github.com/repos/{repo}/git/ref/heads/main'))['object']['sha']
    require(re.fullmatch('[0-9a-f]{40}', sha), 'bad commit')
    first, second = [read(f'https://raw.githubusercontent.com/{repo}/{sha}/{p}') for p in (path1, path2)]
    if fixtures:
        fixtures.mkdir(exist_ok=True, parents=True)
        (fixtures / (group + '.first')).write_bytes(first)
        (fixtures / (group + '.second')).write_bytes(second)
    pair = (spotify(json.loads(first), json.loads(second)) if group == 'spotify'
            else community(first.decode('utf-8'), json.loads(second), group == 'legacy'))
    target = output / (group + '.json')
    old = json.loads(target.read_bytes())['pair'] if target.exists() else None
    sizes = counts(group, pair)
    prior = counts(group, old) if old else (0,) * len(sizes)
    require(all(n >= max(minimum, 0.8 * before) for n, before, minimum in zip(sizes, prior, (100, 100, 1))),
            'too few records')
    if old and list(pair) == old:
        print(group, sizes, 'unchanged')
        return
    record = {'schema': 1, 'group': group, 'commit': sha, 'pair': pair}
    raw = json.dumps(record, ensure_ascii=False, separators=(',', ':'), allow_nan=False).encode()
    require(len(raw) < LIMIT, 'snapshot too big')
    tmp = target.with_suffix('.tmp')
    tmp.write_bytes(raw)
    tmp.replace(target)
    print(group, sizes, len(raw), 'bytes', sha[:10])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, default=ROOT / 'catalog/backup')
    parser.add_argument('--fixtures', type=Path, help='local comparison only, outside version control')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    failed = []
    for group in GROUPS:
        try:
            snapshot(group, args.output, args.fixtures)
        except Exception as error:
            failed.append(group)
            print(f'{group}: keeping last snapshot ({type(error).__name__})', file=sys.stderr)
    return int(bool(failed))


if __name__ == '__main__':
    sys.exit(main())
