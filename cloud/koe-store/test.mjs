// koe-store のテスト（node test.mjs）。Apple の根の代わりに自前の根で、取引の JWS と App Attest を作って確かめる
import assert from "node:assert";
import * as x509 from "@peculiar/x509";
import { readFileSync } from "node:fs";
import { makeWorker, needsPolish, whisperText } from "./worker.js";

x509.cryptoProvider.set(crypto);
const alg = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
const te = new TextEncoder();
const cat = (...a) => { const o = new Uint8Array(a.reduce((n, b) => n + b.length, 0)); let i = 0; for (const b of a) { o.set(b, i); i += b.length; } return o; };
const sha = async (b) => new Uint8Array(await crypto.subtle.digest("SHA-256", b));
const b64 = (b) => Buffer.from(b).toString("base64");
const b64url = (b) => Buffer.from(b).toString("base64url");
const keys = () => crypto.subtle.generateKey(alg, true, ["sign", "verify"]);
const notBefore = new Date(Date.now() - 86400000), notAfter = new Date(Date.now() + 86400000 * 30);

async function chain(interOid, leafExt, leafKey) {
  const rk = await keys(), ik = await keys();
  const root = await x509.X509CertificateGenerator.createSelfSigned({ serialNumber: "01", name: "CN=Test Root", notBefore, notAfter, signingAlgorithm: alg, keys: rk, extensions: [new x509.BasicConstraintsExtension(true, undefined, true)] });
  const inter = await x509.X509CertificateGenerator.create({ serialNumber: "02", subject: "CN=Inter", issuer: root.subject, notBefore, notAfter, signingAlgorithm: alg, publicKey: ik.publicKey, signingKey: rk.privateKey, extensions: interOid ? [new x509.Extension(interOid, false, new Uint8Array([5, 0]))] : [] });
  const lk = leafKey || (await keys());
  const leaf = await x509.X509CertificateGenerator.create({ serialNumber: "03", subject: "CN=Leaf", issuer: inter.subject, notBefore, notAfter, signingAlgorithm: alg, publicKey: lk.publicKey, signingKey: ik.privateKey, extensions: leafExt });
  return { root, inter, leaf, lk };
}

// MARK: 取引の JWS
const store = await chain("1.2.840.113635.100.6.2.1", [new x509.Extension("1.2.840.113635.100.6.11.1", false, new Uint8Array([5, 0]))]);
const rootSha = Buffer.from(await sha(new Uint8Array(store.root.rawData))).toString("hex");
async function jws(payload, c = store) {
  const h = b64url(te.encode(JSON.stringify({ alg: "ES256", x5c: [c.leaf, c.inter, c.root].map((x) => b64(new Uint8Array(x.rawData))) })));
  const p = b64url(te.encode(JSON.stringify(payload)));
  const sig = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, c.lk.privateKey, te.encode(`${h}.${p}`)));
  return `${h}.${p}.${b64url(sig)}`;
}
const tx = (o = {}) => ({ bundleId: "com.koestyle", productId: "com.koestyle.cloud.monthly", environment: "Sandbox", originalTransactionId: "2000000123456789", expiresDate: Date.now() + 3600000, ...o });

