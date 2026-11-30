#!/usr/bin/env bash
# Clears one service's persisted data so smoke_test.sh starts from an empty store.
# Usage:
#   ./reset_storage.sh sqlite <path-to-db-file>
#   ./reset_storage.sh redis  <key-prefix>        e.g. todos:go:clean:
set -euo pipefail
kind="${1:?usage: reset_storage.sh sqlite|redis <path|prefix>}"
target="${2:?missing path or prefix}"

case "$kind" in
  sqlite)
    rm -f "$target" "$target-wal" "$target-shm" "$target-journal"
    ;;
  redis)
    docker exec todos-redis redis-cli EVAL \
      "local n=0 for _,k in ipairs(redis.call('KEYS', ARGV[1])) do redis.call('DEL', k) n=n+1 end return n" \
      0 "${target}*" >/dev/null
    ;;
  *)
    echo "unknown storage: $kind" >&2; exit 1 ;;
esac
