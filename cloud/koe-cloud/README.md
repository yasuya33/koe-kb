# koe-cloud（個人版のクラウド文字起こしの中継）

KoeStyle の個人版で「クラウド（OpenAI・自分の中継）」を選んだときに使う、自分用の中継サーバー（Cloudflare Workers）です。

- **OpenAI の鍵（API キー）:** この中継の中だけに置きます。iPhone のアプリが持つのは、中継の URL と合言葉だけです。
- **月の上限:** 中継が数えて止めます。既定は 30 時間で、gpt-4o-mini-transcribe なら約 800 円です。上限に達すると、アプリは自動で端末内の文字起こしに切り替えます。
- **録音と文章:** OpenAI に送られますが、この中継には残しません。中継が数えるのは、月の使用量（秒数と回数）だけです。
- **費用:** Cloudflare Workers と KV は、無料枠の範囲で足ります。

## 手順（PowerShell で。初回の 1 回だけ）

途中で出てくる鍵や合言葉は、チャットや人に見せないでください。

1. **OpenAI の API キーを作る**
   https://platform.openai.com/api-keys で「Create new secret key」を押し、表示されたキー（`sk-` で始まる文字列）をコピーします。
   OpenAI の Billing でクレジットをチャージします（前払い。無いと OpenAI が 429 を返して使えません）。少額（例: 10 ドル）にしておくと、万一合言葉が漏れても使われるのはその額までです。

2. **Cloudflare にログインする**（無料のアカウントで足ります）

   ```powershell
   cd cloud/koe-cloud
   npx wrangler login
   ```

   ブラウザが開くので、「Allow」（許可）を押します。

3. **使用量を数える場所（KV）を作る**

   ```powershell
   npx wrangler kv namespace create KOE_USAGE
   ```

   表示された `id = "..."` の値を、`wrangler.toml` の `ここに KV の ID` と置き換えます。
   「設定ファイルに追加しますか」と聞かれたら、No を選びます（`wrangler.toml` にはもう書く場所があるので、二重になります）。

4. **鍵と合言葉を中継に入れる**（Secret として入れるので、ファイルには残りません）

   ```powershell
   npx wrangler secret put OPENAI_API_KEY
   ```

   聞かれたら、手順 1 のキーを貼り付けて Enter を押します。続けて、合言葉を作って入れます。

   ```powershell
   $t = -join ((48..57) + (97..122) | Get-Random -Count 32 | ForEach-Object { [char]$_ }); [IO.File]::WriteAllText("$PWD\s.json", "{`"APP_TOKEN`":`"$t`"}"); npx wrangler secret bulk s.json; Remove-Item s.json; $t | Set-Clipboard
   ```

   作った合言葉は、クリップボードにも入っています（PowerShell から `secret put` に直接流すと改行が混ざって合わなくなるので、JSON ファイル経由で入れます）。

5. **中継を公開する**

   ```powershell
   npx wrangler deploy
   ```

   最後に `https://koe-cloud.＜あなたの名前＞.workers.dev` と表示されます。

6. **アプリに設定する**
   次の形の URL を作って iPhone に送ります（自分宛てのメモなど）。

   ```
   https://koe-cloud.＜あなたの名前＞.workers.dev/?k=＜手順 4 の合言葉＞
   ```

   KoeStyle の設定 →「文字起こし」で「クラウド（OpenAI・自分の中継）」を選びます。「クラウドの接続先」に URL を貼って保存します。「今月の文字起こし: 0.0 / 30 時間」と出れば完了です。

## 変えたいとき

- **上限やモデル:** `wrangler.toml` の `[vars]` を書き換えて、`npx wrangler deploy` で反映します。
  - 上限: `LIMIT_SECONDS`（秒）
  - 文字起こしのモデル: `TRANSCRIBE_MODEL`（例: 精度を上げるなら `gpt-4o-transcribe`、費用は約 2 倍）
  - 整形のモデル: `CHAT_MODEL`
- **合言葉を変える:** 手順 4 の 2 つ目のコマンドをもう一度実行し、アプリにも新しい URL を貼り直します。
- **やめる:** `npx wrangler delete` で中継を消し、OpenAI の API キーも削除します。

## 制限

- 個人版の iOS 26 からです（クラウドは、端末内の文字起こしと同じ流れの中で使うため）。
- 中継は、合言葉が漏れたときの歯止めとして、文字起こしと整形の回数（月 5,000 回ずつ）も数えます。秒数はアプリの申告ですが、録音の大きさから下限を見積もって数えます。
- 一度に送る録音は 20 分までです。それより長い録音は、端末内で文字にします。議事録モードは 3 分ごとに区切って送るので、この制限にかかりません。
- 月は UTC（日本時間の 9 時）で切り替わります。
