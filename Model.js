.pragma library

// Pure helpers for the Transmission plugin: no QML types, so they run under node.

var MAX_TORRENTS = 2000
var MAX_NAME = 200
var MAX_SHOWN = 40

var B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

function utf8Bytes(text) {
  var s = unescape(encodeURIComponent(String(text || "")))
  var out = []
  for (var i = 0; i < s.length; i++) out.push(s.charCodeAt(i))
  return out
}

function utf8ByteLength(text) {
  return utf8Bytes(text).length
}

function base64(text) {
  var b = utf8Bytes(text), out = ""
  for (var i = 0; i < b.length; i += 3) {
    var n = (b[i] << 16) | ((b[i + 1] || 0) << 8) | (b[i + 2] || 0)
    out += B64[(n >> 18) & 63] + B64[(n >> 12) & 63]
    out += i + 1 < b.length ? B64[(n >> 6) & 63] : "="
    out += i + 2 < b.length ? B64[n & 63] : "="
  }
  return out
}

function basicAuth(user, pass) {
  if (!user && !pass) return ""
  return "Basic " + base64(String(user || "") + ":" + String(pass || ""))
}

// "nas:9091", "http://nas:9091/" and ".../transmission/rpc" all give
// the rpc endpoint. Anything that isn't http(s) gives "".
function normalizeBase(input) {
  var s = String(input || "").replace(/^\s+|\s+$/g, "")
  if (!s) return ""
  if (!/^[A-Za-z][A-Za-z0-9+.-]*:\/\//.test(s)) s = "http://" + s
  if (!/^https?:\/\/[^\s\/?#]+/i.test(s)) return ""
  s = s.replace(/[?#].*$/, "").replace(/\/+$/, "")
  s = s.replace(/\/transmission(\/rpc|\/web)?$/i, "")
  return s
}

function rpcUrl(input) {
  var base = normalizeBase(input)
  return base ? base + "/transmission/rpc" : ""
}

function hostLabel(input) {
  var base = normalizeBase(input)
  return base.replace(/^https?:\/\//i, "")
}

function parseConfig(text) {
  var data = {}
  try { data = JSON.parse(String(text || "{}")) || {} } catch (e) { data = {} }
  return {
    url: String(data.url || "").slice(0, 300),
    username: String(data.username || "").slice(0, 200),
    password: String(data.password || "").slice(0, 200)
  }
}

function serializeConfig(cfg) {
  return JSON.stringify({
    url: String(cfg.url || ""),
    username: String(cfg.username || ""),
    password: String(cfg.password || "")
  })
}

function atomicWriteCmd(dir, name, byteLength) {
  var script = 'umask 077; mkdir -p "$1" && head -c "$3" > "$1/$2.tmp" && mv "$1/$2.tmp" "$1/$2"'
  return ["sh", "-c", script, "sh", dir, name, String(byteLength)]
}

function num(v) {
  var n = Number(v)
  return isFinite(n) && n > 0 ? n : 0
}

// A torrent-get reply -> total speeds plus the active downloads.
// Only active downloads count: downloading (status 4) and moving data right now.
function parseTorrents(text) {
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return null }
  if (!data || data.result !== "success" || !data.arguments || !(data.arguments.torrents instanceof Array)) return null
  var list = data.arguments.torrents.slice(0, MAX_TORRENTS)
  var down = 0, up = 0, running = []
  for (var i = 0; i < list.length; i++) {
    var t = list[i] || {}
    down += num(t.rateDownload)
    up += num(t.rateUpload)
    if (t.status === 4 && num(t.rateDownload) > 0) {
      running.push({
        id: Number(t.id) || i,
        name: String(t.name || "").slice(0, MAX_NAME),
        queued: t.status === 3,
        percent: Math.max(0, Math.min(1, num(t.percentDone))),
        rate: num(t.rateDownload),
        eta: Number(t.eta)
      })
    }
  }
  running.sort(function(a, b) {
    if (a.queued !== b.queued) return a.queued ? 1 : -1
    return b.rate - a.rate
  })
  return { down: down, up: up, total: running.length, running: running.slice(0, MAX_SHOWN) }
}

function formatSpeed(bytes, compact) {
  var v = num(bytes)
  var units = ["B", "K", "M", "G", "T"]
  var i = 0
  while (v >= 1000 && i < units.length - 1) { v /= 1000; i++ }
  var text = (i === 0 || v >= 100) ? String(Math.round(v)) : v.toFixed(1)
  if (compact) return text + units[i]
  return text + " " + (i === 0 ? "B" : units[i] + "B") + "/s"
}

function formatEta(seconds) {
  var s = Number(seconds)
  if (!isFinite(s) || s < 0) return ""
  if (s < 60) return Math.max(1, Math.round(s)) + "s"
  if (s < 3600) return Math.round(s / 60) + "m"
  if (s < 86400) return Math.floor(s / 3600) + "h " + Math.round((s % 3600) / 60) + "m"
  return Math.floor(s / 86400) + "d " + Math.round((s % 86400) / 3600) + "h"
}
