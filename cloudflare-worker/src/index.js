import { parseIcsEvents } from "./ics.js";
import { fetchWeather } from "./weather.js";
import {
  buildTickTickAuthorizeUrl,
  completeTickTickTask,
  exchangeTickTickCode,
  fetchTickTickSnapshot,
  upsertTickTickHabitCheckin,
} from "./ticktick.js";

const CACHE_KEY = "dashboard_snapshot_v1";

function getStartOfMonthMs(nowMs, timeZone) {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date(nowMs));
  const map = {};
  for (const p of parts) {
    if (p.type !== "literal") map[p.type] = Number(p.value);
  }
  const utcGuess = Date.UTC(map.year, map.month - 1, 1, 0, 0, 0);
  const check = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
  }).formatToParts(new Date(utcGuess));
  const cMap = {};
  for (const p of check) {
    if (p.type !== "literal") cMap[p.type] = Number(p.value);
  }
  const hr = cMap.hour === 24 ? 0 : cMap.hour;
  const observed = Date.UTC(cMap.year, cMap.month - 1, cMap.day, hr, cMap.minute, cMap.second);
  return utcGuess - (observed - utcGuess);
}

function formatSyncLabel(ms, timeZone) {
  return new Intl.DateTimeFormat("en-GB", {
    timeZone,
    day: "2-digit",
    month: "short",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).format(new Date(ms));
}

async function fetchFeed(url, label, timeZone, windowStartMs, windowEndMs) {
  if (!url) return { events: [], error: null };
  try {
    const res = await fetch(url, {
      headers: { "User-Agent": "kindle-desk-worker" },
      signal: AbortSignal.timeout(8000),
    });
    if (!res.ok) return { events: [], error: `${label}: HTTP ${res.status}` };
    const text = await res.text();
    const events = parseIcsEvents(text, { label, timeZone, windowStartMs, windowEndMs });
    return { events, error: null };
  } catch (err) {
    return { events: [], error: `${label}: ${err.message}` };
  }
}

export async function buildDashboardSnapshot(env, options = {}) {
  const timeZone = env.TIMEZONE || "Europe/Berlin";
  const taskScope = options.taskScope === "all" ? "all" : "today";
  const lookaheadDays = Math.max(1, Number(env.LOOKAHEAD_DAYS || 35));
  const nowMs = Date.now();
  const monthStartMs = getStartOfMonthMs(nowMs, timeZone);
  const weekBackMs = nowMs - 7 * 86400000;
  const windowStartMs = Math.min(monthStartMs, weekBackMs);
  const windowEndMs = nowMs + lookaheadDays * 86400000;

  const [personalRes, familyRes, workRes, weatherRes, ticktickRes, prevRaw] = await Promise.all([
    fetchFeed(env.PERSONAL_ICS_URL, "PERS", timeZone, windowStartMs, windowEndMs),
    fetchFeed(env.FAMILY_ICS_URL, "FAM", timeZone, windowStartMs, windowEndMs),
    fetchFeed(env.WORK_ICS_URL, "WORK", timeZone, windowStartMs, windowEndMs),
    fetchWeather({
      latitude: env.LATITUDE || "52.5200",
      longitude: env.LONGITUDE || "13.4050",
      timeZone,
      cityName: env.CITY_NAME || "Berlin",
    }).catch((err) => ({ error: err.message })),
    fetchTickTickSnapshot(env, timeZone, taskScope),
    env.DASHBOARD_KV ? env.DASHBOARD_KV.get(CACHE_KEY) : Promise.resolve(null),
  ]);

  let fallbackWeather = null;
  let fallbackTasks = [];
  let fallbackHabits = [];
  if (prevRaw) {
    try {
      const prev = JSON.parse(prevRaw);
      if (weatherRes?.error && prev?.weather && typeof prev.weather.tempC === "number") {
        fallbackWeather = prev.weather;
      }
      if (ticktickRes.tasks === null && Array.isArray(prev?.tasks)) {
        fallbackTasks = prev.tasks;
      }
      if (ticktickRes.habits === null && Array.isArray(prev?.habits)) {
        fallbackHabits = prev.habits;
      }
    } catch {
      // ignore malformed previous cache
    }
  }

  const events = [...personalRes.events, ...familyRes.events, ...workRes.events].sort((a, b) => {
    if (a.date !== b.date) return a.date.localeCompare(b.date);
    if (a.allDay !== b.allDay) return a.allDay ? -1 : 1;
    return a.startMs - b.startMs;
  });

  const errors = [
    personalRes.error,
    familyRes.error,
    workRes.error,
    weatherRes?.error,
    ticktickRes?.error,
  ].filter(Boolean);

  const payload = {
    ok: true,
    timeZone,
    syncedAtMs: nowMs,
    syncedAtLabel: formatSyncLabel(nowMs, timeZone),
    weather: weatherRes?.error ? fallbackWeather : weatherRes,
    events,
    ticktickConnected: Boolean(ticktickRes?.connected),
    taskScope: ticktickRes?.taskScope || taskScope,
    tasks: ticktickRes.tasks === null ? fallbackTasks : ticktickRes.tasks,
    habits: ticktickRes.habits === null ? fallbackHabits : ticktickRes.habits,
    errors,
  };

  if (env.DASHBOARD_KV) {
    await env.DASHBOARD_KV.put(CACHE_KEY, JSON.stringify(payload));
  }

  return payload;
}

function isAuthorized(request, env) {
  if (!env.API_TOKEN) return true;
  const url = new URL(request.url);
  const queryToken = url.searchParams.get("token");
  const authHeader = request.headers.get("Authorization") || "";
  const bearer = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
  return queryToken === env.API_TOKEN || bearer === env.API_TOKEN;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/health") {
      return Response.json({ ok: true, service: "kindle-desk-worker" });
    }

    if (url.pathname === "/ticktick/callback") {
      const code = url.searchParams.get("code");
      const state = url.searchParams.get("state") || "";
      const expectedState = env.API_TOKEN ? env.API_TOKEN.slice(0, 16) : "kindledesk";
      if (!code || state !== expectedState) {
        return new Response("Invalid OAuth callback state or missing code.", { status: 400 });
      }
      try {
        await exchangeTickTickCode(env, code, url.origin);
        await buildDashboardSnapshot(env);
        return new Response(
          "<html><body style='font-family:sans-serif;padding:40px'><h2>TickTick connected to Kindle Desk!</h2><p>You can close this tab and tap Refresh on your Kindle.</p></body></html>",
          { headers: { "Content-Type": "text/html; charset=utf-8" } }
        );
      } catch (err) {
        return new Response(`TickTick OAuth error: ${err.message}`, { status: 500 });
      }
    }

    if (!isAuthorized(request, env)) {
      return Response.json({ ok: false, error: "Unauthorized" }, { status: 401 });
    }

    if (url.pathname === "/ticktick/auth") {
      try {
        const authUrl = buildTickTickAuthorizeUrl(env, url.origin);
        return Response.redirect(authUrl, 302);
      } catch (err) {
        return Response.json({ ok: false, error: err.message }, { status: 400 });
      }
    }

    if (url.pathname === "/ticktick/tasks") {
      const timeZone = env.TIMEZONE || "Europe/Berlin";
      const scope = url.searchParams.get("scope") === "today" ? "today" : "all";
      const ticktickRes = await fetchTickTickSnapshot(env, timeZone, scope);
      if (ticktickRes.error) {
        return Response.json({ ok: false, error: ticktickRes.error }, { status: 502 });
      }
      return Response.json({
        ok: true,
        ticktickConnected: Boolean(ticktickRes.connected),
        taskScope: scope,
        tasks: ticktickRes.tasks || [],
      });
    }

    if (url.pathname === "/ticktick/complete" && request.method === "POST") {
      try {
        const body = await request.json();
        const projectId = body?.projectId;
        const taskId = body?.taskId;
        if (!projectId || !taskId) {
          return Response.json({ ok: false, error: "projectId and taskId are required" }, { status: 400 });
        }
        await completeTickTickTask(env, projectId, taskId);
        let remainingTasks = null;
        if (env.DASHBOARD_KV) {
          const cached = await env.DASHBOARD_KV.get(CACHE_KEY);
          if (cached) {
            try {
              const snap = JSON.parse(cached);
              if (Array.isArray(snap.tasks)) {
                snap.tasks = snap.tasks.filter((t) => !(t.id === String(taskId) && t.projectId === String(projectId)));
                remainingTasks = snap.tasks;
                await env.DASHBOARD_KV.put(CACHE_KEY, JSON.stringify(snap));
              }
            } catch {
              // ignore cache update error
            }
          }
        }
        return Response.json({ ok: true, completedTaskId: taskId, tasks: remainingTasks });
      } catch (err) {
        return Response.json({ ok: false, error: err.message }, { status: 502 });
      }
    }

    if (url.pathname === "/ticktick/habit/checkin" && request.method === "POST") {
      try {
        const body = await request.json();
        const habitId = body?.habitId;
        if (!habitId) {
          return Response.json({ ok: false, error: "habitId is required" }, { status: 400 });
        }
        const timeZone = env.TIMEZONE || "Europe/Berlin";
        const nextStatus = typeof body.status === "number" ? body.status : 2;
        const goal = typeof body.goal === "number" && body.goal > 0 ? body.goal : 1;
        const value = typeof body.value === "number" ? body.value : (nextStatus === 2 ? goal : 0);
        const ciRes = await upsertTickTickHabitCheckin(env, habitId, {
          stamp: body.stamp,
          value,
          goal,
          status: nextStatus,
          checkinId: body.checkinId,
          timeZone,
        });

        let updatedHabits = null;
        if (env.DASHBOARD_KV) {
          const cached = await env.DASHBOARD_KV.get(CACHE_KEY);
          if (cached) {
            try {
              const snap = JSON.parse(cached);
              if (Array.isArray(snap.habits)) {
                const returnedCi = Array.isArray(ciRes?.checkins) ? ciRes.checkins[0] : null;
                snap.habits = snap.habits.map((h) => {
                  if (h.id !== String(habitId)) return h;
                  const done = nextStatus === 2 || (h.type === "Real" && value >= h.goal);
                  const weekDays = Array.isArray(h.weekDays) ? [...h.weekDays] : new Array(7).fill(false);
                  const idx = typeof h.todayWeekdayIdx === "number" ? h.todayWeekdayIdx : 0;
                  if (idx >= 0 && idx < 7) weekDays[idx] = done;
                  return {
                    ...h,
                    todayValue: value,
                    todayStatus: nextStatus,
                    completedToday: done,
                    checkinId: returnedCi?.id ? String(returnedCi.id) : (h.checkinId || ""),
                    weekDays,
                    totalCheckIns: done && !h.completedToday
                      ? (h.totalCheckIns || 0) + 1
                      : (!done && h.completedToday ? Math.max(0, (h.totalCheckIns || 0) - 1) : (h.totalCheckIns || 0)),
                  };
                });
                updatedHabits = snap.habits;
                await env.DASHBOARD_KV.put(CACHE_KEY, JSON.stringify(snap));
              }
            } catch {
              // ignore cache update error
            }
          }
        }
        return Response.json({ ok: true, habitId: String(habitId), result: ciRes, habits: updatedHabits });
      } catch (err) {
        return Response.json({ ok: false, error: err.message }, { status: 502 });
      }
    }

    const forceRefresh = url.pathname === "/refresh" || url.searchParams.get("refresh") === "1";
    const taskScope = url.searchParams.get("taskScope") === "all" ? "all" : "today";

    if (url.pathname === "/dashboard.json" || url.pathname === "/refresh" || url.pathname === "/") {
      if (!forceRefresh && taskScope === "today" && env.DASHBOARD_KV) {
        const cached = await env.DASHBOARD_KV.get(CACHE_KEY);
        if (cached) {
          return new Response(cached, {
            headers: {
              "Content-Type": "application/json; charset=utf-8",
              "X-Cache": "HIT",
            },
          });
        }
      }

      const snapshot = await buildDashboardSnapshot(env, { taskScope });
      return Response.json(snapshot, { headers: { "X-Cache": "MISS" } });
    }

    return Response.json({ ok: false, error: "Not found" }, { status: 404 });
  },

  async scheduled(_event, env, ctx) {
    ctx.waitUntil(buildDashboardSnapshot(env));
  },
};
