// The row menu (RowMenu.js) and the live line (LiveFacts.js).
const test = require("node:test")
const assert = require("node:assert/strict")

const RowMenu = require("../src/RowMenu.js")
const LiveFacts = require("../src/LiveFacts.js")

const item = (extra = {}) => Object.assign({
  id: "7", topicId: "70", accountId: "", title: "Ferry", unread: true,
  collections: [], workflows: [], creator: "Coastal Ferries"
}, extra)

const lookups = {
  collections: [{ id: "501", name: "Road Trips" }, { id: "5", name: "School" }],
  workflows: [{ id: "601", name: "Action", stages: [{ id: "1", name: "Acknowledge" }, { id: "2", name: "Close" }] }]
}

function labels(entries) {
  const out = []
  for (const entry of entries) {
    if (entry.heading !== undefined) out.push("# " + entry.heading)
    else if (entry.chips) out.push((entry.label ? entry.label + ": " : "") + entry.chips.map(c => (c.checked ? "✓" : "") + c.label).join(" | "))
    else out.push(entry.label)
  }
  return out
}

test("the Imbox menu offers reply first and every box but the Imbox", () => {
  const menu = labels(RowMenu.menuEntries(item(), "unread", lookups))
  assert.equal(menu[0], "Reply… | Forward… | Mark seen")
  assert.equal(RowMenu.menuEntries(item(), "unread", lookups)[0].big, true)
  assert.ok(menu.includes("Set Aside | Reply Later | The Feed | Paper Trail"))
  assert.ok(menu.includes("Tomorrow | Weekend | Next week | Pick a date…"))
  assert.ok(menu.includes("Action: Acknowledge | Close"))
  assert.ok(menu.includes("Road Trips | School | New…"))
  assert.ok(menu.includes("Seen | Ignore | Spam | Trash"))
  assert.ok(menu.includes("Copy share link | Rename… | Add note…"))
  assert.equal(labels(RowMenu.menuEntries(item({ unread: false }), "previous", lookups))[0], "Reply… | Forward… | Mark unseen")
})

test("each kept box leads with its own way out", () => {
  const aside = labels(RowMenu.menuEntries(item(), "aside", lookups))
  assert.equal(aside[0], "Done | Reply… | Forward…")
  assert.equal(RowMenu.menuEntries(item(), "aside", lookups)[0].chips[0].tip, "Remove from Set Aside")
  assert.ok(aside.includes("Reply Later | The Feed | Paper Trail"))
  assert.ok(!aside.includes("Mark seen"))
  const later = labels(RowMenu.menuEntries(item(), "later", lookups))
  assert.equal(later[0], "Reply… | Done | Forward…")
  assert.ok(later.includes("Set Aside | The Feed | Paper Trail"))
  const bubble = labels(RowMenu.menuEntries(item(), "bubble", lookups))
  assert.equal(bubble[0], "Pop | Date… | Reply… | Forward…")
  assert.ok(!bubble.includes("# Bubble up"))
})

test("collections and workflow stages the thread is in are checked, and can be undone", () => {
  const inBoth = item({ collections: [{ id: "501" }], workflows: [{ id: "601", stageId: "2" }] })
  const menu = labels(RowMenu.menuEntries(inBoth, "unread", lookups))
  assert.ok(menu.includes("✓Road Trips | School | New…"))
  assert.ok(menu.includes("Action: Acknowledge | ✓Close | Remove"))
  assert.deepEqual(RowMenu.menuEntries(null, "unread", lookups), [])
  assert.ok(labels(RowMenu.menuEntries(item(), "unread", {})).includes("New…"))
})

test("cursor moves by row and by choice, and jumps to a section", () => {
  const entries = RowMenu.menuEntries(item(), "unread", lookups)
  const first = RowMenu.firstStopInSection(entries, "")
  assert.deepEqual(first, { entry: 0, chip: 0 })
  // Across the big first row, then down to the next row.
  assert.deepEqual(RowMenu.moveCursor(entries, 0, 0, 1, 0), { entry: 0, chip: 1 })
  const down = RowMenu.moveCursor(entries, 0, 0, 0, 1)
  assert.equal(down.entry > 0, true)
  const move = RowMenu.firstStopInSection(entries, "move")
  assert.equal(entries[move.entry].section, "move")
  assert.equal(move.chip, 0)
  assert.deepEqual(RowMenu.moveCursor(entries, move.entry, 0, 1, 0), { entry: move.entry, chip: 1 })
  // Left at the first choice stays put.
  assert.deepEqual(RowMenu.moveCursor(entries, move.entry, 0, -1, 0), { entry: move.entry, chip: 0 })
  // Up from the top stays at the top; an unknown spot goes to the first stop.
  assert.deepEqual(RowMenu.moveCursor(entries, 0, 0, 0, -1), first)
  assert.deepEqual(RowMenu.moveCursor(entries, 99, 0, 0, 1), first)
  assert.deepEqual(RowMenu.moveCursor(entries, 0, 0, 0, 0), first)
  assert.deepEqual(RowMenu.moveCursor([], 0, 0, 0, 1), { entry: -1, chip: -1 })
  assert.deepEqual(RowMenu.firstStopInSection([], "move"), { entry: -1, chip: -1 })
})

