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
./personale install   # autostart backend + app at login, and the browser extension on Linux (optional)
./personale restore ~/personale-backups/<file>   # load a backup, the old database is kept
```

Run `./personale help` for the full subcommand list.

### Linux

The same commands work on Linux with Hyprland. You need Docker, Java 25 and Python 3. `./personale install` creates systemd user services and builds the browser extension, which needs Node.js 22.13 or newer. The server saves a backup to `~/personale-backups` every day and keeps the last 14, with a copy of the app settings.

The tracker follows the Hyprland event socket and stops counting after 3 minutes without input. Change that in the app settings. Other compositors need a window reader like `Hyprland` in `linux/personale_tracker.py`.

For the window in front the tracker records:

- The app and the window title. A clock or a percentage that runs in a title does not count as a new title.
- The site of a web app window, as its app name.
- The folder and the git repository name of a terminal or editor window, for example `acme-shop: ~/code/acme-shop`. It takes the working directory of the shells in the window from `/proc` at every look, so a `cd` counts at once. It never reads command line arguments. The only file it opens is the `.git` pointer of a linked worktree, so that a worktree counts as its main repository. It records a folder only when it is certain: all shells of the terminal work in the same folder, or the title contains the whole path of one of them, like `~/code/acme-shop`. For an editor the title must contain the path. In `tmux` it takes the folder of the pane that the window shows, if the usual tmux server of the user knows it. It does not see folders inside `zellij` or `screen`, and it records none when a drive does not answer in half a second.

A private window of a browser counts without its title and without its site. With `"privateWindows": "skip"` in the settings file it is not recorded at all.

- The Firefox family adds words like "Private Browsing" after its name in the title. The tracker sees that in every window. Mullvad Browser is private all the time and does not say so in the title, so its windows count as normal ones.
- Edge writes “[InPrivate]” in the title of its private windows. Chromium and Brave give a private window the title of a normal one, except on its first tab, for example "New Private Tab". The tracker remembers this window until it closes. It does not recognize a private window that opens with a page at once ("Open link in private window"), one that was open before the tracker started, or a browser in a language whose name for this tab it does not know. It knows English, German, French, Spanish, Dutch, Polish and Portuguese. Ignore the browser in the settings if that is not enough.

An app that is ignored in the settings is not read at all. When titles of an app are off, the server stores neither title nor folder. Folders never go to Anthropic.

Time ends at the last input. A call or a video that keeps the screen on counts until it ends. The tracker reports the part of it without any input, and after 20 minutes the review asks once if you were there or if it was a break. Until you answer it counts. Time also ends when the computer sleeps or the screen is locked, also while a video plays. A pause of 3 to 10 minutes at the computer never counts by itself. The review collects those of a day in one question, but only pauses that began and ended with missing input. A lock, sleep, a stopped tracker and work on another device are never in it, and pauses from before this was recorded are not either. The tracker notes every 30 seconds that it is alive. After a crash or a power cut the last session ends at this note, and never after the next recorded event. When one window begins inside the stored time of another, only the later one counts, so no minute counts twice. Only one tracker sends at a time, a second one waits.

The tracker sends no notification until you turn one on in the app settings. There are two, and neither names a client, a window or a page:

- After time away of the length you choose, one question asks if it was work. Sleep and a change of the clock do not count for this length.
- After the hour you choose, one reminder a day tells how much time has no client, if it is at least 15 minutes. The day starts at the day start hour. A restart does not repeat it, and it opens the day it is about.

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
- A single action has no length. It is a point in the log of the day at once, and never minutes. When the next action comes soon enough, the time between them counts.
- It stores the project and thread names and the id of the thread, never the prompts. The id of a local T3 Code window comes from the same database, if only one thread has that name. It opens the T3 Code database read-only.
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

For projects and threads of T3 Code, whose window title is `project / thread`:

- A rule with the scope `project` gives a whole project or folder to one client, or to `Internal` for work that is not client work. The keyword is the whole name of a T3 Code project, or the end of the path of a folder. It wins against words.
- A shared project never belongs to one client. It is shared when no client has nine tenths of its time with a client, when it has a common name like `work` or `code`, or when you say so. There only the thread decides.
- When a rule found the client of a thread once, the thread keeps it under every other title, as long as all its titles that match name the same client. A rule with the scope `thread` and the id of the thread as its keyword wins against everything except exact time.
- When a thread changes its topic for a while, give the exact time to the other client.

A keyword also matches a part of a CamelCase name, so `telegram` finds `TelegramDesktop`, if no whole word matches. When the names of two clients stand in one title, nobody gets the time, and both are offered. A longer keyword wins only over a shorter one inside it, like `acme-shop` over `acme`. In the folders around a project the longer keyword wins. A word of 6 letters or more that differs in one letter is only a suggestion.

The preview of a rule lists the folders that it would take. It can show only recorded time, and time from before folders were recorded has none.

Time in Personale itself is not client work, on every day, also in the past. A rule, an exact time, a focus session and "I work for this client now" win against that.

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

Keywords match whole words, and the longest match wins. Of two rules with the same length, the one with an `app` wins. Set `app` to an app name, app id or website domain to limit a rule. With the scope `never`, the client `Internal` and the same name as `keyword` and `app`, the whole app or website is never client work, whatever its titles say. Without the scope such a rule counts only when no longer keyword matches. With the scope `fallback` a rule counts only when no other rule matches and no word is one letter away from the name of a client. Use it for the name of your own agency, which is in the titles of client work too. The macOS app records a title only when you switch apps, so changes inside one app are split by client only on Linux and in the browser.

## Browser Extension

Breaks down browser time by website (e.g. GitHub = Code, YouTube = Media) instead of just "Chrome."

On Linux `./personale install` and the first `./personale app` build it into `~/.local/share/personale/extension`. This needs Node.js 22.13 or newer, but no `npm install` and no network. Without Node.js everything else is installed, and a message says what is missing. After an update run `./personale install` again and reload the extension in the browser.

On macOS, or for another folder, build it yourself:

```bash
node extension/build.mjs ~/personale-extension
```

Then load it in Brave, Chrome, Chromium or Edge. In the Linux app, "Get started" and Settings, System have a button for the page and one for the folder.
1. Go to `chrome://extensions`
2. Enable **Developer mode**
3. Click **Load unpacked** → select the folder. It is hidden in the file dialog, so paste its path with `Ctrl+L`
4. The extension options page lets you configure the server URL and excluded domains

