"""Isolated delivery regressions: real Git, artifact inventory and API description patches."""
import argparse
import copy
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(os.environ.get('FLOW_DELIVERY_SCRIPTS', Path(__file__).resolve().parents[1]))


def module(name, filename):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / filename)
    value = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(value)
    return value


flow = module('delivery_git', 'flow-git.py')
artifacts = module('delivery_artifacts', 'flow-artifacts.py')
api = module('delivery_api', 'apifox-description.py')
task_status = module('delivery_task_status', 'flow-task-status.py')


class TemporaryCase(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='flow delivery 空格 ')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def repo(self, name):
        repo = self.root / name
        repo.mkdir(parents=True)
        flow.git(repo, 'init', '-b', 'main')
        for key, value in [('user.name', 'Flow Test'), ('user.email', 'flow@example.invalid'),
                           ('commit.gpgsign', 'false'), ('core.autocrlf', 'false'),
                           ('core.hooksPath', str(self.root / 'no-hooks'))]:
            flow.git(repo, 'config', key, value)
        (repo / 'baseline.txt').write_text('base', encoding='utf8')
        flow.git(repo, 'add', '.')
        flow.git(repo, 'commit', '-m', 'manual baseline')
        return repo

    def identity(self, root=None):
        return Path(flow.initialize(argparse.Namespace(root=root or self.root, issue='GLW-93249',
            title='考勤方式配置', slug='attendance-types', delivery_date='20261012',
            branch_prefix='feature'))['change_file'])


class WorktreeTests(TemporaryCase):
    def test_verified_legacy_service_branch_reuses_bound_checkout(self):
        root_repo = self.repo('root')
        source = self.repo('service')
        directory = self.root / '.flow/changes/legacy'
        directory.mkdir(parents=True)
        flow.adopt(argparse.Namespace(change_dir=directory, repo=root_repo, issue='glw-93249', title='存量需求'))
        flow.git(source, 'switch', '-c', 'feature/legacy-service')
        flow.bind(argparse.Namespace(repo=source, change=directory / 'change.json', issue=None,
                  branch=None, existing=True, replace=False))
        result = flow.prepare_worktree(argparse.Namespace(repo=source, change=directory / 'change.json',
                 path=self.root / 'new', base='origin/main', root_documents=False))
        self.assertTrue(result['reused'])
        self.assertEqual(result['branch'], 'feature/legacy-service')
        self.assertFalse((self.root / 'new').exists())

    def test_updated_main_dirty_source_and_idempotent_multiple_specs(self):
        remote = self.root / 'remote.git'
        remote.mkdir()
        flow.git(remote, 'init', '--bare', '-b', 'main')
        producer = self.repo('producer')
        flow.git(producer, 'remote', 'add', 'origin', str(remote))
        flow.git(producer, 'push', 'origin', 'main')
        source = self.root / 'source'
        flow.git(self.root, 'clone', str(remote), str(source))
        change = self.identity()
        source_before = flow.git(source, 'rev-parse', 'HEAD')
        (source / 'baseline.txt').write_text('uncommitted source', encoding='utf8')
        (producer / 'baseline.txt').write_text('new remote main', encoding='utf8')
        flow.git(producer, 'add', '.')
        flow.git(producer, 'commit', '-m', 'manual update')
        flow.git(producer, 'push', 'origin', 'main')
        new_main = flow.git(producer, 'rev-parse', 'HEAD')
        args = argparse.Namespace(repo=source, change=change, path=self.root / 'service worktree',
                                  base='origin/main', root_documents=False)
        result = flow.prepare_worktree(args)
        self.assertEqual(result['revision'], new_main)
        self.assertFalse(result['reused'])
        target = Path(result['path'])
        (target / 'spec-one.txt').write_text('pending spec', encoding='utf8')
        # Reuse is independent of the requested new path and does not fetch/reset.
        flow.git(source, 'remote', 'set-url', 'origin', str(self.root / 'unavailable'))
        args.path = self.root / 'another-spec'
        args.base = 'origin/main'
        reused = flow.prepare_worktree(args)
        self.assertTrue(reused['reused'])
        self.assertEqual(Path(reused['path']), target)
        self.assertFalse(args.path.exists())
        self.assertEqual(flow.git(target, 'rev-parse', 'HEAD'), new_main)
        self.assertTrue((target / 'spec-one.txt').exists())
        self.assertEqual(flow.git(source, 'branch', '--show-current'), 'main')
        self.assertEqual(flow.git(source, 'rev-parse', 'HEAD'), source_before)
        self.assertEqual((source / 'baseline.txt').read_text(), 'uncommitted source')

    def test_dot_flow_repo_root_and_archive_binding(self):
        source = self.repo('glm/.flow')
        change = self.identity(self.root / 'glm')
        args = argparse.Namespace(repo=source, change=change, path=self.root / 'glm/.flow-worktrees/req',
                                  base='main', root_documents=True)
        result = flow.prepare_worktree(args)
        target = Path(result['path'])
        identity = Path(result['change_file'])
        self.assertEqual(identity.relative_to(target).as_posix(), 'changes/attendance-types-20261012/change.json')
        archived = target / 'changes/archive/attendance-types-20261012-20261013'
        archived.parent.mkdir()
        identity.parent.rename(archived)
        rebound = flow.relocate_binding(argparse.Namespace(repo=target, change=archived / 'change.json'))
        self.assertEqual(Path(rebound['change_file']), archived / 'change.json')
        self.assertEqual(flow.check_branch(target)['requirement_id'], 'glw-93249')

    def test_collision_and_unbound_branch_are_preserved(self):
        source = self.repo('source')
        change = self.identity()
        target = self.root / 'collision'
        target.mkdir()
        (target / 'user.txt').write_text('keep')
        args = argparse.Namespace(repo=source, change=change, path=target, base='main', root_documents=False)
        with self.assertRaises(ValueError):
            flow.prepare_worktree(args)
        self.assertEqual((target / 'user.txt').read_text(), 'keep')
        flow.git(source, 'branch', flow.metadata(change)['branch'])
        args.path = self.root / 'unused'
        with self.assertRaises(ValueError):
            flow.prepare_worktree(args)
        self.assertFalse(args.path.exists())


