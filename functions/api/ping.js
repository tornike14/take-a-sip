// POST /api/ping from the Take a Sip app, at most once a day per install.
// Records an anonymous row (random id, versions, country) and answers with the latest version,
// so the app can say when an update is out. Never stores the IP address.
const UUID = /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/i;
const short = (v) => (typeof v === "string" ? v.slice(0, 32) : null);

export async function onRequestPost({ request, env }) {
  let latest = { latest: "0", url: "https://takeasip.pages.dev/" };
  try {
    const res = await env.ASSETS.fetch(new URL("/version.json", request.url));
    if (res.ok) latest = await res.json();
  } catch {}

  let body = {};
  try { body = await request.json(); } catch {}
  if (UUID.test(body.id || "") && env.DB) {
    const day = new Date().toISOString().slice(0, 10);
    const country = short(request.cf && request.cf.country);
    try {
      await env.DB.prepare(
        "INSERT OR IGNORE INTO pings (id, day, version, os, arch, country) VALUES (?, ?, ?, ?, ?, ?)"
      ).bind(body.id.toUpperCase(), day, short(body.v), short(body.os), short(body.arch), country).run();
    } catch {}
  }
  return Response.json(latest, { headers: { "Cache-Control": "no-store" } });
}

export function onRequest() {
  return new Response("Method not allowed", { status: 405, headers: { Allow: "POST" } });
}
