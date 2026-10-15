"""Read-only remote delivery and Git worktree eligibility checks for Flow archive."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys


def git(repo, *args, check=True):
    result = subprocess.run(['git', '--no-optional-locks', '-c', 'core.longpaths=true',
                             '-C', str(repo), *args], capture_output=True,
                            encoding='utf-8', errors='replace', timeout=30,
                            env={**os.environ, 'GIT_TERMINAL_PROMPT': '0'})
    if check and result.returncode:
        # Remote errors may contain credential-bearing URLs; do not echo stderr.
        raise ValueError(f'git {args[0]} exit={result.returncode}')
    return result


def revision(repo, ref):
    return git(repo, 'rev-parse', '--verify', '--end-of-options', ref + '^{commit}').stdout.strip()


def finish(findings, **fields):
    result = 'FAIL' if any(f['level'] == 'FAIL' for f in findings) else ('UNVERIFIED' if findings else 'PASS')
    return dict(result=result, findings=findings, **fields)


def remote_proof(args):
    repo = Path(git(args.repo, 'rev-parse', '--show-toplevel').stdout.strip()).resolve()
    target = args.remote + '/' + args.branch
    if args.remote not in git(repo, 'remote').stdout.splitlines():
        return finish([dict(level='UNVERIFIED', code='REMOTE_NOT_CONFIGURED')], repo=str(repo), target=target)
    git(repo, 'check-ref-format', 'refs/heads/' + args.branch)
    response = git(repo, 'ls-remote', '--exit-code', '--refs', args.remote,
                   'refs/heads/' + args.branch, check=False)
    if response.returncode:
        code = 'REMOTE_BRANCH_MISSING' if response.returncode == 2 else 'REMOTE_READ_FAILED'
        return finish([dict(level='UNVERIFIED', code=code)], repo=str(repo), target=target)
    rows = response.stdout.splitlines()
    if len(rows) != 1 or len(rows[0].split()) != 2:
        raise ValueError('远端分支响应不能唯一解析')
    remote_head = rows[0].split()[0]
    if git(repo, 'cat-file', '-e', remote_head + '^{commit}', check=False).returncode:
        return finish([dict(level='UNVERIFIED', code='REMOTE_OBJECT_MISSING',
                            detail='先更新指定远端分支，再核验；不以缓存引用代替实际远端')],
                      repo=str(repo), target=target, remoteHead=remote_head)
    findings, commits = [], []
    for ref in args.commit:
        oid = revision(repo, ref)
        checked = git(repo, 'merge-base', '--is-ancestor', oid, remote_head, check=False)
        if checked.returncode not in (0, 1):
            raise ValueError('提交祖先关系无法核验')
        commits.append(dict(requested=ref, commit=oid, included=checked.returncode == 0))
        if checked.returncode:
            findings.append(dict(level='UNVERIFIED', code='COMMIT_NOT_PROVEN', commit=oid,
                                 detail='未证明目标分支包含此提交；squash/rebase须另核对交付映射'))
    return finish(findings, repo=str(repo), target=target, remoteHead=remote_head, commits=commits)


def cleanup_proof(args):
    repo = Path(git(args.repo, 'rev-parse', '--show-toplevel').stdout.strip()).resolve()
    key = lambda path: os.path.normcase(str(Path(path).resolve()))
    records = []
    for block in git(repo, 'worktree', 'list', '--porcelain', '-z').stdout.split('\0\0'):
        record = dict(token.partition(' ')[::2] for token in block.split('\0') if token)
        if record:
            records.append(record)
    current = next((r for r in records if key(r.get('worktree', '')) == key(repo)), None)
    findings = []
    if current is None:
        findings.append(dict(level='FAIL', code='WORKTREE_NOT_REGISTERED'))
    if records and key(records[0].get('worktree', '')) == key(repo):
        findings.append(dict(level='FAIL', code='PRIMARY_WORKTREE'))
    if current and ('locked' in current or 'prunable' in current):
        findings.append(dict(level='FAIL', code='WORKTREE_LOCKED_OR_PRUNABLE'))
    status = git(repo, 'status', '--porcelain=v1', '-z', '--untracked-files=all').stdout
    if status:
        findings.append(dict(level='FAIL', code='UNSAVED_WORKSPACE', detail=status))
    head = revision(repo, 'HEAD')
    source_branch = (current or {}).get('branch', '')
    retained, included = [], False
    for ref in args.retained_ref:
        named = git(repo, 'rev-parse', '--symbolic-full-name', '--verify', '--end-of-options', ref).stdout.strip()
        if not named.startswith(('refs/heads/', 'refs/remotes/')) or named == source_branch:
            findings.append(dict(level='UNVERIFIED', code='RETENTION_REF_REQUIRED', ref=ref))
            continue
        target = revision(repo, named)
        checked = git(repo, 'merge-base', '--is-ancestor', head, target, check=False)
        if checked.returncode not in (0, 1):
            raise ValueError('保留提交关系无法核验')
        retained.append(dict(ref=named, commit=target, includesHead=checked.returncode == 0))
        included = included or checked.returncode == 0
    if not included:
        findings.append(dict(level='UNVERIFIED', code='HEAD_NOT_RETAINED'))
    return finish(findings, repo=str(repo), head=head, retained=retained,
                  semanticReview='required: ownership, active resources, retained artifacts and evidence references')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest='action', required=True)
    for name in ('check-merge', 'check-push'):
        command = actions.add_parser(name)
        command.add_argument('--repo', required=True)
        command.add_argument('--remote', default='origin')
        command.add_argument('--branch', default='main' if name == 'check-merge' else None,
                             required=name == 'check-push')
        command.add_argument('--commit', action='append', required=True)
    cleanup = actions.add_parser('check-cleanup')
    cleanup.add_argument('--repo', required=True)
    cleanup.add_argument('--retained-ref', action='append', required=True)
    args = parser.parse_args()
    try:
        result = cleanup_proof(args) if args.action == 'check-cleanup' else remote_proof(args)
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        result = finish([dict(level='UNVERIFIED', code='INSPECTION_FAILED', detail=str(error))])
    print(json.dumps(dict(action=args.action, **result), ensure_ascii=False))
    return {'PASS': 0, 'FAIL': 1, 'UNVERIFIED': 2}[result['result']]


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    raise SystemExit(main())
