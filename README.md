# Novellog

Every word has a history.

Novellog（ノベルログ）は、Git で管理する小説をスマートフォンでも執筆できるようにする日本語の小説執筆アプリです。Android 端末内で完結するローカル執筆環境と、GitHub 連携・安全な Git 同期機能（Phase 1・2）を実装しています。

## 使い方

プロジェクトを作成し、フォルダや原稿ファイル（`.txt`・`.md`・`.markdown`）を追加します。本文は入力を止めると端末内へ自動保存され、執筆画面では保存状況・文字数・行数の確認や、元に戻す・やり直す操作を行えます。

プロジェクト・フォルダ・ファイルの削除は確認後にアプリ内のごみ箱へ移動され、プロジェクト一覧のごみ箱画面から元の場所への復元や完全削除ができます。また、プロジェクト一覧のテーマメニューから表示テーマ（端末に合わせる・ライト・ダーク）を切り替えられます。

## GitHub 連携の試用

プロジェクト一覧の「GitHub 連携」でアカウントを連携し、GitHub App に許可されたリポジトリを表示します。一覧でリポジトリを選び、ブランチとプロジェクト名を指定すると、クローンした原稿を端末で開けます。以降はオフラインでも編集できます。作品を開いて「変更とコミット」を選ぶと、保存済みの変更を確認して端末内でコミットでき、「GitHub と同期」から Fetch・非強制 Push・fast-forward 同期（競合時は自動マージせず安全停止）を行えます。Android 実機での GitHub 接続・同期検証はこれから実施します。

試用にはデバイスフローを有効にした GitHub App が必要です。登録したアプリに Contents の読み書き権限（クローン確認のみの場合は読み取り権限）を付け、試験対象のリポジトリにインストールします。設定画面にある公開のクライアント ID を指定してビルドします。GitHub Actions でビルドする場合はリポジトリ変数 `NOVELLOG_GITHUB_CLIENT_ID` に設定します。 [GitHub App の登録方法](https://docs.github.com/en/apps/creating-github-apps/registering-a-github-app/registering-a-github-app)

```sh
flutter build apk --debug --dart-define=NOVELLOG_GITHUB_CLIENT_ID=YOUR_CLIENT_ID
```

## 開発と APK

Flutter 3.50.1、JDK 17、Android SDK と SDK ライセンス承認、Android NDK 27.0.12077973、CMake 3.22.1 が必要です。初回の Android ビルドでは CMake が libgit2 と Mbed TLS を取得し、SHA-256 チェックサムを照合します。

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```

GitHub Actions の「Android Debug APK」ワークフローは PR、`master` への Push、手動実行で動作します。実行結果の Artifacts から ZIP をダウンロードして展開し、中の `Novellog-debug-<短いコミットID>.apk` を Android 端末で開いてインストールします。Debug APK のインストールには、使用するファイル管理アプリに対する端末側の許可が必要な場合があります。

[仕様](docs/specification.md) · [設計](docs/architecture.md) · [進捗](docs/roadmap.md) · [同期設計](docs/git-sync.md) · [テスト](docs/testing.md)
