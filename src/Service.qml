import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model
import "RowMenu.js" as RowMenu
import "Search.js" as Search

// The plugin's engine, instantiated once per shell as its `service` entry
// point; every bar widget — one per monitor — reads this one instance, so one
// `hey watch` runs however many bars there are. Panels push their settings in,
// since the shell injects settings into widgets only.
Item {
  id: root

  property var shell: null
  property var settings: ({})
  // A widget-local instance, built only under a shell without service
  // support, must stay inert once a shared one exists: two watches and two
  // refresh cycles per bar otherwise.
  property bool active: true
  property bool refreshing: false
  // A refresh asked for mid-fetch — a watch event landing during one, say — is
  // not dropped: it runs once the current one settles.
  property bool refreshPending: false
  property bool installed: true
  // The probe read a version older than the minimum: the panel still reads
  // the Imbox on the timer, but no watch runs — an old `hey watch` says
  // neither ready nor which threads are new — and the header says to upgrade.
  property bool cliOutdated: false
  property bool authenticated: true
  // Who is signed in: the ids of the HEY accounts listed (Model.accountIdentity), "" until
  // the list has come in. A held draft keeps it; a list with none of the same accounts is
  // someone else, who gets a fresh start (as after a sign-out).
  property string identity: ""
  // The account list has come in (or turned out not to exist) since the last sign-in.
  property bool accountsKnown: false
  // When the account list last came in as the same person's (0: not since the sign-in).
  // A draft that waited while the panel was closed is offered only after a check made
  // since it opened (Panel.showReturnedSend).
  property double identityCheckedMs: 0
  property bool probed: false
  property bool setupRunning: false
  readonly property bool setupChecking: setupLockProcess.running
  // True when the probe itself failed (unreadable auth status) — distinct
  // from setup states, so the panel can keep retrying: a transient failure
  // mid-install/mid-login must not strand a stuck error.
  property bool probeError: false
  property var accounts: []
  property var notifications: []
  // The threads kept in Reply Later, Set Aside and Bubble Up, read with the Imbox.
  // They are not new mail: they count toward nothing (no unread, no logo colour, no toast).
  property var laterNotifications: []
  property var asideNotifications: []
  property var bubbleNotifications: []
  // The Feed and Paper Trail, read when the panel opens (readGlance), for the
  // panel's live line (LiveFacts.js); null until read.
  property var feedNotifications: null
  property var trailNotifications: null
  // The senders waiting in the Screener (the panel's Screener tab), null until read.
  property var screenerItems: null
  // The Search tab (Search.js): its rows, null before a search; a hint or error
  // under the field; true while HEY is asked.
  property var searchItems: null
  property string searchNote: ""
  property bool searching: false
  property int _searchRequest: 0
  // Your own addresses, for from:me and to:me; read once a day at most.
  property var _myAddresses: null
  property double _myAddressesAt: 0
  // The panel's other settings (its settings page; keys in shell.json).
  // One setting for every way out to HEY (a notification's click, the reader's ↗, More…'s
  // Open in): openAction. The ↗ button had its own before.
  readonly property string openButtonAction: openAction
  readonly property string barIcon: choiceSetting("barIcon", "hey", ["hey", "email", "email-outline", "inbox", "mailbox", "at", "wave"])
  readonly property var hiddenTabs: {
    var value = setting("hiddenTabs", [])
    return Array.isArray(value) ? value.map(function(tab) { return String(tab) }) : []
  }
  // Workflows and collections left out of the row menu, by name.
  // Each a list of names, or "all": every one, those made later too (RowMenu.toggledHidden).
  readonly property var hiddenMenuWorkflows: hiddenNames(setting("hiddenMenuWorkflows", []))
  readonly property var hiddenMenuCollections: hiddenNames(setting("hiddenMenuCollections", []))
  readonly property var hiddenMenuLabels: hiddenNames(setting("hiddenMenuLabels", []))
  // The menu's fixed choices left out (RowMenu chip `choice` ids: open.app, thread.note, …).
  readonly property var hiddenMenuChoices: stringList(setting("hiddenMenuChoices", []))
  readonly property string openOn: choiceSetting("openOn", "last", ["last", "new"])
  readonly property string factsLine: choiceSetting("factsLine", "rotate", ["rotate", "first", "latest", "off"])
  readonly property int searchDelayMs: Number(choiceSetting("searchDelayMs", "600", ["300", "600", "1000", "1500"]))
  // -1: always keep; 0: never.
  readonly property int searchKeepMinutes: Number(choiceSetting("searchKeepMinutes", "5", ["0", "5", "30", "-1"]))
  readonly property var extraMeAddresses: Search.parseAddressList(setting("meAlso", ""))
  // What from:me stands for: the addresses found, then the extra ones.
  readonly property var meAddresses: Search.mergeAddresses(_myAddresses || [], extraMeAddresses, notMeAddresses)
  // Found addresses taken out of "me" in the settings (× beside one).
  readonly property var notMeAddresses: Search.parseAddressList(setting("meNot", ""))
  property double _glanceAtMs: 0
  readonly property int unreadCount: Model.unreadCount(notifications, accountFilter)
  property int screenerCount: 0
  property date lastUpdated: new Date(0)
  property string lastError: ""
  property string actionStatus: ""

  readonly property int refreshIntervalSec: 600
  readonly property int notificationLimit: 50
  // New-mail toasts: the watch says on every line whether the thread is new
  // mail, and the plugin toasts the Imbox's — one per burst at most, replacing
  // the previous one, identified as HEY so Omarchy's notification silencing
  // applies. Off unless the bar entry says true.
  readonly property bool notify: setting("notify", false) === true
  readonly property string openAction: openActionSetting()
  readonly property int accountCount: accounts.length
  property string accountFilter: ""
  // Every process a refresh drives; a pending refresh waits for all of them.
  readonly property bool busy: refreshing || probeProcess.running || accountsProcess.running || notificationProcess.running || screenerProcess.running || laterProcess.running || asideProcess.running || bubbleProcess.running

  // The watch: `hey watch` follows every box over HEY's cable and prints a line
  // per change. A line is a wake-up — the Imbox is re-read, debounced — not a
  // delta. It watches every box because a move out of the Imbox is written in
  // the box the thread went to, never in the Imbox's own feed. The watch says
  // "ready" once its cursors are set and its subscription is live (again after
  // each reconnect's catch-up), and the read on that line is what makes the
  // picture gap-free: anything before the cursor is in the read, anything
  // after it is an event. It says "disconnected" when the cable drops, which
  // is what `connected` follows — `watching` only says the process is alive.
  readonly property bool watching: watchProcess.running
  property bool connected: false
  readonly property bool watchRestartScheduled: watchRestartTimer.running
  property int watchDebounceMs: 300
  property string watchError: ""
  property int watchRestartMs: 0
  property double watchStartedAtMs: 0
  // The event budget keeps a malfunctioning producer from monopolizing the
  // shell. A normal cable burst is debounced far below this ceiling.
  property int watchEventLimit: 256
  property int watchEventWindowMs: 1000
  property int watchAbuseRestartMs: 60000
  property double _watchEventWindowStartedAtMs: 0
  property int _watchEventCount: 0
  property bool _watchRateLimited: false
  // A stop the service asked for still reports an exit; it is not a failure.
  property bool _watchStopping: false
  property string _watchLastStderr: ""
  readonly property bool refreshAfterReadScheduled: refreshAfterRead.running
  readonly property bool actionStatusScheduled: actionStatusTimer.running

  // The toast: new Imbox lines collect for toastDebounceMs — one read's burst
  // is one toast — and the daemon's printed id is kept so the next burst
  // replaces the toast on screen instead of stacking.
  property int toastDebounceMs: 1500
  property var _toastQueue: []
  property int _toastId: 0
  property double _toastAtMs: 0
  property string _toastOutput: ""

  property string _probeOutput: ""
  property string _probeErrorOutput: ""
  property string _accountsOutput: ""
  property string _accountsError: ""
  property int _accountListCommandIndex: 0
  readonly property var accountListCommands: [
    ["hey", "account", "list", "--json"],
    ["hey", "accounts", "list", "--json"]
  ]
  property string _notificationsOutput: ""
  property string _notificationsError: ""
  property string _screenerOutput: ""
  property string _screenerError: ""
  property var _readQueue: []
  property var _readingNotification: null
  property string _readOutput: ""
  property string _readError: ""

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function stringList(value) {
    return Array.isArray(value) ? value.map(function(entry) { return String(entry) }) : []
  }

  function hiddenNames(value) { return value === "all" ? "all" : stringList(value) }

  function choiceSetting(name, fallback, choices) {
    var value = String(setting(name, fallback))
    return choices.indexOf(value) === -1 ? fallback : value
  }

  function openActionSetting() {
    var choices = ["app", "tui", "browser"]
    var configured = String(setting("openAction", ""))
    if (choices.indexOf(configured) !== -1) return configured
    // Before the two were one: the ↗ button's own choice, set only by someone who chose it.
    var button = String(setting("openButtonAction", ""))
    if (choices.indexOf(button) !== -1) return button
    var toast = String(setting("toastClickAction", ""))
    var email = String(setting("emailClickAction", ""))
    // The HEY app for anyone who never chose (the terminal app before 1.1.0).
    return toast === email && choices.indexOf(toast) !== -1 ? toast : "app"
  }

  function setAccountFilter(value) {
    accountFilter = String(value || "")
  }

  function ensureAccountFilter() {
    if (accountFilter === "") return
    for (var i = 0; i < accounts.length; i++) {
      if (String(accounts[i].id) === accountFilter) return
    }
    setAccountFilter("")
  }

  onAccountsChanged: ensureAccountFilter()

  function conciseError(value, fallback) {
    var source = Model.boundedString(value || fallback || "HEY request failed", Model.remoteErrorCharacterLimit)
    var text = source.replace(/\s+/g, " ").trim()
    return text.length > 180 ? text.substring(0, 177) + "…" : text
  }

  function refreshIfStale() {
    var updatedAt = lastUpdated instanceof Date ? lastUpdated.getTime() : 0
    if (updatedAt <= 0 || Date.now() - updatedAt >= refreshIntervalSec * 1000) refresh()
  }

  function tryStartSetup() {
    if (setupRunning || setupChecking) return false
    setupRunning = true
    return true
  }

  function finishSetup() {
    setupRunning = false
  }

  function checkSetupRunning() {
    if (!setupLockProcess.running) setupLockProcess.running = true
  }

  function refresh() {
    if (!active) return
    if (busy) {
      refreshPending = true
      return
    }
    refreshing = true
    lastError = ""
    // Probe on every refresh: a bare `hey` process would never emit
    // `exited` if the binary vanished since the last check, sticking
    // `refreshing` forever. The probe's bash wrapper always exits.
    _probeOutput = ""
    _probeErrorOutput = ""
    probeProcess.session = _session
    probeProcess.running = true
  }

  function finishProbe(exitCode, stdout, stderr) {
    probed = true
    probeError = false
    var text = String(stdout || "")
    var errorText = String(stderr || "")
    if (text.trim() === "missing") {
      installed = false
      authenticated = true
      dropHeldSearch()
      notifications = []
      screenerCount = 0
      refreshing = false
      stopWatch()
      return
    }
    installed = true

    var probe = Model.parseProbe(text)
    cliOutdated = Model.cliVersionTooOld(probe.version)
    if (cliOutdated) {
      lastError = Model.cliTooOldMessage
      stopWatch()
    }

    // Only a well-formed `auth status` success is authoritative for the
    // authenticated flag. Errors and garbage get the error line instead —
    // telling the user to log in can't fix those.
    var result = Model.parseJson(probe.status)
    if (!result.ok || !result.value.data) {
      authenticated = true
      probeError = true
      lastError = conciseError(errorText || ("Could not check the HEY CLI: " + (result.error || "unexpected response")))
      refreshing = false
      dropHeldSearch()
      return
    }
    authenticated = result.value.data.authenticated === true
    if (!authenticated) {
      signedOut()
      return
    }

    // Watch first, read second: anything that changed before the watch's
    // cursor is in the read, anything after it wakes the watch.
    startWatch()
    _accountsOutput = ""
    _accountsError = ""
    _accountListCommandIndex = 0
    accountsProcess.command = Model.boundedCaptureCommand(
      accountListCommands[_accountListCommandIndex], Model.cliResponseByteLimit, Model.cliErrorByteLimit)
    _screenerOutput = ""
    _screenerError = ""
    accountsProcess.session = _session
    accountsProcess.running = true
    screenerProcess.session = _session
    screenerProcess.running = true
  }

  function accountsCommandUnavailable(stdout, stderr, commandName) {
    var raw = Model.boundedString(stdout || "", Model.remoteErrorCharacterLimit) + " "
      + Model.boundedString(stderr || "", Model.remoteErrorCharacterLimit)
    var failure = Model.parseFailure(stdout, stderr)
    var text = (raw + " " + String(failure.error || "")).toLowerCase()
    var name = String(commandName || "").toLowerCase()
    return text.indexOf("unknown command \"" + name + "\"") !== -1
      || text.indexOf("unknown command '" + name + "'") !== -1
  }

  function fetchNotifications(withAccountFilter) {
    _notificationsOutput = ""
    _notificationsError = ""
    notificationProcess.command = Model.boxCommand(notificationLimit, withAccountFilter)
    notificationProcess.session = _session
    notificationProcess.running = true
    laterProcess.command = Model.keptBoxCommand("laterbox", notificationLimit, withAccountFilter)
    laterProcess.session = _session
    laterProcess.running = true
    asideProcess.command = Model.keptBoxCommand("asidebox", notificationLimit, withAccountFilter)
    asideProcess.session = _session
    asideProcess.running = true
    bubbleProcess.command = Model.keptBoxCommand("bubblebox", notificationLimit, withAccountFilter)
    bubbleProcess.session = _session
    bubbleProcess.running = true
  }

  // A kept box read: its threads replace the old ones. A failed read keeps what was
  // shown (the Imbox's own read reports errors; these tabs are a reminder, not mail).
  function finishKeptBox(box, exitCode, stdout) {
    if (exitCode !== 0) return
    var parsed = Model.parseNotifications(stdout, notificationLimit, accounts)
    if (!parsed.ok) return
    var items = Model.sortNotifications(parsed.items)
    if (box === "laterbox") laterNotifications = items
    else if (box === "asidebox") asideNotifications = items
    else if (box === "bubblebox") bubbleNotifications = items
  }

  // A signed-out CLI, wherever a request found that out: nothing to read,
  // and nothing to watch with — the watch would only exit the same way. Everything read
  // for the person who was signed in goes, so none of it shows for whoever signs in next.
  // (Accounts stay until the next read replaces them; sends waiting keep their text.)
  // Bumped at each sign-out: a read started before it is dropped when it ends.
  property int _session: 0

  // The panel lets go of what it shows for that person (an open email, a search typed).
  signal sessionEnded()

  // The account list read: false when it is someone else's (none of the same accounts, or
  // none at all where there were some), with no sign-out seen in between. What was kept
  // for the one before then goes, as at a sign-out (held sends become their drafts), and
  // the read starts over for the new one. After that the identity is "", so a list that
  // stays empty is taken as it is the next time: no endless restarts.
  function acceptAccounts(list) {
    var who = Model.accountIdentity(list)
    if (identity !== "" && !Model.sameOwner(identity, who)) {
      signedOut()
      Qt.callLater(refresh)
      return false
    }
    accounts = list
    // Set before accountsKnown, which wakes the panel to offer drafts back.
    identity = who
    identityCheckedMs = Date.now()
    accountsKnown = true
    return true
  }

  function signedOut() {
    _session += 1
    accounts = []
    accountsKnown = false
    identity = ""
    identityCheckedMs = 0
    authenticated = false
    // Seen marks still waiting are not sent for a signed-out CLI; one running is let go.
    _readQueue = []
    _readingNotification = null
    // A held line ("Sending reply in 1 s") has no one left to replace it.
    actionStatusTimer.stop()
    actionStatus = ""
    refreshing = false
    stopWatch()
    notifications = []
    laterNotifications = []
    asideNotifications = []
    bubbleNotifications = []
    feedNotifications = null
    trailNotifications = null
    screenerItems = null
    screenerCount = 0
    _searchRequest++
    _searchHeld = null
    searchItems = null
    searching = false
    searchNote = ""
    _myAddresses = null
    _myAddressesAt = 0
    _glanceAtMs = 0
    glanceRetry.stop()
    _glanceRetried = ({})
    _glanceRetryBoxes = []
    rowActions.forgetAccountData()
    clearDeliveryOffer()
    sessionEnded()
  }

  function startWatch(resumeRateLimited) {
    if (_watchRateLimited && resumeRateLimited !== true) return
    if (!active || !probed || !installed || cliOutdated || !authenticated || watchProcess.running) return
    watchRestartTimer.stop()
    _watchLastStderr = ""
    watchError = ""
    _watchEventWindowStartedAtMs = 0
    _watchEventCount = 0
    _watchRateLimited = false
    watchStartedAtMs = Date.now()
    watchProcess.command = Model.watchCommand()
    watchProcess.running = true
  }

  function stopWatch() {
    watchRestartTimer.stop()
    _watchRateLimited = false
    _watchEventWindowStartedAtMs = 0
    _watchEventCount = 0
    watchDebounce.stop()
    toastDebounce.stop()
    _toastQueue = []
    connected = false
    if (watchProcess.running) {
      _watchStopping = true
      watchProcess.running = false
    }
  }

  // A line from the watch. "ready" and "resync" are wake-ups like any change —
  // the read on "ready" is the one that closes the startup gap — while
  // "disconnected" only turns the live state off: there is nothing new to read
  // until the watch catches up and says "ready" again. Wake-ups are debounced,
  // so a burst of changes costs one read, plus one follow-up when changes land
  // while a read is in flight, since that read may predate them. A line the
  // CLI calls new mail in the Imbox is also a toast, when toasts are on.
  function watchEvent(line) {
    if (_watchRateLimited) return
    var source = String(line || "")
    if (source.length === 0) return

    var now = Date.now()
    if (_watchEventWindowStartedAtMs <= 0
        || now - _watchEventWindowStartedAtMs >= watchEventWindowMs) {
      _watchEventWindowStartedAtMs = now
      _watchEventCount = 0
    }
    _watchEventCount++
    if (_watchEventCount > watchEventLimit) {
      _watchRateLimited = true
      connected = false
      watchDebounce.stop()
      watchError = "HEY live updates paused after too many events"
      if (watchProcess.running) watchProcess.running = false
      refresh()
      return
    }

    var event = Model.watchLine(source)
    if (event === null) return
    watchError = ""
    if (event.change === "disconnected") {
      connected = false
      return
    }
    if (event.change === "ready") connected = true
    if (notify && Model.newImboxMail(event)) collectToast(event)
    watchDebounce.interval = watchDebounceMs
    watchDebounce.restart()
  }

  function collectToast(event) {
    var queue = _toastQueue.slice(0, Model.maximumToastPostings)
    if (queue.length < Model.maximumToastPostings) {
      queue.push({
        boxName: Model.cleanText(event.boxName, Model.remoteNameCharacterLimit),
        posting: event.posting
      })
    }
    _toastQueue = queue
    toastDebounce.interval = toastDebounceMs
    toastDebounce.restart()
  }

  // One toast for whatever collected: Sender — Subject for one thread, a count
  // with the first senders for more, replacing the last toast while its id is
  // recent enough to trust. A send still in flight keeps the queue for the
  // next turn of the debounce rather than dropping it.
  function sendToast() {
    if (_toastQueue.length === 0) return
    if (toastProcess.running) {
      toastDebounce.restart()
      return
    }
    var postings = []
    for (var i = 0; i < _toastQueue.length && i < Model.maximumToastPostings; i++) postings.push(_toastQueue[i].posting)
    var toast = Model.composeMailToast(_toastQueue[0].boxName, postings)
    _toastQueue = []
    _toastOutput = ""
    toastProcess.command = Model.boundedCaptureCommand(
      Model.toastCommand(toast.headline, toast.description,
        Model.replaceableToastId(_toastId, _toastAtMs, Date.now()), openAction,
        toast.targetUrl, toast.topicId, toast.accountId, toast.title),
      Model.cliErrorByteLimit, Model.cliErrorByteLimit)
    toastProcess.running = true
  }

  // -p printed the daemon's id for the toast, which is what -r replaces next
  // time. A send that failed is not the panel's error: the next burst toasts
  // again.
  function toastSent(exitCode, stdout) {
    var id = parseInt(String(stdout || "").trim(), 10)
    if (exitCode === 0 && isFinite(id) && id > 0) {
      _toastId = id
      _toastAtMs = Date.now()
    }
  }

  function watchExited(exitCode) {
    connected = false
    watchDebounce.stop()
    if (_watchStopping) {
      // The service stopped it — signed out, the CLI gone, a local instance
      // going inert. Not an error, and nothing to restart.
      _watchStopping = false
      return
    }
    if (_watchRateLimited) {
      watchRestartMs = watchAbuseRestartMs
      watchRestartTimer.interval = watchRestartMs
      watchRestartTimer.restart()
      return
    }
    var stderr = _watchLastStderr
    var failure = Model.parseFailure("", stderr)
    if (Model.isAuthError(failure.code)) {
      // Signed out: the next probe that says otherwise starts the watch again.
      signedOut()
      return
    }
    if (Model.cliTooOld("", stderr)) {
      // Nothing to retry until the CLI is upgraded; the next refresh's probe
      // tries again, by which time it may have been.
      lastError = Model.cliTooOldMessage
      watchError = Model.cliTooOldMessage
      return
    }
    watchError = conciseError(failure.error || stderr, "HEY live updates stopped")
    // A run that lasted a while resets the backoff; a quick exit doubles it.
    var ranForMs = Date.now() - watchStartedAtMs
    watchRestartMs = ranForMs > 60000 ? 2000 : Math.min(60000, Math.max(2000, watchRestartMs * 2))
    watchRestartTimer.interval = watchRestartMs
    watchRestartTimer.restart()
  }

  function finishRefresh(items) {
    notifications = Model.sortNotifications(items)
    refreshing = false
    lastUpdated = new Date()
  }

  // `via` ("tui", "app", "browser") overrides the setting for one open: the
  // panel opens a left click in the TUI and a right click in the app.
  function openNotification(item, via) {
    if (!item) return
    var openAction = via || root.openAction
    if (openAction === "tui") {
      var topicId = Model.topicIdFromUrl(item.url)
      var remoteCommand = Model.tuiRemoteCommand(topicId, item.accountId, item.title)
      if (remoteCommand.length > 0) Quickshell.execDetached(remoteCommand)
      Quickshell.execDetached(Model.tuiFocusCommand(topicId, item.accountId, item.title))
      Quickshell.execDetached(Model.focusWhenShownCommand("org.omarchy.hey"))
    } else if (item.url) {
      var url = Model.heyBrowserUrl(item.url)
      if (openAction === "app") Quickshell.execDetached(["omarchy-launch-webapp", url])
      else Qt.openUrlExternally(url)
    }
    // HEY keeps Bubbled Up as a special unseen state. Marking it seen pops
    // it, so opening alone must leave that explicit action to the user.
    if (item.unread && !item.bubbledUp) markRead(item)
  }

  function openScreener(via) {
    var openAction = via || root.openAction
    if (openAction === "tui") {
      Quickshell.execDetached(Model.tuiScreenerRemoteCommand())
      Quickshell.execDetached(Model.tuiScreenerFocusCommand())
      Quickshell.execDetached(Model.focusWhenShownCommand("org.omarchy.hey"))
    } else if (openAction === "app") {
      Quickshell.execDetached(["omarchy-launch-webapp", Model.heyScreenerUrl])
    } else {
      Quickshell.execDetached(["xdg-open", Model.heyScreenerUrl])
    }
  }

  function markRead(item) {
    if (!item || !item.unread) return
    var current = null
    for (var i = 0; i < notifications.length; i++) {
      if (String(notifications[i].id) === String(item.id) && notifications[i].unread) {
        current = notifications[i]
        break
      }
    }
    if (!current) return

    setReadOptimistically(current)
    var queue = _readQueue.slice()
    queue.push(current)
    _readQueue = queue
    runNextRead()
  }

  // A box whose read failed is tried again once, on its own: { feedbox: true } once its
  // retry is spent, until it is read well again. One box failing for good can't keep the
  // other, or itself, asking every five seconds.
  property var _glanceRetried: ({})
  property var _glanceRetryBoxes: []

  property int glanceRetryMs: 5000

  Timer {
    id: glanceRetry
    interval: root.glanceRetryMs
    onTriggered: {
      var boxes = root._glanceRetryBoxes
      root._glanceRetryBoxes = []
      if (root.active && root.authenticated) root.readGlanceBoxes(boxes)
    }
  }

  // The row menu's actions (RowActions.qml), and what they ask of the service:
  // the status line, and a row's change shown before HEY answers.
  property alias actions: rowActions

  // After a move to The Feed or Paper Trail: "always send their email there?" under the
  // panel's header (RowMenu.deliveryOffer), until answered, undone, or 30 s pass.
  property var deliveryOffer: null

  Timer {
    id: deliveryOfferTimer
    interval: 30000
    onTriggered: root.deliveryOffer = null
  }

  function offerDelivery(offer) {
    deliveryOffer = offer || null
    if (deliveryOffer) deliveryOfferTimer.restart()
  }

  function clearDeliveryOffer() {
    deliveryOfferTimer.stop()
    deliveryOffer = null
  }

  function answerDelivery(yes) {
    var offer = deliveryOffer
    clearDeliveryOffer()
    if (yes && offer) rowActions.runDelivery(offer)
  }

  function holdActionStatus(text) {
    actionStatusTimer.stop()
    actionStatus = String(text || "")
  }

  function flashActionStatus(text) {
    actionStatus = String(text || "")
    actionStatusTimer.restart()
  }

  // A failed change: say so, and re-read, which puts back what the panel showed early.
  function failAction(message) {
    lastError = String(message || "HEY request failed")
    actionStatus = lastError
    actionStatusTimer.restart()
    refreshAfterRead.restart()
  }

  // As with mark-as-seen: the cable reports a change; re-read when nothing is listening.
  function settleAfterAction(failed) {
    if (!connected || failed === true) refreshAfterRead.restart()
  }

  // At most every two minutes (or minAgeMs, when the Feed or Paper Trail tab is looked
  // at): the newest 50 of each, every account. They are the live line's facts and the
  // panel's Feed and Paper Trail tabs.
  function readGlance(minAgeMs) {
    var age = minAgeMs === undefined ? 120000 : minAgeMs
    if (!active || !authenticated || Date.now() - _glanceAtMs < age) return
    _glanceAtMs = Date.now()
    readGlanceBoxes(["feedbox", "trailbox"])
  }

  // Each box's reads are numbered: an answer that comes after a newer read was asked for
  // (a change, then its undo) is dropped, retry bookkeeping and all, so it can't put back
  // what the newer one replaced.
  property var _glanceReadNumber: ({})

  function readGlanceBoxes(boxes) {
    // A retry still waiting for one of these boxes is not needed now (and would number
    // itself past this read, dropping its answer).
    var waiting = _glanceRetryBoxes.filter(function(box) { return boxes.indexOf(box) === -1 })
    if (waiting.length !== _glanceRetryBoxes.length) {
      _glanceRetryBoxes = waiting
      if (waiting.length === 0) glanceRetry.stop()
    }
    boxes.forEach(function(box) {
      var number = (root._glanceReadNumber[box] || 0) + 1
      root._glanceReadNumber[box] = number
      rowActions.call(["hey", "box", "view", box, "--limit", "50", "--account=all"], "", rowActions.stillCurrent(function(exitCode, stdout) {
        if (root._glanceReadNumber[box] !== number) return
        var parsed = exitCode === 0 ? Model.parseNotifications(stdout, 50, root.accounts) : { ok: false }
        var retried = {}
        for (var key in root._glanceRetried) retried[key] = root._glanceRetried[key]
        if (!parsed.ok) {
          // A failed read (HEY busy just after a restart, say) is tried again soon, once,
          // and at once the next time the panel asks.
          root._glanceAtMs = 0
          if (retried[box] !== true) {
            retried[box] = true
            root._glanceRetried = retried
            if (root._glanceRetryBoxes.indexOf(box) === -1) root._glanceRetryBoxes = root._glanceRetryBoxes.concat([box])
            glanceRetry.restart()
          }
          return
        }
        delete retried[box]
        root._glanceRetried = retried
        var items = Model.sortNotifications(parsed.items)
        if (box === "feedbox") root.feedNotifications = items
        else root.trailNotifications = items
      }))
    })
  }

  function withoutRow(list, id) {
    if (list === null) return null
    var out = []
    for (var i = 0; i < list.length; i++) if (String(list[i].id) !== String(id)) out.push(list[i])
    return out
  }

  function dropRow(id) {
    notifications = withoutRow(notifications, id)
    laterNotifications = withoutRow(laterNotifications, id)
    asideNotifications = withoutRow(asideNotifications, id)
    bubbleNotifications = withoutRow(bubbleNotifications, id)
    feedNotifications = withoutRow(feedNotifications, id)
    trailNotifications = withoutRow(trailNotifications, id)
    screenerItems = withoutRow(screenerItems, id)
  }

  // The Screener's senders, for the panel's Screener tab (the same account the
  // count reads). The count follows the list.
  function readScreener() {
    if (!active || !authenticated) return
    rowActions.call(["hey", "screener", "list"], "", rowActions.stillCurrent(function(exitCode, stdout) {
      var items = exitCode === 0 ? RowMenu.parseScreener(stdout) : null
      if (items === null) {
        if (root.screenerItems === null) root.screenerItems = []
        return
      }
      root.screenerItems = items
      root.screenerCount = items.length
    }))
  }

  // Search as typed (the panel waits for a pause). An answer to an older query is
  // dropped. from:me / to:me first read your addresses (accounts, then contacts).
  function search(text) {
    var request = ++_searchRequest
    _searchHeld = null
    var query = Search.parseQuery(text)
    searchNote = query.error
    if (Search.isEmpty(query)) {
      searching = false
      searchItems = null
      return
    }
    searching = true
    // Until the account list is in, a search can't say which accounts to cover: it waits
    // for the list (onAccountsKnownChanged), read again now if no read is under way.
    if (!accountsKnown) {
      _searchHeld = String(text)
      // refresh() waits for anything else still running (refreshPending).
      if (!probeProcess.running && !accountsProcess.running) refresh()
      return
    }
    if (Search.needsMe(query) && myAddressesStale()) {
      readMyAddresses(function() { if (request === root._searchRequest) root.runSearch(request, query) })
      return
    }
    runSearch(request, query)
  }

  function myAddressesStale() {
    return _myAddresses === null || Date.now() - _myAddressesAt > 24 * 3600 * 1000
  }

  function readMyAddresses(done) {
    rowActions.call(["hey", "account", "list"], "", function(accountsExit, accountsOut) {
      rowActions.call(["hey", "contact", "list", "--all"], "", rowActions.stillCurrent(function(contactsExit, contactsOut) {
        var found = Search.myAddresses(accountsExit === 0 ? accountsOut : "", contactsExit === 0 ? contactsOut : "")
        if (found.length > 0) {
          root._myAddresses = found
          root._myAddressesAt = Date.now()
        } else if (root._myAddresses === null) root._myAddresses = []
        if (done) done()
      }))
    })
  }

  // collection: reads that collection (HEY's search cannot filter by one) and narrows it
  // here (Search.filterCollection).
  // Searches cover every account (as the Imbox and the search chips do), not the CLI's
  // default one.
  readonly property string searchScope: accountCount > 0 ? "all" : ""
  // A search typed before the account list came in, run once it has (null: none).
  property var _searchHeld: null
  // The account list could not be read (or the CLI check before it failed): a search
  // waiting for it stops and says so (the next one typed asks for the list again).
  function dropHeldSearch() {
    if (_searchHeld === null) return
    _searchHeld = null
    searching = false
    searchItems = []
    if (searchNote === "") searchNote = "Could not read your HEY accounts to search them. Try again."
  }

  onAccountsKnownChanged: {
    if (!accountsKnown || _searchHeld === null) return
    var text = _searchHeld
    _searchHeld = null
    search(text)
  }

  function runCollectionSearch(request, query) {
    rowActions.call(["hey", "collection", "list", "--all"], searchScope, function(listExit, listOut, listErr) {
      if (request !== root._searchRequest) return
      var found = listExit === 0 ? Search.findCollection(listOut, query.collection)
        : { error: rowActions.errorText(listOut, listErr, "HEY collections could not be read") }
      if (found.error) {
        root.searching = false
        root.searchItems = []
        if (root.searchNote === "") root.searchNote = found.error
        return
      }
      // The newest collectionReadLimit threads, with a capture limit that holds them.
      rowActions.call(["hey", "collection", "view", found.id, "--limit", String(Search.collectionReadLimit)], searchScope, function(exitCode, stdout, stderr) {
        if (request !== root._searchRequest) return
        var rows = exitCode === 0 ? Search.parseCollection(stdout) : null
        root.searching = false
        root.searchItems = rows === null ? [] : Search.filterCollection(rows, query, root.meAddresses)
        if (rows === null && root.searchNote === "") root.searchNote = rowActions.errorText(stdout, stderr, "HEY collection could not be read")
        else if (root.searchNote === "") root.searchNote = Search.collectionShortfall(stdout)
      }, Search.collectionByteLimit)
    })
  }

  function runSearch(request, query) {
    if (query.collection !== "") { runCollectionSearch(request, query); return }
    var commands = Search.commands(query, meAddresses)
    var lists = []
    var state = { left: commands.length, error: "" }
    var finish = function(index, exitCode, stdout, stderr) {
      if (request !== root._searchRequest) return
      var rows = exitCode === 0 ? Search.parseResults(stdout) : null
      if (rows === null) state.error = rowActions.errorText(stdout, stderr, "HEY search failed")
      else lists[index] = rows
      if (--state.left > 0) return
      root.searching = false
      root.searchItems = Search.merge(lists)
      if (root.searchNote === "" && state.error !== "" && root.searchItems.length === 0) root.searchNote = state.error
    }
    for (var i = 0; i < commands.length; i++) {
      (function(index) {
        rowActions.call(commands[index], root.searchScope, function(exitCode, stdout, stderr) { finish(index, exitCode, stdout, stderr) })
      })(i)
    }
  }

  function withUnread(list, id, unread) {
    if (list === null) return null
    var out = []
    for (var i = 0; i < list.length; i++) {
      if (String(list[i].id) !== String(id)) { out.push(list[i]); continue }
      var copy = {}
      for (var key in list[i]) copy[key] = list[i][key]
      copy.unread = unread
      out.push(copy)
    }
    return out
  }

  function setRowUnread(id, unread) {
    notifications = withUnread(notifications, id, unread)
    laterNotifications = withUnread(laterNotifications, id, unread)
    asideNotifications = withUnread(asideNotifications, id, unread)
    bubbleNotifications = withUnread(bubbleNotifications, id, unread)
    feedNotifications = withUnread(feedNotifications, id, unread)
    trailNotifications = withUnread(trailNotifications, id, unread)
  }

  // An email outside the Imbox (the Feed, Paper Trail, the kept boxes) marked seen
  // when read or middle-clicked: shown at once, no status line. The Imbox's own go through
  // markRead (which pops a Bubbled Up one: reading leaves those alone before calling here).
  // A failed mark turns the row unseen again and says why.
  function markSeen(item) {
    if (!item || !item.unread) return
    for (var i = 0; i < notifications.length; i++) {
      if (String(notifications[i].id) === String(item.id)) { markRead(item); return }
    }
    setRowUnread(item.id, false)
    rowActions.call(["hey", "seen", String(item.id)], item.accountId, rowActions.stillCurrent(function(exitCode, stdout, stderr) {
      if (exitCode === 0) return
      root.setRowUnread(item.id, true)
      root.failAction(rowActions.errorText(stdout, stderr, "Could not mark it seen"))
    }))
  }

  function setReadOptimistically(item) {
    var changed = []
    for (var i = 0; i < notifications.length; i++) {
      var existing = notifications[i]
      if (String(existing.id) === String(item.id) && existing.unread) {
        var replacement = {}
        for (var key in existing) replacement[key] = existing[key]
        replacement.unread = false
        changed.push(replacement)
      } else {
        changed.push(existing)
      }
    }
    notifications = changed
  }

  function runNextRead() {
    if (readProcess.running || _readQueue.length === 0 || !authenticated) return
    var queue = _readQueue.slice()
    _readingNotification = queue.shift()
    _readQueue = queue
    _readOutput = ""
    _readError = ""
    actionStatusTimer.stop()
    actionStatus = "Marking email as seen…"
    var command = ["hey", "seen", String(_readingNotification.id)]
    if (accountCount > 0 && String(_readingNotification.accountId || "") !== "") {
      command.push("--account", String(_readingNotification.accountId))
    }
    command.push("--json")
    readProcess.command = Model.boundedCaptureCommand(
      command, Model.cliResponseByteLimit, Model.cliErrorByteLimit)
    readProcess.session = _session
    readProcess.running = true
  }

  // Flipping the toasts only gates what the watch's lines do; the watch itself
  // runs on. Off drops whatever was about to toast.
  onNotifyChanged: {
    if (notify) return
    toastDebounce.stop()
    _toastQueue = []
  }

  onActiveChanged: if (!active) stopWatch()

  // The follow-up refresh starts on the next turn of the event loop rather than
  // inside busy's own change handler: refresh() flips the processes busy is
  // made of, and doing that while busy is still being notified is a binding loop.
  onBusyChanged: {
    if (busy || !refreshPending) return
    refreshPending = false
    refreshSoon.restart()
  }

  // The timer periodically rechecks the full panel data alongside the live watch.
  Timer {
    id: refreshTimer
    interval: root.refreshIntervalSec * 1000
    repeat: true
    running: root.active
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    id: watchRestartTimer
    repeat: false
    onTriggered: root.startWatch(true)
  }

  Timer {
    id: watchDebounce
    repeat: false
    onTriggered: root.refresh()
  }

  Timer {
    id: toastDebounce
    repeat: false
    onTriggered: root.sendToast()
  }

  Process {
    id: toastProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: toastStdout
      waitForEnd: true
      onStreamFinished: root._toastOutput = text
    }
    onExited: function(exitCode) {
      root.toastSent(exitCode, String(toastStdout.text || root._toastOutput || ""))
    }
  }

  Timer {
    id: refreshSoon
    interval: 0
    repeat: false
    onTriggered: root.refresh()
  }

  Process {
    id: watchProcess
    running: false
    command: []
    stdout: SplitParser {
      onRead: function(data) { root.watchEvent(data) }
    }
    // Only the last line matters: the CLI's error envelope when the watch
    // exits. A collector would hold a long run's warnings in memory for days.
    stderr: SplitParser {
      onRead: function(data) {
        root._watchLastStderr = Model.boundedString(data, Model.remoteErrorCharacterLimit)
      }
    }
    onExited: function(exitCode, exitStatus) { root.watchExited(exitCode) }
  }

  Timer {
    id: refreshAfterRead
    interval: 1200
    repeat: false
    onTriggered: root.refresh()
  }

  Timer {
    id: actionStatusTimer
    interval: 2200
    repeat: false
    onTriggered: root.actionStatus = ""
  }

  Process {
    id: probeProcess
    running: false
    command: Model.probeCommand
    stdout: StdioCollector {
      id: probeStdout
      waitForEnd: true
      onStreamFinished: root._probeOutput = text
    }
    stderr: StdioCollector {
      id: probeStderr
      waitForEnd: true
      onStreamFinished: root._probeErrorOutput = text
    }
    property int session: -1
    onExited: function(exitCode) {
      // Started before a sign-out (say the watch saw the sign-in end): it cannot sign
      // anyone back in. The next refresh probes again.
      if (session !== root._session) {
        root.refreshing = false
        return
      }
      root.finishProbe(
        exitCode,
        String(probeStdout.text || root._probeOutput || ""),
        String(probeStderr.text || root._probeErrorOutput || ""))
    }
  }

  Process {
    id: accountsProcess
    running: false
    command: Model.boundedCaptureCommand(
      root.accountListCommands[root._accountListCommandIndex],
      Model.cliResponseByteLimit, Model.cliErrorByteLimit)
    stdout: StdioCollector {
      id: accountsStdout
      waitForEnd: true
      onStreamFinished: root._accountsOutput = text
    }
    stderr: StdioCollector {
      id: accountsStderr
      waitForEnd: true
      onStreamFinished: root._accountsError = text
    }
    property int session: -1
    onExited: function(exitCode) {
      if (session !== root._session) return
      var stdout = String(accountsStdout.text || root._accountsOutput || "")
      var stderr = String(accountsStderr.text || root._accountsError || "")
      if (exitCode !== 0 && Model.isAuthError(Model.parseFailure(stdout, stderr).code)) {
        root.signedOut()
        return
      }
      if (exitCode !== 0) {
        if (root.accountsCommandUnavailable(stdout, stderr,
            root.accountListCommands[root._accountListCommandIndex][1])) {
          if (root._accountListCommandIndex + 1 < root.accountListCommands.length) {
            root._accountListCommandIndex++
            root._accountsOutput = ""
            root._accountsError = ""
            accountsProcess.command = Model.boundedCaptureCommand(
              root.accountListCommands[root._accountListCommandIndex],
              Model.cliResponseByteLimit, Model.cliErrorByteLimit)
            accountsProcess.session = root._session
            accountsProcess.running = true
          } else {
            if (root.acceptAccounts([])) root.fetchNotifications(false)
          }
        } else {
          root.lastError = root.conciseError(stderr || stdout, "Could not list HEY accounts")
          root.refreshing = false
          root.dropHeldSearch()
        }
        return
      }

      var parsed = Model.parseAccounts(stdout)
      if (!parsed.ok) {
        root.lastError = root.conciseError(parsed.error, "Could not list HEY accounts")
        root.refreshing = false
        root.dropHeldSearch()
        return
      }
      if (root.acceptAccounts(parsed.accounts)) root.fetchNotifications(true)
    }
  }

  Process {
    id: notificationProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: notificationsStdout
      waitForEnd: true
      onStreamFinished: root._notificationsOutput = text
    }
    stderr: StdioCollector {
      id: notificationsStderr
      waitForEnd: true
      onStreamFinished: root._notificationsError = text
    }
    property int session: -1
    onExited: function(exitCode) {
      if (session !== root._session) return
      var stdout = String(notificationsStdout.text || root._notificationsOutput || "")
      var stderr = String(notificationsStderr.text || root._notificationsError || "")
      if (exitCode !== 0) {
        var failure = Model.parseFailure(stdout, stderr)
        if (Model.isAuthError(failure.code)) {
          root.signedOut()
          return
        }
        if (Model.cliTooOld(stdout, stderr)) root.lastError = Model.cliTooOldMessage
        else root.lastError = root.conciseError(failure.error || stderr || stdout, "Could not list HEY emails")
        root.refreshing = false
        return
      }

      var parsed = Model.parseNotifications(stdout, root.notificationLimit, root.accounts)
      if (!parsed.ok) {
        root.lastError = parsed.error
        root.refreshing = false
        return
      }
      root.finishRefresh(parsed.items)
    }
  }

  Process {
    id: laterProcess
    running: false
    command: []
    stdout: StdioCollector { id: laterStdout; waitForEnd: true }
    property int session: -1
    onExited: function(exitCode) { if (session === root._session) root.finishKeptBox("laterbox", exitCode, String(laterStdout.text || "")) }
  }

  Process {
    id: asideProcess
    running: false
    command: []
    stdout: StdioCollector { id: asideStdout; waitForEnd: true }
    property int session: -1
    onExited: function(exitCode) { if (session === root._session) root.finishKeptBox("asidebox", exitCode, String(asideStdout.text || "")) }
  }

  Process {
    id: bubbleProcess
    running: false
    command: []
    stdout: StdioCollector { id: bubbleStdout; waitForEnd: true }
    property int session: -1
    onExited: function(exitCode) { if (session === root._session) root.finishKeptBox("bubblebox", exitCode, String(bubbleStdout.text || "")) }
  }

  Process {
    id: screenerProcess
    running: false
    // The CLI's cheap count request; no token ever leaves its credential store.
    command: Model.boundedCaptureCommand(
      ["hey", "screener", "list", "--count", "--json"],
      Model.cliResponseByteLimit, Model.cliErrorByteLimit)
    stdout: StdioCollector {
      id: screenerStdout
      waitForEnd: true
      onStreamFinished: root._screenerOutput = text
    }
    stderr: StdioCollector {
      id: screenerStderr
      waitForEnd: true
      onStreamFinished: root._screenerError = text
    }
    property int session: -1
    onExited: function(exitCode) {
      if (session !== root._session) return
      var stdout = String(screenerStdout.text || root._screenerOutput || "")
      var stderr = String(screenerStderr.text || root._screenerError || "")
      if (exitCode !== 0) {
        root.screenerCount = 0
        root.lastError = root.conciseError(Model.parseFailure(stdout, stderr).error || stderr || stdout, "Could not load the HEY Screener count")
        return
      }

      var parsed = Model.parseScreenerCount(stdout)
      // A changed count re-reads the list, once the Screener tab has been looked at.
      if (parsed.ok && root.screenerItems !== null && parsed.count !== root.screenerItems.length) Qt.callLater(root.readScreener)
      if (parsed.ok) root.screenerCount = parsed.count
      else {
        root.screenerCount = 0
        root.lastError = parsed.error
      }
    }
  }

  Process {
    id: setupLockProcess
    running: false
    command: Model.setupLockCheckCommand()
    onExited: function(exitCode) {
      // Exit 0 acquired the lock, so no setup process holds it. Any other
      // result fails closed and keeps duplicate authentication blocked.
      root.setupRunning = exitCode !== 0
    }
  }

  Process {
    id: readProcess
    running: false
    command: []
    stdout: StdioCollector {
      id: readStdout
      waitForEnd: true
      onStreamFinished: root._readOutput = text
    }
    stderr: StdioCollector {
      id: readStderr
      waitForEnd: true
      onStreamFinished: root._readError = text
    }
    property int session: -1
    onExited: function(exitCode) {
      // One from before a sign-out: its answer is dropped, but seen marks asked for since
      // (after signing back in) waited for it to end.
      if (session !== root._session) { Qt.callLater(root.runNextRead); return }
      var stdout = String(readStdout.text || root._readOutput || "")
      var stderr = String(readStderr.text || root._readError || "")
      if (exitCode !== 0) {
        root.lastError = root.conciseError(Model.parseFailure(stdout, stderr).error || stderr || stdout, "Could not mark the email as seen")
        root.actionStatus = root.lastError
      } else {
        root.actionStatus = "Marked as seen"
      }
      actionStatusTimer.restart()
      root._readingNotification = null
      // The cable reports our own mark-as-seen back within a second; the
      // delayed re-read is for when nothing is listening — and for a request
      // that failed, which the cable has nothing to report and the panel
      // has already marked seen.
      if (root._readQueue.length > 0) root.runNextRead()
      else if (!root.connected || exitCode !== 0) refreshAfterRead.restart()
    }
  }

  RowActions {
    id: rowActions
    service: root
  }
}
