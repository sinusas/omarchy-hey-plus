// The panel's search (the Search tab). Typed text becomes `hey search` commands;
// from: and to: take a name or address ("me": any of your own addresses), has: an
// attachment kind, label: a label's name (in quotes when it has spaces). Results are threads, read-only apart from reply and forward.

var resultLimit = 50
// At most this many `hey search` calls for one query ("me" is one call per address).
var callLimit = 8

// has: words, and HEY's attachment kinds (`hey search filters`).
var attachmentKinds = {
  attachment: "any", attachments: "any", file: "any", files: "any", any: "any",
  image: "images", images: "images", photo: "images", photos: "images", picture: "images", pictures: "images",
  pdf: "pdfs", pdfs: "pdfs",
  invite: "calendar_invites", invites: "calendar_invites", calendar: "calendar_invites", event: "calendar_invites",
  doc: "documents", docs: "documents", document: "documents", documents: "documents",
  sheet: "spreadsheets", sheets: "spreadsheets", spreadsheet: "spreadsheets", spreadsheets: "spreadsheets",
  slides: "presentations", deck: "presentations", presentation: "presentations", presentations: "presentations",
  media: "media", video: "media", videos: "media", audio: "media",
  zip: "zip_files", zips: "zip_files"
}
var hasHint = "has: attachment, image, pdf, invite, doc, sheet, slides, media or zip"

function str(value) { return value === undefined || value === null ? "" : String(value) }

