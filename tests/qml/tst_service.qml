import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "../../src"
import "../../src/Model.js" as Model
import "../../src/Search.js" as Search

TestCase {
  name: "ServiceSetup"

  property var service: null

  Component {
    id: serviceComponent
    Service {}
  }

  Component {
    id: barViewComponent
    QtObject {
      property var service: null
      readonly property int unreadCount: service ? service.unreadCount : -1
      readonly property string accountFilter: service ? service.accountFilter : "missing"
    }
  }

  function init() {
    Quickshell.resetDetachedCommands()
    service = serviceComponent.createObject(this)
    verify(service !== null)
    service.watchDebounceMs = 0
    // The refresh timer's start trigger fires on the first turn of the event
    // loop: let it, so every test begins as the shell does, mid-probe.
    tick()
    verify(findProbeProcess().running)
  }

  // Lets zero-length timers — the debounce, the follow-up refresh — fire.
  function tick() { wait(1) }

  // The refresh timer fires once at creation, so a probe is usually already in
  // flight; asking again would only queue a follow-up.
  function beginRefresh() { if (!service.busy) service.refresh() }

  function cleanup() {
    service.destroy()
    service = null
  }

  function processCommand(process) {
    // RowActions destroys each finished process; the registry can still hold it.
    if (!process) return []
    var raw = process.command
    var payload = Model.capturedCommandPayload(raw)
    var setupLock = JSON.stringify(raw) === JSON.stringify(Model.setupLockCheckCommand())
    if (!setupLock && payload.length > 0 && (payload[0] === "hey" || payload[0] === "setpriv"
        || payload[0] === "omarchy-notification-send"
        || (payload[0] === "bash" && String(payload[2] || "").indexOf("hey") !== -1))) {
      verify(raw.length > payload.length, "HEY command has a producer-side output guard")
      compare(raw[0], "setpriv")
      compare(raw[1], "--pdeathsig")
      compare(raw[2], "TERM")
      compare(raw[3], "bash")
      compare(raw[4], "-o")
      compare(raw[5], "pipefail")
      compare(raw[6], "-c")
      compare(raw[8], "hey-output-guard")
      verify(Number(raw[9]) > 0)
      verify(Number(raw[10]) > 0)
      verify(Number(raw[11]) >= 0)
      verify(Number(raw[12]) > 0)
      if (payload[0] === "setpriv" && payload.indexOf("watch") !== -1) compare(Number(raw[11]), 0)
      else verify(Number(raw[11]) > 0)
    }
    return payload
  }

  function findProbeProcess() {
    for (var i = 0; i < ProcessRegistry.processes.length; i++) {
      var process = ProcessRegistry.processes[i]
      var command = processCommand(process)
      if (command.length > 2 && command[0] === "bash" && command[1] === "-c"
          && String(command[2]).indexOf("command -v hey") !== -1) return process
    }
    return null
  }

  function findHeyProcess(subcommand) {
    for (var i = 0; i < ProcessRegistry.processes.length; i++) {
      var process = ProcessRegistry.processes[i]
      var command = processCommand(process)
      // "box" is the Imbox read, not a Reply Later or Set Aside one (box view).
      if (command.length > 1 && command[0] === "hey" && command[1] === subcommand
          && !(subcommand === "box" && command[2] === "view")) return process
    }
    return null
  }

  // Walks a refresh past the probe and the accounts list so the Imbox read
  // is the next process to run.
  function refreshToBox(accountsOK) {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    var accounts = findHeyProcess("account")
    verify(accounts !== null)
    if (accountsOK) {
      accounts.complete(0, '{"ok":true,"data":[{"id":"1","name":"Personal"},{"id":"all","name":"All"}]}', "")
    } else {
      accounts.complete(1, "", '{"ok":false,"error":"unknown command \\"account\\" for \\"hey\\"","code":"usage"}')
      compare(processCommand(accounts), ["hey", "accounts", "list", "--json"])
      accounts.complete(1, "", '{"ok":false,"error":"unknown command \\"accounts\\" for \\"hey\\"","code":"usage"}')
    }
    var box = findHeyProcess("box")
    verify(box !== null)
    return box
  }

  // The Reply Later and Set Aside reads that run beside the Imbox's.
  function findKeptBoxProcess(box) {
    for (var i = 0; i < ProcessRegistry.processes.length; i++) {
      var command = processCommand(ProcessRegistry.processes[i])
      if (command.length > 3 && command[0] === "hey" && command[1] === "box" && command[2] === "view" && command[3] === box)
        return ProcessRegistry.processes[i]
    }
    return null
  }

  function finishKeptBoxes() {
    var boxes = ["laterbox", "asidebox", "bubblebox"]
    for (var i = 0; i < boxes.length; i++) {
      var process = findKeptBoxProcess(boxes[i])
      if (process && process.running) process.complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    }
  }

  // Walks a refresh all the way through, so the service is idle with the
  // watch running.
  function settle() {
    refreshToBox(true).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    finishKeptBoxes()
    compare(service.busy, false)
  }

  // Completes a refresh that is in flight, probe first.
  function finishRefresh() {
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"1","name":"Personal"}]}', "")
    findHeyProcess("box").complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    finishKeptBoxes()
  }

  function findWatchProcess() {
    for (var i = 0; i < ProcessRegistry.processes.length; i++) {
      var process = ProcessRegistry.processes[i]
      var command = processCommand(process)
      if (command.length > 0 && command[0] === "setpriv") return process
    }
    return null
  }

  function findToastProcess() {
    for (var i = 0; i < ProcessRegistry.processes.length; i++) {
      var process = ProcessRegistry.processes[i]
      var command = processCommand(process)
      if (command.length > 0 && command[0] === "omarchy-notification-send") return process
    }
    return null
  }

  function findSetupLockProcess() {
    var expected = JSON.stringify(Model.setupLockCheckCommand())
    for (var i = 0; i < ProcessRegistry.processes.length; i++) {
      var process = ProcessRegistry.processes[i]
      if (JSON.stringify(process.command) === expected) return process
    }
    return null
  }

  function test_account_filter_defaults_to_all_accounts() {
    compare(service.accountFilter, "")
  }

  function test_two_bar_views_share_the_account_filter() {
    service.notifications = [
      { id: "a", accountId: "42", unread: true },
      { id: "b", accountId: "7", unread: true }
    ]
    var viewA = barViewComponent.createObject(this, { service: service })
    var viewB = barViewComponent.createObject(this, { service: service })
    compare(viewA.unreadCount, 2)
    compare(viewB.unreadCount, 2)

    service.setAccountFilter("42")
    compare(viewA.accountFilter, "42")
    compare(viewB.accountFilter, "42")
    compare(viewA.unreadCount, 1)
    compare(viewB.unreadCount, 1)

    viewA.destroy()
    viewB.destroy()
  }

  function test_stale_account_filter_clears_when_accounts_change() {
    service.setAccountFilter("gone")
    service.accounts = [{ id: "1", name: "Personal" }]
    compare(service.accountFilter, "")
  }

  function test_matching_account_filter_is_kept_when_accounts_change() {
    service.setAccountFilter("1")
    service.accounts = [{ id: "1", name: "Personal" }]
    compare(service.accountFilter, "1")
  }

  function test_unread_count_follows_the_account_filter() {
    service.notifications = [
      { id: "a", accountId: "1", unread: true },
      { id: "b", accountId: "2", unread: true }
    ]

    compare(service.unreadCount, 2)
    service.setAccountFilter("1")
    compare(service.unreadCount, 1)
    service.setAccountFilter("missing")
    compare(service.unreadCount, 0)
  }

  function test_setup_stays_running_until_completion() {
    verify(service.tryStartSetup())
    compare(service.setupRunning, true)

    wait(50)
    verify(!service.tryStartSetup())
    compare(service.setupRunning, true)

    service.finishSetup()
    compare(service.setupRunning, false)
    verify(service.tryStartSetup())
    compare(service.setupRunning, true)
  }

  function test_setup_lock_check_recovers_stale_running_state() {
    service.setupRunning = true
    service.checkSetupRunning()

    var process = findSetupLockProcess()
    verify(process !== null)
    compare(process.command, Model.setupLockCheckCommand())
    verify(!service.tryStartSetup())

    process.complete(0, "", "")
    compare(service.setupRunning, false)
    verify(service.tryStartSetup())
  }

  function test_setup_lock_check_detects_a_running_process() {
    service.checkSetupRunning()

    var process = findSetupLockProcess()
    verify(process !== null)
    process.complete(1, "", "")
    compare(service.setupRunning, true)
  }

  function test_box_reads_the_imbox_for_every_account() {
    var box = refreshToBox(true)
    compare(processCommand(box), ["hey", "box", "imbox", "--account", "all", "--limit", "50", "--json"])

    box.complete(0, '{"ok":true,"data":{"id":1,"name":"Imbox","postings":[' +
      '{"id":7,"name":"Lunch on Thursday?","seen":false,"account_id":1,"creator":{"name":"Maria Delgado"}},' +
      '{"id":8,"name":"Invoice #4021","seen":true,"account_id":1,"creator":{"name":"Northwind Invoicing"}}]}}', "")
    compare(service.refreshing, false)
    compare(service.notifications.length, 2)
    compare(service.unreadCount, 1)
    compare(service.notifications[0].accountName, "Personal")
  }

  function test_opening_a_bubbled_up_thread_preserves_its_bubble() {
    var box = refreshToBox(true)
    box.complete(0, '{"ok":true,"data":{"id":1,"name":"Imbox","postings":[' +
      '{"id":7,"name":"Bubbled thread","seen":false,"bubbled_up":true,"account_id":1,"app_url":"https://app.hey.com/topics/5511"},' +
      '{"id":8,"name":"New thread","seen":false,"account_id":1,"app_url":"https://app.hey.com/topics/5512"}]}}', "")
    findHeyProcess("screener").complete(0, "0", "")

    var bubbled = service.notifications[0]
    var ordinary = service.notifications[1]
    compare(bubbled.id, "7")
    compare(ordinary.id, "8")

    service.openNotification(ordinary)
    var seen = findHeyProcess("seen")
    verify(seen !== null)
    compare(processCommand(seen), ["hey", "seen", "8", "--account", "1", "--json"])
    seen.complete(0, '{"ok":true,"data":{}}', "")

    service.openNotification(bubbled)

    verify(!seen.running, "opening a bubbled-up thread must not mark it seen and pop it")
    compare(service.notifications[0].unread, true)

    service.markRead(bubbled)
    verify(seen.running, "the explicit mark-seen action must still pop the bubble")
    compare(processCommand(seen), ["hey", "seen", "7", "--account", "1", "--json"])
  }

  function test_box_drops_the_account_filter_for_an_older_cli() {
    var box = refreshToBox(false)
    compare(processCommand(box), ["hey", "box", "imbox", "--limit", "50", "--json"])
  }

  function test_box_keeps_a_bounded_thread_limit() {
    service.settings = { maxNotifications: 20 }
    var box = refreshToBox(true)
    compare(processCommand(box), ["hey", "box", "imbox", "--account", "all", "--limit", "50", "--json"])
  }

  function test_watch_starts_once_signed_in() {
    verify(findWatchProcess() === null || !findWatchProcess().running)
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")

    var watch = findWatchProcess()
    verify(watch !== null)
    verify(watch.running)
    compare(processCommand(watch), ["setpriv", "--pdeathsig", "TERM", "hey", "--account", "all", "watch", "--events", "added,updated,deleted,new,resync"])
    compare(service.watching, true)
    // Alive is not the same as live: the watch has not said ready.
    compare(service.connected, false)
  }

  function test_probe_rejects_a_cli_older_than_the_minimum() {
    beginRefresh()
    findProbeProcess().complete(0, 'hey version 0.2.1\n{"ok":true,"data":{"authenticated":true}}', "")
    compare(service.cliOutdated, true)
    compare(service.lastError, "HEY CLI 1.11.0 or newer is required (omarchy-mise-install github:basecamp/hey-cli hey)")
    verify(findWatchProcess() === null || !findWatchProcess().running)
    // The panel still reads on the timer, degraded.
    verify(findHeyProcess("account").running)
  }

  function test_probe_accepts_a_cli_at_the_minimum() {
    beginRefresh()
    findProbeProcess().complete(0, 'hey version 1.11.0\n{"ok":true,"data":{"authenticated":true}}', "")
    compare(service.cliOutdated, false)
    compare(service.lastError, "")
    verify(findWatchProcess().running)
  }

  function test_an_intentional_stop_is_not_a_watch_failure() {
    settle()
    var watch = findWatchProcess()
    verify(watch.running)

    // Signed out since the last probe: the watch is stopped on purpose.
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":false}}', "")
    verify(!watch.running)
    compare(service.authenticated, false)
    compare(service.watchError, "")
    compare(service.watchRestartScheduled, false)
    compare(service.lastError, "")
  }

  function test_auth_lost_during_a_fetch_stops_the_watch() {
    settle()
    var watch = findWatchProcess()
    watch.emitLine('{"change":"ready","at":"2026-08-21T09:00:00.000Z"}')
    compare(service.connected, true)

    var box = refreshToBox(true)
    box.complete(3, "", '{"ok":false,"error":"not logged in","code":"auth"}')
    compare(service.authenticated, false)
    verify(!watch.running)
    compare(service.connected, false)
    compare(service.watchError, "")
  }

  function test_a_failed_mark_seen_re_reads_even_while_live() {
    settle()
    service.connected = true
    service.notifications = [{ id: "7", unread: true }]
    service.markRead(service.notifications[0])
    var seen = findHeyProcess("seen")
    verify(seen !== null)
    compare(processCommand(seen), ["hey", "seen", "7", "--json"])

    seen.complete(1, "", '{"ok":false,"error":"could not mark as seen","code":"api"}')
    // The panel marked it seen optimistically and the cable has nothing to
    // say about a request that failed: the delayed re-read puts it back.
    compare(service.refreshAfterReadScheduled, true)
    compare(service.actionStatus, "could not mark as seen")
    compare(service.actionStatusScheduled, true)
  }

  function test_marks_queue_one_after_another() {
    settle()
    service.notifications = [{ id: "7", unread: true }, { id: "8", unread: true }]
    service.markRead(service.notifications[0])
    service.markRead(service.notifications[1])
    var seen = findHeyProcess("seen")
    compare(processCommand(seen), ["hey", "seen", "7", "--json"])
    seen.complete(0, '{"ok":true,"data":{}}', "")
    // The second mark runs once the first has answered.
    compare(processCommand(seen), ["hey", "seen", "8", "--json"])
    verify(seen.running)
    compare(service.actionStatus, "Marking email as seen…")
    seen.complete(0, '{"ok":true,"data":{}}', "")
    compare(service.actionStatus, "Marked as seen")
    compare(service.actionStatusScheduled, true)
  }

  function test_a_mark_seen_while_live_leaves_the_re_read_to_the_cable() {
    settle()
    service.connected = true
    service.notifications = [{ id: "7", unread: true }]
    service.markRead(service.notifications[0])
    findHeyProcess("seen").complete(0, '{"ok":true,"data":{}}', "")
    compare(service.refreshAfterReadScheduled, false)
  }

  // The row menu's actions (RowActions.qml), run through service.actions.
  function findHeyCommand(words) {
    for (var i = ProcessRegistry.processes.length - 1; i >= 0; i--) {
      var process = ProcessRegistry.processes[i]
      var command = processCommand(process)
      var match = command.length >= words.length + 1 && command[0] === "hey"
      for (var w = 0; match && w < words.length; w++) match = command[w + 1] === words[w]
      if (match && process.running) return process
    }
    return null
  }

  function test_taking_a_thread_out_of_set_aside_moves_it_to_the_imbox_and_can_be_undone() {
    settle()
    service.connected = true
    service.asideNotifications = [{ id: "7", topicId: "70", accountId: "", unread: false }, { id: "8", accountId: "" }]
    verify(service.actions.run({ kind: "leaveBox" }, service.asideNotifications[0], "aside"))
    // The row leaves the tab before HEY answers.
    compare(service.asideNotifications.length, 1)
    compare(service.asideNotifications[0].id, "8")
    var move = findHeyCommand(["move"])
    verify(move !== null)
    compare(processCommand(move), ["hey", "move", "7", "--to=imbox", "--json"])
    compare(service.actionStatus, "Taking it out of Set Aside…")
    move.complete(0, '{"ok":true,"data":{}}', "")
    compare(service.actionStatus, "Out of Set Aside")
    compare(service.refreshAfterReadScheduled, false)
    verify(service.actions.canUndo)

    verify(service.actions.undoLast())
    var back = findHeyCommand(["move"])
    compare(processCommand(back), ["hey", "move", "7", "--to=asidebox", "--json"])
    back.complete(0, '{"ok":true,"data":{}}', "")
    compare(service.actionStatus, "Back in Set Aside")
    verify(!service.actions.canUndo)
  }

  function test_a_failed_take_out_of_reply_later_re_reads() {
    settle()
    service.connected = true
    service.accounts = [{ id: "42", name: "Work" }]
    service.laterNotifications = [{ id: "9", accountId: "42", unread: true }]
    service.actions.run({ kind: "leaveBox" }, service.laterNotifications[0], "later")
    compare(service.laterNotifications.length, 0)
    var move = findHeyCommand(["move"])
    compare(processCommand(move), ["hey", "move", "9", "--to=imbox", "--json", "--account=42"])
    move.complete(1, "", '{"ok":false,"error":"could not move","code":"api"}')
    compare(service.actionStatus, "could not move")
    compare(service.refreshAfterReadScheduled, true)
    verify(!service.actions.canUndo)
  }

  function test_leave_box_does_nothing_outside_set_aside_and_reply_later() {
    settle()
    service.notifications = [{ id: "7", accountId: "" }]
    verify(!service.actions.run({ kind: "leaveBox" }, service.notifications[0], "unread"))
    compare(service.notifications.length, 1)
    verify(findHeyCommand(["move"]) === null)
  }

  function test_undoing_a_trash_restores_the_thread_and_its_unseen_state() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "", unread: true }]
    service.actions.run({ kind: "trash" }, service.notifications[0], "unread")
    compare(service.notifications.length, 0)
    findHeyCommand(["trash"]).complete(0, '{"ok":true,"data":{}}', "")
    service.actions.undoLast()
    var restore = findHeyCommand(["restore"])
    compare(processCommand(restore), ["hey", "restore", "70", "--json"])
    restore.complete(0, '{"ok":true,"data":{}}', "")
    // The second step runs once the first has answered.
    compare(processCommand(findHeyCommand(["unseen"])), ["hey", "unseen", "7", "--json"])
  }

  function test_a_reply_waits_and_an_undo_hands_it_back() {
    settle()
    var item = { id: "7", topicId: "70", accountId: "", title: "Hi" }
    var returned = null
    service.actions.sendCancelled.connect(function(send) { returned = send })
    verify(service.actions.run({ kind: "reply" }, item, "unread", { text: "On my way" }))
    verify(service.actions.pendingSend !== null)
    compare(service.actionStatus, "Sending reply in 10 s")
    verify(findHeyCommand(["reply"]) === null)
    verify(service.actions.undoLast())
    compare(service.actions.pendingSend, null)
    compare(returned.text, "On my way")
    compare(service.actionStatus, "Reply not sent")
    verify(findHeyCommand(["reply"]) === null)
  }

  function test_a_reply_goes_when_the_wait_is_over() {
    settle()
    var item = { id: "7", topicId: "70", accountId: "" }
    service.actions.run({ kind: "reply" }, item, "unread", { text: "-- dashes stay text" })
    service.actions.flushSend()
    var reply = findHeyCommand(["reply"])
    compare(processCommand(reply), ["hey", "reply", "70", "--message=-- dashes stay text", "--json"])
    reply.complete(0, '{"ok":true,"data":{}}', "")
    compare(service.actionStatus, "Reply sent")
  }

  function test_an_empty_reply_or_a_forward_without_an_address_is_not_queued() {
    settle()
    var item = { id: "7", topicId: "70", accountId: "" }
    verify(!service.actions.run({ kind: "reply" }, item, "unread", { text: "   " }))
    verify(!service.actions.run({ kind: "forward" }, item, "unread", { to: "sarah", text: "" }))
    compare(service.actions.pendingSend, null)
  }

  function test_a_forward_goes_to_the_typed_address() {
    settle()
    var item = { id: "7", topicId: "70", accountId: "" }
    service.actions.run({ kind: "forward" }, item, "unread", { to: "sarah@example.com", text: "FYI" })
    service.actions.flushSend()
    compare(processCommand(findHeyCommand(["forward"])),
      ["hey", "forward", "70", "--to=sarah@example.com", "--message=FYI", "--json"])
  }

  function test_share_copies_the_link_and_undo_turns_it_off() {
    settle()
    var item = { id: "7", topicId: "70", accountId: "" }
    service.actions.run({ kind: "share" }, item, "unread")
    findHeyCommand(["share"]).complete(0, '{"ok":true,"data":{"url":"https://hey.link/abc"}}', "")
    var copy = Quickshell.detachedCommands[Quickshell.detachedCommands.length - 1]
    compare(copy, ["wl-copy", "--", "https://hey.link/abc"])
    service.actions.undoLast()
    compare(processCommand(findHeyCommand(["unshare"])), ["hey", "unshare", "70", "--json"])
  }

  function test_a_new_collection_is_made_then_the_thread_added() {
    settle()
    var item = { id: "7", topicId: "70", accountId: "" }
    service.actions.run({ kind: "newCollection" }, item, "unread", { text: "  Road   Trips " })
    var create = findHeyCommand(["collection", "create"])
    compare(processCommand(create), ["hey", "collection", "create", "--json", "--", "Road Trips"])
    create.complete(0, '{"ok":true,"data":{"id":501,"name":"Road Trips"}}', "")
    var add = findHeyCommand(["collection", "add"])
    compare(processCommand(add), ["hey", "collection", "add", "70", "--to=501", "--json"])
    add.complete(0, '{"ok":true,"data":{}}', "")
    compare(service.actionStatus, "In Road Trips (new)")
  }

  function test_lookups_load_collections_and_workflow_stages() {
    settle()
    service.actions.loadLookups("")
    findHeyCommand(["collection", "list"]).complete(0, '{"ok":true,"data":[{"id":501,"name":"Road Trips"}]}', "")
    findHeyCommand(["workflow", "list"]).complete(0, '{"ok":true,"data":[{"id":601,"name":"Action"}]}', "")
    findHeyCommand(["workflow", "view", "601"]).complete(0,
      '{"ok":true,"data":{"id":601,"name":"Action","stages":[{"id":69153,"name":"Acknowledge"}]}}', "")
    var found = service.actions.lookupsFor("")
    compare(found.collections[0].name, "Road Trips")
    compare(found.workflows[0].stages[0].name, "Acknowledge")
    // Once per account.
    service.actions.loadLookups("")
    verify(findHeyCommand(["collection", "list"]) === null)
  }

  function test_reading_a_thread_asks_hey_once_and_keeps_it_for_a_second_look() {
    settle()
    var item = { id: "7", topicId: "2207", accountId: "42" }
    var got = null
    service.accounts = [{ id: "42", name: "Work" }]
    service.actions.readThread(item, function(result) { got = result })
    var process = findHeyCommand(["thread", "read", "2207"])
    verify(process !== null)
    verify(processCommand(process).indexOf("--account=42") > 0)
    verify(processCommand(process).indexOf("--json") > 0)
    process.complete(0, '{"ok":true,"data":[{"id":2,"created_at":"2026-12-17T15:00","creator":{"name":"Sarah"},"body":"Yes!"},'
      + '{"id":1,"created_at":"2026-12-17T14:00","creator":{"name":"Alex"},"body":"Ferry Friday?"}]}', "")
    compare(got.ok, true)
    compare(got.messages.length, 2)
    compare(got.messages[0].from, "Alex")
    compare(service.actions.cachedThread(item).messages[1].body, "Yes!")
    service.accounts = []
  }

  function test_reading_a_thread_reports_hey_errors_and_needs_a_topic() {
    settle()
    var got = null
    compare(service.actions.readThread({ id: "7", topicId: "" }, function(result) { got = result }), false)
    compare(got.ok, false)
    service.actions.readThread({ id: "8", topicId: "71", accountId: "" }, function(result) { got = result })
    findHeyCommand(["thread", "read", "71"]).complete(2, "", '{"ok":false,"error":"Topic not found"}')
    compare(got.ok, false)
    verify(got.error.length > 0)
    verify(service.actions.cachedThread({ topicId: "71" }) === null)
  }

  function test_feed_and_paper_trail_are_read_sorted_and_marked_seen_quietly() {
    settle()
    service._glanceAtMs = 0
    service.readGlance(15000)
    findHeyCommand(["box", "view", "feedbox"]).complete(0, '{"ok":true,"data":{"postings":['
      + '{"id":1,"topic_id":10,"name":"Old","created_at":"2026-12-01T10:00:00Z","seen":false},'
      + '{"id":2,"topic_id":20,"name":"New","created_at":"2026-12-17T10:00:00Z","seen":false}]}}', "")
    findHeyCommand(["box", "view", "trailbox"]).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    compare(service.feedNotifications.length, 2)
    compare(service.trailNotifications.length, 0)
    compare(service.feedNotifications[0].title, "New")
    // Within the age given, no second read.
    service.readGlance(15000)
    verify(findHeyCommand(["box", "view", "feedbox"]) === null)
    var item = service.feedNotifications[1]
    verify(item.unread)
    service.markSeen(item)
    compare(service.feedNotifications[1].unread, false)
    // A failed mark turns it unseen again and says why.
    findHeyCommand(["seen", "1"]).complete(1, "", '{"ok":false,"error":"Rate limited"}')
    compare(service.feedNotifications[1].unread, true)
    verify(service.lastError.indexOf("Rate limited") >= 0)
    service.lastError = ""
    service.markSeen(service.feedNotifications[1])
    findHeyCommand(["seen", "1"]).complete(0, '{"ok":true}', "")
    compare(service.feedNotifications[1].unread, false)
    // Moved out of the Feed: the row goes.
    service.dropRow("2")
    compare(service.feedNotifications.length, 1)
    // A failed read may be tried again at once.
    service._glanceAtMs = 0
    service.readGlance(0)
    findHeyCommand(["box", "view", "feedbox"]).complete(5, "", '{"ok":false,"error":"Rate limited"}')
    compare(service._glanceAtMs, 0)
    compare(service.feedNotifications.length, 1)
  }

  function test_watch_does_not_start_while_signed_out() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":false}}', "")
    verify(findWatchProcess() === null || !findWatchProcess().running)
    compare(service.watching, false)
  }

  function test_ready_makes_the_watch_live_and_reads_the_imbox() {
    settle()
    var watch = findWatchProcess()

    watch.emitLine('{"change":"ready","at":"2026-08-21T09:00:00.000Z"}')
    compare(service.connected, true)
    tick()
    // The read on ready is the one that closes the startup gap.
    compare(service.refreshing, true)
    verify(findProbeProcess().running)
  }

  function test_disconnected_turns_live_off_without_a_read() {
    settle()
    var watch = findWatchProcess()
    watch.emitLine('{"change":"ready","at":"2026-08-21T09:00:00.000Z"}')
    tick()
    finishRefresh()
    compare(service.connected, true)

    watch.emitLine('{"change":"disconnected","at":"2026-08-21T09:05:00.000Z"}')
    tick()
    compare(service.connected, false)
    compare(service.watching, true)
    compare(service.refreshing, false)

    // The catch-up after the reconnect says ready again: live, and a read.
    watch.emitLine('{"change":"ready","at":"2026-08-21T09:06:00.000Z"}')
    tick()
    compare(service.connected, true)
    compare(service.refreshing, true)
  }

  // The lines hey watch writes for new mail: the Imbox's, and The Feed's.
  readonly property string newLunchLine: '{"change":"added","at":"2026-08-21T09:00:20.000Z","box":{"id":24088,"kind":"imbox","name":"Imbox"},"posting_id":9001,"thread_id":5511,"new":true,"posting":{"id":9001,"name":"Lunch on Thursday?","summary":"Are you free around noon?","creator":{"name":"Maria Delgado"}}}'
  readonly property string newInvoiceLine: '{"change":"added","at":"2026-08-21T09:00:25.000Z","box":{"id":24088,"kind":"imbox","name":"Imbox"},"posting_id":9002,"thread_id":5512,"new":true,"posting":{"id":9002,"name":"Invoice #4021","creator":{"name":"Northwind Invoicing"}}}'
  readonly property string newDealsLine: '{"change":"added","at":"2026-08-21T09:00:30.000Z","box":{"id":24089,"kind":"feedbox","name":"The Feed"},"posting_id":9003,"thread_id":5513,"new":true,"posting":{"id":9003,"name":"48 hours only","creator":{"name":"Weekend Deals"}}}'
  readonly property string readLunchLine: '{"change":"updated","at":"2026-08-21T09:01:00.000Z","box":{"id":24088,"kind":"imbox","name":"Imbox"},"posting_id":9001,"thread_id":5511,"new":false,"posting":{"id":9001,"name":"Lunch on Thursday?","seen":true,"creator":{"name":"Maria Delgado"}}}'

  // Settles with toasts on and the toast debounce, like the read's, at zero.
  function settleNotifying() {
    service.settings = { notify: true }
    service.toastDebounceMs = 0
    settle()
  }

  function test_a_new_imbox_line_is_a_toast_from_the_plugin() {
    settleNotifying()
    var watch = findWatchProcess()
    compare(processCommand(watch), ["setpriv", "--pdeathsig", "TERM", "hey", "--account", "all", "watch", "--events", "added,updated,deleted,new,resync"])

    watch.emitLine(newLunchLine)
    tick()
    var toast = findToastProcess()
    verify(toast !== null)
    verify(toast.running)
    compare(processCommand(toast), [
      "omarchy-notification-send",
      "--app-name", "HEY",
      "-u", "low",
      "--exec", "omarchy-launch-webapp 'https://app.hey.com'",
      "HEY\nLunch on Thursday?",
      "Are you free around noon?",
      "-i", Model.toastIcon,
      "-p"
    ])
    // The line is a wake-up too, as every line is.
    compare(service.refreshing, true)
  }

  function test_two_new_lines_in_the_window_are_one_toast() {
    settleNotifying()
    var watch = findWatchProcess()

    watch.emitLine(newLunchLine)
    watch.emitLine(newInvoiceLine)
    tick()
    var toast = findToastProcess()
    verify(toast !== null)
    compare(processCommand(toast).slice(-5), ["HEY\n2 new in Imbox", "Maria Delgado, Northwind Invoicing", "-i", "hey", "-p"])
    toast.complete(0, "42\n", "")
    compare(service._toastId, 42)
  }

  function test_the_next_burst_replaces_the_toast() {
    settleNotifying()
    var watch = findWatchProcess()

    watch.emitLine(newLunchLine)
    tick()
    var toast = findToastProcess()
    compare(processCommand(toast).indexOf("-r"), -1)
    toast.complete(0, "42\n", "")

    watch.emitLine(newInvoiceLine)
    tick()
    compare(processCommand(toast).slice(-6), ["HEY\nInvoice #4021", "-i", "hey", "-p", "-r", "42"])

    // A send that printed no id leaves the last one in place.
    toast.complete(1, "", "notify-send: no notification daemon")
    compare(service._toastId, 42)
  }

  function test_new_mail_in_the_feed_does_not_toast() {
    settleNotifying()
    findWatchProcess().emitLine(newDealsLine)
    tick()
    verify(findToastProcess() === null || !findToastProcess().running)
    // It still wakes the read, like any change.
    compare(service.refreshing, true)
  }

  function test_a_line_that_is_not_new_does_not_toast() {
    settleNotifying()
    findWatchProcess().emitLine(readLunchLine)
    tick()
    verify(findToastProcess() === null || !findToastProcess().running)
  }

  function test_notify_off_does_not_toast() {
    service.toastDebounceMs = 0
    settle()
    findWatchProcess().emitLine(newLunchLine)
    tick()
    verify(findToastProcess() === null || !findToastProcess().running)
  }

  function test_a_non_boolean_notify_setting_is_off() {
    service.settings = { notify: "true" }
    service.toastDebounceMs = 0
    settle()
    compare(service.notify, false)
    findWatchProcess().emitLine(newLunchLine)
    tick()
    verify(findToastProcess() === null || !findToastProcess().running)
  }

  function test_refresh_interval_stays_at_ten_minutes() {
    service.settings = { refreshIntervalSec: 60 }
    compare(service.refreshIntervalSec, 600)
  }

  function test_open_action_accepts_known_settings_only() {
    compare(service.openAction, "app")

    service.settings = { openAction: "browser" }
    compare(service.openAction, "browser")

    service.settings = { openAction: "app" }
    compare(service.openAction, "app")

    service.settings = { openAction: "unexpected" }
    compare(service.openAction, "app")
  }

  function test_one_open_setting_for_notifications_and_the_open_button() {
    // Someone who chose only the ↗ button's place before the two were one keeps it.
    service.settings = { openButtonAction: "browser" }
    compare(service.openAction, "browser")
    compare(service.openButtonAction, "browser")
    service.settings = { openAction: "app", openButtonAction: "browser" }
    compare(service.openButtonAction, "app")
  }

  function test_a_delivery_offer_waits_for_an_answer_and_goes_on_sign_out() {
    service.offerDelivery({ contactId: "42", to: "feed", from: "imbox", toLabel: "The Feed" })
    compare(service.deliveryOffer.contactId, "42")
    service.answerDelivery(false)
    compare(service.deliveryOffer, null)
    service.offerDelivery({ contactId: "42", to: "feed", from: "imbox", toLabel: "The Feed" })
    service.signedOut()
    compare(service.deliveryOffer, null)
  }

  function test_open_action_preserves_a_shared_existing_destination() {
    service.settings = { toastClickAction: "browser", emailClickAction: "browser" }
    compare(service.openAction, "browser")

    service.settings = { toastClickAction: "browser", emailClickAction: "tui" }
    compare(service.openAction, "app")
  }

  function test_email_click_can_open_its_topic_in_the_tui() {
    service.settings = { openAction: "tui" }
    service.openNotification({ id: "7", accountId: "42", title: "Lunch on Thursday?", url: "https://app.hey.com/topics/5511", unread: false })

    // And a third, that focuses the window once it shows.
    compare(Quickshell.detachedCommands.length, 3)
    compare(Quickshell.detachedCommands[2], Model.focusWhenShownCommand("org.omarchy.hey"))
    compare(Quickshell.detachedCommands[0],
      ["hey", "--account", "42", "tui", "--instance", "omarchy", "--topic", "5511", "--topic-title", "Lunch on Thursday?", "--remote"])
    compare(Quickshell.detachedCommands[1],
      ["omarchy-launch-or-focus-tui", "--app-id=org.omarchy.hey", "hey", "--account", "42", "tui", "--instance", "omarchy", "--topic", "5511"])
  }

  function test_email_click_can_open_its_topic_in_the_hey_app() {
    service.settings = { openAction: "app" }
    service.openNotification({ id: "7", accountId: "42", title: "Lunch on Thursday?", url: "https://app.hey.com/topics/5511", unread: false })

    compare(Quickshell.detachedCommands.length, 1)
    compare(Quickshell.detachedCommands[0],
      ["omarchy-launch-webapp", "https://app.hey.com/topics/5511"])
  }

  function test_screener_click_opens_the_named_tui_at_the_screener() {
    service.settings = { openAction: "tui" }
    service.openScreener()

    // And a third, that focuses the window once it shows.
    compare(Quickshell.detachedCommands.length, 3)
    compare(Quickshell.detachedCommands[2], Model.focusWhenShownCommand("org.omarchy.hey"))
    compare(Quickshell.detachedCommands[0],
      ["hey", "tui", "--instance", "omarchy", "--screener", "--remote"])
    compare(Quickshell.detachedCommands[1],
      ["omarchy-launch-or-focus-tui", "--app-id=org.omarchy.hey", "hey", "tui", "--instance", "omarchy", "--screener"])
  }

  function test_screener_click_opens_the_hey_app_when_configured() {
    service.settings = { openAction: "app" }
    service.openScreener()

    compare(Quickshell.detachedCommands.length, 1)
    compare(Quickshell.detachedCommands[0],
      ["omarchy-launch-webapp", "https://app.hey.com/clearances"])
  }

  function test_screener_click_opens_the_browser_when_configured() {
    service.settings = { openAction: "browser" }
    service.openScreener()

    compare(Quickshell.detachedCommands.length, 1)
    compare(Quickshell.detachedCommands[0],
      ["xdg-open", "https://app.hey.com/clearances"])
  }

  function test_tui_notification_click_opens_the_message_topic() {
    service.settings = { notify: true, openAction: "tui" }
    service.toastDebounceMs = 0
    settle()
    findWatchProcess().emitLine('{"change":"added","box":{"kind":"imbox","name":"Imbox"},"new":true,"posting":{"id":9001,"account_id":42,"name":"Lunch on Thursday?","app_url":"https://app.hey.com/topics/5511"}}')
    tick()

    var toast = findToastProcess()
    verify(toast !== null)
    compare(processCommand(toast)[6], Model.tuiOpenCommand(5511, 42, "Lunch on Thursday?"))
  }

  function test_browser_notification_click_opens_the_message_url() {
    service.settings = { notify: true, openAction: "browser" }
    service.toastDebounceMs = 0
    settle()
    findWatchProcess().emitLine('{"change":"added","box":{"kind":"imbox","name":"Imbox"},"new":true,"posting":{"id":9001,"name":"Lunch on Thursday?","app_url":"https://app.hey.com/topics/5511"}}')
    tick()

    var toast = findToastProcess()
    verify(toast !== null)
    compare(processCommand(toast)[6], "xdg-open 'https://app.hey.com/topics/5511'")
  }

  function test_flipping_notify_leaves_the_watch_alone() {
    settle()
    var before = findWatchProcess()

    service.settings = { notify: true }
    verify(before.running)
    compare(processCommand(before), ["setpriv", "--pdeathsig", "TERM", "hey", "--account", "all", "watch", "--events", "added,updated,deleted,new,resync"])
    compare(service.watchRestartScheduled, false)

    // Off drops a toast that was about to go out.
    service.toastDebounceMs = 1000
    before.emitLine(newLunchLine)
    compare(service._toastQueue.length, 1)
    service.settings = { notify: false }
    compare(service._toastQueue.length, 0)
    verify(before.running)
  }

  function test_a_burst_of_watch_events_is_one_debounced_read() {
    settle()
    var watch = findWatchProcess()

    watch.emitLine('{"change":"added","at":"2026-08-21T09:00:20.000Z","box":{"id":24088,"kind":"imbox","name":"Imbox"},"posting_id":9001}')
    watch.emitLine('{"change":"updated","posting_id":9001}')
    watch.emitLine('{"change":"deleted","posting_id":9002}')
    compare(service.refreshing, false)
    tick()
    compare(service.refreshing, true)
    verify(findProbeProcess().running)
    compare(service.refreshPending, false)
  }

  function test_events_during_a_read_cost_one_follow_up() {
    settle()
    var watch = findWatchProcess()
    watch.emitLine('{"change":"added","posting_id":9001}')
    tick()
    compare(service.refreshing, true)

    // The read in flight may predate these: one follow-up, not three.
    watch.emitLine('{"change":"updated","posting_id":9001}')
    watch.emitLine('{"change":"updated","posting_id":9003}')
    watch.emitLine('{"change":"deleted","posting_id":9002}')
    tick()
    compare(service.refreshPending, true)

    finishRefresh()
    compare(service.refreshing, false)
    tick()
    compare(service.refreshPending, false)
    compare(service.refreshing, true)
    verify(findProbeProcess().running)
  }

  function test_watch_blank_or_malformed_lines_are_not_events() {
    settle()
    var watch = findWatchProcess()
    watch.emitLine("")
    watch.emitLine("not json")
    tick()
    compare(service.refreshing, false)
  }

  function test_watch_event_budget_stops_a_flood_and_reconciles_once() {
    settle()
    var watch = findWatchProcess()
    service.watchDebounceMs = 10000
    service.watchEventLimit = 8
    service.watchEventWindowMs = 60000

    for (var i = 0; i <= service.watchEventLimit; i++) watch.emitLine("not json " + i)

    compare(service._watchRateLimited, true)
    compare(service.watching, false)
    compare(service.connected, false)
    compare(service.watchRestartScheduled, true)
    compare(service.watchRestartMs, service.watchAbuseRestartMs)
    compare(service.watchError, "HEY live updates paused after too many events")
    compare(service.refreshing, true)
    verify(findProbeProcess().running)

    finishRefresh()
    compare(service.refreshing, false)
    compare(service.watching, false)
    compare(service._watchRateLimited, true)
    compare(service.watchRestartScheduled, true)

    service.startWatch(true)
    compare(service.watching, true)
    compare(service._watchRateLimited, false)
    compare(service.watchRestartScheduled, false)
  }

  function test_signed_out_reconciliation_clears_the_watch_cooldown() {
    settle()
    var watch = findWatchProcess()
    service.watchEventLimit = 4
    service.watchEventWindowMs = 60000

    for (var i = 0; i <= service.watchEventLimit; i++) watch.emitLine("not json " + i)
    compare(service._watchRateLimited, true)
    compare(service.watchRestartScheduled, true)
    verify(findProbeProcess().running)

    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":false}}', "")
    compare(service.authenticated, false)
    compare(service._watchRateLimited, false)
    compare(service.watchRestartScheduled, false)

    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    compare(service.authenticated, true)
    compare(service.watching, true)
  }

  function test_watch_auth_exit_asks_to_sign_in_and_waits_for_the_probe() {
    settle()
    var watch = findWatchProcess()

    watch.emitLine('{"change":"ready"}')
    watch.complete(3, "", '{"ok":false,"error":"HEY\'s cable server turned this subscription down — run `hey auth login` again","code":"auth"}')
    compare(service.authenticated, false)
    compare(service.connected, false)
    compare(service.watching, false)
    compare(service.watchRestartScheduled, false)
    compare(service.lastError, "")

    // Signed in again: the next probe restarts it.
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    verify(watch.running)
  }

  function test_watch_other_exit_restarts_on_a_doubling_backoff() {
    settle()
    var watch = findWatchProcess()

    watch.complete(6, "", '{"ok":false,"error":"HEY\'s cable server hung up for good — nothing is watching for changes any more","code":"network"}')
    compare(service.watching, false)
    compare(service.watchRestartScheduled, true)
    compare(service.watchRestartMs, 2000)
    verify(service.watchError.indexOf("hung up") !== -1)
    // The panel keeps working off the timer; the watch's trouble is not an error.
    compare(service.lastError, "")

    service.startWatch()
    verify(watch.running)
    compare(service.watchError, "")
    watch.complete(6, "", '{"ok":false,"error":"could not connect","code":"network"}')
    compare(service.watchRestartMs, 4000)
  }

  function test_watch_missing_from_the_cli_reports_an_old_cli() {
    settle()
    var watch = findWatchProcess()

    watch.complete(1, "", 'Error: unknown command "watch" for "hey"')
    compare(service.lastError, "HEY CLI 1.11.0 or newer is required (omarchy-mise-install github:basecamp/hey-cli hey)")
    compare(service.watchRestartScheduled, false)
  }

  function test_watch_without_the_new_event_reports_an_old_cli() {
    settle()
    var watch = findWatchProcess()

    // A CLI with hey watch but no `new` event refuses the command up front,
    // rather than running a watch that never says which threads are new.
    watch.complete(2, "", '{"ok":false,"error":"unknown event \\"new\\" — pass any of added, updated, deleted","code":"usage"}')
    compare(service.lastError, "HEY CLI 1.11.0 or newer is required (omarchy-mise-install github:basecamp/hey-cli hey)")
    compare(service.watchError, "HEY CLI 1.11.0 or newer is required (omarchy-mise-install github:basecamp/hey-cli hey)")
    compare(service.watchRestartScheduled, false)
  }

  function test_inactive_service_neither_refreshes_nor_watches() {
    settle()
    var watch = findWatchProcess()

    service.active = false
    verify(!watch.running)
    service.refresh()
    compare(service.refreshing, false)
    verify(!findProbeProcess().running)
  }

  function test_box_auth_error_on_stderr_asks_to_sign_in() {
    var box = refreshToBox(true)
    box.complete(3, "", '{"ok":false,"error":"not logged in — run `hey auth login` first","code":"auth","hint":"Run: hey auth login"}')
    compare(service.authenticated, false)
    compare(service.refreshing, false)
    compare(service.lastError, "")
  }

  function test_accounts_auth_error_on_stderr_asks_to_sign_in() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("account").complete(3, "", '{"ok":false,"error":"not logged in","code":"auth"}')
    compare(service.authenticated, false)
    compare(service.refreshing, false)
  }

  function test_box_reports_an_old_cli() {
    var box = refreshToBox(true)
    box.complete(1, "", '{"ok":false,"error":"unknown flag: --account","code":"usage"}')
    compare(service.lastError, "HEY CLI 1.11.0 or newer is required (omarchy-mise-install github:basecamp/hey-cli hey)")
    compare(service.refreshing, false)
  }

  function test_box_surfaces_the_cli_error_message() {
    var box = refreshToBox(true)
    box.complete(6, "", '{"ok":false,"error":"network error: dial tcp: connection refused","code":"network"}')
    compare(service.lastError, "network error: dial tcp: connection refused")
  }

  function test_screener_count_comes_from_the_cli() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    var screener = findHeyProcess("screener")
    verify(screener !== null)
    compare(processCommand(screener), ["hey", "screener", "list", "--count", "--json"])
    screener.complete(0, '{"ok":true,"data":{"pending_count":3}}', "")
    compare(service.screenerCount, 3)
  }

  function test_refresh_during_a_fetch_is_coalesced_not_dropped() {
    var box = refreshToBox(true)
    service.refresh()
    service.refresh()
    compare(service.refreshPending, true)

    box.complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    // The Screener count is still in flight: the pending refresh waits.
    compare(service.refreshPending, true)
    compare(service.refreshing, false)
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    // And so it does while Reply Later and Set Aside are read.
    compare(service.refreshPending, true)
    finishKeptBoxes()
    // Everything settled: the pending refresh starts a new probe, once, on
    // the next turn of the event loop.
    compare(service.refreshPending, false)
    tick()
    compare(service.refreshing, true)
    verify(findProbeProcess().running)
  }

  function test_screener_count_may_be_a_bare_number() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("screener").complete(0, "3\n", "")
    compare(service.screenerCount, 3)
    compare(service.lastError, "")
  }

  // Review fixes (2026-12-20) -------------------------------------------------------

  function replyItem(id, topic) { return { id: id, topicId: topic, accountId: "", title: "Hi" } }

  function test_a_second_send_does_not_cut_the_first_ones_wait_short() {
    settle()
    var returned = null
    service.actions.sendCancelled.connect(function(send) { returned = send })
    service.actions.run({ kind: "reply" }, replyItem("7", "70"), "unread", { text: "First" })
    service.actions.run({ kind: "reply" }, replyItem("8", "80"), "unread", { text: "Second" })
    compare(service.actions.pendingSends.length, 2)
    verify(findHeyCommand(["reply"]) === null)
    compare(service.actionStatus, "Sending reply in 10 s (2 waiting)")

    // The first one's wait ends; the second keeps its own.
    var waiting = service.actions.pendingSends.slice()
    var first = {}
    for (var key in waiting[0]) first[key] = waiting[0][key]
    first.dueAtMs = Date.now() - 1
    waiting[0] = first
    service.actions.pendingSends = waiting
    service.actions.tickSends()
    compare(processCommand(findHeyCommand(["reply"])), ["hey", "reply", "70", "--message=First", "--json"])
    compare(service.actions.pendingSends.length, 1)

    // UNDO takes back the newest, which never went.
    verify(service.actions.undoLast())
    compare(returned.text, "Second")
    compare(service.actions.pendingSend, null)
    compare(service.actions.takeReturnedSend("1").text, "Second")
  }

  function test_failed_sends_all_wait_to_go_back_in_the_box_in_order() {
    settle()
    service.actions.run({ kind: "reply" }, replyItem("7", "70"), "unread", { text: "First" })
    service.actions.run({ kind: "forward" }, replyItem("8", "80"), "unread", { to: "sam@example.com", text: "Second" })
    service.actions.flushSend()
    findHeyCommand(["reply"]).complete(1, "", '{"ok":false,"error":"Network down","code":"network"}')
    findHeyCommand(["forward"]).complete(1, "", '{"ok":false,"error":"Network down","code":"network"}')
    compare(service.actions.returnedSends.length, 2)
    compare(service.actions.takeReturnedSend("1").text, "First")
    var second = service.actions.takeReturnedSend("1")
    compare(second.kind, "forward")
    compare(second.to, "sam@example.com")
    compare(service.actions.takeReturnedSend("1"), null)
  }

  function test_a_box_that_keeps_failing_is_retried_once_not_forever() {
    settle()
    service.glanceRetryMs = 0
    service._glanceAtMs = 0
    service.readGlance(0)
    findHeyCommand(["box", "view", "feedbox"]).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyCommand(["box", "view", "trailbox"]).complete(5, "", '{"ok":false,"error":"Rate limited"}')
    tick()
    // Only the box that failed is asked again.
    verify(findHeyCommand(["box", "view", "feedbox"]) === null)
    findHeyCommand(["box", "view", "trailbox"]).complete(5, "", '{"ok":false,"error":"Rate limited"}')
    tick()
    verify(findHeyCommand(["box", "view", "trailbox"]) === null)
    // The panel asking again still may, and a good read lets it be retried next time.
    service.readGlance(0)
    findHeyCommand(["box", "view", "feedbox"]).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyCommand(["box", "view", "trailbox"]).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    compare(service._glanceRetried.trailbox, undefined)
  }

  function test_signing_out_forgets_everything_read_for_that_person() {
    settle()
    service.notifications = [{ id: "0", unread: true }]
    service.laterNotifications = [{ id: "1" }]
    service.asideNotifications = [{ id: "2" }]
    service.bubbleNotifications = [{ id: "3" }]
    service.feedNotifications = [{ id: "4" }]
    service.trailNotifications = [{ id: "5" }]
    service.screenerItems = [{ id: "6" }]
    service.searchItems = [{ id: "7" }]
    service._myAddresses = ["alex@example.com"]
    service.actions.threads = { "70": { ok: true, messages: [] } }
    service.actions.contacts = { "": [{ email: "sam@example.com" }] }
    service.actions.lookups = { "": { collections: [{ id: 1 }], workflows: [], loaded: true } }
    // A contacts read still out when the sign-out comes.
    service.actions.loadContacts("9")
    var late = findHeyCommand(["contact", "list"])
    verify(late !== null)

    var watch = findWatchProcess()
    watch.complete(3, "", '{"ok":false,"error":"not logged in","code":"auth"}')
    compare(service.authenticated, false)
    compare(service.notifications.length, 0)
    compare(service.laterNotifications.length, 0)
    compare(service.asideNotifications.length, 0)
    compare(service.bubbleNotifications.length, 0)
    compare(service.feedNotifications, null)
    compare(service.trailNotifications, null)
    compare(service.screenerItems, null)
    compare(service.searchItems, null)
    compare(service._myAddresses, null)
    compare(Object.keys(service.actions.threads).length, 0)
    compare(Object.keys(service.actions.lookups).length, 0)
    compare(Object.keys(service.actions.contacts).length, 0)

    late.complete(0, '{"ok":true,"data":[{"name":"Sam","email_address":"sam@example.com"}]}', "")
    compare(Object.keys(service.actions.contacts).length, 0)
  }

  function test_contacts_are_asked_again_after_a_failed_read() {
    settle()
    service.actions.loadContacts("")
    findHeyCommand(["contact", "list"]).complete(1, "", '{"ok":false,"error":"Network down"}')
    compare(service.actions.contacts[""], undefined)
    service.actions.loadContacts("")
    verify(findHeyCommand(["contact", "list"]) !== null)
  }

  // Second review (Codex, 2026-12-20): a sign-out in the middle of things ----------

  function test_a_sign_out_stops_queued_actions_and_keeps_held_sends_as_drafts() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "", unread: true },
      { id: "8", topicId: "80", accountId: "", unread: true }]
    service.actions.run({ kind: "move", to: "feedbox" }, service.notifications[0], "unread")
    service.actions.run({ kind: "trash" }, service.notifications[1], "unread")
    service.actions.run({ kind: "reply" }, replyItem("9", "90"), "unread", { text: "Held" })
    var move = findHeyCommand(["move"])
    verify(move !== null)
    service.signedOut()
    move.complete(0, '{"ok":true,"data":{}}', "")
    // The move's answer is dropped: no undo, no "always send there?"; the trash never starts.
    compare(service.actions.canUndo, false)
    compare(service.deliveryOffer, null)
    verify(findHeyCommand(["trash"]) === null)
    // The held reply is not sent; its text waits as a draft.
    compare(service.actions.pendingSends.length, 0)
    service.actions.tickSends()
    verify(findHeyCommand(["reply"]) === null)
    compare(service.actions.takeReturnedSend("1").text, "Held")
    // The queue is free for whoever signs in next.
    compare(service.actions.busy, false)
  }

  function test_reads_that_end_after_a_sign_out_do_not_refill_the_panel() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"1","name":"Personal"},{"id":"all","name":"All"}]}', "")
    var imbox = findHeyProcess("box")
    var screener = findHeyProcess("screener")
    service.signedOut()
    imbox.complete(0, '{"ok":true,"data":{"postings":[{"id":1,"topic_id":10,"name":"Old","created_at":"2026-12-01T10:00:00Z","seen":false}]}}', "")
    screener.complete(0, '{"ok":true,"data":{"pending_count":3}}', "")
    var later = findKeptBoxProcess("laterbox")
    if (later && later.running) later.complete(0, '{"ok":true,"data":{"postings":[{"id":2,"topic_id":20,"name":"Kept","created_at":"2026-12-01T10:00:00Z","seen":true}]}}', "")
    compare(service.notifications.length, 0)
    compare(service.laterNotifications.length, 0)
    compare(service.screenerCount, 0)
    compare(service.accounts.length, 0)
    compare(service.authenticated, false)
  }

  function test_my_addresses_read_before_a_sign_out_are_not_kept() {
    settle()
    service.search("from:me")
    var accounts = findHeyCommand(["account", "list"])
    verify(accounts !== null)
    service.signedOut()
    accounts.complete(0, '{"ok":true,"data":[{"id":"1","name":"Ann","email_address":"ann@example.com"}]}', "")
    verify(findHeyCommand(["contact", "list"]) === null)
    compare(service._myAddresses, null)
    compare(service._myAddressesAt, 0)
  }

  function test_yes_to_always_send_there_retires_the_moves_undo_at_once() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "", unread: true, creator: "News",
      creatorId: "42", creatorAddress: "news@example.com", creatorKind: "Person" }]
    service.actions.run({ kind: "move", to: "feedbox" }, service.notifications[0], "unread")
    findHeyCommand(["move"]).complete(0, '{"ok":true,"data":{}}', "")
    verify(service.actions.canUndo)
    compare(service.deliveryOffer.to, "feed")
    service.answerDelivery(true)
    // Z before HEY has answered the delivery: nothing to undo, the thread stays.
    compare(service.actions.canUndo, false)
    service.actions.undoLast()
    verify(findHeyCommand(["move"]) === null)
    findHeyCommand(["contact", "deliver"]).complete(0, '{"ok":true,"data":null}', "")
    compare(service.actions.canUndo, false)
  }

  function test_a_failed_seen_from_the_menu_puts_a_feed_row_back_to_unseen() {
    settle()
    service.feedNotifications = [{ id: "5", topicId: "50", accountId: "", unread: true }]
    service.actions.run({ kind: "seen" }, service.feedNotifications[0], "feed")
    compare(service.feedNotifications[0].unread, false)
    findHeyCommand(["seen", "5"]).complete(1, "", '{"ok":false,"error":"Rate limited"}')
    compare(service.feedNotifications[0].unread, true)
    // The Feed is read again, so a row a failed move took out comes back too.
    verify(findHeyCommand(["box", "view", "feedbox"]) !== null)
  }

  function test_collection_search_reads_the_collection_with_one_json_flag() {
    settle()
    service.search("collection:trip ferry")
    // Every account's collections, not the CLI's default account's (settle has accounts).
    var list = findHeyCommand(["collection", "list"])
    compare(processCommand(list), ["hey", "collection", "list", "--all", "--json", "--account=all"])
    list.complete(0, '{"ok":true,"data":[{"id":2,"name":"Trip planning"}]}', "")
    // The newest collectionReadLimit threads, with a capture limit large enough for them.
    var view = findHeyCommand(["collection", "view"])
    compare(processCommand(view), ["hey", "collection", "view", "2", "--limit", String(Search.collectionReadLimit), "--json", "--account=all"])
    compare(view.command[9], String(Search.collectionByteLimit))
    view.complete(0, '{"ok":true,"data":{"total_count":2,"postings":['
      + '{"id":1,"topic_id":10,"account_id":5,"name":"Ferry times","seen":false,"created_at":"2026-12-01T10:00:00Z"},'
      + '{"id":2,"topic_id":20,"account_id":5,"name":"Hotel","created_at":"2026-12-02T10:00:00Z"}]}}', "")
    compare(service.searchItems.length, 1)
    compare(service.searchItems[0].accountId, "5")
    compare(service.searchItems[0].unread, false)
    compare(service.searching, false)
  }

  function test_lookups_count_as_complete_only_once_all_three_are_read_and_a_failure_tries_again() {
    settle()
    service.actions.loadLookups("1")
    compare(service.actions.lookupsComplete(["1"]), false)
    findHeyCommand(["collection", "list"]).complete(0, '{"ok":true,"data":[{"id":1,"name":"Trips"}]}', "")
    findHeyCommand(["label", "list"]).complete(1, "", '{"ok":false,"error":"Rate limited"}')
    findHeyCommand(["workflow", "list"]).complete(0, '{"ok":true,"data":[]}', "")
    compare(service.actions.lookupsComplete(["1"]), false)
    // The failed read is tried again the next time.
    service.actions.loadLookups("1")
    verify(findHeyCommand(["label", "list"]) !== null)
    findHeyCommand(["collection", "list"]).complete(0, '{"ok":true,"data":[{"id":1,"name":"Trips"}]}', "")
    findHeyCommand(["label", "list"]).complete(0, '{"ok":true,"data":[{"id":2,"name":"Receipts"}]}', "")
    findHeyCommand(["workflow", "list"]).complete(0, '{"ok":true,"data":[]}', "")
    compare(service.actions.lookupsComplete(["1"]), true)
    compare(service.actions.lookupsComplete(["1", "2"]), false)
  }

  // --- Second review of the release (2026-12-21) ---------------------------------------

  function test_a_due_reply_still_queued_at_sign_out_comes_back_as_a_draft() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "", unread: true }]
    service.actions.run({ kind: "move", to: "asidebox" }, service.notifications[0], "unread")
    verify(findHeyCommand(["move"]) !== null)
    service.actions.run({ kind: "reply" }, replyItem("9", "90"), "unread", { text: "Due" })
    // Its wait is over, but it queues behind the move.
    service.actions.flushSend()
    compare(service.actions.pendingSends.length, 0)
    service.signedOut()
    verify(findHeyCommand(["reply"]) === null)
    compare(service.actions.takeReturnedSend("1").text, "Due")
  }

  // Signs in as the person with these account ids. auth status names only the CLI's
  // account filter, "all" for everyone, so it can't tell people apart.
  function signInAs(ids) {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true,"mail_account":"all"}}', "")
    var list = ids.map(function(id) { return { id: id, name: "Account " + id } }).concat([{ id: "all", name: "All" }])
    findHeyProcess("account").complete(0, JSON.stringify({ ok: true, data: list }), "")
    findHeyProcess("box").complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    finishKeptBoxes()
    compare(service.busy, false)
  }

  function test_a_draft_goes_back_only_to_the_accounts_that_wrote_it() {
    signInAs(["11"])
    compare(service.identity, "11")
    service.actions.run({ kind: "reply" }, replyItem("9", "90"), "unread", { text: "Ann's words" })
    service.signedOut()
    compare(service.identity, "")
    compare(service.actions.takeReturnedSend(""), null)
    signInAs(["22"])
    compare(service.identity, "22")
    compare(service.actions.takeReturnedSend(service.identity), null)
    compare(service.actions.takeReturnedSend("all"), null)
    // An account added since still counts as the same person.
    compare(service.actions.takeReturnedSend("11,33").text, "Ann's words")
  }

  function test_someone_else_signing_in_between_reads_starts_over_without_the_last_ones_mail() {
    signInAs(["11"])
    service.notifications = [{ id: "7", topicId: "70", accountId: "11", unread: true }]
    service.actions.run({ kind: "reply" }, replyItem("9", "90"), "unread", { text: "Ann's words" })
    compare(service.actions.pendingSends.length, 1)
    // No sign-out in between: the next read lists other accounts.
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true,"mail_account":"all"}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"22","name":"Bob"},{"id":"all","name":"All"}]}', "")
    compare(service.notifications.length, 0)
    compare(service.actions.pendingSends.length, 0)
    compare(service.identity, "")
    // The held reply is the first person's draft, and a fresh read starts for the new one.
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    tick()
    verify(findProbeProcess().running)
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true,"mail_account":"all"}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"22","name":"Bob"},{"id":"all","name":"All"}]}', "")
    compare(service.identity, "22")
    compare(service.authenticated, true)
    compare(service.actions.takeReturnedSend(service.identity), null)
    compare(service.actions.takeReturnedSend("11").text, "Ann's words")
  }

  function test_seen_marks_after_signing_back_in_wait_for_a_stale_one_then_go() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "1", unread: true }]
    service.markRead(service.notifications[0])
    var stale = findHeyCommand(["seen", "7"])
    verify(stale !== null)
    service.signedOut()
    settle()
    service.notifications = [{ id: "8", topicId: "80", accountId: "1", unread: true }]
    service.markRead(service.notifications[0])
    verify(findHeyCommand(["seen", "8"]) === null, "waits for the one still running")
    stale.complete(0, '{"ok":true,"data":null}', "")
    tick()
    verify(findHeyCommand(["seen", "8"]) !== null)
  }

  function test_workflow_changes_and_a_new_collection_read_the_feed_again() {
    settle()
    var item = { id: "5", topicId: "50", accountId: "", unread: false, workflows: [] }
    service.feedNotifications = [item]
    service.actions.run({ kind: "workflow", workflowId: "601", workflowName: "Action", stageId: "1", stageName: "Do" }, item, "feed")
    findHeyCommand(["workflow", "add"]).complete(0, '{"ok":true,"data":null}', "")
    var read = findHeyCommand(["box", "view", "feedbox"])
    verify(read !== null, "a workflow add reads The Feed again")
    read.complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyCommand(["box", "view", "trailbox"]).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    service.actions.undoLast()
    findHeyCommand(["workflow", "remove"]).complete(0, '{"ok":true,"data":null}', "")
    read = findHeyCommand(["box", "view", "feedbox"])
    verify(read !== null, "and its undo")
    read.complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyCommand(["box", "view", "trailbox"]).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    service.actions.run({ kind: "newCollection" }, item, "feed", { text: "Trips" })
    findHeyCommand(["collection", "create"]).complete(0, '{"ok":true,"data":{"id":501,"name":"Trips"}}', "")
    findHeyCommand(["collection", "add"]).complete(0, '{"ok":true,"data":{}}', "")
    verify(findHeyCommand(["box", "view", "feedbox"]) !== null, "a new collection too")
  }

  function test_an_older_feed_read_cannot_overwrite_a_newer_one() {
    settle()
    service.readGlance(0)
    var older = findHeyCommand(["box", "view", "feedbox"])
    service.readGlance(0)
    var newer = null
    for (var i = 0; i < ProcessRegistry.processes.length; i++) {
      var command = processCommand(ProcessRegistry.processes[i])
      if (ProcessRegistry.processes[i] !== older && ProcessRegistry.processes[i].running
          && command[1] === "box" && command[3] === "feedbox") newer = ProcessRegistry.processes[i]
    }
    verify(older !== null && newer !== null && older !== newer)
    newer.complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    compare(service.feedNotifications.length, 0)
    older.complete(0, JSON.stringify({ ok: true, data: { postings: [{ id: 5, topic_id: 50, app_url: "https://app.hey.com/topics/50",
      seen: true, summary: "Old", created_at: "2026-12-01T10:00:00Z", updated_at: "2026-12-01T10:00:00Z" }] } }), "")
    compare(service.feedNotifications.length, 0, "the older answer is dropped")
  }

  function test_a_search_typed_before_the_account_list_waits_for_it() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    service.search("lunch")
    compare(service.searching, true)
    verify(findHeyCommand(["search"]) === null, "no search on the CLI's default account")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"1","name":"Personal"},{"id":"2","name":"Work"}]}', "")
    compare(processCommand(findHeyCommand(["search"])), ["hey", "search", "lunch", "--json", "--account=all"])
  }

  function test_workflow_stages_are_read_a_few_at_a_time() {
    settle()
    service.actions.loadLookups("")
    var list = Array.from({ length: 10 }, function(_, i) { return { id: 600 + i, name: "Flow " + i } })
    findHeyCommand(["workflow", "list"]).complete(0, JSON.stringify({ ok: true, data: list }), "")
    function running() {
      var n = 0
      for (var i = 0; i < ProcessRegistry.processes.length; i++) {
        var command = processCommand(ProcessRegistry.processes[i])
        if (ProcessRegistry.processes[i].running && command[1] === "workflow" && command[2] === "view") n++
      }
      return n
    }
    compare(running(), service.actions.workflowReadsAtOnce)
    for (var done = 0; done < 10; done++) {
      var view = findHeyCommand(["workflow", "view"])
      var id = processCommand(view)[3]
      view.complete(0, JSON.stringify({ ok: true, data: { id: Number(id), name: "Flow", stages: [] } }), "")
      verify(running() <= service.actions.workflowReadsAtOnce)
    }
    compare(service.actions.lookupsFor("").workflows.length, 10)
  }

  // --- Fourth review (2026-12-21) ---------------------------------------------------------

  function test_an_empty_account_list_after_a_known_one_is_someone_else() {
    signInAs(["11"])
    service.feedNotifications = [{ id: "5", topicId: "50", accountId: "11", unread: false }]
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"all","name":"All"}]}', "")
    compare(service.feedNotifications, null, "the first person's Feed is gone")
    compare(service.identity, "")
    // Read again once; a list that stays empty is then taken as it is, no endless restarts.
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    tick()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"all","name":"All"}]}', "")
    compare(service.accountsKnown, true)
    findHeyProcess("box").complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    finishKeptBoxes()
    tick()
    compare(service.busy, false)
    // Then someone with accounts is not taken for the first person either.
    signInAs(["22"])
    compare(service.identity, "22")
  }

  function test_a_reply_sent_before_the_account_list_comes_back_to_this_sign_in_only() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    compare(service.identity, "")
    // Two replies taken back before anyone can be told apart: this sign-in's.
    service.actions.run({ kind: "reply" }, replyItem("9", "90"), "unread", { text: "Early" })
    service.actions.cancelSend()
    service.actions.run({ kind: "reply" }, replyItem("8", "80"), "unread", { text: "Left" })
    service.actions.cancelSend()
    compare(service.actions.returnedSends[1].owner, "session:" + service._session)
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"11","name":"Ann"}]}', "")
    compare(service.identity, "11")
    compare(service.actions.takeReturnedSend(service.identity).text, "Early")
    findHeyProcess("box").complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    finishKeptBoxes()
    compare(service.busy, false)
    // The other one stays where it is after a sign-out, even for the same accounts.
    service.signedOut()
    signInAs(["11"])
    compare(service.identity, "11")
    compare(service.actions.returnedSends.length, 1)
    compare(service.actions.takeReturnedSend(service.identity), null)
  }

  function test_a_draft_from_before_the_panel_opened_waits_for_a_fresh_check() {
    signInAs(["11"])
    service.actions.run({ kind: "reply" }, replyItem("9", "90"), "unread", { text: "Waited" })
    service.actions.cancelSend()
    var openedAt = Date.now() + 1
    wait(5)
    verify(service.actions.hasReturnedSendBefore(service.identity, openedAt))
    compare(service.actions.takeReturnedSend(service.identity, openedAt), null)
    verify(service.identityCheckedMs < openedAt)
    signInAs(["11"])
    verify(service.identityCheckedMs >= openedAt)
    compare(service.actions.takeReturnedSend(service.identity, 0).text, "Waited")
  }

  function test_a_search_waiting_on_an_account_list_that_fails_stops() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    service.search("lunch")
    compare(service.searching, true)
    findHeyProcess("account").complete(1, "", '{"ok":false,"error":"HEY is busy","code":"api"}')
    compare(service.searching, false)
    verify(service.searchNote !== "")
    verify(findHeyCommand(["search"]) === null)
    // The next one asks for the list again.
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    tick()
    compare(service.busy, false)
    service.search("lunch")
    verify(findProbeProcess().running)
  }

  function test_a_search_after_a_failed_account_read_asks_again_while_the_screener_runs() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    service.search("lunch")
    findHeyProcess("account").complete(1, "", '{"ok":false,"error":"HEY is busy","code":"api"}')
    compare(service.searching, false)
    // The Screener count from that refresh is still out.
    verify(service.busy)
    service.search("lunch")
    compare(service.searching, true)
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    tick()
    verify(findProbeProcess().running, "the account list is asked for again")
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"1","name":"Personal"}]}', "")
    verify(findHeyCommand(["search"]) !== null)
  }

  function test_a_failed_cli_check_stops_a_waiting_search() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    service.search("lunch")
    findHeyProcess("account").complete(1, "", '{"ok":false,"error":"HEY is busy","code":"api"}')
    findHeyProcess("screener").complete(0, '{"ok":true,"data":{"pending_count":0}}', "")
    tick()
    service.search("lunch")
    verify(findProbeProcess().running)
    findProbeProcess().complete(0, "not json", "")
    compare(service.searching, false)
    verify(service.searchNote !== "")
  }

  function test_a_malformed_account_list_is_a_failed_read_not_someone_else() {
    signInAs(["11"])
    service.feedNotifications = [{ id: "5", topicId: "50", accountId: "11", unread: false }]
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    findHeyProcess("account").complete(0, '{"ok":true,"data":{"accounts":[]}}', "")
    compare(service.identity, "11")
    compare(service.authenticated, true)
    compare(service.feedNotifications.length, 1)
    verify(service.lastError !== "")
  }

  function test_workflow_stage_reads_share_one_limit_across_accounts() {
    settle()
    function running() {
      var n = 0
      for (var i = 0; i < ProcessRegistry.processes.length; i++) {
        var command = processCommand(ProcessRegistry.processes[i])
        if (ProcessRegistry.processes[i].running && command[1] === "workflow" && command[2] === "view") n++
      }
      return n
    }
    var five = function(base) { return JSON.stringify({ ok: true, data: Array.from({ length: 5 }, function(_, i) { return { id: base + i, name: "Flow " + i } }) }) }
    service.actions.loadLookups("1")
    findHeyCommand(["workflow", "list"]).complete(0, five(600), "")
    service.actions.loadLookups("2")
    findHeyCommand(["workflow", "list"]).complete(0, five(700), "")
    compare(running(), service.actions.workflowReadsAtOnce)
    for (var done = 0; done < 10; done++) {
      var view = findHeyCommand(["workflow", "view"])
      view.complete(0, JSON.stringify({ ok: true, data: { id: Number(processCommand(view)[3]), name: "Flow", stages: [] } }), "")
      verify(running() <= service.actions.workflowReadsAtOnce)
    }
    compare(service.actions.lookupsFor("1").workflows.length, 5)
    compare(service.actions.lookupsFor("2").workflows.length, 5)
    // A sign-out empties the queue.
    service.actions.loadLookups("1", true)
    findHeyCommand(["workflow", "list"]).complete(0, five(800), "")
    service.signedOut()
    compare(service.actions._stageQueue.length, 0)
    compare(service.actions._stageReads, 0)
  }

  function test_a_waiting_feed_retry_cannot_drop_a_newer_read() {
    settle()
    service.glanceRetryMs = 20
    service.readGlance(0)
    findHeyCommand(["box", "view", "feedbox"]).complete(1, "", '{"ok":false,"error":"busy","code":"api"}')
    findHeyCommand(["box", "view", "trailbox"]).complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    service.readGlance(0)
    var fresh = findHeyCommand(["box", "view", "feedbox"])
    verify(fresh !== null)
    wait(60)
    // No retry started over it.
    compare(findHeyCommand(["box", "view", "feedbox"]), fresh)
    fresh.complete(0, '{"ok":true,"data":{"postings":[]}}', "")
    verify(service.feedNotifications !== null)
  }

  function test_drafts_come_back_oldest_first_when_some_were_queued_and_some_held() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "", unread: true }]
    service.actions.run({ kind: "move", to: "asidebox" }, service.notifications[0], "unread")
    service.actions.run({ kind: "reply" }, replyItem("9", "90"), "unread", { text: "Older" })
    service.actions.flushSend()
    service.actions.run({ kind: "reply" }, replyItem("10", "100"), "unread", { text: "Newer" })
    service.signedOut()
    compare(service.actions.takeReturnedSend("1").text, "Older")
    compare(service.actions.takeReturnedSend("1").text, "Newer")
  }

  function test_seen_marks_queued_before_a_sign_out_are_not_sent_after_it() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "1", unread: true },
      { id: "8", topicId: "80", accountId: "1", unread: true }]
    service.markRead(service.notifications[0])
    service.markRead(service.notifications[1])
    var first = findHeyCommand(["seen", "7"])
    verify(first !== null)
    service.signedOut()
    first.complete(0, '{"ok":true,"data":null}', "")
    verify(findHeyCommand(["seen", "8"]) === null)
  }

  function test_a_probe_started_before_a_sign_out_cannot_sign_back_in() {
    settle()
    beginRefresh()
    var probe = findProbeProcess()
    verify(probe.running)
    service.signedOut()
    probe.complete(0, '{"ok":true,"data":{"authenticated":true,"mail_account":"ann@example.com"}}', "")
    compare(service.authenticated, false)
    compare(service.identity, "")
    compare(service.refreshing, false)
  }

  function test_a_sign_out_clears_a_held_status_line() {
    settle()
    service.holdActionStatus("Sending reply in 1 s")
    service.signedOut()
    compare(service.actionStatus, "")
  }

  function test_the_account_list_is_known_only_once_it_has_come_in() {
    beginRefresh()
    findProbeProcess().complete(0, '{"ok":true,"data":{"authenticated":true}}', "")
    compare(service.accountsKnown, false)
    findHeyProcess("account").complete(0, '{"ok":true,"data":[{"id":"1","name":"Personal"}]}', "")
    compare(service.accountsKnown, true)
    service.signedOut()
    compare(service.accountsKnown, false)
  }

  function test_searches_cover_every_account() {
    settle()
    service.search("lunch")
    compare(processCommand(findHeyCommand(["search"])), ["hey", "search", "lunch", "--json", "--account=all"])
  }

  function test_a_cut_or_broken_list_does_not_count_as_complete() {
    settle()
    service.actions.loadLookups("1")
    compare(processCommand(findHeyCommand(["label", "list"])), ["hey", "label", "list", "--all", "--json", "--account=1"])
    findHeyCommand(["collection", "list"]).complete(0, '{"ok":true,"data":[]}', "")
    findHeyCommand(["label", "list"]).complete(0, '{"ok":true,"data":[{"id":1,"na', "")
    findHeyCommand(["workflow", "list"]).complete(0, '{"ok":true,"data":[]}', "")
    compare(service.actions.lookupsComplete(["1"]), false)
  }

  function test_a_label_change_reads_the_feed_and_paper_trail_again() {
    settle()
    service.feedNotifications = [{ id: "5", topicId: "50", accountId: "", unread: false, labels: [] }]
    service.actions.run({ kind: "labelAdd", labelId: "21", labelName: "Receipts" }, service.feedNotifications[0], "feed")
    findHeyCommand(["label", "add"]).complete(0, '{"ok":true,"data":null}', "")
    verify(findHeyCommand(["box", "view", "feedbox"]) !== null)
  }

  function test_yes_to_always_send_there_keeps_a_later_actions_undo() {
    settle()
    service.notifications = [{ id: "7", topicId: "70", accountId: "", unread: true, creator: "News",
      creatorId: "42", creatorAddress: "news@example.com", creatorKind: "Person" },
      { id: "8", topicId: "80", accountId: "", unread: true }]
    var second = service.notifications[1]
    service.actions.run({ kind: "move", to: "feedbox" }, service.notifications[0], "unread")
    findHeyCommand(["move"]).complete(0, '{"ok":true,"data":{}}', "")
    compare(service.deliveryOffer.to, "feed")
    service.actions.run({ kind: "trash" }, second, "unread")
    findHeyCommand(["trash"]).complete(0, '{"ok":true,"data":{}}', "")
    compare(service.actions.undo.item.id, "8")
    service.answerDelivery(true)
    findHeyCommand(["contact", "deliver"]).complete(0, '{"ok":true,"data":null}', "")
    // The trash can still be undone.
    compare(service.actions.undo.item.id, "8")
  }
}
