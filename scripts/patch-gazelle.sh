#!/usr/bin/env bash
# Patches the mounted Gazelle source into a bootable state and writes config.php.
# Operates on a WRITABLE COPY of the source at /var/www (the mount at /gazelle is
# read-only), so the user's original checkout is never modified.
set -euo pipefail

SRC=/gazelle          # read-only mount of the user's Gazelle checkout
WWW=/var/www          # writable working copy the site actually runs from

echo ">> Copying Gazelle source into $WWW ..."
mkdir -p "$WWW"
cp -a "$SRC"/. "$WWW"/

CONF="$WWW/classes/config.php"

# --- config.php -----------------------------------------------------------
# Start from the template, then set every value we learned matters. Single
# container => everything is local (127.0.0.1 / sockets).
if [ ! -f "$CONF" ]; then
  cp "$WWW/classes/config.template" "$CONF"
fi

# Helper: replace a define('KEY', ...); line regardless of its current value.
set_define() {  # set_define KEY  PHP_VALUE_LITERAL
  local key="$1" val="$2"
  if grep -q "define('${key}'" "$CONF"; then
    sed -i "s|define('${key}'.*|define('${key}', ${val});|" "$CONF"
  else
    # Key wasn't in the template. Appending naively can land AFTER the file's
    # closing ?>, which PHP then prints as literal text at the top of every page.
    # So: strip any closing tag first, then append inside the PHP block.
    sed -i 's#^\s*?>\s*$##' "$CONF"
    printf "define('%s', %s);\n" "$key" "$val" >> "$CONF"
  fi
}

set_define SERVER_ROOT      "'/var/www'"
set_define SQLHOST          "'127.0.0.1'"
set_define SQLDB            "'gazelle'"
set_define SQLLOGIN         "'root'"
set_define SQLPASS          "'${MYSQL_ROOT_PASSWORD:-gazelle}'"
set_define SQLPORT          "3306"
# NOTE: memcached is NOT configured here. config.template uses a $MemcachedServers
# array pointing at unix:///var/run/memcached.sock, and supervisord starts memcached
# on exactly that socket -- so the template works unchanged. (Adding MEMCACHED_HOST
# defines here is useless: Gazelle reads the array, not those defines.)
set_define SPHINX_HOST      "'127.0.0.1'"
set_define SPHINX_PORT      "9312"
set_define SPHINXQL_HOST    "'127.0.0.1'"
set_define SPHINXQL_PORT    "9306"
set_define SPHINXQL_SOCK    "false"
set_define SPHINX_INDEX     "'torrents'"
set_define OPEN_REGISTRATION "true"
set_define DEBUG_MODE        "false"

# Fill any obviously-blank required secrets so we don't get a blank page.
# TRACKER_SECRET / TRACKER_REPORTKEY must be exactly 32 chars.
rnd32() { head -c 32 /dev/urandom | md5sum | cut -c1-32; }
for k in ENCKEY RSS_HASH SCHEDULE_KEY; do
  set_define "$k" "'$(rnd32)'"
done
set_define TRACKER_SECRET    "'$(rnd32)'"
set_define TRACKER_REPORTKEY "'$(rnd32)'"

# --- send_email signature mismatch ---------------------------------------
# register/index.php calls send_email() with 4 args, but the definition is
#   send_email($To, $Subject, $Body, $From, $ContentType)  -- 5 required.
# There's no MTA here, so: default the last two params (so a 4-arg call is legal)
# AND short-circuit the body with `return;` (the function returns void).
MISC="$WWW/classes/misc.class.php"
if grep -q 'function send_email' "$MISC"; then
  # 1. give $From and $ContentType defaults so any arity >=3 is callable
  sed -i -E \
    "s/public static function send_email\(\\\$To, \\\$Subject, \\\$Body, \\\$From, \\\$ContentType\)/public static function send_email(\$To, \$Subject, \$Body, \$From = 'noreply', \$ContentType = 'text\/plain')/" \
    "$MISC"
  # 2. short-circuit: insert `return;` right after the function's opening brace,
  #    once (guard on our marker comment).
  if ! grep -q 'appliance: no MTA' "$MISC"; then
    perl -0pi -e 's/(public static function send_email\([^)]*\)\s*\{)/$1\n\t\treturn; \/\/ appliance: no MTA/s' "$MISC"
  fi
fi

echo ">> Gazelle source patched."
