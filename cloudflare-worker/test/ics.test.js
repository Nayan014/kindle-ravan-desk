import test from "node:test";
import assert from "node:assert/strict";
import { parseIcsEvents } from "../src/ics.js";

test("parses single, all-day, and weekly RRULE events with EXDATE", () => {
  const sampleIcs = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "BEGIN:VEVENT",
    "UID:standup-1",
    "SUMMARY:Daily Standup\\, Engineering",
    "DTSTART;TZID=W. Europe Standard Time:20261207T093000",
    "DTEND;TZID=W. Europe Standard Time:20261207T094500",
    "RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR",
    "EXDATE;TZID=W. Europe Standard Time:20261209T093000",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "UID:allday-1",
    "SUMMARY:Company Holiday",
    "DTSTART;VALUE=DATE:20261208",
    "DTEND;VALUE=DATE:20261209",
    "END:VEVENT",
    "END:VCALENDAR",
  ].join("\r\n");

  const windowStartMs = Date.UTC(2026, 11, 6, 23, 0, 0); // 2026-12-07 00:00 CET
  const windowEndMs = Date.UTC(2026, 11, 11, 22, 59, 59); // 2026-12-11 23:59 CET

  const events = parseIcsEvents(sampleIcs, {
    label: "WORK",
    timeZone: "Europe/Berlin",
    windowStartMs,
    windowEndMs,
  });

  assert.equal(events.length, 3);
  assert.equal(events[0].title, "Daily Standup, Engineering");
  assert.equal(events[0].date, "2026-12-07");
  assert.equal(events[0].startTime, "09:30");
  assert.equal(events[1].allDay, true);
  assert.equal(events[1].date, "2026-12-08");
  assert.equal(events[2].date, "2026-12-11"); // 2026-12-09 excluded by EXDATE
});

test("handles UTC Z events, CANCELLED status, and RECURRENCE-ID overrides", () => {
  const sampleIcs = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "BEGIN:VEVENT",
    "UID:sync-1",
    "SUMMARY:Team Sync",
    "DESCRIPTION:<p>Review Q4 roadmap<br/>Join on Teams</p>",
    "DTSTART:20261207T100000Z",
    "DTEND:20261207T103000Z",
    "RRULE:FREQ=DAILY;COUNT=2",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "UID:sync-1",
    "RECURRENCE-ID:20261208T100000Z",
    "SUMMARY:Team Sync (Moved)",
    "DTSTART:20261208T140000Z",
    "DTEND:20261208T143000Z",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "UID:cancel-1",
    "STATUS:CANCELLED",
    "SUMMARY:Cancelled Call",
    "DTSTART:20261207T120000Z",
    "DTEND:20261207T123000Z",
    "END:VEVENT",
    "END:VCALENDAR",
  ].join("\r\n");

  const windowStartMs = Date.UTC(2026, 11, 6, 23, 0, 0);
  const windowEndMs = Date.UTC(2026, 11, 9, 22, 59, 59);

  const events = parseIcsEvents(sampleIcs, {
    label: "PERS",
    timeZone: "Europe/Berlin",
    windowStartMs,
    windowEndMs,
  });

  assert.equal(events.length, 2);
  assert.equal(events[0].title, "Team Sync");
  assert.equal(events[0].startTime, "11:00"); // 10:00Z = 11:00 CET
  assert.equal(events[0].description, "Review Q4 roadmap\nJoin on Teams");
  assert.equal(events[1].title, "Team Sync (Moved)");
  assert.equal(events[1].startTime, "15:00"); // 14:00Z = 15:00 CET
});
