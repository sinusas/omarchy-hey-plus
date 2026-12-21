// The row menu. What a right click (a two-finger click), M or the Menu key offers
// for one email, the single-key shortcuts on a row, the HEY commands each choice runs and
// the commands that undo it. Pure functions: RowActions.qml runs the commands, RowMenuCard.qml
// draws the menu, RowComposer.qml and BubbleDatePicker.qml take the typing and the date.
//
// An item here is a normalized posting (Model.normalizeNotification): id is the box item
// (move, seen, trash, bubble, ignore), topicId the thread (reply, forward, collection,
// workflow, share, rename, note, restore).

// The tab an email is shown in, and the box HEY keeps it in.
// Box kinds, as `hey box list` names them and `hey move --to` takes them.
var tabBoxes = { unread: "imbox", previous: "imbox", aside: "asidebox", later: "laterbox", bubble: "imbox",
  feed: "feedbox", trail: "trailbox" }
var boxLabels = { imbox: "Imbox", asidebox: "Set Aside", laterbox: "Reply Later", feedbox: "The Feed", trailbox: "Paper Trail" }
var moveTargets = ["imbox", "asidebox", "laterbox", "feedbox", "trailbox"]

var bubbleChoices = [
  { when: "tomorrow", label: "Tomorrow", status: "Bubbles up tomorrow" },
  { when: "weekend", label: "Weekend", status: "Bubbles up Saturday" },
  { when: "next-week", label: "Next week", status: "Bubbles up Monday" }
]

function str(value) { return value === undefined || value === null ? "" : String(value) }

function tabBox(tab) { return tabBoxes[str(tab)] || "imbox" }

// The single keys on a selected row (the panel already uses r u p a y b s n, and
// j k h l x move or delete). Shift+R is reply because r refreshes.
var shortcuts = {
  "m": { kind: "menu" },
  "R": { kind: "reply" },
  "f": { kind: "forward" },
  "e": { kind: "primary" },
  "o": { kind: "open", via: "app" },
  "O": { kind: "open", via: "browser" },
  "t": { kind: "open", via: "tui" },
  "v": { kind: "menu", section: "move" },
  "c": { kind: "menu", section: "collection" },
  "w": { kind: "menu", section: "workflow" },
  "d": { kind: "bubbleDate" },
  "i": { kind: "ignore" },
  "!": { kind: "spam" },
  "L": { kind: "share" },
  "z": { kind: "undo" }
}

// The reader's buttons (ThreadReader.qml), for acting on the email (its ✓ and the other ways
// out are at its top right). Set Aside and Reply Later move the email there; in that tab the
// button is checked and takes it back out. More… opens the row menu, without the big first
// choices (fromReader).
function readerButtons(tab) {
  var t = str(tab)
  if (t === "screener") {
    return [
      { label: "Imbox", tip: "Screen in: their email comes to the Imbox", action: { kind: "screenIn", to: "imbox" } },
      { label: "The Feed", tip: "Screen in to The Feed", action: { kind: "screenIn", to: "feedbox" } },
      { label: "Paper Trail", tip: "Screen in to the Paper Trail", action: { kind: "screenIn", to: "trailbox" } },
      { label: "Screen out", danger: true, tip: "Turn them away (asks twice; HEY's Screened Out list takes it back)",
        action: { kind: "screenOut" } }
    ]
  }
  // A search result: reply and forward only (its box and seen state are not known).
  if (t === "search") {
    return [
      { label: "Reply", tip: "Key: ⇧R or Enter", action: { kind: "reply" } },
      { label: "Forward", tip: "Key: F", action: { kind: "forward" } }
    ]
  }
  var keep = function(box, label) {
    var here = tabBox(t) === box
    return { label: label, checked: here,
      tip: here ? "Take it out of " + label + " (back to the Imbox)" : "Move to " + label,
      action: here ? { kind: "leaveBox" } : { kind: "move", to: box } }
  }
  return [
    { label: "Reply", tip: "Key: ⇧R or Enter", action: { kind: "reply" } },
    { label: "Forward", tip: "Key: F", action: { kind: "forward" } },
    keep("asidebox", "Set Aside"),
    keep("laterbox", "Reply Later"),
    { label: "More…", tip: "Open in, move, bubble up, workflow, collection, share, trash… (key: M)", action: { kind: "menu" } }
  ]
}

function shortcutFor(text) {
  var action = shortcuts[str(text)]
  return action ? clone(action) : null
}

function clone(value) {
  var out = {}
  for (var key in value) out[key] = value[key]
  return out
}

// E on a row: what "done with it here" means in each tab.
function primaryAction(item, tab) {
  if (tab === "aside" || tab === "later") return { kind: "leaveBox" }
  if (tab === "bubble") return { kind: "pop" }
  return { kind: item && item.unread ? "seen" : "unseen" }
}

function workflowState(item, workflowId) {
  var list = item && item.workflows ? item.workflows : []
  for (var i = 0; i < list.length; i++) {
    if (str(list[i].id) === str(workflowId)) return list[i]
  }
  return null
}

function inCollection(item, collectionId, key) {
  var list = item && item[key || "collections"] ? item[key || "collections"] : []
  for (var i = 0; i < list.length; i++) {
    if (str(list[i].id) === str(collectionId)) return true
  }
  return false
}

