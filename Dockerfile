# syntax=docker/dockerfile:1.7
#
# Full-Stack AcePanel Demo Image for Leaflow Sandbox (CubeSandbox PVM MicroVM).
# Multi-stage parallel BuildKit build:
#   Stage 1 (nginx-builder): AcePanel official Nginx 1.30.9 (aws-lc, pcre2, http3, zstd, brotli, cache_purge, dav_ext)
#   Stage 2 (redis-builder): AcePanel official Redis 8.12.2 (TLS + systemd)
#   Stage 3 (runtime):       systemd PID 1 + envd + Docker 29 (loopback overlay2) + Nginx + MariaDB 11.4 (prebuilt)
#                            + Redis 8.12 + PHP 8.4-FPM + Node.js 22 + Python 3.10 + AcePanel 3.3.16 + live demo data
#
# Build:
#   docker build --platform linux/amd64 -t ghcr.io/ivampiresp/acepanel-demo-poc:v2 .

ARG CUBESANDBOX_BASE=ghcr.io/tencentcloud/cubesandbox-base:2026.16
ARG ACEPANEL_VERSION=3.3.16
ARG NGINX_VERSION=1.30.9
ARG MARIADB_VERSION=11.4.14
ARG REDIS_VERSION=8.12.2
ARG NODE_VERSION=22.24.0
ARG TARGETARCH=amd64

# ==============================================================================
# Stage 1: Build AcePanel-native Nginx (portable x86-64 flags, zero build tools in runtime)
# ==============================================================================
FROM ubuntu:22.04 AS nginx-builder

ARG NGINX_VERSION
ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl aria2 build-essential cmake ninja-build tar unzip p7zip-full \
        libgd3 libgd-dev git flex perl libonig-dev libsodium-dev libxml2-dev libxslt1-dev \
        bison libcurl4-openssl-dev libncurses5-dev libevent-dev libreadline-dev uuid-dev \
        libbrotli-dev icu-devtools libicu-dev openssl libssl-dev libzstd-dev \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd -f www && (id -u www >/dev/null 2>&1 || useradd -s /sbin/nologin -g www www)

RUN curl -fsSL https://dl.acepanel.net/nginx/install.sh -o /tmp/nginx-install.sh \
    && sed -i 's/-march=native -mtune=native/-march=x86-64 -mtune=generic/g' /tmp/nginx-install.sh \
    && sed -i 's/modprobe tls/modprobe tls || true/g' /tmp/nginx-install.sh \
    && sed -i 's/^quic_bpf on;/# quic_bpf on;/g' /tmp/nginx-install.sh \
    && sed -i 's/apt-get /true # apt-get /g; /^systemctl /d; /^acepanel /d' /tmp/nginx-install.sh \
    && bash /tmp/nginx-install.sh stable "${NGINX_VERSION}" \
    && rm -rf /opt/ace/server/nginx/src /tmp/nginx-install.sh \
    && /opt/ace/server/nginx/sbin/nginx -t -c /opt/ace/server/nginx/conf/nginx.conf

# ==============================================================================
# Stage 2: Build AcePanel-native Redis (TLS + systemd)
# ==============================================================================
FROM ubuntu:22.04 AS redis-builder

ARG REDIS_VERSION
ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl aria2 build-essential libsystemd-dev libssl-dev unzip \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd -f redis && (id -u redis >/dev/null 2>&1 || useradd -s /sbin/nologin -g redis redis)

RUN curl -fsSL https://dl.acepanel.net/redis/install.sh -o /tmp/redis-install.sh \
    && sed -i 's/apt-get /true # apt-get /g; /^systemctl /d; /^acepanel /d' /tmp/redis-install.sh \
    && bash /tmp/redis-install.sh stable "${REDIS_VERSION}" \
    && find /opt/ace/server/redis -mindepth 1 -maxdepth 1 ! -name bin ! -name redis.conf -exec rm -rf {} + \
    && rm -f /tmp/redis-install.sh

# ==============================================================================
# Stage 3: Final Runtime Image (CubeSandbox PVM MicroVM)
# ==============================================================================
FROM ${CUBESANDBOX_BASE}

ARG ACEPANEL_VERSION
ARG NGINX_VERSION
ARG MARIADB_VERSION
ARG REDIS_VERSION
ARG NODE_VERSION
ARG TARGETARCH
ARG DEBIAN_FRONTEND=noninteractive

ENV container=docker \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