test("row keys leave the panel's own keys alone", () => {
  for (const taken of ["r", "u", "p", "a", "y", "b", "s", "n", "j", "k", "h", "l", "x"]) {
    assert.equal(RowMenu.shortcutFor(taken), null, taken)
  }
  assert.deepEqual(RowMenu.shortcutFor("R"), { kind: "reply" })
  assert.deepEqual(RowMenu.shortcutFor("v"), { kind: "menu", section: "move" })
  assert.deepEqual(RowMenu.primaryAction(item(), "aside"), { kind: "leaveBox" })
  assert.deepEqual(RowMenu.primaryAction(item(), "bubble"), { kind: "pop" })
  assert.deepEqual(RowMenu.primaryAction(item({ unread: false }), "unread"), { kind: "unseen" })
  assert.deepEqual(RowMenu.primaryAction(item(), "previous"), { kind: "seen" })
})

test("moves and their undo put the thread back where it was, unseen if it was", () => {
  const plan = RowMenu.actionPlan({ kind: "move", to: "feedbox" }, item(), "aside")
  assert.deepEqual(plan.commands, [["hey", "move", "7", "--to=feedbox"]])
  assert.deepEqual(plan.undo.commands, [["hey", "move", "7", "--to=asidebox"], ["hey", "unseen", "7"]])
  assert.equal(plan.drop, true)
  const fromBubble = RowMenu.actionPlan({ kind: "move", to: "laterbox" }, item({ unread: false }), "bubble")
  assert.deepEqual(fromBubble.undo.commands, [["hey", "move", "7", "--to=imbox"], ["hey", "bubble", "up", "7", "--now"]])
  assert.equal(RowMenu.actionPlan({ kind: "move", to: "asidebox" }, item(), "aside"), null)
  assert.equal(RowMenu.actionPlan({ kind: "move", to: "spam" }, item(), "unread"), null)
  assert.equal(RowMenu.actionPlan({ kind: "leaveBox" }, item(), "unread"), null)
  const leave = RowMenu.actionPlan({ kind: "leaveBox" }, item(), "later")
  assert.equal(leave.done, "Out of Reply Later")
  assert.deepEqual(leave.commands, [["hey", "move", "7", "--to=imbox"]])
})

test("seen, bubble, pop, ignore, spam and trash plans", () => {
  assert.deepEqual(RowMenu.actionPlan({ kind: "seen" }, item(), "unread").undo.commands, [["hey", "unseen", "7"]])
  assert.equal(RowMenu.actionPlan({ kind: "unseen" }, item(), "unread").unread, true)
  const bubble = RowMenu.actionPlan({ kind: "bubble", when: "2027-06-20" }, item({ unread: false }), "aside")
  assert.deepEqual(bubble.commands, [["hey", "bubble", "up", "7", "--on=2027-06-20"]])
  assert.deepEqual(bubble.undo.commands, [["hey", "bubble", "pop", "7"], ["hey", "move", "7", "--to=asidebox"]])
  assert.equal(bubble.done, "Bubbles up Sun, Jun 20")
  for (const when of ["tomorrow", "weekend", "next-week"]) {
    assert.ok(RowMenu.actionPlan({ kind: "bubble", when }, item(), "unread").commands[0].length === 5)
  }
  assert.equal(RowMenu.actionPlan({ kind: "bubble", when: "someday" }, item(), "unread"), null)
  assert.equal(RowMenu.actionPlan({ kind: "pop" }, item(), "bubble").drop, true)
  assert.deepEqual(RowMenu.actionPlan({ kind: "ignore" }, item(), "unread").undo.commands, [["hey", "stop-ignoring", "7"]])
  assert.equal(RowMenu.actionPlan({ kind: "spam" }, item(), "unread").undo, null)
  assert.deepEqual(RowMenu.actionPlan({ kind: "trash" }, item(), "unread").undo.commands, [["hey", "restore", "70"], ["hey", "unseen", "7"]])
  assert.equal(RowMenu.actionPlan({ kind: "trash" }, item({ topicId: "" }), "unread"), null)
  assert.equal(RowMenu.actionPlan({ kind: "nothing" }, item(), "unread"), null)
  assert.equal(RowMenu.actionPlan(null, item(), "unread"), null)
})

