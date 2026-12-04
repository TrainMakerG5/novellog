# Novellog

Every word has a history.

Novellog（ノベルログ）は、Git で管理する小説をスマートフォンでも書けるようにする日本語の執筆アプリです。Phase 1 は Android の端末内で使えるローカル執筆環境です。

## 使い方

プロジェクトを作成し、フォルダと TXT・Markdown ファイルを追加します。本文は入力を止めると端末内に保存されます。執筆画面には保存状況と文字数・行数が表示されます。プロジェクト一覧のテーマメニューから表示を切り替えられます。

## 開発と APK

Flutter 3.35.7、JDK 17、Android SDK と SDK のライセンス承認が必要です。

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```

GitHub Actions の「Android Debug APK」は PR、`master` への Push、手動実行で動作します。実行結果の Artifacts から ZIP を取得して展開し、`Novellog-debug-<短いコミットID>.apk` を Android 端末で開きます。Debug APK のインストールには、使用したファイル管理アプリに対する端末側の許可が必要な場合があります。

[仕様](docs/specification.md) · [設計](docs/architecture.md) · [進捗](docs/roadmap.md) · [同期設計](docs/git-sync.md) · [テスト](docs/testing.md)
