DELETE FROM mysql.user WHERE user='';
CREATE DATABASE IF NOT EXISTS demo_app CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'demo_user'@'localhost' IDENTIFIED BY 'DemoApp123!';
CREATE USER IF NOT EXISTS 'demo_user'@'127.0.0.1' IDENTIFIED BY 'DemoApp123!';
GRANT ALL PRIVILEGES ON demo_app.* TO 'demo_user'@'localhost';
GRANT ALL PRIVILEGES ON demo_app.* TO 'demo_user'@'127.0.0.1';
USE demo_app;
CREATE TABLE IF NOT EXISTS demo_posts (
  id INT AUTO_INCREMENT PRIMARY KEY,
  title VARCHAR(160) NOT NULL,
  category VARCHAR(48) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO demo_posts (title, category) VALUES
  ('欢迎体验 AcePanel × Leaflow Sandbox 在线演示环境', '指南'),
  ('LNMP 栈（Nginx 1.30 + PHP 8.4 + MariaDB 11.4 + Redis 8）已就绪', '环境'),
  ('独立 MicroVM 硬件隔离：支持原生 systemd 与 Docker-in-Sandbox', '架构'),
  ('可在「文件管理」修改演示站代码并实时刷新预览', '玩法');
FLUSH PRIVILEGES;