// The menu: a flat list. Each entry is a heading ({ heading }), a plain row ({ label,
// hint, action }) or a row of choices ({ label?, chips: [{ label, hint, action,
// checked, danger }] }). `section` marks where V, C and W open it. Opened from the reader
// (fromReader), it leaves out the big first choices: the reader's own buttons are those.
// hidden: { workflows, collections, labels }, each the names the settings leave out, or
// "all" (every one, those made later too); a section all of whose entries are left out goes.
// How many collections or labels a row shows before "+N more…" (checked ones first).
var rowLimit = 8

// A collection or label row past rowLimit: folded to its first ones (checked first) and a
// "+N more…" chip, or, opened (opened[section] true), every one, the row marked `filter`
// for the card's filter box (which hides chips; matchesFilter). extra: chips after the
// named ones (New…), kept either way.
function limitedChips(chips, section, opened, extra) {
  var tail = extra || []
  if (chips.length <= rowLimit) return { chips: chips.concat(tail) }
  if (opened && opened[section]) return { chips: chips.concat(tail), filter: section }
  var checked = chips.filter(function(chip) { return chip.checked })
  var rest = chips.filter(function(chip) { return !chip.checked })
  var shown = checked.concat(rest).slice(0, Math.max(rowLimit, checked.length))
  return { chips: shown.concat([{ label: "+" + (chips.length - shown.length) + " more…", action: { kind: "moreChips", section: section } }]).concat(tail) }
}

// A chip the filter box lets through: its name holds the words typed (case ignored); New…
// and the like always.
function matchesFilter(chip, words) {
  var typed = str(words).toLowerCase().trim()
  if (typed === "" || !chip || str(chip.choice) !== "") return true
  return str(chip.label).toLowerCase().indexOf(typed) >= 0
}

// opened: { collection, label }, true once that row's "+N more…" was picked.
function menuEntries(item, tab, lookups, fromReader, hidden, opened) {
  if (!item) return []
  var look = lookups || {}
  var leaveOut = hidden || {}
  var shownBy = function(names) {
    if (names === "all") return function() { return false }
    var out = names || []
    return function(entry) { return out.indexOf(str(entry.name)) < 0 }
  }
  var entries = []
  var replyRow = { label: "Reply…", hint: "⇧R", action: { kind: "reply" } }
  var forwardRow = { label: "Forward…", hint: "F", action: { kind: "forward" } }

  // The first choices, big and side by side (`big` chips); tip: the longer wording.
  var top
  if (tab === "aside") {
    top = [{ label: "Done", tip: "Remove from Set Aside", hint: "E", action: { kind: "leaveBox" } }, replyRow, forwardRow]
  } else if (tab === "later") {
    top = [replyRow, { label: "Done", tip: "Remove from Reply Later", hint: "E", action: { kind: "leaveBox" } }, forwardRow]
  } else if (tab === "bubble") {
    top = [{ label: "Pop", tip: "Pop the bubble", hint: "E", action: { kind: "pop" } },
      { label: "Date…", tip: "Change the bubble date", hint: "D", action: { kind: "bubbleDate" } }, replyRow, forwardRow]
  } else {
    top = [replyRow, forwardRow,
      { label: item.unread ? "Mark seen" : "Mark unseen", hint: "E", action: { kind: item.unread ? "seen" : "unseen" } }]
  }
  if (fromReader !== true) entries.push({ big: true, chips: top })

  // Out of the panel: the menu is already in it (Enter on a row reads it here).
  entries.push({ heading: "Open in", section: "open" })
  entries.push({ chips: [
    { choice: "open.app", label: "HEY app", hint: "O", action: { kind: "open", via: "app" } },
    { choice: "open.tui", label: "Terminal", hint: "T", action: { kind: "open", via: "tui" } },
    { choice: "open.browser", label: "Browser", hint: "⇧O", action: { kind: "open", via: "browser" } }
  ], section: "open" })

  var current = tabBox(tab)
  var moves = []
  for (var m = 0; m < moveTargets.length; m++) {
    var target = moveTargets[m]
    if (target === current) continue
    // Out of Set Aside or Reply Later to the Imbox is the row above.
    if (target === "imbox" && (tab === "aside" || tab === "later")) continue
    moves.push({ choice: "move." + target, label: boxLabels[target], action: { kind: "move", to: target } })
  }
  // Two rows: the other boxes; then done with it here: seen (or unseen), ignore, spam,
  // trash.
  entries.push({ heading: "Move or mark", section: "move" })
  entries.push({ chips: moves, section: "move" })
  entries.push({ section: "move", chips: [
    item.unread ? { choice: "mark.seen", label: "Seen", hint: "E", action: { kind: "seen" } } : { choice: "mark.seen", label: "Unseen", action: { kind: "unseen" } },
    { choice: "mark.ignore", label: "Ignore", hint: "I", action: { kind: "ignore" } },
    { choice: "mark.spam", label: "Spam", hint: "!", danger: true, action: { kind: "spam" } },
    { choice: "mark.trash", label: "Trash", hint: "Del", danger: true, action: { kind: "trash" } }
  ] })

  // Collections and labels: each a ✓ to toggle (the email stays where it is).
  var allCollections = look.collections || []
  var collections = allCollections.filter(shownBy(leaveOut.collections))
  var collectionChips = []
  for (var c = 0; c < collections.length; c++) {
    var checked = inCollection(item, collections[c].id)
    collectionChips.push({
      label: collections[c].name,
      checked: checked,
      action: { kind: checked ? "collectionRemove" : "collectionAdd", collectionId: str(collections[c].id), collectionName: collections[c].name }
    })
  }
  var collectionRow = limitedChips(collectionChips, "collection", opened,
    [{ choice: "collection.new", label: "New…", action: { kind: "newCollection" } }])
  // There while any of it is: New… alone too, until the settings leave that out as well.
  entries.push({ heading: "Collection", section: "collection" })
  entries.push({ chips: collectionRow.chips, filter: collectionRow.filter, section: "collection" })
  // Labels only once there are some (HEY makes them elsewhere).
  var labels = (look.labels || []).filter(shownBy(leaveOut.labels))
  if (labels.length > 0) {
    var labelChips = []
    for (var l = 0; l < labels.length; l++) {
      var labeled = inCollection(item, labels[l].id, "labels")
      labelChips.push({
        label: labels[l].name,
        checked: labeled,
        action: { kind: labeled ? "labelRemove" : "labelAdd", labelId: str(labels[l].id), labelName: labels[l].name }
      })
    }
    var labelRow = limitedChips(labelChips, "label", opened)
    entries.push({ heading: "Label", section: "label" })
    entries.push({ chips: labelRow.chips, filter: labelRow.filter, section: "label" })
  }

  if (tab !== "bubble") {
    var bubbles = []
    for (var b = 0; b < bubbleChoices.length; b++) {
      bubbles.push({ choice: "bubble." + bubbleChoices[b].when, label: bubbleChoices[b].label, action: { kind: "bubble", when: bubbleChoices[b].when } })
    }
    bubbles.push({ choice: "bubble.date", label: "Pick a date…", hint: "D", action: { kind: "bubbleDate" } })
    entries.push({ heading: "Bubble up", section: "bubble" })
    entries.push({ chips: bubbles, section: "bubble" })
  }

  var workflows = (look.workflows || []).filter(shownBy(leaveOut.workflows))
  if (workflows.length > 0) {
    entries.push({ heading: "Workflow", section: "workflow" })
    for (var w = 0; w < workflows.length; w++) {
      var flow = workflows[w]
      var state = workflowState(item, flow.id)
      var stages = []
      for (var s = 0; s < (flow.stages || []).length; s++) {
        var stage = flow.stages[s]
        stages.push({
          label: stage.name,
          checked: state !== null && str(state.stageId) === str(stage.id),
          action: { kind: "workflow", workflowId: str(flow.id), workflowName: flow.name, stageId: str(stage.id), stageName: stage.name }
        })
      }
      if (state !== null) stages.push({ label: "Remove", action: { kind: "workflowRemove", workflowId: str(flow.id), workflowName: flow.name } })
      entries.push({ label: flow.name, chips: stages, section: "workflow" })
    }
  }

  entries.push({ heading: "Thread", section: "thread" })
  entries.push({ section: "thread", chips: [
    { choice: "thread.share", label: "Copy share link", hint: "⇧L", action: { kind: "share" } },
    { choice: "thread.rename", label: "Rename…", action: { kind: "rename" } },
    { choice: "thread.note", label: "Add note…", action: { kind: "note" } }
  ] })
  return withoutChoices(entries, leaveOut.choices)
}

