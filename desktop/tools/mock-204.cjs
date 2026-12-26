/**
 * 模拟「荣耀手机」对端，但 prepare-upload 一律回 204 No Content（LocalSend 1.19 的
 * PrepareUploadDecisionV2::Accept(空集) 语义：对方说「我不需要你上传任何文件」）。
 * 用来回归：桌面端发文字时不能再把 204 判成失败。
 */
const http = require("http");
const dgram = require("dgram");
const fs = require("fs");
const path = require("path");

const PORT = 54004;
const LOG = path.join(__dirname, "mock-204.log");

const info = {
  alias: "荣耀手机204",
  version: "2.1",
  deviceModel: "HONOR BVL-AN00",
  deviceType: "mobile",
  fingerprint: "mock-204-0001",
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
    log("HTTP", req.method, url.pathname, raw.length ? `body=${raw.length}B` : "");
    if (url.pathname === "/api/localsend/v2/info") {
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify(info));
    }
    if (url.pathname === "/api/localsend/v2/register") {
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify({ alias: info.alias, version: info.version }));
    }
    if (url.pathname === "/api/localsend/v2/prepare-upload") {
      let body = {};
      try {
        body = JSON.parse(raw.toString("utf8"));
      } catch {}
      log("  · files =", JSON.stringify(Object.values(body.files || {}).map((f) => [f.fileName, f.fileType, f.preview])));
      log("  ★ 回 204（不接受任何文件 = 聊天消息已收下）");
      res.writeHead(204).end();
      return;
    }
    if (url.pathname === "/api/localsend/v2/upload") {
      log("  ✗ 不该发生：收到 upload（204 之后不该上传）");
      res.writeHead(200).end();
      return;
    }
    log("  ✗ 404", url.pathname);
    res.writeHead(404).end();
  });
});

server.listen(PORT, "0.0.0.0", () => log("mock-204 listening on", PORT));

const sock = dgram.createSocket("udp4");
const payload = Buffer.from(JSON.stringify({ ...info, announcement: true, announce: true, port: PORT }));
setInterval(() => {
  try {
    sock.send(payload, 0, payload.length, 53317, "224.0.0.167");
  } catch {}
}, 3000);
