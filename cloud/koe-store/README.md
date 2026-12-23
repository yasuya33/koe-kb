# koe-store（ストア版のサブスクのクラウド文字起こしの中継）

KoeStyle のストア版で、「クラウド」のプラン（月 980 円）を買った人が使う中継です（Cloudflare Workers）。
個人版の `cloud/koe-cloud`（自分用・合言葉の方式）とは別の Worker で、設定も KV も Secret も分けます。

- **人の見分け方:** アプリが送るサブスクの署名付きの取引（JWS）を、Apple の証明書（Apple Root CA - G3）で検証します。
  取引の ID は、Secret の `ID_SALT` で HMAC にかけた値（元に戻せない ID）に変えて数えます。
- **正規のアプリか:** App Attest で確かめます。初回に端末の鍵を登録し、その後は要求ごとに、本文に対する署名と回数を確かめます。
- **使いすぎ:** 日本時間で月に 30 時間、または日に 4 時間を超えると、止めずに `{"fallback": "month" | "day", "message"}` を返します。
  アプリは端末内（Speech＋Qwen）で文字起こしして、理由を表示します。上限の値はアプリには見せません。
- **残すもの:** ID ごとの月の使用量（秒・回数。分布を見るため 400 日）、日の使用量（3 日）、App Attest の公開鍵と回数。
  録音と文章は残しません（OpenAI か Groq に渡して、返事をそのまま返すだけ）。
- **悪用の歯止め:** 秒数・回数のほかに、OpenAI が返す使用量（Groq は時間）から 1 人ごとの費用を数え、月 `COST_LIMIT_USD`（既定 9 ドル）・
  日 `DAY_COST_LIMIT_USD`（既定 1.5 ドル）を超えたら端末内に回します（低いビットレートの長い音声や、長い指示の繰り返しで秒数・回数の線をすり抜けられないように）。
  整形・要約は日にも `DAY_CHAT_LIMIT`（既定 500 回）。TestFlight・審査の無料の購入（Sandbox）は、月 2 時間・300 回・0.7 ドルまで。
  連打は Cloudflare の Rate Limiting（`[[ratelimits]]`）で、接続元ごとに 1 分 120 回、人ごとに 1 分 30 回まで（超えたら `{"fallback": "busy"}`）。
  登録していない鍵の要求は、本文（最大 26 MB）を受け取る前に断ります。`/stats` は、その月の費用の見積もりの合計（`usd`）も返します。
- **往復を 1 回に:** アプリは録音に整形の指示（`polish`）を添えて送り、中継が文字起こしに続けて整形もして、まとめて返します。
  整形が要らない短い文かどうかは `needsPolish` で見分けます（アプリの `KoePolishCheck.needsPolish` と同じ基準。変えるときは両方を直します）。
  返事の `ms` は区間ごとのミリ秒で、アプリの動作ログに出ます。
- **費用:** 最初から Workers Paid（月 5 ドル）にしてください。無料プランは 1 回あたりの CPU 時間が 10ms までで、
  数分以上の録音（数 MB）の署名の確認だけで超え、お金を払った人が毎回端末内に回されてしまいます。
  KV への書き込みは文字起こし 1 回につき 3 回で、Paid なら月 100 万回まで含まれます。

## 手順（PowerShell で。初回の 1 回だけ）

途中で出てくる鍵や合言葉は、チャットや人に見せないでください。どれも画面に出さずに入れる手順にしてあります。

1. **OpenAI の API キーを作る**
   個人版とは別に、https://platform.openai.com/api-keys でキーを作ります。できれば別の Project にして、費用を分けて見られるようにします。
   Billing でクレジットを入れ、Limits で月の上限（例: 想定する人数 × 300 円）を決めておきます。

2. **ライブラリを入れる**

   ```powershell
   cd cloud/koe-store
   npm install
   npm test
   ```

   最後に `koe-store ok` と出れば、検証の処理が動いています。

3. **使用量を数える場所（KV）を作る**

   ```powershell
   npx wrangler kv namespace create KOE_STORE_USAGE
   ```

   「設定ファイルに追加しますか」と聞かれたら No を選びます。表示された `id = "..."` は次の手順で使います。

4. **自分用の設定ファイル（git に載らない）を作る**

   ```powershell
   Copy-Item wrangler.toml wrangler.local.toml
   notepad wrangler.local.toml
   ```

   - `ここに KV の ID` を、手順 3 の id に置き換えます。
   - `[vars]` の中に、Apple の Team ID（App Store Connect → ユーザとアクセス、または developer.apple.com の Membership にある 10 文字）を 1 行足します。

     ```toml
     TEAM_ID = "ABCDE12345"
     ```