// The menu without the fixed choices the settings leave out (hidden.choices, chip `choice`
// ids); a row left empty goes, and a heading with nothing under it.
function withoutChoices(entries, choices) {
  var out = choices || []
  if (out.length === 0) return entries
  var kept = []
  for (var i = 0; i < entries.length; i++) {
    var entry = entries[i]
    if (entry.chips && !entry.big) {
      var chips = entry.chips.filter(function(chip) { return out.indexOf(str(chip.choice)) < 0 })
      if (chips.length === 0) continue
      if (chips.length !== entry.chips.length) {
        var copy = {}
        for (var key in entry) copy[key] = entry[key]
        copy.chips = chips
        entry = copy
      }
    }
    kept.push(entry)
  }
  return kept.filter(function(entry, index) {
    if (entry.heading === undefined) return true
    var next = kept[index + 1]
    return next !== undefined && next.heading === undefined
  })
}

// The settings' copy of the menu: each section's rows of chips, every chip one switch.
// names: { workflows, collections, labels } (every one known); hidden: as menuEntries
// takes it. A chip: { label, key (the setting), name (what it adds or takes out), shown }.
function menuSettings(names, hidden) {
  var n = names || {}
  var h = hidden || {}
  var choices = h.choices || []
  var fixed = function(id, label, danger) {
    return { label: label, key: "hiddenMenuChoices", name: id, shown: choices.indexOf(id) < 0, danger: danger === true }
  }
  var named = function(key, list, out) {
    return (list || []).map(function(name) {
      return { label: str(name), key: key, name: str(name), shown: out !== "all" && (out || []).indexOf(str(name)) < 0 }
    })
  }
  var sections = []
  sections.push({ title: "Open in", rows: [[fixed("open.app", "HEY app"), fixed("open.tui", "Terminal"), fixed("open.browser", "Browser")]] })
  sections.push({ title: "Move or mark", rows: [
    moveTargets.map(function(target) { return fixed("move." + target, boxLabels[target]) }),
    [fixed("mark.seen", "Seen / Unseen"), fixed("mark.ignore", "Ignore"), fixed("mark.spam", "Spam", true), fixed("mark.trash", "Trash", true)]
  ] })
  sections.push({ title: "Collection", rows: [named("hiddenMenuCollections", n.collections, h.collections).concat([fixed("collection.new", "New…")])] })
  sections.push({ title: "Label", rows: [named("hiddenMenuLabels", n.labels, h.labels)], empty: "None yet: HEY makes them" })
  sections.push({ title: "Bubble up", rows: [bubbleChoices.map(function(choice) { return fixed("bubble." + choice.when, choice.label) })
    .concat([fixed("bubble.date", "Pick a date…")])] })
  sections.push({ title: "Workflow", rows: [named("hiddenMenuWorkflows", n.workflows, h.workflows)], empty: "None yet" })
  sections.push({ title: "Thread", rows: [[fixed("thread.share", "Copy share link"), fixed("thread.rename", "Rename…"), fixed("thread.note", "Add note…")]] })
  return sections
}

