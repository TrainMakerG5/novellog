from pathlib import Path
from subprocess import run
from sys import argv
from tempfile import TemporaryDirectory

native = argv[1]


def git(repo, *args):
    return run(
        ('git', '-C', str(repo), *args),
        capture_output=True,
        text=True,
        check=True,
    ).stdout


def fetch(repo, branch, strict=False):
    cmd = 'fetch-strict' if strict else 'fetch'
    result = run((native, cmd, str(repo), branch), capture_output=True, text=True)
    if result.returncode != 0:
        return result.returncode, None
    lines = result.stdout.splitlines()
    return 0, {
        'branch': lines[0],
        'head': lines[1],
        'remoteHead': lines[2] or None,
        'ahead': int(lines[3]),
        'behind': int(lines[4]),
    }


def push(repo, branch, head):
    return run((native, 'push', str(repo), branch, head), capture_output=True).returncode


def fast_forward(repo, branch, head, target):
    return run(
        (native, 'fast-forward', str(repo), branch, head, target),
        capture_output=True,
    ).returncode


for algorithm in ('sha1', 'sha256'):
    with TemporaryDirectory() as tmp:
        root = Path(tmp)
        remote = root / 'remote.git'
        local = root / 'local'
        other = root / 'other'
        follower = root / 'follower'

        git(root, 'init', '--bare', '-b', 'master', '--object-format=' + algorithm, str(remote))
        git(root, 'init', '-b', 'master', '--object-format=' + algorithm, str(local))
        git(local, 'remote', 'add', 'origin', remote.as_uri())

        (local / '冒頭.md').write_text('夜明け')
        (local / '.gitignore').write_text('無視.txt\n')
        git(local, 'add', '.')
        git(
            local,
            '-c', 'user.name=Fixture',
            '-c', 'user.email=fixture@localhost',
            'commit', '-m', 'initial',
        )
        initial_head = git(local, 'rev-parse', 'HEAD').strip()
        git(local, 'push', '-u', 'origin', 'master')

        git(root, 'clone', remote.as_uri(), str(other))
        git(root, 'clone', remote.as_uri(), str(follower))

        # file:// URL は strict モードでは拒否されることを確認します。
        rc_strict, _ = fetch(local, 'master', strict=True)
        assert rc_strict == 1, rc_strict

        # 同期済み状態での fetch を確認します。
        rc, info = fetch(local, 'master')
        assert rc == 0 and info == {
            'branch': 'master',
            'head': initial_head,
            'remoteHead': initial_head,
            'ahead': 0,
            'behind': 0,
        }, (rc, info)

        # ローカル先行コミットを作成し、古い head での push 拒否と通常 push 成功を確認します。
        (local / '冒頭.md').write_text('朝霧')
        git(local, 'add', '冒頭.md')
        git(
            local,
            '-c', 'user.name=Fixture',
            '-c', 'user.email=fixture@localhost',
            'commit', '-m', 'local1',
        )
        local_head = git(local, 'rev-parse', 'HEAD').strip()

        rc, info = fetch(local, 'master')
        assert rc == 0 and info['ahead'] == 1 and info['behind'] == 0, (rc, info)
        assert push(local, 'master', initial_head) == 9  # sync_stale
        assert push(local, 'master', local_head) == 0
        assert git(remote, 'rev-parse', 'master').strip() == local_head

        # 別クローンでさらに進めて push し、follower で fast-forward を検証します。
        git(other, 'pull', '--ff-only')
        (other / '冒頭.md').write_text('昼下がり')
        git(other, 'add', '冒頭.md')
        git(
            other,
            '-c', 'user.name=Other',
            '-c', 'user.email=other@localhost',
            'commit', '-m', 'remote2',
        )
        git(other, 'push', 'origin', 'master')
        remote_head = git(other, 'rev-parse', 'HEAD').strip()

        # local が別コミットを作ると非 fast-forward で push 拒否され、競合状態になります。
        (local / '冒頭.md').write_text('夕暮れ')
        git(local, 'add', '冒頭.md')
        git(
            local,
            '-c', 'user.name=Fixture',
            '-c', 'user.email=fixture@localhost',
            'commit', '-m', 'diverge',
        )
        diverge_head = git(local, 'rev-parse', 'HEAD').strip()
        assert push(local, 'master', diverge_head) == 6  # sync_non_fast_forward

        rc, info = fetch(local, 'master')
        assert rc == 0 and info['ahead'] == 1 and info['behind'] == 1, (rc, info)
        assert fast_forward(local, 'master', diverge_head, remote_head) == 7  # sync_not_fast_forward

        # follower で dirty 検出、一時ディレクトリ除外、fast-forward 成功を確認します。
        rc, f_info = fetch(follower, 'master')
        assert rc == 0 and f_info['ahead'] == 0 and f_info['behind'] == 2, (rc, f_info)

        (follower / 'dirty.txt').write_text('未コミット')
        assert fast_forward(follower, 'master', initial_head, remote_head) == 8  # sync_dirty
        (follower / 'dirty.txt').unlink()

        (follower / '無視.txt').write_text('対象外')
        (follower / '.novellog-save-1234').mkdir()
        (follower / '.novellog-save-1234' / 'draft.txt').write_text('一時')
        (follower / '.novellog-import-5678').mkdir()
        (follower / '.novellog-import-5678' / 'temp.txt').write_text('取込')

        assert fast_forward(follower, 'master', initial_head, remote_head) == 0
        assert git(follower, 'rev-parse', 'HEAD').strip() == remote_head
        assert (follower / '冒頭.md').read_text() == '昼下がり'
        assert (follower / '.novellog-save-1234' / 'draft.txt').read_text() == '一時'
        assert git(follower, 'diff', '--cached') == ''
        assert fast_forward(follower, 'master', initial_head, remote_head) == 9  # sync_stale

        print(algorithm, 'fetch, push, non-fast-forward, dirty check, and fast-forward verified')
