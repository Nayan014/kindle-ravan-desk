const TICKTICK_AUTH_URL = "https://ticktick.com/oauth/authorize";
const TICKTICK_TOKEN_URL = "https://ticktick.com/oauth/token";
const TICKTICK_API_BASE = "https://api.ticktick.com/open/v1";

export const TICKTICK_KV_KEY = "ticktick_auth_v1";

/**
 * Map TickTick integer priority to Eisenhower Matrix quadrant (1-4).
 * 5 (High) -> Q1 Do First, 3 (Medium) -> Q2 Schedule, 1 (Low) -> Q3 Delegate, 0 (None) -> Q4 Later.
 */
export function priorityToQuadrant(priority) {
  if (priority === 5) return 1;
  if (priority === 3) return 2;
  if (priority === 1) return 3;
  return 4;
}

function formatDueDate(dueDateStr, timeZone) {
  if (!dueDateStr || typeof dueDateStr !== "string") {
    return { dueDate: "", dueLabel: "" };
  }
  // TickTick uses formats like "2026-12-15T12:00:00+0000" or "2026-12-15T00:00:00.000+0000"
  const normalized = dueDateStr.replace(/([+-]\d{2})(\d{2})$/, "$1:$2");
  const ms = Date.parse(normalized);
  if (!Number.isFinite(ms)) {
    const fallback = dueDateStr.slice(0, 10);
    return { dueDate: fallback, dueLabel: fallback };
  }
  const ymd = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(ms));
  const lbl = new Intl.DateTimeFormat("en-GB", {
    timeZone,
    day: "2-digit",
    month: "short",
  }).format(new Date(ms));
  return { dueDate: ymd, dueLabel: lbl };
}

export function normalizeTickTickTasks(rawTasks, projectNameMap = {}, timeZone = "Europe/Berlin") {
  const seen = new Set();
  const list = [];

  for (const t of rawTasks || []) {
    if (!t || !t.id || (t.status !== undefined && t.status !== 0)) continue;
    if (seen.has(t.id)) continue;
    seen.add(t.id);

    const pid = t.projectId || "inbox";
    const pname =
      projectNameMap[pid] ||
      (String(pid).startsWith("inbox") ? "Inbox" : "Tasks");
    const prio = typeof t.priority === "number" ? t.priority : 0;
    const rawContent = typeof t.content === "string" ? t.content.trim() : "";
    const content = rawContent.length > 1200 ? rawContent.slice(0, 1197) + "..." : rawContent;
    const { dueDate, dueLabel } = formatDueDate(t.dueDate, timeZone);

    list.push({
      id: String(t.id),
      projectId: String(pid),
      projectName: pname,
      title: String(t.title || "(Untitled)"),
      content,
      priority: prio,
      quadrant: priorityToQuadrant(prio),
      dueDate,
      dueLabel,
      tags: Array.isArray(t.tags) ? t.tags.slice(0, 6) : [],
      sortOrder: typeof t.sortOrder === "number" ? t.sortOrder : 0,
    });
  }

  list.sort((a, b) => {
    if (a.quadrant !== b.quadrant) return a.quadrant - b.quadrant;
    if (a.dueDate && b.dueDate && a.dueDate !== b.dueDate) {
      return a.dueDate.localeCompare(b.dueDate);
    }
    if (Boolean(a.dueDate) !== Boolean(b.dueDate)) {
      return a.dueDate ? -1 : 1;
    }
    if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder;
    return a.title.localeCompare(b.title);
  });

  return list;
}

export async function getTickTickAccessToken(env) {
  if (env.TICKTICK_TOKEN) {
    return env.TICKTICK_TOKEN.trim();
  }
  if (env.DASHBOARD_KV) {
    const raw = await env.DASHBOARD_KV.get(TICKTICK_KV_KEY);
    if (raw) {
      try {
        const parsed = JSON.parse(raw);
        if (parsed && parsed.access_token) {
          return parsed.access_token;
        }
      } catch {
        // ignore corrupted auth record
      }
    }
  }
  return null;
}

async function ttGet(path, token) {
  const res = await fetch(`${TICKTICK_API_BASE}${path}`, {
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: "application/json",
    },
    signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    const err = new Error(`TickTick HTTP ${res.status}${text ? ": " + text.slice(0, 80) : ""}`);
    err.status = res.status;
    throw err;
  }
  return res.json();
}

