# Personale for Linux

A native app for the Personale server. C++ holds the network, settings and desktop code. Qt Quick draws the window.

```bash
bin/build    # build into build/
bin/test     # build, then drive the real window offscreen against a fake server
```

`personale app` builds, installs to `~/.local` and opens it. `personale-app clients` opens a page directly, so you can bind it to a key. A second start focuses the open window.

## Shortcuts

| Key | Action |
|---|---|
| Ctrl+K | Search pages, days and actions |
| Ctrl+1 to Ctrl+5 | Today, Activity, Clients, Focus, Insights |
| Ctrl+, | Settings |
| ← → | Day before, day after |
| T | Today |
| J K | Move in the list |
| Enter | Assign the selected row to a client |
| 1 to 9 | Assign it to a recent client |
| C, G | Choose a client, choose a category |
| / | Filter |
| Ctrl+Z | Undo the last change |
| Ctrl+Enter | Start or end a focus session |
| ? | All shortcuts |

## Design

The colors, spacing and icons follow `design-system/`. These points differ from the macOS app on purpose:

- **Today starts with the total, then clients.** The donut and the second website list repeated the same shares.
- **Corrections happen where the wrong time shows.** Rows have one menu for client, category and privacy. Each change has an undo.
- **A rule shows its effect first.** A number key saves the suggestion that matches the least time, so one key never claims a whole app.
- **Review is part of Activity.** Select a session to name it. The client field is gone there, because the client report uses rules only.
- **Settings has one page.** It has no fields that no code reads.
- **A stopped tracker or server shows a banner.** An error never looks like an empty day.
- **No header arrows, avatar or sound controls.** They have no function in the macOS app.

`Query` in `src/api.h` is the only way QML reads data. It returns the cached answer at once and then refreshes. Each successful write clears the cache and refreshes what is visible.

Inter is under the SIL Open Font License, and the Lucide icons are under the ISC License. Both license texts are in `assets/`.
