// koe-store: KoeStyle（ストア版）のサブスクのクラウド文字起こし・整形の中継（Cloudflare Workers）。
// 個人版の koe-cloud（合言葉の方式）とは別の Worker。OpenAI の鍵は Secret の OPENAI_API_KEY にだけ置く。
//
// 人の見分け方: アプリが送る StoreKit 2 の署名付きの取引（JWS）を Apple の証明書で検証し、originalTransactionId を
//   Secret の ID_SALT で HMAC にかけた値（元に戻せない ID）で数える。正規のアプリかは App Attest で確かめる。
// 使いすぎ: 月（日本時間）に MONTH_SECONDS、日に DAY_SECONDS を超えたら、止めずに {"fallback", "message"} を返す
//   （アプリは端末内の文字起こしに切り替えて、理由を表示する）。表向きは上限なし。
// 録音も文章も保存しない。KV に残るのは、ID ごとの月と日の使用量（秒・回数）と、App Attest の公開鍵だけ。
//
//   GET  /challenge  → {"challenge"}（App Attest の登録に使う。10 分有効。KV には書かない）
//   POST /attest     {"keyId", "attestation"(base64), "challenge"} → {"ok": true}
//   以下はヘッダー X-Koe-JWS（取引の JWS）・X-Koe-Key（App Attest の keyId）・X-Koe-Assertion（base64）が要る。
//   アサーションの clientData は「パス \n JWS の SHA-256（16 進） \n X-Koe-Seconds（無ければ空） \n 本文のバイト列」
//   （JWS と秒数も署名に入れて、途中で差し替えられないようにする）
//   POST /transcribe multipart の file（m4a）、ヘッダー X-Koe-Seconds → {"text", "polished", "ms"} か {"fallback", "message"}
//     任意の欄: polish（整形の指示。あれば、文字起こしに続けて整形もして polished に入れる。往復を 1 回にするため）
//               groq=1（録音を Groq に送ることに同意した人。Secret の GROQ_API_KEY があれば Groq で文字にし、失敗したら OpenAI で）
//     polished が null のときは、整形が要らないか、できなかった（アプリが同じ基準で見分けて、要れば自分で整形する）
//   POST /chat       {"instructions", "prompt", "max_tokens"} → {"text"} か {"fallback", "message"}
//   GET  /usage      → {"month": 今月の秒数, "day": 今日の秒数, "fallback", "message"}
//   GET  /stats?month=YYYY-MM  ヘッダー Authorization: Bearer ＜Secret の ADMIN_TOKEN＞ → 人ごとの月の使用時間の分布

import * as x509 from "@peculiar/x509";

x509.cryptoProvider.set(crypto);

// Apple Root CA - G3（App Store の署名付きの取引の根）の SHA-256 指紋。https://www.apple.com/certificateauthority/
const APPLE_ROOT_G3_SHA256 = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
// Apple App Attestation Root CA（2045 年まで有効）。同じ場所の Apple_App_Attestation_Root_CA.pem
const APP_ATTEST_ROOT_PEM = `-----BEGIN CERTIFICATE-----
MIICITCCAaegAwIBAgIQC/O+DvHN0uD7jG5yH2IXmDAKBggqhkjOPQQDAzBSMSYw
JAYDVQQDDB1BcHBsZSBBcHAgQXR0ZXN0YXRpb24gUm9vdCBDQTETMBEGA1UECgwK
QXBwbGUgSW5jLjETMBEGA1UECAwKQ2FsaWZvcm5pYTAeFw0yMDAzMTgxODMyNTNa
Fw00NTAzMTUwMDAwMDBaMFIxJjAkBgNVBAMMHUFwcGxlIEFwcCBBdHRlc3RhdGlv
biBSb290IENBMRMwEQYDVQQKDApBcHBsZSBJbmMuMRMwEQYDVQQIDApDYWxpZm9y
bmlhMHYwEAYHKoZIzj0CAQYFK4EEACIDYgAERTHhmLW07ATaFQIEVwTtT4dyctdh
NbJhFs/Ii2FdCgAHGbpphY3+d8qjuDngIN3WVhQUBHAoMeQ/cLiP1sOUtgjqK9au
Yen1mMEvRq9Sk3Jm5X8U62H+xTD3FE9TgS41o0IwQDAPBgNVHRMBAf8EBTADAQH/
MB0GA1UdDgQWBBSskRBTM72+aEH/pwyp5frq5eWKoTAOBgNVHQ8BAf8EBAMCAQYw
CgYIKoZIzj0EAwMDaAAwZQIwQgFGnByvsiVbpTKwSga0kP0e8EeDS4+sQmTvb7vn
53O5+FRXgeLhpJ06ysC5PrOyAjEAp5U4xDgEgllF7En3VcE3iexZZtKeYnpqtijV
oyFraWVIyd/dganmrduC1bmTBGwD
-----END CERTIFICATE-----`;

