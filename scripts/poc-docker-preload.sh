#!/usr/bin/env bash
# Warm up Docker offline images, demo container, and Redis demo keys before
# AcePanel becomes ready on :8888 so CubeSandbox freezes everything warm into the snapshot.
set -u

# 1. Wait briefly for dockerd, load offline images, and launch demo-whoami container
for _ in $(seq 1 20); do
    if docker info >/dev/null 2>&1; then
        break
    fi
    sleep 0.5
done

if docker info >/dev/null 2>&1; then
    shopt -s nullglob
    for tarfile in /opt/ace-poc/images/*.tar; do
        docker load -i "${tarfile}" >/dev/null 2>&1 || true
    done
    if ! docker inspect demo-whoami >/dev/null 2>&1; then
        docker compose -f /opt/ace/compose/demo-whoami/docker-compose.yml up -d >/dev/null 2>&1 || true
    fi
fi

# 2. Seed Redis sample keys once Redis is accepting connections
for _ in $(seq 1 10); do
    if /opt/ace/server/redis/bin/redis-cli ping >/dev/null 2>&1; then
        /opt/ace/server/redis/bin/redis-cli SETNX demo:welcome "Welcome to AcePanel x Leaflow Sandbox!" >/dev/null 2>&1 || true
        /opt/ace/server/redis/bin/redis-cli SETNX demo:visitors 1 >/dev/null 2>&1 || true
        /opt/ace/server/redis/bin/redis-cli HSET demo:stack web "Nginx 1.30.9" db "MariaDB 11.4" cache "Redis 8.12" php "8.4" node "22" container "Docker 29" >/dev/null 2>&1 || true
        break
    fi
    sleep 0.3
done

# 3. Ensure UFW firewall is enabled with essential ports open so AcePanel Firewall page is active
if command -v ufw >/dev/null 2>&1; then
    ufw allow 8888/tcp >/dev/null 2>&1 || true
    ufw allow 49983/tcp >/dev/null 2>&1 || true
    ufw allow 80/tcp >/dev/null 2>&1 || true
    ufw allow 443/tcp >/dev/null 2>&1 || true
    ufw allow 443/udp >/dev/null 2>&1 || true
    ufw allow 22/tcp >/dev/null 2>&1 || true
    ufw --force enable >/dev/null 2>&1 || true
fi

exit 0