// How many of the settings' switches are on, of how many.
function menuSettingsCount(sections) {
  var on = 0, all = 0
  ;(sections || []).forEach(function(section) {
    section.rows.forEach(function(row) { row.forEach(function(chip) { all++; if (chip.shown) on++ }) })
  })
  return { on: on, all: all }
}

// The entries a keyboard cursor can stop on: rows, and each chip of a chip row. Returns
// [{ entry, chip }] with indexes into menuEntries.
// filters: what an opened long row's filter box holds, by section; a chip it hides is no
// stop.
function cursorStops(entries, filters) {
  var stops = []
  var typed = filters || {}
  for (var i = 0; i < entries.length; i++) {
    var entry = entries[i]
    if (entry.heading !== undefined) continue
    if (entry.chips) {
      for (var c = 0; c < entry.chips.length; c++) {
        if (entry.filter !== undefined && !matchesFilter(entry.chips[c], typed[entry.filter])) continue
        stops.push({ entry: i, chip: c })
      }
    } else {
      stops.push({ entry: i, chip: -1 })
    }
  }
  return stops
}

// Up and down go to the next row (the first choice of a chip row, or the one nearest the
// same position); left and right walk the choices of a chip row.
function moveCursor(entries, entryIndex, chipIndex, dx, dy, filters) {
  var stops = cursorStops(entries, filters)
  if (stops.length === 0) return { entry: -1, chip: -1 }
  var at = -1
  for (var i = 0; i < stops.length; i++) {
    if (stops[i].entry === entryIndex && stops[i].chip === chipIndex) { at = i; break }
  }
  if (at < 0) return stops[0]
  if (dx !== 0) {
    var next = at + dx
    if (next >= 0 && next < stops.length && stops[next].entry === entryIndex) return stops[next]
    return stops[at]
  }
  if (dy === 0) return stops[at]
  var rows = []
  for (var r = 0; r < stops.length; r++) {
    if (rows.length === 0 || rows[rows.length - 1] !== stops[r].entry) rows.push(stops[r].entry)
  }
  var rowAt = rows.indexOf(entryIndex)
  var targetRow = rows[Math.max(0, Math.min(rows.length - 1, rowAt + dy))]
  var wanted = Math.max(0, chipIndex)
  var best = null
  for (var s = 0; s < stops.length; s++) {
    if (stops[s].entry !== targetRow) continue
    if (best === null || Math.max(0, stops[s].chip) <= wanted) best = stops[s]
  }
  return best
}

function firstStopInSection(entries, section, filters) {
  var stops = cursorStops(entries, filters)
  for (var i = 0; i < stops.length; i++) {
    if (section && entries[stops[i].entry].section === section) return stops[i]
  }
  return stops.length > 0 ? stops[0] : { entry: -1, chip: -1 }
}

// --- What each choice runs ------------------------------------------------------------

function hey(args) { return ["hey"].concat(args) }

function unseenIfUnread(item) { return item.unread ? [hey(["unseen", str(item.id)])] : [] }

// Back to the box (and bubble) it was in, and unseen if it was: the undo of anything that
// took it somewhere else. Moving to any box but the Imbox marks it seen.
function restoreSteps(item, tab) {
  var steps = [hey(["move", str(item.id), "--to=" + tabBox(tab)])]
  if (tab === "bubble") steps.push(hey(["bubble", "up", str(item.id), "--now"]))
  return steps.concat(unseenIfUnread(item))
}

function bubbleFlag(when) {
  if (when === "tomorrow") return ["--tomorrow"]
  if (when === "weekend") return ["--weekend"]
  if (when === "next-week") return ["--next-week"]
  if (/^\d{4}-\d{2}-\d{2}$/.test(str(when))) return ["--on=" + when]
  return null
}

function bubbleStatus(when) {
  for (var i = 0; i < bubbleChoices.length; i++) if (bubbleChoices[i].when === when) return bubbleChoices[i].status
  return "Bubbles up " + shortDate(when)
}

var monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
var dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

function parseDay(text) {
  var match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(str(text))
  if (!match) return null
  return new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]))
}

