# Personale for Linux

A native app for the Personale server. C++ holds the network, settings and desktop code. Qt Quick draws the window.

```bash
bin/build    # build into build/
bin/test     # build, lint, then drive the real window offscreen against a fake server
bin/test-real [test_name...]    # drive the app against real servers and throwaway databases, all cases in 3 workers, needs Docker and pdftotext
qmlformat -i qml/*.qml    # format, settings are in .qmlformat.ini
```

`personale app` builds, installs to `~/.local` and opens it. `personale-app clients` opens a page directly, so you can bind it to a key. `personale-app review:2026-12-23` opens the review of that day. A second start focuses the open window.

## Shortcuts

| Key | Action |
|---|---|
| Ctrl+K | Search clients, pages, dates, actions and the recorded time of 12 months |
| Ctrl+1 to Ctrl+5 | Today, Activity, Clients, Focus, Insights |
| Ctrl+, | Settings |
| ← →, [ ] | Earlier, later: a day, or the period on screen |
| T | Today, or the period that holds it |
| J K, ↓ ↑ | Move in the list |
| Enter | Take the suggested client of the selected row for the shown time. Without a suggestion, open the choices for the row, say what you did while away, say how long a single action took, or restore excluded time |
| 1 to 9 | Assign it to client 1 to 9. On a day this gives only the time of that day. On Clients it opens the dialog of a rule. In Activity it gives only the time of that row, also if the row has another client. If two rules match, 1 and 2 are their clients |
| 0 | It is not client work |
| A | Always: a rule for the row, with the time and the days it covers. A again goes from the project to the thread, then back to this time only |
| X, Shift+J, Shift+K, Ctrl+click | Select several rows, then use 1 to 9, 0 or C for all of them. Shift+↓ and Shift+↑ do the same as Shift+J and Shift+K |
| C, G | Choose a client, choose a category |
| N | Add time that no device recorded |
| R | Review the day, from Today and Activity |
| S, J, K | In the review: skip an item, or go back to the one you skipped last. At the end, Enter opens the next day to review and ↓ writes what you delivered |
| Shift+Enter | In the review: accept all suggestions of the day |
| M, Menu, Shift+F10 | Menu of the selected row, to select it with others, also to exclude time and to edit or delete added time |
| Esc | Go back from a rule to this time only, then deselect the row, then close an open session or client |
| Tab, Enter | Move to a control, press it. In the timeline and the charts, ← → move between items, ↑ ↓ between the names of the timeline |
| + − | In Activity: zoom the timeline around the selected row, the focused block or the pointer. Ctrl+wheel zooms at the pointer |
| W | In Today and Activity: the whole day of 24 hours, or back to the hours with time. A double click does the same |
| Wheel | Move the zoomed timeline. You can also drag the bar below it |
| /, Ctrl+F | Filter. On Clients it goes to the rules. Esc in the filter of Settings clears it |
| ↓, Enter, Ctrl+D | In the hours of a client: write the first line with no text, save and go to the next one, repeat the line above. Shift+Enter, ↓ and ↑ move one line |
| Page Up, Page Down | Scroll the page |
| Ctrl+Z | Undo the last change |
| Ctrl+Enter | Start or end a focus session |
| Ctrl+Shift+Enter | Work for a client from now on, or stop |
| ?, F1 | All shortcuts |
| Ctrl+W, Ctrl+Q | Close the window (a focus session goes on until its end), quit |

## Design

The colors, spacing and icons follow `design-system/`. These points differ from the macOS app on purpose:

