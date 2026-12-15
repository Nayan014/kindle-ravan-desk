import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

function makeMockKv() {
  const store = new Map();
  return {
    async get(k) { return store.get(k) ?? null; },
    async put(k, v) { store.set(k, v); },
  };
}

test("worker enforces API_TOKEN and caches/refreshes dashboard.json", async () => {
  const kv = makeMockKv();
  const env = {
    TIMEZONE: "Europe/Berlin",
    CITY_NAME: "Berlin",
    LATITUDE: "52.52",
    LONGITUDE: "13.405",
    API_TOKEN: "secret-token",
    DASHBOARD_KV: kv,
  };

  const healthRes = await worker.fetch(new Request("https://example.com/health"), env);
  assert.equal(healthRes.status, 200);

  const unauthRes = await worker.fetch(new Request("https://example.com/dashboard.json"), env);
  assert.equal(unauthRes.status, 401);

  await kv.put(
    "dashboard_snapshot_v1",
    JSON.stringify({ ok: true, events: [{ title: "Cached Event" }], syncedAtLabel: "06 Dec 12:30" })
  );

  const hitRes = await worker.fetch(
    new Request("https://example.com/dashboard.json?token=secret-token"),
    env
  );
  assert.equal(hitRes.status, 200);
  assert.equal(hitRes.headers.get("X-Cache"), "HIT");
  const hitBody = await hitRes.json();
  assert.equal(hitBody.events[0].title, "Cached Event");
});