5. **鍵と Secret を入れる**

   ```powershell
   npx wrangler secret put OPENAI_API_KEY -c wrangler.local.toml
   ```

   聞かれたら手順 1 のキーを貼り付けて Enter を押します。続けて、ID を作るための塩と、分布を見るための合言葉を作って入れます。

   ```powershell
   $g = { -join ((48..57) + (97..122) | Get-Random -Count 32 | ForEach-Object { [char]$_ }) }; $a = & $g; $f = "$env:TEMP\koe-store-s.json"; [IO.File]::WriteAllText($f, "{`"ID_SALT`":`"$(& $g)`",`"ADMIN_TOKEN`":`"$a`"}"); npx wrangler secret bulk $f -c wrangler.local.toml; Remove-Item $f; [IO.File]::WriteAllText("$env:LOCALAPPDATA\koe-store-admin.txt", $a)
   ```

   一時ファイルは OneDrive の外（`%TEMP%`）に作ってすぐ消します。分布を見るための合言葉は `%LOCALAPPDATA%\koe-store-admin.txt` に入ります（リポジトリにも OneDrive にも入りません）。
   **`ID_SALT` は後から変えないでください。** 変えると、全員の今月の使用量が 0 からになります。

6. **中継を公開する**

   ```powershell
   npx wrangler deploy -c wrangler.local.toml
   ```

   最後に `https://koe-store.＜あなたの名前＞.workers.dev` と表示されます。

7. **アプリに中継の場所を教える**（GitHub の Variables。リポジトリのファイルには書きません）

   ```powershell
   gh variable set KOE_CLOUD_HOST -R yasuya33/koe-kb --body "koe-store.＜あなたの名前＞.workers.dev"
   ```

   次に TestFlight に上げたビルドから、設定画面にサブスクが出ます。Variables が空のビルドは、クラウドを「準備中」と出し、サブスクも売りません。

## 使い方の分布を見る

```powershell
Invoke-RestMethod "https://koe-store.＜あなたの名前＞.workers.dev/stats?month=2026-12" -Headers @{ Authorization = "Bearer $(Get-Content $env:LOCALAPPDATA\koe-store-admin.txt)" }
```

`users`（その月に使った人数）、`p50` / `p90` / `p99` / `max`（1 人あたりの時間）、`buckets`（時間帯ごとの人数）が返ります。

## 変えたいとき

- **使いすぎの線:** `wrangler.local.toml` の `MONTH_SECONDS`（秒）と `DAY_SECONDS`（秒）を書き換えて、`npx wrangler deploy -c wrangler.local.toml` で反映します。
- **モデル:** `TRANSCRIBE_MODEL`（既定 `gpt-transcribe`）と `CHAT_MODEL`（既定 `gpt-6-luna`）。
  前の既定の `gpt-4o-mini` は 2027-01-14、`gpt-4o-mini-transcribe` は 2027-02-26 に OpenAI が終了します。
  自分用の `wrangler.local.toml` に前の名前が残っていると、そちらが使われます。`COST_LIMIT_USD` と `DAY_COST_LIMIT_USD` も一緒に直してください。
- **録音を Groq で文字にする（約 1/7 の費用）:** Groq への送信に同意した人の録音だけが対象です。前の版のアプリからの録音は、これまでどおり OpenAI で文字にします。
  使えない・失敗したときも OpenAI で文字にします。https://console.groq.com/keys でキーを作り（従量課金を有効にし、Data Controls で Zero Data Retention をオンにするのがおすすめ）、
  同意の画面に Groq が載った版を公開し、プライバシーポリシーも更新してから入れてください。

  ```powershell
  npx wrangler secret put GROQ_API_KEY -c wrangler.local.toml
  ```

  やめるときは `npx wrangler secret delete GROQ_API_KEY -c wrangler.local.toml` です。
- **商品を足す:** `PRODUCT_IDS` に足し、アプリの `KoeSubscription.productIDs` にも足します。

## 試すとき

- TestFlight と App Store の審査での購入は Sandbox です。既定では通します（`ALLOW_SANDBOX = "0"` にすると審査で使えなくなります）。
- Xcode から直接入れた開発版は、App Attest が開発用の環境になります。試すときだけ `ALLOW_ATTEST_DEV = "1"` を足してください。

## 制限

- KV は書き込みがほかの地域に届くまで最大 60 秒かかるので、同時にたくさん送ると、線を少し超えることがあります（OpenAI の Limits を歯止めにします）。
- 一度に送る録音は 20 分までです（それより長い録音は端末内で文字にします）。
- 取引の JWS は、証明書の有効期限を「今」で確かめています。Apple が署名の証明書を入れ替えたあとに古い JWS が弾かれる・課金の猶予期間（Billing Grace Period）の人が端末内に回る、といったことが起きたら、`signedDate` を基準にする形に変えます。
- 返金はアプリの StoreKit が反映した時点で止まります（アプリが送る JWS は署名に含めているので、古い JWS を差し込むことはできません）。
