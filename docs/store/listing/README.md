# App Store のページ（文言と画像）

KoeStyle の App Store のページに出す文言とスクリーンショットを、ここで管理します。
直すときはこのフォルダのファイルを直し、App Store Connect にはここから貼り付け・アップロードします。

検討の経緯（最新の見せ方の調査、文言の評価、審査との整合）は、ページ案のドキュメント
「KoeStyle App Storeページ案（画像と文言）」にまとめてあります。決まったものだけをここに置きます。

## 決まっていること（2026-12-17）

- アプリ名は `KoeStyle` のまま。
- ストアのページは、1.1.0 が審査を通ってから差し替える（1.1.0 は 2026-12-21 に審査を通った）。
- 画像は「華やかな広告風」。1〜3 枚目は 1 枚の横長画像をつなげて見せる（検索結果で 1 枚の帯に見える）。
- 画像の中の画面は、1.1.2（ビルド 35、`store/1.1.2`）のアプリのコードから色・文字・並び・文言を写して描いた **再現図** です（`tools/app_screens.py`）。実機で撮った画面ではありません。実機で撮ったら差し替えられます。
- 1.1.2（ビルド 35）は、この文言と画像で審査に出す（2026-12-23 決定）。

## ファイル

ファイル名は fastlane `deliver` の metadata と同じにしてあります（下の「GitHub から自動で上げる」でそのまま使います）。

| ファイル | App Store Connect の欄 | 上限 | 今 |
|---|---|---|---|
| `ja/name.txt` | 名前 | 30 字 | 8 字 |
| `ja/subtitle.txt` | サブタイトル | 30 字 | 22 字 |
| `ja/promotional_text.txt` | プロモーションテキスト | 170 字 | 92 字 |
| `ja/description.txt` | 説明文 | 4,000 字 | 1,949 字 |
| `ja/keywords.txt` | キーワード | 100 バイト | 92 バイト |
| `ja/release_notes.txt` | このバージョンの新機能 | 4,000 字 | 399 字（1.1.2 と 1.1.1 の変更） |
| `screenshots/ja/01〜06_iphone69.png` | iPhone 6.9 インチのスクリーンショット | 1320×2868 | 6 枚 |
| `screenshots/ja/panorama_1-3.png` | （確認用）1〜3 枚目をつなげた元の画像 | | |
| `screenshots/ja/overview.png` | （確認用）6 枚の一覧 | | |
| `tools/make_ad_shots.py` | 広告風の画像を作り直すスクリプト（背景・見出し・札・電話の置き方） | | |
| `tools/app_screens.py` | 電話の中の画面（アプリのコードから写した再現図） | | |

## 直すときの決まり

- **キーワード:** 半角カンマ区切り、空白なし。日本語は 1 字 3 バイトで数える。名前・サブタイトルにある語（KoeStyle、音声入力、議事録、要約、AI）は重ねない。他社やほかのアプリの名前は入れない。
- **言い過ぎない:** 「どのアプリでも」ではなく「いつものアプリ」（パスワードの欄など、ほかのキーボードが使えない欄があるため）。「何度でも」のような回数の約束はしない。
- **クラウドの AI:** 同意画面のボタンの文言「同意して録音と文章を送る」と、説明文・画像の書き方をそろえる。標準は iPhone の中で処理し、外に送らないこと、クラウドは同意してから使うことを変えない。
- **値段:** 画像や文言に値段を書かない（App 内課金の欄に出る）。
- **プロモーションテキスト** は審査なしでいつでも変えられる（検索には効かない）。ほかの欄は新しいバージョンを出すときに変える。

文字数とバイト数は次で確かめられます。

```bash
for f in docs/store/listing/ja/*.txt; do python3 -c "import sys;s=open(sys.argv[1],encoding='utf-8').read().rstrip('\n');print(sys.argv[1],len(s),'字',len(s.encode()),'バイト')" "$f"; done
```

## 画像を作り直す

見出しの文言や配置は `tools/make_ad_shots.py` の中を直します。電話の中の画面は `tools/app_screens.py` です。
アプリの見た目や文言が変わったら、`app_screens.py` の上に書いたファイルを見て合わせます。実機で撮った画面に替えるときは、`app_screens.py` の各画面の関数が 980×2130 の画像を返すようにすれば、そのまま電話の中に入ります。

```bash
pip install pillow
# Noto Sans JP の可変フォント（NotoSansJP[wght].ttf）を用意して、場所を KOE_FONT で渡す
KOE_FONT=~/fonts/NotoSansJP-VF.ttf python3 docs/store/listing/tools/make_ad_shots.py
```

既定では `screenshots/ja/` に上書きします。別の場所に出すときは、出力先を引数で渡します。