// "from:me to:\"Priya Patel\" has:pdf ferry times" →
// { text: "ferry times", from: "me", to: "Priya Patel", has: "pdfs", label: "", error: "" }.
// A key with no value yet (still typing "from:") is left out; so is an unfinished quote.
function parseQuery(input) {
  var out = { text: "", from: "", to: "", has: "", label: "", error: "" }
  var words = []
  var re = /(\w+):("([^"]*)"?|\S*)|"([^"]*)"?|\S+/g
  var s = str(input).slice(0, 300)
  var m
  while ((m = re.exec(s)) !== null) {
    if (m[1] !== undefined) {
      var key = m[1].toLowerCase()
      var value = (m[3] !== undefined ? m[3] : m[2]).trim()
      if (key === "from" || key === "to" || key === "label") {
        if (value !== "") out[key] = value
        continue
      }
      if (key === "has") {
        if (value === "") continue
        var kind = attachmentKinds[value.toLowerCase()]
        if (kind) out.has = kind
        else out.error = hasHint
        continue
      }
      words.push(m[0])
    } else if (m[4] !== undefined) {
      if (m[4].trim() !== "") words.push("\"" + m[4].trim() + "\"")
    } else words.push(m[0])
  }
  out.text = words.join(" ").trim()
  return out
}

function isEmpty(query) {
  return !query || (query.text === "" && query.from === "" && query.to === "" && query.has === ""
    && (query.label || "") === "")
}

function isMe(value) { return str(value).toLowerCase() === "me" }

function needsMe(query) { return !!query && (isMe(query.from) || isMe(query.to)) }

// Your own addresses: each account's address, and every contact address holding all the
// words of an account's name ("Alex Rivera": alex.rivera@…, alex@rivera.example).
function myAddresses(accountsStdout, contactsStdout) {
  var accounts = jsonData(accountsStdout)
  var contacts = jsonData(contactsStdout)
  var nameWords = []
  var seen = {}
  var out = []
  var add = function(address) {
    var a = str(address).trim().toLowerCase()
    if (a === "" || a.indexOf("@") < 1 || a.length > 254 || seen[a]) return
    seen[a] = true
    out.push(a)
  }
  if (Array.isArray(accounts)) {
    for (var i = 0; i < accounts.length; i++) {
      var account = accounts[i] || {}
      if (str(account.id) === "all") continue
      add(account.email || account.email_address)
      var words = str(account.name).toLowerCase().split(/[^a-z0-9]+/).filter(function(w) { return w.length > 1 })
      if (words.length > 0) nameWords.push(words)
    }
  }
  if (Array.isArray(contacts)) {
    for (var c = 0; c < contacts.length && c < 5000; c++) {
      var address = str(contacts[c] && contacts[c].email_address).toLowerCase()
      for (var n = 0; n < nameWords.length; n++) {
        if (nameWords[n].every(function(w) { return address.indexOf(w) >= 0 })) { add(address); break }
      }
    }
  }
  return out
}

// The "Also count as me" setting: addresses split on commas, spaces or semicolons.
function parseAddressList(text) {
  var out = []
  var parts = str(text).toLowerCase().split(/[\s,;]+/)
  for (var i = 0; i < parts.length && out.length < 20; i++) {
    var a = parts[i].trim()
    if (a.indexOf("@") > 0 && a.length <= 254 && out.indexOf(a) < 0) out.push(a)
  }
  return out
}

// Found addresses, then the extra ones, each once, without the ones left out (case
// ignored).
function mergeAddresses(found, extra, leftOut) {
  var out = []
  var skip = (leftOut || []).map(function(a) { return str(a).toLowerCase() })
  var all = (found || []).concat(extra || [])
  for (var i = 0; i < all.length; i++) {
    if (out.indexOf(all[i]) < 0 && skip.indexOf(str(all[i]).toLowerCase()) < 0) out.push(all[i])
  }
  return out
}

// The `hey search` commands for a query (without --json), one per pair of from and to
// addresses when "me" stands for several. Empty when there is nothing to search for.
function commands(query, me) {
  if (isEmpty(query)) return []
  var mine = Array.isArray(me) && me.length > 0 ? me : ["me"]
  var froms = query.from === "" ? [""] : isMe(query.from) ? mine : [query.from]
  var tos = query.to === "" ? [""] : isMe(query.to) ? mine : [query.to]
  var out = []
  for (var f = 0; f < froms.length; f++) {
    for (var t = 0; t < tos.length; t++) {
      if (out.length >= callLimit) return out
      var command = ["hey", "search"]
      if (query.text !== "") command.push(query.text)
      if (froms[f] !== "") command.push("--from=" + froms[f])
      if (tos[t] !== "") command.push("--to=" + tos[t])
      if (query.has !== "") command.push("--attachment=" + query.has)
      if ((query.label || "") !== "") command.push("--label=" + query.label)
      out.push(command)
    }
  }
  return out
}

function jsonData(stdout) {
  try {
    var parsed = JSON.parse(str(stdout))
    if (parsed && parsed.ok === false) return null
    return parsed && parsed.data !== undefined ? parsed.data : parsed
  } catch (e) {
    return null
  }
}

function initials(name) {
  var words = str(name).replace(/[^A-Za-z0-9 ]/g, " ").trim().split(/\s+/)
  return words.slice(0, 2).map(function(word) { return word.charAt(0).toUpperCase() }).join("")
}

// One `hey search --json` answer as panel rows (null when it is not one). The row id is
// the posting, as in the boxes.
function parseResults(stdout) {
  var data = jsonData(stdout)
  if (!Array.isArray(data)) return null
  var out = []
  for (var i = 0; i < data.length && i < 100; i++) {
    var entry = data[i]
    if (!entry || typeof entry !== "object" || str(entry.id) === "" || str(entry.topic_id) === "") continue
    var message = Array.isArray(entry.messages) && entry.messages.length > 0 && entry.messages[0] ? entry.messages[0] : {}
    var creator = message.creator && typeof message.creator === "object" ? message.creator : {}
    var name = str(creator.name || message.alternative_sender_name || creator.email_address).trim().slice(0, 120)
    var stamp = str(entry.updated_at || message.updated_at || message.created_at)
    var ms = Date.parse(stamp)
    var url = str(message.app_url)
    if (url.indexOf("https://app.hey.com/") !== 0) url = "https://app.hey.com/topics/" + str(entry.topic_id)
    out.push({
      id: str(entry.id).slice(0, 40), topicId: str(entry.topic_id).slice(0, 40), accountId: "",
      title: str(entry.subject).replace(/\s+/g, " ").trim().slice(0, 300) || "(no subject)",
      excerpt: str(message.summary).replace(/\s+/g, " ").trim().slice(0, 300),
      creator: name, creatorName: name, initials: str(creator.initials).slice(0, 4) || initials(name),
      timestamp: stamp, timestampMs: isFinite(ms) ? ms : 0, url: url,
      unread: false, bubbledUp: false, search: true, collections: [], workflows: []
    })
  }
  return out
}

// Several answers (one per address) as one list: each thread once, newest first.
function merge(lists) {
  var byTopic = {}
  var out = []
  for (var l = 0; l < lists.length; l++) {
    var list = lists[l] || []
    for (var i = 0; i < list.length; i++) {
      var row = list[i]
      if (byTopic[row.topicId]) continue
      byTopic[row.topicId] = true
      out.push(row)
    }
  }
  out.sort(function(a, b) { return b.timestampMs - a.timestampMs })
  return out.slice(0, resultLimit)
}

if (typeof module !== "undefined") {
  module.exports = {
    attachmentKinds: attachmentKinds,
    callLimit: callLimit,
    hasHint: hasHint,
    parseQuery: parseQuery,
    isEmpty: isEmpty,
    needsMe: needsMe,
    myAddresses: myAddresses,
    parseAddressList: parseAddressList,
    mergeAddresses: mergeAddresses,
    commands: commands,
    parseResults: parseResults,
    merge: merge
  }
}
