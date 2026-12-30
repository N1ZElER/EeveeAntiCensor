import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import worker, { clean, record, report } from "../analytics/worker.mjs";

// D1-compatible interface backed by local SQLite. No external traffic.
function database() {
  const sql = new DatabaseSync(":memory:");
  sql.exec(readFileSync(new URL("../analytics/schema.sql", import.meta.url), "utf8"));
  const compiled = new Map();
  return {
    prepare(text) {
      if (!compiled.has(text)) compiled.set(text, sql.prepare(text));
      const stmt = compiled.get(text);
      const query = { stmt, args: [], bind(...args) { this.args = args; return this; } };
      return query;
    },
    async batch(statements) {
      sql.exec("BEGIN");
      try {
        const results = statements.map(({stmt,args}) => ({results:stmt.all(...args)}));
        sql.exec("COMMIT");
        return results;
      } catch (e) {
        sql.exec("ROLLBACK");
        throw e;
      }
    },
    sql
  };
}

const version = "1.0.0-beta.17";
const base = "https://eac-stats.demo.workers.dev";
const input = "https://raw.githubusercontent.com/Roylax1337/EeveeAntiCensor/refs/heads/main/catalog/sources.json";
const raw = readFileSync(new URL("../catalog/sources.json", import.meta.url), "utf8");
const check = (gap = 0, headers = {}) => new Request(base + "/v1/sources.json", {
  method:"POST", headers:{"X-EAC-Gap":String(gap), "X-EAC-Version":version, ...headers}
});

test("rolling 1/7/30 and cumulative totals equal a synthetic set after every day and cleanup", async () => {
  const db = database();
  let seed = 41;
  const rand = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  const previous = new Map();
  for (let day = 20000; day < 20365; ++day) {
    await clean(db, day);
    const visits = day > 20332 ? 0 : Math.floor(200 * rand());
    for (let i=0; i<visits; ++i) {
      const installation = Math.floor(rand()*1000);
      const before = previous.get(installation);
      if (before === day) continue;
      await record(db, day, before === undefined ? 0 : Math.min(30, day - before), version);
      previous.set(installation, day);
    }
    const s = await report(db, day);
    const n = span => [...previous.values()].filter(last => last > day - span).length;
    assert.deepEqual([s.total,s.today,s.week,s.month],[previous.size,n(1),n(7),n(30)]);
    assert.equal(s.trend.length,30);
    assert.equal(s.trend.at(-1).active,s.today);
    assert.equal(s.versions.reduce((sum,v) => sum + v.n, 0), s.today);
  }
  assert.equal(db.sql.prepare("SELECT COUNT(*) AS n FROM intervals").get().n,0);
  assert.equal(db.sql.prepare("SELECT COUNT(*) AS n FROM releases").get().n,0);
});

test("report access fails closed and never sends admin credentials to GitHub", async t => {
  t.mock.method(globalThis, "fetch", () => { throw new Error("admin should never fetch"); });
  const env = { DB:database(), ADMIN_PASSWORD:"local-test-only-not-a-real-password" };
  const path = base + "/admin";
  const request = password => new Request(path,{headers:{Authorization:"Basic "+btoa("admin:"+password)}});
  assert.equal((await worker.fetch(new Request(path),env)).status,401);
  assert.equal((await worker.fetch(request("bad"),env)).status,401);
  assert.equal((await worker.fetch(request(env.ADMIN_PASSWORD),{DB:env.DB})).status,401);
  const admin = await worker.fetch(request(env.ADMIN_PASSWORD),env);
  assert.equal(admin.status,200);
  assert.match(admin.headers.get("Cache-Control"), /no-store/);
  assert.match(await admin.text(),/Активные установки/);
  assert.equal(fetch.mock.callCount(),0);
});

test("only aggregate counters, with a clean public hint and no forwarded identifiers", async t => {
  const DB = database();
  t.mock.method(globalThis, "fetch", async (url, options) => {
    assert.equal(url,input);
    assert.equal(options.redirect,"manual");
    assert.deepEqual(Object.keys(options.headers).sort(),["Accept","User-Agent"]);
    return new Response(raw);
  });
  const result = await worker.fetch(check(0,{"CF-Connecting-IP":"192.0.2.1"}),{DB});
  assert.equal(result.status,200);
  assert.equal(result.headers.get("X-EAC-Counted"),"1");
  assert.equal(await result.text(),raw);
  const current = Math.floor(Date.now()/86400000);
  assert.equal((await report(DB,current)).total,1);
  assert.deepEqual(Object.keys(DB.sql.prepare("SELECT * FROM intervals").get()),["day","gap","n"]);
  const noDB = await worker.fetch(check(),{});
  assert.equal(noDB.status,200);
  assert.equal(noDB.headers.get("X-EAC-Counted"),null);
  assert.equal(await noDB.text(),raw);
});

test("invalid inputs, browser submissions and non-config responses never count", async t => {
  const DB = database();
  t.mock.method(globalThis,"fetch",async () => new Response("<html>outage</html>"));
  for (const bad of [check(-1),check(31),check("01"),check(""),check(1,{Cookie:"a=b"}),
       check(1,{Origin:"https://other.invalid"}), check(1,{"X-EAC-Version":"a unique string"}),
       check(1,{Authorization:"secret"})]) assert.equal((await worker.fetch(bad,{DB})).status,400);
  assert.equal(fetch.mock.callCount(),0);
  assert.equal((await worker.fetch(check(),{DB})).status,502);
  assert.equal((await report(DB,0)).total,0);
});
