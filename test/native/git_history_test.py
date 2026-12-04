from pathlib import Path
from subprocess import run
from sys import argv
from tempfile import TemporaryDirectory

native = argv[1]

def git(repo, *args):
    return run(('git', '-C', str(repo), *args), capture_output=True, text=True, check=True).stdout

def review(repo):
    result = run((native, 'review', str(repo)), capture_output=True, text=True, check=True)
    lines = result.stdout.splitlines()
    return lines[:3], lines[3:]

def commit(repo, snapshot):
    return run((native, 'commit', str(repo), *snapshot), capture_output=True).returncode

for algorithm in ('sha1', 'sha256'):
    with TemporaryDirectory() as tmp:
        repo = Path(tmp)
        git(repo, 'init', '-b', 'master', '--object-format=' + algorithm)
        (repo / '冒頭.md').write_text('夜明け')
        (repo / '削除.txt').write_text('消える原稿')
        (repo / '.gitignore').write_text('無視.txt\n')
        git(repo, 'add', '.')
        git(repo, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@localhost', 'commit', '-m', 'initial')
        initial, clean = review(repo)
        assert clean == []
        assert commit(repo, initial) == 4
        index = (repo / '.git/index').read_bytes()

        (repo / '冒頭.md').write_text('庭に霧が降りた。')
        (repo / '削除.txt').unlink()
        (repo / '追加.txt').write_text('次の章。')
        (repo / '無視.txt').write_text('対象外')
        (repo / '.novellog-save-abcd').mkdir()
        (repo / '.novellog-save-abcd' / 'draft').write_text('一時ファイル')
        (repo / 'リンク.txt').symlink_to('冒頭.md')
        draft, changes = review(repo)
        assert sorted(changes) == sorted(['3:冒頭.md', '2:削除.txt', '1:追加.txt']), changes
        assert (repo / '.git/index').read_bytes() == index

        (repo / '冒頭.md').write_text('庭に雨が降り出した。')
        assert commit(repo, draft) == 3
        assert git(repo, 'rev-parse', 'HEAD').strip() == initial[1]
        assert (repo / '.git/index').read_bytes() == index

        latest, _ = review(repo)
        assert commit(repo, latest) == 0
        assert git(repo, 'show', 'HEAD:冒頭.md') == '庭に雨が降り出した。'
        assert git(repo, 'log', '-1', '--format=%s %an %ae').strip() == '改稿を記録 Fixture fixture@localhost'
        assert git(repo, 'rev-parse', 'HEAD^').strip() == initial[1]
        assert git(repo, 'ls-tree', '-r', '--name-only', 'HEAD').count('\n') == 3
        assert git(repo, 'diff', '--cached') == ''
        assert review(repo)[1] == []
        assert commit(repo, latest) == 3
        print(algorithm, 'clean, add/modify/delete, ignored files, stale preview, committed index and worktree verified')