class ArtifactTests(TemporaryCase):
    def test_agreed_table_document_cannot_be_replaced_by_service_only_design(self):
        directory = self.docs()
        result = self.check(directory, required_file=['配置表设计.md'])
        self.assertEqual(result['result'], 'FAIL')
        deferred = self.check(directory, required_file=['配置表设计.md'], defer_docs_ref='user: explicit defer')
        self.assertEqual(deferred['result'], 'UNVERIFIED')
        self.assertIn('配置表设计.md', deferred['deferred'])
        (directory / '配置表设计.md').write_text('字段、缺省、索引及兼容已确定', encoding='utf8')
        self.assertEqual(self.check(directory, required_file=['配置表设计.md'])['result'], 'PASS')
        with self.assertRaises(ValueError):
            self.check(directory, required_file=['../another-task.md'])

    def docs(self, repo=None):
        directory = (repo or self.root) / 'changes/req'
        directory.mkdir(parents=True)
        for name in ['概要设计.md', '开发文档.md', 'task.md', '发版记录.md']:
            (directory / name).write_text('status: completed\n' if name == 'task.md' else '正文', encoding='utf8')
        return directory

    def check(self, directory, stage='design', **extra):
        args = dict(change_dir=directory, stage=stage, spec_design=[], defer_docs_ref=None, retained_at=None)
        args.update(extra)
        return artifacts.inventory(argparse.Namespace(**args))

    def test_changed_api_cli_checks_current_sections_and_service_identity_read_only(self):
        directory = self.docs()
        overview = directory / '概要设计.md'
        development = directory / '开发文档.md'
        overview.write_text('''## 接口契约

| 接口 | 服务 | 当前契约与技术约束 |
| --- | --- | --- |
| GET /worker/{id} | app-bff | 返回开户行省份 |

### 历史记录

| 接口 | 服务 | 说明 |
| --- | --- | --- |
| GET /worker/{id} | register-service | 旧记录 |

## 变更记录

### 接口契约

| 接口 | 服务 | 说明 |
| --- | --- | --- |
| GET /worker/{id} | register-service | 旧版接口表 |
''', encoding='utf8')
        development.write_text('''## 3 方案设计

#### 3.2.4 接口设计

**对外接口**

| 序号 | 接口 | 服务名称 | 变更类型 |
| --- | --- | --- | --- |
| 1 | `GET /worker/{id}` | app-bff | ✏️修改 |

**内部接口**

| 序号 | 接口 | 服务名称 | 变更类型 |
| --- | --- | --- | --- |
| 2 | `GET /worker/{id}` | register-service | 修改 |
''', encoding='utf8')
        command = [sys.executable, '-B', str(SCRIPTS / 'flow-artifacts.py'), '--stage', 'delivery',
                   '--change-dir', str(directory), '--changed-api', 'app-bff', 'GET', '/worker/:workerId',
                   '--changed-api', 'register-service', 'GET', '/worker/{id}']

        def run():
            before = {path.name: path.read_bytes() for path in directory.iterdir()}
            process = subprocess.run(command, capture_output=True, encoding='utf-8', check=False)
            self.assertEqual(before, {path.name: path.read_bytes() for path in directory.iterdir()})
            return process.returncode, json.loads(process.stdout)

        code, result = run()
        self.assertEqual(code, 1)
        self.assertEqual(result['result'], 'FAIL')
        locations = [finding['detail'] for finding in result['findings'] if finding['code'] == 'MISSING_CHANGED_API']
        self.assertEqual([(item['document'], item['line'], item['service']) for item in locations],
                         [('概要设计.md', 1, 'register-service')])

        overview.write_text(overview.read_text(encoding='utf8').replace(
            '\n\n### 历史记录', '\n| GET /worker/{id} | register-service | 从原银行卡返回省份 |\n\n### 历史记录', 1
        ), encoding='utf8')
        code, result = run()
        self.assertEqual(code, 0)
        self.assertEqual(result['result'], 'PASS')

        text = development.read_text(encoding='utf8')
        development.write_text(text.replace('| register-service | 修改 |', '| register-service | 不变 |'), encoding='utf8')
        code, result = run()
        self.assertEqual(code, 1)
        self.assertEqual(result['findings'][0]['detail']['document'], '开发文档.md')

    def test_internal_change_does_not_require_migration_of_old_contract(self):
        directory = self.docs()
        overview = directory / '概要设计.md'
        overview.write_text('## 接口契约草稿\n\n沿用现有契约。\n', encoding='utf8')
        before = overview.read_bytes()
        self.assertEqual(self.check(directory, stage='delivery')['result'], 'PASS')
        self.assertEqual(overview.read_bytes(), before)

    def save(self, repo, paths, description):
        flow.git(repo, 'add', '--', *paths)
        if not flow.git(repo, 'diff', '--cached', '--name-only'):
            return None
        message = self.root / 'message.txt'
        message.write_text('glw-93249 docs ' + description, encoding='utf8')
        return flow.commit(argparse.Namespace(repo=repo, message_file=message,
                                              allow_file=[], exclude_file=[]))['commit']

    def bound_docs(self, name):
        repo = self.repo(name)
        # The Git-tracked orchestrator is nested. A repository's top-level .flow stays local.
        change = self.identity(repo / 'orchestrator')
        flow.git(repo, 'switch', '-c', flow.metadata(change)['branch'])
        flow.bind(argparse.Namespace(repo=repo, change=change, issue=None, branch=None,
                                    existing=False, replace=False))
        directory = change.parent
        for filename in ('概要设计.md', '开发文档.md', '发版记录.md'):
            (directory / filename).write_text('正文', encoding='utf8')
        (directory / 'task.md').write_text('---\nstatus: planning\nupdated: 2026-10-12\n---\n', encoding='utf8')
        return repo, directory

    def test_declared_api_files_still_require_location_review(self):
        directory = self.docs()
        filenames = ('apifox-contract-plan.json', 'apifox-new-endpoints.openapi.json',
                     'apifox-page-readback.openapi.json', 'apifox-sync-receipt.json')
        for name in filenames:
            (directory / name).write_text('{}', encoding='utf8')
        first = self.check(directory)
        self.assertEqual({f['detail'] for f in first['findings'] if f['code'] == 'FILE_PURPOSE'}, set(filenames))
        (directory / '概要设计.md').write_text('\n'.join(name + ': 已有用途' for name in filenames), encoding='utf8')
        registered = self.check(directory)
        self.assertFalse(any(f['code'] == 'FILE_PURPOSE' for f in registered['findings']))
        self.assertEqual({f['detail'] for f in registered['findings'] if f['code'] == 'FILE_LOCATION'}, set(filenames))
        self.assertEqual(registered['result'], 'UNVERIFIED')
        for name in filenames:
            target = directory / ('evidence' if name == 'apifox-sync-receipt.json' else '.runtime')
            target.mkdir(exist_ok=True)
            (directory / name).rename(target / name)
        self.assertEqual(self.check(directory)['result'], 'PASS')

    def test_agreed_top_level_and_canonical_test_artifacts_are_valid(self):
        directory = self.docs()
        (directory / '上线约定.md').write_text('用户明确约定顶层交付', encoding='utf8')
        for name in ('test-design.md', 'test-plan.md', 'manifest.yaml', 'test-cases.yaml',
                     'test-cases.generated.json', 'resolved-manifest.json'):
            (directory / name).write_text('{}', encoding='utf8')
        self.assertEqual(self.check(directory, required_file=['上线约定.md'])['result'], 'PASS')
        self.assertIn('FILE_LOCATION', [f['code'] for f in self.check(directory)['findings']])

    def test_existing_progress_evidence_and_empty_runtime_are_compatible(self):
        directory = self.docs()
        for name in ('progress/c1-progress.md', 'execution-evidence/raw.json', 'database/schema.sql'):
            path = directory / name
            path.parent.mkdir(exist_ok=True)
            path.write_text('历史材料', encoding='utf8')
        (directory / 'execution-summary-old.md').write_text('存量过程记录', encoding='utf8')
        (directory / '.runtime').mkdir()
        self.assertEqual(self.check(directory)['result'], 'PASS')

    def test_whole_workspaces_include_changes_outside_requirement(self):
        for kind in ('staged', 'unstaged', 'untracked'):
            with self.subTest(kind=kind):
                repo = self.repo(kind)
                directory = self.docs(repo)
                flow.git(repo, 'add', 'changes')
                flow.git(repo, 'commit', '-m', 'manual documents')
                name = '新文件 [1].txt' if kind == 'untracked' else 'baseline.txt'
                (repo / name).write_text('pending', encoding='utf8')
                if kind == 'staged':
                    flow.git(repo, 'add', name)
                result = self.check(directory, 'archive', require_clean=True)
                self.assertEqual(result['result'], 'FAIL')
                self.assertIn(name, result['workspaces'][0][kind])
                self.assertFalse(result['workspace']['untracked'])
                self.assertIn('UNSAVED_WORKSPACE', [f['code'] for f in result['findings']])

    def test_related_service_and_test_workspaces_are_checked_and_deduplicated(self):
        repo = self.repo('root')
        directory = self.docs(repo)
        flow.git(repo, 'add', 'changes')
        flow.git(repo, 'commit', '-m', 'manual documents')
        service = self.repo('service')
        test_repo = self.repo('system-test')
        another_worktree = self.root / 'other worktree'
        flow.git(repo, 'worktree', 'add', '--detach', str(another_worktree), 'HEAD')
        paths = [repo, directory, service, service, test_repo, another_worktree, another_worktree]
        result = self.check(directory, 'archive', workspace_repo=paths, require_clean=True)
        self.assertEqual(result['result'], 'PASS')
        self.assertEqual(len(result['workspaces']), 4)
        self.assertEqual(len({w['gitDir'] for w in result['workspaces']}), 4)
        for related in (service, test_repo):
            with self.subTest(repo=related.name):
                pending = related / '未知文件.txt'
                pending.write_text('preserve', encoding='utf8')
                result = self.check(directory, 'archive', workspace_repo=paths, require_clean=True)
                self.assertEqual(result['result'], 'FAIL')
                self.assertEqual(pending.read_text(encoding='utf8'), 'preserve')
                pending.unlink()

    def test_invalid_explicit_workspace_is_not_non_git_root_exception(self):
        directory = self.docs()
        non_git = self.root / 'not a service repo'
        non_git.mkdir()
        for path in (non_git, self.root / 'missing'):
            result = self.check(directory, 'archive', workspace_repo=[path], require_clean=True)
            self.assertEqual(result['result'], 'FAIL')
            self.assertIn('WORKSPACE_INSPECTION_FAILED', [f['code'] for f in result['findings']])
        service = self.repo('real service')
        result = self.check(directory, 'archive', workspace_repo=[service], require_clean=True)
        self.assertEqual(result['result'], 'PASS')
        self.assertEqual(result['workspace']['commit'], 'NOT_APPLICABLE')
        self.assertEqual(len(result['workspaces']), 1)

    def test_cli_new_options_keep_legacy_output_and_do_not_write(self):
        directory = self.docs()
        service = self.repo('cli service')
        (service / '未知文件.txt').write_text('keep', encoding='utf8')
        before = {str(p): p.read_bytes() for p in self.root.rglob('*')
                  if p.is_file() and '.git' not in p.parts}
        result = subprocess.run([sys.executable, '-B', str(SCRIPTS / 'flow-artifacts.py'),
                '--change-dir', str(directory), '--stage', 'archive', '--require-clean',
                '--workspace-repo', str(service), '--workspace-repo', str(service)],
                capture_output=True, encoding='utf8', errors='replace', timeout=30)
        self.assertEqual(result.returncode, 1, result.stderr)
        data = json.loads(result.stdout)
        self.assertEqual(data['result'], 'FAIL')
        self.assertIn('workspace', data)
        self.assertEqual(len(data['workspaces']), 1)
        self.assertEqual(data['workspaces'][0]['untracked'], ['未知文件.txt'])
        after = {str(p): p.read_bytes() for p in self.root.rglob('*')
                 if p.is_file() and '.git' not in p.parts}
        self.assertEqual(before, after)

    def test_existing_git_gate_rejects_wrong_branch_without_committing(self):
        repo, directory = self.bound_docs('wrong branch')
        baseline = flow.git(repo, 'rev-parse', 'HEAD')
        flow.git(repo, 'switch', 'main')
        with self.assertRaises(ValueError):
            self.save(repo, [directory.relative_to(repo).as_posix()], '错误分支不得提交')
        self.assertEqual(flow.git(repo, 'rev-parse', 'HEAD'), baseline)
        self.assertTrue((directory / 'change.json').is_file())
        self.assertEqual(self.check(directory, 'implementation', require_clean=True)['result'], 'FAIL')

    def test_assignment_and_final_record_are_saved_after_design_commit(self):
        repo, directory = self.bound_docs('phase root')
        baseline = flow.git(repo, 'rev-parse', 'HEAD')
        scope = directory.relative_to(repo).as_posix()
        design_revision = self.save(repo, [scope], '保存设计基线')
        task_status.run(argparse.Namespace(action='set', task=directory / 'task.md',
                        status='in_progress', expect='planning', date='2026-10-12'))
        (directory / '概要设计.md').write_text('已派发 c1，实际工作区及设计修订已记录', encoding='utf8')
        self.assertEqual(self.check(directory, 'implementation', require_clean=True)['result'], 'FAIL')
        assigned_revision = self.save(repo, [scope], '保存派发后根修改')
        self.assertNotEqual(design_revision, assigned_revision)
        self.assertEqual(self.check(directory, 'implementation', require_clean=True)['result'], 'PASS')
        record = directory / 'records/final.md'
        record.parent.mkdir()
        record.write_text('本次范围自查完成，提交关联由最终说明给出', encoding='utf8')
        self.assertEqual(self.check(directory, 'delivery', require_clean=True)['result'], 'FAIL')
        self.save(repo, [scope], '保存最终记录')
        self.assertEqual(self.check(directory, 'delivery', require_clean=True)['result'], 'PASS')
        final_revision = flow.git(repo, 'rev-parse', 'HEAD')
        self.assertIsNone(self.save(repo, [scope], '无变化不产生提交'))
        self.assertEqual(flow.git(repo, 'rev-parse', 'HEAD'), final_revision)
        audited = flow.audit(argparse.Namespace(repo=repo, base=baseline, target='HEAD'))
        self.assertEqual((audited['agent_pass'], audited['agent_fail']), (3, 0))

    def test_real_openspec_archive_commits_specs_references_and_each_worktree(self):
        command = shutil.which('openspec.cmd') or shutil.which('openspec')
        self.assertIsNotNone(command, 'Real OpenSpec CLI is required for archive regression')
        program = (['powershell.exe', '-NoProfile', '-File', command]
                   if Path(command).suffix.lower() == '.ps1' else [command])
        root_repo, directory = self.bound_docs('archive root')
        change = directory / 'change.json'
        service = self.repo('archive service')
        flow.git(service, 'switch', '-c', flow.metadata(change)['branch'])
        flow.bind(argparse.Namespace(repo=service, change=change, issue=None, branch=None,
                                    existing=False, replace=False))
        root_base, service_base = (flow.git(repo, 'rev-parse', 'HEAD') for repo in (root_repo, service))
        spec_id = 'c1-selection'
        spec_dir = service / 'openspec/changes' / spec_id
        canonical = service / 'openspec/specs/attendance-policy/spec.md'
        canonical.parent.mkdir(parents=True)
        canonical.write_text('# Attendance policy\n\n## Purpose\n'
            'Define attendance behavior and the supported method choices.\n\n## Requirements\n'
            '### Requirement: Default selection\nThe service SHALL retain the default selection.\n\n'
            '#### Scenario: Existing defaults\n- **WHEN** no selection is provided\n'
            '- **THEN** existing defaults are preserved\n', encoding='utf8')
        delta = spec_dir / 'specs/attendance-policy/spec.md'
        delta.parent.mkdir(parents=True)
        delta.write_text('## ADDED Requirements\n\n### Requirement: Method choices\n'
            'The service SHALL return the supported attendance methods.\n\n'
            '#### Scenario: List methods\n- **WHEN** the method catalog is requested\n'
            '- **THEN** supported method codes are returned\n', encoding='utf8')
        (spec_dir / 'proposal.md').write_text('# Change: Expose attendance methods\n\n## Why\n'
            'Clients need a stable catalog of supported attendance methods.\n\n## What Changes\n'
            '- Add the attendance method catalog.\n\n## Impact\n'
            '- Affected specs: attendance-policy\n- Affected code: method catalog\n', encoding='utf8')
        (spec_dir / 'design.md').write_text('# Design\nReuse the existing method registry.\n', encoding='utf8')
        (spec_dir / 'tasks.md').write_text('- [x] 1. Implement and verify method choices\n', encoding='utf8')
        evidence = spec_dir / 'evidence/implementation-check.md'
        evidence.parent.mkdir()
        evidence.write_text('Isolated fixture evidence; not a business deployment.', encoding='utf8')
        (directory / '概要设计.md').write_text('服务验收证据：' + str(evidence), encoding='utf8')
        task_status.run(argparse.Namespace(action='set', task=directory / 'task.md',
                        status='in_progress', expect='planning', date='2026-10-12'))
        task_status.run(argparse.Namespace(action='set', task=directory / 'task.md',
                        status='completed', expect='in_progress', date='2026-10-12'))
        self.save(service, ['openspec'], '保存服务交付基线')
        self.save(root_repo, [directory.relative_to(root_repo).as_posix()], '保存根交付基线')
        self.assertEqual(self.check(directory, 'archive', workspace_repo=[service], require_clean=True)['result'], 'PASS')

        completed = subprocess.run(program + ['archive', spec_id, '--yes'], cwd=service,
                                   capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(completed.returncode, 0, completed.stdout + completed.stderr)
        archived_specs = list((service / 'openspec/changes/archive').glob('*-' + spec_id))
        self.assertEqual(len(archived_specs), 1, completed.stdout)
        archived_spec = archived_specs[0]
        self.assertFalse(spec_dir.exists())
        canonical_text = canonical.read_text(encoding='utf8')
        self.assertIn('Requirement: Default selection', canonical_text)
        self.assertIn('Requirement: Method choices', canonical_text)
        interrupted = self.check(directory, 'archive', workspace_repo=[service], require_clean=True)
        self.assertEqual(interrupted['result'], 'FAIL')
        flow.git(service, 'add', '--', 'openspec')
        bad_message = self.root / 'invalid-message.txt'
        bad_message.write_text('invalid commit', encoding='utf8')
        before_failure = flow.git(service, 'rev-parse', 'HEAD')
        with self.assertRaises(ValueError):
            flow.commit(argparse.Namespace(repo=service, message_file=bad_message,
                                            allow_file=[], exclude_file=[]))
        self.assertEqual(flow.git(service, 'rev-parse', 'HEAD'), before_failure)
        self.assertTrue(archived_spec.exists())
        self.assertEqual(self.check(directory, 'archive', workspace_repo=[service], require_clean=True)['result'], 'FAIL')
        archive_revision = self.save(service, ['openspec'], '归档服务设计与主规范')
        archived_paths = flow.git(service, 'diff-tree', '--no-commit-id', '--name-only',
                                  '--no-renames', '-r', archive_revision).splitlines()
        self.assertIn('openspec/specs/attendance-policy/spec.md', archived_paths)
        self.assertIn('openspec/changes/' + spec_id + '/tasks.md', archived_paths)
        self.assertIn((archived_spec / 'tasks.md').relative_to(service).as_posix(), archived_paths)

        old_relative = directory.relative_to(root_repo).as_posix()
        archived_root = directory.parent / 'archive' / directory.name
        archived_root.parent.mkdir()
        directory.rename(archived_root)
        task_status.run(argparse.Namespace(action='set', task=archived_root / 'task.md',
                        status='archived', expect='completed', date='2026-10-12'))
        moved_evidence = archived_spec / 'evidence/implementation-check.md'
        overview = archived_root / '概要设计.md'
        overview.write_text(overview.read_text(encoding='utf8').replace(str(evidence), str(moved_evidence)), encoding='utf8')
        self.assertTrue(moved_evidence.is_file())
        for repo in (root_repo, service):
            flow.relocate_binding(argparse.Namespace(repo=repo, change=archived_root / 'change.json'))
            self.assertEqual(flow.check_branch(repo)['requirement_id'], 'glw-93249')
        self.assertEqual(self.check(archived_root, 'archive', workspace_repo=[service], require_clean=True)['result'], 'FAIL')
        root_revision = self.save(root_repo, [old_relative, archived_root.relative_to(root_repo).as_posix()], '归档根状态及证据引用')
        root_paths = flow.git(root_repo, 'diff-tree', '--no-commit-id', '--name-only',
                              '--no-renames', '-r', root_revision).splitlines()
        self.assertIn(old_relative + '/task.md', root_paths)
        self.assertIn((archived_root / 'task.md').relative_to(root_repo).as_posix(), root_paths)
        for _ in range(2):
            task_status.run(argparse.Namespace(action='set', task=archived_root / 'task.md',
                            status='archived', expect='archived', date='2026-10-12'))
            final = self.check(archived_root, 'archive', workspace_repo=[service], require_clean=True)
            self.assertEqual(final['result'], 'PASS')
            self.assertEqual(len(final['workspaces']), 2)
            self.assertEqual(flow.git(root_repo, 'rev-parse', 'HEAD'), root_revision)
            self.assertEqual(flow.git(service, 'rev-parse', 'HEAD'), archive_revision)
        for repo, baseline in ((root_repo, root_base), (service, service_base)):
            audited = flow.audit(argparse.Namespace(repo=repo, base=baseline, target='HEAD'))
            self.assertEqual((audited['agent_pass'], audited['agent_fail']), (2, 0))

    def test_missing_ddl_and_semantic_difference(self):
        directory = self.docs()
        ddl = '```sql\nCREATE TABLE rules (id bigint PRIMARY KEY);\n```'
        (directory / '配置表设计.md').write_text(ddl, encoding='utf8')
        self.assertEqual(self.check(directory)['result'], 'FAIL')
        result = self.check(directory, defer_docs_ref='user: explicit code first')
        self.assertEqual(result['result'], 'UNVERIFIED')
        self.assertIn('开发文档 §4.2 DDL', result['deferred'])
        (directory / '开发文档.md').write_text(ddl.replace('bigint', 'int'), encoding='utf8')
        self.assertEqual(self.check(directory)['result'], 'UNVERIFIED')
        (directory / '开发文档.md').write_text(ddl, encoding='utf8')
        self.assertEqual(self.check(directory)['result'], 'PASS')

    def test_read_only_scope_file_purpose_and_other_staged_changes(self):
        repo = self.repo('documents')
        directory = self.docs(repo)
        (repo / 'other-task.txt').write_text('other task')
        flow.git(repo, 'add', 'other-task.txt')
        (directory / '上线说明.md').write_text('purpose')
        (directory / '.runtime').mkdir()
        (directory / '.runtime/patch.json').write_text('{}')
        before = {str(p): p.read_bytes() for p in repo.rglob('*') if p.is_file()}
        result = self.check(directory)
        self.assertEqual(result['result'], 'UNVERIFIED')
        self.assertEqual(result['workspace']['outsideStaged'], ['other-task.txt'])
        # Git may refresh its index metadata; no tracked/business bytes may change.
        after = {str(p): p.read_bytes() for p in repo.rglob('*') if p.is_file() and '.git' not in p.parts}
        self.assertEqual(after, {p: v for p, v in before.items() if '.git' not in Path(p).parts})
        (directory / '概要设计.md').write_text('上线说明.md：发布说明，根维护', encoding='utf8')
        self.assertFalse(any(f['code'] == 'FILE_PURPOSE' for f in self.check(directory)['findings']))
        self.assertEqual(flow.git(repo, 'diff', '--cached', '--name-only'), 'other-task.txt')

    def test_new_chat_kb_disposition_repeated_archive_and_cleanup(self):
        directory = self.docs()
        (directory / '概要设计.md').write_text('待沉淀：缺省值语义', encoding='utf8')
        self.assertEqual(self.check(directory, 'archive')['result'], 'UNVERIFIED')
        (directory / '概要设计.md').write_text('待沉淀：缺省值语义\n知识沉淀处理：已写入 KB/rules.md；依据：测试反例', encoding='utf8')
        self.assertEqual(self.check(directory, 'archive')['result'], 'PASS')
        self.assertEqual(self.check(directory, 'archive')['result'], 'PASS')
        (directory / 'task.md').write_text('status: archived\n', encoding='utf8')
        retained = self.root / 'saved'
        shutil.copytree(directory, retained)
        self.assertEqual(self.check(directory, 'cleanup', retained_at=retained)['result'], 'PASS')
        (directory / 'automation-state.yaml').write_text(json.dumps({'activeRun': {'id': 'active'}, 'execution': None}), encoding='utf8')
        self.assertEqual(self.check(directory, 'cleanup', retained_at=retained)['result'], 'FAIL')
        self.assertTrue(directory.exists())  # inventory never reclaims anything

    def test_unsaved_delivery_and_retention_mismatch_prevent_cleanup(self):
        repo = self.repo('unsaved')
        directory = self.docs(repo)
        (directory / 'task.md').write_text('status: archived\n', encoding='utf8')
        retained = self.root / 'saved'
        shutil.copytree(directory, retained)
        result = self.check(directory, 'cleanup', retained_at=retained)
        self.assertIn('UNSAVED_WORKSPACE', [f['code'] for f in result['findings']])
        flow.git(repo, 'add', 'changes')
        flow.git(repo, 'commit', '-m', 'manual archive')
        self.assertEqual(self.check(directory, 'cleanup', retained_at=retained)['result'], 'PASS')
        (retained / '开发文档.md').write_text('wrong')
        self.assertEqual(self.check(directory, 'cleanup', retained_at=retained)['result'], 'FAIL')

    def test_retained_sibling_inside_removed_worktree_is_rejected(self):
        repo = self.repo('root-source')
        directory = self.docs(repo)
        (directory / 'task.md').write_text('status: archived\n', encoding='utf8')
        retained = repo / 'sibling-copy'
        shutil.copytree(directory, retained)
        flow.git(repo, 'add', '.')
        flow.git(repo, 'commit', '-m', 'manual archive and misleading copy')
        result = self.check(directory, 'cleanup', retained_at=retained)
        self.assertIn('RETENTION_IN_SOURCE', [f['code'] for f in result['findings']])
        self.assertTrue(retained.exists())

    def test_multiple_requirements_keep_failure_independent(self):
        first = self.docs()
        second = self.root / 'changes/second'
        shutil.copytree(first, second)
        (second / 'task.md').write_text('status: in_progress\n', encoding='utf8')
        self.assertEqual([self.check(p, 'archive')['result'] for p in [first, second]], ['PASS', 'FAIL'])


class ApiTests(TemporaryCase):
    def change(self, issue='GLW-93249', summary='新增考勤方式多选'):
        return dict(requirementId=issue, date='2026-10-12', summary=summary,
                    rows=[dict(item='请求字段', before='无', after='新增 attendanceClockTypes:string[]')],
                    compatibility='创建省略=全部；编辑省略=保留；[]拒绝。')

    def test_same_requirement_replace_new_requirement_prepend_preserves_schema(self):
        original = dict(id=42, description='创建原有规则。', requestBody={'type': 'object'}, examples=[{'id': 1, 'value': {'x': 2}}])
        snapshot = copy.deepcopy(original)
        result = api.update(original, self.change())
        self.assertEqual(original, snapshot)
        self.assertIn('## 既有接口说明\n\n创建原有规则。', result['description'])
        same = api.update(result, self.change(summary='修订缺省行为'))
        self.assertEqual(same['description'].count('GLW-93249 本次变更'), 1)
        self.assertNotIn('新增考勤方式多选', same['description'])
        self.assertEqual(api.update(same, self.change(summary='修订缺省行为')), same)
        newer = api.update(same, self.change('GLW-94001', '另一个需求'))
        self.assertTrue(newer['description'].startswith('## GLW-94001'))
        self.assertIn(same['description'], newer['description'])
        for key in ['id', 'requestBody', 'examples']:
            self.assertEqual(newer[key], original[key])

    def test_new_endpoint_and_invalid_sync_payload_leave_original(self):
        original = {'description': ''}
        result = api.update(original, self.change())
        self.assertIn('| 项目 | 原行为 | 本次调整 |', result['description'])
        with self.assertRaises(ValueError):
            api.update(original, self.change('unknown'))
        self.assertEqual(original, {'description': ''})
        source, output = self.root / 'input.json', self.root / 'candidate.json'
        source.write_text(json.dumps({'original': original, 'change': self.change()}, ensure_ascii=False), encoding='utf8')
        command = [sys.executable, str(SCRIPTS / 'apifox-description.py'), '--input', str(source), '--output', str(output)]
        first = subprocess.run(command, capture_output=True)
        self.assertEqual(first.returncode, 0, first.stderr)
        before = output.read_bytes()
        second = subprocess.run(command, capture_output=True)
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(before, output.read_bytes())


if __name__ == '__main__':
    unittest.main()
