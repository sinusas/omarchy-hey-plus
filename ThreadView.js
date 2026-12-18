// Reading a thread in the panel (ThreadReader.qml). HEY's CLI gives each message's
// body as Markdown. Qt's own Markdown rendering is not used: it would load remote images
// (tracking pixels in email). Instead the Markdown becomes a small, escaped subset of rich
// text: lines, bold, quoted blocks, and http(s) and mailto links. Never an image, never a
// tag or attribute that came from the email itself.

function str(value) { return value === undefined || value === null ? "" : String(value) }

// "2026-11-27T01:26" (UTC, without the Z) or a full ISO time: milliseconds.
function parseTime(text) {
  var value = str(text)
  if (value === "") return 0
  if (!/[zZ]|[+-]\d\d:?\d\d$/.test(value)) value += "Z"
  var ms = Date.parse(value)
  return isFinite(ms) ? ms : 0
}

var monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

function clock(date) {
  var h = date.getHours(), m = date.getMinutes()
  return (h % 12 === 0 ? 12 : h % 12) + ":" + (m < 10 ? "0" : "") + m + (h >= 12 ? " pm" : " am")
}

// Today: the time; this year: "Nov 26, 8:26 pm"; else with the year.
function messageTime(ms, nowMs) {
  if (!ms) return ""
  var date = new Date(ms), now = new Date(nowMs || Date.now())
  if (date.toDateString() === now.toDateString()) return clock(date)
  var label = monthNames[date.getMonth()] + " " + date.getDate()
  if (date.getFullYear() !== now.getFullYear()) label += ", " + date.getFullYear()
  return label + ", " + clock(date)
}

function people(list) {
  var out = []
  for (var i = 0; i < (list || []).length && i < 30; i++) {
    var entry = list[i]
    if (!entry || typeof entry !== "object") continue
    out.push(str(entry.name || entry.email_address).slice(0, 80))
  }
  return out
}

// `hey thread read <topic> --json`: its messages, oldest first.
function parseThread(stdout) {
  var parsed
  try { parsed = JSON.parse(str(stdout)) } catch (error) { return { ok: false, error: "HEY sent something unreadable", messages: [] } }
  if (!parsed || parsed.ok === false) return { ok: false, error: str(parsed && parsed.error) || "Could not read the thread", messages: [] }
  var data = Array.isArray(parsed.data) ? parsed.data : []
  var messages = []
  for (var i = 0; i < data.length && i < 200; i++) {
    var entry = data[i]
    if (!entry || typeof entry !== "object") continue
    var creator = entry.creator && typeof entry.creator === "object" ? entry.creator : {}
    var recipients = entry.recipients && typeof entry.recipients === "object" ? entry.recipients : {}
    messages.push({
      id: str(entry.id),
      kind: str(entry.kind || "message"),
      from: str(entry.alternative_sender_name || creator.name || creator.email_address).slice(0, 120),
      fromEmail: str(creator.email_address).slice(0, 254),
      at: parseTime(entry.created_at),
      to: people(recipients.to),
      cc: people(recipients.cc),
      body: str(entry.body).slice(0, 200000),
      summary: str(entry.summary).replace(/\s+/g, " ").slice(0, 300)
    })
  }
  messages.sort(function(a, b) { return a.at - b.at })
  return { ok: true, error: "", messages: messages }
}

// Where the earlier messages a reply carries begin: "On … wrote:", Outlook's
// "From: … Sent:" block, or "-----Original Message-----". A forward's content is the point of
// it, so a body that is nothing but history is shown whole.
function splitHistory(body) {
  var lines = str(body).split("\n")
  var start = -1
  for (var i = 0; i < lines.length && start < 0; i++) {
    var line = lines[i].replace(/\*\*/g, "").trim()
    if (/^-{2,}\s*Original Message\s*-{2,}$/i.test(line)) start = i
    else if (/^On .+ wrote:$/.test(line)) start = i
    else if (/^On .+/.test(line) && i + 1 < lines.length && /^.{0,120}wrote:$/.test(lines[i + 1].trim()) && line.length < 200) start = i
    else if (/^From:\s/.test(line)) {
      for (var j = i + 1; j < Math.min(lines.length, i + 4); j++) {
        if (/^(Sent|Date):\s/.test(lines[j].replace(/\*\*/g, "").replace(/^>\s?/, "").trim())) { start = i; break }
      }
    }
  }
  if (start < 0) return { text: str(body), history: "" }
  var before = lines.slice(0, start).join("\n")
  if (before.replace(/[\s>_*-]/g, "") === "") return { text: str(body), history: "" }
  return { text: before.replace(/\s+$/, ""), history: lines.slice(start).join("\n") }
}