const MESSAGES = {
  month: "今月はたくさん使われたので、来月 1 日まで端末内で文字起こししています",
  day: "今日はたくさん使われたので、明日まで端末内で文字起こししています",
  subscription: "サブスクを確認できなかったので、端末内で文字起こししています",
  chat: "今月はたくさん使われたので、端末内で整形しています",
  chatDay: "今日はたくさん使われたので、明日まで端末内で整形しています",
  busy: "短い時間にたくさん送られたので、今回は端末内で処理しています。少し待ってからもう一度お試しください",
};

// 守り（費用の歯止め）。値は wrangler.toml の [vars] で変えられる。無ければここの既定
//   COST_LIMIT_USD / DAY_COST_LIMIT_USD: 1 人あたりの月・日の OpenAI の費用（ドル。OpenAI が返す使用量から数える）。
//     秒数や回数の上限をすり抜ける使い方（低いビットレートの長い音声、長い指示を何千回も）でも、費用で止まる。
//   DAY_CHAT_LIMIT: 1 人あたりの日の整形・要約の回数。
//   SANDBOX_*: TestFlight・審査（Sandbox の無料の購入）の人の上限。審査で試すには足りる量にしてある。
//   価格（1M トークンあたりのドル）: PRICE_AUDIO_IN / PRICE_TRANSCRIBE_TEXT_IN / PRICE_TRANSCRIBE_OUT / PRICE_CHAT_IN / PRICE_CHAT_OUT
//     文字起こしの時間あたり（ドル）: PRICE_OPENAI_MINUTE / PRICE_GROQ_HOUR（Groq は 1 回 10 秒が最低）
const DEFAULTS = {
  MONTH_SECONDS: 108000, DAY_SECONDS: 14400, FILE_LIMIT: 10000, CHAT_LIMIT: 5000, DAY_CHAT_LIMIT: 500,
  COST_LIMIT_USD: 9, DAY_COST_LIMIT_USD: 1.5,
  SANDBOX_MONTH_SECONDS: 7200, SANDBOX_FILE_LIMIT: 300, SANDBOX_CHAT_LIMIT: 300, SANDBOX_COST_LIMIT_USD: 0.7,
  PRICE_AUDIO_IN: 3, PRICE_TRANSCRIBE_TEXT_IN: 1.25, PRICE_TRANSCRIBE_OUT: 5, PRICE_CHAT_IN: 0.1, PRICE_CHAT_OUT: 0.5,
  PRICE_OPENAI_MINUTE: 0.0045, PRICE_GROQ_HOUR: 0.04,
};
const num = (env, k) => {
  const v = Number(env[k]);
  return Number.isFinite(v) && env[k] !== undefined && env[k] !== "" ? v : DEFAULTS[k];
};

/** その人の上限。Sandbox（TestFlight・審査の無料の購入）は小さくする */
function limitsFor(env, sandbox) {
  const l = {
    month: num(env, "MONTH_SECONDS"), day: num(env, "DAY_SECONDS"), files: num(env, "FILE_LIMIT"),
    chats: num(env, "CHAT_LIMIT"), dayChats: num(env, "DAY_CHAT_LIMIT"),
    cost: num(env, "COST_LIMIT_USD") * 1e6, dayCost: num(env, "DAY_COST_LIMIT_USD") * 1e6, // 100 万分の 1 ドル単位
  };
  if (sandbox) {
    l.month = Math.min(l.month, num(env, "SANDBOX_MONTH_SECONDS"));
    l.files = Math.min(l.files, num(env, "SANDBOX_FILE_LIMIT"));
    l.chats = Math.min(l.chats, num(env, "SANDBOX_CHAT_LIMIT"));
    l.cost = Math.min(l.cost, num(env, "SANDBOX_COST_LIMIT_USD") * 1e6);
  }
  return l;
}

/** 費用（100 万分の 1 ドル）。tokens は 100 万あたりのドル × トークン数 */
const priced = (env, pairs) => pairs.reduce((s, [k, n]) => s + num(env, k) * Math.max(0, Number(n) || 0), 0);

/** Cloudflare の Rate Limiting（wrangler.toml の [[ratelimits]]）。無ければ何もしない。壊れていても止めない */
async function tooFast(limiter, key) {
  if (!limiter || typeof limiter.limit !== "function" || !key) return false;
  try {
    const { success } = await limiter.limit({ key });
    return !success;
  } catch {
    return false;
  }
}
const DAY_MS = 86400000;

export default makeWorker({ jwsRootSha256: APPLE_ROOT_G3_SHA256, attestRootPem: APP_ATTEST_ROOT_PEM });

/** trust: 根の証明書（テストでは自前の根に差し替える） */
export function makeWorker(trust) {
  const attestRoot = new x509.X509Certificate(trust.attestRootPem);
  return {
    async fetch(req, env, ctx) {
      try {
        return await handle(req, env, { ...trust, attestRoot }, ctx);
      } catch (e) {
        if (e instanceof Fail) return json(e.body, e.status);
        console.log("error", e?.message);
        return json({ error: "server" }, 500);
      }
    },
  };
}

