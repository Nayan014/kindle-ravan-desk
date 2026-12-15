/**
 * Lightweight, zero-dependency iCalendar (.ics) parser and RRULE expander
 * tailored for Cloudflare Workers and Google / Microsoft Outlook feeds.
 */

const WINDOWS_TZ_MAP = {
  "UTC": "UTC",
  "Coordinated Universal Time": "UTC",
  "GMT Standard Time": "Europe/London",
  "Greenwich Standard Time": "Atlantic/Reykjavik",
  "W. Europe Standard Time": "Europe/Berlin",
  "Central Europe Standard Time": "Europe/Budapest",
  "Central European Standard Time": "Europe/Warsaw",
  "Romance Standard Time": "Europe/Paris",
  "E. Europe Standard Time": "Europe/Bucharest",
  "FLE Standard Time": "Europe/Kiev",
  "GTB Standard Time": "Europe/Athens",
  "India Standard Time": "Asia/Kolkata",
  "Singapore Standard Time": "Asia/Singapore",
  "China Standard Time": "Asia/Shanghai",
  "Tokyo Standard Time": "Asia/Tokyo",
  "AUS Eastern Standard Time": "Australia/Sydney",
  "Eastern Standard Time": "America/New_York",
  "Central Standard Time": "America/Chicago",
  "Mountain Standard Time": "America/Denver",
  "Pacific Standard Time": "America/Los_Angeles",
};

const WEEKDAY_MAP = { SU: 0, MO: 1, TU: 2, WE: 3, TH: 4, FR: 5, SA: 6 };

function resolveTimeZone(tzid, fallbackTz) {
  if (!tzid) return fallbackTz;
  const cleaned = tzid.replace(/^"|"$/g, "").trim();
  const mapped = WINDOWS_TZ_MAP[cleaned] || cleaned;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: mapped });
    return mapped;
  } catch {
    return fallbackTz;
  }
}

function unescapeIcsText(value) {
  return value
    .replace(/\\n/gi, "\n")
    .replace(/\\,/g, ",")
    .replace(/\\;/g, ";")
    .replace(/\\\\/g, "\\");
}

function cleanDescription(raw) {
  if (!raw) return "";
  return unescapeIcsText(raw)
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<\/p>/gi, "\n")
    .replace(/<[^>]+>/g, "")
    .replace(/[ \t]+\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim()
    .slice(0, 600);
}

function unfoldIcs(raw) {
  return raw.replace(/\r\n[ \t]/g, "").replace(/\n[ \t]/g, "");
}

function parseParams(paramPart) {
  const params = {};
  if (!paramPart) return params;
  for (const seg of paramPart.split(";")) {
    const eq = seg.indexOf("=");
    if (eq === -1) continue;
    const k = seg.slice(0, eq).trim().toUpperCase();
    const v = seg.slice(eq + 1).trim();
    params[k] = v;
  }
  return params;
}

/**
 * Convert a wall-clock date/time in an IANA timeZone to UTC epoch ms.
 */
function zonedWallTimeToUtcMs(year, month, day, hour, minute, second, timeZone) {
  const utcGuess = Date.UTC(year, month - 1, day, hour, minute, second);
  const dtf = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
  });

  const parts = dtf.formatToParts(new Date(utcGuess));
  const map = {};
  for (const p of parts) {
    if (p.type !== "literal") map[p.type] = Number(p.value);
  }
  const hr = map.hour === 24 ? 0 : map.hour;
  const observedMs = Date.UTC(map.year, map.month - 1, map.day, hr, map.minute, map.second);
  const offset = observedMs - utcGuess;
  return utcGuess - offset;
}

/**
 * Parse an ICS date or date-time value into { ms, allDay, dateStr, tz }.
 */
export function parseIcsDateTime(rawValue, params = {}, defaultTimeZone = "UTC") {
  const val = rawValue.trim();
  const isDateOnly = params.VALUE === "DATE" || /^\d{8}$/.test(val);

  if (isDateOnly) {
    const m = val.match(/^(\d{4})(\d{2})(\d{2})/);
    if (!m) return null;
    const [, y, mo, d] = m;
    const dateStr = `${y}-${mo}-${d}`;
    const ms = zonedWallTimeToUtcMs(
      Number(y),
      Number(mo),
      Number(d),
      0,
      0,
      0,
      defaultTimeZone
    );
    return { ms, allDay: true, dateStr, tz: defaultTimeZone };
  }

  const m = val.match(/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z)?$/);
  if (!m) return null;
  const [, y, mo, d, h, mi, s, z] = m;
  if (z === "Z") {
    const ms = Date.UTC(Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi), Number(s));
    return { ms, allDay: false, dateStr: `${y}-${mo}-${d}`, tz: "UTC" };
  }

  const tz = resolveTimeZone(params.TZID, defaultTimeZone);
  const ms = zonedWallTimeToUtcMs(
    Number(y),
    Number(mo),
    Number(d),
    Number(h),
    Number(mi),
    Number(s),
    tz
  );
  return { ms, allDay: false, dateStr: `${y}-${mo}-${d}`, tz };
}