# 1. Install systemd, Docker CE (+ Compose v2), PHP 8.4-FPM (+ extensions), UFW, smartmontools, runtime shared libs, and O&M tools.
RUN apt-get update && apt-get install -y --no-install-recommends \
        systemd systemd-sysv dbus tzdata sudo \
        ca-certificates curl wget aria2 gnupg software-properties-common \
        openssh-server cron procps iproute2 iptables nftables ufw \
        iputils-ping dnsutils net-tools traceroute mtr-tiny netcat-openbsd \
        smartmontools parted lvm2 rsync \
        zip unzip p7zip-full tar xz-utils zstd bzip2 dos2unix make git sqlite3 python3 \
        vim-tiny nano less jq tree htop lsof \
        libgd3 libonig5 libsodium23 libxml2 libxslt1.1 libbrotli1 libicu70 libzstd1 \
        libaio1 libquadmath0 libatomic1 libncurses5 libnuma1 libssl3 libevent-2.1-7 libpcre2-8-0 \
    && add-apt-repository -y ppa:ondrej/php \
    && install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg \
    && chmod a+r /etc/apt/keyrings/docker.gpg \
    && echo "deb [arch=${TARGETARCH} signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu jammy stable" \
        > /etc/apt/sources.list.d/docker.list \
    && apt-get update && apt-get install -y --no-install-recommends \
        docker-ce docker-ce-cli containerd.io docker-compose-plugin \
        php8.4-fpm php8.4-cli php8.4-cgi php8.4-mysql php8.4-redis \
        php8.4-mbstring php8.4-xml php8.4-curl php8.4-zip php8.4-gd php8.4-sqlite3 php8.4-intl \
    && rm -rf /var/lib/apt/lists/*

# 2. System users & trim conflicting systemd units.
RUN groupadd -f www && (id -u www >/dev/null 2>&1 || useradd -s /sbin/nologin -g www www) \
    && groupadd -f mysql && (id -u mysql >/dev/null 2>&1 || useradd -s /sbin/nologin -g mysql mysql) \
    && groupadd -f redis && (id -u redis >/dev/null 2>&1 || useradd -s /sbin/nologin -g redis redis) \
    && systemctl mask \
        systemd-networkd.service \
        systemd-networkd-wait-online.service \
        systemd-resolved.service \
        systemd-timesyncd.service \
        systemd-udevd.service \
        systemd-udev-trigger.service \
        systemd-logind.service \
        dev-hugepages.mount \
        sys-fs-fuse-connections.mount \
        getty@.service \
        console-getty.service \
        php8.4-fpm.service \
    && rm -f /etc/systemd/system/multi-user.target.wants/systemd-resolved.service \
             /etc/systemd/system/multi-user.target.wants/systemd-networkd.service

# 3. Local sshd (127.0.0.1:22) for AcePanel Web SSH & PVM-compatible UFW firewall setup.
RUN mkdir -p /run/sshd \
    && sed -i 's/^#\?ListenAddress .*/ListenAddress 127.0.0.1/' /etc/ssh/sshd_config \
    && sed -i 's/^#\?PermitRootLogin .*/PermitRootLogin yes/' /etc/ssh/sshd_config \
    && echo 'root:demo123456' | chpasswd \
    && sed -i 's/^IPV6=.*/IPV6=no/' /etc/default/ufw \
    && sed -i 's/^DEFAULT_FORWARD_POLICY=.*/DEFAULT_FORWARD_POLICY="ACCEPT"/' /etc/default/ufw \
    && sed -i 's/^LOGLEVEL=.*/LOGLEVEL=off/' /etc/ufw/ufw.conf \
    && sed -i '/-m limit/d; /-j LOG/d; /--log-prefix/d' \
        /etc/ufw/before.rules /etc/ufw/after.rules /etc/ufw/before6.rules /etc/ufw/after6.rules \
        /usr/share/ufw/iptables/before.rules /usr/share/ufw/iptables/after.rules \
        /usr/share/ufw/iptables/before6.rules /usr/share/ufw/iptables/after6.rules \
    && printf '* soft nofile 1048576\n* hard nofile 1048576\n* soft nproc 1048576\n* hard nproc 1048576\n' >> /etc/security/limits.conf \
    && echo 'PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"' >> /etc/environment

