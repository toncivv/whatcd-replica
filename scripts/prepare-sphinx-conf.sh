#!/usr/bin/env bash
# Produces /etc/sphinx/sphinx.conf from the Gazelle-provided sphinx.conf,
# applying the fixes we learned: point SQL at localhost, drop keys the 2.2.11
# binary rejects, and make sure pid/log/index paths exist and are on /data.
set -euo pipefail

SRC=/gazelle/sphinx.conf
OUT=/etc/sphinx/sphinx.conf
mkdir -p /etc/sphinx /data/sphinx /var/log/searchd

[ -f "$SRC" ] || { echo "FATAL: /gazelle/sphinx.conf not found"; exit 1; }

cp "$SRC" "$OUT"

# SQL source -> local MySQL
sed -i -E "s/^\s*sql_host\s*=.*/    sql_host = 127.0.0.1/"                 "$OUT"
sed -i -E "s/^\s*sql_user\s*=.*/    sql_user = root/"                      "$OUT"
sed -i -E "s/^\s*sql_pass\s*=.*/    sql_pass = ${MYSQL_ROOT_PASSWORD:-gazelle}/" "$OUT"
sed -i -E "s/^\s*sql_db\s*=.*/    sql_db = gazelle/"                       "$OUT"

# Keys removed/!rejected in Sphinx 2.2.11
sed -i '/compat_sphinxql_magics/d' "$OUT"
sed -i '/charset_type/d'           "$OUT"
sed -i '/enable_star/d'            "$OUT"
sed -i '/max_matches/d'            "$OUT"

# listen on localhost (single container) -- ensure both ports present
# (leave existing listen lines; if they were 0.0.0.0 that's fine too)

# Make index path + pid/log land under /data and /var/log/searchd.
# Only rewrite if the conf used a different absolute dir.
sed -i -E "s#^\s*path\s*=\s*.*/([A-Za-z0-9_]+)\$#    path = /data/sphinx/\1#" "$OUT"
sed -i -E "s#^\s*pid_file\s*=.*#    pid_file = /var/log/searchd/searchd.pid#" "$OUT"

echo ">> sphinx.conf prepared at $OUT"