function shortDate(text) {
  var date = parseDay(text)
  if (!date) return str(text)
  return dayNames[date.getDay()] + ", " + monthNames[date.getMonth()] + " " + date.getDate()
}

function dayString(date) {
  function pad(n) { return (n < 10 ? "0" : "") + n }
  return date.getFullYear() + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate())
}

// A plan: what the status line says while it runs and after, the commands in order, the
// undo (null when there is none), and what the panel shows at once (drop the row, or
// flip its seen state). The plan for reply, forward, share and new collection is made
// in RowActions (they wait, or need an answer first).
// refile: a posting in The Feed or Paper Trail keeps its collections, labels and workflows
// from when those boxes were read, so a change to them (and its undo) reads them again.
var filingKinds = ["workflow", "workflowRemove", "collectionAdd", "collectionRemove", "labelAdd", "labelRemove"]
function actionPlan(action, item, tab, extra) {
  var plan = basePlan(action, item, tab, extra)
  if (plan && filingKinds.indexOf(str(action.kind)) >= 0) {
    plan.refile = true
    if (plan.undo) plan.undo.refile = true
  }
  return plan
}

function basePlan(action, item, tab, extra) {
  if (!action || !item) return null
  var id = str(item.id)
  var topic = str(item.topicId)
  var more = extra || {}
  switch (action.kind) {
  case "seen":
    return { running: "Marking seen…", done: "Marked seen", commands: [hey(["seen", id])],
      undo: { done: "Unseen again", commands: [hey(["unseen", id])] }, unread: false }
  case "unseen":
    return { running: "Marking unseen…", done: "Marked unseen", commands: [hey(["unseen", id])],
      undo: { done: "Seen again", commands: [hey(["seen", id])] }, unread: true }
  case "leaveBox":
    if (tab !== "aside" && tab !== "later") return null
    var from = boxLabels[tabBox(tab)]
    return { running: "Taking it out of " + from + "…", done: "Out of " + from,
      commands: [hey(["move", id, "--to=imbox"])],
      undo: { done: "Back in " + from, commands: restoreSteps(item, tab) }, drop: true }
  case "move":
    if (moveTargets.indexOf(str(action.to)) < 0 || action.to === tabBox(tab) && tab !== "bubble") return null
    return { running: "Moving to " + boxLabels[action.to] + "…", done: "Moved to " + boxLabels[action.to],
      commands: [hey(["move", id, "--to=" + action.to])],
      undo: { done: "Moved back", commands: restoreSteps(item, tab) }, drop: true,
      deliveryOffer: deliveryOffer(item, tab, action.to) }
  case "bubble":
    var flag = bubbleFlag(action.when)
    if (!flag) return null
    var undoBubble = [hey(["bubble", "pop", id])]
    // Popping lands it in the Imbox, seen: put it back where it was.
    if (tabBox(tab) !== "imbox") undoBubble.push(hey(["move", id, "--to=" + tabBox(tab)]))
    return { running: "Bubbling up…", done: bubbleStatus(action.when),
      commands: [hey(["bubble", "up", id].concat(flag))],
      undo: { done: "Bubble cancelled", commands: undoBubble.concat(unseenIfUnread(item)) } }
  case "pop":
    return { running: "Popping the bubble…", done: "Bubble popped", commands: [hey(["bubble", "pop", id])],
      undo: { done: "Bubbled up again", commands: [hey(["bubble", "up", id, "--now"])] }, drop: tab === "bubble" }
  case "workflow":
    if (topic === "" || str(action.workflowId) === "" || str(action.stageId) === "") return null
    var state = workflowState(item, action.workflowId)
    if (state !== null) {
      if (str(state.stageId) === str(action.stageId)) return null
      return { running: "Moving in " + action.workflowName + "…", done: action.workflowName + ": " + action.stageName,
        commands: [hey(["workflow", "move", topic, "--workflow=" + action.workflowId, "--to=" + action.stageId])],
        undo: str(state.stageId) !== ""
          ? { done: "Moved back", commands: [hey(["workflow", "move", topic, "--workflow=" + action.workflowId, "--to=" + state.stageId])] }
          : null }
    }
    return { running: "Adding to " + action.workflowName + "…", done: action.workflowName + ": " + action.stageName,
      commands: [hey(["workflow", "add", topic, "--to=" + action.workflowId, "--stage=" + action.stageId])],
      undo: { done: "Out of " + action.workflowName, commands: [hey(["workflow", "remove", topic, "--from=" + action.workflowId])] } }
  case "workflowRemove":
    if (topic === "") return null
    var was = workflowState(item, action.workflowId)
    return { running: "Removing from " + action.workflowName + "…", done: "Out of " + action.workflowName,
      commands: [hey(["workflow", "remove", topic, "--from=" + action.workflowId])],
      undo: was && str(was.stageId) !== ""
        ? { done: "Back in " + action.workflowName, commands: [hey(["workflow", "add", topic, "--to=" + action.workflowId, "--stage=" + was.stageId])] }
        : null }
  case "collectionAdd":
    if (topic === "") return null
    return { running: "Adding to " + action.collectionName + "…", done: "In " + action.collectionName,
      commands: [hey(["collection", "add", topic, "--to=" + action.collectionId])],
      undo: { done: "Out of " + action.collectionName, commands: [hey(["collection", "remove", topic, "--from=" + action.collectionId])] } }
  case "labelAdd":
    if (!action.labelId) return null
    return { running: "Labeling " + action.labelName + "…", done: "Labeled " + action.labelName,
      commands: [hey(["label", "add", id, "--to=" + action.labelId])],
      undo: { done: "Label " + action.labelName + " off", commands: [hey(["label", "remove", id, "--from=" + action.labelId])] } }
  case "labelRemove":
    if (!action.labelId) return null
    return { running: "Taking off " + action.labelName + "…", done: "Label " + action.labelName + " off",
      commands: [hey(["label", "remove", id, "--from=" + action.labelId])],
      undo: { done: "Labeled " + action.labelName + " again", commands: [hey(["label", "add", id, "--to=" + action.labelId])] } }
  case "collectionRemove":
    if (topic === "") return null
    return { running: "Taking it out of " + action.collectionName + "…", done: "Out of " + action.collectionName,
      commands: [hey(["collection", "remove", topic, "--from=" + action.collectionId])],
      undo: { done: "Back in " + action.collectionName, commands: [hey(["collection", "add", topic, "--to=" + action.collectionId])] } }
  case "rename":
    var name = str(more.text).replace(/\s+/g, " ").trim()
    if (topic === "" || name === "" || name === item.title) return null
    return { running: "Renaming…", done: "Renamed",
      commands: [hey(["thread", "update", topic, "--name=" + name])],
      undo: str(item.title) !== "" ? { done: "Name put back", commands: [hey(["thread", "update", topic, "--name=" + item.title])] } : null }
  case "note":
    var note = str(more.text).trim()
    if (topic === "" || note === "") return null
    return { running: "Adding the note…", done: "Note added",
      commands: [hey(["thread", "comment", topic, "--message=" + note])], undo: null }
  case "ignore":
    return { running: "Ignoring…", done: "Ignored: replies won't bring it back",
      commands: [hey(["ignore", id])],
      undo: { done: "Not ignored", commands: [hey(["stop-ignoring", id])] } }
  case "spam":
    return { running: "Marking as spam…", done: "Marked as spam", commands: [hey(["spam", id])], undo: null, drop: true }
  // The Screener: id is the sender's clearance. HEY's CLI cannot put a sender back in the
  // Screener, so there is no undo (HEY's Screened Out list takes a screen-out back).
  case "screenIn":
    var into = str(action.to || "imbox")
    if (["imbox", "feedbox", "trailbox"].indexOf(into) < 0) return null
    return { running: "Screening in…", done: "Screened in to " + boxLabels[into] + ": " + str(item.creatorName || item.creator),
      commands: [hey(["screener", "approve", id].concat(into === "imbox" ? [] : ["--box=" + boxLabels[into]]))],
      undo: null, drop: true, screener: true }
  case "screenOut":
    return { running: "Screening out…", done: "Screened out: " + str(item.creatorName || item.creator),
      commands: [hey(["screener", "deny", id])], undo: null, drop: true, screener: true }
  case "trash":
    if (topic === "") return null
    return { running: "Moving to Trash…", done: "In Trash",
      commands: [hey(["trash", id])],
      undo: { done: "Restored", commands: [hey(["restore", topic])].concat(unseenIfUnread(item)) }, drop: true }
  }
  return null
}

