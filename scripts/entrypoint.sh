#!/usr/bin/env bash
# ===========================================================================
# whatcd-replica entrypoint
#
# State lives on the /data volume. The image is disposable. On FIRST run (no
# /data/.initialized) we do the expensive one-time work: init MySQL, import the
# dump, reconcile the schema, build the Sphinx index. On every later run we skip
# all of that and just start the services -- so restarts are fast.
# ===========================================================================
set -euo pipefail

DATA=/data
DB_DATA="$DATA/mysql"
SPHINX_DATA="$DATA/sphinx"
SENTINEL="$DATA/.initialized"
ROOTPW="${MYSQL_ROOT_PASSWORD:-gazelle}"
DBNAME=gazelle

DUMP=/dump          # read-only: the user's What.CD_Goodbye_Release folder
GAZELLE=/gazelle    # read-only: the user's Gazelle checkout

log() { echo "[init] $*"; }

# --- sanity: required mounts present --------------------------------------
[ -d "$GAZELLE" ] && [ -f "$GAZELLE/gazelle.sql" ] || {
  echo "FATAL: mount your Gazelle checkout at /gazelle (must contain gazelle.sql)"; exit 1; }
[ -d "$DUMP" ] || {
  echo "FATAL: mount the What.CD_Goodbye_Release folder at /dump"; exit 1; }

mkdir -p "$DB_DATA" "$SPHINX_DATA" /var/log/searchd /run/mysqld
chown -R mysql:mysql "$DB_DATA" /run/mysqld

start_mysql_bg() {
  log "starting MariaDB (background)..."
  mysqld_safe --datadir="$DB_DATA" --sql-mode='' --max_allowed_packet=512M >/dev/null 2>&1 &
  for i in $(seq 1 60); do
    if mysqladmin --silent ping >/dev/null 2>&1; then log "MariaDB up"; return 0; fi
    sleep 1
  done
  echo "FATAL: MariaDB did not come up"; exit 1
}
stop_mysql_bg() {
  log "stopping bootstrap MariaDB..."
  mysqladmin -uroot -p"$ROOTPW" shutdown 2>/dev/null \
    || mysqladmin -uroot shutdown 2>/dev/null || true
  for i in $(seq 1 30); do mysqladmin --silent ping >/dev/null 2>&1 || break; sleep 1; done
}

# Patch the Gazelle source + write config.php on EVERY boot. It's cheap, and it
# means config (ports, secrets) is always consistent with this image, and a
# fresh /var/www is rebuilt if the container was recreated. Same for sphinx.conf.
/usr/local/bin/patch-gazelle.sh
/usr/local/bin/prepare-sphinx-conf.sh

if [ ! -f "$SENTINEL" ]; then
  log "FIRST RUN: initializing. This is the slow one (import + index)."

  # 1. initialize an empty MariaDB data dir if needed
  if [ ! -d "$DB_DATA/mysql" ]; then
    log "initializing MariaDB data dir..."
    mysql_install_db --user=mysql --datadir="$DB_DATA" --auth-root-authentication-method=normal >/dev/null
  fi
  start_mysql_bg

  # set root password + create db (fresh install: root has no password yet)
  mysql -uroot <<SQL
SET PASSWORD FOR 'root'@'localhost' = PASSWORD('${ROOTPW}');
CREATE DATABASE IF NOT EXISTS \`${DBNAME}\` CHARACTER SET utf8;
FLUSH PRIVILEGES;
SQL

  RUN_SQL() { mysql -uroot -p"$ROOTPW" "$@"; }

  # 2. extract the dump's .7z files
  log "extracting dump archives..."
  WORK="$DATA/dump-extracted"; mkdir -p "$WORK"
  find "$DUMP" -name '*.7z' -print0 | while IFS= read -r -d '' f; do
    7z x -y -o"$WORK" "$f" >/dev/null
  done

  # 3. base schema FIRST (creates full schema + empty support tables), then dumps
  log "loading base schema (gazelle.sql)..."
  { echo "SET sql_mode=''; SET foreign_key_checks=0; SET NAMES utf8;"; cat "$GAZELLE/gazelle.sql"; } \
    | RUN_SQL --force "$DBNAME"

  log "loading dump tables..."
  find "$WORK" -name '*.sql' | sort | while IFS= read -r f; do
    log "  $(basename "$f")"
    { echo "SET sql_mode=''; SET foreign_key_checks=0; SET NAMES utf8;"; cat "$f"; } \
      | RUN_SQL "$DBNAME"
  done

  # 4. reconcile schema (idempotent ALTERs) + ensure wiki_artists exists empty
  log "reconciling schema..."
  RUN_SQL "$DBNAME" < /usr/local/share/whatcd/02-schema-reconcile.sql
  # wiki_artists isn't in the dump; create it empty from gazelle.sql if missing
  if ! RUN_SQL "$DBNAME" -N -e "SHOW TABLES LIKE 'wiki_artists'" | grep -q wiki_artists; then
    log "creating empty wiki_artists..."
    awk '/CREATE TABLE .wiki_artists./,/ENGINE=/' "$GAZELLE/gazelle.sql" | RUN_SQL --force "$DBNAME" || true
  fi

  # 5. clean up dump extraction to reclaim space
  rm -rf "$WORK"

  # 6. build the Sphinx index (searchd not running yet, so plain --all)
  log "building Sphinx index (slow: ~2.6M docs)..."
  indexer --config /etc/sphinx/sphinx.conf --all || true

  stop_mysql_bg

  touch "$SENTINEL"
  log "FIRST RUN complete. Future starts will be fast."
else
  log "already initialized; skipping import/index."
fi

# --- hand off to the supervisor, which runs all services in the foreground --
log "starting all services via supervisord..."
exec /usr/bin/supervisord -c /etc/supervisor/supervisord.conf
