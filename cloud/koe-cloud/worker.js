// koe-cloud: KoeStyle（個人版）のクラウド文字起こし・整形の中継（Cloudflare Workers）。
// OpenAI の鍵はここ（Secret の OPENAI_API_KEY）にだけ置き、アプリは合言葉（Secret の APP_TOKEN）で呼ぶ。
// 録音も文章も保存しない（OpenAI に渡して、返事をそのまま返すだけ）。月の使用量だけ KV に数える。
//
//   POST /transcribe  multipart の file（m4a）、ヘッダー X-Koe-Seconds（録音の秒数）→ {"text": "..."}
//   POST /chat        {"instructions", "prompt", "max_tokens"} → {"text": "..."}
//   GET  /usage       → {"used": 今月の秒数, "limit": 上限の秒数, "chats": 今月の回数, "chatLimit": 上限の回数}

export default {
  async fetch(req, env) {
    if (!env.APP_TOKEN || !env.OPENAI_API_KEY) return json({ error: "not configured" }, 500);
    if (!sameText(req.headers.get("authorization") || "", `Bearer ${env.APP_TOKEN}`)) return json({ error: "unauthorized" }, 401);

    const path = new URL(req.url).pathname;
    const month = new Date().toISOString().slice(0, 7); // UTC の年月
    const secKey = `seconds:${month}`;
    const chatKey = `chats:${month}`;
    const used = Number((await env.KOE_USAGE.get(secKey)) || 0);
    const chats = Number((await env.KOE_USAGE.get(chatKey)) || 0);
    const limit = Number(env.LIMIT_SECONDS || 108000);
    const chatLimit = Number(env.CHAT_LIMIT || 5000);
    const fileKey = `files:${month}`;
    const files = Number((await env.KOE_USAGE.get(fileKey)) || 0);
    const fileLimit = Number(env.FILE_LIMIT || 5000);
    const keep = { expirationTtl: 60 * 60 * 24 * 70 }; // 先月分まで残れば足りる

    if (path === "/usage" && req.method === "GET") return json({ used, limit, chats, chatLimit, files, fileLimit });

    if (path === "/transcribe" && req.method === "POST") {
      if (files >= fileLimit) return json({ error: "monthly limit" }, 429);
      let file;
      try { file = (await req.formData()).get("file"); } catch { return json({ error: "bad request" }, 400); }
      if (!(file instanceof File)) return json({ error: "no file" }, 400);
      if (file.size > 25 * 1024 * 1024) return json({ error: "too large" }, 413); // OpenAI が受ける大きさまで
      // 秒数はアプリの申告。ただし少なめの申告で上限をすり抜けないよう、大きさからの下限（128kbps と見なす）を使う
      const declared = Math.ceil(Number(req.headers.get("x-koe-seconds")) || 0);
      const seconds = Math.max(1, declared, Math.ceil(file.size / 16000));
      if (used + seconds > limit) return json({ error: "monthly limit" }, 429);
      const form = new FormData();
      form.append("file", file, "audio.m4a");
      const model = env.TRANSCRIBE_MODEL || "gpt-transcribe";
      form.append("model", model);
      form.append(model.startsWith("gpt-4o") || model.startsWith("whisper") ? "language" : "languages[]", "ja"); // 新しいモデルは複数形で受ける
      form.append("response_format", "json");
      const r = await fetch("https://api.openai.com/v1/audio/transcriptions", {
        method: "POST",
        headers: { authorization: `Bearer ${env.OPENAI_API_KEY}` },
        body: form,
      });
      if (!r.ok) return json({ error: "upstream", status: r.status }, 502);
      const { text } = await r.json();
      await env.KOE_USAGE.put(secKey, String(used + seconds), keep);
      await env.KOE_USAGE.put(fileKey, String(files + 1), keep);
      return json({ text: text || "" });
    }

    if (path === "/chat" && req.method === "POST") {
      if (chats >= chatLimit) return json({ error: "monthly limit" }, 429);
      let body;
      try { body = await req.json(); } catch { return json({ error: "bad request" }, 400); }
      const { instructions, prompt, max_tokens } = body || {};
      if (typeof instructions !== "string" || typeof prompt !== "string") return json({ error: "bad request" }, 400);
      if (instructions.length + prompt.length > 20000) return json({ error: "too large" }, 413); // アプリは 8,000 字ずつ送る
      const model = env.CHAT_MODEL || "gpt-6-luna";
      const r = await fetch("https://api.openai.com/v1/chat/completions", {
        method: "POST",
        headers: { authorization: `Bearer ${env.OPENAI_API_KEY}`, "content-type": "application/json" },
        body: JSON.stringify({
          model,
          messages: [
            { role: "system", content: instructions },
            { role: "user", content: prompt },
          ],
          max_completion_tokens: Math.min(Number(max_tokens) || 1000, 4000),
          // gpt-4 系は temperature を低く。gpt-6 系は考える時間を無くす（整形には要らず、遅くなる）
          ...(model.startsWith("gpt-4") ? { temperature: 0.2 } : { reasoning_effort: "none" }),
        }),
      });
      if (!r.ok) return json({ error: "upstream", status: r.status }, 502);
      const data = await r.json();
      await env.KOE_USAGE.put(chatKey, String(chats + 1), keep);
      return json({ text: data.choices?.[0]?.message?.content || "" });
    }

    return json({ error: "not found" }, 404);
  },
};

function json(o, status = 200) {
  return new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json; charset=utf-8" } });
}

// 合言葉の比べ方で時間差が出ないように（長さの違いだけは分かる）
function sameText(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
