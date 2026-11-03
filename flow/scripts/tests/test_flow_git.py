"""Real temporary Git repositories; no installed hooks or user repos are changed."""
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / 'flow/scripts/flow-git.py'
INSTALL = ROOT / 'codex/scripts/install-git-hook.py'


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


flow = load('flow_git', SCRIPT)
installer = load('flow_hook_install', INSTALL)


class FlowGitTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='flow git 测试 ')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.new_repo('business')
        self.base = flow.git(self.repo, 'rev-parse', 'HEAD')
        result = self.cli('init', '--root', self.root, '--issue', 'GLW-92995', '--title', '考勤展示优化',
                          '--slug', 'attendance-display', '--delivery-date', '20260930')
        self.change = Path(result['change_file'])
        self.expected = result['branch']

    def new_repo(self, name):
        repo = self.root / name
        repo.mkdir()
        flow.git(repo, 'init', '-b', 'main')
        flow.git(repo, 'config', 'user.name', 'Flow Test')
        flow.git(repo, 'config', 'user.email', 'flow-test@example.invalid')
        flow.git(repo, 'config', 'commit.gpgsign', 'false')
        # Neutralize ambient user/system hook paths for isolated tests, never the real user config.
        empty_hooks = self.root / 'empty-hooks'
        empty_hooks.mkdir(exist_ok=True)
        flow.git(repo, 'config', 'core.hooksPath', str(empty_hooks))
        (repo / 'a.txt').write_text('baseline\n', encoding='utf-8')
        flow.git(repo, 'add', 'a.txt')
        flow.git(repo, 'commit', '-m', 'initial manual commit')
        return repo

    def cli(self, *args, ok=True):
        result = subprocess.run([sys.executable, str(SCRIPT), *map(str, args)],
                                capture_output=True, encoding='utf-8')
        if ok:
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(result.stdout)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        return result

    def bind(self, repo=None):
        repo = repo or self.repo
        self.cli('bind', '--repo', repo, '--change', self.change)
        self.cli('create-branch', '--repo', repo, '--base', 'main')

    def test_legacy_service_branch_is_workdir_bound(self):
        legacy = self.root / '.flow/changes/legacy'
        legacy.mkdir(parents=True)
        self.cli('adopt', '--change-dir', legacy, '--repo', self.repo,
                 '--issue', 'glw-92524', '--title', '存量需求')
        service = self.new_repo('service')
        flow.git(service, 'switch', '-c', 'feature/legacy-st-local')
        self.cli('bind', '--repo', service, '--change', legacy / 'change.json', '--existing')
        self.assertEqual(flow.check_branch(service)['requirement_id'], 'glw-92524')
        self.cli('bind', '--repo', self.repo, '--change', self.change, '--existing', ok=False)
        copied = flow.read(flow.git_dir(service) / flow.CONTEXT)
        flow.write(flow.git_dir(self.repo) / flow.CONTEXT, copied)
        with self.assertRaises(ValueError):
            flow.context(self.repo)
    def message(self, value):
        path = self.root / '消息.txt'
        path.write_text(value, encoding='utf-8')
        return path

    def pending(self):
        (self.repo / 'a.txt').write_text('changed\n', encoding='utf-8')
        flow.git(self.repo, 'add', 'a.txt')

    def test_create_worktree_local_and_remote_preserves_source(self):
        self.cli('bind', '--repo', self.repo, '--adhoc', '--existing')
        before = (flow.git_dir(self.repo) / flow.CONTEXT).read_bytes()
        (self.repo / 'a.txt').write_text('uncommitted source work', encoding='utf-8')
        for index, base in enumerate(('main', 'origin/main')):
            repo = self.repo if index == 0 else self.new_repo('remote-source')
            if index:
                flow.git(repo, 'fetch', str(self.repo), 'main')
                flow.git(repo, 'update-ref', 'refs/remotes/origin/main', self.base)
            target = self.root / ('新 worktree ' + str(index))
            result = self.cli('create-worktree', '--repo', repo, '--change', self.change,
                              '--path', target, '--base', base)
            try:
                self.assertEqual(result['branch'], self.expected)
                self.assertEqual(flow.git(target, 'rev-parse', 'HEAD'), self.base)
                self.assertEqual(flow.check_branch(target)['requirement_id'], 'glw-92995')
                self.assertNotEqual(flow.git_dir(repo), flow.git_dir(target))
                self.assertEqual(flow.branch(repo), 'main')
                self.assertEqual(flow.git(target, 'for-each-ref', '--format=%(upstream)',
                                          'refs/heads/' + self.expected), '')
                self.assertEqual((target / 'a.txt').read_text(), 'baseline\n')
                self.cli('check-commit', '--repo', target,
                         '--message-file', self.message('glw-92995 docs 更新工作目录验证'))
                self.cli('check-commit', '--repo', target,
                         '--message-file', self.message('glw-1 docs 错误编号'), ok=False)
            finally:
                flow.git(repo, 'worktree', 'remove', str(target))
        self.assertEqual((flow.git_dir(self.repo) / flow.CONTEXT).read_bytes(), before)
        self.assertEqual((self.repo / 'a.txt').read_text(), 'uncommitted source work')

    def test_create_worktree_rejects_invalid_inputs_without_mutation(self):
        target = self.root / 'destination'
        args = ('create-worktree', '--repo', self.repo, '--change', self.change, '--path', target)
        before = flow.git(self.repo, 'worktree', 'list', '--porcelain')
        self.cli(*args, '--base', 'origin/missing', ok=False)
        self.assertFalse(target.exists())
        flow.git(self.repo, 'update-ref', 'refs/remotes/main', self.base)
        self.cli(*args, '--base', 'main', ok=False)
        self.assertFalse(target.exists())
        flow.git(self.repo, 'update-ref', '-d', 'refs/remotes/main')
        target.mkdir()
        marker = target / 'user.txt'
        marker.write_text('preserve')
        self.cli(*args, '--base', 'main', ok=False)
        self.assertEqual(marker.read_text(), 'preserve')
        target = self.root / 'unused'
        flow.git(self.repo, 'branch', self.expected)
        self.cli('create-worktree', '--repo', self.repo, '--change', self.change,
                 '--path', target, '--base', 'main', ok=False)
        self.assertFalse(target.exists())
        self.assertEqual(flow.git(self.repo, 'worktree', 'list', '--porcelain'), before)
        self.assertEqual(flow.branch(self.repo), 'main')

    def test_worktree_hook_does_not_impose_feature_binding(self):
        self.cli('bind', '--repo', self.repo, '--adhoc', '--existing')
        payload = {'cwd': str(self.repo), 'tool_input': {'cmd':
                   'git worktree add -b feature/example ../example origin/main'}}
        self.assertEqual(flow.hook(payload), {})
        payload['tool_input']['cmd'] = 'python flow-git.py create-worktree --repo REPO --change CHANGE --path DEST --base origin/main'
        self.assertEqual(flow.hook(payload), {})

    def test_identity_and_no_overwrite(self):
        self.assertEqual(flow.metadata(self.change)['requirement_id'], 'glw-92995')
        self.assertEqual(self.change.parent.name, 'attendance-display-20260930')
        self.cli('init', '--root', self.root, '--issue', 'glw-1', '--title', '另一个需求',
                 '--slug', 'attendance-display', '--delivery-date', '20260930', ok=False)
        for value in ('20260230', '2026-09-30', '202609'):
            self.cli('init', '--root', self.root, '--issue', 'glw-1', '--title', '需求',
                     '--slug', 'another', '--delivery-date', value, ok=False)
        self.cli('init', '--root', self.root, '--title', '需求', '--slug', 'another',
                 '--delivery-date', '20260930', ok=False)

    def test_message_types_and_chinese(self):
        ctx = {'requirement_id': 'glw-92995'}
        for kind in flow.TYPES:
            flow.validate_message('glw-92995 ' + kind + ' 更新 API 契约\n\n说明影响范围', ctx)
        for value in ('glw-2 fix 修复问题', 'GLW-92995 fix 修复问题', 'glw-92995 fix: 修复问题',
                      'glw-92995 other 修复问题', 'glw-92995 fix English only', 'glw-92995 fix | 修复',
                      'glw-92995 fix  修复', 'glw-92995 fix 修复\n\nEnglish body'):
            with self.subTest(value=value), self.assertRaises(ValueError):
                flow.validate_message(value, ctx)

    def test_branch_before_commit_and_no_upstream(self):
        self.cli('bind', '--repo', self.repo, '--change', self.change)
        self.pending()
        before = flow.git(self.repo, 'rev-parse', 'HEAD')
        self.cli('commit', '--repo', self.repo, '--message-file', self.message('glw-92995 fix 修复'), ok=False)
        self.cli('create-branch', '--repo', self.repo, '--base', 'main', ok=False)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), before)

    def test_git_root_initial_identity_only(self):
        data = self.cli('init', '--root', self.repo, '--issue', 'glw-123', '--title', '根仓需求',
                        '--slug', 'root-change', '--delivery-date', '20260930')
        self.cli('bind', '--repo', self.repo, '--change', data['change_file'])
        extra = self.repo / 'unrelated.txt'
        extra.write_text('user work', encoding='utf-8')
        self.cli('create-branch', '--repo', self.repo, '--base', 'main', ok=False)
        extra.unlink()
        self.cli('create-branch', '--repo', self.repo, '--base', 'main')
        self.assertEqual(flow.branch(self.repo), data['branch'])

    def test_switch_existing_bound_branch_preserves_history(self):
        self.bind()
        flow.git(self.repo, 'commit', '--allow-empty', '-m', 'existing feature work')
        expected_head = flow.git(self.repo, 'rev-parse', 'HEAD')
        flow.git(self.repo, 'switch', 'main')
        result = self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected)
        self.assertEqual(result['branch'], self.expected)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), expected_head)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'main'), self.base)
        self.cli('check-branch', '--repo', self.repo)
        command = 'python flow-git.py switch-branch --repo . --branch ' + self.expected
        self.assertEqual(flow.hook({'cwd': str(self.repo), 'tool_input': {'cmd': command}}), {})

    def test_switch_rejects_wrong_missing_or_stale_binding(self):
        self.cli('bind', '--repo', self.repo, '--change', self.change)
        self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected, ok=False)
        self.assertEqual(flow.branch(self.repo), 'main')
        self.cli('create-branch', '--repo', self.repo, '--base', 'main')
        flow.git(self.repo, 'switch', 'main')
        self.cli('switch-branch', '--repo', self.repo, '--branch', 'main', ok=False)
        data = flow.read(self.change)
        data['requirement_id'] = 'glw-123'
        flow.write(self.change, data)
        self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected, ok=False)
        self.assertEqual(flow.branch(self.repo), 'main')

    def test_switch_preserves_dirty_work_and_in_progress_operations(self):
        self.bind()
        flow.git(self.repo, 'switch', 'main')
        for staged in (False, True):
            (self.repo / 'a.txt').write_text('user changes\n', encoding='utf-8')
            if staged:
                flow.git(self.repo, 'add', 'a.txt')
            self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected, ok=False)
            self.assertEqual(flow.branch(self.repo), 'main')
            self.assertEqual((self.repo / 'a.txt').read_text(), 'user changes\n')
        flow.git(self.repo, 'restore', '--staged', 'a.txt')
        flow.git(self.repo, 'restore', 'a.txt')
        merge_head = flow.git_dir(self.repo) / 'MERGE_HEAD'
        merge_head.write_text(self.base + '\n', encoding='utf-8')
        self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected, ok=False)
        self.assertTrue(merge_head.exists())
        self.assertEqual(flow.branch(self.repo), 'main')

    def test_switch_preserves_untracked_evidence_same_and_different_heads(self):
        self.bind()
        flow.git(self.repo, 'switch', 'main')
        evidence = self.repo / 'changes/attendance-display/evidence/result.bin'
        evidence.parent.mkdir(parents=True)
        content = b'original evidence\x00\xff\n'
        evidence.write_bytes(content)
        self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected)
        self.assertEqual(evidence.read_bytes(), content)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), self.base)
        (self.repo / 'feature.txt').write_text('feature', encoding='utf-8')
        flow.git(self.repo, 'add', 'feature.txt')
        flow.git(self.repo, 'commit', '-m', 'feature change')
        expected_head = flow.git(self.repo, 'rev-parse', 'HEAD')
        flow.git(self.repo, 'switch', 'main')
        self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected)
        self.assertEqual(evidence.read_bytes(), content)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), expected_head)
        self.assertEqual(flow.git(self.repo, 'diff', '--cached', '--name-only'), '')

    def test_switch_rejects_untracked_and_ignored_file_collisions(self):
        self.bind()
        collision = self.repo / 'collision.txt'
        collision.write_text('tracked on feature', encoding='utf-8')
        flow.git(self.repo, 'add', 'collision.txt')
        flow.git(self.repo, 'commit', '-m', 'feature file')
        flow.git(self.repo, 'switch', 'main')
        for ignored in (False, True):
            with self.subTest(ignored=ignored):
                if ignored:
                    (flow.git_dir(self.repo) / 'info/exclude').write_text('collision.txt\n', encoding='utf-8')
                collision.write_text('precious local evidence', encoding='utf-8')
                self.cli('switch-branch', '--repo', self.repo, '--branch', self.expected, ok=False)
                self.assertEqual(flow.branch(self.repo), 'main')
                self.assertEqual(collision.read_text(), 'precious local evidence')

    def stage_resource(self, relative, content):
        path = self.repo / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content if isinstance(content, bytes) else content.encode('utf-8'))
        flow.git(self.repo, 'add', '--', relative)
        return path

    def test_commit_rejects_runtime_without_mutating_index_or_work(self):
        self.bind()
        relative = '.runtime/local-output.json'
        path = self.stage_resource(relative, '{"result":"local-only"}')
        index = flow.git(self.repo, 'diff', '--cached', '--raw', '-z')
        for action in ('check-commit', 'commit'):
            result = self.cli(action, '--repo', self.repo, '--message-file', self.message('glw-92995 test 验证暂存边界'),
                              '--allow-file', relative, ok=False)
            self.assertIn(relative, result.stderr)
            self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), self.base)
            self.assertEqual(flow.git(self.repo, 'diff', '--cached', '--raw', '-z'), index)
            self.assertEqual(path.read_text(), '{"result":"local-only"}')

    def test_commit_rejects_local_flow_config_even_when_explicitly_allowed(self):
        self.bind()
        relative = '.flow/config.yaml'
        path = self.stage_resource(relative, 'project:\n  role: executor\n')
        path.write_text('local configuration retained', encoding='utf-8')
        index = flow.git(self.repo, 'diff', '--cached', '--raw', '-z')
        message = self.message('glw-92995 chore 检查本地编排目录')
        for kind in ('flow', 'adhoc'):
            if kind == 'adhoc':
                self.cli('bind', '--repo', self.repo, '--adhoc', '--existing',
                         '--issue', 'glw-92995', '--replace')
            for action in ('check-commit', 'commit'):
                with self.subTest(kind=kind, action=action):
                    result = self.cli(action, '--repo', self.repo, '--message-file', message,
                                      '--allow-file', relative, ok=False)
                    self.assertIn(relative, result.stderr)
                    self.assertIn('本地编排资料', result.stderr)
                    self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), self.base)
                    self.assertEqual(flow.git(self.repo, 'diff', '--cached', '--raw', '-z'), index)
                    self.assertEqual(path.read_text(), 'local configuration retained')

    def test_commit_rejects_tracked_flow_changes_and_allows_untracking_without_data_loss(self):
        self.bind()
        relative = '.flow/config.yaml'
        path = self.stage_resource(relative, 'old local configuration')
        flow.git(self.repo, 'commit', '-m', 'historical manual configuration')
        head = flow.git(self.repo, 'rev-parse', 'HEAD')
        self.stage_resource(relative, 'current local configuration')
        for action in ('check-commit', 'commit'):
            self.cli(action, '--repo', self.repo,
                     '--message-file', self.message('glw-92995 chore 检查已跟踪编排资料'), ok=False)
            self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), head)
        # Keep the latest local data while replacing the staged modification with a deletion.
        flow.git(self.repo, 'restore', '--staged', '--', relative)
        flow.git(self.repo, 'rm', '--cached', '--', relative)
        result = self.cli('commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 chore 移出本地编排资料'))
        self.assertEqual(result['file_check']['files'][0]['status'], 'D')
        self.assertEqual(flow.git(self.repo, 'ls-tree', '-r', '--name-only', 'HEAD', '--', '.flow'), '')
        self.assertEqual(path.read_text(), 'current local configuration')

    def test_commit_rejects_rename_into_flow_but_allows_moving_out(self):
        self.bind()
        self.stage_resource('configuration.yaml', 'example')
        flow.git(self.repo, 'commit', '-m', 'manual baseline')
        (self.repo / '.flow').mkdir()
        flow.git(self.repo, 'mv', 'configuration.yaml', '.flow/config.yaml')
        result = self.cli('commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 chore 检查移动边界'), ok=False)
        self.assertIn('.flow/config.yaml', result.stderr)
        # Simulate an existing manual commit, then verify cleanup of that cumulative change.
        flow.git(self.repo, 'commit', '-m', 'historical manual move')
        flow.git(self.repo, 'mv', '.flow/config.yaml', 'configuration.yaml')
        self.cli('commit', '--repo', self.repo,
                 '--message-file', self.message('glw-92995 chore 清理错误目录归属'))
        self.assertEqual(flow.git(self.repo, 'ls-tree', '-r', '--name-only', 'HEAD', '--', '.flow'), '')
        self.assertEqual((self.repo / 'configuration.yaml').read_text(), 'example')

    def test_commit_keeps_flow_source_and_nested_fixtures_and_unstaged_metadata(self):
        self.bind()
        local = self.repo / '.flow/config.yaml'
        local.parent.mkdir()
        local.write_text('local metadata', encoding='utf-8')
        paths = ['flow/templates/example.yaml', 'src/test/resources/.flow/config.yaml', '.flow-example/input.txt']
        for relative in paths:
            self.stage_resource(relative, 'necessary source or fixture')
        result = self.cli('commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 test 保留源码与必要夹具'))
        self.assertEqual({f['path'] for f in result['file_check']['files']}, set(paths))
        self.assertEqual(local.read_text(), 'local metadata')
        self.assertEqual(flow.git(self.repo, 'ls-tree', '-r', '--name-only', 'HEAD', '--', '.flow'), '')

    def test_commit_rejects_flow_gitlink_and_case_variants(self):
        self.bind()
        flow.git(self.repo, 'update-index', '--add', '--cacheinfo', '160000,' + '1' * 40 + ',.flow')
        message = self.message('glw-92995 chore 检查目录替代形式')
        self.cli('commit', '--repo', self.repo, '--message-file', message, ok=False)
        flow.git(self.repo, 'restore', '--staged', '--', '.flow')
        self.stage_resource('.FLOW/config.yaml', 'case variant')
        self.cli('check-commit', '--repo', self.repo, '--message-file', message, ok=False)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), self.base)

    def test_local_flow_exclude_prevents_accidental_staging_and_force_add_still_blocks(self):
        self.bind()
        exclude = Path(flow.git(self.repo, 'rev-parse', '--git-path', 'info/exclude'))
        if not exclude.is_absolute():
            exclude = self.repo / exclude
        before = exclude.read_text(encoding='utf-8')
        exclude.write_text(before + '\n/.flow/\n', encoding='utf-8')
        local = self.repo / '.flow/config.yaml'
        local.parent.mkdir()
        local.write_text('local configuration', encoding='utf-8')
        self.pending()
        flow.git(self.repo, 'add', '--all')
        self.assertEqual(flow.git(self.repo, 'diff', '--cached', '--name-only'), 'a.txt')
        self.assertFalse((self.repo / '.gitignore').exists())
        self.assertTrue(exclude.read_text(encoding='utf-8').startswith(before))
        flow.git(self.repo, 'add', '--force', '--', '.flow/config.yaml')
        self.cli('commit', '--repo', self.repo,
                 '--message-file', self.message('glw-92995 chore 检查忽略后的强制暂存'), ok=False)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), self.base)
        self.assertEqual(local.read_text(), 'local configuration')

    def test_commit_rejects_bound_root_runtime_but_not_test_directory_names(self):
        self.bind()
        local_change = self.repo / '.flow/changes' / self.change.parent.name / 'change.json'
        flow.write(local_change, flow.read(self.change))
        self.cli('bind', '--repo', self.repo, '--change', local_change, '--replace')
        relative = local_change.parent.relative_to(self.repo).as_posix() + '/.runtime/output.txt'
        self.stage_resource(relative, 'temporary')
        result = self.cli('check-commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 docs 检查根产物'), ok=False)
        self.assertIn(relative, result.stderr)
        flow.git(self.repo, 'restore', '--staged', '--', relative)
        fixture = 'src/test/resources/.runtime/input.json'
        self.stage_resource(fixture, '{}')
        result = self.cli('check-commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 test 检查必要夹具'))
        self.assertEqual(result['status'], 'PASS')

    def test_commit_allows_runtime_and_excluded_file_deletions(self):
        self.bind()
        paths = ['.runtime/old.json', 'scripts/release-helper.ps1']
        for path in paths:
            self.stage_resource(path, 'old content')
        # Existing manual Git remains unaffected; the Agent entry can commit the cleanup.
        flow.git(self.repo, 'commit', '-m', 'manual historical artifacts')
        for path in paths:
            (self.repo / path).unlink()
        flow.git(self.repo, 'add', '--', *paths)
        result = self.cli('commit', '--repo', self.repo, '--exclude-file', paths[1],
                          '--message-file', self.message('glw-92995 chore 清理历史辅助产物'))
        self.assertEqual({f['status'] for f in result['file_check']['files']}, {'D'})
        self.assertEqual(flow.git(self.repo, 'ls-tree', '-r', '--name-only', 'HEAD', '--', *paths), '')

    def test_commit_exact_scope_and_exclusion_with_unicode_and_spaces(self):
        self.bind()
        self.pending()
        relative = 'notes/[范围] 确认.md'
        self.stage_resource(relative, '明确的本次说明')
        message = self.message('glw-92995 docs 核对提交范围')
        result = self.cli('commit', '--repo', self.repo, '--message-file', message,
                          '--allow-file', 'a.txt', ok=False)
        self.assertIn(relative, result.stderr)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), self.base)
        result = self.cli('commit', '--repo', self.repo, '--message-file', message,
                          '--exclude-file', relative, ok=False)
        self.assertIn(relative, result.stderr)
        result = self.cli('commit', '--repo', self.repo, '--message-file', message,
                          '--allow-file', 'a.txt', '--allow-file', relative.replace('/', '\\'))
        self.assertEqual({f['path'] for f in result['file_check']['files']}, {'a.txt', relative})

    def test_commit_resource_warnings_use_index_objects_and_do_not_block(self):
        self.bind()
        relative = 'src/test/resources/fixture.json'
        staged = json.dumps({'representative': 'x' * 70000})
        path = self.stage_resource(relative, staged)
        self.stage_resource('src/test/resources/template.xlsx', b'PK\x00\xff' * 32)
        self.stage_resource('scripts/release-helper.ps1', 'Write-Output "example"')
        path.write_text('{}', encoding='utf-8')  # Disk cleanup must not hide the staged snapshot.
        result = self.cli('commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 test 验证资源审核提示'))
        report = result['file_check']
        self.assertEqual({w['code'] for w in report['warnings']},
                         {'JSON_RESOURCE_REVIEW', 'BINARY_RESOURCE_REVIEW', 'SCRIPT_PURPOSE_REVIEW'})
        self.assertEqual(next(f['bytes'] for f in report['files'] if f['path'] == relative), len(staged.encode()))
        self.assertEqual(flow.git(self.repo, 'show', 'HEAD:' + relative), staged)
        self.assertEqual(path.read_text(), '{}')
        self.assertEqual(report['semantic_review'], 'required')

    def test_commit_warns_for_small_json_fixture_and_ignores_unstaged_runtime(self):
        self.bind()
        self.stage_resource('src/test/resources/minimal.json', '{}')
        runtime = self.repo / '.runtime/run.log'
        runtime.parent.mkdir()
        runtime.write_text('not staged', encoding='utf-8')
        result = self.cli('commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 test 保留最小测试输入'))
        self.assertEqual([w['code'] for w in result['file_check']['warnings']], ['JSON_RESOURCE_REVIEW'])
        self.assertEqual(runtime.read_text(), 'not staged')
        self.assertEqual(flow.git(self.repo, 'ls-tree', '-r', '--name-only', 'HEAD', '--', '.runtime'), '')

    def test_commit_scope_rejects_non_relative_paths_without_mutation(self):
        self.bind()
        self.pending()
        for path in ('../a.txt', '/a.txt', 'C:/a.txt', 'src/', './a.txt'):
            with self.subTest(path=path):
                self.cli('check-commit', '--repo', self.repo, '--allow-file', path,
                         '--message-file', self.message('glw-92995 test 检查精确路径'), ok=False)
        self.assertEqual(flow.git(self.repo, 'rev-parse', 'HEAD'), self.base)
        self.assertEqual(flow.git(self.repo, 'diff', '--cached', '--name-only'), 'a.txt')

    def test_commit_keeps_gitlink_compatible_without_fetching_objects(self):
        self.bind()
        flow.git(self.repo, 'update-index', '--add', '--cacheinfo', '160000,' + '1' * 40 + ',modules/example')
        result = self.cli('commit', '--repo', self.repo,
                          '--message-file', self.message('glw-92995 build 更新模块引用'))
        self.assertIsNone(result['file_check']['files'][0]['bytes'])
        self.assertIn('160000', flow.git(self.repo, 'ls-tree', 'HEAD', '--', 'modules/example'))

    def test_commit_audit_manual_unaffected(self):
        self.bind()
        self.assertEqual(flow.git(self.repo, 'for-each-ref', '--format=%(upstream)', 'refs/heads/' + self.expected), '')
        self.pending()
        self.cli('commit', '--repo', self.repo, '--message-file', self.message('glw-92995 fix 修复 API\n\n中文说明'))
        flow.git(self.repo, 'commit', '--allow-empty', '-m', 'temporary manual commit')
        result = self.cli('audit', '--repo', self.repo, '--base', self.base)
        self.assertEqual((result['agent_pass'], result['agent_fail'], result['unclassified']), (1, 0, 1))
        self.assertEqual(result['findings'][0]['level'], 'WARN')

    def test_same_identity_multiple_repos(self):
        self.bind()
        other = self.new_repo('tests')
        self.bind(other)
        self.assertEqual(flow.context(self.repo)['requirement_id'], flow.context(other)['requirement_id'])

    def test_worktree_isolation(self):
        self.bind()
        other = self.root / 'worktree'
        flow.git(self.repo, 'worktree', 'add', '-b', 'temporary', str(other), 'main')
        try:
            self.cli('bind', '--repo', other, '--adhoc', '--existing')
            self.assertNotEqual(flow.git_dir(other), flow.git_dir(self.repo))
            self.assertIsNone(flow.context(other)['requirement_id'])
            self.assertEqual(flow.context(self.repo)['requirement_id'], 'glw-92995')
        finally:
            flow.git(self.repo, 'worktree', 'remove', str(other))

    def test_adhoc_and_rebinding(self):
        self.cli('bind', '--repo', self.repo, '--adhoc', '--existing')
        self.pending()
        self.cli('commit', '--repo', self.repo, '--message-file', self.message('chore 更新配置'))
        self.cli('bind', '--repo', self.repo, '--change', self.change, ok=False)
        self.cli('bind', '--repo', self.repo, '--change', self.change, '--replace')
        self.cli('bind', '--repo', self.repo, '--change', self.change, '--issue', 'glw-2', ok=False)

    def test_bugfix_naming(self):
        self.cli('bind', '--repo', self.repo, '--adhoc', '--branch', 'bugfix/fix-display-20260916')
        self.cli('create-branch', '--repo', self.repo, '--base', 'main')
        self.assertEqual(flow.branch(self.repo), 'bugfix/fix-display-20260916')
        self.cli('bind', '--repo', self.repo, '--adhoc', '--branch', 'bugfix/bad-20260230', '--replace', ok=False)

    def test_flow_bugfix_lifecycle(self):
        result = self.cli('init', '--root', self.root, '--issue', 'glw-94002', '--title', '下拉框修复',
                          '--slug', 'dropdown-extend-consistency', '--delivery-date', '20261030',
                          '--branch-prefix', 'bugfix')
        change = Path(result['change_file'])
        self.assertEqual(result['branch'], 'bugfix/dropdown-extend-consistency-20261030')
        self.assertFalse(flow.metadata(change)['legacy'])
        target = self.root / 'bugfix-worktree'
        self.cli('create-worktree', '--repo', self.repo, '--change', change, '--path', target, '--base', 'main')
        self.cli('check-branch', '--repo', target)
        (target / 'a.txt').write_text('fixed\n', encoding='utf-8')
        flow.git(target, 'add', 'a.txt')
        self.cli('commit', '--repo', target, '--message-file', self.message('glw-94002 fix 修复下拉框属性'))
        self.cli('audit', '--repo', target, '--base', self.base, '--target', 'HEAD')
        # A valid prefix cannot change an already-bound requirement identity.
        data = flow.read(change)
        data['branch'] = data['branch'].replace('bugfix/', 'feature/')
        flow.write(change, data)
        self.cli('check-branch', '--repo', target, ok=False)
        flow.git(self.repo, 'worktree', 'remove', str(target))

    def test_flow_bugfix_existing_metadata_and_invalid_branches(self):
        # Previously written bugfix metadata can bind without marking a new requirement legacy.
        data = flow.read(self.change)
        data['branch'] = self.expected.replace('feature/', 'bugfix/')
        flow.write(self.change, data)
        self.cli('bind', '--repo', self.repo, '--change', self.change)
        self.cli('create-branch', '--repo', self.repo, '--base', 'main')
        self.cli('check-branch', '--repo', self.repo)
        for invalid in ('bufgix/attendance-display-20260930', 'release/attendance-display-20260930',
                        'bugfix/other-20260930', 'bugfix/attendance-display-20261030'):
            with self.subTest(branch=invalid):
                flow.write(self.change, dict(data, branch=invalid))
                self.cli('check-branch', '--repo', self.repo, ok=False)
        flow.write(self.change, data)
        self.cli('init', '--root', self.root, '--issue', 'glw-92995', '--title', '考勤展示优化',
                 '--slug', 'attendance-display', '--delivery-date', '20260930', ok=False)
        self.assertEqual(flow.read(self.change), data)

    def test_legacy_exception_is_scoped(self):
        directory = self.root / '.flow/changes/old-name'
        directory.mkdir()
        flow.git(self.repo, 'switch', '-c', 'GLW-92995')
        self.cli('adopt', '--change-dir', directory, '--repo', self.repo, '--issue', 'glw-92995', '--title', '旧需求')
        self.cli('bind', '--repo', self.repo, '--change', directory / 'change.json')
        self.cli('check-branch', '--repo', self.repo)
        self.assertTrue(flow.context(self.repo)['legacy'])
        self.cli('bind', '--repo', self.repo, '--change', self.change, '--replace')
        self.cli('check-branch', '--repo', self.repo, ok=False)

    def test_metadata_drift_rejected(self):
        self.bind()
        data = flow.read(self.change)
        data['requirement_id'] = 'glw-2'
        flow.write(self.change, data)
        self.cli('check-branch', '--repo', self.repo, ok=False)

    def test_hook_supported_calls(self):
        self.bind()
        for command in ('git commit -m "wrong"', 'git -C . commit -F message.txt',
                        'git -c x=y commit -m wrong', 'git commit --no-edit',
                        'python flow-git.py check-branch; git commit -m wrong'):
            with self.subTest(command=command):
                result = flow.hook({'cwd': str(self.repo), 'tool_input': {'command': command}})
                self.assertEqual(result['hookSpecificOutput']['permissionDecision'], 'deny')
        for command in ('git status --short', 'git branch --show-current', 'git add a.txt',
                        'git switch --create release/261010-zhsh-fengj',
                        'git worktree add -b release/example ../release main',
                        'git worktree add ../existing release/existing',
                        'git cherry-pick abc123', 'git cherry-pick --continue',
                        'git cherry-pick --abort', 'git merge --abort',
                        'git rebase --continue', 'git rebase --abort',
                        'git revert --continue', 'git revert --abort',
                        'git -c core.editor=true cherry-pick --continue',
                        'python flow-git.py commit --repo . --message-file message.txt', 'git push -u origin HEAD'):
            self.assertEqual(flow.hook({'cwd': str(self.repo), 'tool_input': {'cmd': command}}), {})

    def test_hook_scopes_and_cwd(self):
        self.assertEqual(flow.hook({'cwd': str(self.repo), 'tool_input': {'cmd': 'git commit -m temporary'}}), {})
        self.bind()
        for inputs in ({'cmd': 'git commit -m wrong', 'workdir': str(self.repo)},
                       {'cmd': 'git -C "' + str(self.repo) + '" commit -m wrong'},
                       {'command': 'Set-Location -LiteralPath "' + str(self.repo) + '"; git commit -m wrong'}):
            result = flow.hook({'cwd': str(self.root), 'tool_input': inputs})
            self.assertEqual(result['hookSpecificOutput']['permissionDecision'], 'deny')

    def test_optin_root_without_git(self):
        (self.root / '.flow/config.yaml').write_text('conventions:\n  agent_git: "flow-v1"\n', encoding='utf-8')
        self.assertTrue(flow.managed(self.repo))
        result = flow.hook({'cwd': str(self.repo), 'tool_input': {'command': 'git commit -m bad'}})
        self.assertEqual(result['hookSpecificOutput']['permissionDecision'], 'deny')

    def test_explicit_unmanaged_target_from_managed_cwd(self):
        self.bind()
        other = self.new_repo('unmanaged')
        result = flow.hook({'cwd': str(self.repo), 'tool_input': {'cmd': 'git -C "' + str(other) + '" commit -m temporary'}})
        self.assertEqual(result, {})

    def test_install_idempotent_preserves_and_remove(self):
        import tomllib
        home = self.root / 'codex-home'
        home.mkdir()
        config = home / 'config.toml'
        original = '[hooks]\n# existing GPT-6 guard\n[[hooks.UserPromptSubmit]]\n[[hooks.UserPromptSubmit.hooks]]\ntype = "mcp_tool"\nserver = "gpt6_guard"\n[hooks.state.old]\nenabled = false\ntrusted_hash = "preserve"\n'
        config.write_text(original, encoding='utf-8')
        installer.update(home, SCRIPT, sys.executable)
        first = config.read_bytes()
        self.assertFalse((home / 'hooks.json').exists())
        self.assertFalse(installer.update(home, SCRIPT, sys.executable)['changed'])
        self.assertEqual(first, config.read_bytes())
        current = tomllib.loads(config.read_text())
        self.assertEqual(current['hooks']['state']['old'], {'enabled': False, 'trusted_hash': 'preserve'})
        installer.update(home, remove=True)
        self.assertEqual(config.read_text(), original)

    def test_migrate_legacy_flow_only_and_preserve_other_json(self):
        home = self.root / 'legacy-home'
        home.mkdir()
        original = {'hooks': {'PreToolUse': [{'hooks': [{'statusMessage': installer.MARKER}]}]}}
        flow.write(home / 'hooks.json', original)
        installer.update(home, SCRIPT, sys.executable)
        self.assertFalse((home / 'hooks.json').exists())
        self.assertEqual(flow.read(home / 'hooks.json.before-flow-inline'), original)
        first = (home / 'config.toml').read_bytes()
        other = {'hooks': {'UserPromptSubmit': [{'hooks': [{'type': 'mcp_tool', 'server': 'other'}]}]}}
        flow.write(home / 'hooks.json', other)
        with self.assertRaisesRegex(ValueError, 'non-Flow'):
            installer.update(home, SCRIPT, sys.executable)
        self.assertEqual((home / 'config.toml').read_bytes(), first)
        self.assertEqual(flow.read(home / 'hooks.json'), other)
        installer.update(home, remove=True)
        self.assertEqual(flow.read(home / 'hooks.json'), other)

    @unittest.skipUnless(sys.platform == 'win32', 'Windows command hook')
    def test_installed_windows_command_real_execution(self):
        self.bind()
        home = self.root / 'codex-home'
        installer.update(home, SCRIPT, sys.executable)
        import tomllib
        command = tomllib.loads((home / 'config.toml').read_text(encoding='utf-8'))['hooks']['PreToolUse'][0]['hooks'][0]['commandWindows']
        result = subprocess.run(command, input=json.dumps({'cwd': str(self.repo), 'tool_input': {'command': 'git commit -m bad'}}),
                                capture_output=True, encoding='utf-8')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)['hookSpecificOutput']['permissionDecision'], 'deny')
        result = subprocess.run(command, input=json.dumps({'cwd': str(self.repo), 'tool_input': {
            'command': 'git worktree add -b feature/example ../example origin/main'}}),
            capture_output=True, encoding='utf-8')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), {})

    def test_release_cherry_pick_conflict_continue_and_abort(self):
        self.bind()
        source_context = (flow.git_dir(self.repo) / flow.CONTEXT).read_bytes()
        (self.repo / 'a.txt').write_text('feature change\n', encoding='utf-8')
        flow.git(self.repo, 'add', 'a.txt')
        picked = self.cli('commit', '--repo', self.repo, '--message-file',
                          self.message('glw-92995 fix 修复业务规则'))['commit']
        (self.repo / 'unrelated.txt').write_text('keep me', encoding='utf-8')
        target = self.root / 'release checkout'
        # Real commands pass through the decision function before execution.
        def run(repo, *args):
            command = subprocess.list2cmdline(['git', *map(str, args)])
            self.assertEqual(flow.hook({'cwd': str(repo), 'tool_input': {'cmd': command}}), {})
            return flow.git(repo, *args)
        run(self.repo, 'worktree', 'add', '-b', 'release/integration', str(target), 'main')
        try:
            # The root config makes the release checkout managed, with no feature binding.
            (self.root / '.flow/config.yaml').write_text('conventions:\n  agent_git: flow-v1\n', encoding='utf-8')
            self.assertTrue(flow.managed(target))
            (target / 'a.txt').write_text('release change\n', encoding='utf-8')
            flow.git(target, 'add', 'a.txt')
            self.cli('bind', '--repo', target, '--adhoc', '--existing')
            self.cli('commit', '--repo', target, '--message-file', self.message('fix 修复发布配置'))
            baseline = flow.git(target, 'rev-parse', 'HEAD')
            with self.assertRaises(ValueError):
                run(target, 'cherry-pick', picked)
            self.assertTrue((flow.git_dir(target) / 'CHERRY_PICK_HEAD').exists())
            run(target, 'cherry-pick', '--abort')
            self.assertEqual(flow.git(target, 'rev-parse', 'HEAD'), baseline)
            self.assertEqual((target / 'a.txt').read_text(), 'release change\n')
            with self.assertRaises(ValueError):
                run(target, 'cherry-pick', picked)
            (target / 'a.txt').write_text('resolved change\n', encoding='utf-8')
            run(target, 'add', 'a.txt')
            self.assertEqual(flow.hook({'cwd': str(target), 'tool_input': {'cmd': 'git commit --no-edit'}}), {})
            self.assertEqual(flow.hook({'cwd': str(target), 'tool_input': {'cmd': 'git commit -m wrong'}})
                             ['hookSpecificOutput']['permissionDecision'], 'deny')
            run(target, '-c', 'core.editor=true', 'cherry-pick', '--continue')
            self.assertEqual(flow.git(target, 'show', '-s', '--format=%s'), 'glw-92995 fix 修复业务规则')
            self.assertFalse((flow.git_dir(target) / 'CHERRY_PICK_HEAD').exists())
            self.assertEqual(flow.hook({'cwd': str(target), 'tool_input': {'cmd': 'git commit --no-edit'}})
                             ['hookSpecificOutput']['permissionDecision'], 'deny')
            self.assertEqual((flow.git_dir(self.repo) / flow.CONTEXT).read_bytes(), source_context)
            self.assertEqual(flow.branch(self.repo), self.expected)
            self.assertEqual((self.repo / 'unrelated.txt').read_text(), 'keep me')
        finally:
            flow.git(self.repo, 'worktree', 'remove', '--force', str(target))


if __name__ == '__main__':
    unittest.main()