test("workflow, collection, rename and note plans use the thread", () => {
  const add = RowMenu.actionPlan({ kind: "workflow", workflowId: "601", workflowName: "Action", stageId: "1", stageName: "Acknowledge" }, item(), "unread")
  assert.deepEqual(add.commands, [["hey", "workflow", "add", "70", "--to=601", "--stage=1"]])
  assert.deepEqual(add.undo.commands, [["hey", "workflow", "remove", "70", "--from=601"]])
  const inFlow = item({ workflows: [{ id: "601", stageId: "2" }] })
  const move = RowMenu.actionPlan({ kind: "workflow", workflowId: "601", workflowName: "Action", stageId: "1", stageName: "Acknowledge" }, inFlow, "unread")
  assert.deepEqual(move.commands, [["hey", "workflow", "move", "70", "--workflow=601", "--to=1"]])
  assert.deepEqual(move.undo.commands, [["hey", "workflow", "move", "70", "--workflow=601", "--to=2"]])
  assert.equal(RowMenu.actionPlan({ kind: "workflow", workflowId: "601", stageId: "2" }, inFlow, "unread"), null)
  const unknownStage = RowMenu.actionPlan({ kind: "workflow", workflowId: "601", workflowName: "Action", stageId: "1" }, item({ workflows: [{ id: "601", stageId: "" }] }), "unread")
  assert.equal(unknownStage.undo, null)
  const remove = RowMenu.actionPlan({ kind: "workflowRemove", workflowId: "601", workflowName: "Action" }, inFlow, "unread")
  assert.deepEqual(remove.undo.commands, [["hey", "workflow", "add", "70", "--to=601", "--stage=2"]])
  assert.equal(RowMenu.actionPlan({ kind: "workflowRemove", workflowId: "601", workflowName: "Action" }, item(), "unread").undo, null)
  assert.equal(RowMenu.actionPlan({ kind: "workflow", workflowId: "", stageId: "1" }, item(), "unread"), null)
  assert.equal(RowMenu.actionPlan({ kind: "workflowRemove", workflowId: "1" }, item({ topicId: "" }), "unread"), null)

  const inTrip = RowMenu.actionPlan({ kind: "collectionAdd", collectionId: "501", collectionName: "Road Trips" }, item(), "unread")
  assert.deepEqual(inTrip.commands, [["hey", "collection", "add", "70", "--to=501"]])
  const outTrip = RowMenu.actionPlan({ kind: "collectionRemove", collectionId: "501", collectionName: "Road Trips" }, item(), "unread")
  assert.deepEqual(outTrip.undo.commands, [["hey", "collection", "add", "70", "--to=501"]])
  assert.equal(RowMenu.actionPlan({ kind: "collectionAdd", collectionId: "1" }, item({ topicId: "" }), "unread"), null)
  assert.equal(RowMenu.actionPlan({ kind: "collectionRemove", collectionId: "1" }, item({ topicId: "" }), "unread"), null)

  const rename = RowMenu.actionPlan({ kind: "rename" }, item(), "unread", { text: "  Ferry   to Newfoundland " })
  assert.deepEqual(rename.commands, [["hey", "thread", "update", "70", "--name=Ferry to Newfoundland"]])
  assert.deepEqual(rename.undo.commands, [["hey", "thread", "update", "70", "--name=Ferry"]])
  assert.equal(RowMenu.actionPlan({ kind: "rename" }, item(), "unread", { text: "Ferry" }), null)
  assert.equal(RowMenu.actionPlan({ kind: "rename" }, item({ title: "" }), "unread", { text: "X" }).undo, null)
  assert.deepEqual(RowMenu.actionPlan({ kind: "note" }, item(), "unread", { text: "-pack passports" }).commands,
    [["hey", "thread", "comment", "70", "--message=-pack passports"]])
  assert.equal(RowMenu.actionPlan({ kind: "note" }, item(), "unread", { text: " " }), null)
})

