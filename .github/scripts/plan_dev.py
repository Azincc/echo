"""Plan each new dev commit against the latest stable release, not job finish time."""
import json
import os
import re
import subprocess
import sys


def git(*args):
    return subprocess.check_output(['git', *args], encoding='utf-8').strip()


def stable_tags():
    tags = git('tag', '--list', 'v*', '--sort=-version:refname').splitlines()
    return [t for t in tags if re.fullmatch(r'v\d+\.\d+\.\d+', t)]


def build_number(tag):
    spec = git('show', f'{tag}:pubspec.yaml')
    match = re.search(rf'^version:\s*{re.escape(tag[1:])}\+(\d+)\s*$', spec, re.M)
    if not match:
        raise ValueError(f'{tag} does not match its pubspec.yaml')
    return int(match[1])


def check_stable(tag):
    tags = stable_tags()
    previous = tags[tags.index(tag) + 1:]
    if previous and build_number(tag) <= build_number(previous[0]):
        raise ValueError(f'Increase the pubspec build number above {previous[0]} for cross-channel upgrades')


def plan(before, head):
    # Never replay the entire repository when dev is first pushed. A merge
    # integrates its side branch as one dev commit, not a series of untrusted jobs.
    if not before or set(before) == {'0'}:
        before = 'origin/main'
    commits = git('rev-list', '--first-parent', '--reverse', f'{before}..{head}').splitlines()
    if not commits:
        commits = [head]
    if len(commits) > 256:
        raise ValueError('Push at most 256 dev commits together (Actions matrix limit)')

    tag = stable_tags()[0]
    base = tag[1:]
    build = build_number(tag)
    prefix, patch = base.rsplit('.', 1)
    matrix = []
    for sha in commits:
        # Count all ancestors unique to this commit. The count strictly increases
        # along dev, even when a merge brings in more main commits.
        n = int(git('rev-list', '--count', f'{tag}..{sha}'))
        if not 0 < n < 10000:
            raise ValueError(f'{sha} is already released or outside the dev build range')
        matrix.append({
            'sha': sha,
            'version': f'{prefix}.{int(patch) + 1}-dev.{n}',
            'base': base,
            'build': build,
            'ios_build': f'{build}.{n // 100}.{n % 100}',
        })
    return {'include': matrix}


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--check-stable':
        check_stable(sys.argv[2])
        sys.exit(0)
    sha = os.environ['GITHUB_SHA']
    before = os.environ.get('BEFORE') if os.environ['GITHUB_EVENT_NAME'] == 'push' else sha
    matrix = plan(before, sha)
    print('matrix=' + json.dumps(matrix, separators=(',', ':')))