# 4. Copy AcePanel-native Nginx & Redis from builder stages.
COPY --from=nginx-builder /opt/ace/server/nginx /opt/ace/server/nginx
COPY --from=nginx-builder /etc/systemd/system/nginx.service /etc/systemd/system/nginx.service
COPY --from=redis-builder /opt/ace/server/redis /opt/ace/server/redis
COPY --from=redis-builder /etc/systemd/system/redis.service /etc/systemd/system/redis.service

RUN ln -sf /opt/ace/server/nginx/sbin/nginx /usr/local/bin/nginx \
    && ln -sf /opt/ace/server/redis/bin/* /usr/local/bin/ \
    && chown -R redis:redis /opt/ace/server/redis \
    && chmod -R 700 /opt/ace/server/redis

# 5. Install MariaDB 11.4 from AcePanel official prebuilt package & seed demo_app database.
RUN mkdir -p /opt/ace/server/mysql/conf /opt/ace/server/mysql/data \
    && curl -fsSL "https://dl.acepanel.net/mysql/prebuilt/mariadb-${MARIADB_VERSION}-ubuntu22-x86_64.tar.xz" -o /tmp/mariadb.tar.xz \
    && tar -xJf /tmp/mariadb.tar.xz -C /opt/ace/server/mysql \
    && rm -f /tmp/mariadb.tar.xz \
    && cat > /opt/ace/server/mysql/conf/my.cnf <<'EOF'
[client]
port = 3306
socket = /tmp/mysql.sock

[mysqld]
port = 3306
socket = /tmp/mysql.sock
datadir = /opt/ace/server/mysql/data
default_storage_engine = InnoDB
table_definition_cache = 1024
event_scheduler = off
key_buffer_size = 8M
max_allowed_packet = 128M
table_open_cache = 512
sort_buffer_size = 512K
read_buffer_size = 256K
join_buffer_size = 256K
read_rnd_buffer_size = 256K
thread_stack = 512K
thread_cache_size = 8
tmp_table_size = 16M
max_heap_table_size = 16M
max_connections = 100
max_connect_errors = 100
open_files_limit = 32768
log-bin = mysql-bin
binlog_expire_logs_seconds = 604800
server-id = 1
sync_binlog = 1
slow_query_log = 1
slow-query-log-file = /opt/ace/server/mysql/mysql-slow.log
long_query_time = 3
innodb_data_home_dir = /opt/ace/server/mysql/data
innodb_data_file_path = ibdata1:10M:autoextend
innodb_log_group_home_dir = /opt/ace/server/mysql/data
innodb_buffer_pool_size = 64M
innodb_log_buffer_size = 8M
innodb_flush_log_at_trx_commit = 1
innodb_lock_wait_timeout = 50
innodb_read_io_threads = 2
innodb_write_io_threads = 2

[mysqldump]
quick
max_allowed_packet = 256M
EOF
COPY demo-assets/seed.sql /tmp/seed.sql
RUN set -eu; \
    ln -sf /opt/ace/server/mysql/conf/my.cnf /etc/my.cnf; \
    ln -sf /opt/ace/server/mysql/bin/* /usr/local/bin/; \
    chown -R mysql:mysql /opt/ace/server/mysql; \
    chmod -R 700 /opt/ace/server/mysql; \
    /opt/ace/server/mysql/scripts/mariadb-install-db \
        --defaults-file=/opt/ace/server/mysql/conf/my.cnf \
        --user=mysql --basedir=/opt/ace/server/mysql --datadir=/opt/ace/server/mysql/data \
        --auth-root-authentication-method=normal --skip-test-db --skip-name-resolve; \
    UNIT="$(ls /opt/ace/server/mysql/support-files/systemd/mysqld.service /opt/ace/server/mysql/lib/systemd/system/mysqld.service /opt/ace/server/mysql/usr/lib/systemd/system/mysqld.service 2>/dev/null | head -n 1)"; \
    cp -f "${UNIT}" /etc/systemd/system/mysqld.service; \
    sed -i 's/^LimitNOFILE.*$/LimitNOFILE=32768/' /etc/systemd/system/mysqld.service; \
    chmod 644 /etc/systemd/system/mysqld.service; \
    /opt/ace/server/mysql/bin/mariadbd --defaults-file=/opt/ace/server/mysql/conf/my.cnf --user=mysql & \
    PID=$!; \
    READY=0; \
    for i in $(seq 1 60); do \
        if /opt/ace/server/mysql/bin/mysqladmin --defaults-file=/opt/ace/server/mysql/conf/my.cnf ping >/dev/null 2>&1; then READY=1; break; fi; \
        sleep 0.5; \
    done; \
    test "${READY}" -eq 1; \
    /opt/ace/server/mysql/bin/mysqladmin --defaults-file=/opt/ace/server/mysql/conf/my.cnf -u root password 'AceDemoRoot123!'; \
    MYSQL_PWD='AceDemoRoot123!' /opt/ace/server/mysql/bin/mysql --defaults-file=/opt/ace/server/mysql/conf/my.cnf -uroot < /tmp/seed.sql; \
    MYSQL_PWD='AceDemoRoot123!' /opt/ace/server/mysql/bin/mysqladmin --defaults-file=/opt/ace/server/mysql/conf/my.cnf -uroot shutdown || kill "${PID}" || true; \
    wait "${PID}" || true; \
    rm -f /tmp/seed.sql

# 6. Wire PHP 8.4, Node.js 22, and Python 3.10 into AcePanel's exact /opt/ace/server/<env>/<slug> layout.
RUN mkdir -p /opt/ace/server/php/84/bin /opt/ace/server/php/84/sbin /opt/ace/server/php/84/etc /opt/ace/server/php/84/var/run /opt/ace/server/php/84/var/log \
    && ln -sf /usr/bin/php8.4 /opt/ace/server/php/84/bin/php \
    && ln -sf /usr/bin/php-cgi8.4 /opt/ace/server/php/84/bin/php-cgi \
    && ln -sf /usr/sbin/php-fpm8.4 /opt/ace/server/php/84/sbin/php-fpm \
    && ln -sf /opt/ace/server/php/84/bin/php /usr/local/bin/php84 \
    && ln -sf /opt/ace/server/php/84/bin/php /usr/local/bin/php-84 \
    && ln -sf /opt/ace/server/php/84/bin/php /usr/local/bin/php \
    && cp /etc/php/8.4/fpm/php.ini /opt/ace/server/php/84/etc/php.ini \
    && sed -i 's/^expose_php = .*/expose_php = Off/' /opt/ace/server/php/84/etc/php.ini \
    && sed -i 's/^upload_max_filesize = .*/upload_max_filesize = 100M/' /opt/ace/server/php/84/etc/php.ini \
    && sed -i 's/^post_max_size = .*/post_max_size = 100M/' /opt/ace/server/php/84/etc/php.ini \
    && cat > /opt/ace/server/php/84/etc/php-fpm.conf <<'EOF'