class KVError extends Error {}

// KV に書けなかったら true。次の要求からは、書けるまで外部の AI を呼ばない（書けない間は上限が進まず、費用の歯止めが効かないため）
let kvDown = false;
const kvFailed = (e) => { kvDown = true; console.log("kv", e?.message); };

class Fail extends Error {
  constructor(status, body) {
    super(body.error || body.fallback);
    this.status = status;
    this.body = body;
  }
}

async function handle(req, env, trust, ctx) {
  for (const k of ["OPENAI_API_KEY", "ID_SALT", "TEAM_ID"]) if (!env[k]) return json({ error: "not configured" }, 500);
  const url = new URL(req.url);
  const path = url.pathname;
  const now = Date.now();
  const kv = env.KOE_USAGE;
  const ms = {}; // 区間ごとの時間（アプリの動作ログに出す。中身は書かない）
  let mark = now;
  const lap = (k) => { const t = Date.now(); ms[k] = t - mark; mark = t; };

  // 1 つの接続元からの連打（鍵の登録・偽の要求の山）は、KV や署名の確認の前に断る
  if (path !== "/stats" && (await tooFast(env.IP_LIMITER, req.headers.get("cf-connecting-ip"))))
    return json({ fallback: "busy", message: MESSAGES.busy }, 429);

  if (path === "/challenge" && req.method === "GET") return json({ challenge: await makeChallenge(env, now) });

  if (path === "/attest" && req.method === "POST") {
    let b;
    try { b = await req.json(); } catch { return json({ error: "bad request" }, 400); }
    const { keyId, attestation, challenge } = b || {};
    if (typeof keyId !== "string" || typeof attestation !== "string" || typeof challenge !== "string" || keyId.length > 100 || attestation.length > 20000)
      return json({ error: "bad request" }, 400);
    if (!(await checkChallenge(env, challenge, now))) return json({ error: "challenge" }, 401);
    if (await kv.get(`k:${keyId}`)) return json({ error: "exists" }, 409); // 登録し直しで回数を 0 に戻させない
    const pub = await attestGuard(() => verifyAttestation(fromB64(attestation), keyId, challenge, env, trust.attestRoot, now));
    await kv.put(`k:${keyId}`, JSON.stringify({ pub: toB64(pub), n: 0 }));
    return json({ ok: true });
  }

  if (path === "/stats" && req.method === "GET") {
    if (!env.ADMIN_TOKEN || !sameText(req.headers.get("authorization") || "", `Bearer ${env.ADMIN_TOKEN}`)) return json({ error: "unauthorized" }, 401);
    const month = /^\d{4}-\d{2}$/.test(url.searchParams.get("month") || "") ? url.searchParams.get("month") : jst(now).month;
    return json(await stats(kv, month));
  }

  const method = { "/transcribe": "POST", "/chat": "POST", "/usage": "GET" }[path];
  if (!method || req.method !== method) return json({ error: "not found" }, 404);
  if (Number(req.headers.get("content-length") || 0) > 26 * 1024 * 1024) return json({ error: "too large" }, 413);
  // 本文（最大 26 MB）を受け取る前に、登録済みの鍵かを確かめる（偽の大きな要求で手間をかけさせない）
  const stored = await attestGuard(() => loadKey(req, env));
  const body = new Uint8Array(await req.arrayBuffer());
  if (body.length > 26 * 1024 * 1024) return json({ error: "too large" }, 413); // OpenAI が受けるのは 25 MB まで

  lap("receive");
  // 回数の書き込みは待たずに進め、返事の前に確かめる（KV の書き込みを待つ間に、文字起こしを始められる）
  const [counted] = await attestGuard(() => checkAssertion(req, env, path, body, stored));
  ctx?.waitUntil?.(counted);
  const tx = await verifyTransaction(req.headers.get("x-koe-jws") || "", env, trust.jwsRootSha256, now);
  if (!tx) return json({ fallback: "subscription", message: MESSAGES.subscription }, 403);

  const id = await hmacHex(env.ID_SALT, `id:${tx.originalTransactionId}`);
  // 1 人（1 つのサブスク）からの連打。KV は書き込みが遅れて届くので、同時にたくさん送って上限を越えるのをここで抑える
  if (path !== "/usage" && (await tooFast(env.USER_LIMITER, id))) return json({ fallback: "busy", message: MESSAGES.busy }, 429);

  const lim = limitsFor(env, tx.environment === "Sandbox");
  const { month, day } = jst(now);
  const mKey = `m:${month}:${id}`;
  const dKey = `d:${day}:${id}`;
  const [mRaw, dRaw0] = await Promise.all([kv.get(mKey), kv.get(dKey)]);
  const m = { s: 0, f: 0, c: 0, u: 0, ...JSON.parse(mRaw || "{}") };
  const dRaw = dRaw0 || "0";
  const d = dRaw.startsWith("{") ? { s: 0, c: 0, u: 0, ...JSON.parse(dRaw) } : { s: Number(dRaw) || 0, c: 0, u: 0 }; // 前の形は秒数だけ
  const monthOver = m.s >= lim.month || m.f >= lim.files || m.u >= lim.cost;
  const over = monthOver ? "month" : d.s >= lim.day || d.u >= lim.dayCost ? "day" : null;
  // 分布を見るため 1 年余り残す。書けなくても（KV の混雑など）、料金のかかった結果は返す
  const save = () =>
    Promise.all([
      kv.put(mKey, JSON.stringify(m), { metadata: { s: m.s, u: Math.round(m.u) }, expirationTtl: 400 * 86400 }),
      kv.put(dKey, JSON.stringify(d), { expirationTtl: 3 * 86400 }),
    ]).catch(kvFailed);

  if (path === "/usage") return json({ month: m.s, day: d.s, fallback: over, message: over ? MESSAGES[over] : null });

  if (path === "/transcribe") {
    if (over) return json({ fallback: over, message: MESSAGES[over] });
    let input;
    try {
      input = await new Request(req.url, { method: "POST", headers: { "content-type": req.headers.get("content-type") || "" }, body }).formData();
    } catch { return json({ error: "bad request" }, 400); }
    const file = input.get("file");
    if (!(file instanceof File)) return json({ error: "no file" }, 400);
    const polish = input.get("polish");
    if (polish !== null && (typeof polish !== "string" || polish.length > 4000)) return json({ error: "bad request" }, 400);
    // 秒数はアプリの申告。少なめの申告ですり抜けないよう、大きさからの下限（128kbps と見なす）も使う
    const seconds = Math.max(1, Math.ceil(Number(req.headers.get("x-koe-seconds")) || 0), Math.ceil(file.size / 16000));
    lap("check");
    const heard = (input.get("groq") === "1" && env.GROQ_API_KEY && (await groq(env, file, seconds))) || (await openaiTranscribe(env, file, seconds));
    lap("transcribe");
    if (heard.failed) return json({ error: "upstream", status: heard.failed }, 502);
    for (const x of [m, d]) { x.s += heard.seconds; x.u += heard.cost; }
    m.f += 1;
    let polished = null;
    if (polish && heard.text.length <= 5000 && needsPolish(heard.text) && !chatOver(m, d, lim)) {
      // 失敗・時間切れでも、文字起こしは返す（アプリが整形をやり直す）
      const a = await chat(env, polish, `次の文字起こしを整えてください。\n\n${heard.text}`, Math.min(4000, heard.text.length + 200), AbortSignal.timeout(15000)).catch(() => ({ failed: 0 }));
      lap("polish");
      if (a.cost !== undefined) {
        for (const x of [m, d]) { x.c += 1; x.u += a.cost; }
        polished = a.text || null;
      }
    }
    const saved = Promise.all([save(), counted]);
    // 続けて /chat が来ないと分かるときは、記録を待たずに返す（来るときに待たないと、古い値を読んで上書きし、数え漏れる）
    if (ctx?.waitUntil && polish && (polished || !needsPolish(heard.text))) ctx.waitUntil(saved);
    else await saved;
    lap("save");
    return json({ text: heard.text, polished, ms, by: heard.by });
  }

  // /chat: 整形・要約は安いので、秒数の上限では止めない（回数と費用の上限）
  const stop = chatOver(m, d, lim);
  if (stop) return json({ fallback: stop, message: MESSAGES[stop] });
  let b;
  try { b = JSON.parse(new TextDecoder().decode(body)); } catch { return json({ error: "bad request" }, 400); }
  const { instructions, prompt, max_tokens } = b || {};
  if (typeof instructions !== "string" || typeof prompt !== "string") return json({ error: "bad request" }, 400);
  if (instructions.length + prompt.length > 20000) return json({ error: "too large" }, 413); // アプリは 8,000 字ずつ送る
  if (!prompt.trim()) return json({ error: "bad request" }, 400); // 空の文で OpenAI を呼ばない
  const a = await chat(env, instructions, prompt, Math.max(1, Math.min(Math.floor(Number(max_tokens)) || 1000, 4000)));
  if (a.failed) return json({ error: "upstream", status: a.failed }, 502);
  for (const x of [m, d]) { x.c += 1; x.u += a.cost; }
  await Promise.all([save(), counted]);
  return json({ text: a.text });
}