test("reply, forward, share and collection commands, and HEY's answers", () => {
  assert.deepEqual(RowMenu.replyCommand("70", "Hi"), ["hey", "reply", "70", "--message=Hi"])
  assert.deepEqual(RowMenu.replyPreviewCommand("70"), ["hey", "reply", "70", "--dry-run"])
  assert.deepEqual(RowMenu.forwardCommand("70", "a@b.co", ""), ["hey", "forward", "70", "--to=a@b.co"])
  assert.deepEqual(RowMenu.shareCommand("70"), ["hey", "share", "70"])
  assert.deepEqual(RowMenu.unshareCommand("70"), ["hey", "unshare", "70"])
  assert.deepEqual(RowMenu.withFlags(RowMenu.collectionCreateCommand("-x"), ["--json"]), ["hey", "collection", "create", "--json", "--", "-x"])
  assert.deepEqual(RowMenu.withFlags(["hey", "seen", "7"], ["--json"]), ["hey", "seen", "7", "--json"])

  const envelope = RowMenu.replyEnvelope(JSON.stringify({ ok: true, data: { from: { email_address: "k@x.co" }, to: ["s@x.co"], cc: [{ email_address: "c@x.co" }], subject: "Re: Hi" } }))
  assert.deepEqual(envelope, { from: "k@x.co", to: ["s@x.co"], cc: ["c@x.co"], subject: "Re: Hi" })
  assert.equal(RowMenu.replyEnvelope("not json"), null)
  assert.equal(RowMenu.replyEnvelope(JSON.stringify({ ok: false, error: "x" })), null)
  assert.deepEqual(RowMenu.replyEnvelope(JSON.stringify({ ok: true, data: {} })).to, [])

  assert.equal(RowMenu.shareUrl(JSON.stringify({ ok: true, data: { share_url: "https://hey.link/a" } })), "https://hey.link/a")
  assert.equal(RowMenu.shareUrl(JSON.stringify({ ok: true, data: { thread: { link: { href: "https://x.y/z" } } } })), "https://x.y/z")
  assert.equal(RowMenu.shareUrl(JSON.stringify({ ok: true, data: { url: "javascript:alert(1)" } })), "")
  assert.equal(RowMenu.createdId(JSON.stringify({ ok: true, data: { id: 5 } })), "5")
  assert.equal(RowMenu.createdId("{}"), "")

  assert.deepEqual(RowMenu.parseCollections(JSON.stringify({ ok: true, data: [{ id: 1, name: "A" }, { name: "no id" }] })), [{ id: "1", name: "A" }])
  assert.deepEqual(RowMenu.parseCollections(JSON.stringify({ ok: true, data: {} })), [])
  assert.deepEqual(RowMenu.parseWorkflowList(JSON.stringify({ ok: true, data: [{ id: 2, name: "W" }] })), [{ id: "2", name: "W" }])
  assert.deepEqual(RowMenu.parseWorkflow(JSON.stringify({ ok: true, data: { id: 2, name: "W", stages: [{ id: 3, name: "S" }, {}] } })),
    { id: "2", name: "W", stages: [{ id: "3", name: "S" }] })
  assert.equal(RowMenu.parseWorkflow(JSON.stringify({ ok: true, data: {} })), null)

  const contacts = RowMenu.parseContacts(JSON.stringify({ ok: true, data: [
    { name: "Priya Patel", email_address: "sarah@example.com" },
    { name: "Bob Sarah", email_address: "bob@example.com" },
    { name: "Nobody", email_address: "not-an-address" }
  ] }))
  assert.equal(contacts.length, 2)
  assert.deepEqual(RowMenu.contactSuggestions(contacts, "sar").map(c => c.email), ["sarah@example.com", "bob@example.com"])
  assert.deepEqual(RowMenu.contactSuggestions(contacts, "sarah@example.com"), [])
  assert.deepEqual(RowMenu.contactSuggestions(contacts, ""), [])
  assert.deepEqual(RowMenu.parseContacts("x"), [])
  assert.equal(RowMenu.plausibleAddress("sarah@example.com"), true)
  assert.equal(RowMenu.plausibleAddress("sarah"), false)
})

test("the date picker's month and HEY's bubble hour", () => {
  const grid = RowMenu.monthGrid(2027, 5)
  assert.equal(grid.length, 42)
  assert.equal(grid[0].day, "2027-05-30")
  assert.equal(grid[2].day, "2027-06-01")
  assert.equal(grid[2].inMonth, true)
  assert.equal(RowMenu.addDays("2027-06-30", 1), "2027-07-01")
  assert.equal(RowMenu.addMonths("2027-01-31", 1), "2027-02-28")
  assert.equal(RowMenu.addDays("nope", 1), "nope")
  assert.equal(RowMenu.addMonths("nope", 1), "nope")
  assert.equal(RowMenu.monthTitle(2027, 5), "June 2027")
  assert.equal(RowMenu.shortDate("2027-06-25"), "Fri, Jun 25")
  assert.equal(RowMenu.shortDate("soon"), "soon")
  assert.equal(RowMenu.dayString(new Date(2027, 0, 5)), "2027-01-05")
  // 08:00 UTC another day, 18:00 UTC today, in this machine's zone.
  const at8 = new Date(Date.UTC(2027, 0, 5, 8))
  assert.match(RowMenu.bubbleLocalTime("2027-01-05", "2026-12-17"), new RegExp("^" + ((at8.getHours() % 12) || 12) + "(:\\d\\d)? (AM|PM)$"))
  assert.match(RowMenu.bubbleLocalTime("2027-01-05", "2027-01-05"), /PM$/)
  assert.equal(RowMenu.bubbleLocalTime("bad", "2027-01-05"), "")
})

test("the live line says what is in each box", () => {
  const now = Date.UTC(2026, 11, 17, 18)
  const mk = (creator, hours, unread, accountName) => ({ creator, timestampMs: now - hours * 3600e3, unread, accountName })
  const lines = LiveFacts.liveFacts({
    imbox: [mk("Priya Patel", 2, true, "HEY"), mk("Trailside Stays", 30, false, "HEY"), mk("Trailside Stays", 40, true, "Work"), mk("Trailside Stays", 50, false, "Work")],
    aside: [mk("Autodesk", 24 * 30, false)],
    later: [mk("Lauren", 24 * 3, false), mk("Ann", 1, false)],
    bubble: [mk("X", 1, false)],
    feed: [mk("NYT", 1, false), mk("NYT", 48, false)],
    trail: [mk("Chase", 30, false)],
    screener: 6,
    nowMs: now
  })
  assert.deepEqual(lines, [
    "2 new emails in the Imbox",
    "Latest: Priya Patel, 2 h ago",
    "6 senders waiting in the Screener",
    "2 to reply to, oldest 3 days ago",
    "1 set aside, oldest 4 weeks ago",
    "1 bubbled up",
    "1 in The Feed today",
    "1 in the Paper Trail this week",
    "Most mail this week: Trailside Stays (3)",
    "HEY: 1 new",
    "Work: 1 new"
  ])
  assert.deepEqual(LiveFacts.liveFacts({ imbox: [], nowMs: now }), ["Imbox: all caught up"])
  // A full read counts as "or more".
  const full = Array.from({ length: 3 }, () => mk("Chase", 1, false))
  assert.ok(LiveFacts.liveFacts({ trail: full, readLimit: 3, nowMs: now }).includes("3+ in the Paper Trail this week"))
  assert.deepEqual(LiveFacts.liveFacts(), ["Imbox: all caught up"])
  assert.equal(LiveFacts.ago(now - 20 * 1000, now), "just now")
  assert.equal(LiveFacts.ago(now - 5 * 60000, now), "5 min ago")
  assert.equal(LiveFacts.ago(now - 24 * 3600e3, now), "1 day ago")
  assert.equal(LiveFacts.ago(0, now), "")
})

