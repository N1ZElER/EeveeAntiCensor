import { timingSafeEqual } from "node:crypto";
import { dashboard } from "./dashboard.mjs";

const source = "https://raw.githubusercontent.com/Roylax1337/EeveeAntiCensor/refs/heads/main/catalog/sources.json";
const utcDay = () => Math.floor(Date.now() / 86400000);
const versionPattern = /^\d{1,3}\.\d{1,3}\.\d{1,3}(?:-(?:alpha|beta|rc)\.\d{1,4})?$/;

export async function record(db, day, gap, version) {
  // D1 executes a batch as a transaction. No event table or user keys.
  await db.batch([
    db.prepare(`INSERT INTO daily(day,active,first_seen) VALUES (?,1,?)
      ON CONFLICT(day) DO UPDATE SET active=active+1,first_seen=first_seen+excluded.first_seen`)
      .bind(day, gap === 0 ? 1 : 0),
    db.prepare(`INSERT INTO intervals(day,gap,n) VALUES (?,?,1)
      ON CONFLICT(day,gap) DO UPDATE SET n=n+1`).bind(day, gap),
    db.prepare(`INSERT INTO releases(day,version,n) VALUES (?,?,1)
      ON CONFLICT(day,version) DO UPDATE SET n=n+1`).bind(day, version)
  ]);
}

export async function clean(db, day) {
  await db.batch([
    db.prepare("DELETE FROM intervals WHERE day < ?").bind(day - 29),
    db.prepare("DELETE FROM releases WHERE day < ?").bind(day - 29)
  ]);
}

export async function report(db, day) {
  // Only the first appearance inside a rolling window contributes. For
  // a day d in [start, today], the previous day must be before start.
  const [total, windows, trend, versions] = await db.batch([
    db.prepare("SELECT COALESCE(SUM(first_seen),0) AS total FROM daily"),
    db.prepare(`SELECT
      COALESCE(SUM(n) FILTER (WHERE day=?1),0) AS today,
      COALESCE(SUM(n) FILTER (WHERE day>=?1-6 AND (gap=0 OR gap>day-(?1-6))),0) AS week,
      COALESCE(SUM(n) FILTER (WHERE gap=0 OR gap>day-(?1-29)),0) AS month
      FROM intervals WHERE day BETWEEN ?1-29 AND ?1`).bind(day),
    db.prepare("SELECT day, active, first_seen FROM daily WHERE day BETWEEN ? AND ? ORDER BY day")
      .bind(day - 29, day),
    db.prepare("SELECT version,n FROM releases WHERE day=? ORDER BY n DESC, version LIMIT 15").bind(day)
  ]);
  const dates = new Map(trend.results.map(row => [row.day, row]));
  return {
    ...total.results[0], ...windows.results[0],
    trend: Array.from({length: 30}, (_, i) => {
      const d = day - 29 + i;
      return dates.get(d) ?? {day:d, active:0, first_seen:0};
    }),
    versions: versions.results
  };
}

function reply(status, body = null, headers = {}) {
  return new Response(body, {
    status,
    headers: {
      "Cache-Control":"private, no-store",
      "Referrer-Policy":"no-referrer",
      "Content-Security-Policy":"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
      "X-Content-Type-Options":"nosniff",
      ...headers
    }
  });
}

function authenticated(request, secret) {
  if (typeof secret !== "string" || !/^[!-~]{24,128}$/.test(secret)) return false;
  const encoder = new TextEncoder();
  const expected = encoder.encode("Basic " + btoa("admin:" + secret));
  const supplied = encoder.encode(request.headers.get("Authorization") ?? "");
  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

async function hint() {
  // Fetch only the public configuration. Never proxy incoming client headers,
  // URLs, bodies or credentials. iOS still validates changes directly with GitHub.
  const upstream = await fetch(source, {
    headers: {"User-Agent":"EAC-Catalog", "Accept":"application/json"},
    redirect:"manual", signal:AbortSignal.timeout(2000)
  });
  if (upstream.status !== 200) throw new Error("No configuration");
  const body = await upstream.arrayBuffer();
  if (body.byteLength > 16384 || JSON.parse(new TextDecoder().decode(body))?.schema !== 1)
    throw new Error("Invalid configuration");
  return body;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.protocol !== "https:" || url.search) return reply(400);
    if (url.pathname === "/admin" && request.method === "GET") {
      if (!authenticated(request, env.ADMIN_PASSWORD))
        return reply(401, null, {"WWW-Authenticate":'Basic realm="EAC"'});
      try {
        return reply(200, dashboard(await report(env.DB, utcDay())), {"Content-Type":"text/html; charset=utf-8"});
      } catch {
        return reply(503);
      }
    }
    if (url.pathname !== "/v1/sources.json" || request.method !== "POST") return reply(404);
    const gap = request.headers.get("X-EAC-Gap") ?? "";
    const version = request.headers.get("X-EAC-Version") ?? "";
    if (!/^(?:[0-9]|[12][0-9]|30)$/.test(gap) || !versionPattern.test(version) ||
        request.headers.has("Origin") || request.headers.has("Authorization") ||
        request.headers.has("Cookie") || Number(request.headers.get("Content-Length")) !== 0 ||
        request.headers.has("Transfer-Encoding")) return reply(400);
    let data;
    try {
      data = await hint();
    } catch {
      return reply(502);
    }
    const headers = {"Content-Type":"application/json"};
    try {
      await record(env.DB, utcDay(), Number(gap), version);
      headers["X-EAC-Counted"] = "1";
    } catch {
      // The catalog must still work when the database is unavailable.
    }
    return reply(200, data, headers);
  },

  async scheduled(_event, env) {
    await clean(env.DB, utcDay());
  }
};
