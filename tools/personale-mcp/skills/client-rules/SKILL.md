---
name: client-rules
description: Set up and improve the rules that split tracked time by client in Personale, and report time per client. Use when the user asks how much time a client or project took, wants to add, change, import or export client rules, or wants to know which time has no client yet.
---

# Client rules

Personale records the active window. A client rule says: when the app name, window title, page title or address contains a keyword, the time belongs to a client. Rules also apply to time that is already recorded.

## Set up rules

1. Call `list_client_rules` and `client_report` for the last 7 days.
2. Ask the user for the client names if you do not know them. Ask where the names appear, for example in a repository, chat channel, website or project name.
3. Read `unmatched` in the report. It lists the largest activities without a client. Suggest rules for the ones that clearly belong to a client.
4. Show the user the rules you want to add. Wait for a yes.
5. Call `save_client_rules`, then `client_report` again. Tell the user how much time has a client now and what is left.

Never guess a client from weak evidence. Leave that time unmatched and ask.

## Write good keywords

- Use the shortest text that only this client has, such as `acme`, `acme.com` or `acme-website`.
- A keyword matches whole words. `acme` matches `int-acme` and `acme.com`, but not `acmeology`. Capital letters do not matter.
- When several keywords match, the longest one wins.
- Set `app` only when a keyword is ambiguous. It takes an app name, an app id or a website domain.
- Use `project` to split one client into parts.
- Saving the same keyword for the same `app` moves it to the new client.
- Use a client such as `Personal` or `Internal` for time that no client pays for.

## Import and export

- Export: write the result of `list_client_rules` to the file the user names. Keep `client`, `project`, `keyword` and `app`.
- Import: read the user's file and pass its rules to `save_client_rules`.
- Client names are private. Never write them into a public repository.

## Report

- `client_report` counts active time only. Calls and meetings away from the computer are missing. Say so when the user compares the result with money.
- `percent` is the share of all active time in the range.

## Privacy

Use `set_title_recording` when the user does not want the titles of an app or website stored.

- For an app, call `day_summary` first and pass the `bundleId` from there. Pass the name only when there is no `bundleId`. If the app is not in the list, ask the user to open it once.
- For a website, pass its domain. This also stops the recording of all browser window titles, because they contain page titles. The browser extension still records the pages of other websites.
- It affects new activity only. Titles that are already stored stay.
