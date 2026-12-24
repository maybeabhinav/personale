# Personale

A local-first productivity tracker for macOS and Linux. It records which applications you use and for how long. The data is stored on your machine. AI summaries are optional: with an Anthropic key set, app names and window titles go to Anthropic to write them.

## Components

- **personal/** — Swift macOS app (menu bar + dashboard window)
- **server/** — Java Spring Boot backend with PostgreSQL
- **extension/** — Chrome/Brave browser extension for per-site tracking
- **linux/** — Linux tracker for Hyprland (Python standard library)
- **linux/app/** — Linux app (C++ and Qt Quick)
- **tools/personale-mcp/** — Claude Code plugin and MCP server

## Quick Start

```bash
./personale setup     # one-time: deps check + secret-scan git hooks
./personale up        # start Postgres + backend + the macOS app or the Linux tracker
./personale app       # open the app window (builds and installs it if stale)
./personale status    # see what's running
./personale install   # autostart backend + app at login (optional)
./personale restore ~/personale-backups/<file>   # load a backup, the old database is kept
```

Run `./personale help` for the full subcommand list.

### Linux

The same commands work on Linux with Hyprland. You need Docker, Java 25 and Python 3. `./personale install` creates systemd user services. The server saves a backup to `~/personale-backups` every day and keeps the last 14, with a copy of the app settings.

The tracker follows the Hyprland event socket and stops counting after 3 minutes without input. Change that in the app settings. Other compositors need a window reader like `Hyprland` in `linux/personale_tracker.py`.

For the window in front the tracker records:

- The app and the window title. A clock or a percentage that runs in a title does not count as a new title.
- The site of a web app window, as its app name.
- The folder and the git repository name of a terminal or editor window, for example `acme-shop: ~/code/acme-shop`. It takes the working directory of the shells in the window from `/proc` at every look, so a `cd` counts at once. It never reads command line arguments or file contents. It records a folder only when it is certain: all shells of the terminal work in the same folder, or the title contains the whole path of one of them, like `~/code/acme-shop`. For an editor the title must contain the path. It does not see folders inside `tmux`, `zellij` or `screen`, and it records none when a drive does not answer in half a second.

An app that is ignored in the settings is not read at all. When titles of an app are off, the server stores neither title nor folder. Folders never go to Anthropic.

Time ends at the last input. A call or a video that keeps the screen on counts until it ends. Time also ends when the computer sleeps. After a crash of the tracker or a power cut nobody knows the exact end, so the last session ends at most 5 minutes after its start. The tracker reports an unchanged window every 4 minutes, so this adds at most 5 minutes. For work on another device it can also lose some minutes. Only one tracker sends at a time, a second one waits.

#### Linux app

```bash
sudo pacman -S --needed base-devel cmake qt6-base qt6-declarative qt6-svg qt6-wayland
./personale app
```

The first start builds the app and adds it to the launcher. It shows today, all activity, time per client, a focus timer, insights and the settings. Press `Ctrl+K` to search and `?` for all shortcuts. See [linux/app/README.md](linux/app/README.md).

If port 5432 is in use, set `PERSONALE_DB_PORT` before you start.

On [Omarchy](https://omarchy.org), `./personale install` also adds a bar widget. It shows the tracked time today, the countdown of a focus session, the client you work for now, or that tracking is paused. Click it for the current client and the time per client. There you can also pause or resume tracking, start or end a focus session, choose the client you work for until you stop, and open the review when time today has no client.

#### Work from another device with T3 Code

If you use [T3 Code](https://github.com/pingdotgg/t3code) on this machine from another computer or a phone, the tracker counts that work too. You do not need Personale on the other device.

- It counts only while this machine is idle, so no minute counts twice. While a call or a video runs here without input, this machine counts, and a prompt from your phone changes nothing.
- It uses the times when you open a thread or send a prompt. Agent activity does not count.
- Time between two of these actions counts when it is at most 10 minutes. You can change that in the app settings.
- It stores the project and thread names, never the prompts. It opens the T3 Code database read-only.
- Turn it off in the app settings, or with `PERSONALE_T3CODE_DB=/dev/null/off`.

### Manual (no script)

```bash
cd server && docker compose up -d              # Postgres
./gradlew --no-daemon bootRun                  # backend on :8696
open ../personal/personal.xcodeproj            # Xcode → Cmd+R
```

## Time per client

A client rule says: when the app name, window title, page title, address, project folder or repository name contains a keyword, the time belongs to a client. Rules also apply to time that is already recorded, and they stay in your local database.

For the folder of a terminal or editor window:

- The keyword `acme-shop` matches a terminal in `~/code/acme-shop` whatever its title is.
- The other folders of the path count too, so `acme` matches `~/clients/acme/website`. A match in the title or in the name of the project wins against a match in the folders around it.
- Common folder names around a project match nothing: your user name, `home`, `users`, `user`, `documents`, `desktop`, `code`, `dev`, `git`, `repos`, `projects`, `src`, `source`, `work`, `workspace`, `workspaces`, `worktrees`, `apps`, `clients` and `sites`. A rule `code` does not take every terminal.
- A keyword with a slash is a part of the path: `acme/website` matches `~/clients/acme/website` and not `~/clients/globex/website`.

The preview of a rule lists the folders that it would take. It can show only recorded time, and time from before folders were recorded has none.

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

When the server does not answer, the Linux tracker keeps unsent events in `~/.local/state/personale/unsent.jsonl` and sends them later.

On Linux the app, the tracker and the bar widget share `~/.config/personale/settings.json`. Only the app uses `serverUrl`, which wins over `PERSONALE_BASE_URL`; the tracker uses `PERSONALE_BASE_URL` and the widget has its own address setting. A value in this file wins over the environment variables `PERSONALE_IDLE_SECONDS` and `PERSONALE_REMOTE_GAP_MINUTES`.

The macOS app has a settings page (gear icon in sidebar):
- **Server URL** — default `http://localhost:8696`
- **Work day** — configure start hour, end hour, and daily target
- **Idle thresholds** — per-category (Code: 180s, Media: 60s, etc.)
- **Launch at login** — toggle

## API

The backend listens on 127.0.0.1 only, because the API has no login. Set `PERSONALE_BIND_ADDRESS` to change that.

- `POST /api/events` — Record an app switch. `enrichedContext` is the project folder. `maxSeconds` (300 to 14400) is the longest time until the next event: a session that gets longer had a tracker that stopped, and ends 5 minutes after its start. A later event that knows the exact end corrects this. The same event sent twice counts once.
- `POST /api/events/close` — Close the active session (sleep/idle). With `bundleId` and `sessionStartedAt` the time can be before the session: then tracked time after it is taken back. Without them the end of a session with `maxSeconds` is not known, so it ends at most 5 minutes after its start.
- `POST /api/events/idle` — Record time away. It fills only the parts that no other time away covers.
- `GET /api/tracking/state` — `lastEventAt`, `trackerSilentSeconds` and `openSession`. The Linux tracker sends something at least every 4 minutes and a few seconds, also while nobody uses the computer. Remote T3 Code work can be silent for longer. The silence counts from the start of the server at the earliest. `lastEventAt` and `trackerSilentSeconds` are null when no event was ever stored.
- `POST /api/events/browser` — Record a browser tab change
- `POST /api/events/title` — Record a title change inside the active app
- `GET /api/clients/rules` — List client rules
- `POST /api/clients/rules` — Add or change client rules (a list)
- `POST /api/clients/rules/preview` — How much time a rule would add, from which clients, and in which `folders`. It saves nothing.
- `PUT /api/clients/rules/{id}` — Replace a client rule. It answers 409 if another rule has the same keyword and app.
- `DELETE /api/clients/rules/{id}` — Delete a client rule
- `PUT /api/clients/blocks` — Give exact time ranges to a client, against the rules. A range without a client clears it. It returns the ranges it replaced, for undo.
- `PUT /api/clients/breaks/{id}` — Turn a break, or a part of it, into offline work. Without a title it is a break again. It returns the replaced blocks.
- `PUT /api/clients/name` — Rename a client
- `GET /api/clients/log?date=` — Everything recorded on a day, with the client of each entry, or a `suggestion` as in the report
- `GET /api/clients/activities?client=&from=&to=` — The activities of a client and the rule that matched each one
- `GET /api/clients/days?from=&to=` — Time per day and client
- `GET /api/clients/apps?from=&to=` — Time per app and website, with its category
- `PUT /api/tracking-rules/browsers` — Stop or start the storage of pages from one browser (`brave`, `chrome` or `edge`)
- `PUT /api/categories/assignments` — Set the category of apps and websites
- `GET /api/clients/report?from=&to=` — Time per client, and the largest activities without a client. `folder` is the shortest name of the repository that is a keyword for no other recorded folder, like `acme-shop` or `acme/website`, or else the path of the folder. `suggestion` is the client that got the same repository, folder, title, title words or website in the last 60 days, with its days and seconds. It is there only when this client got at least 15 minutes and half of that time, and nine tenths of what has a client. Title words and folders that are no repository also need two days.
- `GET /api/clients/search?text=&from=&to=` — Recorded activities that contain all words, with the last day of each
- `GET /api/clients/current` — What is recorded now, in which `folder`, `since` when, for which client, the `reason` (`rule` with its keyword, `block`, `focus` or `work`), and the running work for a client. For `focus` and `work` the client gets the time when the session or the work ends, so `client` is still empty.
- `GET /api/clients/work` — "I work for this client now", or null. `POST` starts it and ends a running one. `DELETE` ends it: time that no rule and no block gives to a client goes to this client, and the answer has the ranges. It ends by itself at the next day start.
- `GET /api/clients/work/last` — The work that ended last, with the time it gave, or null. `POST /api/clients/work/{id}/undo` clears the given time that still belongs to that client. `POST /api/clients/work/{id}/resume` makes ended work run again from its start, or answers 409 while other work runs.
- `GET /api/clients/projects` — Each client and project known from rules, exact times, rates and descriptions
- `GET /api/clients/timesheet?client=&from=&to=` — Time per day and project, with descriptions
- `GET /api/clients/timesheet/day?date=` — What each client got on one day, with descriptions
- `GET /api/clients/statement?client=&from=&to=` — Hours, amounts, tax and total of a client. The timesheet, the invoice and the exports use these numbers. `layout=day|project|line` groups the invoice lines without a change of the sums. `POST` takes the same fields as JSON, and `items` for fixed prices, expenses and discounts. For exactly the period of an invoice it answers the items and sums of that invoice.
- `GET /api/clients/billing?from=&to=` — One row per client and project and one entry per client with its amount, billed period and invoice, and the totals per currency as they are invoiced
- `GET /api/clients/billing/months?count=&today=` — The last completed months that still have open amounts or open time
- `GET /api/settings/billing` — If billing is on, `{"enabled":false}` at first. `PUT` changes it. While it is off, a billed period blocks and changes nothing outside the billing endpoints. It stays stored and counts again when billing is on.
- `GET /api/clients/billed` — Billed periods. `POST` fixes the hours of a client in a period, `DELETE /api/clients/billed/{id}` reopens it, or answers 409 while an invoice holds it, and `POST /api/clients/billed/{id}/restore` fixes the same hours again. Both can hold one project.
- `PUT /api/clients/timesheet/note` — Replace the description of one day and project
- `GET /api/invoices?today=` — Invoices with their state (open, overdue, paid or canceled) and items. `POST` creates one and fixes its hours, and answers 409 if the amounts differ from the statement, `PUT /api/invoices/{id}` marks it as paid or canceled, `DELETE /api/invoices/{id}` takes a new one back, `GET /api/invoices/{id}/page` returns the printed page.
- `GET /api/invoices/summary?today=` — Open and overdue amounts per currency
- `GET /api/clients/names` — All known clients
- `POST /api/clients/entries` — Add time that no device recorded. It fills only free time and cuts a break only there. `POST /api/clients/entries/undo` takes the answer back.
- `PUT /api/clients/entries/{id}` — Change the text, time or client of added time. `DELETE` removes it, and a break that it had replaced comes back. `POST /api/clients/entries/undo` takes both answers back.
- `POST /api/clients/exclusions` — Leave recorded time out of all totals. `GET /api/clients/exclusions/preview?from=&to=` shows the effect first, `DELETE /api/clients/exclusions/{id}` brings the time back.
- `GET /api/clients/profiles` — Hourly rate, rates per project, currency, tax, days to pay, text and layout of invoices, hours per month, billing address and archive state. `PUT` changes one.
- `POST /api/pomodoro/start` — Start a focus session, with `goal`, `targetSeconds` and `client`. It answers 409 while one runs.
- `POST /api/pomodoro/{id}/end?discard=` — End a session. Its client gets the open time. `discard=true` gives nothing. On a session that has ended, `discard=true` clears the given time that still belongs to its client. Work for a client that ran at that time gets the time of a discarded session.
- `GET /api/pomodoro/active` — The running focus session, whatever day it started on, or null. The server ends a session when its time is over and gives its open time to its client.
- `POST /api/pomodoro/{id}/extend?minutes=` — Make the running focus session longer
- `GET /api/events/browsers` — The last page of each browser extension
- `GET /api/backup` — The last backup. `POST` makes one now.
- `GET /api/stats/today` — Today's time-per-app stats
- `GET /api/stats/day?date=` — Stats for a specific day
- `GET /api/stats/timeline?date=` — Merged session blocks
- `GET /api/stats/categories?date=` — Time by category (enriched with browser data)
- `GET /api/stats/range?from=&to=` — Per-day breakdown over a date range
- `GET /api/stats/range/summary?from=&to=` — Aggregate stats for a range
- `GET /api/health` — Server health check
