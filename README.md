# Novellog

Every word has a history.

Novellog（ノベルログ）は、Git で管理する小説をスマートフォンでも執筆できる日本語の Android アプリです。原稿はオフラインで編集でき、GitHub を使って PC や他端末と同期できます。

## 使い方

本棚で作品を作り、「原稿」タブで `.txt`・`.md`・`.markdown` の原稿を追加します。「作品ビュー」には原稿がまとまって並び、「フォルダ構造」ではパンくずで階層をたどりながらフォルダ作成・名前変更・移動・削除を行えます。削除した項目は本棚のごみ箱から復元できます。

- **執筆**では本文の自動保存、元に戻す・やり直す、ルビ・傍点の挿入、横書き・縦書きプレビュー、集中モードを使えます。資料と相関図は執筆画面の参照シートや広い画面のサイドパネルから開けます。
- **人物**では人物一覧と複数の相関図を切り替えます。人物・組織・場所・出来事・アイテムなどを登録し、関係線でつなげます。相関図は作品の `.novellog/graphs/` に保存され、原稿と一緒に Git で管理できます。
- **資料**では設定やプロットを一覧で確認し、選んだファイルを執筆タブで編集できます。作品のヘッダーから検索、作品メニューから文字数推移・まとめて投稿出力・作品設定を開けます。

本棚の「前回の続きを書く」は、最後に開いた原稿を保存済みのカーソル・スクロール位置で開きます。初回は Paper を基準に外観を選べます。「外観・執筆設定」では Paper・Graphite・Midnight・OLED・Material You の 5 テーマ、明暗、3 段階の表示密度、フォント・文字サイズ・行間・余白、入力補助バー、起動時の自動再開を設定できます。

## GitHub 連携の試用

プロジェクト一覧の「GitHub 連携」でアカウントを連携し、必要に応じて「GitHub で許可するリポジトリを設定」からアプリをリポジトリへインストールしたうえで、許可されたリポジトリを表示します。一覧でリポジトリを選び、ブランチとプロジェクト名を指定すると、クローンした原稿を端末で開けます。以降はオフラインでも編集できます。作品の「履歴と同期」では、保存済みの変更と「更新ファイル容量」を確認して端末内でコミットでき、「GitHub と同期」から Fetch・非強制 Push・fast-forward 同期（競合時は自動マージせず安全停止）を行えます。Android 実機での日本語 IME・画面回転・Material You・相関図のタッチ操作・GitHub 実接続は未検証です。確認項目はテスト文書にまとめています。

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
