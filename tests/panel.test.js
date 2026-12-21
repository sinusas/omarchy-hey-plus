const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")

const panel = fs.readFileSync(path.join(__dirname, "..", "src", "Panel.qml"), "utf8")

test("account selection is shared through the service", () => {
  assert.match(panel, /readonly property string accountFilter:\s*service\.accountFilter/)
  assert.match(panel, /function setAccountFilter\(value\)\s*{\s*service\.setAccountFilter\(value\)/)
})

test("account options expose unread counts as styled badges", () => {
  assert.match(panel, /label:\s*options\[i\]\.label,\s*badge:\s*count > 0 \? String\(count\) : ""/)
  assert.match(panel, /function accountUnreadCount\(accountId\)\s*{\s*return Model\.unreadCount\(service\.notifications, String\(accountId \|\| ""\)\)/)
  assert.match(panel, /id:\s*accountDropdown[\s\S]*?badgeColor:\s*root\.urgent/)
})

test("shared account changes reset each panel's filtered view", () => {
  assert.match(panel, /Connections\s*{\s*target:\s*root\.service\s*function onAccountFilterChanged\(\)\s*{\s*root\.resetFilteredView\(\)/)
})

test("bar tooltip stays hidden while HEY setup is needed", () => {
  assert.match(panel, /tooltipText:\s*root\.needsSetup\s*\?\s*""\s*:\s*service\.refreshing/)
})

test("setup panel keeps the HEY branding header visible", () => {
  assert.match(panel, /Column\s*{\s*id:\s*fixedContent\s*Layout\.fillWidth/)
  const header = panel.slice(panel.indexOf("id: fixedContent"), panel.indexOf("PanelSeparator", panel.indexOf("id: fixedContent")))
  assert.match(header, /HeyIcon\s*{/)
  assert.match(header, /text:\s*"HEY"/)
})

test("missing CLI state hides header actions", () => {
  assert.match(panel, /id:\s*settingsButton\s*visible:\s*!root\.missingCli/)
  assert.match(panel, /id:\s*refreshButton\s*visible:\s*!root\.missingCli/)
})

test("a send that comes back waits for the typing box to be free", () => {
  assert.doesNotMatch(panel, /returnedSend\b/)
  assert.match(panel, /function showReturnedSend\(\)\s*{\s*if \(!root\.opened \|\| rowCard\.composing \|\| root\.needsSetup \|\| !service\.authenticated \|\| !service\.accountsKnown\) return\s*\/\/ Only whoever wrote it gets it back[^\n]*\s*var checked = /)
  // Signed out: the open email and the search go; drafts wait for the next sign-in.
  assert.match(panel, /function onSessionEnded\(\)\s*{\s*rowCard\.forget\(\)\s*searchPause\.stop\(\)\s*searchField\.text = ""/)
  assert.match(panel, /function onAuthenticatedChanged\(\)\s*{\s*if \(service\.authenticated\) Qt\.callLater\(root\.showReturnedSend\)/)
  // A draft from before the panel opened waits for the account list to be read again.
  assert.match(panel, /var checked = service\.identityCheckedMs >= root\.openedAtMs\s*var send = service\.actions\.takeReturnedSend\(service\.identity, checked \? 0 : root\.openedAtMs\)/)
  assert.match(panel, /service\.actions\.hasReturnedSendBefore\(service\.identity, root\.openedAtMs\)\) {\s*root\.identityAskedAtMs = Date\.now\(\)\s*service\.refresh\(\)/)
  assert.match(panel, /onOpenedChanged: {[\s\S]*?openedAtMs = Date\.now\(\)[\s\S]*?Qt\.callLater\(root\.showReturnedSend\)/)
  assert.match(panel, /function onIdentityCheckedMsChanged\(\) { Qt\.callLater\(root\.showReturnedSend\) }/)
  // A tab emptied by a sign-out (or someone else signing in) is read again.
  assert.match(panel, /root\.stateFilter === "feed" && service\.feedNotifications === null\)\s*\|\| \(root\.stateFilter === "trail" && service\.trailNotifications === null\)\) service\.readGlance\(0\)\s*if \(root\.stateFilter === "screener" && service\.screenerItems === null\) service\.readScreener\(\)/)
  // The owner is known once the account list is in: that offers them too.
  assert.match(panel, /function onAccountsKnownChanged\(\)\s*{\s*if \(!service\.accountsKnown\) return\s*if \(root\.opened\) root\.preloadMenuLookups\(\)[\s\S]*?Qt\.callLater\(root\.showReturnedSend\)\s*}/)
  assert.match(panel, /function onSendCancelled\(send\)\s*{\s*Qt\.callLater\(root\.showReturnedSend\)/)
  assert.match(panel, /onComposingChanged:\s*if \(!composing\) Qt\.callLater\(root\.showReturnedSend\)/)
})

test("the menu from the list sits at the bottom with its email in view above", () => {
  assert.match(panel, /y:\s*root\.menuFromList \? Math\.max\(topY, parent\.height - height\) : topY/)
  assert.match(panel, /onModeChanged:\s*if \(root\.menuFromList\) Qt\.callLater\(root\.keepSelectionAboveCard\)/)
})

test("the menu under the thread is sized, never re-anchored at run time", () => {
  const card = fs.readFileSync(path.join(__dirname, "..", "src", "RowMenuCard.qml"), "utf8")
  const menu = card.slice(card.indexOf("id: menuFlick"), card.indexOf("contentWidth", card.indexOf("id: menuFlick")))
  assert.doesNotMatch(menu, /anchors\.top/)
  // As tall as it needs under the thread, leaving the thread its lines.
  assert.match(menu, /height: root\.menuOverReader\s*\? Math\.min\(menuColumn\.implicitHeight, Math\.max\(Style\.space\(80\), card\.height/)
})

test("the bar icon choices show their icons, and found addresses can be taken out of me", () => {
  assert.match(panel, /\{ value: "wave", label: "Waving hand", icon: "wave" \}/)
  const dropdown = fs.readFileSync(path.join(__dirname, "..", "src", "PlainTextDropdown.qml"), "utf8")
  assert.equal((dropdown.match(/HeyIcon \{/g) || []).length, 2)
  assert.match(panel, /function notMe\(address\)/)
  assert.match(panel, /onClicked: root\.persistSettings\(\{ meNot: undefined \}\)/)
})

test("prose wraps between words, not inside them", () => {
  // Text.Wrap still breaks a word too long for a line (a long address) where it must.
  assert.doesNotMatch(panel, /Text\.WrapAnywhere/)
})
