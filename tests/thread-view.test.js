// Reading a thread in the panel (ThreadView.js).
const test = require("node:test")
const assert = require("node:assert/strict")

const ThreadView = require("../src/ThreadView.js")

const colors = { link: "#c0573e", dim: "#999999" }
const envelope = (data, extra = {}) => JSON.stringify(Object.assign({ ok: true, data }, extra))

test("parseThread reads messages oldest first with sender and recipients", () => {
  const result = ThreadView.parseThread(envelope([
    { id: 2, created_at: "2026-12-17T15:00", creator: { name: "Sarah", email_address: "s@x.com" },
      recipients: { to: [{ name: "Alex" }], cc: [{ email_address: "c@x.com" }, null] }, body: "Yes", summary: "Yes\n " },
    { id: 1, created_at: "2026-12-17T14:00Z", alternative_sender_name: "Kev", creator: { name: "Alex" }, body: "Ferry?" },
    null, "junk"
  ]))
  assert.equal(result.ok, true)
  assert.deepEqual(result.messages.map(m => m.id), ["1", "2"])
  assert.equal(result.messages[0].from, "Kev")
  assert.deepEqual(result.messages[1].to, ["Alex"])
  assert.deepEqual(result.messages[1].cc, ["c@x.com"])
  assert.equal(result.messages[1].summary, "Yes ")
  assert.equal(result.messages[0].kind, "message")
})

test("parseThread reports unreadable output and CLI errors", () => {
  assert.equal(ThreadView.parseThread("not json").ok, false)
  assert.equal(ThreadView.parseThread('{"ok":false,"error":"Nope"}').error, "Nope")
  assert.equal(ThreadView.parseThread('{"ok":false}').error, "Could not read the thread")
  assert.equal(ThreadView.parseThread("null").ok, false)
  assert.deepEqual(ThreadView.parseThread('{"ok":true,"data":{}}').messages, [])
  const odd = ThreadView.parseThread(envelope([{ id: 3, creator: "x", recipients: "y", created_at: "garbage" }]))
  assert.equal(odd.messages[0].from, "")
  assert.equal(odd.messages[0].at, 0)
})

test("parseTime treats HEY's bare times as UTC", () => {
  assert.equal(ThreadView.parseTime("2026-12-17T14:00"), Date.UTC(2026, 11, 17, 14, 0))
  assert.equal(ThreadView.parseTime("2026-12-17T14:00-05:00"), Date.UTC(2026, 11, 17, 19, 0))
  assert.equal(ThreadView.parseTime(""), 0)
  assert.equal(ThreadView.parseTime(undefined), 0)
})

test("messageTime shows the clock today, the date this year, the year before that", () => {
  const now = new Date(2026, 11, 17, 18, 0).getTime()
  assert.equal(ThreadView.messageTime(new Date(2026, 11, 17, 9, 5).getTime(), now), "9:05 am")
  assert.equal(ThreadView.messageTime(new Date(2026, 11, 17, 0, 30).getTime(), now), "12:30 am")
  assert.equal(ThreadView.messageTime(new Date(2026, 10, 26, 20, 26).getTime(), now), "Nov 26, 8:26 pm")
  assert.equal(ThreadView.messageTime(new Date(2025, 0, 2, 12, 0).getTime(), now), "Jan 2, 2025, 12:00 pm")
  assert.equal(ThreadView.messageTime(0, now), "")
  assert.notEqual(ThreadView.messageTime(Date.now()), "")
})

test("splitHistory folds away what a reply quotes", () => {
  const gmail = ThreadView.splitHistory("Sounds good.\n\nOn Tue, Dec 15, 2026 at 9:00 AM Sarah <s@x.com> wrote:\n> Ferry?")
  assert.equal(gmail.text, "Sounds good.")
  assert.match(gmail.history, /^On Tue/)
  const wrapped = ThreadView.splitHistory("Ok\nOn Tue, Dec 15, 2026 at 9:00 AM Sarah\n<s@x.com> wrote:\n> hi")
  assert.equal(wrapped.text, "Ok")
  const outlook = ThreadView.splitHistory("Received, thank you.\n\n**From:** Kim\n**Sent:** Monday\n**To:** Teachers")
  assert.equal(outlook.text, "Received, thank you.")
  const original = ThreadView.splitHistory("See below\n-----Original Message-----\nold")
  assert.equal(original.text, "See below")
})

test("splitHistory keeps a body that is nothing but history, and plain bodies", () => {
  const forward = "From: Parc\nDate: today\nYour tickets"
  assert.deepEqual(ThreadView.splitHistory(forward), { text: forward, history: "" })
  assert.deepEqual(ThreadView.splitHistory("Just a note"), { text: "Just a note", history: "" })
  assert.deepEqual(ThreadView.splitHistory("From: me but no date line\nhello"), { text: "From: me but no date line\nhello", history: "" })
  assert.equal(ThreadView.splitHistory(undefined).text, "")
})