// MARK: App Attest
function enc(v) {
  const head = (mt, n) => Uint8Array.from(n < 24 ? [(mt << 5) | n] : n < 256 ? [(mt << 5) | 24, n] : n < 65536 ? [(mt << 5) | 25, n >> 8, n & 255] : [(mt << 5) | 26, n >>> 24, (n >> 16) & 255, (n >> 8) & 255, n & 255]);
  if (typeof v === "number") return head(0, v);
  if (typeof v === "string") { const b = te.encode(v); return cat(head(3, b.length), b); }
  if (v instanceof Uint8Array) return cat(head(2, v.length), v);
  if (Array.isArray(v)) return cat(head(4, v.length), ...v.map(enc));
  const ks = Object.keys(v);
  return cat(head(5, ks.length), ...ks.flatMap((k) => [enc(k), enc(v[k])]));
}
function rawToDer(raw) {
  const int = (b) => { let i = 0; while (i < 31 && b[i] === 0) i++; let v = b.subarray(i); if (v[0] & 0x80) v = cat(new Uint8Array([0]), v); return cat(new Uint8Array([2, v.length]), v); };
  const body = cat(int(raw.subarray(0, 32)), int(raw.subarray(32)));
  return cat(new Uint8Array([0x30, body.length]), body);
}
const u32 = (n) => new Uint8Array([n >>> 24, (n >> 16) & 255, (n >> 8) & 255, n & 255]);
const TEAM = "TEAM123456";
const rpHash = await sha(te.encode(`${TEAM}.com.koestyle`));
const aaguid = cat(te.encode("appattest"), new Uint8Array(7));

async function device(challenge, { rp = rpHash, guid = aaguid, counter = 0 } = {}) {
  const dk = await keys();
  const point = new Uint8Array(await crypto.subtle.exportKey("raw", dk.publicKey));
  const keyIdBytes = await sha(point);
  const authData = cat(rp, new Uint8Array([0x40]), u32(counter), guid, new Uint8Array([0, 32]), keyIdBytes);
  const nonce = await sha(cat(authData, await sha(te.encode(challenge))));
  const ext = cat(new Uint8Array([0x30, 0x24, 0xa1, 0x22, 0x04, 0x20]), nonce);
  const c = await chain(null, [new x509.Extension("1.2.840.113635.100.8.2", false, ext)], dk);
  const attestation = enc({ fmt: "apple-appattest", attStmt: { x5c: [new Uint8Array(c.leaf.rawData), new Uint8Array(c.inter.rawData)], receipt: new Uint8Array(4) }, authData });
  return { dk, keyId: b64(keyIdBytes), attestation: b64(attestation), root: c.root, n: 0 };
}
async function assertion(d, path, body, n = ++d.n, jwsText = "", seconds = "") {
  const authenticatorData = cat(rpHash, new Uint8Array([0x40]), u32(n));
  const jwsHash = Buffer.from(await sha(te.encode(jwsText))).toString("hex");
  const nonce = await sha(cat(authenticatorData, await sha(cat(te.encode(`${path}\n${jwsHash}\n${seconds}\n`), body))));
  const raw = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, d.dk.privateKey, nonce));
  return b64(enc({ signature: rawToDer(raw), authenticatorData }));
}

// MARK: 中継を動かす
const kv = new Map();
const KV = {
  get: async (k) => kv.get(k)?.v ?? null,
  put: async (k, v, o = {}) => kv.set(k, { v, metadata: o.metadata }),
  list: async ({ prefix }) => ({ keys: [...kv].filter(([k]) => k.startsWith(prefix)).map(([name, x]) => ({ name, metadata: x.metadata })), list_complete: true }),
};
const env = { OPENAI_API_KEY: "sk", ID_SALT: "salt", TEAM_ID: TEAM, ADMIN_TOKEN: "admin", KOE_USAGE: KV, DAY_SECONDS: "100", MONTH_SECONDS: "1000", CHAT_LIMIT: "2" };
let upstream = 0;
let nextUsage = null; // OpenAI が返す使用量（試すときだけ入れる）
const sent = []; // 外へ送った先と中身
let nextGroq = null; // Groq の返事（関数。無ければ 500）
let chatDown = false;
globalThis.fetch = async (url, init) => {
  upstream++;
  sent.push({ url, body: init.body });
  if (url.includes("groq.com")) return nextGroq ? nextGroq() : new Response("", { status: 500 });
  if (chatDown && url.includes("chat")) return new Response("", { status: 500 });
  const usage = nextUsage;
  nextUsage = null;
  if (url.includes("transcriptions")) return new Response(JSON.stringify({ text: "こんにちは", ...(usage ? { usage } : {}) }));
  return new Response(JSON.stringify({ choices: [{ message: { content: "整えた" } }], ...(usage ? { usage } : {}) }));
};

