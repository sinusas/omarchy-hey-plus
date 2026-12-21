import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "RowMenu.js" as RowMenu
import "LiveFacts.js" as LiveFacts

Panel {
  id: root
  moduleName: "io.github.sinusas.hey-plus"
  ipcTarget: "io.github.sinusas.hey-plus"
  manageIpc: false

  property int selectedIndex: 0
  property bool cursorActive: false
  property double nowMs: Date.now()
  readonly property string accountFilter: service.accountFilter
  property string stateFilter: "unread"
  property bool settingsOpen: false
  property bool pendingSettingsOpen: false

  readonly property var clickActionOptions: [
    { value: "app", label: "HEY App" },
    { value: "tui", label: "HEY Terminal UI" },
    { value: "browser", label: "Browser" }
  ]
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // "later", "aside" and "bubble" show the Reply Later, Set Aside and Bubble Up
  // boxes, every thread; "feed" and "trail" the newest 50 of The Feed and Paper Trail.
  // "screener" the senders waiting in the Screener (rows whose id is the sender's clearance).
  // "search" the Search tab's results (Search.js).
  readonly property var filteredNotifications: stateFilter === "screener"
    ? (service.screenerItems || [])
    : stateFilter === "search"
    ? (service.searchItems || [])
    : stateFilter === "feed"
    ? Model.filterNotifications(service.feedNotifications || [], accountFilter, "all")
    : stateFilter === "trail"
    ? Model.filterNotifications(service.trailNotifications || [], accountFilter, "all")
    : stateFilter === "later"
    ? Model.filterNotifications(service.laterNotifications, accountFilter, "all")
    : stateFilter === "aside"
      ? Model.filterNotifications(service.asideNotifications, accountFilter, "all")
      : stateFilter === "bubble"
        ? Model.filterNotifications(service.bubbleNotifications, accountFilter, "all")
        : Model.filterNotifications(service.notifications, accountFilter, stateFilter)
  readonly property var accountFilterOptions: Model.accountFilterOptions(service.accounts)

  readonly property var accountDropdownOptions: {
    var options = accountFilterOptions
    var out = []
    for (var i = 0; i < options.length; i++) {
      var count = accountUnreadCount(options[i].value)
      out.push({
        value: options[i].value,
        label: options[i].label,
        badge: count > 0 ? String(count) : ""
      })
    }
    return out
  }

  readonly property bool otherAccountsUnread: {
    if (accountFilter === "") return false
    for (var i = 0; i < service.notifications.length; i++) {
      var item = service.notifications[i]
      if (item.unread === true && String(item.accountId || "") !== accountFilter) return true
    }
    return false
  }

  property int phraseIndex: 0
  // Instead of upstream's phrases (the loading ones and "Designed & built by
  // 37signals"), the line under HEY rotates through live facts about the mail (LiveFacts.js).
  readonly property var factsData: ({
    imbox: service.notifications,
    aside: service.asideNotifications,
    later: service.laterNotifications,
    bubble: service.bubbleNotifications,
    feed: service.feedNotifications,
    trail: service.trailNotifications,
    screener: service.screenerCount,
    nowMs: nowMs
  })
  readonly property var liveFacts: LiveFacts.liveFacts(factsData)
  readonly property bool watchPaused: !service.connected && service.watchError !== ""
  // Guard on needsSetup: the setup-state retry timer probes every few seconds.
  // A status or error line holds still until it clears.
  readonly property var activePhrases: {
    if (needsSetup || service.actionStatus !== "" || service.lastError !== "") return []
    if (watchPaused) return []
    // The "Line under HEY" setting.
    if (service.factsLine === "off") return []
    // One fact held still: the Imbox's new count ("first"), or who wrote last (the count
    // while the Imbox is empty).
    if (service.factsLine === "first") return [LiveFacts.imboxFact(factsData)]
    if (service.factsLine === "latest") return [LiveFacts.latestFact(factsData) || LiveFacts.imboxFact(factsData)]
    return liveFacts
  }
  readonly property bool rotatingPhrases: activePhrases.length > 0

  readonly property string heroStatusText: {
    if (service.actionStatus !== "") return service.actionStatus
    if (service.lastError !== "") return service.lastError
    if (rotatingPhrases) return activePhrases[phraseIndex % activePhrases.length]
    if (watchPaused) return "Live updates paused — " + service.watchError
    return ""
  }

  // One service per shell: the shell instantiates Service.qml once for the
  // plugin and every bar widget — one per monitor — reads that instance, so
  // one `hey watch` runs however many bars there are. A shell without service
  // support gets a widget-local instance instead.
  readonly property var sharedService: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(moduleName) : null
  readonly property var service: sharedService || localService

  // The shell injects settings into widgets, not services: push them across.
  function pushSettings() { if (service) service.settings = settings }
  onSettingsChanged: pushSettings()
  onServiceChanged: pushSettings()
  Component.onCompleted: pushSettings()

  function resetFilteredView() {
    selectedIndex = 0
    cursorActive = false
    pointerGate.reset()
    if (panelFlick) panelFlick.contentY = 0
    Qt.callLater(function() {
      if (panelFlick) panelFlick.contentY = 0
    })
  }

  function setAccountFilter(value) {
    service.setAccountFilter(value)
    resetFilteredView()
  }

  // The search button toggles: closing Search goes back to the tab before it. The
  // query and results wait there; after five minutes away (another tab, or the panel
  // closed) the next visit starts empty.
  property string filterBeforeSearch: "unread"
  property double searchLeftAt: 0
  // The "Keep a search" setting: never (0), minutes, or always (-1).
  readonly property double searchKeepMs: service.searchKeepMinutes < 0 ? Infinity : service.searchKeepMinutes * 60 * 1000

  function enterSearchView() {
    if (searchLeftAt > 0 && Date.now() - searchLeftAt >= searchKeepMs) {
      searchField.text = ""
      searchPause.stop()
      service.search("")
    }
    searchLeftAt = 0
  }

  // The Tabs setting hides tabs (and their keys); a hidden tab in view goes to New.
  function tabShown(tab) { return service.hiddenTabs.indexOf(tab) < 0 }

  // Every workflow and collection name read so far, any account, for the settings page:
  // { workflows: [...], collections: [...] }, sorted.
  // What the settings leave out of the row menu, as RowMenu.menuEntries takes it.
  readonly property var menuHidden: ({ workflows: service.hiddenMenuWorkflows, collections: service.hiddenMenuCollections,
    labels: service.hiddenMenuLabels, choices: service.hiddenMenuChoices })
  // The settings' copy of the menu (RowMenu.menuSettings), folded shut until Choose….
  readonly property var menuSettings: RowMenu.menuSettings(menuLookupNames, menuHidden)
  readonly property var menuSettingsCount: RowMenu.menuSettingsCount(menuSettings)
  property bool menuChoicesOpen: false

  readonly property var menuLookupNames: {
    var names = { workflows: [], collections: [], labels: [] }
    var all = service.actions.lookups
    for (var account in all) {
      var entry = all[account] || {}
      ;(entry.workflows || []).forEach(function(flow) {
        if (names.workflows.indexOf(String(flow.name)) < 0) names.workflows.push(String(flow.name))
      })
      ;(entry.collections || []).forEach(function(collection) {
        if (names.collections.indexOf(String(collection.name)) < 0) names.collections.push(String(collection.name))
      })
      ;(entry.labels || []).forEach(function(label) {
        if (names.labels.indexOf(String(label.name)) < 0) names.labels.push(String(label.name))
      })
    }
    // "Trip 2" before "Trip 10", case ignored.
    var byName = function(a, b) { return a.localeCompare(b, undefined, { numeric: true, sensitivity: "base" }) }
    names.workflows.sort(byName)
    names.collections.sort(byName)
    names.labels.sort(byName)
    return names
  }

  // Each account's workflows and collections, for the settings page to list.
  // The accounts whose collections, labels and workflows the settings list.
  readonly property var menuLookupAccounts: {
    var ids = service.accounts.map(function(account) { return String(account.id) })
      .filter(function(id) { return id !== "all" })
    return ids.length === 0 ? [""] : ids
  }
  // All of them read whole: until then a settings chip for one of them does nothing (one
  // toggle could otherwise turn into "all", or "all" back into too short a list).
  // An account list that comes in while the panel is open gets its menus read too.
  onMenuLookupAccountsChanged: if (opened) preloadMenuLookups()
  // Not before the account list is in: the "" fallback stands for an accountless CLI only.
  readonly property bool menuLookupsComplete: service.accountsKnown && service.actions.lookups !== undefined
    && service.actions.lookupsComplete(menuLookupAccounts)

  function loadMenuLookups() {
    if (!service.accountsKnown) return
    menuLookupAccounts.forEach(function(id) { service.actions.loadLookups(id) })
  }

  // Read early (opening the panel, the account list coming in), so the first menu opens at
  // its full size instead of growing when they come in.
  function preloadMenuLookups() {
    if (service.authenticated && !needsSetup) loadMenuLookups()
  }

  // A label or collection chip under an empty Search box: its search, ready to add words to.
  // The search chips: names shown per group before "+N more…", and the groups opened.
  readonly property int searchPickFold: 8
  property var searchPicksOpened: ({})

  function searchFor(key, name) {
    var value = /\s/.test(name) ? "\"" + name + "\"" : name
    searchField.text = key + ":" + value + " "
    searchField.cursorPosition = searchField.text.length
    searchField.forceActiveFocus()
  }

  // × beside an address that counts as me: a typed one leaves meAlso; a found one goes on
  // meNot.
  function notMe(address) {
    var lower = String(address).toLowerCase()
    var typed = service.extraMeAddresses.filter(function(entry) { return entry !== lower })
    if (typed.length !== service.extraMeAddresses.length) {
      root.persistSettings({ meAlso: typed.length > 0 ? typed.join(", ") : undefined })
      meAlsoField.text = typed.join(", ")
      return
    }
    var left = service.notMeAddresses.concat([lower])
    root.persistSettings({ meNot: left.join(", ") })
  }

  onSettingsOpenChanged: if (settingsOpen) {
    menuChoicesOpen = false
    rowCard.close()
    loadMenuLookups()
  }

  // Shows or hides one workflow, collection or label in the row menu (key: hiddenMenuWorkflows,
  // hiddenMenuCollections or hiddenMenuLabels).
  function toggleMenuName(key, name) {
    if (key !== "hiddenMenuChoices" && !menuLookupsComplete) return
    if (key === "hiddenMenuChoices") {
      var choices = service.hiddenMenuChoices.filter(function(entry) { return entry !== name })
      if (choices.length === service.hiddenMenuChoices.length) choices.push(name)
      root.persistSettings({ hiddenMenuChoices: choices.length > 0 ? choices : undefined })
      return
    }
    var current = key === "hiddenMenuWorkflows" ? service.hiddenMenuWorkflows
      : key === "hiddenMenuLabels" ? service.hiddenMenuLabels : service.hiddenMenuCollections
    var known = key === "hiddenMenuWorkflows" ? menuLookupNames.workflows
      : key === "hiddenMenuLabels" ? menuLookupNames.labels : menuLookupNames.collections
    var hidden = RowMenu.toggledHidden(current, name, known)
    var values = {}
    values[key] = hidden === "all" || hidden.length > 0 ? hidden : undefined
    root.persistSettings(values)
  }
  Connections {
    target: service
    function onHiddenTabsChanged() { if (!root.tabShown(root.stateFilter)) root.setStateFilter("unread") }
  }

  function toggleSearch() {
    if (stateFilter === "search") setStateFilter(filterBeforeSearch)
    else setStateFilter("search")
  }

  function setStateFilter(value) {
    rowCard.close()
    var before = stateFilter
    stateFilter = tabShown(String(value || "unread")) ? String(value || "unread") : "unread"
    if (before !== "search" && stateFilter === "search") {
      filterBeforeSearch = before
      enterSearchView()
      loadMenuLookups()
    } else if (before === "search" && stateFilter !== "search") searchLeftAt = Date.now()
    // The Feed and Paper Trail are read when looked at (and every two minutes).
    if (stateFilter === "feed" || stateFilter === "trail") service.readGlance(15000)
    // The Screener tab reads its senders each time it is picked.
    if (stateFilter === "screener") service.readScreener()
    resetFilteredView()
    // The Search tab starts in its field.
    if (stateFilter === "search") Qt.callLater(function() { searchField.forceActiveFocus() })
  }

  // What a click opens takes the keyboard, so the panel closes first (open, it
  // keeps the keyboard, and Super+W would close the window behind instead).
  function openThenClose(open) {
    root.close()
    Qt.callLater(open)
  }

  // The row keys and the row menu (RowMenu.js). A key acts on the selected row;
  // with no row selected it selects the first and does nothing else.
  function selectedItem() {
    if (!cursorActive || filteredNotifications.length === 0) return null
    return filteredNotifications[Math.max(0, Math.min(filteredNotifications.length - 1, selectedIndex))]
  }

  property double spamArmedAt: 0
  // A reply or forward that came back (undone, or HEY refused it) while the panel was closed.

  function rowKey(action) {
    if (!action) return false
    if (action.kind === "undo") return service.actions.undoLast()
    var item = selectedItem()
    if (!item) {
      if (filteredNotifications.length > 0) select(0)
      return false
    }
    var tab = stateFilter
    // A sender in the Screener has no email actions (its id is the clearance):
    // the reader's buttons screen them in or out.
    if (tab === "screener") {
      if (action.kind !== "read" && action.kind !== "menu" && action.kind !== "primary") return false
      readInPanel(item)
      return true
    }
    // A search result: read, reply, forward or open; nothing that needs its box.
    if (tab === "search") {
      if (action.kind === "reply" || action.kind === "forward") rowCard.openComposer(action.kind, item, tab, {}, false)
      else if (action.kind === "open") openThenClose(function() { service.openNotification(item, service.openButtonAction) })
      else if (action.kind === "read" || action.kind === "menu" || action.kind === "primary") readInPanel(item)
      else return false
      return true
    }
    switch (action.kind) {
    case "menu":
      rowCard.openMenu(item, tab, action.section || "")
      return true
    case "read":
      readInPanel(item)
      return true
    case "open":
      var via = action.via
      openThenClose(function() { service.openNotification(item, via) })
      return true
    case "reply":
    case "forward":
    case "rename":
    case "note":
    case "newCollection":
      rowCard.openComposer(action.kind, item, tab, {}, false)
      return true
    case "bubbleDate":
      rowCard.openDate(item, tab, false)
      return true
    case "primary":
      return service.actions.run(RowMenu.primaryAction(item, tab), item, tab)
    case "spam":
      // Spam has no undo: the key asks twice.
      if (Date.now() - spamArmedAt > 4000) {
        spamArmedAt = Date.now()
        service.flashActionStatus("Press ! again to mark it as spam")
        return true
      }
      spamArmedAt = 0
      return service.actions.run(action, item, tab)
    }
    return service.actions.run(action, item, tab)
  }

  function emptyMessage() {
    if (stateFilter === "later") return "Nothing in Reply Later."
    if (stateFilter === "aside") return "Nothing Set Aside."
    if (stateFilter === "bubble") return "Nothing Bubbled Up."
    if (stateFilter === "feed") return service.feedNotifications === null ? "Reading The Feed…" : "Nothing in The Feed."
    if (stateFilter === "trail") return service.trailNotifications === null ? "Reading the Paper Trail…" : "Nothing in the Paper Trail."
    if (stateFilter === "screener") return service.screenerItems === null ? "Reading the Screener…" : "Nobody waiting in the Screener."
    if (stateFilter === "search") return service.searching ? "Searching…"
      : service.searchItems === null ? "Type to search. from: and to: take a name, an address or me; has: pdf, image, invite…; label: and collection: a name."
      : "Nothing found."
    if (service.notifications.length === 0 || stateFilter === "unread") return "You're all caught up."
    return "No previously seen email."
  }

  readonly property var setupPlan: Model.setupPlan(service.installed, service.authenticated, service.cliOutdated, ipcTarget)
  readonly property bool needsSetup: service.probed && setupPlan.needed
  readonly property bool missingCli: service.probed && service.installed !== true

  // Keep one setup flow active until its command reports completion. This
  // prevents a second browser login regardless of how long authentication
  // takes, while permitting an immediate retry after failure.
  onNeedsSetupChanged: if (!needsSetup) service.finishSetup()

  function launchSetup() {
    if (!bar || !service.tryStartSetup()) return
    bar.run("omarchy-launch-floating-terminal-with-presentation " + Util.shellQuote(setupPlan.launchCommand))
    close()
  }

  function refreshService() { service.refresh() }

  // With the service shared, one refresh is the refresh. Under a shell without
  // service support the bar — built once per monitor — holds a widget-local
  // service per instance, and a refresh asked for over IPC is fanned out to
  // every live one, the way the shell's own BarWidget.broadcast does.
  function broadcastRefresh() {
    if (sharedService) {
      sharedService.refresh()
      return
    }
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (var i = 0; i < items.length; i++) {
      if (items[i] && typeof items[i].refreshService === "function") items[i].refreshService()
    }
  }

  // Settings live on this widget's entry in shell.json; the shell hot-reloads
  // the file and every instance sees the new value. Applied locally first so
  // the switch throws on the click, and the entry is merged from the current
  // settings because updateEntryInline replaces it whole.
  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) {
      if (values[key] === undefined) delete entry[key]
      else entry[key] = values[key]
    }
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function toggleNotify() {
    persistSettings({ notify: !service.notify })
  }

  readonly property var settingsDropdowns: [openActionDropdown, barIconDropdown, openOnDropdown, factsDropdown, searchDelayDropdown, searchKeepDropdown]
  readonly property bool settingsDropdownOpen: openActionDropdown.popupOpen || barIconDropdown.popupOpen || openOnDropdown.popupOpen
    || factsDropdown.popupOpen || searchDelayDropdown.popupOpen || searchKeepDropdown.popupOpen

  function showSettings(open) {
    var next = open === true
    if (settingsOpen === next || pageFlip.running) return
    pendingSettingsOpen = next
    accountDropdown.close()
    openActionDropdown.close()
    // The other settings' dropdowns; the page shows the addresses that count as me.
    for (var i = 0; i < settingsDropdowns.length; i++) settingsDropdowns[i].close()
    if (next && service.myAddressesStale()) service.readMyAddresses(null)
    pageFlip.restart()
  }

  property var avatarPalette: []

  function avatarColor(item) {
    var palette = avatarPalette
    if (!palette || palette.length === 0) return Commons.Color.accent
    return palette[Model.avatarColorIndex(item.creator || item.title, palette.length)]
  }

  function accountUnreadCount(accountId) {
    return Model.unreadCount(service.notifications, String(accountId || ""))
  }

  function cycleAccountFilter(delta) {
    var options = accountFilterOptions
    if (options.length < 2) return
    var current = 0
    for (var i = 0; i < options.length; i++) {
      if (String(options[i].value) === accountFilter) {
        current = i
        break
      }
    }
    setAccountFilter(options[(current + delta + options.length) % options.length].value)
  }

  function ensureSelection() {
    if (filteredNotifications.length === 0) {
      selectedIndex = 0
      return
    }
    selectedIndex = Math.max(0, Math.min(filteredNotifications.length - 1, selectedIndex))
  }

  function select(index) {
    cursorActive = true
    selectedIndex = Math.max(0, Math.min(filteredNotifications.length - 1, index))
    scrollSelectionIntoView()
  }

  function moveSelection(delta) {
    if (filteredNotifications.length === 0) return
    if (!cursorActive) {
      select(0)
      return
    }
    select(selectedIndex + delta)
  }

  function activateSelection() {
    if (!cursorActive || filteredNotifications.length === 0) return
    // Enter reads the email in the panel, as a click does (T: the terminal app).
    readInPanel(filteredNotifications[selectedIndex])
  }

  // The thread in the panel (ThreadReader.qml). Reading does not mark it seen: the
  // reader's ✓ (or E, a reply, a move) does; Back or Esc leaves it as it was.
  function readInPanel(item) {
    if (!item) return
    rowCard.openReader(item, stateFilter)
  }

  // The menu from the list sits at the bottom of the panel: the list scrolls so the email
  // it is for stays in view above it.
  readonly property bool menuFromList: rowCard.mode === "menu" && rowCard.menuFrom !== "read"
  // Room the menu from the list leaves above it for the email it is for (about one row).
  readonly property real listRowRoom: menuFromList ? Style.space(100) : 0
  onMenuFromListChanged: if (!menuFromList && panelFlick) {
    panelFlick.bottomMargin = 0
    panelFlick.contentY = Math.min(panelFlick.contentY, Math.max(0, panelFlick.contentHeight - panelFlick.height))
  }

  function keepSelectionAboveCard() {
    if (!menuFromList || !notificationColumn || !panelFlick) return
    if (selectedIndex < 0 || selectedIndex >= notificationColumn.children.length) return
    var wrapper = notificationColumn.children[selectedIndex]
    if (!wrapper) return
    var margin = Style.space(8)
    var rowTop = wrapper.mapToItem(panelFlick, 0, 0).y
    var rowBottom = rowTop + wrapper.height
    var cardTop = rowCard.mapToItem(panelFlick, 0, 0).y
    // The card covers the list's bottom: that much more scroll room, so the last emails
    // can come up above it too.
    panelFlick.bottomMargin = Math.max(0, panelFlick.height - cardTop + margin)
    var maxY = Math.max(0, panelFlick.contentHeight + panelFlick.bottomMargin - panelFlick.height)
    if (rowBottom > cardTop - margin) panelFlick.contentY = Math.min(maxY, panelFlick.contentY + rowBottom - cardTop + margin)
    else if (rowTop < margin) panelFlick.contentY = Math.max(0, panelFlick.contentY + rowTop - margin)
  }

  function scrollSelectionIntoView() {
    if (!notificationColumn || selectedIndex < 0 || selectedIndex >= notificationColumn.children.length) return
    var wrapper = notificationColumn.children[selectedIndex]
    Qt.callLater(function() {
      if (!wrapper || !panelFlick) return
      var point = wrapper.mapToItem(panelFlick.contentItem, 0, 0)
      var margin = Style.space(8)
      var top = point.y
      var bottom = top + wrapper.height
      var viewTop = panelFlick.contentY
      var viewBottom = viewTop + panelFlick.height
      var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height)
      if (top < viewTop + margin) panelFlick.contentY = Math.max(0, top - margin)
      else if (bottom > viewBottom - margin) panelFlick.contentY = Math.min(maxY, bottom + margin - panelFlick.height)
    })
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: {
    if (!opened) {
      rowCard.close()
      pageFlip.stop()
      settingsOpen = false
      pendingSettingsOpen = false
      cardRotation.angle = 0
      if (stateFilter === "search") searchLeftAt = Date.now()
      return
    }
    openedAtMs = Date.now()
    // The "Open the panel on" setting.
    if (service.openOn === "new" && stateFilter !== "unread") setStateFilter("unread")
    if (stateFilter === "search") enterSearchView()
    cursorActive = false
    nowMs = Date.now()
    if (panelFlick) panelFlick.contentY = 0
    if (settingsFlick) settingsFlick.contentY = 0
    service.checkSetupRunning()
    service.refreshIfStale()
    service.readGlance()
    preloadMenuLookups()
    Qt.callLater(function() {
      if (root.stateFilter === "search" && searchField.text === "") searchField.forceActiveFocus()
      else keyCatcher.forceActiveFocus()
    })
    Qt.callLater(root.showReturnedSend)
  }

  onFilteredNotificationsChanged: ensureSelection()

  PointerMoveGate {
    id: pointerGate
    referenceItem: panelFlick
  }

  // Auto-retry while a setup state is showing: each tick is one local
  // `auth status` probe, so the panel recovers on its own once the user
  // finishes installing or signing in.
  Timer {
    interval: 3000
    repeat: true
    running: root.opened && (root.needsSetup || service.probeError)
    onTriggered: {
      service.checkSetupRunning()
      service.refresh()
    }
  }

  // The shell's Color singleton keeps only a few theme roles, so the avatar
  // palette reads the theme's ANSI colors straight from colors.toml.
  FileView {
    id: themeColorsFile
    path: Commons.Color.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.avatarPalette = Model.themeAvatarPalette(text())
    // `text()` is stale inside the change signal itself, so route changes
    // through reload → onLoaded to always parse fresh content.
    onFileChanged: themeColorsFile.reload()
    onLoadFailed: root.avatarPalette = []
  }

  // Theme switches replace the files under current/theme, which can strand
  // the watcher on a dead inode. The shell pushes new theme colors into the
  // Color singleton over IPC, so those changes signal a re-read here.
  Connections {
    target: Commons.Color
    function onForegroundChanged() { themeColorsFile.reload() }
    function onAccentChanged() { themeColorsFile.reload() }
  }

  Service {
    id: localService
    active: root.sharedService === null
  }

  Connections {
    target: root.service
    function onAccountFilterChanged() { root.resetFilteredView() }
  }

  Timer {
    id: phraseTimer
    // Facts take longer to read than the old phrases.
    interval: 4000
    running: root.opened && root.rotatingPhrases
    repeat: true
    onTriggered: phraseSwap.restart()
  }

  SequentialAnimation {
    id: phraseSwap
    PropertyAnimation {
      target: heroStatus; property: "opacity"
      to: 0.0; duration: 180; easing.type: Easing.OutQuad
    }
    ScriptAction {
      script: root.phraseIndex = (root.phraseIndex + 1) % Math.max(1, root.activePhrases.length)
    }
    PropertyAnimation {
      target: heroStatus; property: "opacity"
      to: 1.0; duration: 260; easing.type: Easing.InQuad
    }
  }

  Connections {
    target: root
    function onRotatingPhrasesChanged() {
      if (!root.rotatingPhrases) {
        phraseSwap.stop()
        heroStatus.opacity = 1.0
      }
    }
  }

  SequentialAnimation {
    id: pageFlip

    NumberAnimation {
      target: cardRotation
      property: "angle"
      from: 0
      to: 90
      duration: 130
      easing.type: Easing.InQuad
    }
    ScriptAction {
      script: {
        root.settingsOpen = root.pendingSettingsOpen
        cardRotation.angle = -90
        if (root.settingsOpen && settingsFlick) settingsFlick.contentY = 0
      }
    }
    NumberAnimation {
      target: cardRotation
      property: "angle"
      from: -90
      to: 0
      duration: 170
      easing.type: Easing.OutQuad
    }
    ScriptAction {
      script: Qt.callLater(function() {
        if (root.settingsOpen) notificationSetting.forceActiveFocus()
        else keyCatcher.forceActiveFocus()
      })
    }
  }

  // A reply or forward taken back (or refused by HEY) goes back in the box, text
  // and all, one at a time, oldest first (RowActions.returnedSends). It waits for the
  // panel to open, and never takes the place of a box in use: it comes when that one
  // is sent or put away.
  // Returned drafts wait while no one is signed in (a sign-out turns held sends into them).
  // One that came back while the panel was closed waits for the account list to be read
  // again after it opens: HEY may have changed hands in between (Service.acceptAccounts).
  property double openedAtMs: 0
  property double identityAskedAtMs: 0

  function showReturnedSend() {
    if (!root.opened || rowCard.composing || root.needsSetup || !service.authenticated || !service.accountsKnown) return
    // Only whoever wrote it gets it back (their accounts, once the list is in).
    var checked = service.identityCheckedMs >= root.openedAtMs
    var send = service.actions.takeReturnedSend(service.identity, checked ? 0 : root.openedAtMs)
    if (send) {
      rowCard.openComposer(send.kind, send.item, root.stateFilter, { text: send.text, to: send.to || "" }, false)
      return
    }
    if (!checked && root.identityAskedAtMs < root.openedAtMs
        && service.actions.hasReturnedSendBefore(service.identity, root.openedAtMs)) {
      root.identityAskedAtMs = Date.now()
      service.refresh()
    }
  }

  Connections {
    target: service
    function onSessionEnded() {
      rowCard.forget()
      searchPause.stop()
      searchField.text = ""
      searchPicksOpened = ({})
    }
    function onAuthenticatedChanged() { if (service.authenticated) Qt.callLater(root.showReturnedSend) }
    function onAccountsKnownChanged() {
      if (!service.accountsKnown) return
      if (root.opened) root.preloadMenuLookups()
      // A tab a sign-out (or someone else signing in) emptied is read again.
      if ((root.stateFilter === "feed" && service.feedNotifications === null)
          || (root.stateFilter === "trail" && service.trailNotifications === null)) service.readGlance(0)
      if (root.stateFilter === "screener" && service.screenerItems === null) service.readScreener()
      Qt.callLater(root.showReturnedSend)
    }
    function onIdentityCheckedMsChanged() { Qt.callLater(root.showReturnedSend) }
  }

  Connections {
    target: service.actions
    function onSendCancelled(send) { Qt.callLater(root.showReturnedSend) }
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    // Opens the panel on a tab with the row menu (or "read", the thread reader; "more", the
    // reader with its More… menu;
    // "date"; or a typing box: reply, forward, rename, note, newCollection) on its first
    // email, or the Nth with "read:N", for an agent to look at. Nothing is changed or sent
    // (reading here does not mark it seen).
    function showRowMenu(tab: string, mode: string): string {
      root.open()
      root.setStateFilter(tab || "unread")
      if (root.filteredNotifications.length === 0) return "no email in " + root.stateFilter
      var at = 0
      var parts = String(mode || "").split(":")
      if (parts.length === 2) { mode = parts[0]; at = Math.max(0, Math.min(root.filteredNotifications.length - 1, Number(parts[1]) || 0)) }
      root.select(at)
      var item = root.filteredNotifications[at]
      if (!mode || mode === "menu") rowCard.openMenu(item, root.stateFilter, "")
      else if (mode === "read") rowCard.openReader(item, root.stateFilter)
      else if (mode === "more") { rowCard.openReader(item, root.stateFilter); rowCard.choose({ kind: "menu" }) }
      else if (mode === "date") rowCard.openDate(item, root.stateFilter, false)
      else rowCard.openComposer(mode, item, root.stateFilter, {}, false)
      return "ok"
    }
    // Opens the Search tab with this query, for an agent to look at.
    function search(text: string): string {
      root.open()
      root.setStateFilter("search")
      searchField.text = text
      searchPause.stop()
      service.search(text)
      return "ok"
    }
    // What the search button does; answers the tab it lands on.
    function toggleSearch(): string { root.open(); root.toggleSearch(); return root.stateFilter }
    // Opens the settings page ("end": scrolled to its bottom), for an agent to look at.
    function showSettings(at: string): string {
      root.open()
      root.showSettings(true)
      if (at === "end") Qt.callLater(function() { settingsFlick.contentY = Math.max(0, settingsFlick.contentHeight - settingsFlick.height) })
      return "ok"
    }
    function refresh(): string { root.broadcastRefresh(); return "ok" }
    function setupFinished(): string {
      service.finishSetup()
      root.broadcastRefresh()
      return "ok"
    }
    function unread(): int { return service.unreadCount }
    function status(): string {
      return JSON.stringify({
        accounts: service.accountCount,
        notifications: service.notifications.length,
        unread: service.unreadCount,
        screener: service.screenerCount,
        replyLater: service.laterNotifications.length,
        setAside: service.asideNotifications.length,
        bubbleUp: service.bubbleNotifications.length,
        notify: service.notify,
        openAction: service.openAction,
        visible: root.filteredNotifications.length,
        stateFilter: root.stateFilter,
        searchText: searchField.text,
        tabsWidth: Math.ceil(tabRow.implicitWidth),
        tabsRoom: Math.floor(tabRow.width),
        accountFilter: root.accountFilter,
        refreshing: service.refreshing,
        watching: service.watching,
        connected: service.connected,
        watchError: service.watchError,
        palette: root.avatarPalette.length,
        error: service.lastError
      })
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    iconComponent: Component {
      Item {
        HeyIcon {
          anchors.centerIn: parent
          kind: service.barIcon
          iconSize: Style.space(12)
          // BarForeground follows the wallpaper like the other bar icons;
          // foreground is the theme's text color, which stayed white.
          color: service.unreadCount > 0 ? root.urgent : root.barForeground
        }
      }
    }
    tooltipText: root.needsSetup
      ? ""
      : service.refreshing
        ? "Refreshing HEY email"
        : (service.unreadCount === 1 ? "HEY · 1 new email" : "HEY · " + service.unreadCount + " new emails")
          + (service.connected ? " · live" : "")
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton || buttonCode === Qt.MiddleButton) service.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    // Wider than upstream's 430, for the extra tabs and longer preview lines.
    // And wider still when the tabs and their counts need it (never past the screen).
    contentWidth: panel.fittedContentWidth(Math.max(Style.space(500),
      Math.ceil(tabRow.implicitWidth) + panel.padding * 2 + Border.left(panel.borderSpec) + Border.right(panel.borderSpec)))
    // Taller while the row menu is open, so a short list still shows it whole.
    contentHeight: panel.fittedContentHeight(root.settingsOpen
      ? settingsHeader.implicitHeight + settingsContent.implicitHeight + Style.space(24)
      : rowCard.active
        ? Math.max(fixedContent.implicitHeight + notificationContent.implicitHeight + Style.space(12),
            fixedContent.implicitHeight + Style.space(8) + rowCard.implicitHeight + root.listRowRoom)
        : fixedContent.implicitHeight + notificationContent.implicitHeight + Style.space(12),
      // More… under the thread may use the whole screen, so the menu need not scroll.
      Style.space(rowCard.menuOverReader ? 4000 : rowCard.active ? 760 : 600))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // Settings controls own their native focus chain and keys. The page-level
      // Escape handler below returns to email after an open dropdown closes.
      blocked: root.settingsOpen || accountDropdown.popupOpen || openActionDropdown.popupOpen || root.settingsDropdownOpen || rowCard.active || searchField.activeFocus
      onMoveRequested: function(dx, dy) {
        if (root.settingsOpen) return
        if (dx !== 0) root.cycleAccountFilter(dx)
        else if (dy !== 0) root.moveSelection(dy)
      }
      onActivateRequested: if (!root.settingsOpen) root.activateSelection()
      onCloseRequested: {
        if (root.settingsOpen) root.showSettings(false)
        // Esc closes Search first (back to the tab before), then the panel.
        else if (root.stateFilter === "search") root.toggleSearch()
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      // Delete or X trashes the selected email (Z undoes).
      onDeleteRequested: if (!root.settingsOpen) root.rowKey({ kind: "trash" })
      onTextKey: function(text, modifiers) {
        if (root.settingsOpen) return
        // Ctrl+Z undoes; Shift+R replies, so only a plain r refreshes; the row keys
        // are in RowMenu.js.
        if ((modifiers & Qt.ControlModifier) && (text === "\u001a" || text === "z" || text === "Z")) {
          service.actions.undoLast()
          return
        }
        if (text === "r") {
          service.refresh()
          if (root.stateFilter === "feed" || root.stateFilter === "trail") service.readGlance(0)
          if (root.stateFilter === "screener") service.readScreener()
        }
        else if (text === "u" || text === "U") root.setStateFilter("unread")
        else if (text === "p" || text === "P") root.setStateFilter("previous")
        else if (text === "a" || text === "A") root.setStateFilter("aside")
        else if (text === "y" || text === "Y") root.setStateFilter("later")
        else if (text === "b" || text === "B") root.setStateFilter("bubble")
        // Shift+F and Shift+T (plain f forwards, t opens the terminal app).
        else if (text === "F") root.setStateFilter("feed")
        else if (text === "T") root.setStateFilter("trail")
        else if (text === "s" || text === "S") root.setStateFilter("screener")
        // / searches (or goes back to the field).
        else if (text === "/") {
          if (root.stateFilter === "search") searchField.forceActiveFocus()
          else root.setStateFilter("search")
        }
        else if (text === "n" || text === "N") root.toggleNotify()
        else root.rowKey(RowMenu.shortcutFor(text))
      }

      // The Menu key and Shift+F10 open the row menu, as they do in other apps.
      Shortcut {
        sequences: ["Menu", "Shift+F10"]
        enabled: root.opened && !root.settingsOpen && !rowCard.active
        onActivated: root.rowKey({ kind: "menu" })
      }

      transform: Rotation {
        id: cardRotation
        origin.x: keyCatcher.width / 2
        origin.y: keyCatcher.height / 2
        axis.x: 0
        axis.y: 1
        axis.z: 0
      }

      ColumnLayout {
        id: content
        anchors.fill: parent
        visible: !root.settingsOpen
        spacing: Style.space(12)

        Column {
          id: fixedContent
          Layout.fillWidth: true
          spacing: Style.space(12)

          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, refreshButton.implicitHeight)

            HeyIcon {
              id: heroIcon
              kind: service.barIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              iconSize: Style.font.display
              color: root.foreground
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: root.missingCli ? parent.right : undoButton.visible ? undoButton.left : searchButton.visible ? searchButton.left : settingsButton.left
              anchors.rightMargin: root.missingCli ? 0 : Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(3)

              Text {
                text: "HEY"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Text {
                id: heroStatus
                visible: text !== ""
                width: parent.width
                text: root.heroStatusText.toUpperCase()
                textFormat: Text.PlainText
                color: service.lastError !== "" && service.actionStatus === "" ? root.urgent : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }

            // The last change from the row menu or a row key, while it can be undone.
            Button {
              id: undoButton
              visible: !root.missingCli && service.actions.canUndo
              anchors.right: searchButton.visible ? searchButton.left : settingsButton.left
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              text: service.actions.pendingSend !== null ? "UNDO SEND" : "UNDO"
              tooltipText: "Z or Ctrl+Z"
              bordered: true
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: service.actions.undoLast()
            }

            // Search (/), beside settings and refresh.
            PanelActionButton {
              id: searchButton
              visible: !root.missingCli && root.tabShown("search")
              anchors.right: settingsButton.left
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              iconText: "\u{F0349}"
              tooltipText: root.stateFilter === "search" ? "Close search" : "Search (/)"
              foreground: root.stateFilter === "search" ? Commons.Color.accent : root.foreground
              fontFamily: root.fontFamily
              onClicked: root.toggleSearch()
            }

            PanelActionButton {
              id: settingsButton
              visible: !root.missingCli
              anchors.right: refreshButton.left
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰒓"
              tooltipText: "HEY settings"
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.showSettings(true)
            }

            PanelActionButton {
              id: refreshButton
              visible: !root.missingCli
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              iconText: service.refreshing ? "󰑓" : "󰑐"
              foreground: root.foreground
              fontFamily: root.fontFamily
              enabled: !service.refreshing
              onClicked: service.refresh()
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }

          PlainTextDropdown {
            id: accountDropdown
            visible: service.accountCount > 1 && !root.needsSetup
            width: parent.width
            showLabel: false
            options: root.accountDropdownOptions
            foreground: root.foreground
            background: Commons.Color.popups.background
            accent: Commons.Color.accent
            badgeColor: root.urgent
            fontFamily: root.fontFamily
            onChanged: function(value) { root.setAccountFilter(value) }

            // The dropdown trigger keeps active focus after its popup
            // closes, and its own key handler eats Enter/Space/Down. Hand
            // focus back to the key catcher so arrows drive the list again.
            // callLater runs after the popup's internal focus juggling.
            onPopupOpenChanged: if (!popupOpen) Qt.callLater(function() { keyCatcher.forceActiveFocus() })

            // Binding element (not an inline binding) so it survives the
            // imperative `value` write Dropdown makes on selection.
            Binding on value {
              value: root.accountFilter
            }

            Rectangle {
              visible: root.accountFilter !== "" && root.otherAccountsUnread
              x: parent.width - width / 2
              y: -height / 2
              width: Style.space(8)
              height: width
              radius: width / 2
              color: root.urgent
            }
          }

          RowLayout {
            id: tabRow
            visible: !root.needsSetup
            width: parent.width
            spacing: Style.space(2)

            Button {
              // In the accent colour while there is new email. A selected Button takes
              // the theme's selected colour, so with new email the tab shows as active instead
              // (same fill, our colour).
              readonly property bool hasNew: Model.unreadCount(service.notifications, root.accountFilter) > 0
              text: "NEW"
              selected: root.stateFilter === "unread" && !hasNew
              active: root.stateFilter === "unread" && hasNew
              foreground: hasNew ? Commons.Color.accent : root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.setStateFilter("unread")
            }

            Button {
              text: "PREVIOUS"
              selected: root.stateFilter === "previous"
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.setStateFilter("previous")
            }

            // The boxes kept for later, so they aren't forgotten; the count is
            // every thread in the box (all accounts, or the one picked).
            Button {
              readonly property int count: Model.filterNotifications(service.asideNotifications, root.accountFilter, "all").length
              visible: root.tabShown("aside")
              text: "SET ASIDE" + (count > 0 ? " " + count : "")
              selected: root.stateFilter === "aside"
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.setStateFilter("aside")
            }

            Button {
              readonly property int count: Model.filterNotifications(service.laterNotifications, root.accountFilter, "all").length
              visible: root.tabShown("later")
              text: "REPLY LATER" + (count > 0 ? " " + count : "")
              selected: root.stateFilter === "later"
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.setStateFilter("later")
            }

            Button {
              readonly property int count: Model.filterNotifications(service.bubbleNotifications, root.accountFilter, "all").length
              iconText: "\u{F05E3}"
              text: count > 0 ? String(count) : ""
              visible: root.tabShown("bubble")
              tooltipText: "Bubble Up"
              selected: root.stateFilter === "bubble"
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              iconSize: Style.font.body
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.setStateFilter("bubble")
            }

            // The Feed and Paper Trail, newest 50 of each (Shift+F, Shift+T).
            Button {
              iconText: "\u{F046B}"
              visible: root.tabShown("feed")
              tooltipText: "The Feed (Shift+F)"
              selected: root.stateFilter === "feed"
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              iconSize: Style.font.body
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.setStateFilter("feed")
            }

            Button {
              iconText: "\u{F0449}"
              visible: root.tabShown("trail")
              tooltipText: "Paper Trail (Shift+T)"
              selected: root.stateFilter === "trail"
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              iconSize: Style.font.body
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.setStateFilter("trail")
            }

            Item {
              Layout.fillWidth: true
              Layout.minimumWidth: Style.space(12)
            }

            Button {
              visible: root.tabShown("screener")
              text: "SCREENER " + service.screenerCount
              tooltipText: "The Screener (S) · right click: the HEY app"
              selected: root.stateFilter === "screener"
              foreground: root.foreground
              background: "transparent"
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              // Left click the Screener tab here (its senders screened in or out from
              // the reader), right click the app.
              onClicked: root.setStateFilter("screener")
              onRightClicked: root.openThenClose(function() { service.openScreener("app") })
            }
          }

          // The Search tab's field. It searches after a pause in typing; Enter, Down
          // or Tab go to the results; Esc closes Search (Esc again closes the panel).
          Column {
            visible: root.stateFilter === "search"
            width: parent.width
            spacing: Style.space(4)

            TextField {
              id: searchField
              width: parent.width
              placeholderText: "Search  ·  from:me  to:name  has:pdf  label:  collection:"
              foreground: root.foreground
              accent: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              onTextChanged: searchPause.restart()
              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  root.toggleSearch()
                  keyCatcher.forceActiveFocus()
                  event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                    || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                  if (searchPause.running) { searchPause.stop(); service.search(searchField.text) }
                  keyCatcher.forceActiveFocus()
                  if (root.filteredNotifications.length > 0) root.select(0)
                  event.accepted = true
                }
              }
            }

            // With the box empty: your labels and collections, a click searches one. Past
            // eight a group folds behind "+N more…"; the whole of it scrolls past a few rows,
            // so a long list cannot push the panel off the screen.
            Flickable {
              id: searchPicks
              width: parent.width
              visible: searchPickColumn.implicitHeight > 0
              height: visible ? Math.min(searchPickColumn.implicitHeight, Style.space(200)) : 0
              contentWidth: width
              contentHeight: searchPickColumn.implicitHeight
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              interactive: contentHeight > height
              ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

              Column {
                id: searchPickColumn
                width: searchPicks.width
                spacing: Style.space(4)

                Repeater {
                  model: searchField.text.trim() !== "" ? [] : [
                    { key: "label", title: "Labels", names: root.menuLookupNames.labels },
                    { key: "collection", title: "Collections", names: root.menuLookupNames.collections }
                  ].filter(function(group) { return group.names.length > 0 })

                  Flow {
                    id: searchPickRow
                    required property var modelData
                    readonly property bool folded: modelData.names.length > root.searchPickFold && !root.searchPicksOpened[modelData.key]
                    width: parent.width
                    spacing: Style.space(4)

                    Text {
                      height: Style.space(24)
                      width: Style.space(84)
                      text: searchPickRow.modelData.title
                      textFormat: Text.PlainText
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      verticalAlignment: Text.AlignVCenter
                    }

                    Repeater {
                      model: searchPickRow.folded ? searchPickRow.modelData.names.slice(0, root.searchPickFold) : searchPickRow.modelData.names

                      Button {
                        required property var modelData
                        text: modelData
                        tooltipText: "Search " + searchPickRow.modelData.key + ":" + modelData
                        foreground: root.foreground
                        background: "transparent"
                        accent: Commons.Color.accent
                        bordered: true
                        fontFamily: root.fontFamily
                        fontSize: Style.font.bodySmall
                        horizontalPadding: Style.space(7)
                        verticalPadding: Style.space(2)
                        onClicked: root.searchFor(searchPickRow.modelData.key, modelData)
                      }
                    }

                    Button {
                      visible: searchPickRow.folded
                      text: "+" + (searchPickRow.modelData.names.length - root.searchPickFold) + " more…"
                      tooltipText: "Show all " + searchPickRow.modelData.names.length
                      foreground: root.dim
                      background: "transparent"
                      accent: Commons.Color.accent
                      bordered: true
                      fontFamily: root.fontFamily
                      fontSize: Style.font.bodySmall
                      horizontalPadding: Style.space(7)
                      verticalPadding: Style.space(2)
                      onClicked: {
                        var opened = {}
                        for (var key in root.searchPicksOpened) opened[key] = root.searchPicksOpened[key]
                        opened[searchPickRow.modelData.key] = true
                        root.searchPicksOpened = opened
                      }
                    }
                  }
                }
              }
            }

            Text {
              visible: text !== ""
              width: parent.width
              text: service.searchNote !== "" ? service.searchNote
                : service.searching ? "Searching…"
                : service.searchItems !== null && service.searchItems.length > 0
                  ? service.searchItems.length + (service.searchItems.length === 1 ? " thread" : " threads") + ", newest first"
                  : ""
              textFormat: Text.PlainText
              color: service.searchNote !== "" ? root.urgent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Timer {
              id: searchPause
              interval: service.searchDelayMs
              onTriggered: service.search(searchField.text)
            }
          }

          // After a move to The Feed or Paper Trail: send this sender's future email there
          // too? (HEY's per-contact setting; Z undoes a Yes.)
          Rectangle {
            id: deliveryOfferBar
            readonly property var offer: service.deliveryOffer
            visible: offer !== null && !root.needsSetup
            width: parent.width
            height: visible ? deliveryOfferText.implicitHeight + Style.space(14) : 0
            color: "transparent"
            border.color: Qt.alpha(Commons.Color.accent, 0.6)
            border.width: Math.max(1, Style.normalBorderWidth)
            radius: Style.cornerRadius

            Text {
              id: deliveryOfferText
              anchors.left: parent.left
              anchors.right: deliveryOfferButtons.left
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              text: !deliveryOfferBar.offer ? ""
                : "Always send email from " + (deliveryOfferBar.offer.address || deliveryOfferBar.offer.name)
                  + " to " + deliveryOfferBar.offer.toLabel + "?"
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WrapAnywhere
            }

            Row {
              id: deliveryOfferButtons
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.rightMargin: Style.space(6)
              spacing: Style.space(4)

              Button {
                text: "Yes"
                tooltipText: "Their future email goes there too. HEY's setting: change it back in HEY, not with Z"
                foreground: root.foreground
                background: "transparent"
                accent: Commons.Color.accent
                bordered: true
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                horizontalPadding: Style.space(8)
                verticalPadding: Style.space(1)
                onClicked: service.answerDelivery(true)
              }

              Button {
                text: "No"
                tooltipText: "Just this email"
                foreground: root.foreground
                background: "transparent"
                accent: Commons.Color.accent
                bordered: true
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                horizontalPadding: Style.space(8)
                verticalPadding: Style.space(1)
                onClicked: service.answerDelivery(false)
              }
            }
          }
        }

        Flickable {
          id: panelFlick
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentWidth: width
          contentHeight: notificationContent.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          Column {
            id: notificationContent
            width: panelFlick.width
            spacing: Style.space(12)

            Column {
              visible: root.needsSetup
              width: parent.width
              spacing: Style.space(8)
              topPadding: Style.space(16)
              bottomPadding: Style.space(18)

              Text {
                visible: root.setupPlan.title !== ""
                width: parent.width
                text: root.setupPlan.title
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
              }

              Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.setupPlan.buttonLabel
                bordered: true
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.body
                horizontalPadding: Style.spacing.controlPaddingX
                verticalPadding: Style.spacing.controlPaddingY
                enabled: !service.setupRunning && !service.setupChecking
                onClicked: root.launchSetup()
              }

              Item {
                visible: root.setupPlan.command !== ""
                width: parent.width
                implicitHeight: setupCommandRow.implicitHeight + Style.space(4)

                Row {
                  id: setupCommandRow
                  anchors.horizontalCenter: parent.horizontalCenter
                  spacing: Style.space(6)

                  Text {
                    text: "or run: " + root.setupPlan.command
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰆏"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                MouseArea {
                  id: setupCommandMouse
                  anchors.fill: setupCommandRow
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    Quickshell.execDetached(["bash", "-c", "printf %s " + Util.shellQuote(root.setupPlan.command) + " | wl-copy"])
                    setupCopiedTimer.restart()
                  }
                }

                PanelToolTip {
                  visible: setupCommandMouse.containsMouse
                  text: setupCopiedTimer.running ? "Copied" : "Copy to clipboard"
                  fontFamily: root.fontFamily
                }

                Timer {
                  id: setupCopiedTimer
                  interval: 1500
                }
              }
            }

            Text {
              visible: !root.needsSetup && !service.refreshing && root.filteredNotifications.length === 0 && service.lastError === ""
              width: parent.width
              text: root.emptyMessage()
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
              horizontalAlignment: Text.AlignHCenter
              topPadding: Style.space(16)
              bottomPadding: Style.space(18)
            }

            Column {
              id: notificationColumn
              visible: !root.needsSetup && root.filteredNotifications.length > 0
              width: parent.width
              spacing: Style.space(8)

              Repeater {
                model: root.filteredNotifications

                CursorSurface {
                  id: notificationRow
                  required property var modelData
                  required property int index
                  width: notificationColumn.width
                  foreground: root.foreground
                  hasCursor: root.cursorActive && root.selectedIndex === index
                  implicitHeight: rowContent.implicitHeight + Style.space(16)

                  MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // Left click reads the email in the panel (T opens the terminal
                    // app); right click (two-finger click) opens the row menu; middle click (three-finger click) leaves the
                    // panel open and marks it seen, as the count badge does, or in Set Aside and
                    // Reply Later takes it out of that box (Z undoes).
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onPositionChanged: function(mouse) {
                      if (pointerGate.moved(notificationRow, mouse)) root.select(notificationRow.index)
                    }
                    onClicked: function(mouse) {
                      // A sender in the Screener: any click reads it, the reader's
                      // buttons decide.
                      if (root.stateFilter === "screener" || root.stateFilter === "search") {
                        root.select(notificationRow.index)
                        root.readInPanel(notificationRow.modelData)
                        return
                      }
                      if (mouse.button === Qt.MiddleButton) {
                        if (root.stateFilter === "aside" || root.stateFilter === "later")
                          service.actions.run({ kind: "leaveBox" }, notificationRow.modelData, root.stateFilter)
                        else service.markSeen(notificationRow.modelData)
                        return
                      }
                      if (mouse.button === Qt.RightButton) {
                        root.select(notificationRow.index)
                        rowCard.openMenu(notificationRow.modelData, root.stateFilter, "")
                        return
                      }
                      root.select(notificationRow.index)
                      root.readInPanel(notificationRow.modelData)
                    }
                  }

                  PanelToolTip {
                    visible: rowMouse.containsMouse
                    text: notificationRow.modelData.screener ? "Waiting in the Screener · click to read and decide"
                      : notificationRow.modelData.search ? "Search result · click to read"
                      : "Email" + (notificationRow.modelData.unread ? " · Unseen" : " · Seen")
                    fontFamily: root.fontFamily
                  }

                  RowLayout {
                    id: rowContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(9)

                    Rectangle {
                      Layout.preferredWidth: Style.space(24)
                      Layout.preferredHeight: Style.space(24)
                      Layout.alignment: Qt.AlignTop
                      radius: width / 2
                      color: root.avatarColor(notificationRow.modelData)

                      Text {
                        anchors.centerIn: parent
                        text: notificationRow.modelData.initials || "?"
                        textFormat: Text.PlainText
                        color: Commons.Color.popups.background
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                      }
                    }

                    ColumnLayout {
                      Layout.fillWidth: true
                      spacing: Style.space(2)

                      Text {
                        Layout.fillWidth: true
                        text: notificationRow.modelData.title
                        textFormat: Text.PlainText
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                        font.weight: notificationRow.modelData.unread ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight
                      }

                      Text {
                        visible: notificationRow.modelData.excerpt !== ""
                        Layout.fillWidth: true
                        text: notificationRow.modelData.excerpt
                        textFormat: Text.PlainText
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                      }

                      Text {
                        Layout.fillWidth: true
                        text: Model.notificationMeta(notificationRow.modelData, root.nowMs, root.accountFilter === "" && service.accountCount > 1)
                        textFormat: Text.PlainText
                        color: Commons.Color.accent
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }
                    }

                    Rectangle {
                      visible: notificationRow.modelData.unread
                      Layout.alignment: Qt.AlignTop
                      Layout.topMargin: Style.space(2)
                      Layout.preferredHeight: Style.space(16)
                      Layout.preferredWidth: Math.max(Style.space(16), Math.max(badgeCountMetrics.width, badgeGlyphMetrics.width) + Style.space(8))
                      radius: Style.space(8)
                      color: root.urgent

                      TextMetrics {
                        id: badgeCountMetrics
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        text: Model.notificationBadgeText(notificationRow.modelData, false)
                      }

                      TextMetrics {
                        id: badgeGlyphMetrics
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        text: Model.notificationBadgeText(notificationRow.modelData, true)
                      }

                      Text {
                        id: rowBadgeText
                        anchors.centerIn: parent
                        text: Model.notificationBadgeText(notificationRow.modelData, dismissMouse.containsMouse)
                        color: Commons.Color.background
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                      }

                      MouseArea {
                        id: dismissMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: function(mouse) {
                          if (pointerGate.moved(notificationRow, mouse)) root.select(notificationRow.index)
                        }
                        onClicked: service.markSeen(notificationRow.modelData)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      // The row menu over the email list, the list dimmed behind it; a click on the
      // dimmed part closes it.
      MouseArea {
        visible: rowCard.active
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: rowCard.close()

        Rectangle {
          anchors.fill: parent
          color: Qt.alpha(Commons.Color.popups.background, 0.6)
        }
      }

      RowMenuCard {
        id: rowCard
        // Under the header; the menu from the list at the bottom, the list above it in view.
        readonly property real topY: fixedContent.y + fixedContent.height + Style.space(8)
        x: 0
        y: root.menuFromList ? Math.max(topY, parent.height - height) : topY
        width: parent.width
        height: Math.max(0, Math.min(implicitHeight, parent.height - topY - root.listRowRoom))
        onYChanged: if (root.menuFromList) Qt.callLater(root.keepSelectionAboveCard)
        onModeChanged: if (root.menuFromList) Qt.callLater(root.keepSelectionAboveCard)
        actions: service.actions
        hiddenMenuItems: root.menuHidden
        openButtonAction: service.openButtonAction
        foreground: root.foreground
        dim: root.dim
        urgent: root.urgent
        fontFamily: root.fontFamily
        readerMaxHeight: Math.max(Style.space(240), Style.space(680) - fixedContent.implicitHeight)
        // A sender in the Screener has no email link: the Screener page opens instead.
        onOpenRequested: function(item, via) {
          root.openThenClose(function() {
            if (item && item.screener) service.openScreener(via)
            else service.openNotification(item, via)
          })
        }
        onLinkRequested: function(url) { root.openThenClose(function() { Qt.openUrlExternally(url) }) }
        onClosed: keyCatcher.forceActiveFocus()
        onComposingChanged: if (!composing) Qt.callLater(root.showReturnedSend)
      }

      ColumnLayout {
        id: settingsPage
        anchors.fill: parent
        visible: root.settingsOpen
        spacing: Style.space(12)
        Keys.priority: Keys.AfterItem
        Keys.onEscapePressed: function(event) {
          root.showSettings(false)
          event.accepted = true
        }

        Column {
          id: settingsHeader
          Layout.fillWidth: true
          spacing: Style.space(12)

          Item {
            width: parent.width
            implicitHeight: Math.max(settingsBackButton.implicitHeight, settingsLabels.implicitHeight)

            PanelActionButton {
              id: settingsBackButton
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰁍"
              tooltipText: "Back to email"
              foreground: root.foreground
              focusable: true
              fontFamily: root.fontFamily
              onClicked: root.showSettings(false)
            }

            Column {
              id: settingsLabels
              anchors.left: settingsBackButton.right
              anchors.leftMargin: Style.space(10)
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(3)

              Text {
                text: "SETTINGS"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
              }
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }
        }

        Flickable {
          id: settingsFlick
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentWidth: width
          contentHeight: settingsContent.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          Column {
            id: settingsContent
            width: settingsFlick.width
            spacing: Style.space(20)

            // Settings group: Mail.
            Column {
              width: parent.width
              spacing: Style.space(10)
              topPadding: 0

              PanelSeparator {
                visible: false
                foreground: root.foreground
              }

              Text {
                text: "Mail"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }
            }

            Toggle {
              id: notificationSetting
              width: parent.width
              label: "Notifications"
              description: "Show notification toasts on this computer when new email arrives."
              checked: service.notify
              foreground: root.foreground
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              onClicked: root.toggleNotify()
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "OPEN IN HEY WITH"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PlainTextDropdown {
                id: openActionDropdown
                width: parent.width
                showLabel: false
                options: root.clickActionOptions
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onChanged: function(value) {
                  root.persistSettings({
                    openAction: value,
                    openButtonAction: undefined,
                    toastClickAction: undefined,
                    emailClickAction: undefined
                  })
                }

                Binding on value { value: service.openAction }
              }
            }

            // Settings group: Bar and panel.
            Column {
              width: parent.width
              spacing: Style.space(10)
              topPadding: Style.space(6)

              PanelSeparator {
                visible: true
                foreground: root.foreground
              }

              Text {
                text: "Bar and panel"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "BAR ICON"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PlainTextDropdown {
                id: barIconDropdown
                width: parent.width
                showLabel: false
                options: [
                  { value: "hey", label: "HEY logo", icon: "hey" },
                  { value: "email", label: "Envelope", icon: "email" },
                  { value: "email-outline", label: "Envelope (outline)", icon: "email-outline" },
                  { value: "inbox", label: "Inbox tray", icon: "inbox" },
                  { value: "mailbox", label: "Mailbox", icon: "mailbox" },
                  { value: "at", label: "At sign", icon: "at" },
                  { value: "wave", label: "Waving hand", icon: "wave" }
                ]
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onChanged: function(value) { root.persistSettings({ barIcon: value }) }

                Binding on value { value: String(service.barIcon) }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "OPEN THE PANEL ON"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PlainTextDropdown {
                id: openOnDropdown
                width: parent.width
                showLabel: false
                options: [
                  { value: "last", label: "The tab used last" },
                  { value: "new", label: "New for you" }
                ]
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onChanged: function(value) { root.persistSettings({ openOn: value }) }

                Binding on value { value: String(service.openOn) }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "LINE UNDER HEY"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PlainTextDropdown {
                id: factsDropdown
                width: parent.width
                showLabel: false
                options: [
                  { value: "rotate", label: "Rotating facts about your mail" },
                  { value: "first", label: "Just the new email count" },
                  { value: "latest", label: "Just who wrote last" },
                  { value: "off", label: "Nothing" }
                ]
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onChanged: function(value) { root.persistSettings({ factsLine: value }) }

                Binding on value { value: String(service.factsLine) }
              }
            }

            // Which tabs show (New and Previously seen always do).
            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "TABS"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Flow {
                width: parent.width
                spacing: Style.space(4)

                Repeater {
                  model: [
                    { tab: "aside", label: "Set Aside" }, { tab: "later", label: "Reply Later" },
                    { tab: "bubble", label: "Bubble Up" }, { tab: "feed", label: "The Feed" },
                    { tab: "trail", label: "Paper Trail" }, { tab: "screener", label: "Screener" },
                    { tab: "search", label: "Search" }
                  ]

                  Button {
                    required property var modelData
                    readonly property bool shown: root.tabShown(modelData.tab)
                    text: (shown ? "✓ " : "") + modelData.label
                    selected: shown
                    tooltipText: shown ? "Shown: click to hide" : "Hidden: click to show"
                    foreground: root.foreground
                    background: "transparent"
                    accent: Commons.Color.accent
                    bordered: true
                    fontFamily: root.fontFamily
                    fontSize: Style.font.bodySmall
                    horizontalPadding: Style.space(7)
                    verticalPadding: Style.space(2)
                    onClicked: {
                      var hidden = service.hiddenTabs.filter(function(tab) { return tab !== modelData.tab })
                      if (shown) hidden.push(modelData.tab)
                      root.persistSettings({ hiddenTabs: hidden.length > 0 ? hidden : undefined })
                    }
                  }
                }
              }
            }

            // Settings group: Row menu.
            Column {
              width: parent.width
              spacing: Style.space(10)
              topPadding: Style.space(6)

              PanelSeparator {
                visible: true
                foreground: root.foreground
              }

              Text {
                text: "Row menu"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }
            }

            // What the row menu (More…) offers: a copy of the menu, every chip a switch,
            // folded shut behind Choose….
            Column {
              width: parent.width
              spacing: Style.space(6)

              Item {
                width: parent.width
                implicitHeight: Math.max(menuSettingsTitle.implicitHeight, menuChoicesButton.implicitHeight)

                Text {
                  id: menuSettingsTitle
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  text: "IN THE MORE… MENU"
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Text {
                  anchors.right: menuChoicesButton.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.menuSettingsCount.on === root.menuSettingsCount.all ? "everything"
                    : root.menuSettingsCount.on + " of " + root.menuSettingsCount.all
                  textFormat: Text.PlainText
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Button {
                  id: menuChoicesButton
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.menuChoicesOpen ? "Done" : "Choose…"
                  foreground: root.foreground
                  background: "transparent"
                  accent: Commons.Color.accent
                  bordered: true
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(7)
                  verticalPadding: Style.space(1)
                  onClicked: root.menuChoicesOpen = !root.menuChoicesOpen
                }
              }

              Repeater {
                model: root.menuChoicesOpen ? root.menuSettings : []

                Column {
                  id: menuSection
                  required property var modelData
                  width: parent.width
                  spacing: Style.space(3)

                  Text {
                    text: menuSection.modelData.title.toUpperCase()
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  Text {
                    visible: menuSection.modelData.rows[0].length === 0
                    text: menuSection.modelData.empty || ""
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Repeater {
                    model: menuSection.modelData.rows

                    Flow {
                      id: menuSettingsRow
                      required property var modelData
                      visible: modelData.length > 0
                      width: parent.width
                      spacing: Style.space(4)

                      Repeater {
                        model: menuSettingsRow.modelData

                        Button {
                          required property var modelData
                          readonly property bool waiting: modelData.key !== "hiddenMenuChoices" && !root.menuLookupsComplete
                          text: modelData.label
                          selected: modelData.shown
                          enabled: !waiting
                          opacity: waiting ? 0.3 : modelData.shown ? 1 : 0.45
                          tooltipText: modelData.shown ? "In the menu: click to leave it out" : "Left out: click to show it"
                          foreground: modelData.danger ? root.urgent : root.foreground
                          background: "transparent"
                          accent: Commons.Color.accent
                          bordered: true
                          fontFamily: root.fontFamily
                          fontSize: Style.font.bodySmall
                          horizontalPadding: Style.space(7)
                          verticalPadding: Style.space(2)
                          onClicked: root.toggleMenuName(modelData.key, modelData.name)
                        }
                      }
                    }
                  }
                }
              }

              Text {
                visible: root.menuChoicesOpen
                width: parent.width
                text: (root.menuLookupsComplete ? "" : "Reading your collections, labels and workflows: those wait until every account's are in. ")
                  + "Click a choice to leave it out (dimmed) or bring it back; the keys still work. A section goes when you leave all of it out. With every collection, label or workflow left out, one made later starts left out too; while any is in, new ones start in."
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.Wrap
              }
            }

            // Settings group: Search.
            Column {
              width: parent.width
              spacing: Style.space(10)
              topPadding: Style.space(6)

              PanelSeparator {
                visible: true
                foreground: root.foreground
              }

              Text {
                text: "Search"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "SEARCH AFTER A PAUSE OF"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PlainTextDropdown {
                id: searchDelayDropdown
                width: parent.width
                showLabel: false
                options: [
                  { value: "300", label: "0.3 seconds" },
                  { value: "600", label: "0.6 seconds" },
                  { value: "1000", label: "1 second" },
                  { value: "1500", label: "1.5 seconds" }
                ]
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onChanged: function(value) { root.persistSettings({ searchDelayMs: Number(value) }) }

                Binding on value { value: String(service.searchDelayMs) }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "KEEP A SEARCH FOR NEXT TIME"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PlainTextDropdown {
                id: searchKeepDropdown
                width: parent.width
                showLabel: false
                options: [
                  { value: "0", label: "No, start empty" },
                  { value: "5", label: "5 minutes" },
                  { value: "30", label: "30 minutes" },
                  { value: "-1", label: "Always" }
                ]
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onChanged: function(value) { root.persistSettings({ searchKeepMinutes: Number(value) }) }

                Binding on value { value: String(service.searchKeepMinutes) }
              }
            }

            // What from:me and to:me stand for in Search.
            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "ADDRESSES THAT COUNT AS ME"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Text {
                visible: service._myAddresses === null || service.meAddresses.length === 0
                width: parent.width
                text: service._myAddresses === null ? "Looking for your addresses…" : "None found yet: add them below."
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.WrapAnywhere
              }

              // Each address, with × to stop it counting as me: a typed one leaves the field
              // below, a found one is left out (meNot) until "Count them again".
              Repeater {
                model: service._myAddresses === null ? [] : service.meAddresses

                Item {
                  id: meRow
                  required property var modelData
                  width: parent.width
                  implicitHeight: Math.max(meText.implicitHeight, meRemove.implicitHeight)

                  Text {
                    id: meText
                    anchors.left: parent.left
                    anchors.right: meRemove.left
                    anchors.rightMargin: Style.space(6)
                    anchors.verticalCenter: parent.verticalCenter
                    text: meRow.modelData
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }

                  Button {
                    id: meRemove
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    iconText: "\u{F0156}"
                    tooltipText: "Not me"
                    foreground: root.foreground
                    background: "transparent"
                    accent: Commons.Color.accent
                    bordered: false
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    iconSize: Style.font.bodySmall
                    horizontalPadding: Style.space(4)
                    verticalPadding: 0
                    onClicked: root.notMe(meRow.modelData)
                  }
                }
              }

              Row {
                visible: service.notMeAddresses.length > 0
                spacing: Style.space(6)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: service.notMeAddresses.length + " found " + (service.notMeAddresses.length === 1 ? "address" : "addresses") + " left out"
                  textFormat: Text.PlainText
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Button {
                  text: "Count them again"
                  foreground: root.foreground
                  background: "transparent"
                  accent: Commons.Color.accent
                  bordered: true
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(6)
                  verticalPadding: Style.space(1)
                  onClicked: root.persistSettings({ meNot: undefined })
                }
              }

              Text {
                width: parent.width
                text: "Found: your HEY account's address and every contact address holding all the words of its name. Add others here, separated by commas."
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.Wrap
              }

              TextField {
                id: meAlsoField
                width: parent.width
                placeholderText: "Also me: you@example.com, …"
                foreground: root.foreground
                accent: Commons.Color.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                text: String(service.settings && service.settings.meAlso || "")
                onEditingFinished: {
                  var value = text.trim()
                  if (value !== String(service.settings && service.settings.meAlso || ""))
                    root.persistSettings({ meAlso: value === "" ? undefined : value })
                }
              }
            }

          }
        }
      }
    }
  }
}