var entities = { "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " " }

function decodeEntities(text) {
  return text.replace(/&(amp|lt|gt|quot|#39|apos|nbsp);/g, function(match) { return entities[match] })
}

function escapeHtml(text) {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
}

function safeUrl(url) {
  var value = str(url).trim()
  return /^(https?:\/\/|mailto:)[^\s"<>]+$/i.test(value) && value.length < 2048 ? value : ""
}

// One line of Markdown: links (images dropped), bare addresses, bold; the rest escaped.
function inline(line, linkColor) {
  var tokens = []
  function hold(html) { tokens.push(html); return "\u0000" + (tokens.length - 1) + "\u0001" }
  function anchor(url, label) {
    var safe = safeUrl(url)
    var text = escapeHtml(decodeEntities(label.replace(/\\(.)/g, "$1")))
    if (safe === "") return hold(text)
    return hold("<a href=\"" + escapeHtml(safe) + "\" style=\"color:" + linkColor + "\">" + (text || escapeHtml(safe)) + "</a>")
  }
  var text = str(line)
  // Images: nothing (no remote loads); a linked image keeps its link as a word.
  text = text.replace(/\[!\[([^\]]*)\]\([^)]*\)\]\(([^)\s]+)[^)]*\)/g, function(m, alt, url) { return anchor(url, alt || "image") })
  text = text.replace(/!\[([^\]]*)\]\([^)]*\)/g, "")
  text = text.replace(/\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)/g, function(m, label, url) { return anchor(url, label) })
  text = text.replace(/<((?:https?:\/\/|mailto:)[^>\s]+)>/g, function(m, url) { return anchor(url, url) })
  text = text.replace(/(^|[\s(])((?:https?:\/\/)[^\s<>()"\u0000\u0001]+[^\s<>()".,;:!?'\u0000\u0001])/g, function(m, lead, url) { return lead + anchor(url, url) })
  // Twice: some mail arrives with its entities escaped again ("&amp;nbsp;"). Whatever they
  // decode to is escaped below.
  text = decodeEntities(decodeEntities(text.replace(/\\([\\`*_{}\[\]()#+\-.!<>|~])/g, "$1")))
  text = escapeHtml(text)
  text = text.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>").replace(/\*\*/g, "")
  text = text.replace(/(^|\s)\*([^*\s][^*]*)\*(?=\s|$|[.,;:!?])/g, "$1<i>$2</i>")
  return text.replace(/\u0000(\d+)\u0001/g, function(m, index) { return tokens[Number(index)] })
}

// A body as the rich text a read-only TextEdit shows. Blank lines part paragraphs, with a
// small gap rather than a whole empty line (mail converted from HTML has one between every
// line of a signature). Quoted lines ("> ") are dimmed with a bar; list markers become
// bullets; headings bold.
function toRichText(markdown, colors) {
  var c = colors || {}
  var link = escapeHtml(str(c.link || "#3366cc")), dim = escapeHtml(str(c.dim || "#888888"))
  var lines = str(markdown).replace(/\r\n?/g, "\n").split("\n")
  var paragraphs = [], out = []
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].replace(/\s+$/, "")
    var depth = 0
    while (/^\s{0,3}>\s?/.test(line)) { line = line.replace(/^\s{0,3}>\s?/, ""); depth++ }
    // Mail laid out with HTML tables arrives as Markdown tables: the rule rows and empty
    // cells go, and a row's cells are joined with a dot.
    if (/^\s*\|?(\s*:?-{3,}:?\s*\|)+\s*(:?-{3,}:?)?\s*$/.test(line)) continue
    if (/^\s*\|.*\|\s*$/.test(line)) {
      line = line.trim().slice(1, -1).split("|").map(function(cell) { return cell.trim() })
        .filter(function(cell) { return cell !== "" }).join(" · ")
    }
    if (line.trim() === "") {
      if (out.length > 0) paragraphs.push(out)
      out = []
      continue
    }
    var heading = /^#{1,6}\s+/.test(line)
    line = line.replace(/^#{1,6}\s+/, "").replace(/^\s*[-*+]\s+/, "• ").replace(/^\s*-{3,}\s*$/, "———")
    var html = inline(line, link)
    if (heading) html = "<b>" + html + "</b>"
    if (depth > 0) html = "<span style=\"color:" + dim + "\">" + new Array(depth + 1).join("▍") + " " + html + "</span>"
    out.push(html)
  }
  if (out.length > 0) paragraphs.push(out)
  return paragraphs.map(function(lines) {
    return "<p style=\"margin-top:0; margin-bottom:" + paragraphGap + "px\">" + lines.join("<br>") + "</p>"
  }).join("")
}

var paragraphGap = 7

// Which messages start open: all of a short exchange (up to 3), else the newest two.
function startsOpen(index, count) { return count <= 3 || index >= count - 2 }

if (typeof module !== "undefined") {
  module.exports = {
    parseTime: parseTime,
    messageTime: messageTime,
    parseThread: parseThread,
    splitHistory: splitHistory,
    toRichText: toRichText,
    safeUrl: safeUrl,
    startsOpen: startsOpen
  }
}
