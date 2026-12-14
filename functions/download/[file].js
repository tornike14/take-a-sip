// GET /download/<file> on the website. Serves the file as before and, for the DMG,
// adds one row (day, country) to the downloads table. Never stores the IP address.
// Skips HEAD requests, resumed downloads (a Range that doesn't start at 0) and obvious bots,
// so the number is close to "people who started a download".
const BOT = /bot|crawl|spider|slurp|preview|fetch|monitor|curl|wget|python|headless/i;

export async function onRequest(context) {
  const { request, env, params } = context;
  const res = await env.ASSETS.fetch(request);

  const range = request.headers.get("Range");
  const counts =
    params.file === "TakeASip.dmg" &&
    request.method === "GET" &&
    res.ok &&
    (!range || /^bytes=0-/.test(range)) &&
    !BOT.test(request.headers.get("User-Agent") || "") &&
    env.DB;

  if (counts) {
    const day = new Date().toISOString().slice(0, 10);
    const cf = request.cf && request.cf.country;
    const country = typeof cf === "string" ? cf.slice(0, 8) : null;
    context.waitUntil(
      env.DB.prepare("INSERT INTO downloads (day, country) VALUES (?, ?)").bind(day, country).run().catch(() => {})
    );
  }

  // _headers rules don't apply to Function responses, so set the cache header here.
  const out = new Response(res.body, res);
  if (res.ok) out.headers.set("Cache-Control", "public, max-age=3600");
  return out;
}