## App Store Connect に入れる

1.1.0 は 2026-12-21 に審査を通り、配信できる状態（Ready for Distribution）になりました。
公開中の版のページは、項目によって「今すぐ変えられる」「審査だけで変えられる」「次の版で変える」に分かれます。

| 項目 | いつ変えられるか | 入れ方 |
|---|---|---|
| プロモーションテキスト（`promotional_text.txt`） | いつでも。審査なし | 公開中の 1.1.0 のページの欄に貼って保存 |
| スクリーンショット（`screenshots/ja/`） | 次の版で。または「プロダクトページの最適化」で版を出さずに | 下の A か B |
| 名前・サブタイトル（`name.txt`・`subtitle.txt`） | 次の版で | 次の版を審査に出すとき |
| 説明文・キーワード（`description.txt`・`keywords.txt`） | 次の版で | 次の版を審査に出すとき |
| 新機能（`release_notes.txt`） | 次の版で | 次の版を審査に出すとき |

### 順番（1.1.2・ビルド 35 で出すとき）

1. この PR をマージする。
2. App Store Connect で新しいバージョン 1.1.2 を作り（「提出準備中」）、ビルド 35 を選ぶ。
3. Actions → appstore-metadata → Run workflow を押す。画像も入れ替えるなら「画像も上げる」に印を付ける。
   手で貼るときは、表の各欄に `ja/` を貼り、6.9 インチの枠に `01`〜`06` を順に入れる。
4. App Store Connect で文言と画像を見て、審査に出す。

プロモーションテキストは版と関係なく、いつでも変えられます（審査なし）。
版を出さずに画像だけ先に変えたいときは「プロダクトページの最適化」でテストを作り、通ったら元のページに適用します（適用は取り消せません）。

アプリのビルドは、App Store Connect の文言や画像を変えません。文言と画像は、手で貼るか、次の「GitHub から自動で上げる」で上げます。
プレビュー動画と審査への提出は、どちらにしても手作業です。

## GitHub から自動で上げる（fastlane deliver）

`.github/workflows/appstore-metadata.yml` が、このフォルダの文言と画像を App Store Connect の「提出準備中」のバージョンへ上げます。
中身は `fastlane/Fastfile` で、このフォルダのファイルを `build/fastlane/` に deliver の形で並べ直してから上げます（元はこのフォルダだけ）。
文言と画像を上げるだけなので Xcode は要らず、ubuntu で動きます。審査には出しません。

| いつ | 何をする |
|---|---|
| PR でこのフォルダが変わったとき | 字数・バイト数の上限と、画像が 1320×2868 かを確かめるだけ。App Store Connect には送らない |
| main に変更が入ったとき | 何もしない（App Store Connect へ送るのは、次の手で押したときだけ） |
| 手で（Actions → appstore-metadata → Run workflow） | 文言を上げる。「画像も上げる」に印を付けたときだけ、画像も入れ替える |

上げる画像は `screenshots/ja/NN_iphone69.png`（01〜06）だけです。`overview.png` と `panorama_1-3.png` は確認用なので上げません。
画像の中の画面はコードから写した再現図です。審査に出す前に App Store Connect の画面で、今のアプリと食い違いがないかを見てください。

### 初めて使う前に

1. **API キー:** Secrets の `ASC_KEY_ID`・`ASC_ISSUER_ID`・`ASC_KEY_P8` は TestFlight の `release.yml` と同じものを使います。
   キーの役割が「App Manager」以上でないと文言を変えられません（「Developer」では足りません）。
   役割は App Store Connect → ユーザとアクセス → 統合 → App Store Connect API で確かめ、足りなければ App Manager のキーを作って Secrets の 3 つを入れ替えます。
2. **上げ先のバージョン:** App Store Connect で次のバージョン（例: 1.1.1）を作り、「提出準備中」にしておきます。
3. **1 回目は手で:** Actions → appstore-metadata → Run workflow（画像の印は外したまま）で動かし、App Store Connect で文言が入ったかを見ます。
   ログの「上げ先:」の行に、上げたバージョンが出ます。
4. 中身を見て良ければ、審査への提出は App Store Connect で手で押します。

### 手元で確かめる（App Store Connect には送らない）

```bash
bundle install
bundle exec fastlane ios check_store_listing
```

API キーはリポジトリに置きません（`.gitignore` で `*.p8` と `asc_api_key.json` を除いています）。

## ヘッダー画像

`tools/make_header.py` で `header/ja/header_3840x1646.png` を作る。GitHub の appstore-metadata を手で実行し、「ヘッダー画像も上げる」に印を付けると「提出準備中」のバージョンに上がる（審査には出さない）。