A page counts only for windows of the browser that reported it, and it ends when the focus leaves that browser profile. Brave and Edge have their own names, every other browser of the Chromium family reports as `chrome`. An extension from before version 1.1.0 calls Brave `chrome` too, so reload it. Load the extension in each browser and each profile that you use. The extension does not run in private windows.

`node --test extension/test.mjs` tests the extension without a browser.

## Settings

When the server does not answer, the Linux tracker keeps unsent events in `~/.local/state/personale/unsent.jsonl` and sends them later. An event goes to `unsent.jsonl.refused` in the same folder, one line per event, only when the server stores a later one and still refuses this one: at once for a bad request, else after 10 minutes. The end of a window whose start was refused goes with it. An empty file `unsent.jsonl.retry` makes the tracker send the refused events again, before all others. The browser extension drops an event that the server calls a bad request.

On Linux the app, the tracker and the bar widget share `~/.config/personale/settings.json`. Only the app uses `serverUrl`, which wins over `PERSONALE_BASE_URL`; the tracker uses `PERSONALE_BASE_URL` and the widget has its own address setting. A value in this file wins over the environment variables `PERSONALE_IDLE_SECONDS` and `PERSONALE_REMOTE_GAP_MINUTES`.

The macOS app has a settings page (gear icon in sidebar):
- **Server URL** — default `http://localhost:8696`
- **Work day** — configure start hour, end hour, and daily target
- **Idle thresholds** — per-category (Code: 180s, Media: 60s, etc.)
- **Launch at login** — toggle

## API

The backend listens on 127.0.0.1 only, because the API has no login. Set `PERSONALE_BIND_ADDRESS` to change that.

