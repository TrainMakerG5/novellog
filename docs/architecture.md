# アーキテクチャと技術選定

Flutter と Dart で Android アプリを構築し、Material 3（`material_ui` パッケージ）を採用する。責務ごとにモジュールを分離する。

- **UI 層（`lib/main.dart`, `lib/editor.dart`, `lib/ui/`）**: プロジェクト一覧、ファイル一覧、ごみ箱、執筆画面、検索、作品設定、資料シート、プレビュー（横書き・縦書き）、投稿出力、Git 履歴・差分、文字数推移グラフ、人物相関図、共通ダイアログへ分割する。各画面は描画処理の中でファイル操作を直接呼ばず、状態として読み込んだ結果を保持し、失敗時はエラー表示やフォールバックで安全に復旧する。
- **編集状態層（`lib/editor_controller.dart`）**: `DraftEditorController` が確定済みテキスト、IME 変換状態、デバウンス自動保存、保存失敗理由、文字数と行数の集計キャッシュを管理し、永続化はローカルファイル層へ委ねる。
- **ローカルファイル層（`lib/local_library.dart`）**: `LocalLibrary` と `Draft` にパス境界とシンボリックリンクの検査、UTF-8・BOM・改行コードの検証と正規化、原子的書き込み、設定ファイル、ごみ箱の退避・復元・完全削除を集約する。
- **プロジェクト設定・検索層（`lib/project/`）**: `ProjectConfig`（`project_config.dart`）が `.novellog.json` の解析・未知キー保持・原子的保存・ディレクトリ役割解決・コミットメッセージ展開を担い、`ProjectSearch`（`project_search.dart`）がプロジェクト横断のファイル名・本文検索を担う。
- **小説執筆・組版・出力層（`lib/writing/`）**: `NovelMarkupParser` と `NovelExporter`（`novel_markup.dart`）がルビ・傍点記法の解析と各形式への変換を担当し、`ruby_preview.dart` が `HorizontalNovelPreview`、読み取り専用 `CustomPainter` ベースの `VerticalNovelPreview`（横逆スクロールで右から左へ列組み）、および IME 変換保護付きの `NovelMarkupToolbar` を提供する。縦書き状態での直接編集は今後の検討対象とする。
- **分析・相関図層（`lib/analytics/`）**: `WordCountLog`（`word_count_log.dart`）が書記素単位の文字数集計と日別スナップショット管理を行い、`CharacterGraphAnalyzer`・`CustomRelationStore`・`CharacterGraphLayout`（`character_graph.dart`）が登場人物ファイル抽出、段落共起集計、カスタム関係永続化、円周初期配置＋Fruchterman-Reingold 力学モデルによる決定的レイアウトを担う。

作品はアプリ専用のデータ領域内のディレクトリで管理する。アプリ設定、最近開いた一覧、ごみ箱メタデータに加え、文字数推移ログ（`word_count_log.json`）やカスタム人物関係（`character_relations.json`）も作品ディレクトリの外にある `LocalLibrary.root` 配下へ JSON で保存し、リポジトリ内容と端末固有メタデータを分離する。SQLite はさらなる索引が必要になった時点で再検討する。

## 外観、作品セッション、相関図

- **外観設定（`lib/design/`）**では `AppPreferencesController` が `preferences.json` を永続化し、テーマ変更時のみ発火する `themeListenable` と `NovellogThemeCache` により本文組版等の設定変更で `ThemeData` を再構築しない。スライダー操作時は `persist: false` でメモリプレビューのみ即時反映し、`onChangeEnd` や破棄時の `flush()`（およびデバウンス）でディスクへ書き出す。`NovellogTheme` と `NovellogTokens` が 5 テーマ、明暗と密度に応じた配色・余白・タイポグラフィを供給する。Android 12 以降のアクセント色を MethodChannel `novellog/system_theme` から取得する。本文の組版設定は `DraftEditor` とプレビューに渡す。
- **作品画面（`ProjectWorkspacePage`）**は `IndexedStack` で 4 タブを保持し、画面幅・キーボード・集中モードに応じてナビゲーションを切り替える。`WorkspaceSession` が開いている原稿と再開位置の永続化、ファイル操作後のパス追従（フォルダ改名・移動時の `.novellog.json` 役割パス追従を含む）、同期後の再読み込みを担う。`DraftEditor` は `DraftEditorController` の購読をヘッダー・エラーバナー・下部ステータス行に局所化して文字入力時の不要な再ビルドを抑え、非埋め込み時のファイル切替で保存失敗や IME 変換中を検知した場合は旧バッファと表示メタデータを保持して再試行可能にする。`DraftEditorHandle` を使い、原稿の変更時や履歴・資料へ切り替える前、およびアプリ非アクティブ化時に原稿と相関図の待機中の保存を完了させる。
- **相関図（`lib/graph/`）**では `GraphRepository` が `.novellog/graphs/<id>.graph.json` と `<id>.layout.json` の境界検証・原子的書き込み・資料リンク更新・旧データの取り込みを担う。ノード、エッジ、座標キーは ID 順に正規化する。`GraphEditorController` が編集・フィルタ・自動保存・Undo/Redo を担い、`visibleNodes`・`visibleEdges`・`searchMatchedNodes` と正規化検索語をキャッシュして二重通知を防ぎ、`replaceActiveGraph` や `dispose` の前に所有者が `flush()` または `discardPendingChanges()` を呼ぶ契約を保つ。`GraphLayoutEngine` が力学／同心円の配置を、`RelationshipGraphView` が `CustomPainter` とタッチ操作を担当する。原稿・検索・文字数の走査では隠しディレクトリを除外し、Git では相関図 JSON を作業ツリーの一部として扱う。
- **同期容量（`lib/github/git_transfer_size.dart`）**ではローカル変更ファイルと同期時の差分から容量を計測し、Git 履歴 UI で集計・表示する。fast-forward 完了時は Git 履歴画面が作品セッションへ通知する。

