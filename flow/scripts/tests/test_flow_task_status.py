import importlib.util
from pathlib import Path
import tempfile
import unittest


SOURCE = Path(__file__).resolve().parents[1] / 'flow-task-status.py'
SPEC = importlib.util.spec_from_file_location('flow_task_status', SOURCE)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class TaskStatusTest(unittest.TestCase):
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
