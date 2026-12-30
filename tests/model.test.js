// Run: node tests/model.test.js
const fs = require("fs"), assert = require("assert"), path = require("path")
const src = fs.readFileSync(path.join(__dirname, "../Model.js"), "utf8").replace(".pragma library", "")
const M = new Function(src + "; return {base64, basicAuth, normalizeBase, rpcUrl, parseTorrents, formatSpeed, formatEta, parseConfig, atomicWriteCmd}")()

assert.strictEqual(M.base64("user:secret"), Buffer.from("user:secret").toString("base64"))
assert.strictEqual(M.base64("pä:ß€"), Buffer.from("pä:ß€").toString("base64"))
assert.strictEqual(M.basicAuth("user", "secret"), "Basic dXNlcjpzZWNyZXQ=")
assert.strictEqual(M.rpcUrl("nas:9091"), "http://nas:9091/transmission/rpc")
assert.strictEqual(M.rpcUrl("https://h:9091/transmission/rpc"), "https://h:9091/transmission/rpc")
assert.strictEqual(M.rpcUrl("http://h:9091/transmission/web/"), "http://h:9091/transmission/rpc")
assert.strictEqual(M.rpcUrl("ftp://h"), "")
assert.strictEqual(M.rpcUrl(""), "")
assert.strictEqual(M.formatSpeed(0, true), "0B")
assert.strictEqual(M.formatSpeed(1234567, true), "1.2M")
assert.strictEqual(M.formatSpeed(1234567), "1.2 MB/s")
assert.strictEqual(M.formatSpeed(512), "512 B/s")
assert.strictEqual(M.formatEta(-1), "")
assert.strictEqual(M.formatEta(125), "2m")
const reply = JSON.stringify({ result: "success", arguments: { torrents: [
  { id: 1, name: "<img src=x>", status: 4, percentDone: 0.5, rateDownload: 2000, rateUpload: 10, eta: 60 },
  { id: 2, name: "done", status: 6, percentDone: 1, rateDownload: 0, rateUpload: 500 },
  { id: 3, name: "wait", status: 3, percentDone: 0, rateDownload: 0, rateUpload: 0, eta: -1 } ] } })
const p = M.parseTorrents(reply)
assert.strictEqual(p.down, 2000); assert.strictEqual(p.up, 510); assert.strictEqual(p.total, 1)
assert.strictEqual(p.running.length, 1); assert.strictEqual(p.running[0].id, 1)
assert.strictEqual(M.parseTorrents("garbage"), null)
assert.strictEqual(M.parseTorrents('{"result":"fail"}'), null)
assert.deepStrictEqual(M.parseConfig("nope"), { url: "", username: "", password: "" })
// Every catalog has the English keys, and keeps the %1 placeholders.
const i18n = path.join(__dirname, "../i18n")
const load = f => JSON.parse(fs.readFileSync(path.join(i18n, f), "utf8"))
const en = load("en.json")
for (const file of fs.readdirSync(i18n)) {
  const c = load(file)
  assert.deepStrictEqual(Object.keys(c).sort(), Object.keys(en).sort(), file)
  for (const key of ["more", "eta"]) assert.ok(c[key].includes("%1"), file + " " + key)
  assert.ok(c.downloads.other.includes("%1"), file + " downloads")
}
console.log("ok")