export function getTodayYmd(timeZone = "Europe/Berlin", nowMs = Date.now()) {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(nowMs));
}

function getYmdOffset(daysOffset, timeZone = "Europe/Berlin", nowMs = Date.now()) {
  const todayYmd = getTodayYmd(timeZone, nowMs);
  const [y, m, d] = todayYmd.split("-").map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + daysOffset, 12, 0, 0));
  return dt.toISOString().slice(0, 10);
}

function ymdToStamp(ymd) {
  return Number(String(ymd || "").replace(/-/g, "")) || 0;
}

function getWeekdayCode(ymd) {
  const [y, m, d] = String(ymd || "").split("-").map(Number);
  if (!y || !m || !d) return "";
  const idx = new Date(Date.UTC(y, m - 1, d, 12, 0, 0)).getUTCDay();
  return ["SU", "MO", "TU", "WE", "TH", "FR", "SA"][idx] || "";
}

export function isHabitDueOnYmd(habit, ymd) {
  if (!habit || (habit.status !== undefined && habit.status !== 0)) return false;
  const stamp = ymdToStamp(ymd);
  if (Array.isArray(habit.exDates)) {
    for (const ex of habit.exDates) {
      if (ymdToStamp(ex) === stamp || String(ex).slice(0, 10) === ymd) {
        return false;
      }
    }
  }
  const rule = String(habit.repeatRule || "").toUpperCase();
  if (!rule) return true;
  const bydayMatch = rule.match(/BYDAY=([A-Z,]+)/);
  if (bydayMatch) {
    const allowed = bydayMatch[1].split(",").map((s) => s.trim()).filter(Boolean);
    if (allowed.length > 0) {
      return allowed.includes(getWeekdayCode(ymd));
    }
  }
  return true;
}

function getWeekdayIndexMon0(ymd) {
  const [y, m, d] = String(ymd || "").split("-").map(Number);
  if (!y || !m || !d) return 0;
  const sun0 = new Date(Date.UTC(y, m - 1, d, 12, 0, 0)).getUTCDay();
  return (sun0 + 6) % 7;
}

export function normalizeTickTickHabits(
  rawHabits,
  checkinGroups = [],
  sectionNameMap = {},
  timeZone = "Europe/Berlin",
  nowMs = Date.now()
) {
  const todayYmd = getTodayYmd(timeZone, nowMs);
  const todayStamp = ymdToStamp(todayYmd);
  const todayWeekdayIdx = getWeekdayIndexMon0(todayYmd);
  const weekDayStamps = [];
  for (let i = 0; i < 7; i++) {
    weekDayStamps.push(ymdToStamp(getYmdOffset(i - todayWeekdayIdx, timeZone, nowMs)));
  }

  const checkinsByHabit = new Map();
  for (const grp of checkinGroups || []) {
    if (!grp || !grp.habitId) continue;
    const byStamp = new Map();
    for (const ci of grp.checkins || []) {
      if (!ci || !ci.stamp) continue;
      byStamp.set(Number(ci.stamp), ci);
    }
    checkinsByHabit.set(String(grp.habitId), byStamp);
  }

  const seen = new Set();
  const list = [];

  for (const h of rawHabits || []) {
    if (!h || !h.id || (h.status !== undefined && h.status !== 0)) continue;
    const hid = String(h.id);
    if (seen.has(hid)) continue;
    seen.add(hid);

    const hType = h.type === "Real" ? "Real" : "Boolean";
    const goal = typeof h.goal === "number" && h.goal > 0 ? h.goal : 1;
    const step = typeof h.step === "number" && h.step > 0 ? h.step : 1;
    const unit = typeof h.unit === "string" && h.unit.trim() ? h.unit.trim() : "Count";
    const rawEnc = typeof h.encouragement === "string" ? h.encouragement.trim() : "";
    const encouragement = rawEnc.length > 200 ? rawEnc.slice(0, 197) + "..." : rawEnc;
    const byStamp = checkinsByHabit.get(hid) || new Map();

    const todayCi = byStamp.get(todayStamp) || null;
    const todayValue = todayCi && typeof todayCi.value === "number" ? todayCi.value : 0;
    const todayStatus = todayCi && typeof todayCi.status === "number" ? todayCi.status : 0;
    const completedToday = todayStatus === 2 || (hType === "Real" && todayValue >= goal);

    const weekDays = weekDayStamps.map((st) => {
      const ci = byStamp.get(st);
      if (!ci) return false;
      const val = typeof ci.value === "number" ? ci.value : 0;
      return ci.status === 2 || (hType === "Real" && val >= goal);
    });

    list.push({
      id: hid,
      name: String(h.name || "(Untitled Habit)"),
      type: hType,
      goal,
      step,
      unit,
      sectionId: String(h.sectionId || "-1"),
      sectionName: sectionNameMap[h.sectionId] || "Daily",
      encouragement,
      totalCheckIns: typeof h.totalCheckIns === "number" ? h.totalCheckIns : 0,
      dueToday: isHabitDueOnYmd(h, todayYmd),
      todayStamp,
      todayWeekdayIdx,
      todayValue,
      todayStatus,
      completedToday,
      checkinId: todayCi && todayCi.id ? String(todayCi.id) : "",
      weekDays,
      sortOrder: typeof h.sortOrder === "number" ? h.sortOrder : 0,
    });
  }

  list.sort((a, b) => {
    if (a.dueToday !== b.dueToday) return a.dueToday ? -1 : 1;
    if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder;
    return a.name.localeCompare(b.name);
  });

  return list;
}

