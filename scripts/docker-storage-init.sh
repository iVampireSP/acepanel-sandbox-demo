#!/usr/bin/env bash
# CubeSandbox mounts / as overlayfs (RO template ext4 + RW writable layer).
# Linux forbids overlayfs-on-overlayfs, so mount a sparse loopback ext4 image on
# /var/lib/docker before dockerd starts — giving native kernel overlay2 speed.
set -euo pipefail

IMG="/var/lib/docker.img"
MNT="/var/lib/docker"
SIZE="${DOCKER_LOOP_SIZE:-4G}"

mkdir -p "${MNT}"
if mountpoint -q "${MNT}"; then
    exit 0
fi

if [ ! -f "${IMG}" ]; then
    truncate -s "${SIZE}" "${IMG}"
    mkfs.ext4 -q -F "${IMG}"
fi

mount -o loop "${IMG}" "${MNT}"
