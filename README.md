# Kindle Ravan Desk (`kindle-ravan-desk`)

Turn any jailbroken **Kindle** running KOReader into a distraction-free, ultra-low-power **E-Ink Desk Calendar, Eisenhower Task Matrix, Habit Tracker & Weather Display** — **while keeping your normal Kindle reading 100% intact.**

Built by **Techno Ravan** for AI & productivity workflow tutorials:
- **YouTube:** [youtube.com/@techno_ravan](https://www.youtube.com/@techno_ravan)
- **Instagram:** [instagram.com/techno_ravan](https://www.instagram.com/techno_ravan/)
- **TikTok:** [tiktok.com/@techno_ravan](https://www.tiktok.com/@techno_ravan)

> Follow **@techno_ravan** on YouTube, Instagram, and TikTok for full video walkthroughs, AI workflows, and future upgrades!

---

## Why This Is Awesome

- **Your Kindle still works as a normal Kindle:** Your Amazon library, books, highlights, and Kindle Home screen stay untouched. Launch **Kindle Desk** with one tap from your Home screen, and tap **`X`** anytime to return straight to your Kindle Home screen.
- **Battery-saving E-Ink Screensaver Mode:** Unlike tablets that drain battery with glowing screens and live clocks, E-Ink only uses power when the screen changes. Kindle Desk intentionally omits per-minute clocks and turns Wi-Fi off between scheduled syncs (`05:00` & `12:30` by default). Put it to sleep or leave it on Screensaver mode and a single charge lasts **weeks**.
- **Zero software needed on your work or personal laptop:** Everything syncs through a free **Cloudflare Worker** directly from private `.ics` feeds, Open-Meteo weather, and the TickTick Open API.
- **Built for slow E-Ink hardware:** Instant tap-inversion feedback on every button, offline-first JSON caching, Landscape (`800×600`) & Portrait (`600×800`) rotation toggle, and paged note modals with large side arrows (`▲` / `▼`) instead of laggy scrolling.

---

## Screenshots & Features

### 1. Today & Tomorrow (2-Column 06:00–23:00 Timeline)
Merges **Personal**, **Family**, and **Work** calendars into one glanceable day grid with distinct source badges, all-day strips, weather forecast, battery percentage, and one-tap **Refresh**. Tap any event to view full location & notes.

![Today Dashboard View](docs/images/dashboard-today.png)

### 2. Week & Month Views
Switch between a 7-column **Mon–Sun Week grid** (color-shaded by calendar source with Today highlighted) and a full **Month view** with event dot markers and a scrollable daily agenda.

![Week Grid View](docs/images/dashboard-week.png)

### 3. TickTick Tasks — Eisenhower Matrix
Automatically sorts your open TickTick tasks by priority into the 4 Eisenhower quadrants (**Urgent & Important**, **Not Urgent & Important**, **Urgent & Unimportant**, **Not Urgent & Unimportant**). Toggle **`Today`**, **`Tomorrow`**, **`7 Days`**, or **`All`**, inspect task details, and tap **`Mark Done`** directly on the Kindle to complete tasks back to TickTick.

![Tasks Eisenhower Matrix View](docs/images/dashboard-tasks.png)

### 4. TickTick Habits — Mon–Sun Week Tracker
Tracks daily & numeric TickTick habits (e.g., `Push-ups 10/25`, `Read 20 Pages`) with a true **Monday–Sunday (`M T W T F S S`)** completion bar where Today (`T`) is underlined. Tap the full-width bottom strip to check in (`TAP HERE TO MARK DONE` / `+5 PUSH-UPS`) and watch it flip to **`DONE TODAY`** immediately. Supports pagination for 15+ habits.

![Habits Tracker View](docs/images/dashboard-habits.png)

### 5. Battery-Saving Screensaver Overview
When your Kindle enters Screensaver / Sleep mode, it displays:
- Top bar with today's date, weather, lock indicator, and battery %
- **Urgent & Important** today/overdue tasks + **`HABITS: X / Y TODAY`** (or **`ALL DONE`** badge when every daily habit is checked off!)
- Full **06:00–23:00 schedule** + last sync time at the bottom

![Battery-Saving Lockscreen Screensaver](docs/images/lockscreen-screensaver.png)

---

## Easy Non-Technical Setup (Let Free AI Walk You Through It!)

Not a developer? No problem. You can copy this repository link and let **Claude**, **ChatGPT**, or **Gemini** guide you step-by-step from start to finish:

```text
I want to set up Kindle Ravan Desk on my Kindle using this GitHub repo:
https://github.com/Nayan014/kindle-ravan-desk

Please read README.md and SETUP_GUIDE.md from this repo and guide me step-by-step in simple, non-technical language.
Ask me one step at a time (Kindle prep, Cloudflare Worker, Google/Work Calendar, TickTick Tasks & Habits, and copying files via USB) and wait for me to confirm before moving to the next step.
```

Or follow the complete human-readable walkthrough in **[SETUP_GUIDE.md](SETUP_GUIDE.md)**.

---

## Architecture at a Glance

```text
  Google Calendar (.ics) ──┐
  Work / Outlook (.ics)  ──┼──▶ Cloudflare Worker (Cron 05:00 & 12:30 + KV Cache)
  TickTick API (OAuth2)  ──┤             ▲
  Open-Meteo Weather     ──┘             │ HTTPS JSON + Token (?token=...)
                                         ▼
                        Kindle (KOReader `kindledesk.koplugin`)
                        ├── Offline cache (`kindledesk_cache.json`)
                        ├── Auto Wi-Fi on/off for sync
                        └── One-tap Home Screen shortcut (optional)
```

## Project Structure

- [`cloudflare-worker/`](cloudflare-worker/) — Cloudflare Worker (`src/index.js`, `src/ics.js`, `src/ticktick.js`, `src/weather.js`, tests, `wrangler.toml`)
- [`koreader-plugin/kindledesk.koplugin/`](koreader-plugin/kindledesk.koplugin/) — KOReader Lua plugin (`dashboard.lua`, `sync.lua`, `main.lua`, `standalone.lua`, `local_config.lua`, `icons/`)
- [`google-apps-script/family_calendar_ics.gs`](google-apps-script/family_calendar_ics.gs) — Optional Apps Script helper if a shared/family Google Calendar doesn't provide a secret `.ics` link
- [`scripts/Kindle Desk.sh`](scripts/Kindle%20Desk.sh) — Optional one-tap Kindle Home launcher script
- [`SETUP_GUIDE.md`](SETUP_GUIDE.md) — Complete beginner-friendly step-by-step guide

---

## Support the Channel & Stay Connected

If this turned your old Kindle into your favorite desk companion, drop a like, subscribe, and share your setup by tagging **@techno_ravan**:

- **YouTube:** [https://www.youtube.com/@techno_ravan](https://www.youtube.com/@techno_ravan)
- **Instagram:** [https://www.instagram.com/techno_ravan/](https://www.instagram.com/techno_ravan/)
- **TikTok:** [https://www.tiktok.com/@techno_ravan](https://www.tiktok.com/@techno_ravan)
