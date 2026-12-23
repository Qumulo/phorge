#!/bin/bash
# Run the image the way the pod does and check it. Usage: IMAGE=... smoke-test.sh
# Each run is a new compose project. It is stopped at the end, not removed.
set -euo pipefail
cd "$(dirname "$0")"
export IMAGE="${IMAGE:-phorge:dev}"
export COMPOSE_PROJECT_NAME="phorge-smoke-$$"

dc() { docker compose "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }
# has <description> <pattern> <text>
has() {
  grep -qE -- "$2" <<<"$3" || fail "$1; got: ${3:0:2000}"
  ok "$1"
}
sql() { dc exec -T db sh -c "mysql -h127.0.0.1 -uroot -p\"\$(cat /run/mysql.pass)\" -N -e \"$1\" 2>/dev/null"; }
exit_code() { docker inspect -f '{{.State.ExitCode}}' "$(dc ps -aq "$1")"; }
# wait_log <service> <pattern>
wait_log() {
  local log
  for _ in $(seq 60); do
    log=$(dc logs --no-log-prefix "$1" 2>&1)
    if grep -qE -- "$2" <<<"$log"; then return 0; fi
    sleep 0.5
  done
  fail "no '$2' in the $1 log"
}
finish() {
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    dc ps -a
    dc logs --tail 40
  fi
  dc stop --timeout 5 >/dev/null 2>&1
  echo "Remove the test containers with: docker compose -p $COMPOSE_PROJECT_NAME down -v"
  exit "$rc"
}
trap finish EXIT

echo "== start"
dc up -d --quiet-pull 2>&1 | tail -n 3
has "upgrade initialized the database" "Storage is up to date" "$(dc logs upgrade)"

echo "== image contents"
# shellcheck disable=SC2016 # expanded in the container
dc exec -T php-fpm sh -c '
  for b in git hg ssh diff ps pygmentize convert dumb-init; do
    command -v $b >/dev/null || { echo "missing $b"; exit 1; }
  done
  for f in conf/local/local.json conf/keys/device.key conf/keys/device.id .git; do
    [ ! -e $f ] || { echo "unexpected $f"; exit 1; }
  done' || fail "image contents"
ok "binaries present, no local configuration or keys"

echo "== storage upgrade"
upgrade() { dc exec -T php-fpm bin/storage upgrade --force --no-adjust 2>&1; }
has "second upgrade has nothing to apply" "^0$" "$(upgrade | grep -c 'Applying patch' || true)"
patch='phabricator:20230902.repository.01.rebuild-index.php'
# Renaming its record makes the patch pending again.
sql "update phabricator_meta_data.patch_status set patch='smoke-test' where patch='$patch'"
has "status reports the pending patch" "^1$" \
  "$(dc exec -T php-fpm bin/storage status 2>&1 | grep -c 'Not Applied' || true)"
out=$(upgrade)
has "--no-adjust applies the pending patch" "Applying patch \"$patch\"" "$out"
has "and nothing else" "^1$" "$(grep -c 'Applying patch' <<<"$out")"

echo "== web"
base="http://$(dc port caddy 8080)"
req() {
  curl -sS --max-time 30 -H 'Host: phorge.test' -H 'X-Forwarded-Proto: https' \
    -H 'X-Forwarded-For: 203.0.113.7' "$@"
}
for _ in $(seq 40); do
  if curl -sf "$base/healthz" >/dev/null 2>&1; then break; fi
  sleep 0.5
done
has "caddy /healthz" "OK" "$(curl -sS "$base/healthz")"
has "/status/ through php-fpm" "ALIVE" "$(req "$base/status/")"
headers=$(req -o /dev/null -D - "$base/")
has "PHP sees HTTPS" "X-Test-Https: on" "$headers"
has "PHP sees the forwarded client address" "X-Test-Remote-Addr: 203.0.113.7" "$headers"
has "plain HTTP is not marked HTTPS" "X-Test-Https: off" \
  "$(curl -sS -o /dev/null -D - -H 'Host: phorge.test' "$base/")"
has "/rsrc/ files" " 200" "$(req -o /dev/null -D - "$base/rsrc/favicons/mask-icon.svg")"
has "paths and query strings reach Phorge unchanged" 'test-%2A.*duck-sound.*quack' \
  "$(req -H 'X-Setup-SelfCheck: 1' "$base/test-%252A/?duck-sound=quack")"
has "metrics" "caddy_http_requests_total" "$(curl -sS "http://$(dc port caddy 9180)/metrics")"

echo "== phd"
sql "use phabricator_worker; insert into worker_taskdata(data) values('{}'); insert into worker_activetask(id,taskClass,failureCount,dataID,priority,dateCreated,dateModified) values(900000,'NoSuchWorker',0,last_insert_id(),1000,unix_timestamp(),unix_timestamp())"
wait_log phd 'NoSuchWorker'
ok "daemon errors reach the container log"
for d in RepositoryPullLocal Trigger Fact Taskmaster; do
  has "$d daemon ran" "^[1-9]" \
    "$(sql "select count(*) from phabricator_daemon.daemon_log where daemon='Phabricator${d}Daemon'")"
done

echo "== stop and restart"
dc stop phd php-fpm 2>/dev/null
has "phd stopped gracefully" "^0$" "$(exit_code phd)"
has "phd received SIGINT" "SIGINT" "$(dc logs phd)"
has "php-fpm stopped gracefully" "^0$" "$(exit_code php-fpm)"
begin=$(date +%s%N)
dc start php-fpm phd 2>/dev/null
for _ in $(seq 100); do
  if req -f "$base/status/" >/dev/null 2>&1; then break; fi
  sleep 0.1
done
has "web is back after a restart" "ALIVE" "$(req "$base/status/")"
echo "restart to serving: $((($(date +%s%N) - begin) / 1000000)) ms"
has "phd is back after a restart" "true" \
  "$(docker inspect -f '{{.State.Running}}' "$(dc ps -aq phd)")"
echo PASS