- **Billing is a switch, off by default.** The app is a time tracker. `billing` in the settings file (Settings, Billing) brings back rates, invoices, billed periods and the Billing view, without a restart. Everything below about money counts only when it is on.
- **Without Billing no money is created, shown or asked for.** One property, `Settings.billing`, is checked where a money part is made. The Billing page, the invoice form and draft, the rates of a client and the money settings are in a `Loader`. No request goes to `/api/invoices` or `/api/clients/billing`, and a statement is asked for without rate, tax, rounding or currency. Two answers can still hold money fields that the app does not show: the statement and the client profile. Saving a profile keeps its rates.
- **Without Billing a billed period stops nothing.** The app sends the switch to the server at start and at each change (`PUT /api/settings/billing`). While it is off the server refuses nothing because of billed periods, and the app shows no billed marks. If a 409 for a known billed period still arrives, `Session.reasonOf` says "This time is billed. Turn on Billing in Settings to reopen it." The words of a client never decide it. The switch also clears the undo history, because it can hold steps of invoices.
- **Each page has one job and one main action.** Today: review what is unassigned. Activity: correct one day. Clients: export hours. Rules: add a rule. Focus: start. Insights: look back, so it has no main action. All pages have the same header: title, period, then the controls, then the way through time. A window of 470 px has the controls in a second row.
- **One chart of days.** `DayChart` shows time per day by focus, client or category. Clients shows clients, and Insights shows focus and categories, so no page repeats the chart of another. Activity has no view of 7 days.
- **"Unassigned" is the one term.** Time that belongs to nobody has this name on each page, in the tracking bar, in the bar widget and here. It replaces "No client", because it says what is left to do.
- **The key is on the button.** A button that has a key shows it, also in the assign bar. The palette and the list of shortcuts use the same key caps. A button without room for it has the key cap in its tooltip. The client buttons in a dialog have none, because a number is text there.
- **`Theme.qml` holds every size, color and duration.** Text is 11, 13, 15, 20 or 34 px, regular or semibold. Space is 4, 8, 12, 16, 24 or 32 px. Controls are 32 px high, or 26 px inside a card. All of these except the spaces grow with the text size of the desktop. Corners are 4, 6 or 8 px. The clock on Focus is the one text with its own size, because it follows the ring. The heights of charts, the widths of columns and the waits of the network stay where they are used.
- **Headings are normal sentence case, semibold.** This replaces the small capitals of `design-system/` for the Linux app: as small gray capitals the title was the weakest text of its card.
- **Rows are 34 px high with one line and 46 px with two.** Their content starts at the edge of the card, and the highlight goes 8 px beyond it.
- **Each state looks the same everywhere.** A `Toggle` counts at once. In a form that is saved, a choice is a `CheckBox`. `RowFill` draws a row: hover, press, chosen, selected with others, keyboard focus. `AppButton` has four variants: the main action, normal, quiet and danger. `busy` keeps the label and takes no second click. A refused field has a red edge and the focus, and the dialog says why above its buttons.
- **Contrast is measured, not chosen by eye.** Text has at least 4.5:1 and edges, marks and charts at least 3:1, on each surface they can be on. `eachThemeIsReadable` checks this for dark, light and all installed Omarchy themes. A range on the timeline has a line of the card on both sides, so its outline shows on any client color. Blocks that step back because another row is chosen keep 3:1 too (`Theme.dimmed`). Gray has no room to step back, so the other times of the chosen work also have a line at their lower edge. The test adds two light palettes that are not installed.
- **Client colors differ in lightness too.** So two clients stay apart for people who do not see red or green well. The order and the hues are the old ones. A color never stands alone: a name, a letter or a place says the same. There are 11 colors. The next clients use them again with a line through the dot, the block and the bar (`Split.qml`).
- **Text uses native rendering.** On the GPU the default of Qt gives small text colored edges at scale 1 and 1.5. Native text is gray and sharper. The scaled preview of an invoice uses curves. Offscreen screenshots always have native text, so compare such a change in a real compositor.
- **Three looks.** "Colors" in Settings is Dark, Light or Follow desktop. `design-system/` has no light theme, so the light values in `Theme.qml` are our own, with the same roles. Follow desktop takes background, text and accent from the Omarchy theme, dark or light, and the corners from `decoration:rounding` of Hyprland, never rounder than the design. Hyprland says when this changes. Client, category and status colors move toward the text color until they stand out.
- **Text follows the size of the desktop.** `omarchy display text size` writes `base-size` in `~/.config/omarchy/shell.toml`. The app reads it in each look and follows it at once. 12 is the default and changes nothing.
- **Focus has one color.** The time in focus categories has the color of the focus timer, not that of the category Code.
- **Words.** Time is recorded, the tracker tracks. Time is assigned to a client, and a rule makes it count for the client. A log has entries, a review has items, and a list has rows. Something you made is deleted, recorded time is excluded and can be restored.
- **Motion is rare.** `Theme.motion` is the only duration, and 0 when the desktop asks for less motion. A zoom by key or button, a switch and a message use it. A zoom by wheel or drag follows the hand. Dialogs and menus open at once, because most of them open by key and the next key must work.
- **Today leads with the day total and the review.** The total is the largest number. The button beside it names the unassigned time and the number of items. Below are the timeline, the list "Needs review" and "Recorded time". Nothing in the list is chosen until you choose it.
- **One tracking bar at the top of every page.** `TrackingBar.qml` shows the state, the client, the window and the reason, with "Change" and "Pause". It also holds "Work for…" and the focus session. It replaces the status bar at the bottom and the banner, so a problem and its one action are in the place where you look for the state. In a narrow window the end of the second line goes first: the reason, then the window. "Work for…" and an idle focus button are hidden while there is a problem.
- **One assign bar.** `AssignBar.qml` has the buttons, the keys and the requests for a row in Today, Activity and Clients, for several rows, and for the item of the review. `A` shows the rule and its figures in the bar itself. The bar is at the lower edge of the window (in Activity below the log), so a chosen row always shows its actions and the list does not move. The review has it inside the item and with the rules open.
- **A double click never presses a button that has just appeared.** The bar can come up below the pointer, so it takes no click during the time of a double click after a row was clicked.
- **Lanes.** The timeline has one row for each client, then not client work, unassigned time, time away and, in Activity, excluded time. The names and sums are on the row, so there is no legend. The order is that of the number keys and does not change during the day. A click on a name shows the work of that client in Today and filters the log in Activity. Below 560 px, and in the review, all rows are one strip with a legend.
- **More than 5 clients fold.** The 4 with the most time keep their row. The others share one row, "8 more clients", where each block keeps the color of its client. A click opens all rows, and in Activity they then scroll below the clock when they take more than 40% of the window. Never less than 2 clients are folded.
- **Today does not repeat other pages.** The sessions are in Activity. "Categories" changes the rows of the timeline and shows the apps and websites of the day below the list. The projects of a client are in Clients.
- **Today shows the week when there is room.** The card has the client time and the unassigned time of each day. A click or Enter opens the day. A narrow window does not show it and does not ask for it.
- **The review goes on to the next day with something to do.** It looks at the last 14 days, first at earlier days and then at later ones. It offers a day once, also if you skipped items there. A day with less than a minute is left out. "Review earlier days" in Ctrl+K starts with the newest one before today.
- **Today and the review count the same.** `DayWork.qml` is the one model of it, and `DaySums.qml` shows its sums in both, with the same words in the same order. Unassigned time is items of 2 minutes or more plus the short visits. Breaks of 10 minutes or more and actions without a time come after the items in both lists. Their time is not recorded time.
- **Corrections happen where the wrong time shows.** Rows have one menu for client, category and privacy. Each change has an undo.
- **One key gives one day.** In Today, in the review and in Activity, a number key gives exact time on that day and makes no rule. The bar and the message say how much. In Activity the same key corrects a wrong client. `Enter` without a suggestion opens the dialog at "Only this time".
- **A rule shows its effect first.** `A` chooses the rule. The bar shows its words, its time and its days before you can save it. It takes the project of a T3 Code thread or the folder of a terminal or editor window, then the thread, or else the words that match the least time, so it never claims a whole app. If the rule would take time from another client, the dialog opens and shows how much. On Clients a number key opens this dialog, because that list holds more than one day.
- **A refused change goes back.** A category or a switch that the server did not save shows the saved value again, and the message says what failed.
- **A key answers at once.** An assignment shows its result and its undo before the server has saved it, so the next key acts on the next item. `Given.qml` keeps these changes and lays them over the answers of the server until an answer holds them. An old list never brings an item back.
- **Writes leave one at a time, in the order of the keys.** `Api.send` has one queue. A write that follows from another one, such as its undo, goes first. A backup and a text by AI take long, so they are not in the queue.
- **After a refused write the queue goes on.** Each write names its own exact time, so the later ones do not depend on it, and to drop them would lose correct input. The item comes back with the client you chose as its first button (Enter), and the message says what was not saved. If the server does not answer at all, the queue stops: the writes that wait are not sent, and all their items come back in the same way.
- **An undo belongs to its key.** Ctrl+Z takes back the last change also while writes wait, and shows that item again. If its write failed, there is nothing to undo.
- **The review ends with the truth.** It says "Finished" only when nothing is left, every change is saved and the answers of the server hold it. Until then it says "Saving" or "Checking". Skipped items stay unassigned and can be shown again. The skipped items are kept until you change the date or close the app. A review that opens with the last known data goes to the first item of the server when it answers, unless you have skipped one already.
- **"What did you deliver?" is optional.** The text goes to the timesheet line of that day and project. Window titles are never suggested as this text. "Show activity" shows them for you only.
- **A client opens to its time.** Select a client to see its hours of the month, its rules, each activity and the rule that matched it.
- **Clients starts with the time.** The order is: who got it, what is unassigned, then the chart. With many clients the chart is on the right, below the shorter list. All rules are on their own page, "Rules", because you change them less often than you read the time. It opens from Clients, from Settings, with `/` on Clients and with `personale-app rules`.
- **With Billing, Clients has two views.** Time shows who got the time. Billing closes a month: one table with the hours, the amount and the state of each client and project. It opens on the last completed month.
- **The server calculates all hours and money.** The app shows, prints and exports the numbers of `/api/clients/billing` and `/api/clients/statement`. It adds up recorded seconds only.
- **Money is in Billing.** Time shows one kind of amount: the open sum of each month in "Not billed yet". That card is a pointer to Billing. It makes one request for the last 3 completed months, or for 12 after "Earlier months".
- **A client row holds the numbers of one invoice for the whole client.** Project rows hold the numbers of one invoice for the project. The total is the sum of what is or will be invoiced. All of them come from the server.
- **A client that is billed in parts has no amount of its own.** Its projects show theirs, and the whole client cannot enter an invoice.
- **Amounts of different currencies are never added.** Each currency has its own total. A row or a timesheet that holds more than one says "Several currencies". An invoice keeps the currency it was made with.
- **One Export button.** It names its period, client and rounding, and gives totals or hours per day, with the recorded seconds.
- **The timesheet has two steps.** First the hours, the descriptions and the direct exports. Then the invoice with its number, dates, rate, tax, layout, extra lines and a draft. The final PDF is made from the stored invoice.
- **A line without a text is an empty field.** Gray text is what is printed if you write nothing. The focused line shows its recorded activity, only for you. The switch "Only lines without text" keeps the lines you just wrote, so you can go back to them.
- **The terms of a client win over Settings, and a value typed for an invoice wins over both.** The server decides this. The app prints the tax, days to pay, text and layout of the statement.
- **Extra lines are priced by the server.** A price below 0 is a discount. An invoice prints the lines of the server, and its total is the same in each layout.
- **No invoice without a sender.** If "Your business" is empty, the invoice step asks for it and saves it in Settings.
- **The server decides the state of an invoice.** Without a due date it is "Not paid" and never overdue. Today shows one line when an invoice is overdue.
- **Digits in a PDF are not tabular.** The tabular digits and the contextual hyphen of Inter cannot be copied or searched in a PDF, so `savePdf` does not use them. An amount or an invoice number must stay readable for accounting software.
- **Invoice numbers follow the year.** If the last number starts with another year than the invoice date, the proposal is number 1 of the new year. The proposal is always a free number.
- **A typed number follows the "Amounts" format.** `1,250` is 1250 or 1.25, as in Settings. A number that is not clear is refused.
- **A rate typed for an invoice counts only there.** Gray text in these fields is the value that is used when you type nothing. The lasting rates are in the client settings, also per project.
- **The pace compares with the calendar.** All bars in Clients are shares of the recorded time. The share of the monthly hours has its own bar with its own label, above the activity of an open client. Its mark is the share of the month that is over today. More than 10% of the monthly hours away from it is over or under pace.
- **Time away can become work.** Select an Away row in Activity and say what you did, for whom, and in which part of the break. It counts like other time.
- **A client keeps its number key and its color.** New clients come last. In the dark look client colors are lighter than category colors, so a purple block never looks like a client.
- **A rule is checked against the last 12 months**, because it changes past time too.
- **A billed period is fixed.** "Mark as billed" gives each matched minute to the client as exact time. Later rules cannot take it or add to it, and edits by hand are refused until you reopen the period.
- **Reopen is exact too.** The server keeps the fixed minutes of a reopened period, so undo gives back the same hours even if a rule changed in between.
- **An invoice is a record.** "Create invoice" keeps the printed page, fixes the hours and refuses a number that exists. The same page can be saved again later, whatever the rate, tax or rules are then. A canceled invoice keeps its number.
- **A refused text stops the export.** The line keeps the text and says why it is not saved. Nothing is copied, saved or invoiced until you try again or use the saved text.
- **An error is above an open dialog.** All other messages stay below it.
- **An invoiced period shows its stored invoice.** The timesheet then has the sums and the extra lines of the invoice.
- **Window titles stay off invoices.** A line without a written description says the project or "Work". You can switch titles on in the timesheet.
- **A click first finishes the text you type.** Buttons take the focus, and saving waits for that text.
- **A client row holds all its projects.** The rows below it open one project or the time without a project.
- **The timesheet prints your business, the billing address, tax and the amount to pay.** Lines are rounded first and then added, so the sum of the lines is the total. A changed description stays on its day and project.
- **A focus session with a client gives it the unassigned time.** When it ends, only that time goes to the client.
- **The server ends a focus session, not the app.** The app reads the result and offers one undo for the time it gave. If no window was open, you see it at the next start, also after some days. `focusSeen` in the settings file holds the last session that was shown, and `focusCheckedOn` the day of the last look.
- **Notifications are rare.** The app sends two. "Focus session finished" comes only for a full session that this app saw running, when the same server confirms it at most 2 minutes after the end. An early end, a discard, a sleep past the end or another server is silent, and the result stays in the app. If the window has the focus, the app shows the end itself. "Focus continues" comes once per installation, when the closed window waits for a session. No notification has a client, a title or a goal, because others can see the screen. An open one is closed when you open the app. There is no sound and no second try.
- **A hidden window always leaves.** It waits only while the server says that a session runs, and at most 2 minutes past its planned end.
- **Tests and screenshots never reach the desktop.** They run without a session bus, with a temporary home and with stubs for the programs of the desktop. They also leave no core dump, because the desktop shows each crash as a notification. The limit is 1 byte and not 0: with a pipe as `core_pattern`, the kernel ignores 0 and `systemd-coredump` still reports the crash.
- **"Work for…" has no fixed end.** Until you stop, nothing changes in the reports, and Today says so. When you stop, the unassigned time since the start goes to the client, and one undo takes it back. Rules of other clients win. A focus session with a client keeps its own time. The tracking bar shows the start and no running clock, because time away does not count. The server ends the work at the start of the next day, and the app then shows once what was given. `workSeen` in the settings file holds the last work that was shown.
- **Undo of work leaves later corrections alone.** It takes back only the time that still belongs to that client. Undo of a new start brings the work back that ran before. The bar widget offers the same undo.
- **A project is chosen together with its client.** The chooser and the client fields offer "Acme · Shop" after "Acme". A number key gives time to the client without a project. If you then type another client, the project goes too.
- **Drag on the timeline in Activity to choose a range.** Recorded time opens "Only this time" with "Exclude this time…" beside it, free time opens "Add time". The whole day snaps to 5 minutes, a zoomed timeline to 1 minute.
- **Zoom stays until you change the day.** The closest view is one hour. "Active hours" goes back. An edit or a refresh keeps the position. A selected row has the outline on the timeline. The other times of the same work keep their full color, and the rest is dimmed.
- **Excluded time counts nowhere.** It stays stored and visible in Activity, and you can restore it at any time. "Not client work" is different: it stays in the recorded time. "Do not record" is different too: it is about new time.
- **An excluded row takes no client.** Number keys, marks and sums leave it out.
- **Added time can be edited and deleted later.** The server knows each entry, so this works after a restart. The dialog always shows the whole entry, also if the log shows it in parts. "Mark as away" is there only for time that was a break before.
- **With Billing, billed time offers no correction.** The menu says so and opens Billing. When you select several rows, billed rows are left out and the message says how many.
- **A focus session is time that you started.** "Focus categories" are the categories you switch on in Categories, in a view of their own that Insights opens directly. Insights reports the time in them. Its averages use only days with recorded time, and the number of these days is beside the first one.
- **Focus has a ring only while a session runs.** An empty ring says nothing, and without it the form fits a narrow window.
- **One timer resumes the tracker.** Each pause and each resume stops the unit `personale-resume`, so an old timed pause never ends a new one. The timer has a time of the clock (`--on-calendar`), so a pause until 13:00 ends at 13:00 also after a sleep. If the tracker does not run 30 seconds after that time, the state is "Tracker stopped".
- **Enter first completes a client name.** "glo" becomes Globex. A new client that starts like a known one needs the button.
- **Added time never counts twice.** It fills only time without recorded work. "Add time" proposes the latest break or free time of 5 minutes or more on that day. An end before the start is on the next day. The end can also be a length, such as `45m` or `1h30`.
- **Several rows are safe too.** In Activity and Today they get exact time. On Clients they get one rule each, but only rules that take no time from another client. A list shows the time and days of each rule before you save. The others stay for a closer look.
- **Nothing is selected until you move.** In Activity new entries arrive at the top, and in Today a key could otherwise give time that you did not look at. After a key the next row is chosen, so the next key acts on it.
- **The timeline shows clients or categories.** Clients come first when you have one. Gray is unassigned: yellow would be the color of a client. An outlined block is time away of 5 minutes or more. Click it to say what you did. Both views are drawn from the log. The sessions of the server are not used, because a session has one category and can hold visits of others.
- **The timeline never shows a visit in the color of another owner.** In the lanes each visit is in the row of its owner. Only visits of one owner with less than a minute between them are one block. Several visits that are narrower than 2 pixels and touch each other are lines in the color of the client: "5 visits". In a strip and in the shared row of small clients such a stretch can have several owners. It then has gray lines, and the number of visits if there is room. The tooltip says "Mixed" and names the parts. The sums add up the log and not the blocks.
- **A stretch of lines is never edited as one.** A click or Enter zooms in. At the closest zoom it shows the visits in the log and selects none. In Today and in the review it opens Activity at that stretch. A drag that touches a mixed stretch zooms in too, because it would give visits that nobody can see. A drag over lanes chooses a time, not a lane.
- **The timeline fits the hours with time.** It starts at the half hour before the first entry and ends at the half hour after the last one or now, at least one hour. "Whole day" shows the 24 hours from the start of the day, for example to add time in the evening.
- **A key acts only on a row you can see.** If the row is outside the window, the first press shows it.
- **Undo is exact and has a history.** It restores the earlier value, up to 30 changes back.
- **A private browser is private everywhere.** "Do not record" stops the tracker and also makes the server drop the pages that the browser extension sends.
- **A settings file with an error is never overwritten.**
- **Review is part of Activity.** Select a session to name it or to give all of it to one client.
- **Exact time wins over the rules.** "Only this time" gives an exact time range to a client, and "Follow the rules again" removes it.
- **Settings has sections in the order of the tasks.** Tracking, Privacy, Rules, Day, System, Billing. One section is shown at a time. The filter searches all of them by name, help and a few other words, for example "theme" for Colors. There are no fields that no code reads. "Do not record" and "Hide titles" are two settings, because the first loses the time and the second keeps it. The gap for T3 Code shows only while work on other devices counts. The decimal mark of hours follows the system until you choose a format of amounts in Billing.
- **A new installation follows the desktop.** Without a settings file "Colors" starts at "Follow desktop". If the desktop has no Omarchy theme, the app is dark. An existing file without this value stays dark, as before.
- **A wrong server address is not saved.** The field stays open and says what an address looks like. An empty field goes back to the server of this computer.
- **Lists update in place.** `Rows` in `src/rows.h` matches rows by key, so a refresh never closes an open menu or moves the focus.
- **Media is green here.** In `design-system/` it is a second purple, which looks like Code in the timeline.
- **"Not client work" is not a client.** It has its own row and stays out of the client total and the copied tables.
- **One state of the tracking.** `Tracking.qml` decides it and has its words. The tracking bar shows it: Tracker stopped, Server not reachable, Paused, Paused until 14:30, Tracker silent, Server error, Nothing received yet, Tracking, Away. The first one that is true wins, in this order. The bar widget has the same order and words. Until the first answer both show no state, and after a moment the app says "Checking…".
- **Lost time comes first.** The tracking bar shows one notice: what is wrong with the tracking, then the settings file, then a page that could not refresh. Each has the one action that fixes it. A timed pause ends by itself, so it is no problem and only offers "Resume". An error never looks like an empty day.
- **A wait never looks like a result.** Before the first answer there is no 0m, no "Away", no empty text and nothing complete. `Placeholder.qml` stands in for the rows after 300 ms, or says why they could not be loaded.
- **An error says what failed, if it was saved and what to do.** `Api` turns a failure into a sentence and keeps the words of the server if they are for people. If the connection breaks after a write was sent, the message says to look first, because nobody knows if it was saved.
- **A tracker that runs can still be silent.** It reports at least every 10 minutes, also while you are away. After 12 minutes without a report the app says so. Work in T3 Code on another device gets `remoteGapMinutes` more. After a pause or a sleep the last report is old, so the app waits 15 seconds and the next refresh before it warns. A gap of 90 seconds between two looks was a sleep, and the wait starts again.
- **The tracking bar says why.** After the window and its folder comes the reason: the rule, "assigned by hand", "working for Acme" or "focus session". "Change", also in Ctrl+K, opens the choices for that window, and "Edit rule" opens the rule.
- **Personale is not the subject.** While you look at it, the tracking bar shows the window before it ("Before: Zed · acme-shop"), and "Change" acts on that window.
- **The bar shows no words of a rule.** A rule word often comes from a window title, so the bar and its tooltip say "by a rule". The word is in the popup.
- **A suggestion is never taken by itself.** The server finds it in your own earlier assignments. A row shows the client, the days and the evidence. Enter gives only the shown time, `A` opens the rule with its figures. In the review one button accepts all suggestions that are not skipped, with their number and time on it, and one undo takes all back. If the button is outside the window, the first press shows it.
- **Two folders are two items, and two threads too.** A row names its folder when the title does not say it.
- **A project or a folder is given once.** "Everything in project “website”" is a rule with its own scope: it means the whole name and wins against words. It shows its time, its days and what it takes from others before it is saved. "Not client work" takes the same step.
- **A shared place never names a client.** If several clients worked in a project, its option is off and says so, and the thread, the words or the time decide. The list "Projects and folders" on the page Rules marks a place as shared or not shared. It holds the last 30 days, because older places need no decision.
- **A thread keeps its client.** The reason is then "same thread". If a thread changed its topic, correct only that time.
- **Two rules that match equally well give nothing.** The row says "Two rules match", and 1 and 2 are the two clients. Enter does not choose between them.
- **A single action on another device has no length.** The server knows its moment only. It is a dot on the timeline and a row with "activity, time not measured", and it is in no sum. Enter opens "Add time" with that start. The end is a proposal of `remoteGapMinutes`, never later than the next recorded work or now. In the review `0` leaves it without a time.
- **A chosen range never takes time silently.** Before a range is saved, the server says what other clients have in it. "Keep them apart" is the default. Without such time there is no extra step, and the client of the row you correct is not asked about.
- **The browser extension has one line.** Without it, Settings and the setup card say "Browser extension not connected" and the one step that is next: the command that builds it, or the folder to load. The folder is that of the source this app was built from.
- **No header arrows, avatar or sound controls.** They have no function in the macOS app.

