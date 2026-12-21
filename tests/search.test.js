// The panel's search (Search.js).
const test = require("node:test")
const assert = require("node:assert/strict")

const Search = require("../src/Search.js")

test("parseQuery splits from:, to: and has: off the free text", () => {
  assert.deepEqual(Search.parseQuery('from:me to:"Priya Patel" has:pdf ferry  times'),
    { text: "ferry times", from: "me", to: "Priya Patel", has: "pdfs", label: "", error: "" })
  assert.deepEqual(Search.parseQuery("FROM:dana Has:Image"),
    { text: "", from: "dana", to: "", has: "images", label: "", error: "" })
  assert.equal(Search.parseQuery('"world language" celebration').text, '"world language" celebration')
  assert.equal(Search.parseQuery("subject:ferry").text, "subject:ferry")
})

test("parseQuery leaves out a key still being typed, and flags an unknown has:", () => {
  assert.deepEqual(Search.parseQuery("ferry from:"), { text: "ferry", from: "", to: "", has: "", label: "", error: "" })
  assert.equal(Search.parseQuery('from:"Priya Pat').from, "Priya Pat")
  assert.equal(Search.parseQuery("has:").has, "")
  assert.equal(Search.parseQuery('""').text, "")
  const odd = Search.parseQuery("has:pancakes ferry")
  assert.equal(odd.error, Search.hasHint)
  assert.equal(odd.has, "")
  assert.equal(odd.text, "ferry")
  assert.equal(Search.parseQuery(null).text, "")
})

test("isEmpty and needsMe", () => {
  assert.equal(Search.isEmpty(Search.parseQuery("  ")), true)
  assert.equal(Search.isEmpty(Search.parseQuery("from:")), true)
  assert.equal(Search.isEmpty(Search.parseQuery("has:zip")), false)
  assert.equal(Search.isEmpty(null), true)
  assert.equal(Search.needsMe(Search.parseQuery("to:ME")), true)
  assert.equal(Search.needsMe(Search.parseQuery("from:meowwolf")), false)
  assert.equal(Search.needsMe(null), false)
})

test("myAddresses: account addresses and contacts holding every word of an account's name", () => {
  const accounts = JSON.stringify({ ok: true, data: [
    { id: "all", name: "All Accounts" },
    { id: 1001, name: "Alex Rivera", email: "alex.rivera@hey.com" }
  ] })
  const contacts = JSON.stringify({ ok: true, data: [
    { name: "Alex Rivera", email_address: "Alex.Rivera@school.example" },
    { name: "Alex Rivera", email_address: "alex@rivera.example" },
    { name: "Priya Patel", email_address: "ppatel@example.com" },
    { name: "Alex Other", email_address: "alex@example.com" },
    { name: "Alex Rivera", email_address: "alex.rivera@hey.com" },
    { name: "no address" }
  ] })
  assert.deepEqual(Search.myAddresses(accounts, contacts),
    ["alex.rivera@hey.com", "alex.rivera@school.example", "alex@rivera.example"])
  assert.deepEqual(Search.myAddresses("oops", contacts), [])
  assert.deepEqual(Search.myAddresses(accounts, "oops"), ["alex.rivera@hey.com"])
})

test("commands: one hey search per address when me stands for several", () => {
  const me = ["alex.rivera@hey.com", "alex@rivera.example"]
  assert.deepEqual(Search.commands(Search.parseQuery("from:me has:pdf ferry"), me), [
    ["hey", "search", "ferry", "--from=alex.rivera@hey.com", "--attachment=pdfs"],
    ["hey", "search", "ferry", "--from=alex@rivera.example", "--attachment=pdfs"]
  ])
  assert.deepEqual(Search.commands(Search.parseQuery("to:me from:dana"), me), [
    ["hey", "search", "--from=dana", "--to=alex.rivera@hey.com"],
    ["hey", "search", "--from=dana", "--to=alex@rivera.example"]
  ])
  assert.deepEqual(Search.commands(Search.parseQuery("ferry"), me), [["hey", "search", "ferry"]])
  assert.deepEqual(Search.commands(Search.parseQuery(""), me), [])
  // No addresses known: "me" goes to HEY as typed.
  assert.deepEqual(Search.commands(Search.parseQuery("from:me"), []), [["hey", "search", "--from=me"]])
  const many = Array.from({ length: 5 }, (_, i) => `a${i}@rivera.example`)
  assert.equal(Search.commands(Search.parseQuery("from:me to:me"), many).length, Search.callLimit)
})

const answer = (rows) => JSON.stringify({ ok: true, data: rows })
const result = (id, topic, subject, at, extra = {}) => Object.assign({
  id, topic_id: topic, subject, updated_at: at,
  messages: [{ app_url: `https://app.hey.com/topics/${topic}`, summary: "Hello  there,\nall",
    creator: { name: "City Alerts", initials: "CA" } }]
}, extra)

test("parseResults turns hey search threads into read-only rows", () => {
  const rows = Search.parseResults(answer([
    result(5100, 5200, "Harbor Bridge Reopens", "2026-10-16T19:01:38Z"),
    { id: 5, topic_id: 6, subject: "", messages: [{ alternative_sender_name: "Bot Sender", app_url: "javascript:alert(1)" }] },
    { id: 7 },
    null
  ]))
  assert.equal(rows.length, 2)
  assert.equal(rows[0].id, "5100")
  assert.equal(rows[0].topicId, "5200")
  assert.equal(rows[0].excerpt, "Hello there, all")
  assert.equal(rows[0].initials, "CA")
  assert.equal(rows[0].timestampMs, Date.parse("2026-10-16T19:01:38Z"))
  assert.equal(rows[0].unread, false)
  assert.equal(rows[0].search, true)
  assert.equal(rows[1].title, "(no subject)")
  assert.equal(rows[1].creator, "Bot Sender")
  assert.equal(rows[1].initials, "BS")
  assert.equal(rows[1].url, "https://app.hey.com/topics/6")
  assert.equal(rows[1].timestampMs, 0)
  assert.equal(Search.parseResults("nope"), null)
  assert.equal(Search.parseResults(JSON.stringify({ ok: false, error: "boom" })), null)
})

test("merge keeps each thread once, newest first", () => {
  const a = Search.parseResults(answer([result(1, 10, "old", "2026-01-01T00:00:00Z"), result(2, 20, "new", "2026-06-01T00:00:00Z")]))
  const b = Search.parseResults(answer([result(3, 20, "new again", "2026-06-01T00:00:00Z"), result(4, 30, "mid", "2026-03-01T00:00:00Z")]))
  assert.deepEqual(Search.merge([a, b, null]).map(r => r.topicId), ["20", "30", "10"])
})

test("addresses left out of me stay out, whatever their case", () => {
  assert.deepEqual(Search.mergeAddresses(["a@x.com", "b@x.com"], ["c@x.com"], ["B@X.com"]), ["a@x.com", "c@x.com"])
  assert.deepEqual(Search.mergeAddresses(["a@x.com"], ["a@x.com"]), ["a@x.com"])
})

test("label: searches one label, its name quoted when it has spaces", () => {
  const query = Search.parseQuery('label:"Road Trips" ferry')
  assert.equal(query.label, "Road Trips")
  assert.equal(query.text, "ferry")
  assert.deepEqual(Search.commands(Search.parseQuery("label:Receipts"), []), [["hey", "search", "--label=Receipts"]])
  assert.equal(Search.isEmpty(Search.parseQuery("label:")), true)
})
