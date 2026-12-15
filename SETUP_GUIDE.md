# Kindle Ravan Desk (`kindle-ravan-desk`) — Step-by-Step Setup Guide

This guide walks you through **every single step** — even if you have never deployed a server or touched Lua before.

> **Important reassurance:** Your Kindle will **still work normally for reading books**. Everything here lives safely in `/koreader/` and adds an optional **Kindle Desk** card/shortcut. Tapping **`X`** inside Kindle Desk takes you straight back to your normal Kindle Home screen.

---

## Before You Start (What You Need)

1. A **Kindle** (tested on Kindle 10th Gen Basic `KT4` `600×800`, works on other E-Ink Kindles supported by KOReader).
2. A **USB cable** to connect your Kindle to your Mac/Windows/Linux computer.
3. A free **Cloudflare account** ([dash.cloudflare.com](https://dash.cloudflare.com) — free tier easily handles all daily syncs).
4. **Node.js (v18+)** installed on your computer ([nodejs.org](https://nodejs.org)).
5. *(Optional)* Your calendar `.ics` links (Google Calendar, Outlook, Apple Calendar) and a free **TickTick** account if you want the Eisenhower Task Matrix & Habit Tracker.

---

## Step 1 — Prepare Your Kindle (Jailbreak + KOReader)

**Why:** Amazon's stock Kindle OS does not allow custom calendar/task apps. Jailbreaking + installing **KOReader** unlocks Wi-Fi, Lua UI widgets, and USB plugins without deleting your Amazon account or books.

1. Follow the official community jailbreak guide at **[kindlemodding.org](https://kindlemodding.org)** (for newer firmware like `5.16`–`5.18+`, use **WinterBreak**).
2. Install **KUAL** / **KPM** and **KOReader** onto your Kindle following the Kindle Modding guide (typically `;kpm update` then `;kpm install koreader` via the Kindle search bar).
3. Verify KOReader opens cleanly on your Kindle, then plug your Kindle into your computer via USB. You should see a mounted drive with a `koreader/` folder inside.

---

## Step 2 — Deploy Your Private Cloudflare Worker (The Cloud Sync Brain)

**Why:** Your Kindle has a tiny CPU and slow Wi-Fi. Instead of making the Kindle download and parse 3 huge calendar feeds + weather + TickTick directly, a lightweight **Cloudflare Worker** fetches everything in the cloud (~300ms), caches it in **Cloudflare KV**, and sends one tiny pre-sorted JSON bundle to your Kindle.

### 2.1 Download this repository & install dependencies
Open Terminal (Mac/Linux) or PowerShell (Windows):

```bash
git clone https://github.com/YOUR_USERNAME/kindle-ravan-desk.git
cd kindle-ravan-desk/cloudflare-worker
npm install
```

### 2.2 Log in to Cloudflare & create storage (KV)
```bash
npx wrangler login
```
A browser window opens — click **Allow** to log Wrangler into your free Cloudflare account.

Now create the KV storage bucket:
```bash
npx wrangler kv namespace create DASHBOARD_KV
```
Wrangler will print something like:
```text
{ binding = "DASHBOARD_KV", id = "abc1234567890..." }
```
Copy that `id` string.

### 2.3 Update `wrangler.toml` with your city & KV ID
Open `cloudflare-worker/wrangler.toml` in any text editor and update:
- `id = "REPLACE_WITH_YOUR_KV_NAMESPACE_ID"` → paste the `id` from Step 2.2
- `TIMEZONE` → e.g. `"America/New_York"`, `"Europe/London"`, `"Asia/Kolkata"`, `"Europe/Berlin"`
- `CITY_NAME`, `LATITUDE`, `LONGITUDE` → used for free Open-Meteo weather (you can search `"latitude longitude of <your city>"`)

*(Optional)* Check `[triggers] crons` in `wrangler.toml` — by default it runs twice daily at 05:00 & 12:30 CET/CEST UTC equivalents.

### 2.4 Create a secret `API_TOKEN`
**Why:** This prevents anyone who discovers your Worker URL from reading your calendar or tasks.

Generate any random password/token (e.g., `openssl rand -hex 20` or any 32-character random string) and save it somewhere temporarily — you'll put the exact same token on your Kindle in Step 5.

```bash
npx wrangler secret put API_TOKEN
# Paste your random secret token and press Enter
```

---

## Step 3 — Connect Your Calendars (Google, Work/Outlook, Family)

All calendars are optional — add whichever ones you use!

### 3.1 Personal Calendar (`PERSONAL_ICS_URL` — Google Calendar)
1. Open [calendar.google.com](https://calendar.google.com) on a computer.
2. Hover over your calendar on the left → click **`⋮`** → **Settings and sharing**.
3. Scroll down to **Integrate calendar** → copy **Secret address in iCal format** (ends in `.ics`).
4. Save it as a Cloudflare secret:
   ```bash
   npx wrangler secret put PERSONAL_ICS_URL
   # Paste the .ics URL and press Enter
   ```

### 3.2 Work Calendar (`WORK_ICS_URL` — Outlook / Microsoft 365 / Work Google)
- **Outlook / M365 web:** Settings → **Calendar** → **Shared calendars** → Publish a calendar → select **Can view all details** → copy the **ICS** link.
- **Work Google Calendar:** Same as 3.1 (`Secret address in iCal format`).
- Save it:
  ```bash
  npx wrangler secret put WORK_ICS_URL
  # Paste your Work .ics URL and press Enter
  ```

### 3.3 Shared / Family Calendar (`FAMILY_ICS_URL` — Optional)
- If your Family calendar gives you a Secret iCal `.ics` link, simply run:
  ```bash
  npx wrangler secret put FAMILY_ICS_URL
  ```
- **What if Google hides the Secret `.ics` URL on a shared Family calendar?**
  Use our included helper script [`google-apps-script/family_calendar_ics.gs`](google-apps-script/family_calendar_ics.gs):
  1. Go to [script.google.com](https://script.google.com) → **New project**.
  2. Paste the contents of `google-apps-script/family_calendar_ics.gs`.
  3. Find your Family Calendar ID inside Google Calendar → *Settings and sharing* → **Integrate calendar** → **Calendar ID**.
  4. Replace `YOUR_FAMILY_CALENDAR_ID@group.calendar.google.com` and set `SECRET_KEY` to a random string.
  5. Click **Deploy → New deployment → Web app** (*Execute as: Me*, *Who has access: Anyone*).
  6. Copy the deployed Web App URL and add `?key=YOUR_SECRET_KEY` at the end, then save it as `FAMILY_ICS_URL`!

---

## Step 4 — Connect TickTick Tasks & Habits (Optional)

**Why:** Connects your Eisenhower Matrix (`Tasks` tab), `Mark Done` completion, `Habits` tab, and lockscreen `URGENT & IMPORTANT` + `HABITS: X/Y` summary.

### 4.1 Deploy the Worker first so you have your live URL
```bash
cd cloudflare-worker
npx wrangler deploy
```
Note the URL printed at the end, e.g.:
`https://kindle-desk-worker.<your-subdomain>.workers.dev`

### 4.2 Create a TickTick Developer App
1. Go to [developer.ticktick.com](https://developer.ticktick.com) and sign in with your TickTick account.
2. Click **Manage Apps** → **+ App Name** (e.g., `Kindle Desk`).
3. Set the **OAuth Redirect URL** to **exactly**:
   ```text
   https://kindle-desk-worker.<your-subdomain>.workers.dev/ticktick/callback
   ```
   *(Replace `<your-subdomain>` with your actual Workers URL from Step 4.1!)*
4. Copy your **Client ID** and **Client Secret**.

### 4.3 Add TickTick secrets & re-deploy
```bash
npx wrangler secret put TICKTICK_CLIENT_ID
npx wrangler secret put TICKTICK_CLIENT_SECRET
npx wrangler deploy
```

### 4.4 Authorize TickTick once in your browser
Open this URL in your browser (substituting your Worker URL and your `API_TOKEN` from Step 2.4):
```text
https://kindle-desk-worker.<your-subdomain>.workers.dev/ticktick/auth?token=YOUR_API_TOKEN
```
Log in to TickTick and click **Allow**. You should see:
> **TickTick connected to Kindle Desk!**

### 4.5 Verify your cloud sync works!
Test `/refresh` in your browser or Terminal:
```bash
curl "https://kindle-desk-worker.<your-subdomain>.workers.dev/refresh?token=YOUR_API_TOKEN"
```
You should see JSON containing `"ok": true`, `"weather"`, `"events"`, `"tasks"`, and `"habits"` with `"errors": []`.

---

## Step 5 — Install the Plugin on Your Kindle

1. Open `koreader-plugin/kindledesk.koplugin/local_config.lua` and fill in your two values:
   ```lua
   return {
       worker_url = "https://kindle-desk-worker.<your-subdomain>.workers.dev",
       api_token = "YOUR_API_TOKEN",
       sync_times = { "05:00", "12:30" },
       auto_manage_wifi = true,
       default_landscape = true,
       keep_screen_awake = false,
   }
   ```
2. Connect your Kindle via **USB**.
3. Copy the entire folder `koreader-plugin/kindledesk.koplugin` into:
   - **macOS:** `/Volumes/Kindle/koreader/plugins/kindledesk.koplugin`
   - **Windows:** `E:\koreader\plugins\kindledesk.koplugin` *(replace `E:` with your Kindle drive letter)*
4. *(Optional — One-Tap Home Shortcut)* Copy `scripts/Kindle Desk.sh` into `/Volumes/Kindle/documents/` (or `E:\documents\`) so **Kindle Desk** appears directly on your Kindle Home screen!
5. *(Recommended — Pre-seed offline cache)* Save the JSON output from Step 4.5 as `koreader/settings/kindledesk_cache.json` on the Kindle so it opens instantaneously on first boot even before turning Wi-Fi on.
6. Safely **Eject / Unmount** your Kindle from your computer before unplugging the USB cable.

---

## Step 6 — Using Kindle Desk

- **Launch:** Tap **Kindle Desk** from Home (or open **KOReader → Wrench Menu (Tools) → Kindle Desk → Open Kindle Desk**).
- **Normal Kindle reading:** Tap **`X`** in the top-right corner anytime to exit back to Kindle Home.
- **Navigation tabs:** Switch between **Today**, **Tomorrow**, **Week**, **Month**, **Tasks**, and **Habits**.
- **Refresh:** Tap **Refresh** (turns Wi-Fi on automatically if `auto_manage_wifi = true`, syncs, and updates the display).
- **Screensaver Mode (Battery Saver):** Press your Kindle's power button (or let it sleep). Instead of an idle lock image, your Kindle keeps your daily schedule, urgent tasks, and habit count cleanly displayed with zero screen backlight and Wi-Fi off.

---

## Troubleshooting

- **`HTTP 401` / Unauthorized on Refresh:** Double check that `api_token` in `local_config.lua` matches the `API_TOKEN` you set via `npx wrangler secret put API_TOKEN`. *(Note: if you previously saved wrong settings on Kindle, check or delete `koreader/settings/kindledesk.lua` so `local_config.lua` reloads.)*
- **TickTick shows "Not Connected":** Verify your Redirect URL at `developer.ticktick.com` ends cleanly with `/ticktick/callback` (exact HTTPS match), then visit `/ticktick/auth?token=YOUR_API_TOKEN` again.
- **Events or Tasks missing:** Run the `curl .../refresh?token=...` check in Step 4.5 from your computer and inspect the `"errors"` field in the JSON response.
- **Kindle Home shortcut opens KOReader file browser instead of jumping straight into Kindle Desk:** Check that `scripts/Kindle Desk.sh` matches your firmware's KUAL/KPM launch command (`kpm launch koreader`).

---

## Follow & Share Your Build

Made something cool with your Kindle? Tag **@techno_ravan**!
- **YouTube:** [youtube.com/@techno_ravan](https://www.youtube.com/@techno_ravan)
- **Instagram:** [instagram.com/techno_ravan](https://www.instagram.com/techno_ravan/)
- **TikTok:** [tiktok.com/@techno_ravan](https://www.tiktok.com/@techno_ravan)
