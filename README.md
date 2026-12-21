# HEY Plus

Your [HEY](https://www.hey.com) email in the Omarchy bar. HEY Plus lets you read, reply, file and
search your mail from a panel, so you don't have to switch to another window.

![HEY Plus: the panel open under the bar](preview.png)

HEY Plus is an **unofficial** community plugin. It is not made, endorsed or supported by
37signals. It builds on their [HEY plugin for Omarchy](https://github.com/basecamp/omarchy-hey-plugin)
and adds a lot to it (see [Credits](#credits)). HEY and the HEY logo are trademarks of 37signals LLC.

## What it adds

The official plugin shows your unseen Imbox email and opens each thread in HEY. HEY Plus keeps all
of that and adds:

- **Reading in the panel.** Click an email to read the whole thread right there. Reading it does
  not mark it seen. Quoted history is folded away, and remote images are never loaded.
- **Reply, forward and file from the panel.** A right-click menu covers what HEY itself offers:
  Set Aside, Reply Later, Bubble Up (with a date picker), Move to, labels, collections, workflows,
  share links, rename, notes, Ignore, Spam and Trash. Most actions can be undone for 10 seconds.
  After a move to The Feed or Paper Trail, it offers to send that sender's future email there too.
- **More boxes.** Tabs for Set Aside, Reply Later, Bubble Up, The Feed and Paper Trail, besides
  New and Previously seen. Each tab shows its count.
- **The Screener.** See who's waiting, read what they sent, and screen them in (to the Imbox, The
  Feed or Paper Trail) or out, without opening HEY.
- **Search.** Type and pause to search all your mail. Use `from:` and `to:` with a name, an
  address or `me`, `has:` for attachments, and `label:` or `collection:`. With the box empty,
  your labels and collections show as chips to click.
- **A live line under the header.** It rotates through facts about your mail: the latest sender,
  what's waiting in Reply Later, today's Feed, and more.
- **Settings for all of it.** Choose which tabs to show, what the menu offers, the bar icon, where
  the panel opens, the search timing, and which addresses count as you.

| | |
|---|---|
| ![Reading a thread in the panel](docs/screenshots/reader.png) | ![The More… menu under an open email](docs/screenshots/menu.png) |
| **Read** a thread without leaving the bar | **File** it from the row menu |
| ![The Screener tab](docs/screenshots/screener.png) | ![Search with from:me](docs/screenshots/search.png) |
| **Screen** new senders in or out | **Search** everything, `from:me` included |

It takes its colors from your Omarchy theme, light or dark. The screenshots above use Tokyo Night;
here it is in Catppuccin Latte:

<img src="docs/screenshots/light.png" width="420" alt="HEY Plus in the Catppuccin Latte theme">

All screenshots use demo mode's made-up accounts and email (see [Demo mode](#demo-mode)).

## Requirements

- Omarchy with shell plugin support.
- A HEY account.
- The [HEY CLI](https://github.com/basecamp/hey-cli), 1.11.0 or newer. The panel offers to install
  it if it's missing, then walks you through signing in.

## Install

```bash
omarchy plugin add https://github.com/sinusas/omarchy-hey-plus.git --enable
```

Click the HEY logo in the bar to open the panel. If the HEY CLI isn't installed or signed in yet,
the panel walks you through it. Setup only signs you in. It doesn't install HEY's own Omarchy
plugin or its agent skills.

If you already use the official HEY plugin, you probably want only one of the two in your bar:

```bash
omarchy plugin disable 37signals.hey
```

## Update

```bash
omarchy plugin update io.github.sinusas.hey-plus --yes
```

The panel tells you when your HEY CLI is older than the version it needs.

## Remove

```bash
omarchy plugin remove io.github.sinusas.hey-plus --yes
```

This removes the plugin. Your HEY CLI, its sign-in, and the plugin's saved settings in
`~/.config/omarchy/shell.json` stay. To sign the CLI out, run `hey auth logout`.

## Using it

### The bar

- **Left-click** the logo to open or close the panel.
- **Right-click** or **middle-click** it to refresh.
- The logo changes color when the selected account has unseen email.

### The list

- Tabs: **New**, **Previous**, **Set Aside**, **Reply Later**, **Bubble Up**, and icon tabs for
  **The Feed** and **Paper Trail**. The **Screener** count opens the Screener tab.
- With more than one linked HEY account, a dropdown picks the account. It shows each account's
  unread count, and a dot tells you about unread email in the others.
- **Click** an email (or press Enter) to read it. **Right-click** it (or press `M`) for its menu.
- **Middle-click** an email to mark it seen. In Set Aside or Reply Later, it takes the email back
  out of that box instead.
- Click the count badge on a row to mark that email seen without opening it.

### Reading

The thread opens oldest message first, with the newest in view. Click a message's header to fold
or unfold it. Links open in your browser; point at one to see where it goes. The buttons at the top
right:

- **←** goes back and leaves the email as it was.
- **✓** marks it seen. In Bubble Up, it pops the bubble.
- **Bubble** picks a day for it to come back.
- **↗** opens it in HEY. A setting picks the HEY app, the terminal app or the browser.

Under the thread are Reply, Forward, Set Aside, Reply Later and More…, which opens the full menu
in its own panel under the thread, so the email stays in view. Its **×** (or Esc) closes it.

### The row menu

Opened from the list, the menu sits at the bottom of the panel with that email in view above, and
the three most-used actions for that tab are big buttons at its top, such as Reply, Forward and
Mark seen in New. **×** at its top right (or Esc) closes it.

Every tab's menu has Open in; Move or mark (the other boxes, then Seen, Ignore, Spam and Trash);
your collections; your labels (once you have some); Bubble up; your workflows; and Copy share link,
Rename… and Add note…. Past eight collections or labels, a row shows the checked ones first and
**+N more…**, which opens the whole row with a filter box. In the settings, **Choose…** shows a copy
of the menu where every choice switches on or off (the keys still work); with every collection,
label or workflow left out, one made later starts left out too.

Moving an email to The Feed or Paper Trail (or from them back to the Imbox) moves only that thread.
A bar under the tabs then asks **Always send email from *address* there?** **Yes** sets HEY's
per-contact delivery (`hey contact deliver`), **No** or 30 seconds leaves it. Yes can't be undone
from the panel (HEY doesn't say what the setting was, and The Feed ends a bundle): change it back in
HEY. It also retires the move's undo, so **Z** won't bring the thread back afterwards.

Reply and Forward open a small typing box. A reply shows who it will go to before you send it, and
Forward suggests your contacts as you type. A sent reply or forward waits 10 seconds, so **Undo**
can still stop it. Spam asks twice because it can't be undone.

### The Screener

Press `s` or click the Screener count. Each sender waiting has their first email ready to read,
with buttons to screen them in to the **Imbox**, **The Feed** or **Paper Trail**, or out. Screen
out asks twice. Right-click the Screener count to open the Screener in HEY instead.

### Search

Press `/` or click the magnifier at the top right. The search runs when you stop typing. Press
the magnifier again (or Esc) to close it.

| You type | It finds |
|---|---|
| `invoice` | threads that mention "invoice" |
| `from:maya` | threads from anyone whose name or address contains "maya" |
| `to:me` | threads sent to any of your addresses |
| `from:me has:pdf` | threads you sent with a PDF |
| `from:"Maya Chen" budget` | quote names with spaces |
| `label:Receipts` | threads with that label (`label:"Road Trips"` for spaces) |
| `collection:"Road Trips" ferry` | threads in that collection (the start of its name is enough); with it, words match only the subject and preview, and `has:` does not work |

`has:` takes `attachment`, `image`, `pdf`, `invite`, `doc`, `sheet`, `slides`, `media` or `zip`.
`me` means each linked account's address, plus any contact address that contains every word of
one of your account names. Settings shows that list, and you can add more addresses there. Results
open in the reader with Reply, Forward and ↗. HEY returns the first page of each search, so
you'll see up to 50 threads.

### Keys

Letters are lowercase unless Shift is shown.

| Key | In the list |
|---|---|
| `↑` `↓` or `j` `k` | move through email |
| `←` `→` or `h` `l` | switch accounts |
| Tab, `Shift+Tab` | next or previous tab |
| `u` `p` `a` `y` `b` | New, Previous, Set Aside, Reply Later, Bubble Up |
| `Shift+F`, `Shift+T` | The Feed, Paper Trail |
| `s` | Screener |
| `/` | Search |
| Enter | read the selected email |
| `m`, Menu, `Shift+F10` | the row menu |
| `Shift+R`, `f` | reply, forward |
| `e` | done here (mark seen, take out of Set Aside or Reply Later, pop a bubble) |
| `o`, `Shift+O`, `t` | open in the HEY app, the browser, the terminal app |
| `d` | bubble up on a date |
| `v`, `c`, `w` | menu at Move to, Collection, Workflow |
| `i`, `!` `!` | ignore, spam (press twice) |
| `Shift+L` | copy the share link |
| Delete, `x` | trash |
| `z`, `Ctrl+Z` | undo |
| `n` | notifications on or off |
| `r` | refresh |
| Esc | close Search or the panel |

In the reader: `j` `k` or the arrows scroll, Space and `Shift+Space` page, `g` and `Shift+G` go to
the top and the end, and `a` opens every message. `Shift+R` or Enter replies, `f` forwards, `m`
opens the menu, and Esc goes back to the list.

## Settings

Click the cog at the top of the panel. Every setting is saved in `~/.config/omarchy/shell.json` and
can also be set from a terminal, for example:

```bash
omarchy bar set io.github.sinusas.hey-plus barIcon '"wave"' --json
```

| Setting | Key | Choices (default first) |
|---|---|---|
| Notifications | `notify` | off, on |
| Open in HEY with | `openAction` | where a notification's click, the reader's ↗ and Open in go: HEY app (`app`, the default), HEY terminal app (`tui`), browser (an older `openButtonAction` is read when this is unset) |
| Bar icon | `barIcon` | HEY logo (`hey`), `email`, `email-outline`, `inbox`, `mailbox`, `at`, `wave` |
| Open the panel on | `openOn` | the last tab (`last`), New (`new`) |
| Line under HEY | `factsLine` | rotating facts (`rotate`), just the new email count (`first`), just who wrote last (`latest`), none (`off`) |
| Search after a pause of | `searchDelayMs` | 600, 300, 1000 or 1500 ms |
| Keep a search for next time | `searchKeepMinutes` | 5 minutes, 0 (start empty), 30, -1 (always) |
| Tabs | `hiddenTabs` | which of Set Aside, Reply Later, Bubble Up, The Feed, Paper Trail and Screener to hide |
| In the More… menu | `hiddenMenuWorkflows`, `hiddenMenuCollections`, `hiddenMenuLabels` | workflow, collection and label names to leave out of the row menu, or `"all"` (those made later too) |
| | `hiddenMenuChoices` | the menu's fixed choices to leave out: `open.app`, `move.feedbox`, `mark.spam`, `bubble.date`, `thread.note`, … |
| Also count as me | `meAlso` | extra addresses for `from:me` and `to:me`, separated by commas |
| Not me | `meNot` | found addresses taken out of `me` (the × beside one), separated by commas |

## Live updates and notifications

The panel follows your mail as it changes. A thread you archive on your phone leaves the panel
within a second. The plugin runs one `hey watch` per shell, however many monitors you have. If the
connection drops, it reconnects on its own. It also rechecks every 10 minutes in case it missed a
change.

Notifications are off by default. When they're on, new Imbox mail shows a toast: one per burst of
changes, replacing the last one instead of stacking. Omarchy's notification silencing
(`Super+Ctrl+,`) mutes them like any other app. Clicking a toast opens the thread where **Open
in HEY with** says.

## Demo mode

Try the panel with made-up accounts and email, without touching HEY:

```bash
./demo/run
./demo/run --screenshot --output ~/Pictures/hey-plus.png
```

Run it from a checkout of this repository, with the plugin installed and enabled. Demo mode
restarts the shell on an empty workspace with Omarchy's stock bar and this widget on its right. It
runs the plugin against `demo/bin/hey`, a stand-in for the HEY CLI that never reads your
credentials or contacts HEY. Press `Ctrl+C` to put your shell, bar and workspace back.

## Privacy and security

Everything goes through the HEY CLI on your computer. The plugin never sees a password or token,
and it doesn't write email to disk. Email lives in the shell's memory while the panel needs it.
Notification text is handed to Omarchy's local notification helper.

The commands it can run:

```text
omarchy-mise-install github:basecamp/hey-cli hey     # only if you accept the install offer
hey --version
hey setup --silent-success --skip-omarchy --skip-agents
hey auth status --json
hey account list --json
hey box imbox | box view <box> [--account all] --limit <n> --json
hey --account all watch --events added,updated,deleted,new,resync
hey thread read <topic> --json
hey screener list [--count] --json
hey screener approve <id> [--box=<box>] --json | screener deny <id> --json
hey search [text] [--from=<who>] [--to=<who>] [--attachment=<kind>] [--label=<name>] --json [--account=all]
hey contact list --all --json                         # for from:me and contact suggestions
hey seen | unseen | ignore | stop-ignoring | spam | trash | restore <id> --json
hey move <id> --to=<box> --json
hey bubble up <id> [--now] | bubble pop <id> --json
hey reply <topic> --dry-run | --message=<text> --json
hey forward <topic> --to=<address> --json
hey thread update <topic> --name=<name> | thread comment <topic> --message=<note> --json
hey share | unshare <topic> --json
hey collection list --all | add | remove | create ... --json
hey collection view <id> --limit <n> --json            # for collection: search
hey label list --all | add <id> --to=<label> | remove <id> --from=<label> --json
hey workflow list --all | view | add | move | remove ... --json
hey contact deliver <contact> --to=imbox|feed|papertrail --json   # only after you click Yes
hey [--account <id>] tui --instance omarchy [--topic <topic>] [--screener] [--remote]
omarchy-notification-send --app-name HEY ...
```

Commands for one account add `--account=<id>`; searches add `--account=all` to cover every
linked account. `contact deliver` changes a HEY setting: where that sender's future email goes (a move
to The Feed also ends a bundle). It runs only when you answer Yes to "Always send email from …
there?", and the panel can't undo it.

Each command has a 30-second limit and a cap on how much output it may return. The long-running
`hey watch` ends with the shell that started it.

## Development

```bash
./tests/run
```

This runs the JavaScript tests with coverage, then the QML tests (`qmltestrunner`). To check the
manifest, run `omarchy plugin validate .`. The panel has IPC commands for checking the look
without clicking: `omarchy-shell io.github.sinusas.hey-plus status`, `open`, `search "<query>"`,
`showSettings`, and `showRowMenu <tab> <mode>`.

## Credits

**HEY Plus** is made by Kevin Sinusas, with [Claude](https://claude.com/claude-code) (Anthropic) as
co-author. Bug reports and ideas are welcome in
[issues](https://github.com/sinusas/omarchy-hey-plus/issues).

It started as a fork of [basecamp/omarchy-hey-plugin](https://github.com/basecamp/omarchy-hey-plugin)
by 37signals. The setup flow, live updates, notifications, demo mode and much of the panel are
theirs. Thank you!

`src/PlainTextDropdown.qml` is adapted from Omarchy's dropdown. See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License

MIT, the same as the original. See [LICENSE](LICENSE), which keeps 37signals' copyright notice
alongside this project's.