export function filterTodayAndOverdueTasks(tasks, timeZone = "Europe/Berlin", nowMs = Date.now()) {
  const todayYmd = getTodayYmd(timeZone, nowMs);
  return (tasks || []).filter((t) => Boolean(t.dueDate) && t.dueDate <= todayYmd);
}

export async function fetchTickTickSnapshot(env, timeZone = "Europe/Berlin", taskScope = "today") {
  const token = await getTickTickAccessToken(env);
  if (!token) {
    return { connected: false, taskScope, tasks: [], habits: [], error: null };
  }

  try {
    const [projects, rawHabits, rawSections] = await Promise.all([
      ttGet("/project", token),
      ttGet("/habit", token).catch(() => null),
      ttGet("/habit/sections", token).catch(() => []),
    ]);

    const activeProjects = Array.isArray(projects)
      ? projects.filter((p) => p && !p.closed && p.kind !== "NOTE")
      : [];

    const nameMap = {};
    for (const p of activeProjects) {
      nameMap[p.id] = p.name || "List";
    }

    const endpoints = ["/project/inbox/data", ...activeProjects.map((p) => `/project/${encodeURIComponent(p.id)}/data`)];
    const results = await Promise.all(
      endpoints.map((ep) => ttGet(ep, token).catch(() => null))
    );

    const rawTasks = [];
    for (const data of results) {
      if (data && Array.isArray(data.tasks)) {
        for (const t of data.tasks) {
          rawTasks.push(t);
        }
      }
    }

    const allTasks = normalizeTickTickTasks(rawTasks, nameMap, timeZone);
    const tasks = taskScope === "all" ? allTasks : filterTodayAndOverdueTasks(allTasks, timeZone);

    let habits = null;
    if (Array.isArray(rawHabits)) {
      const activeHabits = rawHabits.filter((h) => h && h.id && (h.status === undefined || h.status === 0)).slice(0, 50);
      const sectionNameMap = {};
      if (Array.isArray(rawSections)) {
        for (const s of rawSections) {
          if (s && s.id) sectionNameMap[s.id] = s.name || "Habits";
        }
      }
      let checkinGroups = [];
      if (activeHabits.length > 0) {
        const todayYmd = getTodayYmd(timeZone);
        const wdIdx = getWeekdayIndexMon0(todayYmd);
        const fromStamp = ymdToStamp(getYmdOffset(-wdIdx, timeZone));
        const toStamp = ymdToStamp(getYmdOffset(6 - wdIdx, timeZone));
        const habitIdsParam = encodeURIComponent(activeHabits.map((h) => h.id).join(","));
        const ciRes = await ttGet(`/habit/checkins?habitIds=${habitIdsParam}&from=${fromStamp}&to=${toStamp}`, token).catch(() => []);
        if (Array.isArray(ciRes)) checkinGroups = ciRes;
      }
      habits = normalizeTickTickHabits(activeHabits, checkinGroups, sectionNameMap, timeZone);
    }

    return { connected: true, taskScope, tasks, habits, error: null };
  } catch (err) {
    return { connected: true, taskScope, tasks: null, habits: null, error: err.message };
  }
}