The singletons in `qml/` have one job each: `Session` holds the page, the date, the shared queries and the signals, `Rules` gives time to clients, `Given` holds what was given until the server confirms it, `Work` holds the current window and the work for a client, `Tracking` holds the state of the recording, `Billing` holds billed periods and invoices, `Paper` builds the printed page, `Entries` holds added time, breaks and excluded time, and `Apps` holds categories and privacy of apps. The others use `Session`; `Session` uses none of them. The tests in `tests/` are split the same way over one fake server in `app_test.h`. `build/personale-app-tests <name>` runs one test.

`Query` in `src/api.h` is the only way QML reads data. It shows the cached answer at once and then refreshes.

- **An answer from before a write never replaces the state after it.** When a write finishes, every read that is on its way is dropped. The pages ask again when the last waiting write is done. Cached answers are marked as old, not deleted. A plain refresh joins a read that is on its way.
- **The server pushes, the app asks.** While the window is visible, `Api` keeps one connection to `/api/live`. A change refreshes the live queries at most once per second, and a read that was already on its way is followed by another one. The timer then asks only once a minute, for the time that grows. Without the connection it asks every 20 seconds as before. After an end of the connection the app dials again after 1 to 30 seconds, and after 60 seconds of silence, for example a sleep, at the next tick. A hidden window has no connection. `/api/live` has no content, only the fact.
- **Pages stay alive.** Main.qml creates a page on its first visit and keeps it, with its filter, selection and scroll position. A query on a hidden page asks nothing. It asks once when the page is shown again, if a refresh or a write happened in between. A query follows its page and not its card, because some cards hide themselves until their query has data.
- **The first frame shows the last known data.** `src/snapshot.cpp` keeps the answers of the open queries in `~/.cache/personale-app/snapshot`, readable only by you. The file belongs to one server address and one app version, and a write removes it. If the server does not confirm it, the tracking bar says the time of the data. A page without any data keeps its header.
- **`snapshot: false` is for data that must be current**, such as the running focus session, the current window and a timesheet. Such a query never shows an old answer for a new path.
- **Dialogs are created on first use** with `Lazy.qml`, and all controls share the one tooltip in `Tip.qml`.

Inter is under the SIL Open Font License, and the Lucide icons are under the ISC License. Both license texts are in `assets/`.
