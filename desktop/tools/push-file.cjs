/**
 * 主动向邻传（LinSend）推送一个文件，用于验证「接收文件」全链路。
 * 用法: node tools/push-file.cjs [目标IP] [文件路径]
 * 默认目标 192.168.4.78:53317，默认文件 tools/payload/test.txt
 */
const https = require("https");
const fs = require("fs");
const path = require("path");

const HOST = process.argv[2] || "192.168.4.78";
const PORT = 53317;
const FILE = process.argv[3] || path.join(__dirname, "payload", "test.txt");

const agent = new https.Agent({ rejectUnauthorized: false, keepAlive: true });
function log(...a) {
  const line = `[${new Date().toISOString()}] ${a.join(" ")}`;
  console.log(line);
  fs.appendFileSync(path.join(__dirname, "push.log"), line + "\n");
}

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
    r.on("timeout", () => { r.destroy(new Error("请求超时")); });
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
  const size = fs.statSync(FILE).size;
  const fileName = path.basename(FILE);
  log("推送文件", fileName, size, "bytes →", HOST);
  const prep = await req("POST", "/api/localsend/v2/prepare-upload", {
    info: sender,
    files: { "1": { id: "1", fileName, size, fileType: "text/plain" } },
    preview: false,
  });
  log("prepare-upload ->", prep.status, prep.body.slice(0, 300));
  if (prep.status !== 200) {
    log("被拒绝或失败，结束");
    return;
  }
  const data = JSON.parse(prep.body);
  const token = data.files["1"];
  const up = await req(
    "POST",
    `/api/localsend/v2/upload?sessionId=${encodeURIComponent(data.sessionId)}&fileId=1&token=${encodeURIComponent(token)}`,
    fs.readFileSync(FILE),
    { "content-type": "application/octet-stream" }
  );
  log("upload ->", up.status, up.body.slice(0, 200));
})();
