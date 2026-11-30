# koe-kb — azooKey ＋ koe（声で入力）

[azooKey](https://github.com/azooKey/azooKey)（MIT License, © Keita Miwa (ensan)）を土台にした個人用の試作。日本語のフリック・ローマ字入力と漢字変換はそのまま使え、それに自宅 PC の koe-desk（Whisper ＋ Ollama。非公開）で文字起こし・整形する「声」の入力を足している。標準辞書は azooKey_dictionary_storage（Apache-2.0）。

## koe で足したもの
| 場所 | 中身 |
|---|---|
| `MainApp/Features/Koe/` | 「声」の画面（録音ボタン・モード・送り先と入力方法の設定・動作ログ）、録音 → koe-desk に送信 → クリップボードと通知、背面タップ用の「koe で録音 / 停止」（AudioRecordingIntent） |
| `KoeShared/` | 本体とウィジェットで共有: App Group のキー、ライブアクティビティの型、停止ボタンの動作 |
| `KoeWidget/` | Dynamic Island / ロック画面の録音表示と「停止」ボタン（ウィジェット拡張） |
| `Keyboard/Display/KoeResultWatcher.swift` | タブバーのマイクで本体を開いた後、結果が届いたら入力欄に自動で入れる |
| `AzooKeyCore/.../TabBarData.swift` | タブバーの既定にマイクを追加（`azooKey://koe/record` で本体を開く） |
| `scripts/koe_add_widget.py` | Mac の Xcode が無いので、プロジェクトファイルにウィジェット拡張を足すスクリプト（実行済み） |
| `.github/workflows/build-ipa.yml` | GitHub Actions（macos-15・Xcode 26.3）で署名なしビルド → App Group の entitlements を付けて ad-hoc 署名 → `koe-kb.ipa` |

- 名前・バンドル ID・App Group は koe 用（`com.yasuya.koekb`、`group.com.yasuya.koekb`）に変えた。無料 Apple ID では使えない Associated Domains（azooKey のカスタムキー共有用リンク）は外した。
- 本家との差分を小さく保つため、azooKey 側のファイルの変更は最小限（タブバーの既定、キーボードのライフサイクルに 3 行、`action` と `variableStates` の private 外し、表示名・ID・entitlements、お知らせを空にする 1 行、本体のタブとチュートリアルを外す `AppRootView.swift`・`AppTabView.swift`）。
- 本体アプリは「声」の画面だけ。azooKey の使い方・着せ替え・拡張・設定のタブ、初回のチュートリアル、キーボードと本体のお知らせ（`AzooKeyMessageProvider.messages` を空に）は出さない。azooKey の設定で触れるのは、声の設定シートの「入力方法」（日本語・英語のフリック / ローマ字）だけ。新しく入れた場合、ほかは既定になる。以前に azooKey の画面で変えた値（ライブ変換・Zenzai など）は残り、画面からは戻せない。azooKey の画面のコードは本家との差分を小さくするため消さずに残している（カスタムタブのファイルを開いたときの読み込み画面と、本家の UI テストも残っている。UI テストは消したタブを前提にしているので失敗する）。

## 入れ方（iPhone）
1. GitHub Actions の「build-ipa」の最新の成功した実行から `koe-kb.ipa` を取る（`gh run download -n koe-kb-ipa -R yasuya33/koe-kb`、または実行ページの Artifacts）。
2. 前の koe などほかのサイドロードアプリを消す。無料 Apple ID は 3 本までで、本体・キーボード・ウィジェットで 3 本ぶん使う。
3. Sideloadly で無料 Apple ID を使って入れる（Sideloadly に Apple ID を入れて ipa を流す → iPhone の設定でデベロッパモードを有効化し、VPN とデバイス管理でプロファイルを信頼）。設定 → 一般 → キーボードで koe-kb を追加し、フルアクセスを許可する。
4. 7 日で切れるので、そのたびに 3 を繰り返す。artifact は 14 日で消えるので ipa は手元に保存しておく。消えていたら Actions の「Run workflow」で作り直す。
