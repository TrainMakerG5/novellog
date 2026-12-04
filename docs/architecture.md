# アーキテクチャと技術選定

Flutter と Dart で Android アプリを構築し、Material 3 を採用する。責務ごとに次の 3 層へモジュールを分離する。

- **UI 層（`lib/main.dart`, `lib/editor.dart`, `lib/ui/`）**: プロジェクト一覧、ファイル一覧、ごみ箱、執筆画面、共通ダイアログへ分割する。各一覧画面は描画処理の中でファイル操作を直接呼ばず、状態として読み込んだ結果を保持し、失敗時はエラー表示と再読み込みへフォールバックする。
- **編集状態層（`lib/editor_controller.dart`）**: `DraftEditorController` が確定済みテキスト、IME 変換状態、デバウンス自動保存、保存失敗理由、文字数と行数の集計キャッシュを管理し、永続化はローカルファイル層へ委ねる。
- **ローカルファイル層（`lib/local_library.dart`）**: `LocalLibrary` と `Draft` にパス境界とシンボリックリンクの検査、UTF-8・BOM・改行コードの検証と正規化、原子的書き込み、設定ファイル、ごみ箱の退避・復元・完全削除を集約する。

作品はアプリ専用のデータ領域内のディレクトリで管理する。Phase 1 の設定、最近開いた一覧、ごみ箱メタデータには JSON を使用し、SQLite は検索索引などが必要になった時点で再検討する。

## Git と認証

Phase 2 の Git 実装は、第一候補として libgit2 と Dart FFI を採用する。C 実装を Android と将来の Windows・iOS で共有でき、HTTPS の資格情報をコールバックで渡せる点が利点である。ライセンスは GPLv2 とリンク例外が適用される。Android NDK で ABI ごとにビルドし、TLS 証明書検証、成果物のライセンス表示、ライブラリ更新を管理する。Android 実機でのクローンと、同期処理での採用は今後検証する。[libgit2](https://libgit2.org/) · [資格情報 API](https://libgit2.org/docs/reference/main/credential/index.html)

比較候補の JGit は EDL 1.0 の Java 実装であり、JVM 側の保守は容易だが、Android での依存 API 互換性の検証が必要となり、将来の iOS 対応時には別実装が求められる。Git CLI の同梱は Android 向けバイナリの配布とプロセス管理が必要になる。また、GitHub REST API はアカウントやリポジトリの列挙には有用だが、オフラインでの Git 操作を提供しない。[Eclipse JGit](https://projects.eclipse.org/projects/technology.jgit)

認証の第一候補は GitHub App のデバイスフローとする。選択したリポジトリに対する Contents の読み書きと Metadata の読み取りのみを要求する。端末へのクライアント秘密情報の同梱を避け、取得したトークンは OS の安全なストレージに保管する。更新トークンの取り扱いはアプリ登録構成と合わせて検証する。OAuth App の `repo` スコープは権限範囲が広すぎるため避け、fine-grained PAT の手入力は試験導入時の候補に留める。[GitHub App のユーザー認証](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app)

将来の Git インターフェースは `clone`、`status`、`commit`、`fetch`、統合、`push`、`diff`、`log` を提供し、ローカル保存処理と分離する。同期状態、認証、ディレクトリ役割の推定、作品設定の解析も、各機能の追加時に独立したモジュールとして分離する。


## デバイスフローの実装

GitHub の認証とアクセス可能なリポジトリの列挙は `GitHubConnection` に集約する。Flutter の `http` で通信し、承認ページは `url_launcher` でシステムブラウザーに開く。Android での資格情報の保管には `flutter_secure_storage` を使う。クライアント ID はビルド設定から受け取り、トークンと有効期限は端末に保持する。期限が近いときは次のリポジトリ一覧取得前に更新する。デバイスフローで取得したトークンの更新にはクライアントシークレットが不要である。 [トークンの更新](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens)

リポジトリ一覧は GitHub App のインストールと、各インストールでユーザーに許可されたリポジトリをページ単位で取得する。リポジトリの検証に必要な最小権限から開始し、読み取り試験では Contents の読み取り、将来の Push の試験では Contents の書き込みを使う。 [インストール用 REST API](https://docs.github.com/en/rest/apps/installations)

## Android でのクローン

Dart の `GitCloner` を Android の MethodChannel と JNI で実装する。クローンはバックグラウンドで処理し、libgit2 1.9.7 と Mbed TLS 3.6.8 を静的リンクする。認証トークンは GitHub HTTPS 接続の認証コールバックに渡し、リモート URL には含めない。端末が信頼する CA で証明書を検証し、HTTP リダイレクトを無効にする。依存ライブラリのライセンスは APK の `assets/licenses` に同梱する。

Android 向けのネイティブ構成は小さな JNI ブリッジに集約した。対応プラットフォーム追加時は同じ Dart インターフェースを使い、FFI を含む接続方法を再検討する。Git オブジェクト形式 SHA-256 には libgit2 の実験的オプションを有効にしている。SHA-1 と SHA-256 の認証付きクローンをローカル HTTPS サーバーで確認した。 [libgit2 1.9.7](https://github.com/libgit2/libgit2/releases/tag/v1.9.7)

既存のプロジェクト保存領域内の非表示の一時ディレクトリに作業ツリーを書き出す。クローン完了後に衝突を再確認し、作業ツリーと `.git` を一緒にプロジェクトとして登録する。プロジェクト名の変更後も Git メタデータは作業ツリーと一緒に移動する。