// --- Replies, forwards, links: the parts that need an answer from HEY ------------------

function replyCommand(topic, text) { return hey(["reply", str(topic), "--message=" + str(text)]) }
function replyPreviewCommand(topic) { return hey(["reply", str(topic), "--dry-run"]) }
function forwardCommand(topic, to, note) {
  var command = hey(["forward", str(topic), "--to=" + str(to)])
  if (str(note).trim() !== "") command.push("--message=" + str(note))
  return command
}
function shareCommand(topic) { return hey(["share", str(topic)]) }
function unshareCommand(topic) { return hey(["unshare", str(topic)]) }
function collectionCreateCommand(name) { return hey(["collection", "create", "--", str(name)]) }

// --json and --account go before a bare "--", which ends the flags.
function withFlags(command, flags) {
  var out = command.slice()
  var end = out.indexOf("--")
  if (end < 0) return out.concat(flags)
  return out.slice(0, end).concat(flags, out.slice(end))
}

// `hey screener list --json`: the senders waiting, as rows the list can show (the row's id
// is the clearance; the thread can be read).
function parseScreener(stdout) {
  var data = jsonData(stdout)
  if (!Array.isArray(data)) return null
  var out = []
  for (var i = 0; i < data.length && i < 200; i++) {
    var entry = data[i]
    if (!entry || typeof entry !== "object" || str(entry.id) === "") continue
    var name = str(entry.name).trim().slice(0, 120)
    var email = str(entry.email_address).trim().slice(0, 254)
    var words = (name || email).replace(/[^A-Za-z0-9 ]/g, " ").trim().split(/\s+/)
    out.push({
      id: str(entry.id), topicId: str(entry.topic_id), accountId: "",
      title: str(entry.subject).trim().slice(0, 300) || "(no subject)",
      excerpt: str(entry.summary).replace(/\s+/g, " ").trim().slice(0, 300),
      creator: name && email ? name + " · " + email : name || email, creatorName: name || email,
      initials: words.slice(0, 2).map(function(word) { return word.charAt(0).toUpperCase() }).join(""),
      unread: false, bubbledUp: false, timestampMs: 0, url: "", screener: true, collections: [], workflows: []
    })
  }
  return out
}

