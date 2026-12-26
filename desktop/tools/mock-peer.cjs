/**
 * 假对端（Mock peer）：模拟一台手机端 LocalSend / 邻传 客户端
 * - UDP 组播 224.0.0.167:53317 每 3 秒广播一次 announce（protocol=http，端口 54001）
 * - HTTP 提供 /api/localsend/v2/info、/register、/prepare-upload、/upload 与 /api/linsend/message、/clipboard
 * 用于验证：自动发现、聊天发送、文件发送、剪贴板同步
 */
const http = require("http");
const dgram = require("dgram");
const fs = require("fs");
const path = require("path");

const PORT = 54001;
const OUT = path.join(__dirname, "mock-received");
fs.mkdirSync(OUT, { recursive: true });

const info = {
  alias: "Mock 小米手机",
  version: "2.1",
  deviceModel: "Xiaomi 14",
  deviceType: "mobile",
  fingerprint: "mock-phone-0001",
  port: PORT,
  protocol: "http",
  download: false,
  lscode: "889900",
};

function log(...args) {
  const line = `[${new Date().toISOString()}] ${args.join(" ")}`;
  console.log(line);
  fs.appendFileSync(path.join(__dirname, "mock.log"), line + "\n");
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
    if (url.pathname === "/api/linsend/message") {
      const body = json();
      log("  ★ 收到聊天消息:", JSON.stringify(body?.text));
      fs.appendFileSync(
        path.join(__dirname, "mock-messages.txt"),
        `${new Date().toISOString()}\t${body?.info?.alias}\t${body?.text}\n`
      );
      res.writeHead(200, { "content-type": "application/json" }).end("{}");
      return;
    }
    if (url.pathname === "/api/linsend/clipboard") {
      const body = json();
      log("  ★ 收到剪贴板:", JSON.stringify(body?.text?.slice(0, 60)));
      fs.appendFileSync(
        path.join(__dirname, "mock-clipboard.txt"),
        `${new Date().toISOString()}\t${body?.info?.alias}\t${body?.text}\n`
      );
      res.writeHead(200, { "content-type": "application/json" }).end("{}");
      return;
    }
    if (url.pathname === "/api/localsend/v2/prepare-upload") {
      const body = json();
      const files = body?.files || {};
      log("  ★ 收到文件请求:", Object.values(files).map((f) => f.fileName).join(", "));
      const tokens = {};
      for (const id of Object.keys(files)) tokens[id] = "mock-token-" + id;
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify({ sessionId: "mock-session-1", files: tokens }));
    }
    if (url.pathname === "/api/localsend/v2/upload") {
      const fileId = url.searchParams.get("fileId");
      const target = path.join(OUT, `file-${fileId}.bin`);
      fs.writeFileSync(target, raw);
      log("  ★ 收到文件:", target, raw.length, "bytes");
      res.writeHead(200).end();
      return;
    }
    res.writeHead(404).end();
  });
});

server.listen(PORT, "0.0.0.0", () => log("mock http listening on", PORT));

const sock = dgram.createSocket({ type: "udp4", reuseAddr: true });
sock.on("error", (e) => log("udp error", e.message));
sock.bind(53317, () => {
  try {
    sock.addMembership("224.0.0.167");
    sock.setMulticastLoopback(true);
    sock.setMulticastTTL(2);
  } catch (e) {
    log("membership failed", e.message);
  }
  log("udp bound 53317, announcing as", info.alias);
  setInterval(() => {
    const buf = Buffer.from(JSON.stringify({ ...info, announce: true }));
    sock.send(buf, 0, buf.length, 53317, "224.0.0.167", (err) => {
      if (err) log("announce err", err.message);
    });
  }, 3000);
});

sock.on("message", (msg, rinfo) => {
  try {
    const data = JSON.parse(msg.toString());
    if (data.fingerprint && data.fingerprint !== info.fingerprint) {
      log("announce from", data.alias, rinfo.address, data.port);
    }
  } catch {}
});