test("rows carry their thread, collections and workflows, whatever shape HEY uses", () => {
  const Model = require("../src/Model.js")
  const parsed = Model.parseNotifications(JSON.stringify({ ok: true, data: { postings: [{
    id: 5, topic_id: 77, name: "Ferry", app_url: "https://app.hey.com/topics/77",
    collections: [{ id: 501, name: "Road Trips" }, null, { name: "no id" }],
    workflows: [{ workflow_id: 1, stage_id: 2 }, { workflow: { id: 3 }, stage: { id: 4 } },
      { id: 5, workflow_stage: { id: 6 } }, { id: 7, workflow_stage_id: 8 }, { id: 9, stage_id: null }, {}, null]
  }] } }), 10, [])
  const row = parsed.items[0]
  assert.equal(row.topicId, "77")
  assert.deepEqual(row.collections, [{ id: "501", name: "Road Trips" }])
  assert.deepEqual(row.workflows, [
    { id: "1", stageId: "2" }, { id: "3", stageId: "4" }, { id: "5", stageId: "6" }, { id: "7", stageId: "8" }, { id: "9", stageId: "" }
  ])
  assert.deepEqual(Model.postingWorkflows("nope"), [])
})

test("Open in leaves the panel; T opens the terminal app", () => {
  assert.deepEqual(RowMenu.shortcutFor("t"), { kind: "open", via: "tui" })
  const entries = RowMenu.menuEntries(item(), "unread", {})
  const open = entries[entries.findIndex(e => e.heading === "Open in") + 1]
  assert.deepEqual(open.chips.map(c => c.label), ["HEY app", "Terminal", "Browser"])
  assert.ok(!entries.some(e => e.chips && e.chips.some(c => c.action.kind === "read")))
})

test("Bubble up offers days, not now", () => {
  const entries = RowMenu.menuEntries(item(), "unread", {})
  const bubble = entries[entries.findIndex(e => e.heading === "Bubble up") + 1]
  assert.deepEqual(bubble.chips.map(c => c.label), ["Tomorrow", "Weekend", "Next week", "Pick a date…"])
  assert.equal(RowMenu.actionPlan({ kind: "bubble", when: "now" }, item(), "unread"), null)
})

test("The Feed and Paper Trail tabs move from, and undo back to, their own box", () => {
  const moves = RowMenu.menuEntries(item(), "feed", {}).find(e => e.section === "move" && e.chips)
  assert.equal(moves.chips.some(c => c.action.to === "feedbox"), false)
  assert.equal(moves.chips.some(c => c.action.to === "trailbox"), true)
  const plan = RowMenu.actionPlan({ kind: "move", to: "imbox" }, item({ unread: false }), "trail")
  assert.deepEqual(plan.undo.commands[0], ["hey", "move", "7", "--to=trailbox"])
})

test("The reader's buttons: Set Aside and Reply Later move there, or out of their own tab", () => {
  const labels = RowMenu.readerButtons("unread").map(b => b.label)
  assert.deepEqual(labels, ["Reply", "Forward", "Set Aside", "Reply Later", "More…"])
  const unread = RowMenu.readerButtons("unread")
  assert.deepEqual(unread[2].action, { kind: "move", to: "asidebox" })
  assert.equal(unread[2].checked, false)
  const aside = RowMenu.readerButtons("aside")
  assert.deepEqual(aside[2].action, { kind: "leaveBox" })
  assert.equal(aside[2].checked, true)
  assert.deepEqual(aside[3].action, { kind: "move", to: "laterbox" })
  assert.equal(RowMenu.readerButtons("later")[3].checked, true)
  assert.deepEqual(RowMenu.readerButtons()[4].action, { kind: "menu" })
  // Every button's move is one the plans accept in that tab.
  for (const tab of ["unread", "previous", "aside", "later", "bubble", "feed", "trail"]) {
    for (const button of RowMenu.readerButtons(tab).slice(2, 4)) {
      assert.notEqual(RowMenu.actionPlan(button.action, item(), tab), null, tab + " " + button.label)
    }
  }
})

