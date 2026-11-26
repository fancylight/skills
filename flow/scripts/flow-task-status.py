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


def optional_field(frontmatter: str, name: str):
    matches = list(re.finditer(rf'(?m)^{name}:[^\r\n]*(?:\r?\n|$)', frontmatter))
    if len(matches) > 1:
        raise ValueError(f'{name} 字段重复')
    return matches[0] if matches else None


def set_optional(frontmatter: str, name: str, value: str | None):
    match = optional_field(frontmatter, name)
    newline = '\r\n' if '\r\n' in frontmatter else '\n'
    replacement = f'{name}: {value}{newline}' if value is not None else ''
    if match:
        return frontmatter[:match.start()] + replacement + frontmatter[match.end():]
    return frontmatter + replacement


def run(args):
    task = Path(args.task).resolve(strict=True)
    if task.name != 'task.md':
        raise ValueError('只接受根需求的 task.md')
    raw = task.read_text(encoding='utf-8')
    opening, frontmatter, closing, body = task_parts(raw)
    current, match = field(frontmatter, 'status')
    if current not in STATUSES:
        raise ValueError(f'未识别的当前状态：{current}')
    pending_match = optional_field(frontmatter, 'archive_pending')
    pending = False
    if pending_match:
        if not re.fullmatch(r'archive_pending:\s*true\s*(?:#[^\r\n]*)?\s*', pending_match.group(0)):
            raise ValueError('archive_pending 仅允许 true；完成收尾后移除字段')
        pending = True
    archived_location = task.parent.parent.name == 'archive' and task.parent.parent.parent.name == 'changes'
    if args.action == 'check':
        if current != args.status:
            raise ValueError(f'状态不匹配：当前 {current}，期望 {args.status}')
        if args.status == 'archived' and pending:
            raise ValueError('归档必要收尾未完成：archive_pending=true')
        return current
    if args.expect and current != args.expect:
        raise ValueError(f'状态已变化：当前 {current}，预期原状态 {args.expect}')
    target = args.status
    reason = getattr(args, 'reason', None)
    if args.action == 'begin-archive':
        if target is not None or current not in ('completed', 'archived'):
            raise ValueError('begin-archive 仅接受 completed/archived，不指定 --status')
        if current == 'archived' and (not archived_location or not reason):
            raise ValueError('已归档续接须位于 archive 并提供 --reason')
        if pending:
            return current
        frontmatter = set_optional(frontmatter, 'archive_pending', 'true')
        target = current
    elif args.action == 'finish-archive':
        target = target or 'archived'
        if target != 'archived' or current not in ('completed', 'archived'):
            raise ValueError('finish-archive 仅允许 completed/archived -> archived')
        if not pending and current != 'archived':
            raise ValueError('finish-archive 须先 begin-archive')
        if not pending and current == 'archived' and archived_location:
            return current
        frontmatter = set_optional(frontmatter, 'archive_pending', None)
    elif args.action == 'reopen':
        if target not in ('planning', 'in_progress') or not reason or '\n' in reason or '\r' in reason:
            raise ValueError('reopen 须指定 planning/in_progress 和单行 --reason')
        if archived_location or task.parent.parent.name != 'changes' or pending:
            raise ValueError('重开须先处置收尾并受控恢复到 changes 目录')
        if current not in ('in_progress', 'completed', 'archived') or args.expect != current:
            raise ValueError('reopen 须核对原状态并显式指定 --expect')
        old_archive = optional_field(frontmatter, 'archived')
        old_date = field(frontmatter, 'archived')[0] if old_archive else None
        frontmatter = set_optional(frontmatter, 'archived', None)
        day = args.date or date.today().isoformat()
        if '\n## 阶段变更记录\n' not in body:
            body += '\n\n## 阶段变更记录\n'
        body += f'\n- {day}：{current} → {target}；{reason}'
        if old_date:
            body += f'；原归档日期 {old_date}'
        body += '\n'
    elif target not in NEXT[current]:
        raise ValueError(f'不允许的状态转换：{current} -> {target}')
    elif pending:
        raise ValueError('归档收尾中须使用 finish-archive，不允许普通 set')
    if target == 'archived' and not archived_location:
        raise ValueError('仅在 .flow/changes/archive/<change>/task.md 中允许标记 archived')
    if args.action == 'set' and current == target:
        return current
    day = args.date or date.today().isoformat()
    date.fromisoformat(day)
    _, match = field(frontmatter, 'status')
    frontmatter = frontmatter[:match.start()] + f'status: {target}' + frontmatter[match.end():]
    _, updated = field(frontmatter, 'updated')
    frontmatter = frontmatter[:updated.start()] + f'updated: {day}' + frontmatter[updated.end():]
    if target == 'archived' and args.action != 'begin-archive':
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
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('check', 'set', 'begin-archive', 'finish-archive', 'reopen'))
    parser.add_argument('--task', required=True)
    parser.add_argument('--status', choices=STATUSES)
    parser.add_argument('--expect', choices=STATUSES)
    parser.add_argument('--date', help='YYYY-MM-DD; defaults to the local date')
    parser.add_argument('--reason', help='重开或接续未完成归档的真实原因（单行）')
    args = parser.parse_args()
    if args.action in ('check', 'set') and args.status is None:
        parser.error('check/set requires --status')
    try:
        print(run(args))
    except (OSError, ValueError) as error:
        print(f'Flow task status: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