## Git と認証

Git 実装は、第一候補として libgit2 と Dart/Kotlin JNI ブリッジを採用している。C 実装を Android と将来の Windows・iOS で共有でき、HTTPS の資格情報をコールバックで渡せる点が利点である。ライセンスは GPLv2 とリンク例外が適用される。Android NDK で ABI ごとにビルドし、TLS 証明書検証、成果物のライセンス表示、ライブラリ更新を管理する。将来の Windows・iOS 対応および Android 実機での GitHub 実接続同期は今後の検証課題である。[libgit2](https://libgit2.org/) · [資格情報 API](https://libgit2.org/docs/reference/main/credential/index.html)

比較候補の JGit は EDL 1.0 の Java 実装であり、JVM 側の保守は容易だが、Android での依存 API 互換性の検証が必要となり、将来の iOS 対応時には別実装が求められる。Git CLI の同梱は Android 向けバイナリの配布とプロセス管理が必要になる。また、GitHub REST API はアカウントやリポジトリの列挙には有用だが、オフラインでの Git 操作を提供しない。[Eclipse JGit](https://projects.eclipse.org/projects/technology.jgit)

認証には GitHub App のデバイスフローを採用し、選択したリポジトリに対する Contents の読み書きと Metadata の読み取りのみを要求する。端末へのクライアント秘密情報の同梱を避け、取得したトークンは OS の安全なストレージに保管する。OAuth App の `repo` スコープは権限範囲が広すぎるため避けている。[GitHub App のユーザー認証](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app)

Git インターフェース（`lib/github/git_history.dart`, `git_cloner.dart`, `git_sync.dart`）は `clone`、`review`、`commit`、`log`、`diff`、`fetch`、fast-forward、`push` を提供し、ローカル保存処理と分離している。

## デバイスフローの実装

GitHub の認証とアクセス可能なリポジトリの列挙は `GitHubConnection` に集約する。Flutter の `http` で通信し、承認ページは `url_launcher` でシステムブラウザーに開く。Android での資格情報の保管には `flutter_secure_storage` を使い、Keystore 例外や破損データ時は安全に再連携例外へ変換する。クライアント ID はビルド設定から受け取り、トークンと有効期限は端末に保持する。期限が近いときは次のリポジトリ一覧取得前に single-flight で 1 回だけ更新し、切断や再サインインをまたぐ古い更新結果の上書きを防ぐ。デバイスフローで取得したトークンの更新にはクライアントシークレットが不要である。 [トークンの更新](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens)

リポジトリ一覧は GitHub App のインストールと、各インストールでユーザーに許可されたリポジトリをページ単位で取得する。 [インストール用 REST API](https://docs.github.com/en/rest/apps/installations)

## Android の日本語入力

Flutter の Android 入力接続では、接続を閉じる際に未完了の一括編集を終了します。Flutter 3.50.1 の `InputConnectionAdaptor.closeConnection()` は、`endBatchEdit()` と呼び出し元で同じ深さを減らすため、編集が入れ子の状態で接続が切り替わると、Android 側から本文欄への通知が止まる場合があります。

Android ビルドで Gradle のクラス変換を使い、Flutter の `InputConnectionAdaptor` にある重複した減算だけを取り除きます。既知の命令列に一致した場合に適用し、Flutter SDK や共有キャッシュには変更を加えません。Flutter を更新する際は同等の修正が取り込まれたことを確認し、組み込まれた時点でこの変換を削除します。

## Android でのネイティブ Git 実装

Dart の `GitCloner`・`GitHistory`・`GitSyncCoordinator` を Android の MethodChannel と JNI（`AndroidGitHistory.kt`, `git_bridge.c`, `git_history.c`, `git_sync.c`）で実装する。libgit2 1.9.7 と Mbed TLS 3.6.8 を静的リンクし、認証トークンは GitHub HTTPS 接続の認証コールバックに渡し、リモート URL には含めない。端末が信頼する最新の CA 証明書で検証し、HTTP リダイレクトを無効にする。Debug ビルド限定で `AndroidGitDebugLog` から操作名・マップ済みコード・例外クラス名・libgit2 の数値コード（`rc` / `klass`）のみを `Log.e` へ出力し、トークンや URL・生エラーメッセージは記録しない。依存ライブラリのライセンスは APK の `assets/licenses` に同梱する。

`log`（`novellog_git_log`）は HEAD から `git_revwalk` で既定 50 件（上限 500 件）のコミットを取得し、`diff`（`novellog_git_diff`）は指定コミット対第 1 親（または HEAD 対作業ツリー）の行単位差分をファイル数（200）・行数（2000）・バイト数（512 KB）の上限とバイナリ判定付きで返す。対応プラットフォーム（Windows・iOS）追加時は同じ Dart インターフェースを使い、FFI を含む接続方法を再検討する。Git オブジェクト形式 SHA-256 には libgit2 の実験的オプションを有効にしている。 [libgit2 1.9.7](https://github.com/libgit2/libgit2/releases/tag/v1.9.7)

クローン時は既存のプロジェクト保存領域内の非表示の一時ディレクトリに作業ツリーを書き出し、完了後に衝突を再確認して作業ツリーと `.git` を一緒にプロジェクトとして登録する。プロジェクト名の変更後も Git メタデータは作業ツリーと一緒に移動する。
