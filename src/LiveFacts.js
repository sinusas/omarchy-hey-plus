// The panel's rotating line under HEY: live facts about the mail instead of the
// upstream phrases. Built from what the service has read (the Imbox, Set Aside, Reply
// Later, Bubble Up, the Screener count, and The Feed and Paper Trail read when the panel
// opens), so it costs no extra request per line. Lines with nothing to say are left out.

function count(list, test) {
  var n = 0
  for (var i = 0; i < (list || []).length; i++) if (test(list[i])) n++
  return n
}

function plural(n, one, many) { return n === 1 ? one : many.replace("N", String(n)) }

function ago(ms, now) {
  var minutes = Math.floor((now - ms) / 60000)
  if (!isFinite(minutes) || ms <= 0) return ""
  if (minutes < 1) return "just now"
  if (minutes < 60) return minutes + " min ago"
  var hours = Math.floor(minutes / 60)
  if (hours < 24) return hours + " h ago"
  var days = Math.floor(hours / 24)
  if (days < 14) return plural(days, "1 day ago", "N days ago")
  return Math.floor(days / 7) + " weeks ago"
}

function startOfDay(now) {
  var d = new Date(now)
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
}

function extreme(list, newest) {
  var best = null
  for (var i = 0; i < (list || []).length; i++) {
    var t = Number(list[i].timestampMs || 0)
    if (t <= 0) continue
    if (best === null || (newest ? t > best.timestampMs : t < best.timestampMs)) best = list[i]
  }
  return best
}

// The Imbox's new count: always there, the first line ("Imbox: all caught up" at none).
function imboxFact(data) {
  var imbox = (data || {}).imbox || []
  var unread = count(imbox, function(item) { return item.unread })
  return unread > 0 ? plural(unread, "1 new email", "N new emails") + " in the Imbox" : "Imbox: all caught up"
}

// Who wrote last, and when ("" with an empty Imbox).
function latestFact(data) {
  var d = data || {}
  var latest = extreme(d.imbox || [], true)
  if (!latest || !latest.creator) return ""
  return "Latest: " + latest.creator + ", " + ago(latest.timestampMs, Number(d.nowMs || Date.now()))
}

// data: { imbox, aside, later, bubble, feed, trail (lists of normalized postings, feed and
// trail null until read), screener (count), nowMs }
function liveFacts(data) {
  var d = data || {}
  var now = Number(d.nowMs || Date.now())
  var imbox = d.imbox || []
  var lines = []

  lines.push(imboxFact(d))
  var latest = latestFact(d)
  if (latest !== "") lines.push(latest)

  var screener = Number(d.screener || 0)
  if (screener > 0) lines.push(plural(screener, "1 sender waiting in the Screener", "N senders waiting in the Screener"))

  var later = d.later || []
  if (later.length > 0) {
    var oldestLater = extreme(later, false)
    lines.push(plural(later.length, "1 to reply to", "N to reply to") + (oldestLater ? ", oldest " + ago(oldestLater.timestampMs, now) : ""))
  }

  var aside = d.aside || []
  if (aside.length > 0) {
    var oldestAside = extreme(aside, false)
    lines.push(plural(aside.length, "1 set aside", "N set aside") + (oldestAside ? ", oldest " + ago(oldestAside.timestampMs, now) : ""))
  }

  var bubble = d.bubble || []
  if (bubble.length > 0) lines.push(plural(bubble.length, "1 bubbled up", "N bubbled up"))

  var today = startOfDay(now)
  var weekAgo = now - 7 * 24 * 3600 * 1000
  // Only the newest `readLimit` of each are read: all of them counted means "or more".
  var limit = Number(d.readLimit || 50)
  function counted(list, since) {
    var n = count(list, function(item) { return item.timestampMs >= since })
    return n >= limit && n === list.length ? n + "+" : n
  }
  if (d.feed) {
    var feedToday = counted(d.feed, today)
    if (feedToday !== 0) lines.push(plural(feedToday, "1 in The Feed today", "N in The Feed today"))
  }
  if (d.trail) {
    var trailWeek = counted(d.trail, weekAgo)
    if (trailWeek !== 0) lines.push(plural(trailWeek, "1 in the Paper Trail this week", "N in the Paper Trail this week"))
  }

  // Who wrote the most this week, across the boxes read (at least three emails).
  var tally = {}
  var all = imbox.concat(d.feed || [], d.trail || [])
  for (var i = 0; i < all.length; i++) {
    var item = all[i]
    if (!item.creator || item.timestampMs < weekAgo) continue
    tally[item.creator] = (tally[item.creator] || 0) + 1
  }
  var top = "", topCount = 0
  for (var name in tally) if (tally[name] > topCount) { top = name; topCount = tally[name] }
  if (topCount >= 3) lines.push("Most mail this week: " + top + " (" + topCount + ")")

  // With more than one account: each one's new email.
  var perAccount = {}, names = []
  for (var a = 0; a < imbox.length; a++) {
    var account = imbox[a].accountName
    if (!account) continue
    if (perAccount[account] === undefined) { perAccount[account] = 0; names.push(account) }
    if (imbox[a].unread) perAccount[account] += 1
  }
  if (names.length > 1) {
    for (var n = 0; n < names.length; n++) {
      if (perAccount[names[n]] > 0) lines.push(names[n] + ": " + plural(perAccount[names[n]], "1 new", "N new"))
    }
  }
  return lines
}

if (typeof module !== "undefined") {
  module.exports = { liveFacts: liveFacts, imboxFact: imboxFact, latestFact: latestFact, ago: ago }
}