function parseRrule(raw) {
  const rule = {};
  for (const part of raw.trim().split(";")) {
    const eq = part.indexOf("=");
    if (eq === -1) continue;
    const k = part.slice(0, eq).trim().toUpperCase();
    const v = part.slice(eq + 1).trim().toUpperCase();
    rule[k] = v;
  }
  return rule;
}

function formatDateInTz(ms, timeZone) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).formatToParts(new Date(ms));

  const map = {};
  for (const p of parts) {
    if (p.type !== "literal") map[p.type] = p.value;
  }
  const hour = map.hour === "24" ? "00" : map.hour;
  return {
    dateStr: `${map.year}-${map.month}-${map.day}`,
    timeStr: `${hour}:${map.minute}`,
  };
}

function getYmdInTz(ms, timeZone) {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
  }).formatToParts(new Date(ms));

  const map = {};
  for (const p of parts) {
    if (p.type !== "literal") map[p.type] = Number(p.value);
  }
  return {
    year: map.year,
    month: map.month,
    day: map.day,
    hour: map.hour === 24 ? 0 : map.hour,
    minute: map.minute,
    second: map.second,
  };
}

function expandRruleInstances(event, windowStartMs, windowEndMs, displayTz) {
  const rule = parseRrule(event.rrule);
  const freq = rule.FREQ;
  if (!freq) return [];

  const interval = Math.max(1, Number(rule.INTERVAL || 1));
  const countLimit = rule.COUNT ? Number(rule.COUNT) : Infinity;
  let untilMs = Infinity;
  if (rule.UNTIL) {
    const parsedUntil = parseIcsDateTime(rule.UNTIL, {}, event.start.tz || displayTz);
    if (parsedUntil) {
      untilMs = parsedUntil.allDay ? parsedUntil.ms + 86400000 - 1 : parsedUntil.ms;
    }
  }

  const effectiveEndMs = Math.min(windowEndMs, untilMs);
  if (event.start.ms > effectiveEndMs) return [];

  const durationMs = Math.max(
    event.start.allDay ? 86400000 : 0,
    (event.end ? event.end.ms : event.start.ms) - event.start.ms
  );

  const exdateSet = new Set(event.exdates || []);
  const tz = event.start.tz || displayTz;
  const origin = getYmdInTz(event.start.ms, tz);
  const instances = [];
  let emitted = 0;

  const pushIfValid = (startMs) => {
    if (startMs < event.start.ms || startMs > untilMs) return true;
    emitted += 1;
    if (emitted > countLimit) return false;
    if (exdateSet.has(startMs)) return true;

    const endMs = startMs + durationMs;
    if (endMs > windowStartMs && startMs <= windowEndMs) {
      instances.push({ startMs, endMs });
    }
    return startMs <= effectiveEndMs;
  };

  if (freq === "DAILY") {
    let dayOffset = 0;
    for (let guard = 0; guard < 5000; guard++) {
      const candidate = zonedWallTimeToUtcMs(
        origin.year,
        origin.month,
        origin.day + dayOffset,
        origin.hour,
        origin.minute,
        origin.second,
        tz
      );
      if (candidate > effectiveEndMs) break;
      if (!pushIfValid(candidate)) break;
      dayOffset += interval;
    }
  } else if (freq === "WEEKLY") {
    const byDays = rule.BYDAY
      ? rule.BYDAY.split(",").map((d) => WEEKDAY_MAP[d.slice(-2)]).filter((v) => v !== undefined)
      : [new Date(Date.UTC(origin.year, origin.month - 1, origin.day)).getUTCDay()];
    byDays.sort((a, b) => a - b);

    const originDow = new Date(Date.UTC(origin.year, origin.month - 1, origin.day)).getUTCDay();
    const weekStartDay = origin.day - originDow;

    for (let weekIdx = 0; weekIdx < 1000; weekIdx++) {
      const baseDay = weekStartDay + weekIdx * 7 * interval;
      let stopped = false;
      for (const targetDow of byDays) {
        const candidate = zonedWallTimeToUtcMs(
          origin.year,
          origin.month,
          baseDay + targetDow,
          origin.hour,
          origin.minute,
          origin.second,
          tz
        );
        if (candidate > effectiveEndMs) {
          stopped = true;
          break;
        }
        if (!pushIfValid(candidate)) {
          stopped = true;
          break;
        }
      }
      if (stopped) break;
    }
  } else if (freq === "MONTHLY") {
    for (let mIdx = 0; mIdx < 500; mIdx++) {
      const candidate = zonedWallTimeToUtcMs(
        origin.year,
        origin.month + mIdx * interval,
        origin.day,
        origin.hour,
        origin.minute,
        origin.second,
        tz
      );
      if (candidate > effectiveEndMs) break;
      if (!pushIfValid(candidate)) break;
    }
  } else if (freq === "YEARLY") {
    for (let yIdx = 0; yIdx < 100; yIdx++) {
      const candidate = zonedWallTimeToUtcMs(
        origin.year + yIdx * interval,
        origin.month,
        origin.day,
        origin.hour,
        origin.minute,
        origin.second,
        tz
      );
      if (candidate > effectiveEndMs) break;
      if (!pushIfValid(candidate)) break;
    }
  }

  return instances;
}

