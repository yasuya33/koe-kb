# koe-kb — azooKey ＋ koe（声で入力）

[azooKey](https://github.com/azooKey/azooKey)（MIT License, © Keita Miwa (ensan)）を土台にした個人用の試作。日本語のフリック・ローマ字入力と漢字変換はそのまま使え、それに「声」の入力を足している。文字起こしと整形は、自宅 PC の koe-desk（Whisper ＋ Ollama。非公開）か、iPhone の中（iOS 26 以降）で行う。標準辞書は azooKey_dictionary_storage（Apache-2.0）。

## koe で足したもの
| 場所 | 中身 |
|---|---|
| `MainApp/Features/Koe/` | 「声」の画面（録音ボタン・モード・送り先と入力方法の設定・動作ログ）、録音 → 文字起こし（koe-desk に送信、または `KoeDevice.swift` で iPhone の中）→ クリップボードと通知、背面タップ用の「koe で録音 / 停止」（AudioRecordingIntent） |
| `KoeShared/` | 本体とウィジェットで共有: App Group のキー、ライブアクティビティの型、停止ボタンの動作 |
| `KoeWidget/` | Dynamic Island / ロック画面の録音表示と「停止」ボタン（ウィジェット拡張） |
| `Keyboard/Display/KoeResultWatcher.swift` | タブバーのマイクで本体を開いた後、結果が届いたら入力欄に自動で入れる |
| `AzooKeyCore/.../TabBarData.swift` | タブバーの既定にマイクを追加（`azooKey://koe/record` で本体を開く） |
| `scripts/koe_add_widget.py` | Mac の Xcode が無いので、プロジェクトファイルにウィジェット拡張を足すスクリプト（実行済み） |
| `.github/workflows/build-ipa.yml` | GitHub Actions（macos-15・Xcode 26.3）で署名なしビルド → App Group の entitlements を付けて ad-hoc 署名 → `koe-kb.ipa` |

- 名前・バンドル ID・App Group は koe 用（`com.yasuya.koekb`、`group.com.yasuya.koekb`）に変えた。無料 Apple ID では使えない Associated Domains（azooKey のカスタムキー共有用リンク）は外した。
- 本家との差分を小さく保つため、azooKey 側のファイルの変更は最小限（タブバーの既定、キーボードのライフサイクルに 3 行、`action` と `variableStates` の private 外し、表示名・ID・entitlements、お知らせを空にする 1 行、本体のタブとチュートリアルを外す `AppRootView.swift`・`AppTabView.swift`、ストア版のために `SharedStore` の App Group を Info.plist から・キーボードの Bundle ID を本体の Bundle ID から作る 2 行、Custard の `launch_application` の URL スキーム 1 行、ストア版で上流の Google フォームへ送らないための `ReportSubmissionHelper.swift`・`KeyboardActionManager+Reporting.swift` の `#if`・`ResultBar.swift` のメニューの `if`・`sendSharedWord` の 1 行、ストア版で azooKey のロゴを出さない `TabBarButton.swift`・`OpenSourceSoftwaresLicenseView.swift` の数行、`InfoPlist.xcstrings` の英語の連絡先の説明文から azooKey を外した 1 行、`scripts/app-store-release.sh` の `-xcconfig`・Team ID）。
- 容量を減らすため、azooKey の説明画像と Zenzai（zenz・llama.cpp）は外した（Zenzai の設定がオンで残っていても使わない）。ストア版はさらに、古い iOS 用の絵文字なども `Config/Store.xcconfig` の `EXCLUDED_SOURCE_FILE_NAMES` で外している。内訳は [docs/app_size.md](docs/app_size.md)。
- 本体アプリは「声」の画面だけ。azooKey の使い方・着せ替え・拡張・設定のタブ、初回のチュートリアル、キーボードと本体のお知らせ（`AzooKeyMessageProvider.messages` を空に）は出さない。azooKey の設定で触れるのは、声の設定シートの「入力方法」（日本語・英語のフリック / ローマ字）だけ。新しく入れた場合、ほかは既定になる。以前に azooKey の画面で変えた値（ライブ変換など）は残り、画面からは戻せない。azooKey の画面のコードは本家との差分を小さくするため消さずに残している（カスタムタブのファイルを開いたときの読み込み画面と、本家の UI テストも残っている。UI テストは消したタブを前提にしているので失敗する）。

## 文字起こしの場所（この iPhone / 自宅 PC）
- 設定シートの「文字起こしの場所」で選ぶ（`KoeSettings.usesDevice`）。**選んでいなければ、PC の URL があれば PC、無ければこの iPhone。** 個人版もストア版も同じ作りで、PC の URL を設定済みの個人版は今までどおり PC を使う。
- **この iPhone**（`KoeDevice.swift`、iOS 26 以降）
  - 文字起こし: `SpeechTranscriber`（日本語）。動かない機種（iPhone 11 など）は `DictationTranscriber`。日本語のモデルは初回に OS がダウンロードする（アプリを開いたときに始める）。
  - 整形: モードが「おまかせ」のとき、Foundation Models（Apple Intelligence の対応機種だけ）で言いよどみを除いて句読点を整える。使えない・裏での制限・1,500 文字超・15 秒で終わらない・元から離れた結果（`KoePolishCheck.swift`。AI が質問に答えた、要約した、数字や否定を変えたなど）のときは、そのままの文字起こしを使う（「整形なし」と出る）。整える前の文は履歴に残り、「元の言葉」で戻せる。
  - モードは「おまかせ」「原文」「箇条書き」「要約」「議事録」「メール」。箇条書き・要約・議事録・メールは `KoeMinutes`（一度に渡せる量なら 1 回で、長ければ区切りごとに要約してからまとめる）。履歴の「形を変える」で、整える前の文からほかの形に作り直せる（「原文に戻す」も）。
  - **議事録**（`KoeMinutes.swift`）: 録音しながら 3 分ごとに区切りのファイル（`koeseg-*.m4a`）を作って文字にし、約 1,500 字（高性能モデルなら 4,000 字）たまるごとに、その部分を要約しておく（直前の要約も渡す）。止めたら残りを要約し、区切りの要約をまとめ直して「要点・決まったこと・やること」の形にする（入りきらなければ何段かに分けてまとめる）。全文は「元の言葉」で見られる。区切りの文字起こしに失敗した・区切りのファイルが欠けたときは、止めた後に録音全体からやり直す。録音中の区切りの要約は Apple の言語モデルだけ（画面を閉じても落ちないように）で、高性能モデルは止めた後と履歴からの作り直しで、画面を開いているときだけ使う（使えなくなったら Apple の言語モデルの大きさで区切り直す）。まとめきれなかったら、区切りの要約をそのまま並べる。要約できなかったら全文を残し、履歴の「議事録」から画面を開いたまま作り直せる。
- **整形・議事録の AI**（`KoeLLM.swift`）: 標準は Apple の言語モデル。設定で高性能モデル（`KoeLocalLLM.swift`。Qwen3 1.7B / 4B の 4 ビット版を MLX で動かす）を選び、Hugging Face（mlx-community）からダウンロードすると、KoeStyle の画面を開いているときはそちらを使う。iOS では裏に回ったアプリが GPU を使えないので、裏では標準の AI に戻る。裏に回ったらモデルをメモリから手放す。空きメモリが足りなければ読み込まない。**未確認:** 処理の途中で画面を閉じたときに MLX がどうなるか（区切りごとに画面を確かめるので、止まるのはその区切りの途中だけのはず）と、実際の速さ・メモリ。
  - **ストア版のクラウド（1.1）:** クラウドのプランでは、整形・要約の AI は標準でクラウド（`KoeSettings.usesCloudAI`。OpenAI に送る同意 `koe.cloudConsent` を取ったあと）。「クラウドで文字起こしする」（`cloudOn`）とは別で、設定の「整形・要約」で「この iPhone の中」に戻せる。クラウドを使えないときは端末内の AI に切り替える。録音を Groq に送る同意は `koe.cloudConsentGroq` に別に覚え、前に OpenAI だけに同意した人には一度聞き直す（答えるまで OpenAI だけ）。文字起こしと整形の両方がクラウドのときは、整形の指示を録音に添えて送り、中継が 1 往復で両方を返す。
  - 履歴の「形を変える」「やり直す」の進み具合は `KoeJobs`（`KoeHistory.swift`）が持つ。全文の画面を離れても処理は続き、戻ると進み具合が見え、一覧にも処理中と出る。KoeStyle を裏に回すと `beginBackgroundTask` で少しだけ続け、裏で終わったら通知する（長く閉じたままだと止まることがある）。
  - 1.1: 設定の「ヘルプとフィードバック」（`KoeSettingsSheet` の `troublePage`）は、よくある質問 → お問い合わせ → このアプリについて → ライセンス → 動作ログとリセット の順。お問い合わせは `KoeSupport.swift` の `KoeFeedbackSheet` で、本文に版・iOS・機種・使っている AI と、選んだときだけ動作ログを添え、送る前に中身を見せる。送り先は Google フォーム（`KoeSupport.formURLString`。空のあいだは代わりに GitHub Issues を出す）。メール（`mailAddress`）は空なら出さない。動作ログ・強制リセット・中継と広告枠の値は TestFlight と Xcode のビルドだけに出す（`KoeSupport.isTestBuild`）。本番で固まったら、アプリを終了して開き直せば `KoeRecorder` の初期化が待機・録音の印とロック画面の表示を戻す。
  - MLX（`mlx-swift-lm` の `MLXLLM`・`MLXLMCommon`）は本体だけに入れ、キーボードには入れない。マクロを使う `MLXHuggingFace` は使わず、ダウンロードと文字分割は自分で書いた（文字分割はアプリにある `ensan-hcl/swift-tokenizers`。本家の swift-transformers は同じ名前のモジュールがぶつかるので入れない）。会話の形（ChatML）も自分で組み立て、Qwen3 の「考える」部分は空にする。
  - 続けて録音したら、録った順に 1 本ずつ行う。時間制限（録音の長さ＋60 秒）を超えたら、録音を履歴に残す。クリップボードはこの iPhone の中だけ（ほかの端末に渡さない）。
- 文字起こしできなかった録音は、どちらの場所でも履歴に残り、あとでやり直せる（やり直すときは、そのとき選んでいる場所を使う）。処理の途中でアプリが終わったときも、次に開いたときに履歴へ移す。
- アプリを開いたときに自動で待機（マイクを開く）を始めるのは、PC の URL があるか、キーボードから一度録音した後だけ。
- **止めてから文字が出るまでを短くする（1.2）:** 録音しながら認識を進める（`KoeLive.swift`。マイクの音の写しを `SpeechAnalyzer` に流し、議事録などは 3 分の区切りごと）。止めた後は残りを仕上げるだけ。音の取りこぼし・同時実行の上限・時間切れ・モデル未ダウンロードのときは、今までどおり録音ファイルから文字にする。整形の AI とクラウドへの接続は録音中に用意し、40 字以内で言いよどみも言い直しも無い文は整形を待たない（`KoePolishCheck.needsPolish`）。キーボードへは履歴の保存より先に渡す。かかった時間は動作ログの「残り ◯ 秒」「整形に ◯ 秒」で見る。クラウドの文字起こしは録音を丸ごと送るので、短くなるのは接続の分だけ。
- **ワンタッチ録音（1.2）:** 「KoeStyle で録音 / 停止」（`KoeShared.swift` の `KoeToggleRecordingIntent`）は App Shortcut なので、利用者がショートカットを作らなくても iOS が用意する。ただし背面タップの一覧に、追加しなくても出るかは実機で未確認。コントロールセンター用のボタン（`KoeWidget.swift` の `KoeRecordControl`。実機で未確認）も足した。案内（`KoeLaunchGuide.swift`）は、検索する言葉をコピーして設定を開き、手順を通知で設定の上に出す（設定の奥へ直接飛ぶ URL は非公開で審査に落ちうるので使わない）。背面タップの一覧に出ない機種向けの共有リンクは `KoeLaunchGuide.sharedShortcut`（未設定）。
- **未確認（実機でだけ分かる）:** 日本語の精度、待機中（裏）で文字起こしと整形が動くか、録音アプリが裏で約 50 秒で止められないか。

## 画面
- 本体は左右にめくる 2 ページ（`AppTabView`）: 最初のページは録音ボタンと最新の文字起こしだけ、左へめくると履歴（検索・コピー・共有・形を変える）。
- **1.1:** キーボードを追加するまで、見出しの下に「キーボードを追加しましょう」のカード（`KoeKeyboardSetup.swift`）。押すと 3 つの手順のガイド（1 声を文字にしてみる＝履歴が 1 件以上 / 2 キーボードに追加＝`SharedStore.checkKeyboardActivation` / 3 フルアクセス＝キーボードがフルアクセスありで開かれたときに App Group へ書く `koe.keyboardFullAccess`）。設定アプリから戻って追加済みならガイドは閉じ、カードも消える。ストア版は下に「高精度・広告なしのプラン」の入口があり、プランの画面（`KoePlansView.swift`）でクラウドと広告なしを並べて買える（値段は `Product.displayPrice`。設定シートのプランの欄もそのまま残す）。
- アイコン（`MainApp/Resources/azooKey.icon`）は 1.1 で手書きの「生成りと黒・ペンで重ね描き」に変えた（地 #F4F1EA、黒い縦線と シアン #0080B8 の声の弧、紙のざらつき。ガラスと半透明はオフ）。ホームの見出しのマーク（`KoeStyleMark`）も同じ絵。
- 通知のアイコンは本体のアイコン（`MainApp/Resources/azooKey.icon`。中身は KoeStyle）。個人版で azooKey のアイコンが出るのは、同じ ID で前に入れていた azooKey のアイコンを iOS が覚えているため（iPhone の再起動で直ることが多い）。ストア版は ID が違うので起きない。
- キーボードの見た目は iOS 26 の純正に寄せている（キーの色・角・影なし・改行の ↵・高さ 0.9 倍・左の列）。**1.1:** キーのすき間を約 6pt に狭めてキーを広く高く（`Design.swift` の `keyViewWidth`・`verticalSpacing`）、キーの文字は 1 文字 23pt・2 文字以上 17pt を上限にし、純正と同じく「文字の大きさ」（Dynamic Type）では大きくしない。入力中の文字は純正と同じ下線付き（azooKey の「入力中のテキストを保護」を既定でオン）で、ライブ変換はオフ。1.1 を初めて開いたときに一度だけ、ライブ変換をオフ・下線付きに戻す（`AppLaunchTasks`、`koe.nativeInput.v1_1`）。

## 個人版とストア版（同じコードから 2 種類）
- **個人版**（今までどおり、Sideloadly で入れる）: `build-ipa.yml`。`Config/Store.xcconfig` は読まない。
- **ストア版**（App Store 向け、準備中）: `xcodebuild ... -xcconfig Config/Store.xcconfig` で作る。CI は `build-store.yml`（`store/**` への push、または手動。main への push では走らせず、個人版のビルドと macOS の空きを取り合わない）で、署名なしでビルドして次を確かめ、`koestyle-store-unsigned.ipa` を作る（署名が無いので、このままでは入れられない）。
  - 非公開 API の文字列がどの実行ファイルにも無いこと
  - Bundle ID・App Group・URL スキーム・コンパイルフラグ（個人版の値が今までどおりであることも）
  - キーボードの Info.plist に ATS の例外が無いこと
  - 整形の結果の確認（`KoePolishCheck.swift`）が正しく弾くこと（`scripts/koe-polish-check/main.swift`）
- 署名と App Store Connect へのアップロードは、有料の Developer Program に登録してから `scripts/app-store-release.sh` で行う（`-xcconfig` は付くようにした。Team ID は `APP_STORE_TEAM_ID` で必ず渡す）。

| 切り替わるもの | 個人版 | ストア版 | どこで |
|---|---|---|---|
| Bundle ID（本体 / `.keyboard` / `.widget`） | `com.yasuya.koekb` | 仮に `com.koestyle`（未決定） | ビルド設定 `KOE_BUNDLE_ID`（pbxproj のプロジェクト設定と `Store.xcconfig`） |
| App Group | `group.com.yasuya.koekb` | `group.$(KOE_BUNDLE_ID)` | `KOE_APP_GROUP`。Swift とパッケージは Info.plist の `KoeAppGroup` から読む（フラグ不要） |
| 表示名 | KoeStyle | 仮に KoeStyle | `KOE_DISPLAY_NAME` → 3 つの Info.plist の `CFBundleDisplayName`。ただし本体の名前は `Resources/InfoPlist.xcstrings` の ja（`CFBundleDisplayName`・`CFBundleName` = KoeStyle）が優先されるので、名前を変えるときはそちらも直す |
| URL スキーム（キーボードのマイクで本体を開く） | `azooKey` | `koestyle` | `KOE_URL_SCHEME` → 本体の `CFBundleURLSchemes` と Info.plist の `KoeURLScheme`（キーボード・Custard の `launch_application`・`AppRouter` が読む） |
| 最小の iOS | 本体・ウィジェット 18.0、キーボード 17.6 | 26.0（iPhone の中の文字起こしが iOS 26 からなので、入れた人が必ず使えるように） | `IPHONEOS_DEPLOYMENT_TARGET`（`Store.xcconfig` が全ターゲットを上書き） |
| entitlements | ターゲットごとの 3 ファイル | `Config/Store.entitlements`（中で `$(KOE_APP_GROUP)`） | 3 つのターゲットの `CODE_SIGN_ENTITLEMENTS = $(KOE_ENTITLEMENTS:default=<個人版のファイル>)`（パッケージには効かない） |
| キーボードの Info.plist | `Keyboard/Info.plist` | `Keyboard/Info.store.plist`（`NSAllowsArbitraryLoads` なし） | `KOE_PLIST_SUFFIX`。2 つの差は ATS だけで、CI がずれを検査する |
| 文字起こしの場所 | この iPhone / 自宅 PC | この iPhone だけ（クラウドは「準備中」と表示。自宅 PC の設定は出さない） | `KoeSettings.usesDevice`・`KoeSettingsSheet` の `#if KOE_STORE` |
| 本体の Info.plist | `MainApp/Info.plist` | `MainApp/Info.store.plist`（azooKey の書類の型 `azooKey.custard`・`azooKey.json` と書類ブラウザを宣言しない。`CFBundleName` は表示名、URL 名は Bundle ID） | `KOE_PLIST_SUFFIX`。決めた差のほかは同じことを CI が検査する |
| パッケージから見た版 | `personal` | `store` | `KOE_VARIANT` → Info.plist の `KoeVariant` → `KoeKeyboardStore.isStore` |
| 上流（azooKey）の Google フォームへの送信 | あり | 無し: キーボードの候補の長押しの「フィードバックを送信」と報告の提案を出さず、誤変換の報告の 2 つのフォームは送る処理ごとバイナリから外す（CI がフォームの ID を検査）。単語の共有（`sendSharedWord`）は実行時に止める（画面からも行けない） | `ReportSubmissionHelper.swift`・`KeyboardActionManager+Reporting.swift`・`ResultBar.swift`・`SharedStore.swift` |
| azooKey のロゴ | 出る | 出さない: 絵文字タブの左端のボタンはふつうのアイコン、声の設定シートから行けるライセンス画面の「azooKeyを使ってくれてありがとう！」は無し（「azooKey をもとにしています」の MIT の表記は残す） | `TabBarButton.swift`・`OpenSourceSoftwaresLicenseView.swift` |
| コンパイルフラグ | なし | `KOE_STORE` | `KOE_SWIFT_CONDITIONS` → プロジェクト設定の `SWIFT_ACTIVE_COMPILATION_CONDITIONS`（本体・キーボード・ウィジェットに効く。パッケージには届かない） |
| 元のアプリへ自動で戻る（`_UIRemoteKeyboards`） | あり | ファイルごと外す（`#if !KOE_STORE`） | `KoeHostReturn.swift` と呼び出し元 |
| 本体 → キーボードの受け渡し | 127.0.0.1:47392 の窓口と、Darwin 通知の名前で渡す合言葉 | App Group の UserDefaults（`koe/result`・`koe/shared`）。窓口と合言葉は無し | `KoeLocalServer.swift`（`#if KOE_STORE` 側）、`KoeBar.swift` の `KoeKeyboardStore.groupDefaults` |
| 録音 / 停止・モード・音量 | 値を Darwin 通知の名前に入れる | 値は App Group に書き、通知は合図だけ。本体は、キーボードが App Group の回数（`koe.toggleSeq`）を増やしたときだけ、増えた分だけ録音 / 停止する（ほかのアプリが同じ通知を送っても動かない） | `KoeRecorder.swift`・`KoeResultWatcher.swift` |

- Darwin 通知の名前の頭は App Group の ID から作る（個人版は今と同じ `com.yasuya.koekb.*`）。URL スキームも分けたので、個人版・ストア版・本家 azooKey を同じ iPhone に入れても、ストア版は混線しない（個人版と本家はどちらも `azooKey` のまま）。
- `KoeKeys.groupAvailable`（実行時に App Group が付いているか）では分けない。実行時の有無で分けると、署名のしかた次第で個人版のふるまいまで変わりうるため、ストア版かどうかはビルドで決める（`groupAvailable` は設定シートの「キーボード連携」の表示にだけ使う）。
- パッケージ（AzooKeyCore）はフラグを見ない。キーボードのターゲットがストア版のときだけ `KoeKeyboardStore.groupDefaults` を入れ、パッケージはその有無で受け渡しの方法を選ぶ。
- ストア版の本体は「声」の画面だけなので、azooKey の設定・お問い合わせ・カスタムタブの共有（`custard.azookey.com`）などの画面には行けない（コードは本家との差分を小さくするため残している）。起動時の修正辞書の取得（azooKey の GitHub のリリースから。利用者のデータは送らない）は残っている。
- **未確認:** App Group の受け渡しは実機で試せていない。無料 Apple ID では App Group が付かないので、有料登録後に TestFlight で確かめる。

## 入れ方（iPhone）
1. GitHub Actions の「build-ipa」の最新の成功した実行から `koe-kb.ipa` を取る（`gh run download -n koe-kb-ipa -R yasuya33/koe-kb`、または実行ページの Artifacts）。
2. 前の koe などほかのサイドロードアプリを消す。無料 Apple ID は 3 本までで、本体・キーボード・ウィジェットで 3 本ぶん使う。
3. Sideloadly で無料 Apple ID を使って入れる（Sideloadly に Apple ID を入れて ipa を流す → iPhone の設定でデベロッパモードを有効化し、VPN とデバイス管理でプロファイルを信頼）。設定 → 一般 → キーボードで koe-kb を追加し、フルアクセスを許可する。
4. 7 日で切れるので、そのたびに 3 を繰り返す。artifact は 14 日で消えるので ipa は手元に保存しておく。消えていたら Actions の「Run workflow」で作り直す。