function formatTickTickUtcIso(ms = Date.now()) {
  return new Date(ms).toISOString().replace(/\.\d{3}Z$/, "+0000");
}

export async function upsertTickTickHabitCheckin(env, habitId, { stamp, value, goal, status, checkinId, timeZone = "Europe/Berlin" } = {}) {
  const token = await getTickTickAccessToken(env);
  if (!token) {
    throw new Error("TickTick is not connected");
  }
  const resolvedStamp = Number(stamp) || ymdToStamp(getTodayYmd(timeZone));
  const nowIso = formatTickTickUtcIso();
  const body = {
    stamp: resolvedStamp,
    value: typeof value === "number" ? value : 1.0,
    goal: typeof goal === "number" && goal > 0 ? goal : 1.0,
    status: typeof status === "number" ? status : 2,
    opTime: nowIso,
    time: nowIso,
  };
  if (checkinId) {
    body.id = String(checkinId);
  }
  const url = `${TICKTICK_API_BASE}/habit/${encodeURIComponent(habitId)}/checkin`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`TickTick habit checkin failed (HTTP ${res.status})${text ? ": " + text.slice(0, 80) : ""}`);
  }
  const text = await res.text().catch(() => "");
  if (!text) return { ok: true, stamp: resolvedStamp };
  try {
    return JSON.parse(text);
  } catch {
    return { ok: true, stamp: resolvedStamp };
  }
}

export async function completeTickTickTask(env, projectId, taskId) {
  const token = await getTickTickAccessToken(env);
  if (!token) {
    throw new Error("TickTick is not connected");
  }
  const url = `${TICKTICK_API_BASE}/project/${encodeURIComponent(projectId)}/task/${encodeURIComponent(taskId)}/complete`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
    },
    signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`TickTick complete failed (HTTP ${res.status})${text ? ": " + text.slice(0, 80) : ""}`);
  }
  return true;
}

export function buildTickTickAuthorizeUrl(env, origin) {
  if (!env.TICKTICK_CLIENT_ID) {
    throw new Error("TICKTICK_CLIENT_ID secret not configured");
  }
  const redirectUri = `${origin}/ticktick/callback`;
  const state = env.API_TOKEN ? env.API_TOKEN.slice(0, 16) : "kindledesk";
  const params = new URLSearchParams({
    client_id: env.TICKTICK_CLIENT_ID,
    scope: "tasks:read tasks:write",
    state,
    redirect_uri: redirectUri,
    response_type: "code",
  });
  return `${TICKTICK_AUTH_URL}?${params.toString()}`;
}

export async function exchangeTickTickCode(env, code, origin) {
  if (!env.TICKTICK_CLIENT_ID || !env.TICKTICK_CLIENT_SECRET) {
    throw new Error("TICKTICK_CLIENT_ID or TICKTICK_CLIENT_SECRET not configured");
  }
  const redirectUri = `${origin}/ticktick/callback`;
  const body = new URLSearchParams({
    client_id: env.TICKTICK_CLIENT_ID,
    client_secret: env.TICKTICK_CLIENT_SECRET,
    code,
    grant_type: "authorization_code",
    redirect_uri: redirectUri,
  });

  const res = await fetch(TICKTICK_TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: body.toString(),
    signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`OAuth token exchange failed (HTTP ${res.status}): ${text.slice(0, 120)}`);
  }
  const tokenData = await res.json();
  if (!tokenData || !tokenData.access_token) {
    throw new Error("OAuth response missing access_token");
  }
  if (env.DASHBOARD_KV) {
    await env.DASHBOARD_KV.put(
      TICKTICK_KV_KEY,
      JSON.stringify({
        access_token: tokenData.access_token,
        expires_in: tokenData.expires_in || null,
        savedAtMs: Date.now(),
      })
    );
  }
  return tokenData;
}