// App Attest の根は、端末ごとに作ったものではなく 1 つに固定したいので、最初の端末の根を使う
const challenge0 = (await (await makeWorker({ jwsRootSha256: rootSha, attestRootPem: (await chain(null, [])).root.toString("pem") }).fetch(new Request("https://x/challenge"), env)).json()).challenge;
const dev = await device(challenge0);
const worker = makeWorker({ jwsRootSha256: rootSha, attestRootPem: dev.root.toString("pem") });
const call = (path, init = {}) => worker.fetch(new Request("https://x" + path, init), env);
const attest = (d, challenge) => call("/attest", { method: "POST", body: JSON.stringify({ keyId: d.keyId, attestation: d.attestation, challenge }) });

// 登録
assert.equal((await attest(dev, "1.abc.def")).status, 401, "偽の challenge");
assert.equal((await attest(dev, challenge0)).status, 200, "登録できる");
assert.equal((await attest(dev, challenge0)).status, 409, "同じ鍵は登録し直せない");
const ch = async () => (await (await call("/challenge")).json()).challenge;
{
  const c = await ch();
  const other = await device(c); // 別の根（自前の端末の根）で作られた登録は通らない
  assert.equal((await attest(other, c)).status, 401, "根が違う");
}
for (const [opt, why] of [[{ rp: new Uint8Array(32) }, "rpId"], [{ guid: te.encode("appattestdevelop") }, "開発用"], [{ counter: 3 }, "回数が 0 でない"]]) {
  const c = await ch();
  const d = await device(c, opt);
  const w2 = makeWorker({ jwsRootSha256: rootSha, attestRootPem: d.root.toString("pem") });
  const r = await w2.fetch(new Request("https://x/attest", { method: "POST", body: JSON.stringify({ keyId: d.keyId, attestation: d.attestation, challenge: c }) }), env);
  assert.equal(r.status, 401, why);
}
{
  const c = await ch();
  const d = await device(c);
  const w2 = makeWorker({ jwsRootSha256: rootSha, attestRootPem: d.root.toString("pem") });
  const post = (body) => w2.fetch(new Request("https://x/attest", { method: "POST", body: JSON.stringify(body) }), env);
  assert.equal((await post({ keyId: d.keyId, attestation: d.attestation, challenge: await ch() })).status, 401, "別の challenge の登録");
  assert.equal((await post({ keyId: b64(new Uint8Array(32)), attestation: d.attestation, challenge: c })).status, 401, "keyId が違う");
  assert.equal((await post({ keyId: "x", attestation: "壊れた", challenge: c })).status, 401, "壊れた登録は 500 にしない");
}

// 要求
const audio = (size = 10) => { const f = new FormData(); f.append("file", new File([new Uint8Array(size)], "a.m4a")); return f; };
async function send(path, { body, seconds, jwsText, d = dev, n } = {}) {
  const r0 = new Request("https://x" + path, body === undefined ? {} : { method: "POST", body });
  const bytes = new Uint8Array(await r0.clone().arrayBuffer());
  const j = jwsText ?? (await jws(tx()));
  const headers = { "x-koe-key": d.keyId, "x-koe-assertion": await assertion(d, path, bytes, n, j, seconds ? String(seconds) : ""), "x-koe-jws": j };
  if (r0.headers.get("content-type")) headers["content-type"] = r0.headers.get("content-type");
  if (seconds) headers["x-koe-seconds"] = String(seconds);
  return call(path, { method: r0.method, headers, body: body === undefined ? undefined : bytes });
}

