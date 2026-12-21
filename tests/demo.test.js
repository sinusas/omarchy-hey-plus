const test = require("node:test")
const assert = require("node:assert/strict")
const { mkdtempSync, rmSync } = require("node:fs")
const { tmpdir } = require("node:os")
const path = require("node:path")
const { spawn, spawnSync } = require("node:child_process")
const Model = require("../src/Model.js")
const RowMenu = require("../src/RowMenu.js")
const Search = require("../src/Search.js")
const ThreadView = require("../src/ThreadView.js")

const cli = path.join(__dirname, "..", "demo", "bin", "hey")

function demo(args, stateDir) {
  return spawnSync(cli, args, {
    encoding: "utf8",
    env: { ...process.env, HEY_DEMO_STATE_DIR: stateDir }
  })
}

function successfulJson(args, stateDir) {
  const result = demo(args, stateDir)
  assert.equal(result.status, 0, result.stderr)
  return JSON.parse(result.stdout)
}

function withState(run) {
  const stateDir = mkdtempSync(path.join(tmpdir(), "hey-demo-test-"))
  try {
    return run(stateDir)
  } finally {
    rmSync(stateDir, { recursive: true, force: true })
  }
}

async function withStateAsync(run) {
  const stateDir = mkdtempSync(path.join(tmpdir(), "hey-demo-test-"))
  try {
    return await run(stateDir)
  } finally {
    rmSync(stateDir, { recursive: true, force: true })
  }
}

test("demo CLI fixtures follow the production HEY contracts", () => {
  withState(stateDir => {
    const version = demo(["--version"], stateDir)
    assert.equal(version.status, 0, version.stderr)
    assert.equal(version.stdout.trim(), "hey version 1.15.0")

    const auth = successfulJson(["auth", "status", "--json"], stateDir)
    assert.equal(auth.data.authenticated, true)

    const setup = demo(["setup", "--silent-success"], stateDir)
    assert.equal(setup.status, 0, setup.stderr)
    assert.equal(setup.stdout.trim(), "SETUP COMPLETE")

    let accounts
    for (const command of ["account", "accounts"]) {
      const accountsResult = successfulJson([command, "list", "--json"], stateDir)
      const parsed = Model.parseAccounts(JSON.stringify(accountsResult))
      assert.equal(parsed.ok, true)
      assert.equal(parsed.accounts.length, 3)
      if (command === "account") accounts = parsed
    }

    const box = successfulJson([
      "box", "imbox", "--account", "all", "--limit", "50", "--json"
    ], stateDir)
    const notifications = Model.parseNotifications(JSON.stringify(box), 50, accounts.accounts)
    assert.equal(notifications.ok, true)
    assert.equal(notifications.items.length, 8)
    assert.equal(notifications.items.filter(item => item.unread).length, 7)
    assert.ok(box.data.postings.every(item => item.app_url === ""))
    assert.ok(box.data.postings.every(item => Number.isFinite(Date.parse(item.active_at))))

    const screener = demo(["screener", "list", "--count", "--json"], stateDir)
    assert.equal(screener.status, 0, screener.stderr)
    assert.equal(Model.parseScreenerCount(screener.stdout).count, 2)
  })
})

test("demo CLI keeps seen state for subsequent refreshes", () => {
  withState(stateDir => {
    const before = successfulJson([
      "box", "imbox", "--account", "all", "--limit", "50", "--json"
    ], stateDir)
    assert.equal(before.data.postings.find(item => item.id === 501).seen, false)

    successfulJson(["seen", "501", "--account", "1001", "--json"], stateDir)

    const after = successfulJson([
      "box", "imbox", "--account", "all", "--limit", "50", "--json"
    ], stateDir)
    assert.equal(after.data.postings.find(item => item.id === 501).seen, true)
  })
})

test("demo watch becomes ready and stays alive", async () => {
  await withStateAsync(stateDir => new Promise((resolve, reject) => {
    const child = spawn(cli, ["--account", "all", "watch", "--events", "added,updated,deleted,new,resync"], {
      env: { ...process.env, HEY_DEMO_STATE_DIR: stateDir }
    })
    let output = ""
    const timeout = setTimeout(() => {
      child.kill("SIGKILL")
      reject(new Error("demo watch did not become ready"))
    }, 2000)
    child.stdout.on("data", chunk => {
      output += chunk
      if (!output.includes("\n")) return
      clearTimeout(timeout)
      assert.deepEqual(JSON.parse(output.trim()), { change: "ready" })
      child.once("exit", code => {
        assert.equal(code, 0)
        resolve()
      })
      child.kill("SIGTERM")
    })
    child.once("error", error => {
      clearTimeout(timeout)
      reject(error)
    })
  }))
})