/** 整形・要約を止める理由（MESSAGES のキー）。止めないなら null */
const chatOver = (m, d, lim) => (m.c >= lim.chats || m.u >= lim.cost ? "chat" : d.c >= lim.dayChats || d.u >= lim.dayCost ? "chatDay" : null);

// MARK: 外部の AI

/** OpenAI で文字にする。{ text, seconds（数える秒数）, cost, by } か { failed: 状態コード } */
async function openaiTranscribe(env, file, seconds) {
  const model = env.TRANSCRIBE_MODEL || "gpt-transcribe";
  const form = new FormData();
  form.append("file", file, "audio.m4a");
  form.append("model", model);
  form.append(model.startsWith("gpt-4o") || model.startsWith("whisper") ? "language" : "languages[]", "ja"); // 新しいモデルは複数形で受ける
  form.append("response_format", "json");
  const r = await fetch("https://api.openai.com/v1/audio/transcriptions", {
    method: "POST",
    headers: { authorization: `Bearer ${env.OPENAI_API_KEY}` },
    body: form,
  });
  if (!r.ok) return { failed: r.status };
  const { text, usage } = await r.json();
  // 費用は OpenAI が返す使用量で数える（低いビットレートの長い音声も、実際にかかった分で数える）。無ければ時間で見積もる
  const counted = usage?.type === "duration" ? Math.max(seconds, Math.ceil(Number(usage.seconds) || 0)) : seconds;
  const tokenCost = usage?.type === "tokens"
    ? priced(env, [
        ["PRICE_AUDIO_IN", usage.input_token_details?.audio_tokens ?? usage.input_tokens],
        ["PRICE_TRANSCRIBE_TEXT_IN", usage.input_token_details?.text_tokens],
        ["PRICE_TRANSCRIBE_OUT", usage.output_tokens],
      ])
    : 0;
  return { text: (text || "").trim(), seconds: counted, cost: Math.max(tokenCost, (counted * num(env, "PRICE_OPENAI_MINUTE") * 1e6) / 60), by: "openai" };
}

