# アーキテクチャと技術選定

Flutter と Dart で Android アプリを構築し、Material 3 を使う。UI はプロジェクト一覧、ファイル一覧、執筆画面を分ける。Dart のローカルファイル層にパスの検査、読み書き、名前変更、削除を集約する。エディタは編集中の状態と IME を管理し、保存先の処理はファイル層に委ねる。プロジェクトはアプリのデータフォルダ内のディレクトリで管理する。Phase 1 の設定と直近アクセスには JSON を使用できるため、SQLite は検索索引などが必要になった時点で再検討する。

## Git と認証

Phase 2 の第一候補として libgit2 と Dart FFI を採用する。C 実装を Android と将来の Windows・iOS で共有でき、HTTPS の資格情報をコールバックで渡せる。GPLv2 とリンク例外が適用される。Android NDK で ABI ごとにビルドし、TLS の証明書検証、成果物のライセンス表示、ライブラリ更新を管理する。認証付きクローンと同期を実機で検証してから採用を確定する。 [libgit2](https://libgit2.org/) · [資格情報 API](https://libgit2.org/docs/reference/main/credential/index.html)

JGit は Java 実装で EDL 1.0。JVM 側の保守は容易だが、Android で依存 API の互換性を検証する必要があり、iOS 対応時に別実装が必要になる。Git CLI の同梱は Android 向けバイナリとプロセス管理が必要になる。GitHub REST API はアカウントやリポジトリの列挙には使えるが、オフラインの Git 操作を提供しない。 [Eclipse JGit](https://projects.eclipse.org/projects/technology.jgit)

認証の第一候補は GitHub App のデバイスフロー。選択したリポジトリに対する Contents の読み書きと Metadata の読み取りを使う。端末へのクライアント秘密情報の同梱を避け、取得したトークンは OS の安全なストレージに保管する。更新トークンの取り扱いは登録構成と合わせて検証する。OAuth App の repo スコープは権限範囲が広く、fine-grained PAT の手入力は試験導入時の候補に留める。 [GitHub App のユーザー認証](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app)

将来の Git インターフェースは clone、status、commit、fetch、統合、push、diff、log を提供し、保存処理と分離する。同期状態、認証、役割の認識、作品設定の解析は各機能の追加時に分離する。