[global]
pid = /opt/ace/server/php/84/var/run/php-fpm.pid
error_log = /opt/ace/server/php/84/var/log/php-fpm.log
log_level = notice

[www]
listen = /tmp/php-cgi-84.sock
listen.backlog = 8192
listen.owner = www
listen.group = www
listen.mode = 0666
user = www
group = www
pm = ondemand
pm.max_children = 20
pm.process_idle_timeout = 30s
pm.status_path = /phpfpm_status/84
request_terminate_timeout = 100
request_slowlog_timeout = 30
slowlog = /opt/ace/server/php/84/var/log/slow.log
EOF
RUN mkdir -p /opt/ace/server/nodejs/22 /opt/ace/server/python/3.10/bin \
    && curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz" -o /tmp/node.tar.xz \
    && tar -xJf /tmp/node.tar.xz --strip-components=1 -C /opt/ace/server/nodejs/22 \
    && rm -f /tmp/node.tar.xz \
    && ln -sf /opt/ace/server/nodejs/22/bin/node /usr/local/bin/node \
    && ln -sf /opt/ace/server/nodejs/22/bin/npm /usr/local/bin/npm \
    && ln -sf /opt/ace/server/nodejs/22/bin/npx /usr/local/bin/npx \
    && ln -sf /opt/ace/server/nodejs/22/bin/node /usr/local/bin/node22 \
    && ln -sf /usr/bin/python3 /opt/ace/server/python/3.10/bin/python3

