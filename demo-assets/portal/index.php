<?php
header('Content-Type: text/html; charset=utf-8');

$phpVersion = PHP_VERSION;
$sapi = PHP_SAPI;
$hostname = gethostname();

// 1. MariaDB live check
$dbStatus = 'Disconnected';
$dbVersion = '-';
$posts = [];
try {
    $pdo = new PDO('mysql:unix_socket=/tmp/mysql.sock;dbname=demo_app;charset=utf8mb4', 'demo_user', 'DemoApp123!', [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_TIMEOUT => 2,
    ]);
    $dbVersion = $pdo->query('SELECT VERSION()')->fetchColumn();
    $posts = $pdo->query('SELECT id, title, category, created_at FROM demo_posts ORDER BY id ASC LIMIT 5')->fetchAll(PDO::FETCH_ASSOC);
    $dbStatus = 'Connected';
} catch (Throwable $e) {
    $dbStatus = 'Error: ' . $e->getMessage();
}

// 2. Redis live check
$redisStatus = 'Disconnected';
$redisVersion = '-';
$visitors = '-';
try {
    if (class_exists('Redis')) {
        $r = new Redis();
        $r->connect('127.0.0.1', 6379, 1.5);
        $info = $r->info('server');
        $redisVersion = $info['redis_version'] ?? 'ok';
        $visitors = $r->incr('demo:visitors');
        $redisStatus = 'Connected';
    } else {
        $redisStatus = 'php-redis extension missing';
    }
} catch (Throwable $e) {
    $redisStatus = 'Error: ' . $e->getMessage();
}

// 3. Node.js project check
$nodeInfo = @file_get_contents('http://127.0.0.1:3001/health');
$nodeData = $nodeInfo ? json_decode($nodeInfo, true) : null;

// 4. Docker whoami container check
$dockerInfo = @file_get_contents('http://127.0.0.1:8081/api');
$dockerData = $dockerInfo ? json_decode($dockerInfo, true) : null;
?>
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>AcePanel × Leaflow Sandbox Live Demo</title>
  <style>
    * { box-sizing: border-box; }
    body { margin: 0; padding: 32px 16px; background: #0f172a; color: #e2e8f0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
    .wrap { max-width: 900px; margin: 0 auto; }
    h1 { margin: 0 0 8px; font-size: 28px; color: #f8fafc; }
    .sub { color: #94a3b8; margin: 0 0 24px; }
    .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(250px, 1fr)); gap: 16px; margin-bottom: 24px; }
    .card { background: #1e293b; border: 1px solid #334155; border-radius: 12px; padding: 18px; }
    .card h2 { margin: 0 0 10px; font-size: 15px; color: #94a3b8; text-transform: uppercase; letter-spacing: .04em; }
    .val { font-size: 20px; font-weight: 600; color: #38bdf8; margin-bottom: 6px; }
    .ok { color: #4ade80; font-size: 13px; }
    .err { color: #f87171; font-size: 13px; }
    table { width: 100%; border-collapse: collapse; margin-top: 8px; font-size: 14px; }
    th, td { text-align: left; padding: 8px 10px; border-bottom: 1px solid #334155; }
    th { color: #94a3b8; font-weight: 500; }
    code { background: #0f172a; padding: 2px 6px; border-radius: 4px; color: #7dd3fc; font-size: 13px; }
  </style>
</head>
<body>
  <div class="wrap">
    <h1>AcePanel × Leaflow Sandbox 全栈演示站</h1>
    <p class="sub">当前页面由运行在独立 MicroVM 沙箱内的 <strong>Nginx + PHP-FPM 8.4 + MariaDB + Redis + Node.js + Docker</strong> 实时渲染。</p>

    <div class="grid">
      <div class="card">
        <h2>Web &amp; PHP-FPM</h2>
        <div class="val">PHP <?= htmlspecialchars($phpVersion) ?></div>
        <div class="ok">● SAPI: <?= htmlspecialchars($sapi) ?> · Host: <?= htmlspecialchars($hostname) ?></div>
      </div>
      <div class="card">
        <h2>MariaDB 数据库</h2>
        <div class="val"><?= htmlspecialchars($dbVersion) ?></div>
        <div class="<?= $dbStatus === 'Connected' ? 'ok' : 'err' ?>">● <?= htmlspecialchars($dbStatus) ?> (demo_app)</div>
      </div>
      <div class="card">
        <h2>Redis 缓存</h2>
        <div class="val">v<?= htmlspecialchars($redisVersion) ?></div>
        <div class="<?= $redisStatus === 'Connected' ? 'ok' : 'err' ?>">● <?= htmlspecialchars($redisStatus) ?> · 访问计数: <?= htmlspecialchars((string)$visitors) ?></div>
      </div>
      <div class="card">
        <h2>Node.js 项目</h2>
        <div class="val"><?= htmlspecialchars($nodeData['node'] ?? 'Offline') ?></div>
        <div class="<?= $nodeData ? 'ok' : 'err' ?>">● <?= $nodeData ? 'Running on :3001 (systemd)' : 'Not reachable' ?></div>
      </div>
      <div class="card">
        <h2>Docker-in-MicroVM</h2>
        <div class="val"><?= htmlspecialchars($dockerData['hostname'] ?? 'Offline') ?></div>
        <div class="<?= $dockerData ? 'ok' : 'err' ?>">● <?= $dockerData ? 'demo-whoami container alive (:8081)' : 'Not reachable' ?></div>
      </div>
    </div>

    <div class="card">
      <h2>MariaDB 实时查询（demo_app.demo_posts）</h2>
      <table>
        <thead><tr><th>ID</th><th>标题</th><th>分类</th><th>创建时间</th></tr></thead>
        <tbody>
          <?php foreach ($posts as $row): ?>
            <tr>
              <td><?= (int)$row['id'] ?></td>
              <td><?= htmlspecialchars($row['title']) ?></td>
              <td><?= htmlspecialchars($row['category']) ?></td>
              <td><?= htmlspecialchars($row['created_at']) ?></td>
            </tr>
          <?php endforeach; ?>
        </tbody>
      </table>
      <p style="margin:14px 0 0;color:#94a3b8;font-size:13px;">
        提示：在 AcePanel「文件管理」中编辑 <code>/opt/ace/sites/demo-portal/public/index.php</code> 保存后刷新本页，即可看到实时修改效果。
      </p>
    </div>
  </div>
</body>
</html>
