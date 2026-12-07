from os import environ
from pathlib import Path
from subprocess import run
from sys import argv
from tempfile import TemporaryDirectory

native = argv[1]


def git(repo, *args, input=None, env=None):
    data = input.encode('utf-8') if input is not None else None
    return run(('git', '-C', str(repo), *args), input=data, env=env,
               capture_output=True, check=True).stdout.decode('utf-8')


def invoke(repo, command, *args):
    return run((native, command, str(repo), *args), capture_output=True, encoding='utf-8')


def log(repo, *args):
    result = invoke(repo, 'log', *args)
    result.check_returncode()
    fields = result.stdout.splitlines()
    assert len(fields) % 4 == 0, fields
    return [(oid, int(timestamp), bytes.fromhex(author).decode(), bytes.fromhex(summary).decode())
            for oid, timestamp, author, summary in zip(*[iter(fields)] * 4)]


def diff(repo, *args):
    result = invoke(repo, 'diff', *args)
    result.check_returncode()
    *records, status = result.stdout.splitlines()
    assert status in ('T 0', 'T 1'), status
    files = {}
    for record in records:
        if record.startswith('F '):
            _, kind, binary, path = record.split(' ')
            name = bytes.fromhex(path).decode()
            assert name not in files, name
            lines = []
            files[name] = (kind, binary == '1', lines)
        else:
            marker, origin, old, new, content = record.split(' ', 4)
            assert marker == 'L', record
            lines.append((origin, int(old), int(new), bytes.fromhex(content)))
    return status == 'T 1', files


def review(repo):
    result = invoke(repo, 'review')
    result.check_returncode()
    lines = result.stdout.splitlines()
    return lines[:3], lines[3:]

def commit(repo, snapshot):
    return run((native, 'commit', str(repo), *snapshot), capture_output=True).returncode


def init_repo(repo, algorithm):
    git(repo, 'init', '-b', 'master', '--object-format=' + algorithm)
    git(repo, 'config', 'core.autocrlf', 'false')
    git(repo, 'config', 'core.quotepath', 'false')
    git(repo, 'config', 'core.hooksPath', '.git/no-hooks')
    git(repo, 'config', 'commit.gpgsign', 'false')


