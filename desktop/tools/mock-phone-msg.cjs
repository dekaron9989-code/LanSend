/**
 * 模拟 LanSend 安卓端（LocalSend 1.19 Dart 侧）收到「聊天消息」时的应答
 * - prepare-upload 判定为消息后 accept 0 个文件，Dart 侧把 sessionId 序列化成 null
 * - 用来回归「桌面端报 error decoding response body」这个问题
 */
const http = require("http");
const dgram = require("dgram");
const fs = require("fs");
const path = require("path");

const PORT = 54003;
const LOG = path.join(__dirname, "mock-phone-msg.log");

const info = {
  alias: "手机消息模拟",
  version: "2.2",
  deviceModel: "PJD110",
  deviceType: "mobile",
  fingerprint: "mock-phone-msg-01",
  port: PORT,
  protocol: "http",
  download: false,
};

function log(...args) {
  const line = `[${new Date().toISOString()}] ${args.join(" ")}`;
  console.log(line);
  fs.appendFileSync(LOG, line + "\n");
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, `http://localhost:${PORT}`);
  const chunks = [];
  req.on("data", (c) => chunks.push(c));
  req.on("end", () => {
    const raw = Buffer.concat(chunks);
    const json = () => {
      try {
        return JSON.parse(raw.toString("utf8"));
      } catch {
        return null;
      }
    };
    log("HTTP", req.method, url.pathname, raw.length ? `body=${raw.length}B` : "");

    if (url.pathname === "/api/localsend/v2/info") {
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify(info));
    }
    if (url.pathname === "/api/localsend/v2/register") {
      log("  register from", json()?.alias);
      res.writeHead(200).end();
      return;
    }
    if (url.pathname === "/api/localsend/v2/prepare-upload") {
      const body = json() || {};
      const files = body.files || {};
      for (const f of Object.values(files)) {
        log("  · file", f.fileName, "| fileType =", f.fileType, "| preview =", JSON.stringify(f.preview));
      }
      // 安卓端 acceptFileRequest({}) 的真实应答：sessionId 为 null，files 为空
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify({ sessionId: null, files: {} }));
    }
    log("  ✗ 404", url.pathname);
    res.writeHead(404).end();
  });
});

server.listen(PORT, "0.0.0.0", () => log("phone-message mock listening on", PORT));

const sock = dgram.createSocket("udp4");
const payload = Buffer.from(JSON.stringify({ ...info, announcement: true, announce: true, port: PORT }));
setInterval(() => {
  try {
    sock.send(payload, 0, payload.length, 53317, "224.0.0.167");
  } catch {}
}, 3000);
