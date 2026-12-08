# Novellog

Every word has a history.

Novellog（ノベルログ）は、Git で管理する小説をスマートフォンでも執筆できるようにする日本語の小説執筆アプリです。Android 端末内で完結するローカル執筆環境、GitHub 連携・安全な Git 同期、作品設定・検索・創作資料参照、ルビ・傍点＆縦書きプレビュー、投稿出力、コミット履歴・差分、文字数推移グラフ、人物相関図（Phase 1〜4 の Android 完結機能）を実装しています。

## 使い方

プロジェクトを作成し、フォルダや原稿ファイル（`.txt`・`.md`・`.markdown`）を追加します。本文は入力を止めると端末内へ自動保存され、執筆画面では保存状況・文字数・行数の確認、元に戻す・やり直す操作、記号ツールバーによるルビ・傍点挿入、創作資料シートの参照、横書き・縦書きプレビュー、投稿形式（なろう・カクヨム・HTML・プレーンテキスト）への出力を行えます。

作品画面のメニューからは、`.novellog.json` による作品設定（タイトル・ディレクトリ役割・コミット書式）、プロジェクト内のファイル名・全文検索、文字数推移グラフ、人物相関図へアクセスできます。プロジェクト・フォルダ・ファイルの削除は確認後にアプリ内のごみ箱へ移動され、プロジェクト一覧のごみ箱画面から元の場所への復元や完全削除ができます。また、プロジェクト一覧のテーマメニューから表示テーマ（端末に合わせる・ライト・ダーク）を切り替えられます。

## GitHub 連携の試用

プロジェクト一覧の「GitHub 連携」でアカウントを連携し、必要に応じて「GitHub で許可するリポジトリを設定」からアプリをリポジトリへインストールしたうえで、許可されたリポジトリを表示します。一覧でリポジトリを選び、ブランチとプロジェクト名を指定すると、クローンした原稿を端末で開けます。以降はオフラインでも編集できます。作品を開いて「変更とコミット」を選ぶと、保存済みの変更を確認して端末内でコミットでき、「GitHub と同期」から Fetch・非強制 Push・fast-forward 同期（競合時は自動マージせず安全停止）を行えます。Android 実機での GitHub 接続・同期検証はこれから実施します。

試用にはデバイスフローを有効にした GitHub App が必要です。登録したアプリに Contents の読み書き権限（クローン確認のみの場合は読み取り権限）を付け、試験対象のリポジトリにインストールします。設定画面にある公開のクライアント ID（および独自アプリを使う場合はアプリのスラッグ `NOVELLOG_GITHUB_APP_SLUG`）を指定してビルドします。GitHub Actions でビルドする場合はリポジトリ変数 `NOVELLOG_GITHUB_CLIENT_ID` に設定します。 [GitHub App の登録方法](https://docs.github.com/en/apps/creating-github-apps/registering-a-github-app/registering-a-github-app)

```sh
flutter build apk --debug --dart-define=NOVELLOG_GITHUB_CLIENT_ID=YOUR_CLIENT_ID
```

## 開発と APK

Flutter 3.50.1、JDK 17、Android SDK と SDK ライセンス承認、Android NDK 28.2.13676358、CMake 3.22.1 が必要です。初回の Android ビルドでは CMake が libgit2 と Mbed TLS を取得し、SHA-256 チェックサムを照合します。

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```

GitHub Actions の「Android Debug APK」ワークフローは PR、`master` への Push、手動実行で動作します。実行結果の Artifacts から ZIP をダウンロードして展開し、中の `Novellog-debug-<短いコミットID>.apk` を Android 端末で開いてインストールします。Debug APK のインストールには、使用するファイル管理アプリに対する端末側の許可が必要な場合があります。

[仕様](docs/specification.md) · [設計](docs/architecture.md) · [進捗](docs/roadmap.md) · [同期設計](docs/git-sync.md) · [テスト](docs/testing.md)
