/**
 * 模拟「守规矩的发送端」：读 prepare-upload 返回的 offsets，用 Range 头从断点续传。
 * 用法: node tools/push-range.cjs [目标IP] [文件路径]
 */
const https = require("https");
const fs = require("fs");
const path = require("path");

const HOST = process.argv[2] || "192.168.4.223";
const PORT = 53317;
const FILE = process.argv[3] || path.join(__dirname, "payload", "big.bin");

const agent = new https.Agent({ rejectUnauthorized: false, keepAlive: true });
const log = (...a) => console.log(`[${new Date().toISOString()}]`, ...a);

function req(method, p, body, extraHeaders = {}, timeoutMs = 300000) {
  return new Promise((resolve, reject) => {
    const headers = { ...extraHeaders };
    if (body && !Buffer.isBuffer(body)) {
      body = Buffer.from(JSON.stringify(body));
      headers["content-type"] = "application/json";
    }
    if (body) headers["content-length"] = body.length;
    const r = https.request(
      { host: HOST, port: PORT, path: p, method, agent, headers, timeout: timeoutMs },
      (res) => {
        const chunks = [];
        res.on("data", (c) => chunks.push(c));
        res.on("end", () => resolve({ status: res.statusCode, body: Buffer.concat(chunks).toString("utf8") }));
      }
    );
    r.on("timeout", () => r.destroy(new Error("请求超时")));
    r.on("error", reject);
    if (body) r.write(body);
    r.end();
  });
}

const sender = {
  alias: "Mock 小米手机",
  version: "2.1",
  deviceModel: "Xiaomi 14",
  deviceType: "mobile",
  fingerprint: "mock-phone-0001",
  port: 54001,
  protocol: "http",
  download: false,
};

(async () => {
  const buf = fs.readFileSync(FILE);
  const name = path.basename(FILE);
  log("推送", name, buf.length, "bytes →", HOST);
  const prep = await req("POST", "/api/localsend/v2/prepare-upload", {
    info: sender,
    files: { "1": { id: "1", fileName: name, size: buf.length, fileType: "application/octet-stream" } },
    preview: false,
  });
  log("prepare-upload ->", prep.status, prep.body.slice(0, 300));
  if (prep.status !== 200) return;
  const data = JSON.parse(prep.body);
  const token = data.files["1"];
  const offset = Number((data.offsets && data.offsets["1"]) || 0);
  log("offset =", offset);
  const slice = offset > 0 ? buf.subarray(offset) : buf;
  const headers = { "content-type": "application/octet-stream" };
  if (offset > 0) headers["range"] = `bytes=${offset}-`;
  const up = await req(
    "POST",
    `/api/localsend/v2/upload?sessionId=${encodeURIComponent(data.sessionId)}&fileId=1&token=${encodeURIComponent(token)}`,
    slice,
    headers
  );
  log("upload ->", up.status, up.body.slice(0, 200));
})();