# 7. Install AcePanel static binaries, sync catalog cache, register apps & create live demo sites/projects/compose.
RUN mkdir -p /opt/ace/panel/storage/logs/task /opt/ace/panel/storage/customize \
        /opt/ace/panel/storage/firewall /opt/ace/panel/storage/templates \
        /opt/ace/sites /opt/ace/projects/demo-node-api /opt/ace/compose/demo-whoami \
        /opt/ace/backup /opt/ace/cert /opt/ace/tmp \
        /opt/ace/server/webhook /opt/ace/server/cron/logs /opt/ace-poc/images \
    && curl -fsSL "https://github.com/acepanel/panel/releases/download/v${ACEPANEL_VERSION}/panel_${ACEPANEL_VERSION}_linux_${TARGETARCH}.zip" \
        -o /tmp/acepanel.zip \
    && unzip -oq /tmp/acepanel.zip -d /opt/ace/panel \
    && rm -f /tmp/acepanel.zip \
    && chmod +x /opt/ace/panel/ace /opt/ace/panel/cli \
    && ln -sf /opt/ace/panel/cli /usr/local/bin/acepanel \
    && ln -sf /opt/ace/panel/cli /usr/local/sbin/acepanel \
    && ln -sf /opt/ace/panel/cli /usr/local/sbin/ace

COPY config.poc.yml /opt/ace-poc/config.poc.yml
COPY config.poc.yml /opt/ace/panel/storage/config.yml
COPY demo-assets/portal/index.php /opt/ace-poc/portal-index.php
COPY demo-assets/static/index.html /opt/ace-poc/static-index.html
COPY demo-assets/node-api/server.js /opt/ace/projects/demo-node-api/server.js
COPY demo-assets/compose/demo-whoami/docker-compose.yml /opt/ace/compose/demo-whoami/docker-compose.yml
COPY images/ /opt/ace-poc/images/

RUN set -eu; \
    acepanel init || true; \
    python3 -c 'import pathlib, re; \
cfg = pathlib.Path("/opt/ace/panel/storage/config.yml"); \
m = re.search(r"(?m)^\s*key:\s*(\S+)", cfg.read_text()); \
assert m and len(m.group(1)) == 32, f"unexpected app.key after init: {m}"; \
tpl = pathlib.Path("/opt/ace-poc/config.poc.yml").read_text(); \
cfg.write_text(re.sub(r"(?m)^(\s*key:\s*)\S+", r"\g<1>" + m.group(1), tpl)); \
cfg.chmod(0o600)'; \
    acepanel user username admin demo; \
    acepanel user password demo demo123456; \
    acepanel setting write name "AcePanel"; \
    acepanel sync || true; \
    acepanel setting write webserver nginx; \
    acepanel setting write mysql_root_password 'AceDemoRoot123!'; \
    acepanel setting write offline_mode true; \
    acepanel setting write auto_update false; \
    acepanel setting write info_ran 1; \
    acepanel app write nginx stable "${NGINX_VERSION}"; \
    acepanel app write mariadb 114 "${MARIADB_VERSION}"; \
    acepanel app write redis stable "${REDIS_VERSION}"; \
    DOCKER_VER="$(dockerd --version | awk '{print $3}' | tr -d ',')"; \
    acepanel app write docker stable "${DOCKER_VER:-29.0.0}"; \
    /opt/ace/server/mysql/bin/mariadbd --defaults-file=/opt/ace/server/mysql/conf/my.cnf --user=mysql & \
    DB_PID=$!; \
    /opt/ace/server/redis/bin/redis-server /opt/ace/server/redis/redis.conf --supervised no --daemonize no & \
    REDIS_PID=$!; \
    DB_READY=0; \
    for i in $(seq 1 60); do \
        if MYSQL_PWD='AceDemoRoot123!' /opt/ace/server/mysql/bin/mysqladmin --defaults-file=/opt/ace/server/mysql/conf/my.cnf -uroot ping >/dev/null 2>&1; then DB_READY=1; break; fi; \
        sleep 0.5; \
    done; \
    test "${DB_READY}" -eq 1; \
    REDIS_READY=0; \
    for i in $(seq 1 40); do \
        if /opt/ace/server/redis/bin/redis-cli ping >/dev/null 2>&1; then REDIS_READY=1; break; fi; \
        sleep 0.25; \
    done; \
    test "${REDIS_READY}" -eq 1; \
    acepanel database add-server --type=mysql --name=local_mysql --host=127.0.0.1 --port=3306 --username=root --password='AceDemoRoot123!' --remark='本地 MariaDB 11.4'; \
    acepanel database add-server --type=redis --name=local_redis --host=127.0.0.1 --port=6379 --remark='本地 Redis 8'; \
    MYSQL_PWD='AceDemoRoot123!' /opt/ace/server/mysql/bin/mysqladmin --defaults-file=/opt/ace/server/mysql/conf/my.cnf -uroot shutdown || kill "${DB_PID}" || true; \
    /opt/ace/server/redis/bin/redis-cli shutdown nosave || kill "${REDIS_PID}" || true; \
    wait "${DB_PID}" "${REDIS_PID}" 2>/dev/null || true; \
    acepanel website create --type php --name demo-portal --domains demo.acepanel.local --listens 80 --php 84 --remark '全栈演示站（Nginx + PHP 8.4 + MariaDB + Redis）'; \
    acepanel website create --type proxy --name demo-node-api --domains api.acepanel.local --listens 80 --proxy http://127.0.0.1:3001 --remark 'Node.js 22 反向代理示例'; \
    acepanel website create --type static --name demo-static --domains static.acepanel.local --listens 80 --remark '静态站点示例'; \
    cp -f /opt/ace-poc/portal-index.php /opt/ace/sites/demo-portal/public/index.php; \
    rm -f /opt/ace/sites/demo-portal/public/index.html; \
    cp -f /opt/ace-poc/static-index.html /opt/ace/sites/demo-static/public/index.html; \
    chown -R www:www /opt/ace/sites; \
    sqlite3 /opt/ace/panel/storage/panel.db "\
UPDATE apps SET show = 1, show_order = 1 WHERE slug = 'nginx'; \
UPDATE apps SET show = 1, show_order = 2 WHERE slug = 'mariadb'; \
UPDATE apps SET show = 1, show_order = 3 WHERE slug = 'redis'; \
UPDATE apps SET show = 1, show_order = 4 WHERE slug = 'docker'; \
INSERT OR IGNORE INTO projects (name, type, path, created_at, updated_at) VALUES ('demo-node-api', 'general', '/opt/ace/projects/demo-node-api', datetime('now'), datetime('now'));"; \
    acepanel database list-server | grep -q "local_mysql"; \
    acepanel database list-server | grep -q "local_redis"; \
    acepanel user list | grep -q "demo"

