"""Read-only inventory of one Flow change; semantic findings require agent review."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys


FORMAL = {'change.json', 'domain-model.md', '概要设计.md', '开发文档.md', 'task.md',
          '发版记录.md', '操作链路.md', '配置表设计.md', '表设计.md', '集成测试.md',
          '集成测试设计.md', 'automation-state.yaml', 'test-timeline.jsonl',
          'test-design.md', 'test-plan.md', 'manifest.yaml', 'test-cases.yaml',
          'test-cases.generated.json', 'resolved-manifest.json'}
DIRECTORIES = {'design', 'delivery', 'database', 'release-sql', 'records', 'evidence',
               'execution-evidence', 'design-evidence', 'fixtures', 'progress'}
LEGACY = ('progress-', '复盘-', 'execution-summary', 'automation-state.yaml.')
HTTP_METHODS = {'GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS', 'TRACE', 'CONNECT'}


def git(directory, *args):
    result = subprocess.run(['git', '--no-optional-locks', '--literal-pathspecs',
                             '-c', 'core.longpaths=true', '-C', str(directory), *args],
                            capture_output=True, encoding='utf-8', errors='replace')
    if result.returncode:
        raise ValueError(result.stderr.strip())
    return result.stdout


def sql_blocks(text):
    return {re.sub(r'\s+', ' ', statement).strip().rstrip(';')
            for block in re.findall(r'```sql\s*\n(.*?)```', text, re.S | re.I)
            for statement in block.split(';') if re.match(r'\s*(?:ALTER|CREATE)\s+TABLE\b', statement, re.I)}


def api_key(service, method, path):
    method = method.upper()
    if not re.fullmatch(r'[\w.-]+', service) or method not in HTTP_METHODS or not re.fullmatch(r'/[^\s?#|`]*', path):
        return None
    path = '/'.join('{}' if re.fullmatch(r'\{[\w.-]+\}|:[\w.-]+', part) else part
                    for part in path.split('/'))
    return service, method, path


def current_section(text, heading):
    """Find the named section outside Markdown comments, fences and history."""
    text = re.sub(r'<!--.*?(?:-->|\Z)', lambda match: '\n' * match[0].count('\n'), text, flags=re.S)
    lines, headings = text.splitlines(), []
    fence = None
    history_level = None
    for index, line in enumerate(lines):
        marker = re.match(r'^ {0,3}(`{3,}|~{3,})(.*)$', line)
        if fence is not None:
            if marker and marker[1][0] == fence[0] and len(marker[1]) >= len(fence) and not marker[2].strip():
                fence = None
            lines[index] = ''
        elif marker:
            fence = marker[1]
            lines[index] = ''
        else:
            title = re.match(r'^ {0,3}(#{1,6})[ \t]+(.+?)[ \t]*#*\s*$', line)
            if title:
                level = len(title[1])
                if history_level is not None and level <= history_level:
                    history_level = None
                if history_level is None:
                    if re.match(r'^(?:变更记录|历史|旧版记录|已废弃)', title[2]):
                        history_level = level
                    else:
                        headings.append((index, level, title[2]))
            if history_level is not None:
                lines[index] = ''
    matches = [(index, level) for index, level, title in headings if re.fullmatch(heading, title)]
    if len(matches) != 1:
        reason = '当前章节重复' if matches else '缺少当前章节'
        return (matches[0][0] + 1 if matches else None), [], reason
    start, level = matches[0]
    end = next((index for index, depth, _ in headings if index > start and depth <= level), len(lines))
    return start + 1, lines[start + 1:end], None


def table_cells(line):
    line = line.strip()
    if not line.startswith('|') or not line.endswith('|'):
        return []
    return [cell.strip() for cell in re.split(r'(?<!\\)\|', line[1:-1])]


def current_api_rows(lines, require_change):
    keys, header = set(), []
    for index, line in enumerate(lines):
        cells = table_cells(line)
        if not cells:
            header = []
            continue
        service_column = '服务名称' if '服务名称' in cells else '服务'
        if '接口' in cells and service_column in cells:
            divider = table_cells(lines[index + 1]) if index + 1 < len(lines) else []
            valid = len(divider) == len(cells) and all(re.fullmatch(r':?-{3,}:?', cell) for cell in divider)
            header = [cells.index('接口'), cells.index(service_column)] if valid else []
            if require_change:
                header = header + [cells.index('变更类型')] if header and '变更类型' in cells else []
            continue
        if not header or max(header) >= len(cells):
            continue
        endpoint = cells[header[0]].replace('`', '').split()
        if len(endpoint) != 2:
            continue
        if require_change and cells[header[2]].strip('*` ').lstrip('🆕✏️ ').strip() not in ('新增', '修改'):
            continue
        key = api_key(cells[header[1]].strip('`'), *endpoint)
        if key:
            keys.add(key)
    return keys


def check_changed_apis(overview, development, changed_apis, finding):
    documents = (
        ('概要设计.md', '接口契约', r'接口契约(?:草稿)?', overview, False),
        ('开发文档.md', '3.2.4 接口设计', r'3\.2\.4\s+接口设计', development, True),
    )
    for filename, section, heading, content, require_change in documents:
        line, lines, problem = current_section(content, heading)
        keys = current_api_rows(lines, require_change)
        for service, method, path in sorted(set(map(tuple, changed_apis))):
            if api_key(service, method, path) not in keys:
                finding('FAIL', 'MISSING_CHANGED_API', dict(
                    document=filename, section=section, line=line, service=service, method=method.upper(), path=path,
                    reason=problem or '当前接口表缺少对应服务、方法和路径的登记'))


def inspect_workspace(directory):
    root = Path(git(directory, 'rev-parse', '--show-toplevel').strip()).resolve()
    git_dir = Path(git(root, 'rev-parse', '--absolute-git-dir').strip()).resolve()
    names = lambda *flags: [p for p in git(root, *flags).split('\0') if p]
    return dict(repo=str(root), gitDir=str(git_dir),
                branch=git(root, 'branch', '--show-current').strip(),
                head=git(root, 'rev-parse', '--verify', 'HEAD').strip(),
                staged=names('diff', '--cached', '--no-renames', '--name-only', '-z'),
                unstaged=names('diff', '--no-renames', '--name-only', '-z'),
                untracked=names('ls-files', '--others', '--exclude-standard', '-z'))


def inventory(args):
    changed_apis = getattr(args, 'changed_api', [])
    if changed_apis and args.stage != 'delivery':
        raise ValueError('--changed-api 仅用于 --stage delivery。')
    for service, method, path in changed_apis:
        if api_key(service, method, path) is None:
            raise ValueError(f'无效接口参数：{service} {method} {path}。需提供服务、HTTP 方法和路径。')
    directory = Path(args.change_dir).resolve(strict=True)
    if not directory.is_dir():
        raise ValueError('只接受实际需求目录。')
    findings, files, deferred = [], [], []
    def finding(level, code, detail):
        findings.append(dict(level=level, code=code, detail=detail))
    overview = directory / '概要设计.md'
    declared = overview.read_text(encoding='utf-8-sig') if overview.is_file() else ''
    agreed = set()
    for name in getattr(args, 'required_file', []):
        relative = Path(name)
        if relative.is_absolute() or '..' in relative.parts:
            raise ValueError('约定交付文件必须位于实际需求目录内。')
        agreed.add(relative.as_posix())
    for path in sorted(directory.rglob('*')):
        if path.is_symlink():
            finding('UNVERIFIED', 'FILE_LINK', str(path))
            continue
        if not path.is_file():
            continue
        relative = path.relative_to(directory).as_posix()
        first = relative.split('/')[0]
        if (first in ('.runtime', 'temp') or path.name == 'test-timeline.jsonl.lock' or
                (path.name.startswith('automation-state.yaml.') and path.suffix in ('.bak', '.lock', '.tmp')) or
                (path.name.startswith('.automation-state-') and path.suffix == '.tmp')):
            kind = 'runtime'
        elif path.name in FORMAL or first in DIRECTORIES or relative in agreed or relative in declared:
            kind = 'formal'
        elif path.name.startswith(LEGACY):
            kind = 'legacy-record'
        else:
            kind = 'needs-purpose-review'
            finding('UNVERIFIED', 'FILE_PURPOSE', relative)
        if (path.parent == directory and kind != 'runtime' and
                relative not in FORMAL and relative not in agreed and
                not path.name.startswith(LEGACY)):
            finding('UNVERIFIED', 'FILE_LOCATION', relative)
        files.append(dict(path=relative, kind=kind))
    required = ['domain-model.md'] if args.stage == 'domain' else ['概要设计.md', '开发文档.md', 'task.md', '发版记录.md']
    required += sorted(agreed)
    may_defer = bool(args.defer_docs_ref) and args.stage in ('design', 'implementation')
    for name in required:
        if not (directory / name).is_file():
            if may_defer:
                deferred.append(name)
            else:
                finding('FAIL', 'MISSING_DOCUMENT', name)
    development = directory / '开发文档.md'
    development_text = development.read_text(encoding='utf-8-sig') if development.is_file() else ''
    if changed_apis:
        check_changed_apis(declared, development_text, changed_apis, finding)
    storage_files = [overview, *directory.glob('*表设计.md'), *directory.glob('design/*表设计.md')]
    storage_files += [Path(path).resolve(strict=True) for path in args.spec_design]
    design_sql = set().union(*(sql_blocks(path.read_text(encoding='utf-8-sig'))
                              for path in storage_files if path.is_file()))
    doc_sql = sql_blocks(development_text)
    if design_sql and not doc_sql:
        if may_defer:
            deferred.append('开发文档 §4.2 DDL')
        else:
            finding('FAIL', 'MISSING_ROOT_DDL', '已有设计 DDL，但开发文档没有自包含 DDL。')
    elif design_sql != doc_sql and design_sql:
        finding('UNVERIFIED', 'DDL_DIFFERENCE', 'DDL 文本不同；核对字段、默认值、约束及兼容语义，不以文本差异自动判业务错误。')
    if args.stage in ('archive', 'cleanup'):
        task = directory / 'task.md'
        status = re.search(r'(?m)^status:\s*(\w+)', task.read_text(encoding='utf-8-sig')) if task.is_file() else None
        allowed = ('archived',) if args.stage == 'cleanup' else ('completed', 'archived')
        if not status or status.group(1) not in allowed:
            finding('FAIL', 'TASK_NOT_COMPLETE', '核对权威 task 状态，未完成不能归档或回收。')
        state_path = directory / 'automation-state.yaml'
        if state_path.is_file():
            try:
                state = json.loads(state_path.read_text(encoding='utf-8-sig'))
                if state.get('activeRun') or (state.get('execution') or {}).get('cleanupRequired'):
                    finding('FAIL', 'ACTIVE_RESOURCES', 'controller 仍有 active run 或待清理资源。')
            except (ValueError, TypeError, AttributeError):
                finding('UNVERIFIED', 'STATE_UNREADABLE', '不能依据不可解析的 state 宣称安全回收。')
        if '待沉淀' in declared and not re.search(r'知识沉淀处理|KB处理结果', declared):
            finding('UNVERIFIED', 'KB_DISPOSITION', '待沉淀知识尚无落盘处理结果。')
    workspaces, seen = [], set()
    require_clean = getattr(args, 'require_clean', False) or args.stage == 'cleanup'
    def add_workspace(path):
        snapshot = inspect_workspace(path)
        identity = os.path.normcase(snapshot['gitDir'])
        if identity not in seen:
            seen.add(identity)
            workspaces.append(snapshot)
            if require_clean and any(snapshot[key] for key in ('staged', 'unstaged', 'untracked')):
                finding('FAIL', 'UNSAVED_WORKSPACE', snapshot)
    try:
        root = Path(git(directory, 'rev-parse', '--show-toplevel').strip()).resolve()
        prefix = directory.relative_to(root).as_posix()
        scoped = lambda *flags: [p for p in git(root, *flags, '--', prefix).split('\0') if p]
        staged = scoped('diff', '--cached', '--name-only', '-z')
        unstaged = scoped('diff', '--name-only', '-z')
        untracked = scoped('ls-files', '--others', '--exclude-standard', '-z')
        all_staged = [p for p in git(root, 'diff', '--cached', '--name-only', '-z').split('\0') if p]
        outside = sorted(set(all_staged) - set(staged))
        tracked_runtime = [p for p in scoped('ls-files', '-z')
                           if '/.runtime/' in '/' + p or '/temp/' in '/' + p]
        if outside:
            finding('UNVERIFIED', 'OTHER_STAGED_FILES', outside)
        if tracked_runtime:
            finding('UNVERIFIED', 'TRACKED_RUNTIME', tracked_runtime)
        workspace = dict(repo=str(root), staged=staged, unstaged=unstaged,
                         untracked=untracked, outsideStaged=outside)
        add_workspace(root)
    except ValueError as error:
        not_git = 'not a git repository' in str(error)
        if not not_git:
            finding('FAIL' if require_clean else 'UNVERIFIED', 'GIT_INSPECTION_FAILED', str(error))
        workspace = dict(repo=None, commit='NOT_APPLICABLE' if not_git else 'UNVERIFIED', reason=str(error))
    for path in getattr(args, 'workspace_repo', []):
        try:
            add_workspace(Path(path).resolve(strict=True))
        except (OSError, ValueError) as error:
            finding('FAIL' if require_clean else 'UNVERIFIED', 'WORKSPACE_INSPECTION_FAILED',
                    dict(repo=str(path), reason=str(error)))
    if args.stage == 'cleanup':
        if not args.retained_at:
            finding('FAIL', 'RETENTION_REQUIRED', '明确已保存正式交付的长期目录。')
        else:
            retained = Path(args.retained_at).resolve(strict=True)
            removed_roots = [directory, *(Path(w['repo']) for w in workspaces)]
            if any(retained == root or root in retained.parents for root in removed_roots):
                finding('FAIL', 'RETENTION_IN_SOURCE', '交付保留位置必须在将回收的工作区之外。')
            for item in files:
                if item['kind'] not in ('formal', 'legacy-record'):
                    continue
                original, saved = directory / item['path'], retained / item['path']
                if not saved.is_file() or hashlib.sha256(original.read_bytes()).digest() != hashlib.sha256(saved.read_bytes()).digest():
                    finding('FAIL', 'RETENTION_MISMATCH', item['path'])
    result = 'FAIL' if any(f['level'] == 'FAIL' for f in findings) else ('UNVERIFIED' if findings or deferred else 'PASS')
    return dict(result=result, stage=args.stage, changeDir=str(directory), files=files,
                workspace=workspace, workspaces=workspaces, findings=findings, deferred=deferred,
                authorizationRef=args.defer_docs_ref,
                semanticReview='required; inventory is not design verify or workspace discovery')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--change-dir', required=True)
    parser.add_argument('--stage', required=True, choices=('domain', 'design', 'implementation', 'delivery', 'test', 'archive', 'cleanup'))
    parser.add_argument('--spec-design', action='append', default=[])
    parser.add_argument('--changed-api', nargs=3, action='append', default=[], metavar=('SERVICE', 'METHOD', 'PATH'),
                        help='Check a known added or modified HTTP endpoint in both current documents; repeat for delivery')
    parser.add_argument('--required-file', action='append', default=[], help='An explicitly agreed root artifact; not a blanket requirement for every change')
    parser.add_argument('--workspace-repo', action='append', default=[], help='Actual related Git worktree; repeat for business and test workspaces')
    parser.add_argument('--require-clean', action='store_true', help='Fail if any inspected whole worktree has staged, unstaged or untracked changes')
    parser.add_argument('--defer-docs-ref', help='Existing explicit user instruction; the caller must verify authorization')
    parser.add_argument('--retained-at')
    args = parser.parse_args()
    try:
        result = inventory(args)
        print(json.dumps(result, ensure_ascii=False))
        return 1 if result['result'] == 'FAIL' else 0
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    raise SystemExit(main())