test("The menu from the reader leaves out the big first choices", () => {
  for (const tab of ["unread", "aside", "later", "bubble"]) {
    assert.equal(RowMenu.menuEntries(item(), tab, {})[0].big, true)
    const fromReader = RowMenu.menuEntries(item(), tab, {}, true)
    assert.ok(!fromReader.some(e => e.big), tab)
    assert.equal(fromReader[0].heading, "Open in")
  }
})

// The Screener tab.
test("parseScreener turns waiting senders into rows keyed by clearance", () => {
  const rows = RowMenu.parseScreener(JSON.stringify({ ok: true, data: [
    { id: 4100, name: "OKAFOR, DANA", email_address: "n@example.org", subject: "Spring Concert",
      summary: "Good  afternoon,\neveryone", topic_id: 4200 },
    { id: 5, name: "", email_address: "offers@example.com", subject: "", summary: "", topic_id: 6 },
    { name: "no id" }
  ] }))
  assert.equal(rows.length, 2)
  assert.equal(rows[0].id, "4100")
  assert.equal(rows[0].topicId, "4200")
  assert.equal(rows[0].creator, "OKAFOR, DANA · n@example.org")
  assert.equal(rows[0].creatorName, "OKAFOR, DANA")
  assert.equal(rows[0].initials, "OD")
  assert.equal(rows[0].excerpt, "Good afternoon, everyone")
  assert.equal(rows[0].screener, true)
  assert.equal(rows[1].title, "(no subject)")
  assert.equal(rows[1].creator, "offers@example.com")
  assert.equal(RowMenu.parseScreener("not json"), null)
  assert.equal(RowMenu.parseScreener(JSON.stringify({ ok: true, data: { pending_count: 2 } })), null)
})

test("the Screener reader screens a sender in to a box or out", () => {
  const sender = item({ id: "2138", topicId: "2224", creatorName: "Dana", screener: true })
  assert.deepEqual(RowMenu.readerButtons("screener").map(b => b.label), ["Imbox", "The Feed", "Paper Trail", "Screen out"])
  const imbox = RowMenu.actionPlan({ kind: "screenIn", to: "imbox" }, sender, "screener")
  assert.deepEqual(imbox.commands, [["hey", "screener", "approve", "2138"]])
  assert.equal(imbox.drop, true)
  assert.equal(imbox.screener, true)
  assert.equal(imbox.undo, null)
  assert.deepEqual(RowMenu.actionPlan({ kind: "screenIn", to: "feedbox" }, sender, "screener").commands,
    [["hey", "screener", "approve", "2138", "--box=The Feed"]])
  assert.deepEqual(RowMenu.actionPlan({ kind: "screenIn", to: "trailbox" }, sender, "screener").commands,
    [["hey", "screener", "approve", "2138", "--box=Paper Trail"]])
  assert.equal(RowMenu.actionPlan({ kind: "screenIn", to: "asidebox" }, sender, "screener"), null)
  const out = RowMenu.actionPlan({ kind: "screenOut" }, sender, "screener")
  assert.deepEqual(out.commands, [["hey", "screener", "deny", "2138"]])
  assert.equal(out.done, "Screened out: Dana")
})

test("Move or mark: the boxes, then seen (or unseen), ignore, spam and trash, those two marked danger", () => {
  const entries = RowMenu.menuEntries(item({ unread: false }), "previous", {})
  const start = entries.findIndex(e => e.heading === "Move or mark")
  const [boxes, mark] = entries.slice(start + 1, start + 3)
  assert.deepEqual(boxes.chips.map(c => c.label), ["Set Aside", "Reply Later", "The Feed", "Paper Trail"])
  assert.deepEqual(mark.chips.map(c => c.label), ["Unseen", "Ignore", "Spam", "Trash"])
  assert.deepEqual(mark.chips.map(c => c.danger === true), [false, false, true, true])
  assert.deepEqual(mark.chips[0].action, { kind: "unseen" })
  // No side labels; collections follow under their own heading.
  assert.ok(boxes.label === undefined && mark.label === undefined)
  assert.equal(entries[start + 3].heading, "Collection")
})

test("labels: their own section once there are some, checked from the email's folders, undoable", () => {
  const withLabels = Object.assign({ labels: [{ id: "415", name: "Receipts" }, { id: "416", name: "Kids" }] }, lookups)
  const labeled = item({ labels: [{ id: "416" }] })
  const menu = labels(RowMenu.menuEntries(labeled, "unread", withLabels))
  assert.ok(menu.includes("Receipts | ✓Kids"))
  assert.ok(!labels(RowMenu.menuEntries(item(), "unread", lookups)).includes("# Label"))
  assert.ok(!labels(RowMenu.menuEntries(labeled, "unread", withLabels, false, { labels: ["Receipts", "Kids"] }))
    .includes("# Label"))
  const add = RowMenu.actionPlan({ kind: "labelAdd", labelId: "415", labelName: "Receipts" }, item(), "unread")
  assert.deepEqual(add.commands, [["hey", "label", "add", "7", "--to=415"]])
  assert.deepEqual(add.undo.commands, [["hey", "label", "remove", "7", "--from=415"]])
  const remove = RowMenu.actionPlan({ kind: "labelRemove", labelId: "416", labelName: "Kids" }, labeled, "unread")
  assert.deepEqual(remove.commands, [["hey", "label", "remove", "7", "--from=416"]])
  assert.equal(RowMenu.actionPlan({ kind: "labelAdd" }, item(), "unread"), null)
})