const GROQ_PROMPT = "はい、分かりました。では、始めましょう。";

/** Groq（Whisper）で文字にする。使えない・失敗・遅いときは null（呼び出し側が OpenAI で文字にする） */
async function groq(env, file, seconds) {
  try {
    const form = new FormData();
    form.append("file", file, "audio.m4a");
    form.append("model", env.GROQ_MODEL || "whisper-large-v3-turbo");
    form.append("language", "ja");
    form.append("prompt", GROQ_PROMPT); // Whisper は見本の書き方にならうので、句読点の付いた文を見せる
    form.append("response_format", "verbose_json");
    const r = await fetch("https://api.groq.com/openai/v1/audio/transcriptions", {
      method: "POST",
      headers: { authorization: `Bearer ${env.GROQ_API_KEY}` },
      body: form,
      signal: AbortSignal.timeout(Math.min(30000, 5000 + seconds * 50)), // 詰まっていたら早めに OpenAI へ
    });
    if (!r.ok) {
      console.log("groq", r.status);
      return null;
    }
    const data = await r.json();
    if (typeof data.text !== "string") return null;
    const counted = Math.max(seconds, Math.ceil(Number(data.duration) || 0));
    return { text: whisperText(data), seconds: counted, cost: (Math.max(10, counted) * num(env, "PRICE_GROQ_HOUR") * 1e6) / 3600, by: "groq" };
  } catch (e) {
    console.log("groq", e?.name);
    return null;
  }
}

/** Whisper は無音の所に話していない文を作ることがあるので、声が無いと見ている区切りを除く */
export function whisperText(data) {
  const segs = Array.isArray(data.segments) ? data.segments : [];
  const kept = segs.filter((g) => {
    const silent = Number(g.no_speech_prob) || 0;
    if (silent > 0.6 && Number(g.avg_logprob) < -1) return false;
    const t = (g.text || "").trim();
    return !(silent > 0.2 && (/^(ご視聴|ご清聴)ありがとうございました[。.]?$/.test(t) || (silent > 0.6 && t.length > 5 && GROQ_PROMPT.includes(t))));
  });
  return (kept.length === segs.length ? data.text : kept.map((g) => g.text || "").join("")).trim();
}

/** 指示と文を渡して返事をもらう。{ text, cost } か { failed: 状態コード } */
async function chat(env, instructions, prompt, maxTokens, signal) {
  const model = env.CHAT_MODEL || "gpt-6-luna";
  const r = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    signal,
    headers: { authorization: `Bearer ${env.OPENAI_API_KEY}`, "content-type": "application/json" },
    body: JSON.stringify({
      model,
      messages: [
        { role: "system", content: instructions },
        { role: "user", content: prompt },
      ],
      max_completion_tokens: maxTokens,
      // gpt-4 系は temperature を低く。gpt-6 系は考える時間を無くす（整形には要らず、遅くなり、返す量の枠も使う）
      ...(model.startsWith("gpt-4") ? { temperature: 0.2 } : { reasoning_effort: "none" }),
    }),
  });
  if (!r.ok) return { failed: r.status };
  const data = await r.json();
  // 使用量が無いときは、日本語 1 字を 1 トークンとして、出力は上限いっぱいと見積もる
  const cost = data.usage
    ? priced(env, [["PRICE_CHAT_IN", data.usage.prompt_tokens], ["PRICE_CHAT_OUT", data.usage.completion_tokens]])
    : priced(env, [["PRICE_CHAT_IN", instructions.length + prompt.length], ["PRICE_CHAT_OUT", maxTokens]]);
  return { text: data.choices?.[0]?.message?.content || "", cost };
}

