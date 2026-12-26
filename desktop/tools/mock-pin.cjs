/**
 * 带 PIN 保护的标准 LocalSend 对端（验证发送端的 PIN 交互链路）
 * - prepare-upload 不带 ?pin=1234 一律 401，让 LanSend 弹 PIN 输入框
 * - 带对了 pin 才发 token，upload 收文件
 */
const http = require("http");
const dgram = require("dgram");
const fs = require("fs");
const path = require("path");

const PORT = 54005;
const PIN = "1234";
const OUT = path.join(__dirname, "mock-pin-received");
fs.mkdirSync(OUT, { recursive: true });

const info = {
  alias: "PIN测试机",
  version: "2.0",
  deviceModel: "HONOR MAG-AN00",
  deviceType: "mobile",
  fingerprint: "mock-pin-0001",
  port: PORT,
  protocol: "http",
  download: false,
};

function log(...args) {
  const line = `[${new Date().toISOString()}] ${args.join(" ")}`;
  console.log(line);
  fs.appendFileSync(path.join(__dirname, "mock-pin.log"), line + "\n");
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
    log("HTTP", req.method, url.pathname, url.search || "", raw.length ? `body=${raw.length}B` : "");

    if (url.pathname === "/api/localsend/v2/info") {
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify(info));
    }
    if (url.pathname === "/api/localsend/v2/register") {
      res.writeHead(200).end();
      return;
    }
    if (url.pathname === "/api/localsend/v2/prepare-upload") {
      const got = url.searchParams.get("pin") || "";
      if (got !== PIN) {
        log("  ✗ 401 pin 不对:", got || "(none)");
        res.writeHead(401, { "content-type": "application/json" });
        return res.end(JSON.stringify({ message: "PIN required" }));
      }
      const files = (json() || {}).files || {};
      const tokens = {};
      for (const id of Object.keys(files)) tokens[id] = "pin-token-" + id;
      log("  ✓ PIN 正确，同意接收:", Object.keys(files).length, "个文件");
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify({ sessionId: "pin-session-1", files: tokens }));
    }
    if (url.pathname === "/api/localsend/v2/upload") {
      const fileId = url.searchParams.get("fileId");
      const target = path.join(OUT, `upload-${fileId}.bin`);
      fs.writeFileSync(target, raw);
      log("  ★ 收到文件:", target, raw.length, "bytes", JSON.stringify(raw.toString("utf8").slice(0, 60)));
      res.writeHead(200).end();
      return;
    }
    if (url.pathname === "/api/linsend/ping") {
      res.writeHead(404).end();
      return;
    }
    log("  ✗ 404", url.pathname);
    res.writeHead(404).end();
  });
});

server.listen(PORT, "0.0.0.0", () => log("pin peer listening on", PORT, "pin =", PIN));

/* 组播 announce：让 LanSend 自动发现这台「PIN 测试机」 */
const sock = dgram.createSocket("udp4");
const payload = Buffer.from(JSON.stringify({ ...info, announcement: true, announce: true, port: PORT }));
setInterval(() => {
  try {
    sock.send(payload, 0, payload.length, 53317, "224.0.0.167");
  } catch {}
}, 3000);
