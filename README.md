# Personale

A local-first productivity tracker for macOS and Linux. It records which applications you use and for how long. The data is stored on your machine. AI summaries are optional: with an Anthropic key set, app names and window titles go to Anthropic to write them.

## Components

- **personal/** — Swift macOS app (menu bar + dashboard window)
- **server/** — Java Spring Boot backend with PostgreSQL
- **extension/** — Chrome/Brave browser extension for per-site tracking
- **linux/** — Linux tracker for Hyprland (Python standard library)
- **tools/personale-mcp/** — Claude Code plugin and MCP server

## Quick Start

```bash
./personale setup     # one-time: deps check + secret-scan git hooks
./personale up        # start Postgres + backend + open the app (builds if stale)
./personale status    # see what's running
./personale install   # autostart backend + app at login (optional)
```

Run `./personale help` for the full subcommand list.

### Linux

The same commands work on Linux with Hyprland. You need Docker, Java 25 and Python 3. `./personale install` creates systemd user services.

The tracker checks the active window every 2 seconds and stops counting after 3 minutes without input. Set `PERSONALE_IDLE_SECONDS` to change that. Other compositors need a window reader like `Hyprland` in `linux/personale_tracker.py`.

If port 5432 is in use, set `PERSONALE_DB_PORT` before you start.

On [Omarchy](https://omarchy.org), `./personale install` also adds a bar widget. It shows the tracked time today. Click it for the time per client.

#### Work from another device with T3 Code

If you use [T3 Code](https://github.com/pingdotgg/t3code) on this machine from another computer or a phone, the tracker counts that work too. You do not need Personale on the other device.

- It looks only while nobody uses this machine, so no minute counts twice.
- It uses the times when you open a thread or send a prompt. Agent activity does not count.
- Time between two of these actions counts when it is at most 10 minutes. Set `PERSONALE_REMOTE_GAP_MINUTES` to change that.
- It stores the project and thread names, never the prompts. It opens the T3 Code database read-only.
- Set `PERSONALE_T3CODE_DB=/dev/null/off` to turn it off.

### Manual (no script)

```bash
cd server && docker compose up -d              # Postgres
./gradlew --no-daemon bootRun                  # backend on :8696
open ../personal/personal.xcodeproj            # Xcode → Cmd+R
```

## Time per client

A client rule says: when the app name, window title, page title or address contains a keyword, the time belongs to a client. Rules also apply to time that is already recorded, and they stay in your local database.

### With Claude Code

You need [uv](https://docs.astral.sh/uv/).

```
/plugin install personale --marketplace maybeabhinav/personale
```

Then ask, for example:

- "Set up my client rules. My clients are Acme and Globex."
- "How much time did Acme take this month?"
- "Which time has no client yet?"
- "Do not record the titles of my chat app."

### With the API

```bash
curl -X POST localhost:8696/api/clients/rules -H 'Content-Type: application/json' \
  -d '[{"client": "Acme", "keyword": "acme"}, {"client": "Globex", "project": "API", "keyword": "globex-api"}]'
curl 'localhost:8696/api/clients/report?from=2026-01-01&to=2026-01-31'
```

Keywords match whole words, and the longest match wins. Set `app` to an app name, app id or website domain to limit a rule. The macOS app records a title only when you switch apps, so changes inside one app are split by client only on Linux and in the browser.

## Browser Extension

Breaks down browser time by website (e.g. GitHub = Code, YouTube = Media) instead of just "Chrome."

```bash
cd extension && npm install && npx tsc
```

Then load in Chrome/Brave:
1. Go to `chrome://extensions` (or `brave://extensions`)
2. Enable **Developer mode**
3. Click **Load unpacked** → select the `extension/` folder
4. The extension options page lets you configure the server URL and excluded domains

## Settings

The macOS app has a settings page (gear icon in sidebar):
- **Server URL** — default `http://localhost:8696`
- **Work day** — configure start hour, end hour, and daily target
- **Idle thresholds** — per-category (Code: 180s, Media: 60s, etc.)
- **Launch at login** — toggle

## API

The backend listens on 127.0.0.1 only, because the API has no login. Set `PERSONALE_BIND_ADDRESS` to change that.

- `POST /api/events` — Record an app switch
- `POST /api/events/close` — Close the active session (sleep/idle)
- `POST /api/events/browser` — Record a browser tab change
- `POST /api/events/title` — Record a title change inside the active app
- `GET /api/clients/rules` — List client rules
- `POST /api/clients/rules` — Add or change client rules (a list)
- `DELETE /api/clients/rules/{id}` — Delete a client rule
- `GET /api/clients/report?from=&to=` — Time per client, and the largest activities without a client
- `GET /api/stats/today` — Today's time-per-app stats
- `GET /api/stats/day?date=` — Stats for a specific day
- `GET /api/stats/timeline?date=` — Merged session blocks
- `GET /api/stats/categories?date=` — Time by category (enriched with browser data)
- `GET /api/stats/range?from=&to=` — Per-day breakdown over a date range
- `GET /api/stats/range/summary?from=&to=` — Aggregate stats for a range
- `GET /api/health` — Server health check