/** AI で整える必要があるか。アプリの KoePolishCheck.needsPolish と同じ基準（変えるときは両方と、両方の確認を直す） */
export function needsPolish(raw) {
  const s = [...raw.trim()];
  const text = s.join("");
  if (!text) return false;
  if (s.length > 40) return true;
  if (s.length > 12 && !/[。、？！?!]/.test(text)) return true;
  if (POLISH_WORDS.some((w) => text.includes(w))) return true;
  const c = s.filter((x) => /[\p{L}\p{N}]/u.test(x));
  for (let n = 2; n <= 6; n++)
    for (let i = 0; i + n * 2 <= c.length; i++) if (c.slice(i, i + n).join("") === c.slice(i + n, i + n * 2).join("")) return true;
  return false;
}
const POLISH_WORDS = [
  "えーっと", "えーと", "えっと", "あのー", "そのー", "うーん", "えー", "あの", "まあ", "んー",
  "いや", "じゃな", "ではな", "間違", "まちが", "違う", "ちがう", "訂正", "やっぱ", "もとい", "ごめん",
  "えと", "その、", "なんか", "あー", "まぁ", "うー",
];

// MARK: 日付・分布

/** 日本時間の年月と年月日 */
function jst(now) {
  const s = new Date(now + 9 * 3600000).toISOString();
  return { month: s.slice(0, 7), day: s.slice(0, 10) };
}

