<div align="center">

# Kindle Ravan Desk

### Turn any jailbroken Kindle into a distraction-free E-Ink Desk Calendar, Eisenhower Task Matrix, Habit Tracker & Weather Display — without giving up normal reading.

[![YouTube](https://img.shields.io/badge/YouTube-%40techno__ravan-FF0000?style=for-the-badge&logo=youtube&logoColor=white)](https://www.youtube.com/@techno_ravan)
[![Instagram](https://img.shields.io/badge/Instagram-%40techno__ravan-E4405F?style=for-the-badge&logo=instagram&logoColor=white)](https://www.instagram.com/techno_ravan/)
[![TikTok](https://img.shields.io/badge/TikTok-%40techno__ravan-000000?style=for-the-badge&logo=tiktok&logoColor=white)](https://www.tiktok.com/@techno_ravan)

[![Platform](https://img.shields.io/badge/Hardware-Kindle%20(KOReader)-222222?style=flat-square&logo=amazon&logoColor=white)](#why-kindle-ravan-desk)
[![Backend](https://img.shields.io/badge/Backend-Cloudflare%20Workers-F38020?style=flat-square&logo=cloudflare&logoColor=white)](#how-it-works)
[![Integrations](https://img.shields.io/badge/Integrations-Google%20%7C%20Outlook%20%7C%20TickTick-4772FA?style=flat-square)](#-features--views)

[Features](#-why-kindle-ravan-desk) · [Screenshots](#-interface--screensaver-preview) · [Set Up With Free AI](#-set-it-up-in-minutes-using-free-ai) · [Full Setup Guide](SETUP_GUIDE.md)

<br/>

<img src="docs/images/dashboard-today.png" alt="Kindle Ravan Desk — Today Timeline" width="760"/>

</div>

---

## Why Kindle Ravan Desk?

| What It Solves | How It Works on Your Kindle |
| :--- | :--- |
| **Normal Kindle reading stays 100% intact** | Your Amazon books, reading progress, and Kindle Home screen remain untouched. Launch **Kindle Ravan Desk** with one tap from Home, and tap **`X`** anytime to return straight back to reading. |
| **Weeks of battery with Screensaver Mode** | E-Ink only uses power when pixels change. Instead of draining battery with second-by-second clocks or always-on Wi-Fi, Screensaver mode renders a static high-contrast summary and powers Wi-Fi down between syncs (`05:00` & `12:30`). |
| **Zero background apps on your laptop** | Your work or personal computer needs nothing installed. A free **Cloudflare Worker** fetches your calendars, TickTick data, and Open-Meteo weather in the cloud and serves one compact payload to your Kindle. |
| **Designed specifically for E-Ink** | Instant tap-inversion feedback on every button, offline JSON caching, **Landscape (`800×600`) & Portrait (`600×800`)** switching, and button-paged detail modals instead of laggy scrolling. |

---

## Features & Views

- **Multi-Calendar Timeline (`Today` / `Tomorrow`):** Merges **Personal**, **Family**, and **Work** `.ics` feeds into a clean `06:00–23:00` two-column schedule with source icons, all-day banners, weather forecast, battery percentage, and one-tap **Refresh**.
- **Week & Month Views:** 7-column **Mon–Sun Week grid** (color-shaded by calendar source with Today highlighted) plus a full **Month grid** with event dot indicators and daily agenda cards.
- **TickTick Eisenhower Matrix (`Tasks`):** Automatically sorts open TickTick tasks into **Urgent & Important**, **Not Urgent & Important**, **Urgent & Unimportant**, and **Not Urgent & Unimportant**. Filter by `Today`, `Tomorrow`, `7 Days`, or `All`, inspect details, and tap **`Mark Done`** right from your Kindle.
- **TickTick Habit Tracker (`Habits`):** Tracks boolean & numeric habits (e.g., `Push-ups 10/25`) using a **Monday–Sunday (`M T W T F S S`)** completion bar with Today underlined and a full-width bottom **`TAP HERE TO MARK DONE`** / **`DONE TODAY`** strip. Paginates smoothly for 15+ habits.
- **Battery-Saving Lockscreen Overview:** Displays Today's **Urgent & Important** tasks, **`HABITS: X / Y TODAY`** (or **`ALL DONE`**), and your full **`06:00–23:00`** timeline while sleeping.

---

## Interface & Screensaver Preview

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>Week View (Mon–Sun Grid)</strong><br/>
      <sub>Color-coded 7-day planner with Today highlighted.</sub><br/><br/>
      <img src="docs/images/dashboard-week.png" alt="Week View"/>
    </td>
    <td width="50%" valign="top">
      <strong>TickTick Eisenhower Matrix</strong><br/>
      <sub>Priority quadrants, date filters, and 1-tap Mark Done.</sub><br/><br/>
      <img src="docs/images/dashboard-tasks.png" alt="Tasks Eisenhower Matrix"/>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>TickTick Habits Tracker</strong><br/>
      <sub>Mon–Sun check-in strip + full-width bottom Done bar.</sub><br/><br/>
      <img src="docs/images/dashboard-habits.png" alt="Habits Tracker"/>
    </td>
    <td width="50%" valign="top">
      <strong>Battery-Saving Screensaver</strong><br/>
      <sub>Urgent tasks, Habit X/Y count &amp; schedule at 0mW idle.</sub><br/><br/>
      <img src="docs/images/lockscreen-screensaver.png" alt="Battery-Saving Screensaver"/>
    </td>
  </tr>
</table>

---

## Set It Up in Minutes Using Free AI

Not a developer? Let **Claude**, **ChatGPT**, or **Gemini** walk you through every click interactively. Just copy this prompt into your AI chat:

```text
I want to set up Kindle Ravan Desk on my Kindle using this GitHub repository:
https://github.com/Nayan014/kindle-ravan-desk

Please read README.md and SETUP_GUIDE.md from this repo and guide me step-by-step in plain, beginner-friendly language.
Walk me through one step at a time (Kindle prep, Cloudflare Worker, Google/Work calendars, TickTick Tasks & Habits, and copying files over USB) and wait for me to confirm after each step before moving on.
```

Prefer to follow along yourself? Read the full illustrated guide in **[SETUP_GUIDE.md](SETUP_GUIDE.md)**.

---

## Quick Setup Roadmap

1. **Prepare Kindle:** Jailbreak your Kindle & install KOReader using [kindlemodding.org](https://kindlemodding.org) (keeps normal Kindle reading untouched).
2. **Deploy Free Cloud Backend:** Run `npx wrangler login`, create a `DASHBOARD_KV` namespace, add your `.ics` / `API_TOKEN` secrets, and run `npx wrangler deploy`.
3. **Connect TickTick (Optional):** Create a free app at [developer.ticktick.com](https://developer.ticktick.com), add `TICKTICK_CLIENT_ID` / `TICKTICK_CLIENT_SECRET`, and visit `/ticktick/auth` once in your browser.
4. **Copy Plugin via USB:** Put your Worker URL & token in `local_config.lua`, copy `koreader-plugin/kindledesk.koplugin/` to `/koreader/plugins/`, optionally add `scripts/Kindle Desk.sh` to `/documents/`, and eject.

See **[SETUP_GUIDE.md](SETUP_GUIDE.md)** for exact commands, screenshots tips, shared Family calendar Google Apps Script instructions, and troubleshooting.

---

<details>
<summary><strong>How It Works &amp; Repository Layout</strong> (click to expand)</summary>

```text
  Google Calendar (.ics) ──┐
  Work / Outlook (.ics)  ──┼──▶ Cloudflare Worker (Cron 05:00 & 12:30 + KV Cache)
  TickTick API (OAuth2)  ──┤             ▲
  Open-Meteo Weather     ──┘             │ HTTPS JSON (?token=...)
                                         ▼
                        Kindle (KOReader `kindledesk.koplugin`)
                        ├── Offline cache (`kindledesk_cache.json`)
                        ├── Auto Wi-Fi on/off for scheduled syncs
                        └── Optional one-tap Home Screen launcher
```

| Path | Purpose |
| :--- | :--- |
| [`cloudflare-worker/`](cloudflare-worker/) | Serverless sync backend (`ics.js`, `ticktick.js`, `weather.js`, `index.js`, tests, `wrangler.toml`) |
| [`koreader-plugin/kindledesk.koplugin/`](koreader-plugin/kindledesk.koplugin/) | Kindle KOReader Lua UI (`dashboard.lua`, `sync.lua`, `main.lua`, `standalone.lua`, `local_config.lua`, `icons/`) |
| [`google-apps-script/family_calendar_ics.gs`](google-apps-script/family_calendar_ics.gs) | Optional Apps Script helper if a shared Family calendar hides its secret `.ics` link |
| [`scripts/Kindle Desk.sh`](scripts/Kindle%20Desk.sh) | Optional one-tap Kindle Home launcher shortcut |
| [`SETUP_GUIDE.md`](SETUP_GUIDE.md) | Detailed step-by-step installation & troubleshooting guide |

</details>

---

<div align="center">

### Built by Techno Ravan

If this project saved an old Kindle or upgraded your desk workflow, subscribe & tag **@techno_ravan** — more AI & hardware automation workflows drop weekly!

[![YouTube](https://img.shields.io/badge/Subscribe%20on%20YouTube-%40techno__ravan-FF0000?style=for-the-badge&logo=youtube&logoColor=white)](https://www.youtube.com/@techno_ravan)
[![Instagram](https://img.shields.io/badge/Follow%20on%20Instagram-%40techno__ravan-E4405F?style=for-the-badge&logo=instagram&logoColor=white)](https://www.instagram.com/techno_ravan/)
[![TikTok](https://img.shields.io/badge/Follow%20on%20TikTok-%40techno__ravan-000000?style=for-the-badge&logo=tiktok&logoColor=white)](https://www.tiktok.com/@techno_ravan)

</div>