/**
 * Parse raw ICS text and return normalized events falling within [windowStartMs, windowEndMs].
 */
export function parseIcsEvents(rawIcs, { label, timeZone, windowStartMs, windowEndMs }) {
  const unfolded = unfoldIcs(rawIcs);
  const lines = unfolded.split(/\r?\n/);

  const rawEvents = [];
  let current = null;

  for (const line of lines) {
    if (!line) continue;
    if (line === "BEGIN:VEVENT") {
      current = { exdates: [] };
      continue;
    }
    if (line === "END:VEVENT") {
      if (current && current.start) rawEvents.push(current);
      current = null;
      continue;
    }
    if (!current) continue;

    const colonIdx = line.indexOf(":");
    if (colonIdx === -1) continue;
    const left = line.slice(0, colonIdx);
    const value = line.slice(colonIdx + 1);

    const semiIdx = left.indexOf(";");
    const propName = (semiIdx === -1 ? left : left.slice(0, semiIdx)).trim().toUpperCase();
    const params = semiIdx === -1 ? {} : parseParams(left.slice(semiIdx + 1));

    switch (propName) {
      case "UID":
        current.uid = value.trim();
        break;
      case "SUMMARY":
        current.summary = unescapeIcsText(value.trim());
        break;
      case "LOCATION":
        current.location = unescapeIcsText(value.trim());
        break;
      case "DESCRIPTION":
        current.description = cleanDescription(value.trim());
        break;
      case "STATUS":
        current.status = value.trim().toUpperCase();
        break;
      case "DTSTART":
        current.start = parseIcsDateTime(value, params, timeZone);
        break;
      case "DTEND":
        current.end = parseIcsDateTime(value, params, timeZone);
        break;
      case "RRULE":
        current.rrule = value.trim();
        break;
      case "RECURRENCE-ID":
        current.recurrenceId = parseIcsDateTime(value, params, timeZone);
        break;
      case "EXDATE":
        for (const item of value.split(",")) {
          const parsed = parseIcsDateTime(item, params, timeZone);
          if (parsed) current.exdates.push(parsed.ms);
        }
        break;
      default:
        break;
    }
  }

  // Track single-occurrence overrides/cancellations by UID + recurrenceId ms
  const overriddenKeys = new Set();
  for (const ev of rawEvents) {
    if (ev.uid && ev.recurrenceId) {
      overriddenKeys.add(`${ev.uid}::${ev.recurrenceId.ms}`);
    }
  }

  const normalized = [];

  for (const ev of rawEvents) {
    if (ev.status === "CANCELLED") continue;

    const instances = ev.rrule
      ? expandRruleInstances(ev, windowStartMs, windowEndMs, timeZone)
      : [{
          startMs: ev.start.ms,
          endMs: ev.end ? ev.end.ms : ev.start.ms + (ev.start.allDay ? 86400000 : 1800000),
        }];

    for (const inst of instances) {
      if (ev.rrule && ev.uid && overriddenKeys.has(`${ev.uid}::${inst.startMs}`)) {
        continue;
      }
      if (inst.endMs <= windowStartMs || inst.startMs > windowEndMs) {
        continue;
      }

      const startFmt = formatDateInTz(inst.startMs, timeZone);
      const endFmt = formatDateInTz(inst.endMs, timeZone);

      const rawDesc = ev.description || "";
      const slimDesc = rawDesc.length > 1200 ? rawDesc.slice(0, 1197) + "..." : rawDesc;

      normalized.push({
        id: `${ev.uid || ev.summary || "evt"}-${inst.startMs}`,
        source: label,
        title: ev.summary || "(No title)",
        location: ev.location || "",
        description: slimDesc,
        allDay: Boolean(ev.start.allDay),
        startMs: inst.startMs,
        endMs: inst.endMs,
        date: startFmt.dateStr,
        startTime: ev.start.allDay ? "ALL DAY" : startFmt.timeStr,
        endTime: ev.start.allDay ? "" : endFmt.timeStr,
      });
    }
  }

  normalized.sort((a, b) => {
    if (a.date !== b.date) return a.date.localeCompare(b.date);
    if (a.allDay !== b.allDay) return a.allDay ? -1 : 1;
    return a.startMs - b.startMs;
  });

  return normalized;
}