function jsonData(stdout) {
  try {
    var parsed = JSON.parse(str(stdout))
    return parsed && parsed.ok !== false ? parsed.data : null
  } catch (error) {
    return null
  }
}

// The envelope of a reply dry run: who it is from and to.
function replyEnvelope(stdout) {
  var data = jsonData(stdout)
  if (!data || typeof data !== "object") return null
  var from = data.from && typeof data.from === "object" ? str(data.from.email_address) : ""
  function list(value) {
    var out = []
    if (!Array.isArray(value)) return out
    for (var i = 0; i < value.length && i < 20; i++) out.push(str(typeof value[i] === "object" && value[i] ? value[i].email_address : value[i]))
    return out
  }
  return { from: from, to: list(data.to), cc: list(data.cc), subject: str(data.subject) }
}

// The first https address in a share answer: the link.
function shareUrl(stdout) {
  var data = jsonData(stdout)
  var found = ""
  function walk(value, depth) {
    if (found !== "" || depth > 4 || value === null || value === undefined) return
    if (typeof value === "string") {
      if (/^https:\/\/\S+$/.test(value) && value.length < 2048) found = value
      return
    }
    if (typeof value !== "object") return
    var preferred = ["url", "share_url", "link", "public_url"]
    for (var p = 0; p < preferred.length; p++) if (typeof value[preferred[p]] === "string") walk(value[preferred[p]], depth + 1)
    for (var key in value) walk(value[key], depth + 1)
  }
  walk(data, 0)
  return found
}

function createdId(stdout) {
  var data = jsonData(stdout)
  return data && data.id !== undefined && data.id !== null ? str(data.id) : ""
}

function parseCollections(stdout) {
  var data = jsonData(stdout)
  var out = []
  if (!Array.isArray(data)) return out
  for (var i = 0; i < data.length && i < 100; i++) {
    if (!data[i] || data[i].id === undefined) continue
    out.push({ id: str(data[i].id), name: str(data[i].name).slice(0, 80) })
  }
  return out
}

function parseWorkflowList(stdout) { return parseCollections(stdout) }

// A whole list for the menu and its settings: null when the answer is not a list, holds
// more than lookupListLimit (it would be cut), or has an entry without a usable id and
// name. A list with a hole in it must not count as complete.
var lookupListLimit = 1000
function parseLookupList(stdout) {
  var data = jsonData(stdout)
  if (!Array.isArray(data) || data.length > lookupListLimit) return null
  var out = []
  for (var i = 0; i < data.length; i++) {
    var entry = data[i]
    if (!entry || typeof entry !== "object") return null
    var id = entry.id
    if (typeof id === "number" ? !isFinite(id) : (typeof id !== "string" || id.trim() === "")) return null
    if (typeof entry.name !== "string" || entry.name.trim() === "") return null
    out.push({ id: str(id), name: entry.name.slice(0, 80) })
  }
  return out
}

function parseWorkflow(stdout) {
  var data = jsonData(stdout)
  if (!data || data.id === undefined) return null
  var stages = []
  var raw = Array.isArray(data.stages) ? data.stages : []
  for (var i = 0; i < raw.length && i < 20; i++) {
    if (raw[i] && raw[i].id !== undefined) stages.push({ id: str(raw[i].id), name: str(raw[i].name).slice(0, 40) })
  }
  return { id: str(data.id), name: str(data.name).slice(0, 60), stages: stages }
}

function parseContacts(stdout) {
  var data = jsonData(stdout)
  var out = []
  if (!Array.isArray(data)) return out
  for (var i = 0; i < data.length && i < 2000; i++) {
    var email = str(data[i] && data[i].email_address)
    if (email.indexOf("@") < 1) continue
    out.push({ name: str(data[i].name).slice(0, 80), email: email.slice(0, 254) })
  }
  return out
}

// Contacts whose name or address holds what was typed, best first.
function contactSuggestions(contacts, typed, limit) {
  var query = str(typed).trim().toLowerCase()
  if (query === "") return []
  var starts = [], contains = []
  for (var i = 0; i < (contacts || []).length; i++) {
    var c = contacts[i]
    var name = c.name.toLowerCase(), email = c.email.toLowerCase()
    if (email === query) continue
    if (name.indexOf(query) === 0 || email.indexOf(query) === 0) starts.push(c)
    else if (name.indexOf(query) > 0 || email.indexOf(query) > 0) contains.push(c)
  }
  return starts.concat(contains).slice(0, limit || 4)
}

function plausibleAddress(text) { return /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(str(text).trim()) }

// --- The date picker ----------------------------------------------------------------

// Six weeks from the Sunday on or before the 1st: [{ day: "YYYY-MM-DD", date, inMonth }].
function monthGrid(year, month) {
  var first = new Date(year, month, 1)
  var start = new Date(year, month, 1 - first.getDay())
  var cells = []
  for (var i = 0; i < 42; i++) {
    var date = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i)
    cells.push({ day: dayString(date), date: date.getDate(), inMonth: date.getMonth() === month })
  }
  return cells
}

function addDays(text, days) {
  var date = parseDay(text)
  if (!date) return str(text)
  return dayString(new Date(date.getFullYear(), date.getMonth(), date.getDate() + days))
}

