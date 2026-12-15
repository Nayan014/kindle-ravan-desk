// Paste this into https://script.google.com (New Project), replace SECRET_KEY below,
// then click Deploy -> New deployment -> Web app -> Execute as: Me -> Who has access: Anyone.
// Use the deployed Web App URL + "?key=YOUR_SECRET_KEY" as FAMILY_ICS_URL in Wrangler.

const FAMILY_CALENDAR_ID = "YOUR_FAMILY_CALENDAR_ID@group.calendar.google.com";
const SECRET_KEY = "CHANGE_ME_TO_A_RANDOM_STRING";

function formatIcsUtc(date) {
  return Utilities.formatDate(date, "UTC", "yyyyMMdd'T'HHmmss'Z'");
}

function formatIcsDate(date, tz) {
  return Utilities.formatDate(date, tz, "yyyyMMdd");
}

function escapeIcs(str) {
  return String(str || "")
    .replace(/\\/g, "\\\\")
    .replace(/\r?\n/g, "\\n")
    .replace(/,/g, "\\,")
    .replace(/;/g, "\\;");
}

function doGet(e) {
  if (!e || !e.parameter || e.parameter.key !== SECRET_KEY) {
    return ContentService.createTextOutput("Unauthorized").setMimeType(ContentService.MimeType.TEXT);
  }

  const cal = CalendarApp.getCalendarById(FAMILY_CALENDAR_ID);
  if (!cal) {
    return ContentService.createTextOutput("Calendar not found").setMimeType(ContentService.MimeType.TEXT);
  }

  const tz = cal.getTimeZone() || "Europe/Berlin";
  const now = new Date();
  const start = new Date(now.getTime() - 24 * 3600 * 1000);
  const end = new Date(now.getTime() + 7 * 24 * 3600 * 1000);
  const events = cal.getEvents(start, end);

  const lines = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//KindleDesk//FamilyICS//EN",
  ];

  for (const ev of events) {
    lines.push("BEGIN:VEVENT");
    lines.push("UID:" + ev.getId());
    lines.push("SUMMARY:" + escapeIcs(ev.getTitle()));
    if (ev.getLocation()) {
      lines.push("LOCATION:" + escapeIcs(ev.getLocation()));
    }
    if (ev.isAllDayEvent()) {
      lines.push("DTSTART;VALUE=DATE:" + formatIcsDate(ev.getAllDayStartDate(), tz));
      lines.push("DTEND;VALUE=DATE:" + formatIcsDate(ev.getAllDayEndDate(), tz));
    } else {
      lines.push("DTSTART:" + formatIcsUtc(ev.getStartTime()));
      lines.push("DTEND:" + formatIcsUtc(ev.getEndTime()));
    }
    lines.push("END:VEVENT");
  }

  lines.push("END:VCALENDAR");
  return ContentService.createTextOutput(lines.join("\r\n")).setMimeType(ContentService.MimeType.TEXT);
}