let r = await send("/transcribe", { body: audio(), seconds: 60 });
assert.equal(r.status, 200);
assert.equal((await r.json()).text, "こんにちは");
// 同じ回数のアサーションの使い回し
r = await send("/transcribe", { body: audio(), seconds: 1, n: dev.n });
assert.equal(r.status, 401, "使い回し");
// 本文を差し替えると署名が合わない
{
  const f = audio();
  const req = new Request("https://x/transcribe", { method: "POST", body: f });
  const bytes = new Uint8Array(await req.arrayBuffer());
  const j = await jws(tx());
  const a = await assertion(dev, "/transcribe", bytes, undefined, j, "60");
  const tampered = bytes.slice(); tampered[tampered.length - 20] ^= 1;
  const h = { "content-type": req.headers.get("content-type"), "x-koe-key": dev.keyId, "x-koe-assertion": a, "x-koe-jws": j, "x-koe-seconds": "60" };
  r = await call("/transcribe", { method: "POST", headers: h, body: tampered });
  assert.equal(r.status, 401, "本文の差し替え");
  // 署名したときと違う秒数・JWS に差し替える（少なめの申告、返金済みの古い JWS の差し込み）
  const r2 = new Request("https://x/transcribe", { method: "POST", body: audio() });
  const ct = r2.headers.get("content-type");
  const body2 = new Uint8Array(await r2.arrayBuffer());
  const a2 = await assertion(dev, "/transcribe", body2, undefined, j, "60");
  r = await call("/transcribe", { method: "POST", headers: { ...h, "content-type": ct, "x-koe-assertion": a2, "x-koe-seconds": "1" }, body: body2 });
  assert.equal(r.status, 401, "秒数の差し替え");
  const a3 = await assertion(dev, "/transcribe", body2, undefined, j, "60");
  r = await call("/transcribe", { method: "POST", headers: { ...h, "content-type": ct, "x-koe-assertion": a3, "x-koe-jws": await jws(tx({ originalTransactionId: "2000000777" })) }, body: body2 });
  assert.equal(r.status, 401, "JWS の差し替え");
}
assert.equal((await call("/usage", { headers: { "x-koe-key": "unknown", "x-koe-assertion": "AA==" } })).status, 401, "登録していない鍵");

// サブスクの検証
const fakeStore = await chain("1.2.840.113635.100.6.2.1", [new x509.Extension("1.2.840.113635.100.6.11.1", false, new Uint8Array([5, 0]))]);
for (const [jwsText, why] of [
  [await jws(tx(), fakeStore), "Apple 以外の根"],
  [await jws(tx({ expiresDate: Date.now() - 3600000 })), "期限切れ"],
  [await jws(tx({ bundleId: "com.other" })), "別のアプリ"],
  [await jws(tx({ productId: "com.koestyle.other" })), "別の商品"],
  [await jws(tx({ productId: "com.koestyle.adfree.monthly" })), "広告なしのプラン"],
  [await jws(tx({ revocationDate: Date.now() })), "返金済み"],
  ["a.b.c", "壊れた JWS"],
  [(await jws(tx())).replace(/\.[^.]+\./, "." + b64url(te.encode(JSON.stringify(tx({ originalTransactionId: "999" })))) + "."), "中身の差し替え"],
]) {
  r = await send("/usage", { jwsText });
  assert.equal(r.status, 403, why);
  assert.equal((await r.json()).fallback, "subscription", why);
}
r = await send("/usage", { jwsText: await jws(tx({ environment: "Sandbox" })) });
assert.equal(r.status, 200);
env.ALLOW_SANDBOX = "0";
r = await send("/usage", { jwsText: await jws(tx({ originalTransactionId: "2000000999", environment: "Sandbox" })) });
assert.equal(r.status, 403, "ALLOW_SANDBOX=0 で Sandbox を弾く");
delete env.ALLOW_SANDBOX;

