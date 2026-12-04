# Novellog

Every word has a history.

Novellog（ノベルログ）は、Git で管理する小説をスマートフォンでも執筆できるようにする日本語の小説執筆アプリです。Phase 1 は Android 端末内で完結するローカル執筆環境を提供しています。

## 使い方

プロジェクトを作成し、フォルダや原稿ファイル（`.txt`・`.md`・`.markdown`）を追加します。本文は入力を止めると端末内へ自動保存され、執筆画面では保存状況・文字数・行数の確認や、元に戻す・やり直す操作を行えます。

プロジェクト・フォルダ・ファイルの削除は確認後にアプリ内のごみ箱へ移動され、プロジェクト一覧のごみ箱画面から元の場所への復元や完全削除ができます。また、プロジェクト一覧のテーマメニューから表示テーマ（端末に合わせる・ライト・ダーク）を切り替えられます。

## GitHub 連携の試用

プロジェクト一覧の「GitHub 連携」からアカウントを連携し、GitHub App に許可された公開・非公開リポジトリと既定ブランチを確認できます。リポジトリのクローンと同期は開発中です。

試用にはデバイスフローを有効にした GitHub App が必要です。登録したアプリを試験対象のリポジトリにインストールし、設定画面にある公開のクライアント ID を指定してビルドします。GitHub Actions でビルドする場合はリポジトリ変数 `NOVELLOG_GITHUB_CLIENT_ID` に設定します。 [GitHub App の登録方法](https://docs.github.com/en/apps/creating-github-apps/registering-a-github-app/registering-a-github-app)

```sh
flutter build apk --debug --dart-define=NOVELLOG_GITHUB_CLIENT_ID=YOUR_CLIENT_ID
```

## 開発と APK

Flutter 3.35.7、JDK 17、Android SDK（および SDK ライセンス承認）が必要です。

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```

GitHub Actions の「Android Debug APK」ワークフローは PR、`master` への Push、手動実行で動作します。実行結果の Artifacts から ZIP をダウンロードして展開し、中の `Novellog-debug-<短いコミットID>.apk` を Android 端末で開いてインストールします。Debug APK のインストールには、使用するファイル管理アプリに対する端末側の許可が必要な場合があります。

[仕様](docs/specification.md) · [設計](docs/architecture.md) · [進捗](docs/roadmap.md) · [同期設計](docs/git-sync.md) · [テスト](docs/testing.md)