test("toRichText escapes everything that came from the email", () => {
  const html = ThreadView.toRichText("<script>alert(1)</script> & <b onclick=x>hi</b>", colors)
  const p = text => "<p style=\"margin-top:0; margin-bottom:7px\">" + text + "</p>"
  assert.equal(html, p("&lt;script&gt;alert(1)&lt;/script&gt; &amp; &lt;b onclick=x&gt;hi&lt;/b&gt;"))
  assert.equal(ThreadView.toRichText("Engineering &amp; Science", colors), p("Engineering &amp; Science"))
  assert.equal(ThreadView.toRichText("\\# 475 \\<a\\>", colors), p("# 475 &lt;a&gt;"))
  // Entities escaped twice by the sender decode, and stay text.
  assert.equal(ThreadView.toRichText("your&amp;nbsp;visit &amp;lt;b&amp;gt;", colors), p("your visit &lt;b&gt;"))
})

test("toRichText keeps http, https and mailto links and drops images and other schemes", () => {
  const html = ThreadView.toRichText("[site](https://x.com/a?b=1&c=2 \"title\") ![px](https://t.co/p.gif) [bad](javascript:alert) <https://y.com> mail [me](mailto:k@x.com)", colors)
  assert.match(html, /<a href="https:\/\/x.com\/a\?b=1&amp;c=2" style="color:#c0573e">site<\/a>/)
  assert.doesNotMatch(html, /t\.co|<img|javascript/)
  assert.match(html, /bad/)
  assert.match(html, /<a href="https:\/\/y.com"/)
  assert.match(html, /href="mailto:k@x.com"/)
  const linkedImage = ThreadView.toRichText("[![Logo](https://cdn/logo.png)](https://shop.com)", colors)
  assert.match(linkedImage, /<a href="https:\/\/shop.com"[^>]*>Logo<\/a>/)
  assert.match(ThreadView.toRichText("[![](https://cdn/x.png)](https://shop.com)", colors), />image<\/a>/)
  const bare = ThreadView.toRichText("Go to https://z.com/path. Or (https://w.com)", colors)
  assert.match(bare, /<a href="https:\/\/z.com\/path"[^>]*>https:\/\/z.com\/path<\/a>\. Or \(<a href="https:\/\/w.com"/)
  assert.match(ThreadView.toRichText("[](https://e.com)", colors), />https:\/\/e.com<\/a>/)
})

test("toRichText shows paragraphs, bold, italic, headings, bullets and quotes", () => {
  const p = text => "<p style=\"margin-top:0; margin-bottom:7px\">" + text + "</p>"
  const html = ThreadView.toRichText("# Title\r\n**Bold** and *soft* text\n\n\n\n- item\n> quoted\n>> deeper\n---\n\n", colors)
  assert.equal(html, p("<b>Title</b><br><b>Bold</b> and <i>soft</i> text") + p("• item<br>"
    + "<span style=\"color:#999999\">▍ quoted</span><br><span style=\"color:#999999\">▍▍ deeper</span><br>———"))
  assert.equal(ThreadView.toRichText("**E****S**", colors), p("<b>E</b><b>S</b>"))
  assert.equal(ThreadView.toRichText("a ** b", colors), p("a  b"))
  assert.equal(ThreadView.toRichText("\n\nhi"), p("hi"))
  assert.equal(ThreadView.toRichText(""), "")
  assert.match(ThreadView.toRichText("[x](https://a.com)"), /color:#3366cc/)
})

test("safeUrl allows only web and mail addresses", () => {
  assert.equal(ThreadView.safeUrl(" https://a.com "), "https://a.com")
  assert.equal(ThreadView.safeUrl("file:///etc/passwd"), "")
  assert.equal(ThreadView.safeUrl("https://a.com/\"x"), "")
  assert.equal(ThreadView.safeUrl("https://" + "a".repeat(3000)), "")
  assert.equal(ThreadView.safeUrl(null), "")
})

test("startsOpen opens a short exchange whole, else the last two", () => {
  assert.deepEqual([0, 1, 2].map(i => ThreadView.startsOpen(i, 3)), [true, true, true])
  assert.deepEqual([0, 1, 2, 3, 4].map(i => ThreadView.startsOpen(i, 5)), [false, false, false, true, true])
})

test("toRichText flattens layout tables", () => {
  const p = text => "<p style=\"margin-top:0; margin-bottom:7px\">" + text + "</p>"
  assert.equal(ThreadView.toRichText("| | | |\n| --- | --- | :---: |\n| Ferry | Fri |\n|---|\nend", colors), p("Ferry · Fri<br>end"))
  assert.equal(ThreadView.toRichText("a | b", colors), p("a | b"))
})