function addMonths(text, months) {
  var date = parseDay(text)
  if (!date) return str(text)
  var target = new Date(date.getFullYear(), date.getMonth() + months, 1)
  var last = new Date(target.getFullYear(), target.getMonth() + 1, 0).getDate()
  return dayString(new Date(target.getFullYear(), target.getMonth(), Math.min(date.getDate(), last)))
}

function monthTitle(year, month) {
  return ["January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December"][month] + " " + year
}

// HEY bubbles a date up at 08:00 UTC, and today at 18:00 UTC: the local hour that is.
function bubbleLocalTime(day, today) {
  var date = parseDay(day)
  if (!date) return ""
  var hour = day === today ? 18 : 8
  var at = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate(), hour))
  var h = at.getHours()
  var suffix = h < 12 ? "AM" : "PM"
  var twelve = h % 12 === 0 ? 12 : h % 12
  var minutes = at.getMinutes()
  return twelve + (minutes ? ":" + (minutes < 10 ? "0" : "") + minutes : "") + " " + suffix
}

// Where HEY delivers a contact's email (`hey contact deliver --to`), by box: Set Aside and
// Reply Later are the Imbox's.
var deliveryTargets = { imbox: "imbox", asidebox: "imbox", laterbox: "imbox", feedbox: "feed", trailbox: "papertrail" }

// After a move to The Feed or Paper Trail (or out of them to the Imbox): the offer to send
// the sender's future email there too, or null. Not for your own address (User), a sender
// HEY gave no contact for, or a move that keeps it where their email goes already.
function deliveryOffer(item, tab, to) {
  if (!item || str(item.creatorId) === "" || str(item.creatorKind) === "User") return null
  var target = deliveryTargets[str(to)]
  var from = deliveryTargets[tabBox(tab)]
  if (!target || !from || target === from) return null
  if (target === "imbox" && str(to) !== "imbox") return null
  return { contactId: str(item.creatorId), address: str(item.creatorAddress), name: str(item.creator),
    accountId: str(item.accountId), to: target, from: from, toLabel: target === "imbox" ? "the Imbox" : boxLabels[str(to)] }
}

// Yes to that offer: HEY's per-contact setting. No undo: HEY cannot say what the setting
// was (the box the email sat in is no proof), and The Feed ends a bundle for good.
function deliveryPlan(offer) {
  if (!offer || !offer.contactId || !offer.to) return null
  var who = offer.address || offer.name || "them"
  return { running: "Sending email from " + who + " to " + offer.toLabel + "…",
    done: "Email from " + who + " now goes to " + offer.toLabel + " (change it back in HEY)",
    commands: [hey(["contact", "deliver", offer.contactId, "--to=" + offer.to])] }
}

// A settings chip clicked: the workflows, collections or labels left out of the menu after
// showing or hiding `name`. current: the names left out, or "all"; known: every name there
// is now. All of them left out becomes "all", so one made later starts left out too; while
// any is shown (or before there are any), a new one starts shown.
function toggledHidden(current, name, known) {
  var names = (known || []).map(str)
  var hidden
  if (current === "all") hidden = names.filter(function(entry) { return entry !== str(name) })
  else {
    var list = (current || []).map(str)
    hidden = list.indexOf(str(name)) >= 0 ? list.filter(function(entry) { return entry !== str(name) }) : list.concat([str(name)])
  }
  if (names.length > 0 && names.every(function(entry) { return hidden.indexOf(entry) >= 0 })) return "all"
  return hidden
}

if (typeof module !== "undefined") {
  module.exports = {
    toggledHidden: toggledHidden,
    withoutChoices: withoutChoices,
    matchesFilter: matchesFilter,
    menuSettings: menuSettings,
    menuSettingsCount: menuSettingsCount,
    deliveryOffer: deliveryOffer,
    deliveryPlan: deliveryPlan,
    readerButtons: readerButtons,
    parseScreener: parseScreener,
    tabBox: tabBox,
    boxLabels: boxLabels,
    shortcutFor: shortcutFor,
    primaryAction: primaryAction,
    menuEntries: menuEntries,
    cursorStops: cursorStops,
    moveCursor: moveCursor,
    firstStopInSection: firstStopInSection,
    actionPlan: actionPlan,
    replyCommand: replyCommand,
    replyPreviewCommand: replyPreviewCommand,
    forwardCommand: forwardCommand,
    shareCommand: shareCommand,
    unshareCommand: unshareCommand,
    collectionCreateCommand: collectionCreateCommand,
    withFlags: withFlags,
    replyEnvelope: replyEnvelope,
    shareUrl: shareUrl,
    createdId: createdId,
    parseCollections: parseCollections,
    parseWorkflowList: parseWorkflowList,
    parseLookupList: parseLookupList,
    lookupListLimit: lookupListLimit,
    parseWorkflow: parseWorkflow,
    parseContacts: parseContacts,
    contactSuggestions: contactSuggestions,
    plausibleAddress: plausibleAddress,
    monthGrid: monthGrid,
    addDays: addDays,
    addMonths: addMonths,
    monthTitle: monthTitle,
    dayString: dayString,
    shortDate: shortDate,
    bubbleLocalTime: bubbleLocalTime
  }
}