test("demo CLI accepts the terminal commands emitted by the plugin", () => {
  withState(stateDir => {
    for (const args of [
      ["tui", "--instance", "omarchy"],
      ["tui", "--instance", "omarchy", "--screener"],
      ["tui", "--instance", "omarchy", "--screener", "--remote"],
      ["--account", "1001", "tui", "--instance", "omarchy", "--topic", "501"],
      ["--account", "1001", "tui", "--instance", "omarchy", "--topic", "501", "--topic-title", "Plans for Friday", "--remote"]
    ]) {
      const result = demo(args, stateDir)
      assert.equal(result.status, 0, result.stderr)
    }
  })
})

test("demo CLI rejects commands outside the plugin contract", () => {
  withState(stateDir => {
    for (const args of [
      ["box", "feed", "--json"],
      ["box", "imbox", "--json"],
      ["account", "list"],
      ["account", "list", "--json", "unexpected"],
      ["accounts", "list"],
      ["accounts", "list", "--json", "unexpected"],
      ["nonsense", "watch"],
      ["bogus", "tui"],
      ["tui", "--instance", "other"],
      ["tui", "--instance", "omarchy", "--remote"],
      ["tui", "--instance", "omarchy", "--topic", "501", "--screener"],
      ["tui", "--instance", "omarchy", "--screener", "--topic-title", "Plans for Friday"],
      ["seen", "501", "--json"]
    ]) {
      const result = demo(args, stateDir)
      assert.notEqual(result.status, 0)
      assert.match(result.stderr, /Unsupported demo HEY CLI command/)
    }
  })
})

test("demo CLI answers the tabs, reader, Screener, search and menu with parseable data", () => {
  withState(stateDir => {
    for (const box of ["asidebox", "laterbox", "bubblebox"]) {
      const command = Model.keptBoxCommand(box, 50, true)
      const args = command.slice(command.indexOf("hey") + 1)
      const parsed = Model.parseNotifications(demo(args, stateDir).stdout, 50, [{ id: "1001" }, { id: "1002" }, { id: "1003" }])
      assert.equal(parsed.ok, true, box)
      assert.ok(parsed.items.length > 0, box)
    }

    const thread = ThreadView.parseThread(demo(["thread", "read", "9501", "--json", "--account=1001"], stateDir).stdout)
    assert.equal(thread.ok, true)
    assert.equal(thread.messages.length, 3)
    assert.equal(ThreadView.parseThread(demo(["thread", "read", "9502", "--json"], stateDir).stdout).messages.length, 1)

    const screener = RowMenu.parseScreener(demo(["screener", "list", "--json"], stateDir).stdout)
    assert.equal(screener.length, 2)
    assert.equal(screener[0].screener, true)

    const me = Search.myAddresses(demo(["account", "list", "--json"], stateDir).stdout, demo(["contact", "list", "--all", "--json"], stateDir).stdout)
    assert.ok(me.includes("alex.rivera@hey.com"))
    const fromMe = Search.parseResults(demo(["search", "--from=alex.rivera@hey.com", "--json"], stateDir).stdout)
    assert.equal(fromMe.length, 1)
    assert.equal(Search.parseResults(demo(["search", "plans", "--json"], stateDir).stdout)[0].title, "Plans for Friday")

    assert.equal(RowMenu.parseCollections(demo(["collection", "list", "--json"], stateDir).stdout).length, 2)
    assert.equal(RowMenu.parseWorkflow(demo(["workflow", "view", "3", "--json"], stateDir).stdout).stages.length, 2)
  })
})

test("demo has labels and collections to show, searches by label, and takes filing quietly", () => {
  withState(stateDir => {
    assert.deepEqual(successfulJson(["label", "list", "--json"], stateDir).data.map(l => l.name), ["Receipts", "Travel", "Studio", "Family"])
    const trip = successfulJson(["collection", "view", "2", "--all", "--json"], stateDir).data
    assert.equal(trip.name, "Trip planning")
    assert.deepEqual(trip.postings.map(p => p.name).sort(), ["Plans for Friday", "Your train tickets are confirmed"])
    const receipts = successfulJson(["search", "--label=Receipts", "--json"], stateDir).data
    assert.deepEqual(receipts.map(r => r.subject).sort(), ["Invoice INV-2041 paid", "Receipt for your order", "Your August statement"])
    for (const args of [["seen", "631", "--account=1001"], ["move", "631", "--to=imbox"], ["contact", "deliver", "7015", "--to=feed"], ["label", "add", "504", "--to=21"]]) {
      assert.equal(successfulJson([...args, "--json"], stateDir).data, null)
    }
    // Every sender is a contact with an address, as HEY's are.
    const imbox = successfulJson(["box", "imbox", "--limit", "50", "--json"], stateDir)
    const first = (imbox.data.postings || imbox.data)[0]
    assert.ok(first.creator.id && first.creator.email_address)
  })
})