test("the settings leave workflows and collections out of the menu, a whole section when all of it is", () => {
  const all = labels(RowMenu.menuEntries(item(), "unread", lookups))
  assert.ok(all.includes("# Workflow"))
  const none = labels(RowMenu.menuEntries(item(), "unread", lookups, false,
    { workflows: ["Action"], collections: ["Road Trips", "School"] }))
  assert.ok(!none.includes("# Workflow"))
  // Every collection left out: New… alone keeps the section, until it is left out too.
  assert.deepEqual(none.slice(none.indexOf("# Collection"), none.indexOf("# Collection") + 2), ["# Collection", "New…"])
  const gone = labels(RowMenu.menuEntries(item(), "unread", lookups, false,
    { collections: "all", choices: ["collection.new"] }))
  assert.ok(!gone.includes("# Collection"))
  const some = labels(RowMenu.menuEntries(item(), "unread", lookups, false, { collections: ["School"] }))
  assert.ok(some.includes("Road Trips | New…"))
  // No collections at all: New… still offers the first.
  assert.ok(labels(RowMenu.menuEntries(item(), "unread", {})).includes("New…"))
})

test("hiding every one of a kind leaves later ones out too; while any shows, new ones show", () => {
  const known = ["Kids", "Receipts"]
  // The first one hidden: a list.
  assert.deepEqual(RowMenu.toggledHidden([], "Kids", known), ["Kids"])
  // The last one hidden: "all", so a label made later starts hidden.
  assert.equal(RowMenu.toggledHidden(["Kids"], "Receipts", known), "all")
  const later = item({ labels: [] })
  const withNew = { labels: [{ id: "1", name: "Kids" }, { id: "2", name: "Receipts" }, { id: "3", name: "Taxes" }] }
  assert.ok(!labels(RowMenu.menuEntries(later, "unread", withNew, false, { labels: "all" })).includes("# Label"))
  // One shown again from "all": the rest stay hidden as a list, so new ones show.
  assert.deepEqual(RowMenu.toggledHidden("all", "Kids", known), ["Receipts"])
  assert.ok(labels(RowMenu.menuEntries(later, "unread", withNew, false, { labels: ["Receipts"] })).includes("Kids | Taxes"))
  // Before there are any, nothing is "all".
  assert.deepEqual(RowMenu.toggledHidden([], "Kids", []), ["Kids"])
})

test("the facts line can hold one fact still: the new count, or who wrote last", () => {
  const now = Date.UTC(2026, 11, 17, 18)
  const imbox = [{ creator: "Sam", timestampMs: now - 3600e3, unread: true }]
  assert.equal(LiveFacts.imboxFact({ imbox }), "1 new email in the Imbox")
  assert.equal(LiveFacts.imboxFact({ imbox: [] }), "Imbox: all caught up")
  assert.equal(LiveFacts.latestFact({ imbox, nowMs: now }), "Latest: Sam, 1 h ago")
  assert.equal(LiveFacts.latestFact({ imbox: [] }), "")
  assert.deepEqual(LiveFacts.liveFacts({ imbox, nowMs: now }).slice(0, 2), ["1 new email in the Imbox", "Latest: Sam, 1 h ago"])
})

test("the settings can leave out any fixed choice; an emptied row and its heading go", () => {
  const menu = labels(RowMenu.menuEntries(item(), "unread", lookups, false,
    { choices: ["open.app", "open.tui", "open.browser", "thread.rename", "mark.spam"] }))
  assert.ok(!menu.includes("# Open in"))
  assert.ok(menu.includes("Seen | Ignore | Trash"))
  assert.equal(menu[menu.length - 1], "Copy share link | Add note…")
  // The big first row is not one of them.
  assert.equal(menu[0], "Reply… | Forward… | Mark seen")
})

test("the settings' copy of the menu: every chip a switch, with the named ones by setting", () => {
  const sections = RowMenu.menuSettings({ workflows: ["Action"], collections: ["Road Trips"], labels: [] },
    { choices: ["thread.note"], collections: "all" })
  assert.deepEqual(sections.map(s => s.title), ["Open in", "Move or mark", "Collection", "Label", "Bubble up", "Workflow", "Thread"])
  const collection = sections[2].rows[0]
  assert.deepEqual(collection.map(c => [c.label, c.key, c.shown]), [["Road Trips", "hiddenMenuCollections", false], ["New…", "hiddenMenuChoices", true]])
  assert.equal(sections[6].rows[0][2].shown, false)
  assert.equal(sections[1].rows[1][2].danger, true)
  assert.deepEqual(RowMenu.menuSettingsCount(sections), { on: 20, all: 22 })
})

