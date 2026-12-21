import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model
import "RowMenu.js" as RowMenu
import "ThreadView.js" as ThreadView

// Runs what the row menu and the row keys ask for (RowMenu.js says what each runs),
// one HEY command at a time. Keeps the last change's undo for undoWindowMs, holds a reply
// or forward for sendDelayMs so it can be taken back, and loads each account's collections
// and workflows for the menu and its contacts for a forward. Lives in Service.qml as
// `service.actions`, so it outlasts a closed panel.
Item {
  id: root

  property var service: null
  property int undoWindowMs: 10000
  property int sendDelayMs: 10000
  // How many workflows' stages are read at the same time (loadLookups).
  readonly property int workflowReadsAtOnce: 4

  // { accountId: { collections, labels, workflows, loaded } }
  property var lookups: ({})
  property var contacts: ({})
  // The last threads read in the panel, { topicId: { messages, ok, error } }: a second look
  // shows at once while HEY is asked again.
  property var threads: ({})
  property var _threadOrder: []
  // { label, plan, item, accountId } for the last change that can be undone.
  property var undo: null
  readonly property bool canUndo: undo !== null || pendingSend !== null
  // Replies and forwards still waiting, oldest first, each on its own clock:
  // { kind: "reply" | "forward", item, text, to, dueAtMs }. A second one never cuts the
  // first one's wait short. pendingSend is the newest, the one Z or UNDO takes back.
  property var pendingSends: []
  readonly property var pendingSend: pendingSends.length > 0 ? pendingSends[pendingSends.length - 1] : null
  property int sendCountdown: 0
  readonly property bool busy: _running || _queue.length > 0
  // Replies and forwards taken back or refused by HEY, oldest first, for the panel to put
  // back in the box one at a time (takeReturnedSend) when no box is in use.
  property var returnedSends: []
  // After a send's result is shown, the countdown of the ones still waiting keeps quiet
  // this long, so the result can be read.
  property double _countdownQuietUntilMs: 0
  // Goes up when the signed-in person's data is forgotten: an answer asked for before
  // that is dropped (stillCurrent), so it cannot fill the caches back in.
  property int _dataGeneration: 0

  // A reply or forward taken back or refused: it is in returnedSends for the panel.
  signal sendCancelled(var send)

  property var _queue: []
  property bool _running: false

  // --- Running commands -----------------------------------------------------------

  Component {
    id: callComponent
    Process {
      running: false
      stdout: StdioCollector { waitForEnd: true }
      stderr: StdioCollector { waitForEnd: true }
    }
  }

  function flagsFor(accountId) {
    var flags = ["--json"]
    var account = String(accountId || "")
    if (service && service.accountCount > 0 && account !== "") flags.push("--account=" + account)
    return flags
  }

  // One command, its output to the callback; the process goes away after. An answer that
  // comes after a sign-out (forgetAccountData) is dropped: nothing read or done for the
  // person signed in before reaches the panel again.
  // stdoutLimit: a larger capture limit for the one read that needs it (a collection).
  function call(command, accountId, callback, stdoutLimit) {
    var generation = _dataGeneration
    var proc = callComponent.createObject(root)
    // Assigned, not passed to createObject: an array given there loses its array type.
    proc.command = Model.boundedCaptureCommand(RowMenu.withFlags(command, flagsFor(accountId)),
      stdoutLimit || Model.cliResponseByteLimit, Model.cliErrorByteLimit)
    proc.exited.connect(function(exitCode) {
      var stdout = String(proc.stdout && proc.stdout.text || "")
      var stderr = String(proc.stderr && proc.stderr.text || "")
      Qt.callLater(function() { proc.destroy() })
      if (generation === root._dataGeneration) callback(exitCode, stdout, stderr)
    })
    proc.running = true
  }

  // Jobs run one after another; each calls next() when it is done.
  function enqueue(job) {
    var queue = _queue.slice()
    queue.push(job)
    _queue = queue
    runNext()
  }

  // A sign-out empties the queue and frees it; a job still running then never finishes
  // (its answer is dropped), and its next() would do nothing anyway.
  function runNext() {
    if (_running || _queue.length === 0) return
    var queue = _queue.slice()
    var job = queue.shift()
    _queue = queue
    _running = true
    var generation = _dataGeneration
    job(function() {
      if (generation !== root._dataGeneration) return
      _running = false
      runNext()
    })
  }

  function runSequence(commands, accountId, done, index, lastStdout) {
    var at = index || 0
    if (at >= commands.length) {
      done(true, lastStdout || "", "")
      return
    }
    call(commands[at], accountId, function(exitCode, stdout, stderr) {
      if (exitCode !== 0) done(false, stdout, stderr, exitCode)
      else runSequence(commands, accountId, done, at + 1, stdout)
    })
  }

  function errorText(stdout, stderr, fallback) {
    return service.conciseError(Model.parseFailure(stdout, stderr).error || stderr || stdout, fallback)
  }

  // --- The menu's choices ---------------------------------------------------------

  // What the panel calls with a menu choice or a row key. extra carries typed text or a
  // picked date. Returns false when there is nothing to do.
  function run(action, item, tab, extra) {
    if (!action || !item || !service) return false
    var more = extra || {}
    switch (action.kind) {
    case "reply":
      return queueSend({ kind: "reply", item: item, text: String(more.text || "") })
    case "forward":
      return queueSend({ kind: "forward", item: item, text: String(more.text || ""), to: String(more.to || "") })
    case "share":
      return share(item)
    case "newCollection":
      return newCollection(item, String(more.text || ""))
    case "bubbleDate":
      return runPlan(RowMenu.actionPlan({ kind: "bubble", when: String(more.day || "") }, item, tab), item)
    }
    return runPlan(RowMenu.actionPlan(action, item, tab, more), item)
  }

  function runPlan(plan, item, isUndo) {
    if (!plan) return false
    if (!isUndo) {
      if (plan.drop) service.dropRow(item.id)
      if (plan.unread !== undefined) service.setRowUnread(item.id, plan.unread)
    }
    var accountId = String(item.accountId || "")
    enqueue(function(next) {
      service.holdActionStatus(plan.running || "Working…")
      runSequence(plan.commands, accountId, function(ok, stdout, stderr) {
        if (ok) {
          service.flashActionStatus(plan.done || "Done")
          if (plan.screener) service.readScreener()
          if (!isUndo && plan.undo) setUndo({ plan: plan.undo, item: item })
          else if (!isUndo && !plan.keepsUndo) clearUndo()
          // The offer knows its move's undo: Yes retires that one, not a later action's.
          if (!isUndo && plan.deliveryOffer) {
            var offer = {}
            for (var key in plan.deliveryOffer) offer[key] = plan.deliveryOffer[key]
            offer.undo = root.undo
            service.offerDelivery(offer)
          }
          if (plan.refile) service.readGlance(0)
          service.settleAfterAction(false)
        } else {
          // Shown as done before HEY answered: put the row back as it was. The Imbox and the
          // kept boxes come back with failAction's refresh; The Feed and Paper Trail are
          // read again here.
          if (!isUndo && plan.unread !== undefined) service.setRowUnread(item.id, item.unread === true)
          if (!isUndo && (plan.drop || plan.unread !== undefined)) service.readGlance(0)
          service.failAction(errorText(stdout, stderr, "HEY could not do that"))
          if (!isUndo && !plan.keepsUndo) clearUndo()
        }
        next()
      })
    })
    return true
  }

  // Yes to "always send their email there?": HEY's contact setting, which has no undo here.
  // The move's undo goes at once, so Z cannot take the thread back while the sender's
  // future email goes on to the new box.
  function runDelivery(offer) {
    if (offer && offer.undo && undo === offer.undo) clearUndo()
    var plan = RowMenu.deliveryPlan(offer)
    // Whatever undo is current now belongs to a later action: it stays.
    if (plan) plan.keepsUndo = true
    return runPlan(plan, { id: "", accountId: offer ? offer.accountId : "" })
  }

  function setUndo(entry) {
    undo = entry
    undoTimer.restart()
  }

  function clearUndo() {
    undo = null
    undoTimer.stop()
  }

  Timer {
    id: undoTimer
    interval: root.undoWindowMs
    repeat: false
    onTriggered: root.undo = null
  }

  // Z, Ctrl+Z or the panel's UNDO: a send still waiting is taken back first.
  function undoLast() {
    // An undone move takes its "always send their email there?" with it.
    service.clearDeliveryOffer()
    if (pendingSend !== null) {
      cancelSend()
      return true
    }
    if (undo === null) return false
    var entry = undo
    clearUndo()
    var plan = { running: "Undoing…", done: entry.plan.done || "Undone", commands: entry.plan.commands, refile: entry.plan.refile === true }
    if (entry.plan.special === "unshare") plan.running = "Turning the link off…"
    return runPlan(plan, entry.item, true)
  }

  // --- Reply and forward, held back for sendDelayMs --------------------------------

  function queueSend(send) {
    var item = send.item
    if (String(item.topicId || "") === "") return false
    if (send.kind === "reply" && send.text.trim() === "") return false
    if (send.kind === "forward" && !RowMenu.plausibleAddress(send.to)) return false
    clearUndo()
    // owner: who is signed in (service.identity), so a draft returned after a sign-out is
    // offered only to them again (takeReturnedSend). Before the account list is in (or
    // with a CLI that has none), it is this sign-in's: back until the next sign-out.
    var waiting = { kind: send.kind, item: item, text: send.text, to: send.to, dueAtMs: Date.now() + sendDelayMs,
      owner: String(service.identity || "") || sessionOwner() }
    pendingSends = pendingSends.concat([waiting])
    _countdownQuietUntilMs = 0
    showSendCountdown()
    sendTimer.start()
    return true
  }

  // The newest send's seconds left, in the status line (unless a result is showing).
  function showSendCountdown() {
    var send = pendingSend
    if (send === null) return
    sendCountdown = Math.max(1, Math.ceil((send.dueAtMs - Date.now()) / 1000))
    if (Date.now() < _countdownQuietUntilMs) return
    var more = pendingSends.length > 1 ? " (" + pendingSends.length + " waiting)" : ""
    service.holdActionStatus((send.kind === "reply" ? "Sending reply in " : "Forwarding in ") + sendCountdown + " s" + more)
  }

  // Sends each one whose wait is over.
  function tickSends() {
    var now = Date.now()
    var due = []
    var waiting = []
    for (var i = 0; i < pendingSends.length; i++) (pendingSends[i].dueAtMs <= now ? due : waiting).push(pendingSends[i])
    if (due.length > 0) pendingSends = waiting
    if (pendingSends.length === 0) sendTimer.stop()
    for (var j = 0; j < due.length; j++) deliver(due[j])
    showSendCountdown()
  }

  Timer {
    id: sendTimer
    interval: 250
    repeat: true
    onTriggered: root.tickSends()
  }

  // Z or UNDO: the newest send waiting is taken back; any older ones keep waiting.
  function cancelSend() {
    var send = pendingSend
    if (send === null) return
    pendingSends = pendingSends.slice(0, pendingSends.length - 1)
    if (pendingSends.length === 0) sendTimer.stop()
    service.flashActionStatus(send.kind === "reply" ? "Reply not sent" : "Not forwarded")
    _countdownQuietUntilMs = Date.now() + 2000
    returnSend(send)
  }

  // Sends every one waiting now, without the rest of their wait.
  function flushSend() {
    var all = pendingSends
    if (all.length === 0) return
    pendingSends = []
    sendTimer.stop()
    for (var i = 0; i < all.length; i++) deliver(all[i])
  }

  function returnSend(send) {
    send.returnedAtMs = Date.now()
    returnedSends = returnedSends.concat([send])
    sendCancelled(send)
  }

  // The owner of a send made before anyone could be told apart: this sign-in.
  function sessionOwner() { return "session:" + service._session }

  // Whether there is a draft of this person's that came back before notBeforeMs.
  function hasReturnedSendBefore(identity, notBeforeMs) {
    for (var i = 0; i < returnedSends.length; i++) {
      var send = returnedSends[i]
      if (ownedBy(send, identity) && Number(send.returnedAtMs || 0) < notBeforeMs) return true
    }
    return false
  }

  // Known limits, left on purpose: these checks keep one HEY account's drafts from the
  // next one signed in through the panel's own reads, but not every race with the CLI
  // changing hands under the same Linux login within seconds (an account read already
  // under way when the panel opens, a send undone after reopening, a session-owned
  // draft, readMyAddresses' own account read). Whoever can do that is already at this
  // desktop as this user.
  function ownedBy(send, identity) {
    return Model.sameOwner(send.owner, identity) || String(send.owner || "") === sessionOwner()
  }

  // The oldest send of this person's to put back in the box, or null. Someone else's
  // drafts stay where they are (nobody else is shown them), and so do all of them while
  // nobody can be told apart (an empty identity), except this sign-in's own.
  // notBeforeMs: only one that came back since then (the panel's opening, until who is
  // signed in has been checked again).
  function takeReturnedSend(identity, notBeforeMs) {
    for (var i = 0; i < returnedSends.length; i++) {
      if (!ownedBy(returnedSends[i], identity)) continue
      if (Number(returnedSends[i].returnedAtMs || 0) < Number(notBeforeMs || 0)) continue
      var send = returnedSends[i]
      returnedSends = returnedSends.slice(0, i).concat(returnedSends.slice(i + 1))
      return send
    }
    return null
  }

  function deliver(send) {
    var command = send.kind === "reply"
      ? RowMenu.replyCommand(send.item.topicId, send.text)
      : RowMenu.forwardCommand(send.item.topicId, send.to, send.text)
    var job = function(next) {
      service.holdActionStatus(send.kind === "reply" ? "Sending reply…" : "Forwarding…")
      call(command, send.item.accountId, function(exitCode, stdout, stderr) {
        root._countdownQuietUntilMs = Date.now() + 2000
        if (exitCode === 0) {
          service.flashActionStatus(send.kind === "reply" ? "Reply sent" : "Forwarded to " + send.to)
          service.settleAfterAction(false)
        } else if (exitCode === 7) {
          // not_delivered: HEY kept it as a draft (usually a sending limit).
          service.failAction("HEY kept it as a draft: " + errorText(stdout, stderr, "not delivered"))
        } else {
          service.failAction(errorText(stdout, stderr, send.kind === "reply" ? "Could not send the reply" : "Could not forward it"))
          // Back in the box, so nothing typed is lost.
          returnSend(send)
        }
        next()
      })
    }
    // A sign-out before the job starts turns it back into a draft (forgetAccountData).
    job.send = send
    enqueue(job)
  }

  // Forgets what was read for the signed-in person (signing out): their threads,
  // contacts, collections and workflows, and the last change's undo.
  function forgetAccountData() {
    _dataGeneration += 1
    // Held sends are not sent for a signed-out CLI, nor thrown away: they wait as returned
    // drafts, which the panel offers again once their account is signed in
    // (Panel.showReturnedSend). So do sends whose wait was over but which were still
    // queued behind another action. (One already running may have reached HEY: not kept.)
    var queuedSends = _queue.filter(function(job) { return job.send !== undefined }).map(function(job) { return job.send })
    _queue = []
    _running = false
    sendTimer.stop()
    // Oldest first, as returnedSends keeps them: the queued ones were due first.
    var back = queuedSends.concat(pendingSends).sort(function(a, b) { return a.dueAtMs - b.dueAtMs })
    var now = Date.now()
    back.forEach(function(send) { send.returnedAtMs = now })
    if (back.length > 0) {
      returnedSends = returnedSends.concat(back)
      pendingSends = []
    }
    clearUndo()
    _stageQueue = []
    _stageReads = 0
    lookups = ({})
    contacts = ({})
    threads = ({})
    _threadOrder = []
  }

  // Who a reply would go to, for the reply box: HEY's own dry run, nothing sent.
  function previewReply(item, callback) {
    if (!item || String(item.topicId || "") === "") return
    call(RowMenu.replyPreviewCommand(item.topicId), item.accountId, function(exitCode, stdout) {
      callback(exitCode === 0 ? RowMenu.replyEnvelope(stdout) : null)
    })
  }

  // --- Share link and new collection: they need HEY's answer ------------------------

  function share(item) {
    if (String(item.topicId || "") === "") return false
    enqueue(function(next) {
      service.holdActionStatus("Getting the share link…")
      call(RowMenu.shareCommand(item.topicId), item.accountId, function(exitCode, stdout, stderr) {
        var url = exitCode === 0 ? RowMenu.shareUrl(stdout) : ""
        if (url !== "") {
          Quickshell.execDetached(["wl-copy", "--", url])
          service.flashActionStatus("Share link copied: anyone with it can read the thread")
          setUndo({ plan: { done: "Link turned off", commands: [RowMenu.unshareCommand(item.topicId)], special: "unshare" }, item: item })
        } else {
          service.failAction(exitCode === 0 ? "HEY gave no link" : errorText(stdout, stderr, "Could not share the thread"))
        }
        next()
      })
    })
    return true
  }

  function newCollection(item, name) {
    var clean = name.replace(/\s+/g, " ").trim()
    if (clean === "" || String(item.topicId || "") === "") return false
    var accountId = String(item.accountId || "")
    enqueue(function(next) {
      service.holdActionStatus("Making " + clean + "…")
      call(RowMenu.collectionCreateCommand(clean), accountId, function(exitCode, stdout, stderr) {
        var id = exitCode === 0 ? RowMenu.createdId(stdout) : ""
        if (id === "") {
          service.failAction(errorText(stdout, stderr, "Could not make the collection"))
          next()
          return
        }
        var plan = RowMenu.actionPlan({ kind: "collectionAdd", collectionId: id, collectionName: clean }, item, "")
        runSequence(plan.commands, accountId, function(ok, out, err) {
          if (ok) {
            service.flashActionStatus("In " + clean + " (new)")
            setUndo({ plan: plan.undo, item: item })
            if (plan.refile) service.readGlance(0)
            service.settleAfterAction(false)
          } else {
            service.failAction(errorText(out, err, "Made " + clean + ", but could not add the email"))
          }
          loadLookups(accountId, true)
          next()
        })
      })
    })
    return true
  }

  // --- Collections, workflows, contacts --------------------------------------------

  // Workflow stage reads waiting, and how many are running: workflowReadsAtOnce at most,
  // across every account and reload. A sign-out empties the queue (forgetAccountData);
  // answers to the ones running then are dropped (call).
  property var _stageQueue: []
  property int _stageReads: 0

  function readStages(account, workflowId, state, callback) {
    _stageQueue = _stageQueue.concat([{ account: account, id: workflowId, state: state, callback: callback }])
    nextStageRead()
  }

  function nextStageRead() {
    while (_stageReads < workflowReadsAtOnce && _stageQueue.length > 0) {
      var job = _stageQueue[0]
      _stageQueue = _stageQueue.slice(1)
      // A list that already failed needs no more of its stages.
      if (job.state.failed) continue
      _stageReads += 1
      ;(function(job) {
        call(["hey", "workflow", "view", job.id], job.account, function(code, out) {
          root._stageReads -= 1
          if (!job.state.failed) job.callback(code, out)
          root.nextStageRead()
        })
      })(job)
    }
  }

  // The callback, run only if the data has not been forgotten since it was asked for.
  function stillCurrent(callback) {
    var generation = _dataGeneration
    return function(exitCode, stdout, stderr) {
      if (generation === root._dataGeneration) callback(exitCode, stdout, stderr)
    }
  }

  function lookupsFor(accountId) {
    return lookups[String(accountId || "")] || { collections: [], labels: [], workflows: [], loaded: false }
  }

  function setLookup(accountId, key, value) {
    var all = {}
    for (var k in lookups) all[k] = lookups[k]
    var entry = {}
    var old = all[accountId] || { collections: [], labels: [], workflows: [], loaded: false }
    for (var e in old) entry[e] = old[e]
    entry[key] = value
    all[accountId] = entry
    lookups = all
  }

  // Once per account (again after a new collection): the menu opens before they arrive and
  // fills in when they do.
  function loadLookups(accountId, force) {
    var account = String(accountId || "")
    var current = lookupsFor(account)
    if (current.loaded && force !== true) return
    // read: which of the three came back whole (the settings wait for all of them before
    // they count anything as every one of a kind). A failed one lets the next call try again.
    setLookup(account, "loaded", true)
    setLookup(account, "read", { collections: false, labels: false, workflows: false })
    var done = function(kind, value) {
      if (value === null) { setLookup(account, "loaded", false); return }
      setLookup(account, kind, value)
      var read = {}
      var old = lookupsFor(account).read || {}
      for (var k in old) read[k] = old[k]
      read[kind] = true
      setLookup(account, "read", read)
    }
    // --all: the CLI's lists are paged; a short one would count as every one there is.
    // An answer that is not a whole list (bad JSON, past the limit) is a failed read.
    call(["hey", "collection", "list", "--all"], account, function(exitCode, stdout) {
      done("collections", exitCode === 0 ? RowMenu.parseLookupList(stdout) : null)
    })
    call(["hey", "label", "list", "--all"], account, function(exitCode, stdout) {
      done("labels", exitCode === 0 ? RowMenu.parseLookupList(stdout) : null)
    })
    call(["hey", "workflow", "list", "--all"], account, function(exitCode, stdout) {
      var list = exitCode === 0 ? RowMenu.parseLookupList(stdout) : null
      if (list === null) { done("workflows", null); return }
      // Each workflow's stages take a read of their own, through one queue for every
      // account and reload (readStages). A failed one ends the rest of this list (it
      // counts as not read).
      var flows = []
      var left = list.length
      var state = { failed: false }
      if (left === 0) { done("workflows", []); return }
      list.forEach(function(entry, index) {
        readStages(account, entry.id, state, function(code, out) {
          flows[index] = code === 0 ? RowMenu.parseWorkflow(out) : null
          if (flows[index] === null) { state.failed = true; done("workflows", null); return }
          left -= 1
          if (left === 0) done("workflows", flows)
        })
      })
    })
  }

  // Whether every account's collections, labels and workflows have been read whole.
  function lookupsComplete(accountIds) {
    return (accountIds || []).every(function(id) {
      var read = lookupsFor(id).read || {}
      return read.collections === true && read.labels === true && read.workflows === true
    })
  }

  function loadContacts(accountId) {
    var account = String(accountId || "")
    if (contacts[account] !== undefined) return
    var all = {}
    for (var k in contacts) all[k] = contacts[k]
    all[account] = []
    contacts = all
    call(["hey", "contact", "list", "--all"], account, stillCurrent(function(exitCode, stdout) {
      var next = {}
      for (var c in contacts) next[c] = contacts[c]
      // A failed read is not kept: the next forward box asks again.
      if (exitCode === 0) next[account] = RowMenu.parseContacts(stdout)
      else delete next[account]
      contacts = next
    }))
  }

  function contactsFor(accountId) { return contacts[String(accountId || "")] || [] }

  // --- Reading a thread in the panel (ThreadReader.qml) ---------------------------

  function cachedThread(item) {
    var topic = item ? String(item.topicId || "") : ""
    return topic !== "" && threads[topic] !== undefined ? threads[topic] : null
  }

  // callback({ ok, error, messages }); called again when a fresh read differs.
  function readThread(item, callback) {
    var topic = item ? String(item.topicId || "") : ""
    if (topic === "") {
      callback({ ok: false, error: "HEY gave no thread for this email", messages: [] })
      return false
    }
    call(["hey", "thread", "read", topic], item.accountId, stillCurrent(function(exitCode, stdout, stderr) {
      var result = exitCode === 0 ? ThreadView.parseThread(stdout)
        : { ok: false, error: errorText(stdout, stderr, "Could not read the thread"), messages: [] }
      if (result.ok) {
        var all = {}
        var order = _threadOrder.filter(function(id) { return id !== topic })
        order.push(topic)
        while (order.length > 20) order.shift()
        for (var i = 0; i < order.length; i++) all[order[i]] = order[i] === topic ? result : threads[order[i]]
        threads = all
        _threadOrder = order
      }
      callback(result)
    }))
    return true
  }
}
