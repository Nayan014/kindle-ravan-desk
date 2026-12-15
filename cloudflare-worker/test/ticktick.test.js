import test from "node:test";
import assert from "node:assert/strict";
import {
  filterTodayAndOverdueTasks,
  isHabitDueOnYmd,
  normalizeTickTickHabits,
  normalizeTickTickTasks,
  priorityToQuadrant,
} from "../src/ticktick.js";

test("priorityToQuadrant maps TickTick priorities into 4 Eisenhower quadrants", () => {
  assert.equal(priorityToQuadrant(5), 1); // High -> Q1 Do First
  assert.equal(priorityToQuadrant(3), 2); // Medium -> Q2 Schedule
  assert.equal(priorityToQuadrant(1), 3); // Low -> Q3 Delegate
  assert.equal(priorityToQuadrant(0), 4); // None -> Q4 Later
});

test("normalizeTickTickTasks deduplicates, drops completed tasks, and sorts quadrants", () => {
  const raw = [
    { id: "t1", projectId: "inbox123", title: "Buy gifts", priority: 0, status: 0 },
    { id: "t2", projectId: "p1", title: "Submit tax report", priority: 5, status: 0, dueDate: "2026-12-15T12:00:00+0000" },
    { id: "t2", projectId: "p1", title: "Submit tax report duplicate", priority: 5, status: 0 },
    { id: "t3", projectId: "p1", title: "Completed item", priority: 5, status: 2 },
    { id: "t4", projectId: "inbox123", title: "Plan roadmap", priority: 3, status: 0, dueDate: "2026-12-18T10:00:00+0000" },
    { id: "t5", projectId: "p1", title: "Quick call", priority: 1, status: 0 },
  ];
  const tasks = normalizeTickTickTasks(raw, { p1: "Work" }, "Europe/Berlin");
  assert.equal(tasks.length, 4);
  assert.deepEqual(
    tasks.map((t) => [t.id, t.quadrant, t.projectName]),
    [
      ["t2", 1, "Work"],
      ["t4", 2, "Inbox"],
      ["t5", 3, "Work"],
      ["t1", 4, "Inbox"],
    ]
  );
  assert.equal(tasks[0].dueDate, "2026-12-15");
  assert.equal(tasks[0].dueLabel, "15 Dec");
});

test("filterTodayAndOverdueTasks keeps today and overdue tasks only", () => {
  const sample = [
    { id: "1", dueDate: "2026-12-14" },
    { id: "2", dueDate: "2026-12-15" },
    { id: "3", dueDate: "2026-12-16" },
    { id: "4", dueDate: "" },
  ];
  const nowMs = Date.UTC(2026, 11, 15, 12, 0, 0);
  const res = filterTodayAndOverdueTasks(sample, "Europe/Berlin", nowMs);
  assert.deepEqual(res.map((t) => t.id), ["1", "2"]);
});

test("isHabitDueOnYmd respects weekly BYDAY, exDates, and status", () => {
  // 2026-12-15 is a Tuesday (TU)
  assert.equal(isHabitDueOnYmd({ status: 0, repeatRule: "RRULE:FREQ=DAILY;INTERVAL=1" }, "2026-12-15"), true);
  assert.equal(isHabitDueOnYmd({ status: 0, repeatRule: "RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR" }, "2026-12-15"), false);
  assert.equal(isHabitDueOnYmd({ status: 0, repeatRule: "RRULE:FREQ=WEEKLY;BYDAY=TU,TH" }, "2026-12-15"), true);
  assert.equal(isHabitDueOnYmd({ status: 0, repeatRule: "RRULE:FREQ=DAILY", exDates: [20261215] }, "2026-12-15"), false);
  assert.equal(isHabitDueOnYmd({ status: 2, repeatRule: "RRULE:FREQ=DAILY" }, "2026-12-15"), false);
});

test("normalizeTickTickHabits maps Boolean & Real checkins and Mon-Sun weekDays bar", () => {
  // 2026-12-15 is Tuesday (todayWeekdayIdx = 1; Monday = 20261214)
  const nowMs = Date.UTC(2026, 11, 15, 12, 0, 0);
  const rawHabits = [
    { id: "h1", name: "Creative", status: 0, type: "Boolean", goal: 1, step: 1, repeatRule: "RRULE:FREQ=DAILY", sectionId: "s1", sortOrder: 1 },
    { id: "h2", name: "Push-ups", status: 0, type: "Real", goal: 25, step: 5, unit: "Count", repeatRule: "RRULE:FREQ=DAILY", sectionId: "-1", sortOrder: 2 },
    { id: "h3", name: "Archived", status: 1, type: "Boolean", goal: 1, step: 1 },
  ];
  const checkins = [
    { habitId: "h1", checkins: [{ stamp: 20261214, value: 1, status: 2 }, { stamp: 20261215, value: 1, status: 2 }] },
    { habitId: "h2", checkins: [{ stamp: 20261215, value: 15, goal: 25, status: 0 }] },
  ];
  const res = normalizeTickTickHabits(rawHabits, checkins, { s1: "Morning" }, "Europe/Berlin", nowMs);
  assert.equal(res.length, 2);
  assert.equal(res[0].name, "Creative");
  assert.equal(res[0].completedToday, true);
  assert.equal(res[0].todayWeekdayIdx, 1);
  assert.equal(res[0].sectionName, "Morning");
  assert.deepEqual(res[0].weekDays, [true, true, false, false, false, false, false]);
  assert.equal(res[1].name, "Push-ups");
  assert.equal(res[1].completedToday, false);
  assert.equal(res[1].todayValue, 15);
  assert.deepEqual(res[1].weekDays, [false, false, false, false, false, false, false]);
});
