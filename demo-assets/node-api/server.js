const http = require("http");
const os = require("os");

const port = Number(process.env.PORT || 3001);
const server = http.createServer((req, res) => {
  res.setHeader("Content-Type", "application/json; charset=utf-8");
  res.end(JSON.stringify({
    service: "demo-node-api",
    status: "ok",
    node: process.version,
    hostname: os.hostname(),
    uptime_seconds: Math.round(process.uptime()),
    path: req.url,
    timestamp: new Date().toISOString(),
  }));
});

server.listen(port, "127.0.0.1", () => {
  console.log(`[demo-node-api] listening on http://127.0.0.1:${port}`);
});
