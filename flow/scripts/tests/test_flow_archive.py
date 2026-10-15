"""Archive closeout checks against isolated real Git repos and local bare remotes."""
import json
import argparse
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

SCRIPTS = Path(os.environ.get('FLOW_DELIVERY_SCRIPTS', Path(__file__).resolve().parents[1]))


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='flow archive 空格 ')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / 'source'
        self.repo.mkdir()
        self.git(self.repo, 'init', '-b', 'main')
        self.configure(self.repo)
        self.save(self.repo, 'baseline.txt', 'baseline')

    def git(self, repo, *args):
        result = subprocess.run(['git', '-C', str(repo), *map(str, args)], capture_output=True,
                                encoding='utf8', errors='replace', timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def configure(self, repo):
        for key, value in [('user.name', 'Flow Test'), ('user.email', 'flow@example.invalid'),
                           ('commit.gpgsign', 'false'), ('core.autocrlf', 'false'),
                           ('core.hooksPath', str(self.root / 'no-hooks'))]:
            self.git(repo, 'config', key, value)

    def save(self, repo, filename, text):
        (repo / filename).write_text(text, encoding='utf8')
        self.git(repo, 'add', filename)
        self.git(repo, 'commit', '-m', 'manual test')
        return self.git(repo, 'rev-parse', 'HEAD')

    def remote(self):
        remote = self.root / 'remote.git'
        remote.mkdir()
        self.git(remote, 'init', '--bare', '-b', 'main')
        self.git(self.repo, 'remote', 'add', 'origin', remote)
        self.git(self.repo, 'push', 'origin', 'main')
        return remote

    def worktree(self):
        target = self.root / '需求 worktree'
        self.git(self.repo, 'worktree', 'add', '-b', 'feature/test', target)
        return target

    def check(self, action, repo=None, **values):
        args = [sys.executable, '-B', str(SCRIPTS / 'flow-archive.py'), action,
                '--repo', str(repo or self.repo)]
        for key, value in values.items():
            for item in value if isinstance(value, list) else [value]:
                args += ['--' + key.replace('_', '-'), str(item)]
        result = subprocess.run(args, capture_output=True, encoding='utf8', timeout=35)
        payload = json.loads(result.stdout)
        self.assertEqual(result.returncode, {'PASS': 0, 'FAIL': 1, 'UNVERIFIED': 2}[payload['result']], result.stderr)
        return payload

    def codes(self, result):
        return [f['code'] for f in result['findings']]

    def test_merge_uses_delivery_commit_and_live_main_not_new_archive_head(self):
        self.remote()
        target = self.worktree()
        delivery = self.save(target, '业务.txt', 'implemented')
        self.assertIn('COMMIT_NOT_PROVEN', self.codes(self.check('check-merge', commit=delivery)))
        old_tracking = self.git(self.repo, 'rev-parse', 'origin/main')
        self.git(target, 'push', 'origin', 'HEAD:main')
        # Deliberately restore a stale cache; the helper must inspect actual remote main.
        self.git(self.repo, 'update-ref', 'refs/remotes/origin/main', old_tracking)
        self.assertEqual(self.check('check-merge', commit=delivery)['result'], 'PASS')
        archive = self.save(target, '归档.txt', 'archived docs')
        self.assertEqual(self.check('check-merge', commit=delivery)['result'], 'PASS')
        self.assertEqual(self.check('check-merge', commit=archive)['result'], 'UNVERIFIED')
        self.assertEqual(self.check('check-push', branch='feature/test', commit=archive)['result'], 'UNVERIFIED')
        self.git(target, 'push', 'origin', 'HEAD:feature/test')
        self.assertEqual(self.check('check-push', branch='feature/test', commit=[delivery, archive])['result'], 'PASS')

    def test_remote_new_object_requires_fetch_and_no_silent_fetch(self):
        remote = self.remote()
        other = self.root / 'other'
        self.git(self.root, 'clone', remote, other)
        self.configure(other)
        updated = self.save(other, 'remote-only.txt', 'new remote')
        self.git(other, 'push', 'origin', 'main')
        before = self.git(self.repo, 'show-ref')
        result = self.check('check-merge', commit='HEAD')
        self.assertIn('REMOTE_OBJECT_MISSING', self.codes(result))
        self.assertEqual(self.git(self.repo, 'show-ref'), before)
        self.git(self.repo, 'fetch', 'origin', 'main')
        self.assertEqual(self.check('check-merge', commit=updated)['result'], 'PASS')

    def test_missing_and_unavailable_remote_are_not_success(self):
        self.assertIn('REMOTE_NOT_CONFIGURED', self.codes(self.check('check-merge', commit='HEAD')))
        self.remote()
        self.assertIn('REMOTE_BRANCH_MISSING', self.codes(self.check('check-push', branch='missing', commit='HEAD')))
        self.git(self.repo, 'remote', 'set-url', 'origin', self.root / 'not-present-secret')
        result = self.check('check-merge', commit='HEAD')
        self.assertIn('REMOTE_READ_FAILED', self.codes(result))
        self.assertNotIn('not-present-secret', json.dumps(result))

    def test_kb_dev_target_and_all_requested_commits_verified(self):
        self.remote()
        first = self.save(self.repo, 'kb.md', 'rule one')
        self.git(self.repo, 'push', 'origin', 'HEAD:dev')
        second = self.save(self.repo, 'kb.md', 'rule two')
        result = self.check('check-push', branch='dev', commit=[first, second])
        self.assertEqual([c['included'] for c in result['commits']], [True, False])
        self.git(self.repo, 'push', 'origin', 'HEAD:dev')
        self.assertEqual(self.check('check-push', branch='dev', commit=[first, second])['result'], 'PASS')

    def test_diverged_or_squashed_history_needs_mapping(self):
        self.remote()
        target = self.worktree()
        delivery = self.save(target, 'same.txt', 'same behavior')
        self.save(self.repo, 'same.txt', 'same behavior')
        self.git(self.repo, 'commit', '--amend', '-m', 'squashed delivery')
        self.git(self.repo, 'push', 'origin', 'main')
        self.assertIn('COMMIT_NOT_PROVEN', self.codes(self.check('check-merge', commit=delivery)))

    def test_primary_worktree_never_eligible(self):
        self.git(self.repo, 'branch', 'saved')
        result = self.check('check-cleanup', retained_ref='refs/heads/saved')
        self.assertIn('PRIMARY_WORKTREE', self.codes(result))

    def test_source_branch_and_raw_sha_not_retention(self):
        target = self.worktree()
        for ref in ['refs/heads/feature/test', self.git(target, 'rev-parse', 'HEAD')]:
            self.assertIn('RETENTION_REF_REQUIRED', self.codes(self.check('check-cleanup', target, retained_ref=ref)))

    def test_unretained_dirty_and_locked_worktree_blocked(self):
        target = self.worktree()
        self.save(target, 'archive.md', 'not retained')
        self.assertIn('HEAD_NOT_RETAINED', self.codes(self.check('check-cleanup', target, retained_ref='main')))
        self.git(self.repo, 'merge', '--ff-only', 'feature/test')
        (target / 'unknown.txt').write_text('keep', encoding='utf8')
        self.assertIn('UNSAVED_WORKSPACE', self.codes(self.check('check-cleanup', target, retained_ref='main')))
        (target / 'unknown.txt').unlink()
        (target / 'baseline.txt').write_text('changed', encoding='utf8')
        self.assertIn('UNSAVED_WORKSPACE', self.codes(self.check('check-cleanup', target, retained_ref='main')))
        self.git(target, 'add', 'baseline.txt')
        self.assertIn('UNSAVED_WORKSPACE', self.codes(self.check('check-cleanup', target, retained_ref='main')))
        self.git(target, 'restore', '--staged', 'baseline.txt')
        self.git(target, 'restore', 'baseline.txt')
        self.git(self.repo, 'worktree', 'lock', target)
        self.assertIn('WORKTREE_LOCKED_OR_PRUNABLE', self.codes(self.check('check-cleanup', target, retained_ref='main')))
        self.git(self.repo, 'worktree', 'unlock', target)

    def test_local_only_root_retained_and_nonforce_removed_by_caller(self):
        target = self.worktree()
        archive = self.save(target, '根归档.md', 'canonical archive')
        self.git(self.repo, 'merge', '--ff-only', 'feature/test')
        result = self.check('check-cleanup', target, retained_ref='refs/heads/main')
        self.assertEqual(result['result'], 'PASS')
        self.assertTrue(target.exists())  # check never removes
        self.git(self.repo, 'worktree', 'remove', target)
        self.assertFalse(target.exists())
        self.assertNotIn(str(target).replace('\\', '/'), self.git(self.repo, 'worktree', 'list', '--porcelain'))
        self.assertEqual((self.repo / '根归档.md').read_text(encoding='utf8'), 'canonical archive')
        self.assertEqual(self.git(self.repo, 'rev-parse', 'HEAD'), archive)
        self.assertEqual(self.git(self.repo, 'status', '--porcelain'), '')
        self.assertEqual(self.git(self.repo, 'remote'), '')

    def test_checks_leave_files_refs_and_worktrees_unchanged(self):
        self.remote()
        target = self.worktree()
        files = {p: p.read_bytes() for p in target.iterdir() if p.is_file()}
        refs = self.git(self.repo, 'show-ref')
        worktrees = self.git(self.repo, 'worktree', 'list', '--porcelain')
        self.assertEqual(self.check('check-cleanup', target, retained_ref='main')['result'], 'PASS')
        self.assertEqual(self.check('check-merge', target, commit='HEAD')['result'], 'PASS')
        self.assertEqual(files, {p: p.read_bytes() for p in files})
        self.assertEqual(refs, self.git(self.repo, 'show-ref'))
        self.assertEqual(worktrees, self.git(self.repo, 'worktree', 'list', '--porcelain'))

    def test_remote_timeout_is_bounded_unverified_without_retry_or_url_leak(self):
        spec = importlib.util.spec_from_file_location('archive_timeout', SCRIPTS / 'flow-archive.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        args = argparse.Namespace(action='check-merge', repo=self.repo, remote='origin', branch='main', commit=['HEAD'])
        # First three commands inspect the local repo; the fourth is the network read.
        responses = [subprocess.CompletedProcess([], 0, str(self.repo)),
                     subprocess.CompletedProcess([], 0, 'origin\n'),
                     subprocess.CompletedProcess([], 0, ''),
                     subprocess.TimeoutExpired(['git', 'ls-remote'], 30)]
        output = io.StringIO()
        with patch.object(module.argparse.ArgumentParser, 'parse_args', return_value=args), \
                patch.object(module.subprocess, 'run', side_effect=responses) as run, redirect_stdout(output):
            self.assertEqual(module.main(), 2)
        self.assertEqual(json.loads(output.getvalue())['result'], 'UNVERIFIED')
        self.assertEqual(run.call_count, 4)
        self.assertEqual(run.call_args.kwargs['timeout'], 30)
        self.assertEqual(run.call_args.kwargs['env']['GIT_TERMINAL_PROMPT'], '0')


if __name__ == '__main__':
    unittest.main()
