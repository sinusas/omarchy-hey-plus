// The panel's search (Search.js).
const test = require("node:test")
const assert = require("node:assert/strict")

const Search = require("../src/Search.js")

test("parseQuery splits from:, to: and has: off the free text", () => {
  assert.deepEqual(Search.parseQuery('from:me to:"Priya Patel" has:pdf ferry  times'),
    { text: "ferry times", from: "me", to: "Priya Patel", has: "pdfs", label: "", collection: "", error: "" })
  assert.deepEqual(Search.parseQuery("FROM:dana Has:Image"),
    { text: "", from: "dana", to: "", has: "images", label: "", collection: "", error: "" })
  assert.equal(Search.parseQuery('"world language" celebration').text, '"world language" celebration')
  assert.equal(Search.parseQuery("subject:ferry").text, "subject:ferry")
})

test("parseQuery leaves out a key still being typed, and flags an unknown has:", () => {
  assert.deepEqual(Search.parseQuery("ferry from:"), { text: "ferry", from: "", to: "", has: "", label: "", collection: "", error: "" })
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

test("collection: finds the collection by name or the start of it, and says which there are", () => {
  const list = JSON.stringify({ ok: true, data: [{ id: 1, name: "Road Trips" }, { id: 2, name: "Road Forms" }, { id: 3, name: "School" }] })
  assert.deepEqual(Search.findCollection(list, "road trips"), { id: "1", name: "Road Trips" })
  assert.deepEqual(Search.findCollection(list, "sch"), { id: "3", name: "School" })
  assert.match(Search.findCollection(list, "road").error, /Road Trips, Road Forms, School/)
  assert.equal(Search.findCollection(JSON.stringify({ data: [] }), "x").error, "You have no collections")
})

test("a collection is narrowed here: subject and preview words, from:, to:, label:; not has:", () => {
  const posting = (id, extra) => Object.assign({ id, topic_id: "t" + id, name: "Trip " + id, summary: "", active_at: "2026-12-0" + id + "T10:00:00Z",
    creator: { name: "Sam Lee", email_address: "sam@example.com" }, addressed_contacts: [], folders: [], seen: true }, extra)
  const rows = Search.parseCollection(JSON.stringify({ ok: true, data: { postings: [
    posting(1, { summary: "Ferry times for Friday" }),
    posting(2, { name: "Campsite booked", creator: { name: "Dana", email_address: "dana@example.com" },
      addressed_contacts: [{ name: "Me", email_address: "me@example.com" }], folders: [{ name: "Receipts" }], seen: false }),
    posting(3, { summary: "ferry tickets" })
  ] } }))
  assert.equal(rows.length, 3)
  // Read-only like other results: never unread, no bubble.
  assert.equal(rows[1].unread, false)
  const find = (text, me) => Search.filterCollection(rows, Search.parseQuery(text), me).map(r => r.id)
  assert.deepEqual(find("collection:x ferry"), ["3", "1"])
  assert.deepEqual(find('collection:x "ferry times"'), ["1"])
  assert.deepEqual(find("collection:x from:dana"), ["2"])
  assert.deepEqual(find("collection:x to:me", ["me@example.com"]), ["2"])
  assert.deepEqual(find("collection:x label:receipts"), ["2"])
  assert.equal(Search.parseQuery("collection:x has:pdf").error, Search.collectionHasNote)
  assert.equal(Search.parseCollection("nope"), null)
})

test("collection rows keep their account; from:me and to:me match your addresses exactly", () => {
  const rows = Search.parseCollection(JSON.stringify({ ok: true, data: { total_count: 2, postings: [
    { id: 1, topic_id: 10, account_id: 7, name: "From Jo", creator: { name: "Jo", email_address: "joann@example.com" },
      addressed_contacts: [{ email_address: "joann@example.com" }] },
    { id: 2, topic_id: 20, account_id: 7, name: "From me", creator: { name: "Ann", email_address: "Ann@Example.com" },
      addressed_contacts: [{ email_address: "ann@example.com" }] }
  ] } }))
  assert.equal(rows[0].accountId, "7")
  const me = ["ann@example.com"]
  assert.deepEqual(Search.filterCollection(rows, Search.parseQuery("collection:x from:me"), me).map(r => r.id), ["2"])
  assert.deepEqual(Search.filterCollection(rows, Search.parseQuery("collection:x to:me"), me).map(r => r.id), ["2"])
  // A name still matches anywhere in it.
  assert.deepEqual(Search.filterCollection(rows, Search.parseQuery("collection:x from:jo"), me).map(r => r.id), ["1"])
})

test("a collection bigger than what was read says the results are from its newest part", () => {
  assert.equal(Search.collectionShortfall(JSON.stringify({ data: { total_count: 2, postings: [{}, {}] } })), "")
  assert.equal(Search.collectionShortfall(JSON.stringify({ data: { total_count: 9000, postings: new Array(6000).fill({}) } })),
    "Searched the newest " + Search.collectionReadLimit + " of 9000 threads in this collection")
  // Matches past the 500th thread are found (the limit comes after the filter).
  const postings = Array.from({ length: 600 }, (_, i) => ({ id: i + 1, topic_id: i + 1, name: i === 599 ? "unique word" : "x",
    active_at: new Date(Date.UTC(2026, 0, 1) + i * 60000).toISOString() }))
  const rows = Search.parseCollection(JSON.stringify({ data: { postings } }))
  assert.deepEqual(Search.filterCollection(rows, Search.parseQuery("collection:x unique")).map(r => r.id), ["600"])
})
