"""Isolated delivery regressions: real Git, artifact inventory and API description patches."""
import argparse
import copy
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1]


def module(name, filename):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / filename)
    value = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(value)
    return value


flow = module('delivery_git', 'flow-git.py')
artifacts = module('delivery_artifacts', 'flow-artifacts.py')
api = module('delivery_api', 'apifox-description.py')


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
            title='考勤方式配置', slug='attendance-types', delivery_date='20261012'))['change_file'])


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
