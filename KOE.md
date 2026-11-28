# koe-kb — azooKey ＋ koe（声で入力）

[azooKey](https://github.com/azooKey/azooKey)（MIT License, © Keita Miwa (ensan)）を土台にした個人用の試作。日本語のフリック・ローマ字入力と漢字変換はそのまま使え、それに自宅 PC の koe-desk（Whisper ＋ Ollama。非公開）で文字起こし・整形する「声」の入力を足している。標準辞書は azooKey_dictionary_storage（Apache-2.0）。

## koe で足したもの
| 場所 | 中身 |
|---|---|
| `MainApp/Features/Koe/` | 「声」タブ（録音ボタン・モード・送り先の設定・動作ログ）、録音 → koe-desk に送信 → クリップボードと通知、背面タップ用の「koe で録音 / 停止」（AudioRecordingIntent） |
| `KoeShared/` | 本体とウィジェットで共有: App Group のキー、ライブアクティビティの型、停止ボタンの動作 |
| `KoeWidget/` | Dynamic Island / ロック画面の録音表示と「停止」ボタン（ウィジェット拡張） |
| `Keyboard/Display/KoeResultWatcher.swift` | タブバーのマイクで本体を開いた後、結果が届いたら入力欄に自動で入れる |
| `AzooKeyCore/.../TabBarData.swift` | タブバーの既定にマイクを追加（`azooKey://koe/record` で本体を開く） |
| `scripts/koe_add_widget.py` | Mac の Xcode が無いので、プロジェクトファイルにウィジェット拡張を足すスクリプト（実行済み） |
| `.github/workflows/build-ipa.yml` | GitHub Actions（macos-15・Xcode 26.3）で署名なしビルド → App Group の entitlements を付けて ad-hoc 署名 → `koe-kb.ipa` |

- 名前・バンドル ID・App Group は koe 用（`com.yasuya.koekb`、`group.com.yasuya.koekb`）に変えた。無料 Apple ID では使えない Associated Domains（azooKey のカスタムキー共有用リンク）は外した。
- 入れ方は koe-ios の INSTALL.md と同じ（Sideloadly ＋ 無料 Apple ID、7 日ごとに入れ直し）。本体・キーボード・ウィジェットで 3 本ぶん使うので、ほかのサイドロードアプリ（前の koe など）は消しておく。
- 本家との差分を小さく保つため、azooKey 側のファイルの変更は最小限（タブバーの既定、キーボードのライフサイクルに 3 行、`action` と `variableStates` の private 外し、表示名・ID・entitlements）。
