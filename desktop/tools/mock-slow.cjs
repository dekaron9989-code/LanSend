/**
 * 慢速接收端（限速 ~300KB/s），用来看进度行上的「速度 / 剩余时间」
 */
const http = require("http");
const dgram = require("dgram");
const fs = require("fs");
const path = require("path");

const PORT = 54006;
const OUT = path.join(__dirname, "mock-slow-received");
fs.mkdirSync(OUT, { recursive: true });

const info = {
  alias: "慢速机",
  version: "2.0",
  deviceModel: "slow",
  deviceType: "desktop",
  fingerprint: "mock-slow-0001",
  port: PORT,
  protocol: "http",
  download: false,
};

function log(...a) {
  const line = `[${new Date().toISOString()}] ${a.join(" ")}`;
  console.log(line);
  fs.appendFileSync(path.join(__dirname, "mock-slow.log"), line + "\n");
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
      let files = {};
      try {
        files = JSON.parse(Buffer.concat(chunks).toString("utf8")).files || {};
      } catch {}
      const tokens = {};
      for (const id of Object.keys(files)) tokens[id] = "slow-" + id;
      log("prepare-upload ok,", Object.keys(files).length, "files");
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ sessionId: "slow-session", files: tokens }));
    });
    return;
  }
  if (url.pathname === "/api/localsend/v2/upload") {
    const fileId = url.searchParams.get("fileId") || "x";
    const target = path.join(OUT, `upload-${fileId}.bin`);
    const fd = fs.openSync(target, "w");
    let total = 0;
    log("upload start", fileId);
    // 限速：每读 64KB 睡 200ms ≈ 320KB/s
    req.on("data", (chunk) => {
      req.pause();
      fs.writeSync(fd, chunk);
      total += chunk.length;
      setTimeout(() => req.resume(), 200);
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
  log("slow peer listening on", PORT);
  const sock = dgram.createSocket("udp4");
  const payload = Buffer.from(JSON.stringify({ ...info, announcement: true, announce: true }));
  setInterval(() => {
    try {
      sock.send(payload, 0, payload.length, 53317, "224.0.0.167");
    } catch {}
  }, 3000);
});
