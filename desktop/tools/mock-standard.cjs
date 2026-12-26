/**
 * 标准 LocalSend 对端（模拟「闪电藤 / 虾传 / 官方 LocalSend」手机端）
 * - 只有 /api/localsend/v2/* 四个标准端点，没有 /api/linsend/*（私有扩展）
 * - announce 里不带 lscode，用来验证「文字自动降级成 txt 文件」这条链路
 */
const http = require("http");
const dgram = require("dgram");
const fs = require("fs");
const path = require("path");

const PORT = 54002;
const OUT = path.join(__dirname, "mock-standard-received");
fs.mkdirSync(OUT, { recursive: true });

const info = {
  alias: "闪电藤测试机",
  version: "2.0",
  deviceModel: "HONOR MAG-AN00",
  deviceType: "mobile",
  fingerprint: "mock-standard-0001",
  port: PORT,
  protocol: "http",
  download: false,
};

function log(...args) {
  const line = `[${new Date().toISOString()}] ${args.join(" ")}`;
  console.log(line);
  fs.appendFileSync(path.join(__dirname, "mock-standard.log"), line + "\n");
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
      log("  · info.fingerprint =", body.info?.fingerprint, "| version =", body.info?.version);
      for (const f of Object.values(files)) log("  · file", f.fileName, "| fileType =", f.fileType, "| preview =", JSON.stringify(f.preview));
      const names = Object.values(files).map((f) => `${f.fileName}(${f.size}B)`);
      log("  ★ 收到文件请求:", names.join(", "));
      const tokens = {};
      for (const id of Object.keys(files)) tokens[id] = "std-token-" + id;
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify({ sessionId: "std-session-1", files: tokens }));
    }
    if (url.pathname === "/api/localsend/v2/upload") {
      const fileId = url.searchParams.get("fileId");
      const target = path.join(OUT, `upload-${fileId}.bin`);
      fs.writeFileSync(target, raw);
      log("  ★ 收到文件:", target, raw.length, "bytes", "前 60 字节:", JSON.stringify(raw.toString("utf8").slice(0, 60)));
      res.writeHead(200).end();
      return;
    }
    // 其它一律 404：模拟标准客户端没有 /api/linsend/*
    log("  ✗ 404", url.pathname);
    res.writeHead(404).end();
  });
});

server.listen(PORT, "0.0.0.0", () => log("standard peer listening on", PORT));

/* ---- 组播 announce（让邻传能自动发现这台「闪电藤」） ---- */
const sock = dgram.createSocket("udp4");
const payload = Buffer.from(
  JSON.stringify({ ...info, announcement: true, announce: true, port: PORT })
);
setInterval(() => {
  try {
    sock.send(payload, 0, payload.length, 53317, "224.0.0.167");
  } catch {}
}, 3000);
