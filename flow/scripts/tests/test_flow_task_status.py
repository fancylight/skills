import importlib.util
from pathlib import Path
import tempfile
import unittest


SOURCE = Path(__file__).resolve().parents[1] / 'flow-task-status.py'
SPEC = importlib.util.spec_from_file_location('flow_task_status', SOURCE)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class TaskStatusTest(unittest.TestCase):
    def args(self, task, action, status=None, expect=None, reason=None):
        return type('Args', (), dict(action=action, task=str(task), status=status,
                                     expect=expect, date='2026-11-04', reason=reason))()

    def test_pending_closeout_survives_move_and_early_legacy_status(self):
        with tempfile.TemporaryDirectory() as folder:
            active = Path(folder) / 'changes' / 'sample'
            active.mkdir(parents=True)
            task = active / 'task.md'
            body = '\n正文和既有证据保持\n'
            task.write_text('---\nstatus: completed\nupdated: 2026-11-03\n---\n' + body, encoding='utf-8')
            MODULE.run(self.args(task, 'begin-archive', expect='completed'))
            first = task.read_bytes()
            MODULE.run(self.args(task, 'begin-archive'))
            self.assertEqual(task.read_bytes(), first)
            destination = Path(folder) / 'changes' / 'archive' / 'sample'
            destination.parent.mkdir()
            active.rename(destination)
            task = destination / 'task.md'
            with self.assertRaisesRegex(ValueError, '须使用 finish-archive'):
                MODULE.run(self.args(task, 'set', 'archived'))
            # An old writer can change raw status; the pending marker must still
            # prevent check from certifying closeout until explicit finalization.
            task.write_text(task.read_text(encoding='utf-8').replace('status: completed', 'status: archived'), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, '必要收尾未完成'):
                MODULE.run(self.args(task, 'check', 'archived'))
            MODULE.run(self.args(task, 'finish-archive', 'archived'))
            result = task.read_text(encoding='utf-8')
            self.assertNotIn('archive_pending:', result)
            self.assertIn('archived: 2026-11-04', result)
            self.assertTrue(result.endswith(body))
            before = task.read_bytes()
            MODULE.run(self.args(task, 'finish-archive'))
            self.assertEqual(task.read_bytes(), before)
            MODULE.run(self.args(task, 'begin-archive', reason='最终推送失败'))
            self.assertIn('archive_pending: true', task.read_text(encoding='utf-8'))

    def test_pending_cannot_finalize_before_move_or_hide_incomplete_development(self):
        with tempfile.TemporaryDirectory() as folder:
            task = Path(folder) / 'task.md'
            for status in ('planning', 'in_progress'):
                task.write_text(f'---\nstatus: {status}\nupdated: 2026-11-03\n---\n', encoding='utf-8')
                original = task.read_bytes()
                with self.assertRaises(ValueError):
                    MODULE.run(self.args(task, 'begin-archive'))
                self.assertEqual(task.read_bytes(), original)
            task.write_text('---\nstatus: completed\nupdated: 2026-11-03\n---\n', encoding='utf-8')
            with self.assertRaisesRegex(ValueError, '须先 begin-archive'):
                MODULE.run(self.args(task, 'finish-archive'))
            MODULE.run(self.args(task, 'begin-archive'))
            original = task.read_bytes()
            with self.assertRaisesRegex(ValueError, '仅在'):
                MODULE.run(self.args(task, 'finish-archive'))
            self.assertEqual(task.read_bytes(), original)

    def test_reopen_preserves_archive_date_in_history_and_requires_restored_location(self):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder) / 'changes' / 'archive' / 'sample'
            directory.mkdir(parents=True)
            task = directory / 'task.md'
            task.write_text('---\nstatus: archived\narchived: 2026-11-01\nupdated: 2026-11-01\n---\n原正文\n', encoding='utf-8')
            with self.assertRaisesRegex(ValueError, '受控恢复'):
                MODULE.run(self.args(task, 'reopen', 'planning', 'archived', '业务范围需重新确定'))
            target = directory.parent.parent / 'sample'
            directory.rename(target)
            task = target / 'task.md'
            MODULE.run(self.args(task, 'reopen', 'planning', 'archived', '业务范围需重新确定'))
            result = task.read_text(encoding='utf-8')
            self.assertIn('status: planning', result)
            self.assertIn('原正文', result)
            self.assertIn('原归档日期 2026-11-01', result)
            self.assertNotIn('\narchived:', result)

    def test_reopen_requires_reason_expect_and_no_pending_closeout(self):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder) / 'changes' / 'sample'
            directory.mkdir(parents=True)
            task = directory / 'task.md'
            for status, extra, expect, reason in [('completed', '', 'completed', None), ('completed', '', None, '修复'), ('completed', 'archive_pending: true\n', 'completed', '修复')]:
                task.write_text(f'---\nstatus: {status}\nupdated: 2026-11-03\n{extra}---\n', encoding='utf-8')
                original = task.read_bytes()
                with self.assertRaises(ValueError):
                    MODULE.run(self.args(task, 'reopen', 'in_progress', expect, reason))
                self.assertEqual(task.read_bytes(), original)
            task.write_text('---\nstatus: completed\nupdated: 2026-11-03\n---\n', encoding='utf-8')
            MODULE.run(self.args(task, 'reopen', 'in_progress', 'completed', '当前范围缺陷修复'))
            self.assertIn('status: in_progress', task.read_text(encoding='utf-8'))

    def test_rejects_invalid_or_duplicate_pending_without_writing(self):
        with tempfile.TemporaryDirectory() as folder:
            task = Path(folder) / 'task.md'
            for marker in ['archive_pending: false\n', 'archive_pending: "true"\n', 'archive_pending: true\narchive_pending: true\n']:
                task.write_text(f'---\nstatus: completed\nupdated: 2026-11-03\n{marker}---\n', encoding='utf-8')
                original = task.read_bytes()
                with self.assertRaises(ValueError):
                    MODULE.run(self.args(task, 'begin-archive'))
                self.assertEqual(task.read_bytes(), original)

    def test_progress_and_archive_preserve_document(self):
        with tempfile.TemporaryDirectory() as folder:
            task = Path(folder) / 'task.md'
            task.write_text('---\nrequirement: 示例\nstatus: planning\nupdated: 2026-09-01\n---\n\n## 开发顺序\n正文\n', encoding='utf-8')
            args = lambda status, expect: type('Args', (), dict(action='set', task=str(task), status=status, expect=expect, date='2026-09-29'))()
            self.assertEqual(MODULE.run(args('in_progress', 'planning')), 'in_progress')
            self.assertEqual(MODULE.run(args('completed', 'in_progress')), 'completed')
            archive = Path(folder) / '.flow' / 'changes' / 'archive' / 'sample'
            archive.mkdir(parents=True)
            task = task.replace(archive / 'task.md')
            self.assertEqual(MODULE.run(args('archived', 'completed')), 'archived')
            text = task.read_text(encoding='utf-8')
            self.assertIn('status: archived\n', text)
            self.assertIn('archived: 2026-09-29\n', text)
            self.assertIn('updated: 2026-09-29\n', text)
            self.assertTrue(text.endswith('## 开发顺序\n正文\n'))

    def test_rejects_invalid_transition_without_writing(self):
        with tempfile.TemporaryDirectory() as folder:
            task = Path(folder) / 'task.md'
            original = '---\nstatus: planning\nupdated: 2026-09-01\n---\nbody\n'
            task.write_text(original, encoding='utf-8')
            args = type('Args', (), dict(action='set', task=str(task), status='archived', expect=None, date='2026-09-29'))()
            with self.assertRaisesRegex(ValueError, '不允许的状态转换'):
                MODULE.run(args)
            self.assertEqual(task.read_text(encoding='utf-8'), original)

    def test_rejects_archive_before_directory_move(self):
        with tempfile.TemporaryDirectory() as folder:
            task = Path(folder) / 'task.md'
            original = '---\nstatus: completed\nupdated: 2026-09-01\n---\nbody\n'
            task.write_text(original, encoding='utf-8')
            args = type('Args', (), dict(action='set', task=str(task), status='archived', expect='completed', date='2026-09-29'))()
            with self.assertRaisesRegex(ValueError, '仅在'):
                MODULE.run(args)
            self.assertEqual(task.read_text(encoding='utf-8'), original)


if __name__ == '__main__':
    unittest.main()
