#!/usr/bin/env python3
"""Check or advance the status in a Flow root task.md frontmatter."""

import argparse
from datetime import date
from pathlib import Path
import re
import sys
from uuid import uuid4


STATUSES = ('planning', 'in_progress', 'completed', 'archived')
NEXT = {
    'planning': {'planning', 'in_progress'},
    'in_progress': {'in_progress', 'completed'},
    'completed': {'completed', 'in_progress', 'archived'},
    'archived': {'archived'},
}


def task_parts(raw: str):
    match = re.match(r'\A(\ufeff?---\r?\n)(.*?)(^---\s*\r?\n|\Z)', raw, re.MULTILINE | re.DOTALL)
    if not match or not match.group(3).startswith('---'):
        raise ValueError('task.md 缺少完整 YAML frontmatter')
    return match.group(1), match.group(2), match.group(3), raw[match.end():]


def field(frontmatter: str, name: str):
    matches = list(re.finditer(rf'(?m)^{name}:\s*([^\r\n#]*)(?:\s+#.*)?$', frontmatter))
    if len(matches) != 1:
        raise ValueError(f'task.md frontmatter 必须恰有一个 {name} 字段')
    return matches[0].group(1).strip().strip('"\''), matches[0]


def run(args):
    task = Path(args.task).resolve(strict=True)
    if task.name != 'task.md':
        raise ValueError('只接受根需求的 task.md')
    raw = task.read_text(encoding='utf-8')
    opening, frontmatter, closing, body = task_parts(raw)
    current, match = field(frontmatter, 'status')
    if current not in STATUSES:
        raise ValueError(f'未识别的当前状态：{current}')
    if args.action == 'check':
        if current != args.status:
            raise ValueError(f'状态不匹配：当前 {current}，期望 {args.status}')
        return current
    if args.expect and current != args.expect:
        raise ValueError(f'状态已变化：当前 {current}，预期原状态 {args.expect}')
    if args.status not in NEXT[current]:
        raise ValueError(f'不允许的状态转换：{current} -> {args.status}')
    if args.status == 'archived' and (task.parent.parent.name != 'archive' or task.parent.parent.parent.name != 'changes'):
        raise ValueError('仅在 .flow/changes/archive/<change>/task.md 中允许标记 archived')
    if current == args.status:
        return current
    day = args.date or date.today().isoformat()
    date.fromisoformat(day)
    frontmatter = frontmatter[:match.start()] + f'status: {args.status}' + frontmatter[match.end():]
    _, updated = field(frontmatter, 'updated')
    frontmatter = frontmatter[:updated.start()] + f'updated: {day}' + frontmatter[updated.end():]
    if args.status == 'archived':
        archived = list(re.finditer(r'(?m)^archived:[^\r\n]*$', frontmatter))
        if len(archived) > 1:
            raise ValueError('archived 字段重复')
        if archived:
            part = archived[0]
            frontmatter = frontmatter[:part.start()] + f'archived: {day}' + frontmatter[part.end():]
        else:
            newline = '\r\n' if '\r\n' in opening else '\n'
            frontmatter += f'archived: {day}{newline}'
    # The task is rewritten only after all checks pass. A same-directory replace
    # prevents a partially written frontmatter from being shown to the board.
    temp = task.with_name(f'.task-status-{uuid4().hex}.tmp')
    try:
        temp.write_text(opening + frontmatter + closing + body, encoding='utf-8', newline='')
        temp.replace(task)
    finally:
        temp.unlink(missing_ok=True)
    return args.status


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('check', 'set'))
    parser.add_argument('--task', required=True)
    parser.add_argument('--status', required=True, choices=STATUSES)
    parser.add_argument('--expect', choices=STATUSES)
    parser.add_argument('--date', help='YYYY-MM-DD; defaults to the local date')
    args = parser.parse_args()
    try:
        print(run(args))
    except (OSError, ValueError) as error:
        print(f'Flow task status: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