def test_review_and_commit(algorithm):
    with TemporaryDirectory() as tmp:
        repo = Path(tmp).resolve()
        init_repo(repo, algorithm)
        (repo / '冒頭.md').write_text('夜明け', encoding='utf-8')
        (repo / '削除.txt').write_text('消える原稿', encoding='utf-8')
        (repo / '.gitignore').write_text('無視.txt\n', encoding='utf-8')
        git(repo, 'add', '.')
        git(repo, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@localhost', 'commit', '-m', 'initial')
        initial, clean = review(repo)
        assert clean == []
        assert commit(repo, initial) == 4
        index = (repo / '.git/index').read_bytes()

        (repo / '冒頭.md').write_text('庭に霧が降りた。', encoding='utf-8')
        (repo / '削除.txt').unlink()
        (repo / '追加.txt').write_text('次の章。', encoding='utf-8')
        (repo / '無視.txt').write_text('対象外', encoding='utf-8')
        (repo / '.novellog-save-abcd').mkdir()
        (repo / '.novellog-save-abcd' / 'draft').write_text('一時ファイル', encoding='utf-8')
        create_symlink(repo)
        draft, changes = review(repo)
        assert sorted(changes) == sorted(['3:冒頭.md', '2:削除.txt', '1:追加.txt']), changes
        assert (repo / '.git/index').read_bytes() == index

        (repo / '冒頭.md').write_text('庭に雨が降り出した。', encoding='utf-8')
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


def create_symlink(repo):
    try:
        (repo / 'リンク.txt').symlink_to('冒頭.md')
    except OSError as error:
        if getattr(error, 'winerror', None) != 1314:
            raise
        print('Windows symlink creation requires privileges. Git symlink mode is tested separately.')


def commit_at(repo, message, timestamp):
    env = dict(environ, GIT_AUTHOR_DATE='1700000000 +0000', GIT_COMMITTER_DATE=f'{timestamp} +0000')
    git(repo, '-c', 'user.name=凪', '-c', 'user.email=fixture@localhost',
        'commit', '--no-gpg-sign', '-m', message, env=env)
    return git(repo, 'rev-parse', 'HEAD').strip()


def test_log_and_diff(algorithm):
    with TemporaryDirectory() as tmp:
        repo = Path(tmp).resolve()
        init_repo(repo, algorithm)
        assert log(repo) == []
        assert diff(repo) == (False, {})
        (repo / '.gitignore').write_bytes('無視.txt\n'.encode())
        (repo / '冒頭.md').write_bytes('朝\r\n古い本文\r\n夜'.encode())
        (repo / '削除.txt').write_bytes(b'delete me\n')
        assert diff(repo, '') == (False, {
            '.gitignore': ('added', False, [('+', -1, 1, '無視.txt'.encode())]),
            '冒頭.md': ('added', False, [('+', -1, i, line.encode())
                                       for i, line in enumerate(('朝', '古い本文', '夜'), 1)]),
            '削除.txt': ('added', False, [('+', -1, 1, b'delete me')]),
        })

        git(repo, 'add', '.')
        root = commit_at(repo, '初稿\n本文はサマリーに含めません。', 1700000300)
        assert len(root) == (40 if algorithm == 'sha1' else 64)
        before = diff(repo, root)
        assert before[0] is False and set(before[1]) == {'.gitignore', '冒頭.md', '削除.txt'}
        assert before[1]['冒頭.md'][2] == [('+', -1, i, line.encode())
                                            for i, line in enumerate(('朝', '古い本文', '夜'), 1)]
        assert diff(repo) == (False, {})
        assert log(repo) == [(root, 1700000300, '凪', '初稿')]
        assert log(repo.as_posix() + '/') == log(repo)
        assert diff(repo.as_posix() + '/', root) == before

        (repo / '冒頭.md').write_bytes('朝\r\n新しい本文\r\n夜'.encode())
        (repo / '削除.txt').unlink()
        (repo / '章').mkdir()
        (repo / '章' / '追加.txt').write_bytes(b'first\n\nlast')
        (repo / '画像.bin').write_bytes(b'abc\0def\n')
        (repo / '無視.txt').write_bytes(b'ignored')
        for prefix in ('.novellog-import-', '.novellog-save-'):
            temp = repo / '章' / (prefix + 'fixture')
            temp.mkdir()
            (temp / 'draft.txt').write_bytes(b'temporary draft')
        create_symlink(repo)

        expected = {
            '冒頭.md': ('modified', False, [('=', 1, 1, '朝'.encode()),
                                           ('-', 2, -1, '古い本文'.encode()),
                                           ('+', -1, 2, '新しい本文'.encode()),
                                           ('=', 3, 3, '夜'.encode())]),
            '削除.txt': ('deleted', False, [('-', 1, -1, b'delete me')]),
            '章/追加.txt': ('added', False, [('+', -1, 1, b'first'), ('+', -1, 2, b''),
                                           ('+', -1, 3, b'last')]),
            '画像.bin': ('added', True, []),
        }
        index = (repo / '.git/index').read_bytes()
        assert diff(repo) == (False, expected)
        assert (repo / '.git/index').read_bytes() == index

        git(repo, 'add', '-u')
        git(repo, 'add', '章/追加.txt', '画像.bin', '章/.novellog-save-fixture/draft.txt')
        link = git(repo, 'hash-object', '-w', '--stdin', input='冒頭.md').strip()
        git(repo, 'update-index', '--add', '--cacheinfo', f'120000,{link},リンク.txt')
        git(repo, 'update-index', '--add', '--cacheinfo', f'160000,{root},subproject')
        child = commit_at(repo, '改稿', 1700000100)
        assert diff(repo, child) == (False, expected)
        assert diff(repo, root) == before
        assert log(repo) == [(child, 1700000100, '凪', '改稿'), (root, 1700000300, '凪', '初稿')]
        assert log(repo, '1') == [(child, 1700000100, '凪', '改稿')]
        assert diff(repo) == (False, {})
        assert invoke(repo, 'diff', 'master').returncode == 1
        assert invoke(repo, 'diff', root[:-1]).returncode == 1
        assert invoke(repo / '章', 'log').returncode == 1
        assert invoke(repo / '.git', 'diff').returncode == 1

        head_tree = git(repo, 'rev-parse', 'HEAD^{tree}').strip()
        root_tree = git(repo, 'rev-parse', f'{root}^{{tree}}').strip()
        identity = ('-c', 'user.name=Fixture', '-c', 'user.email=fixture@localhost')
        side = git(repo, *identity, 'commit-tree', root_tree, '-p', root, '-m', 'side').strip()
        merge = git(repo, *identity, 'commit-tree', head_tree, '-p', child, '-p', side, '-m', 'merge').strip()
        git(repo, 'update-ref', 'refs/heads/master', merge)
        assert diff(repo, merge) == (False, {})
        oids = [entry[0] for entry in log(repo)]
        assert oids[0] == merge and oids[-1] == root and set(oids[1:-1]) == {child, side}, oids


def test_limits(algorithm):
    with TemporaryDirectory() as tmp:
        repo = Path(tmp).resolve()
        init_repo(repo, algorithm)
        chapter = repo / 'chapter.txt'
        chapter.write_bytes(b'text\n' * 2000)
        truncated, files = diff(repo)
        assert not truncated and len(files['chapter.txt'][2]) == 2000
        chapter.write_bytes(b'text\n' * 2001)
        truncated, files = diff(repo)
        assert truncated and len(files['chapter.txt'][2]) == 2000

        chapter.write_bytes(b'x' * (512 * 1024) + b'\n')
        (repo / '.gitattributes').write_bytes(b'chapter.txt diff\n')
        truncated, files = diff(repo)
        assert truncated and files['chapter.txt'] == ('added', True, [])
        git(repo, 'add', '.')
        root = commit_at(repo, 'large file', 1700000300)
        assert diff(repo, root) == (truncated, files)
        chapter.write_bytes(b'')
        assert diff(repo)[1]['chapter.txt'] == ('modified', True, [])
        chapter.write_bytes(b'x' * (512 * 1024) + b'\n')

        for index in range(2):
            (repo / f'draft-{index}').write_bytes((b'x' * 1024 + b'\n') * 256)
        truncated, files = diff(repo)
        assert not truncated and sum(len(line[3]) for _, _, lines in files.values() for line in lines) == 512 * 1024
        (repo / 'draft-2').write_bytes(b'x\n')
        truncated, files = diff(repo)
        assert truncated and files['draft-2'][2] == []
        for path in repo.glob('draft-*'):
            path.unlink()

        for index in range(200):
            (repo / f'draft-{index:03}').write_bytes(b'text\n')
        assert len(diff(repo)[1]) == 200 and diff(repo)[0] is False
        (repo / 'draft-200').write_bytes(b'text\n')
        truncated, files = diff(repo)
        assert truncated and len(files) == 200

        history = []
        for number in range(505):
            subject = f'Entry {number}'
            history.append(f'commit refs/heads/master\ncommitter Fixture <fixture@localhost> '
                           f'{1700000400 + number} +0000\ndata {len(subject)}\n{subject}\n'
                           + (f'from {root}\n' if number == 0 else '') + '\n')
        git(repo, 'fast-import', '--quiet', input=''.join(history))
        entries = log(repo, '10000')
        assert len(entries) == 500
        assert [entry[3] for entry in entries] == [f'Entry {n}' for n in range(504, 4, -1)]
        assert log(repo, '0') == log(repo) == entries[:50]


for algorithm in ('sha1', 'sha256'):
    test_review_and_commit(algorithm)
    test_log_and_diff(algorithm)
    test_limits(algorithm)
    print(algorithm, 'review, commit, log, diff and truncation verified')