async function stats(kv, month) {
  const hours = [];
  let micro = 0; // その月の OpenAI の費用の合計（見積もり。100 万分の 1 ドル）
  let cursor;
  do {
    const page = await kv.list({ prefix: `m:${month}:`, cursor });
    for (const k of page.keys) {
      hours.push((k.metadata?.s || 0) / 3600);
      micro += k.metadata?.u || 0;
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  hours.sort((a, b) => a - b);
  const q = (p) => (hours.length ? Math.round(hours[Math.min(hours.length - 1, Math.floor(p * hours.length))] * 10) / 10 : 0);
  const edges = [1, 5, 10, 20, 30];
  const buckets = {};
  edges.forEach((e, i) => (buckets[`${i ? edges[i - 1] : 0}-${e}h`] = hours.filter((h) => h >= (i ? edges[i - 1] : 0) && h < e).length));
  buckets["30h+"] = hours.filter((h) => h >= 30).length;
  return { month, users: hours.length, usd: Math.round(micro / 1e4) / 100, p50: q(0.5), p90: q(0.9), p99: q(0.99), max: q(1), buckets };
}

// MARK: StoreKit 2 の署名付きの取引（JWS）

const txCache = new Map(); // 同じ JWS を毎回検証し直さない（isolate の中だけ）

/** 有効なサブスクの取引なら中身を、そうでなければ null を返す */
export async function verifyTransaction(jws, env, rootSha256, now) {
  let tx = txCache.get(jws);
  if (!tx) {
    tx = await verifyJWS(jws, rootSha256, now).catch(() => null);
    if (!tx) return null;
    if (txCache.size > 1000) txCache.clear();
    txCache.set(jws, tx);
  }
  const products = (env.PRODUCT_IDS || "com.koestyle.cloud.monthly").split(","); // 広告なしのプランの取引は通さない
  const envs = env.ALLOW_SANDBOX === "0" ? ["Production"] : ["Production", "Sandbox"]; // TestFlight と審査は Sandbox
  const ok =
    tx.bundleId === (env.BUNDLE_ID || "com.koestyle") &&
    products.includes(tx.productId) &&
    envs.includes(tx.environment) &&
    !tx.revocationDate &&
    typeof tx.originalTransactionId === "string" &&
    Number(tx.expiresDate) > now - 10 * 60000; // 更新の直後に古い取引が届くことがあるので 10 分だけ待つ
  return ok ? tx : null;
}

async function verifyJWS(jws, rootSha256, now) {
  const parts = jws.split(".");
  if (parts.length !== 3 || jws.length > 20000) throw new Error("jws");
  const header = JSON.parse(new TextDecoder().decode(fromB64(parts[0])));
  if (header.alg !== "ES256" || !Array.isArray(header.x5c) || header.x5c.length !== 3) throw new Error("jws header");
  const [leaf, inter, root] = header.x5c.map((c) => new x509.X509Certificate(fromB64(c)));
  if (hex(await crypto.subtle.digest("SHA-256", root.rawData)) !== rootSha256) throw new Error("jws root");
  const date = new Date(now);
  if (!(await inter.verify({ publicKey: root.publicKey, date })) || !(await leaf.verify({ publicKey: inter.publicKey, date }))) throw new Error("jws chain");
  // Apple の印（取引に署名する証明書と、その中間）
  if (!leaf.getExtension("1.2.840.113635.100.6.11.1") || !inter.getExtension("1.2.840.113635.100.6.2.1")) throw new Error("jws oid");
  const key = await crypto.subtle.importKey("spki", leaf.publicKey.rawData, { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
  const ok = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, fromB64(parts[2]), new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
  if (!ok) throw new Error("jws sig");
  return JSON.parse(new TextDecoder().decode(fromB64(parts[1])));
}

// MARK: App Attest

async function makeChallenge(env, now) {
  const body = `${now}.${toB64(crypto.getRandomValues(new Uint8Array(16)))}`;
  return `${body}.${await hmacHex(env.ID_SALT, `challenge:${body}`)}`;
}

async function checkChallenge(env, challenge, now) {
  const i = challenge.lastIndexOf(".");
  if (i < 0) return false;
  const body = challenge.slice(0, i);
  const ts = Number(body.split(".")[0]);
  return sameText(challenge.slice(i + 1), await hmacHex(env.ID_SALT, `challenge:${body}`)) && now - ts < 600000 && ts <= now + 60000;
}

/** 登録（attestation）を検証して、鍵の公開鍵（SPKI）を返す */
export async function verifyAttestation(bytes, keyId, challenge, env, root, now) {
  const fail = (why) => { throw new Fail(401, { error: "attest", why }); };
  let att;
  try { att = cbor(bytes); } catch { fail("cbor"); }
  if (att?.fmt !== "apple-appattest" || !Array.isArray(att.attStmt?.x5c) || att.attStmt.x5c.length < 2 || !(att.authData instanceof Uint8Array)) fail("format");
  const [cred, inter] = att.attStmt.x5c.slice(0, 2).map((c) => new x509.X509Certificate(c));
  const date = new Date(now);
  if (!(await inter.verify({ publicKey: root.publicKey, date })) || !(await cred.verify({ publicKey: inter.publicKey, date }))) fail("chain");
  const authData = att.authData;
  const nonce = await sha256(concat(authData, await sha256(new TextEncoder().encode(challenge))));
  const ext = new Uint8Array(cred.getExtension("1.2.840.113635.100.8.2")?.value || []);
  // 拡張の中身は SEQUENCE { [1] { OCTET STRING(32) nonce } }。末尾の 04 20 ＋ 32 バイトを比べる
  if (ext.length < 34 || ext[ext.length - 34] !== 0x04 || ext[ext.length - 33] !== 0x20 || !equal(ext.subarray(ext.length - 32), nonce)) fail("nonce");
  const spki = new Uint8Array(cred.publicKey.rawData);
  if (spki.length !== 91) fail("key");
  const keyBytes = fromB64(keyId);
  if (!equal(await sha256(spki.subarray(26)), keyBytes)) fail("keyId"); // 鍵の点（65 バイト）の SHA-256 が keyId
  if (authData.length < 55) fail("authData");
  if (!equal(authData.subarray(0, 32), await sha256(new TextEncoder().encode(`${env.TEAM_ID}.${env.BUNDLE_ID || "com.koestyle"}`)))) fail("rpId");
  if (readU32(authData, 33) !== 0) fail("counter");
  const aaguid = new TextDecoder().decode(authData.subarray(37, 53));
  const okGuid = aaguid === "appattest\0\0\0\0\0\0\0" || (env.ALLOW_ATTEST_DEV === "1" && aaguid === "appattestdevelop");
  if (!okGuid) fail("aaguid");
  const idLen = (authData[53] << 8) | authData[54];
  if (!equal(authData.subarray(55, 55 + idLen), keyBytes)) fail("credId");
  return spki;
}

/** 要求の鍵（X-Koe-Key）が登録済みなら、その公開鍵と回数を返す */
async function loadKey(req, env) {
  const keyId = req.headers.get("x-koe-key") || "";
  const raw = keyId && keyId.length <= 100 ? await env.KOE_USAGE.get(`k:${keyId}`).catch(() => { throw new KVError(); }) : null;
  const stored = JSON.parse(raw || "null");
  if (!stored) throw new Fail(401, { error: "attest", why: "unknown key" });
  return stored;
}

/** 要求ごとのアサーションを検証して、回数を進める（同じ要求の使い回しを弾く）。戻り値は [回数の書き込み]（待たなくてよい。失敗しても投げない。Promise のまま返すと await で待ってしまうので配列に入れる） */
async function checkAssertion(req, env, path, body, stored) {
  const fail = (why) => { throw new Fail(401, { error: "attest", why }); };
  const keyId = req.headers.get("x-koe-key") || "";
  let a;
  try { a = cbor(fromB64(req.headers.get("x-koe-assertion") || "")); } catch { fail("cbor"); }
  if (!(a?.signature instanceof Uint8Array) || !(a.authenticatorData instanceof Uint8Array) || a.authenticatorData.length < 37) fail("format");
  const jwsHash = hex(await sha256(new TextEncoder().encode(req.headers.get("x-koe-jws") || "")));
  const head = `${path}\n${jwsHash}\n${req.headers.get("x-koe-seconds") || ""}\n`;
  const clientDataHash = await sha256(concat(new TextEncoder().encode(head), body));
  const nonce = await sha256(concat(a.authenticatorData, clientDataHash));
  const key = await crypto.subtle.importKey("spki", fromB64(stored.pub), { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
  let sig;
  try { sig = derToRaw(a.signature); } catch { fail("signature"); }
  if (!(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, sig, nonce))) fail("signature");
  if (!equal(a.authenticatorData.subarray(0, 32), await sha256(new TextEncoder().encode(`${env.TEAM_ID}.${env.BUNDLE_ID || "com.koestyle"}`)))) fail("rpId");
  const n = readU32(a.authenticatorData, 33);
  if (n <= stored.n) fail("counter");
  const written = env.KOE_USAGE.put(`k:${keyId}`, JSON.stringify({ ...stored, n }));
  if (!kvDown) return [written.catch(kvFailed)];
  // 前に書けなかったときは、書けたのを確かめてから進む（書けなければ 503）
  try { await written; } catch { throw new KVError("put"); }
  kvDown = false;
  return [undefined];
}

/** 壊れた証明書・base64 なども「App Attest で確かめられない」（401）として返す。アプリは鍵を作り直す */
async function attestGuard(fn) {
  try {
    return await fn();
  } catch (e) {
    if (e instanceof Fail) throw e;
    if (e instanceof KVError) throw new Fail(503, { error: "busy" });
    throw new Fail(401, { error: "attest", why: "invalid" });
  }
}

// MARK: 小さな道具

/** App Attest が使う分だけの CBOR の読み取り（整数・バイト列・文字列・配列・マップ） */
export function cbor(buf) {
  let p = 0;
  const need = (n) => { if (n > buf.length - p) throw new Error("cbor short"); };
  const item = (depth) => {
    if (depth > 8) throw new Error("cbor deep");
    need(1);
    const ib = buf[p++], mt = ib >> 5, ai = ib & 31;
    let n = ai;
    if (ai === 24) { need(1); n = buf[p++]; }
    else if (ai === 25) { need(2); n = (buf[p] << 8) | buf[p + 1]; p += 2; }
    else if (ai === 26) { need(4); n = readU32(buf, p); p += 4; }
    else if (ai > 26) throw new Error("cbor ai");
    switch (mt) {
      case 0: return n;
      case 1: return -1 - n;
      case 2: { need(n); const v = buf.subarray(p, p + n); p += n; return v; }
      case 3: { need(n); const v = new TextDecoder().decode(buf.subarray(p, p + n)); p += n; return v; }
      case 4: { need(n); const a = []; for (let i = 0; i < n; i++) a.push(item(depth + 1)); return a; }
      case 5: { need(n); const o = {}; for (let i = 0; i < n; i++) { const k = item(depth + 1); o[k] = item(depth + 1); } return o; }
      default: throw new Error("cbor type");
    }
  };
  return item(0);
}

/** ECDSA の DER 署名を WebCrypto の r||s（64 バイト）にする */
function derToRaw(der) {
  if (der[0] !== 0x30) throw new Error("der");
  let i = der[1] & 0x80 ? 2 + (der[1] & 0x7f) : 2;
  const out = new Uint8Array(64);
  for (const off of [0, 32]) {
    if (der[i] !== 0x02) throw new Error("der int");
    const len = der[i + 1];
    let v = der.subarray(i + 2, i + 2 + len);
    i += 2 + len;
    while (v.length > 32 && v[0] === 0) v = v.subarray(1);
    if (v.length > 32 || v.length === 0) throw new Error("der len");
    out.set(v, off + 32 - v.length);
  }
  return out;
}

const readU32 = (b, i) => ((b[i] << 24) >>> 0) + (b[i + 1] << 16) + (b[i + 2] << 8) + b[i + 3];
const sha256 = async (b) => new Uint8Array(await crypto.subtle.digest("SHA-256", b));
const hex = (b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
const equal = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);
function concat(a, b) {
  const o = new Uint8Array(a.length + b.length);
  o.set(a);
  o.set(b, a.length);
  return o;
}
function fromB64(s) {
  const t = s.replace(/-/g, "+").replace(/_/g, "/");
  return Uint8Array.from(atob(t + "=".repeat((4 - (t.length % 4)) % 4)), (c) => c.charCodeAt(0));
}
const toB64 = (b) => btoa(String.fromCharCode(...b));

async function hmacHex(secret, text) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return hex(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(text))).slice(0, 32);
}

function json(o, status = 200) {
  return new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json; charset=utf-8" } });
}

// 比べ方で時間差が出ないように（長さの違いだけは分かる）
function sameText(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