# Route default_server on :80 directly to demo-portal so https://80-<sandboxId>.<domain> renders the live PHP demo!
RUN cat > /opt/ace/server/nginx/conf/default.conf <<'EOF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    listen 443 ssl default_server;
    listen [::]:443 ssl default_server;
    listen 443 quic default_server reuseport;
    listen [::]:443 quic default_server reuseport;
    server_name _;
    index index.php index.html;
    root /opt/ace/sites/demo-portal/public;
    ssl_reject_handshake on;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~ \.php$ {
        fastcgi_pass unix:/tmp/php-cgi-84.sock;
        fastcgi_index index.php;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
    }
}
EOF
RUN chmod 600 /opt/ace/server/nginx/conf/default.conf \
    && nginx -t -c /opt/ace/server/nginx/conf/nginx.conf

# 8. Install Docker daemon config & all systemd units.
COPY daemon.json /etc/docker/daemon.json
COPY systemd/envd.service /etc/systemd/system/envd.service
COPY systemd/docker-storage.service /etc/systemd/system/docker-storage.service
COPY systemd/php-fpm-84.service /etc/systemd/system/php-fpm-84.service
COPY systemd/demo-node-api.service /etc/systemd/system/demo-node-api.service
COPY systemd/acepanel.service /etc/systemd/system/acepanel.service
COPY systemd/docker-override.conf /etc/systemd/system/docker.service.d/override.conf
COPY scripts/docker-storage-init.sh /usr/local/bin/docker-storage-init.sh
COPY scripts/poc-docker-preload.sh /usr/local/bin/poc-docker-preload.sh

RUN chmod 0755 /usr/local/bin/docker-storage-init.sh /usr/local/bin/poc-docker-preload.sh \
    && systemctl enable \
        envd.service \
        docker-storage.service \
        containerd.service \
        docker.socket \
        docker.service \
        nginx.service \
        mysqld.service \
        redis.service \
        php-fpm-84.service \
        demo-node-api.service \
        acepanel.service \
        ufw.service \
        ssh.service \
        cron.service

LABEL org.opencontainers.image.source="https://github.com/iVampireSP/acepanel-sandbox-demo" \
      org.opencontainers.image.description="AcePanel full-stack demo image for Leaflow Sandbox"

EXPOSE 49983 8888 80

STOPSIGNAL SIGRTMIN+3
ENTRYPOINT ["/sbin/init"]
CMD []
