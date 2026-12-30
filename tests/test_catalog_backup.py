"""No network or media reads. Use the existing snapshots as metadata fixtures."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from scripts import catalog_backup as backup


class CatalogBackupTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.path = self.root / 'spotify.json'
        self.sha = 'b' * 40
        self.original = (backup.ROOT / 'catalog/backup/spotify.json').read_bytes()
        self.rows, self.matches = json.loads(self.original)['pair']
        self.path.write_bytes(self.original)

    def simulate(self):
        repo, first, second = backup.GROUPS['spotify']
        docs = {
            f'https://api.github.com/repos/{repo}/git/ref/heads/main': {'object': {'sha': self.sha}},
            f'https://raw.githubusercontent.com/{repo}/{self.sha}/{first}': self.rows,
            f'https://raw.githubusercontent.com/{repo}/{self.sha}/{second}': self.matches,
        }
        with patch.object(backup, 'read', side_effect=lambda url: json.dumps(docs[url]).encode()) as read:
            backup.snapshot('spotify', self.root)
            self.assertEqual(read.call_count, 3)

    def test_only_write_changed_pairs(self):
        self.simulate()
        self.assertEqual(self.original, self.path.read_bytes())
        self.rows[0].update(t='New title', unknown='discard')
        self.simulate()
        current = json.loads(self.path.read_bytes())
        self.assertEqual(self.sha, current['commit'])
        self.assertEqual(current['pair'][0][0]['t'], 'New title')
        self.assertNotIn('unknown', current['pair'][0][0])

    def test_loss_does_not_replace_snapshot(self):
        del self.rows[len(self.rows) // 2:]
        with self.assertRaisesRegex(ValueError, 'too few'):
            self.simulate()
        self.assertEqual(self.original, self.path.read_bytes())

    def test_untrusted_link_rejected(self):
        self.rows[0]['url'] = 'https://other.invalid/tracks/1'
        with self.assertRaisesRegex(ValueError, 'invalid row'):
            self.simulate()
        self.assertEqual(self.original, self.path.read_bytes())

    def test_outage_and_missing_data(self):
        with patch.object(backup, 'read', side_effect=TimeoutError), self.assertRaises(TimeoutError):
            backup.snapshot('spotify', self.root)
        self.assertEqual(self.original, self.path.read_bytes())
        for group in ('legacy', 'community'):
            snapshot = json.loads((backup.ROOT / f'catalog/backup/{group}.json').read_bytes())
            text, manifest = snapshot['pair']
            self.assertEqual(snapshot['group'], group)
            self.assertEqual(snapshot['schema'], 1)
            self.assertEqual(backup.community(text, manifest, group == 'legacy'), (text, manifest))
            self.assertTrue(all(backup.counts(group, snapshot['pair'])))


if __name__ == '__main__':
    unittest.main()