// 日の上限（100 秒）: 60 秒 → 60 秒（ここで超える）→ 次は端末内へ
r = await send("/transcribe", { body: audio(), seconds: 60 });
assert.equal((await r.json()).text, "こんにちは");
const before = upstream;
r = await send("/transcribe", { body: audio(), seconds: 60 });
assert.equal(r.status, 200);
let o = await r.json();
assert.equal(o.fallback, "day");
assert.match(o.message, /今日/);
assert.equal(upstream, before, "端末内へ回すときは OpenAI に送らない");
o = await (await send("/usage")).json();
assert.deepEqual([o.month, o.day, o.fallback], [120, 120, "day"]);
assert.ok(!("limit" in o), "上限は見せない");
// 大きさからの下限（16000 バイト = 1 秒）と、月の上限（1000 秒）
const d2 = await device(await ch()); // 別の人（別の取引）は別に数える
const tx2 = await jws(tx({ originalTransactionId: "2000000555" }));
{
  const c = await ch();
  const d = await device(c);
  Object.assign(d2, d);
  const w = makeWorker({ jwsRootSha256: rootSha, attestRootPem: d.root.toString("pem") });
  assert.equal((await w.fetch(new Request("https://x/attest", { method: "POST", body: JSON.stringify({ keyId: d.keyId, attestation: d.attestation, challenge: c }) }), env)).status, 200);
}
env.DAY_SECONDS = "100000";
r = await send("/transcribe", { body: audio(16000 * 1000), seconds: 1, jwsText: tx2, d: d2 });
assert.equal((await r.json()).text, "こんにちは");
o = await (await send("/usage", { jwsText: tx2, d: d2 })).json();
assert.deepEqual([o.month, o.fallback], [1000, "month"]);
assert.match(o.message, /今月/);
r = await send("/transcribe", { body: audio(), seconds: 1, jwsText: tx2, d: d2 });
assert.equal((await r.json()).fallback, "month");

