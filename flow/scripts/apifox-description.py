"""Build a scoped description patch without calling or rewriting an API project."""
import argparse
import copy
from datetime import date
import json
from pathlib import Path
import re
import sys


HEADING = re.compile(r'^##\s+(GLW-\d+)\s+本次变更[^\n]*|^##\s+既[有存]接口说明\s*$', re.M | re.I)


def update(original, change):
    issue = change['requirementId'].upper()
    if not re.fullmatch(r'GLW-\d+', issue):
        raise ValueError('使用真实需求号 GLW-数字。')
    day = date.fromisoformat(change['date']).isoformat()
    summary, compatibility = change['summary'].strip(), change['compatibility'].strip()
    if not summary or not compatibility:
        raise ValueError('需要业务变化及接入兼容说明。')
    existing = original.get('description', '') or ''
    matches = list(HEADING.finditer(existing))
    spans = [(m.start(), matches[i + 1].start() if i + 1 < len(matches) else len(existing))
             for i, m in enumerate(matches) if m.group(1) and m.group(1).upper() == issue]
    for start, end in reversed(spans):
        existing = existing[:start] + existing[end:]
    existing = existing.strip()
    if existing and not HEADING.search(existing):
        existing = '## 既有接口说明\n\n' + existing
    status = change.get('status', '设计中、尚未实施/部署').strip()
    if '\n' in status or '\r' in status or not status:
        raise ValueError('状态说明必须为单行。')
    lines = [f'## {issue} 本次变更（{day}，{status}）', '', summary]
    rows = change.get('rows', [])
    if rows:
        lines += ['', '| 项目 | 原行为 | 本次调整 |', '|---|---|---|']
        for row in rows:
            cells = [str(row[key]).replace('|', r'\|').replace('\n', '<br>')
                     for key in ('item', 'before', 'after')]
            lines.append('| ' + ' | '.join(cells) + ' |')
    lines += ['', '### 接入与兼容', '', compatibility]
    if existing:
        lines += ['', existing]
    result = copy.deepcopy(original)
    result['description'] = '\n'.join(lines)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input', required=True, help='JSON with original endpoint and change fields')
    parser.add_argument('--output', required=True, help='New local candidate JSON, never overwrite an existing snapshot')
    args = parser.parse_args()
    output = Path(args.output)
    if output.exists() or output.resolve() == Path(args.input).resolve():
        parser.error('输出必须是新的候选路径。')
    value = json.loads(Path(args.input).read_text(encoding='utf-8-sig'))
    result = update(value['original'], value['change'])
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


if __name__ == '__main__':
    main()