- `POST /api/events` — Record an app switch. `enrichedContext` is the project folder. `maxSeconds` (300 to 14400) is the longest time until the next event: a session that gets longer had a tracker that stopped, and ends at the last new title, or else at its start. A later event that knows the end corrects this. `threadId` is the id of the T3 Code thread. With `privateWindow` the server stores no title and shows no site. The same event sent twice counts once.
- `POST /api/events/close` — Close the active session (sleep/idle). With `bundleId` and `sessionStartedAt` the time can be before the session: then tracked time after it is taken back. A session that the server does not know is a bad request. Without them the end of a session with `maxSeconds` is not known, so it ends at `aliveAt`, when the tracker was last seen, or at the last new title.
- `POST /api/events/no-input` — `startedAt` and `endedAt` of recorded time in which nobody touched the computer. The same start sent again makes it longer.
- `POST /api/events/idle` — Record time away. It fills only the parts that no other time away covers. `cause` is `input` when nothing but missing input ended the work.
- `GET /api/tracking/state` — `lastEventAt`, `trackerSilentSeconds` and `openSession`. The Linux tracker sends something at least every 4 minutes and a few seconds, also while nobody uses the computer. Remote T3 Code work can be silent for longer. The silence counts from the start of the server at the earliest. `lastEventAt` and `trackerSilentSeconds` are null when no event was ever stored.
- `GET /api/live` — A stream of server-sent events for an open app. `event: change` with `data: {"at":"<time>"}` says that what is recorded now has changed: a window, a title, a page, time away, work or focus, or a rule or block. It comes at most once per second and names nothing. A comment line every 25 seconds keeps the connection open.
- `POST /api/events/browser` — Record a browser tab change. An empty `domain` says that the browser shows a page that is not reported. With `ended` the focus left the browser, which ends the page of the same `profile`, a random name of the browser profile. `version` is the version of the extension. The website of a page counts until the next event or another window, and only in windows of the same `browser`. `unknown` fits every browser.
- `POST /api/events/title` — Record a title change inside the active app, with `threadId` as above
- `GET /api/clients/rules` — List client rules
- `POST /api/clients/rules` — Add or change client rules (a list). `scope` is `project`, `thread`, `never` or `fallback`, or absent for words. It answers 409 for a shared project. Send the `dayStartHour` of the preview as a query parameter, here and in `PUT`.
- `POST /api/clients/rules/preview` — How much time a rule would add, from which clients, and in which `folders`. `lostSeconds` is time that loses its client. `tie` has the time and the rules of other clients that match too. `shared` says why a project cannot belong to one client. `conflict` is the saved rule that makes the server refuse this one, for example a rule for the whole project with this name of another client. It saves nothing.
- `GET /api/clients/rules/use?today=` — Each rule with the time in the last 30 days that it decided, `lastMatch` in the last 90 days, `stale` if there was none, and `tie` with the time in the last 30 days that nobody got because rules of other clients match too. Time that was given to another client by hand is no match
- `GET /api/clients/rules/test?text=&app=` — Which rule wins for a title, folder or address, and `why`, with the `choices` or the `others` that lose
- `POST /api/clients/rules/offer` — After blocks were given to a client: a rule for this work, if the same folder, project, thread, site or title went to this client by hand on at least 3 of the last 60 days, or null. It is null when another client has any of it or when the rule would take time from another client. `PUT /api/clients/rules/offer/refused` stores or clears that the owner does not want it.
- `PUT /api/clients/rules/{id}` — Replace a client rule. It answers 409 if another rule has the same keyword and app. A rule keeps its scope, but `never` can come and go: send it to keep it.
- `DELETE /api/clients/rules/{id}` — Delete a client rule
- `PUT /api/clients/blocks` — Give exact time ranges to a client, against the rules. A range without a client clears it. It returns the ranges it replaced, for undo.
- `POST /api/clients/blocks/preview` — For one range with a client: its recorded `seconds`, the `conflicts` that belong to other clients now with the `reason`, and `apart`, the blocks that leave these parts alone. Send `apart` to `PUT /api/clients/blocks` to keep them, or the whole range to take them.
- `GET /api/clients/places?from=&to=` — T3 Code projects and folders with their time and clients. `state` is `mapped`, `shared` (`why`: `owner`, `name` or `clients`) or `open`.
- `PUT /api/clients/places` — Say that a project or folder is `shared` or not, or null to let the recorded work decide. It returns the value before, for undo.
- `PUT /api/clients/breaks/{id}` — Turn a break, or a part of it, into offline work. Without a title it is a break again. It returns the replaced blocks.
- `PUT /api/clients/name` — Rename a client
- `GET /api/clients/log?date=` — Everything recorded on a day, with the client and the `reason` of each entry, or a `suggestion`, `place`, `threadId` and `choices` as in the report. An entry with `point` is one action without a measured time: `seconds` is 0. `POST /api/clients/entries` turns it into a range
- `GET /api/clients/no-input?from=&to=` — The times without input, with the longest activity and its client. `review` is true for at least 20 minutes that the owner did not answer yet. `PUT /api/clients/no-input/{id}` takes `answer`: `there`, `break` or null, and returns the answer before, for undo. A break is excluded time, without the parts that were excluded before. In the log each entry has its parts as `noInput`
- `GET /api/clients/pauses?from=&to=` — One entry per day with short pauses that nobody answered, without those between work that is not for a client: `count`, `seconds` and `parts`. A part has the work `before` and `after`, and a `client` when both have the same client and project. `PUT` takes a list of `id` and `answer`: `work` with a `client` counts the pause, `break` leaves it, null asks again. It is all or nothing. The answer is the list that takes the change back when it is sent
- `GET /api/clients/activities?client=&from=&to=` — The activities of a client and the rule that matched each one
- `GET /api/clients/days?from=&to=` — Time per day and client
- `GET /api/clients/apps?from=&to=` — Time per app and website, with its category
- `PUT /api/tracking-rules/browsers` — Stop or start the storage of pages from one browser (`brave`, `chrome` or `edge`)
- `PUT /api/categories/assignments` — Set the category of apps and websites
- `GET /api/clients/report?from=&to=` — Time per client, and the largest activities without a client. `folder` is the shortest name of the repository that is a keyword for no other recorded folder, like `acme-shop` or `acme/website`, or else the path of the folder. `suggestion` is the client that got the same repository, folder, title, title words or website in the last 60 days, with its days and seconds. It is there only when this client got at least 15 minutes and half of that time, and nine tenths of what has a client. Title words, T3 Code projects and folders that are no repository also need two days, and a word needs two titles. In a shared folder the thread, the title and its words can name the client too, if they did on two days in this folder. `almost “word”` names a rule whose word differs in one letter. `place` is the T3 Code project or folder, and if it is `shared`. `choices` are the rules of several clients that match. For one day, `openDays` says on how many of the last 14 days the same work had no client, if there are at least 5.
- `GET /api/clients/search?text=&from=&to=` — Recorded activities that contain all words, with the last day of each
- `GET /api/clients/current` — What is recorded now, in which `folder`, `since` when, for which client, the `reason` (`rule` with its keyword, `project`, `thread`, `block`, `focus`, `work`, or `personale` for Personale itself), and the running work for a client. For `focus` and `work` the client gets the time when the session or the work ends, so `client` is still empty.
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
- `GET /api/clients/names/suggestions?from=&to=` — Folders, repositories and projects with time that has no client, as names for new clients. In `~/clients/acme/website` the name is `acme`
- `POST /api/clients/entries` — Add time that no device recorded. It fills only free time and cuts a break only there. `POST /api/clients/entries/undo` takes the answer back.
- `PUT /api/clients/entries/{id}` — Change the text, time or client of added time. `DELETE` removes it, and a break that it had replaced comes back. `POST /api/clients/entries/undo` takes both answers back.
- `POST /api/clients/exclusions` — Leave recorded time out of all totals. `GET /api/clients/exclusions/preview?from=&to=` shows the effect first, `DELETE /api/clients/exclusions/{id}` brings the time back.
- `GET /api/clients/profiles` — Hourly rate, rates per project, currency, tax, days to pay, text and layout of invoices, hours per month, billing address and archive state. `PUT` changes one.
- `POST /api/pomodoro/start` — Start a focus session, with `goal`, `targetSeconds` and `client`. It answers 409 while one runs.
- `POST /api/pomodoro/{id}/end?discard=` — End a session. Its client gets the open time. `discard=true` gives nothing. On a session that has ended, `discard=true` clears the given time that still belongs to its client. Work for a client that ran at that time gets the time of a discarded session.
- `GET /api/pomodoro/active` — The running focus session, whatever day it started on, or null. The server ends a session when its time is over and gives its open time to its client.
- `GET /api/pomodoro?date=&from=` — The focus sessions of a day, the newest first. With `from` those of all days from `from` to `date`, the oldest first
- `POST /api/pomodoro/{id}/extend?minutes=` — Make the running focus session longer
- `GET /api/events/browsers` — The last page of each browser extension. Empty when no extension was ever connected. `old` is true while the last page comes from an extension that sends no version, so it must be reloaded
- `GET /api/backup` — The last backup. `POST` makes one now.
- `GET /api/stats/today` — Today's time-per-app stats
- `GET /api/stats/day?date=` — Stats for a specific day
- `GET /api/stats/timeline?date=` — Merged session blocks
- `GET /api/stats/sessions?date=` — The sessions of a day. `work` says what a session was about: the client with the most time in it, its longest project there, and the window with the longest title that says something. Unassigned time counts like a client: when it has the most, there is no `client`, but the longest work with a `place` (folder or project) or a title that says something, else only the app. The name of the app, a single word without a separator like `htop`, or a path says nothing
- `GET /api/stats/categories?date=` — Time by category (enriched with browser data)
- `GET /api/stats/range?from=&to=` — Per-day breakdown over a date range
- `GET /api/stats/range/summary?from=&to=` — Aggregate stats for a range
- `GET /api/health` — Server health check