// 整形（回数の上限 2 回）
for (let i = 0; i < 2; i++) {
  r = await send("/chat", { body: JSON.stringify({ instructions: "i", prompt: "p", max_tokens: 10 }) });
  assert.equal((await r.json()).text, "整えた");
}
r = await send("/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) });
o = await r.json();
assert.equal(o.fallback, "chat");
assert.match(o.message, /整形/);
env.CHAT_LIMIT = "99";
assert.equal((await send("/chat", { body: "{bad" })).status, 400);
assert.equal((await send("/chat", { body: JSON.stringify({ instructions: "i", prompt: "x".repeat(20001) }) })).status, 413);

assert.equal((await send("/chat", { body: JSON.stringify({ instructions: "i", prompt: "  " }) })).status, 400, "空の文");

// 守り: 新しい人を登録する道具
async function newUser(otx, environment = "Production") {
  const c = await ch();
  const d = await device(c);
  const w = makeWorker({ jwsRootSha256: rootSha, attestRootPem: d.root.toString("pem") });
  assert.equal((await w.fetch(new Request("https://x/attest", { method: "POST", body: JSON.stringify({ keyId: d.keyId, attestation: d.attestation, challenge: c }) }), env)).status, 200);
  return { d, jwsText: await jws(tx({ originalTransactionId: otx, environment })) };
}
const sendAs = (u, path, o = {}) => send(path, { ...o, d: u.d, jwsText: u.jwsText });

// 費用の上限: 秒数は少なく見える（小さいファイル・少ない申告）が、OpenAI の使用量では高くつく音声
{
  env.COST_LIMIT_USD = "0.01"; // 1 万（100 万分の 1 ドル）
  const u = await newUser("2000000601");
  nextUsage = { type: "tokens", input_tokens: 4000, input_token_details: { audio_tokens: 4000, text_tokens: 0 }, output_tokens: 10 };
  r = await sendAs(u, "/transcribe", { body: audio(), seconds: 1 });
  assert.equal((await r.json()).text, "こんにちは");
  o = await (await sendAs(u, "/usage")).json();
  assert.equal(o.fallback, "month", "音声のトークンで 0.012 ドル → 月の費用の上限");
  const before2 = upstream;
  assert.equal((await (await sendAs(u, "/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) })).json()).fallback, "chat", "費用の上限で整形も端末内へ");
  assert.equal(upstream, before2);
  delete env.COST_LIMIT_USD;
}
// 秒数で数えるモデルの使用量（申告より長ければ、そちらで数える）
{
  const u = await newUser("2000000602");
  nextUsage = { type: "duration", seconds: 500 };
  await sendAs(u, "/transcribe", { body: audio(), seconds: 1 });
  assert.equal((await (await sendAs(u, "/usage")).json()).month, 500);
}
// 日の整形の回数と費用
{
  env.DAY_CHAT_LIMIT = "1";
  const u = await newUser("2000000603");
  assert.equal((await (await sendAs(u, "/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) })).json()).text, "整えた");
  o = await (await sendAs(u, "/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) })).json();
  assert.equal(o.fallback, "chatDay");
  assert.match(o.message, /今日/);
  delete env.DAY_CHAT_LIMIT;
}
// Sandbox（TestFlight・審査の無料の購入）は小さい上限
{
  env.MONTH_SECONDS = "100000";
  env.DAY_SECONDS = "100000";
  env.SANDBOX_MONTH_SECONDS = "50";
  const sb = await newUser("2000000604", "Sandbox");
  const pr = await newUser("2000000605", "Production");
  await sendAs(sb, "/transcribe", { body: audio(), seconds: 60 });
  await sendAs(pr, "/transcribe", { body: audio(), seconds: 60 });
  assert.equal((await (await sendAs(sb, "/usage")).json()).fallback, "month", "Sandbox は 50 秒で月の上限");
  assert.equal((await (await sendAs(pr, "/usage")).json()).fallback, null, "本番の購入は普通の上限");
  env.MONTH_SECONDS = "1000";
  env.DAY_SECONDS = "100000";
  delete env.SANDBOX_MONTH_SECONDS;
}
// 連打（Cloudflare の Rate Limiting）: 接続元ごと・人ごと
{
  const u = await newUser("2000000606");
  env.USER_LIMITER = { limit: async () => ({ success: false }) };
  const before3 = upstream;
  r = await sendAs(u, "/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) });
  assert.equal(r.status, 429);
  assert.equal((await r.json()).fallback, "busy");
  assert.equal(upstream, before3, "連打は OpenAI に送らない");
  assert.equal((await sendAs(u, "/usage")).status, 200, "使用量の確認は連打の数に入れない");
  env.USER_LIMITER = { limit: async () => { throw new Error("down"); } };
  assert.equal((await sendAs(u, "/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) })).status, 200, "Rate Limiting が壊れていても止めない");
  delete env.USER_LIMITER;
  let seen = null;
  env.IP_LIMITER = { limit: async ({ key }) => { seen = key; return { success: false }; } };
  r = await call("/challenge", { headers: { "cf-connecting-ip": "203.0.113.9" } });
  assert.equal(r.status, 429);
  assert.equal(seen, "203.0.113.9");
  delete env.IP_LIMITER;
}
// 登録していない鍵の大きな要求は、本文を読む前に断る
{
  let read = false;
  const big = new ReadableStream({ pull(c) { read = true; c.enqueue(new Uint8Array(1024)); c.close(); } }, { highWaterMark: 0 });
  r = await call("/transcribe", { method: "POST", headers: { "x-koe-key": "unknown", "x-koe-assertion": "AA==" }, body: big, duplex: "half" });
  assert.equal(r.status, 401);
  assert.equal(read, false, "本文を読んでいない");
}

// 後継のモデルの呼び方（languages[]、考える時間なし、temperature なし）
{
  const u = await newUser("2000000607");
  env.MONTH_SECONDS = "100000";
  await sendAs(u, "/transcribe", { body: audio(), seconds: 1 });
  let f = sent.at(-1).body;
  assert.deepEqual([f.get("model"), f.get("languages[]"), f.get("language")], ["gpt-transcribe", "ja", null]);
  await sendAs(u, "/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) });
  const b = JSON.parse(sent.at(-1).body);
  assert.deepEqual([b.model, b.reasoning_effort, b.temperature], ["gpt-6-luna", "none", undefined]);
  env.TRANSCRIBE_MODEL = "gpt-4o-mini-transcribe";
  await sendAs(u, "/transcribe", { body: audio(), seconds: 1 });
  f = sent.at(-1).body;
  assert.deepEqual([f.get("languages[]"), f.get("language")], [null, "ja"], "前のモデルに戻せる");
  delete env.TRANSCRIBE_MODEL;
}
// 1 往復: 文字起こしに続けて整形もする
{
  const u = await newUser("2000000608");
  const spoken = "えーと、明日の会議は三時からです";
  const form = (o = {}) => { const f = audio(); for (const [k, x] of Object.entries(o)) f.append(k, x); return f; };
  const go = async (o) => (await sendAs(u, "/transcribe", { body: form(o), seconds: 5 })).json();
  const orig = globalThis.fetch;
  let heard = spoken;
  globalThis.fetch = async (url, init) => { const x = await orig(url, init); return url.includes("openai.com/v1/audio") ? new Response(JSON.stringify({ text: heard })) : x; };
  o = await go({ polish: "整えて" });
  assert.deepEqual([o.text, o.polished], [spoken, "整えた"]);
  for (const k of ["receive", "check", "transcribe", "polish", "save"]) assert.equal(typeof o.ms[k], "number", k);
  const row = JSON.parse([...kv].filter(([k]) => k.startsWith("m:")).at(-1)[1].v);
  assert.deepEqual([row.s, row.f, row.c], [5, 1, 1], "秒数と整形の回数を 1 回で記録");
  assert.equal((await go()).polished, null, "頼まれなければ整形しない（前の版のアプリ）");
  heard = "明日は三時です。";
  let n = upstream;
  assert.equal((await go({ polish: "整えて" })).polished, null, "直す所の無い短い文");
  assert.equal(upstream, n + 1);
  heard = spoken;
  chatDown = true;
  o = await go({ polish: "整えて" });
  assert.deepEqual([o.text, o.polished], [spoken, null], "整形が失敗しても文字起こしは返す");
  chatDown = false;
  env.DAY_CHAT_LIMIT = "1";
  assert.equal((await go({ polish: "整えて" })).polished, null, "整形の上限を超えたら文字起こしだけ");
  delete env.DAY_CHAT_LIMIT;
  assert.equal((await sendAs(u, "/transcribe", { body: form({ polish: "あ".repeat(4001) }), seconds: 1 })).status, 400);

  // Groq: 同意（groq=1）と鍵の両方があるときだけ
  const groqUsed = () => sent.at(-1).url.includes("groq.com");
  await go({ groq: "1" });
  assert.ok(!groqUsed(), "鍵が無ければ OpenAI");
  env.GROQ_API_KEY = "gk";
  nextGroq = () => new Response(JSON.stringify({ text: "はい。", duration: 2, segments: [{ text: "はい。", no_speech_prob: 0.01, avg_logprob: -0.2 }] }));
  await go();
  assert.ok(!groqUsed(), "同意が無ければ Groq に送らない");
  o = await go({ groq: "1" });
  assert.deepEqual([o.text, o.by, groqUsed()], ["はい。", "groq", true]);
  for (const bad of [null, () => { throw new Error("down"); }, () => new Response("{}")]) {
    nextGroq = bad;
    o = await go({ groq: "1" });
    assert.deepEqual([o.text, o.by], [spoken, "openai"], "Groq が失敗したら OpenAI");
  }
  delete env.GROQ_API_KEY;
  globalThis.fetch = orig;
}
// KV に書けない間は、外部の AI を呼び続けない。書けるようになったら元に戻る
{
  const u = await newUser("2000000609");
  const put = KV.put;
  const chatOnce = () => sendAs(u, "/chat", { body: JSON.stringify({ instructions: "i", prompt: "p" }) });
  KV.put = async () => { throw new Error("kv down"); };
  assert.equal((await chatOnce()).status, 200, "最初の 1 回は、料金のかかった結果を返す");
  const n = upstream;
  assert.equal((await chatOnce()).status, 503);
  assert.equal((await chatOnce()).status, 503);
  assert.equal(upstream, n, "書けない間は送らない");
  KV.put = put;
  assert.equal((await chatOnce()).status, 200);
}
// 記録を待たずに返すのは、続けて /chat が来ないときだけ
{
  const u = await newUser("2000000610");
  const waits = [];
  const realCall = worker.fetch;
  worker.fetch = (req, e) => realCall(req, e, { waitUntil: (p) => waits.push(p) });
  const f = (polish) => { const x = audio(); if (polish) x.append("polish", "整えて"); return x; };
  await sendAs(u, "/transcribe", { body: f(false), seconds: 1 });
  assert.equal(waits.length, 1, "回数だけ（使用量は待った）");
  await sendAs(u, "/transcribe", { body: f(true), seconds: 1 });
  assert.equal(waits.length, 3, "回数と使用量");
  await Promise.all(waits);
  worker.fetch = realCall;
  assert.equal((await (await sendAs(u, "/usage")).json()).month, 2, "後から記録される");
}
// Whisper が無音で作る文を除く。はっきり話した同じ言葉は残す
{
  const seg = (text, no_speech_prob, avg_logprob = -0.3) => ({ text, no_speech_prob, avg_logprob });
  const w = (...segments) => whisperText({ text: segments.map((g) => g.text).join(""), segments });
  assert.equal(w(seg("終わります。", 0.01), seg("ご視聴ありがとうございました", 0.5)), "終わります。");
  assert.equal(w(seg("ご視聴ありがとうございました", 0.01)), "ご視聴ありがとうございました");
  assert.equal(w(seg("はい、分かりました。", 0.7)), "", "見本の文のくり返し");
  assert.equal(w(seg("では、始めましょう。", 0.25, -0.1)), "では、始めましょう。", "本当に話した文は残す");
  assert.equal(w(seg("はい", 0.7)), "はい", "短い返事は残す");
  assert.equal(w(seg("あああ", 0.9, -1.5)), "");
  assert.equal(whisperText({ text: " はい " }), "はい");
}
// アプリの KoePolishCheck.needsPolish と同じ答えになる（例は scripts/koe-polish-check/main.swift から読む）
{
  const swift = readFileSync(new URL("../../scripts/koe-polish-check/main.swift", import.meta.url), "utf8");
  const cases = [...swift.matchAll(/^needs\((true|false), "(.+)"\)/gm)];
  assert.ok(cases.length >= 12, "例を読めた");
  for (const [, want, t] of cases) assert.equal(needsPolish(t), want === "true", t);
  assert.equal(needsPolish("今日は天気が良いです。".repeat(5)), true);
}

// 個人を特定しない: KV のキーと値に取引の ID が出ない
for (const [k, x] of kv) assert.ok(!k.includes("2000000") && !String(x.v).includes("2000000"), k);

// 分布
assert.equal((await call("/stats", { headers: { authorization: "Bearer bad" } })).status, 401);
o = await (await call("/stats", { headers: { authorization: "Bearer admin" } })).json();
assert.equal(o.users, 12);
assert.equal(o.buckets["0-1h"], 12);
assert.ok(o.usd > 0, "費用の合計");
assert.equal((await call("/nope")).status, 404);
console.log("koe-store ok");
