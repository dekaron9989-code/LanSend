/**
 * 校验和 / 任务栏进度 用接收端：
 * - prepare-upload 时把收到的 files（含 sha256）原文落盘，供断言发送端有没有带校验和
 * - upload 限速 ~200KB/s，方便截图看 Windows 任务栏进度（绿条）
 */
const http = require("http");
const dgram = require("dgram");
const fs = require("fs");
const path = require("path");

const PORT = 54007;
const OUT = path.join(__dirname, "mock-cs-received");
fs.mkdirSync(OUT, { recursive: true });

const info = {
  alias: "校验机",
  version: "2.1",
  deviceModel: "cs",
  deviceType: "desktop",
  fingerprint: "mock-cs-0001",
  port: PORT,
  protocol: "http",
  download: false,
};

function log(...a) {
  const line = `[${new Date().toISOString()}] ${a.join(" ")}`;
  console.log(line);
  fs.appendFileSync(path.join(__dirname, "mock-cs.log"), line + "\n");
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, `http://localhost:${PORT}`);

  if (url.pathname === "/api/localsend/v2/info") {
    res.writeHead(200, { "content-type": "application/json" });
    return res.end(JSON.stringify(info));
  }
  if (url.pathname === "/api/localsend/v2/register") {
    res.writeHead(200).end();
    return;
  }
  if (url.pathname === "/api/localsend/v2/prepare-upload") {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => {
      const raw = Buffer.concat(chunks).toString("utf8");
      fs.writeFileSync(path.join(__dirname, "mock-cs-prepare.json"), raw);
      let files = {};
      try {
        files = JSON.parse(raw).files || {};
      } catch {}
      const tokens = {};
      for (const id of Object.keys(files)) tokens[id] = "cs-" + id;
      for (const [id, f] of Object.entries(files)) {
        log("prepare file", id, f.fileName, f.size, "sha256=", f.sha256 || "(none)");
      }
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ sessionId: "cs-session", files: tokens }));
    });
    return;
  }
  if (url.pathname === "/api/localsend/v2/upload") {
    const fileId = url.searchParams.get("fileId") || "x";
    const target = path.join(OUT, `upload-${fileId}.bin`);
    const fd = fs.openSync(target, "w");
    let total = 0;
    log("upload start", fileId);
    req.on("data", (chunk) => {
      req.pause();
      fs.writeSync(fd, chunk);
      total += chunk.length;
      setTimeout(() => req.resume(), 300);
    });
    req.on("end", () => {
      fs.closeSync(fd);
      log("upload done", fileId, total, "bytes");
      res.writeHead(200).end();
    });
    return;
  }
  res.writeHead(404).end();
});

server.listen(PORT, "0.0.0.0", () => {
  log("cs peer listening on", PORT);
  const sock = dgram.createSocket("udp4");
  const payload = Buffer.from(JSON.stringify({ ...info, announcement: true, announce: true }));
  setInterval(() => {
    try {
      sock.send(payload, 0, payload.length, 53317, "224.0.0.167");
    } catch {}
  }, 3000);
});