test("past eight, a label row shows the checked ones first and +N more…, which opens all with a filter", () => {
  const many = { labels: Array.from({ length: 12 }, (_, i) => ({ id: String(i + 1), name: "Probe " + (i + 1) })) }
  const it = item({ labels: [{ id: "11", name: "Probe 11" }] })
  const folded = RowMenu.menuEntries(it, "unread", many).find(e => e.section === "label" && e.chips)
  assert.equal(folded.chips.length, 9)
  assert.equal(folded.chips[0].label, "Probe 11")
  assert.deepEqual(folded.chips[8].action, { kind: "moreChips", section: "label" })
  assert.equal(folded.chips[8].label, "+4 more…")
  const opened = RowMenu.menuEntries(it, "unread", many, false, {}, { label: true }).find(e => e.section === "label" && e.chips)
  assert.equal(opened.chips.length, 12)
  assert.equal(opened.filter, "label")
  assert.ok(RowMenu.matchesFilter({ label: "Probe 11" }, "be 1"))
  assert.ok(!RowMenu.matchesFilter({ label: "Probe 2" }, "11"))
  assert.ok(RowMenu.matchesFilter({ label: "New…", choice: "collection.new" }, "zzz"))
})

test("a move to The Feed or Paper Trail offers to send the sender's email there from now on", () => {
  const from = item({ creatorId: "42", creatorAddress: "news@example.com", creatorKind: "Person", accountId: "a1" })
  const plan = RowMenu.actionPlan({ kind: "move", to: "feedbox" }, from, "unread")
  assert.deepEqual(plan.deliveryOffer, { contactId: "42", address: "news@example.com", name: from.creator,
    accountId: "a1", to: "feed", from: "imbox", toLabel: "The Feed" })
  const yes = RowMenu.deliveryPlan(plan.deliveryOffer)
  assert.equal(yes.done, "Email from news@example.com now goes to The Feed (change it back in HEY)")
  assert.deepEqual(yes.commands[0].slice(-4), ["contact", "deliver", "42", "--to=feed"])
  // No undo: HEY can't say what the setting was.
  assert.equal(yes.undo, undefined)
  // Back to the Imbox from Paper Trail: offered too; Set Aside is the Imbox's; not your own.
  assert.equal(RowMenu.deliveryOffer(from, "trail", "imbox").to, "imbox")
  assert.equal(RowMenu.deliveryOffer(from, "unread", "asidebox"), null)
  assert.equal(RowMenu.deliveryOffer(from, "feed", "feedbox"), null)
  assert.equal(RowMenu.deliveryOffer(Object.assign({}, from, { creatorKind: "User" }), "unread", "feedbox"), null)
  assert.equal(RowMenu.deliveryOffer(Object.assign({}, from, { creatorId: "" }), "unread", "feedbox"), null)
})

test("an opened row's filter box hides chips from the cursor too", () => {
  const many = { labels: Array.from({ length: 12 }, (_, i) => ({ id: String(i + 1), name: i === 11 ? "Zoo" : "Bird " + (i + 1) })) }
  const entries = RowMenu.menuEntries(item(), "unread", many, false, {}, { label: true })
  const row = entries.findIndex(e => e.filter === "label")
  const stops = RowMenu.cursorStops(entries, { label: "zoo" }).filter(s => s.entry === row)
  assert.deepEqual(stops, [{ entry: row, chip: 11 }])
  // Left and right stay on what shows.
  assert.deepEqual(RowMenu.moveCursor(entries, row, 11, -1, 0, { label: "zoo" }), { entry: row, chip: 11 })
  // Nothing matching: the row has no stop at all.
  assert.equal(RowMenu.cursorStops(entries, { label: "qqq" }).filter(s => s.entry === row).length, 0)
})

test("parseLookupList is a whole list or nothing", () => {
  assert.deepEqual(RowMenu.parseLookupList('{"ok":true,"data":[{"id":1,"name":"Trips"}]}'), [{ id: "1", name: "Trips" }])
  assert.deepEqual(RowMenu.parseLookupList('{"ok":true,"data":[]}'), [])
  assert.equal(RowMenu.parseLookupList('{"ok":true,"data":[{"id":1,"na'), null)
  assert.equal(RowMenu.parseLookupList('{"ok":false,"error":"no"}'), null)
  const many = JSON.stringify({ ok: true, data: Array.from({ length: RowMenu.lookupListLimit + 1 }, (_, i) => ({ id: i, name: "L" + i })) })
  assert.equal(RowMenu.parseLookupList(many), null)
})

test("parseLookupList turns down a list with a broken entry", () => {
  const list = (entries) => JSON.stringify({ ok: true, data: entries })
  assert.deepEqual(RowMenu.parseLookupList(list([{ id: "7", name: "Trips" }])), [{ id: "7", name: "Trips" }])
  for (const bad of [{ name: "No id" }, { id: null, name: "Null id" }, { id: "", name: "Blank id" },
    { id: 2 }, { id: 3, name: null }, { id: 4, name: "" }, { id: 5, name: "   " }, null, "Trips", [4]]) {
    assert.equal(RowMenu.parseLookupList(list([{ id: 1, name: "Trips" }, bad])), null, JSON.stringify(bad))
  }
})
