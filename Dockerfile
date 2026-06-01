# =============================================================================
# whatcd-replica : single-container appliance
#
# One Ubuntu 20.04 base gives us everything from apt without version juggling:
#   - PHP 7.4 (focal's native PHP; Gazelle needs 7.x, not 8.x)
#   - sphinxsearch 2.2.11 (universe) -- the exact Sphinx Gazelle's conf targets
#   - mariadb-server 10.3 -- speaks the old SQL the 2016 dump/code expect
#     (focal's default MySQL is 8.0, which is stricter; MariaDB avoids that)
#   - nginx, memcached, supervisor, 7zip
# Everything talks over 127.0.0.1 / local sockets -- no inter-container network.
# =============================================================================
FROM ubuntu:20.04

ENV DEBIAN_FRONTEND=noninteractive TZ=UTC

RUN apt-get update \
 && apt-get install -y --no-install-recommends software-properties-common \
 && add-apt-repository universe \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      mariadb-server mariadb-client \
      memcached \
      sphinxsearch \
      nginx \
      supervisor \
      p7zip-full \
      ca-certificates curl perl \
      php7.4-fpm php7.4-cli php7.4-mysql php7.4-curl php7.4-gd \
      php7.4-mbstring php7.4-xml php7.4-bcmath \
      php7.4-dev php-pear \
      libmcrypt-dev zlib1g-dev build-essential \
 # focal has NO php7.4-mcrypt (removed from PHP core in 7.2) and ships php-memcacheD,
 # not the older Memcache extension Gazelle's cache class extends. Build both via PECL,
 # same versions that work on PHP 7.4, then enable them for fpm + cli.
 && printf "\n" | pecl install mcrypt-1.0.4 \
 && printf "\n" | pecl install memcache-4.0.5.2 \
 && echo "extension=mcrypt.so"   > /etc/php/7.4/mods-available/mcrypt.ini \
 && echo "extension=memcache.so" > /etc/php/7.4/mods-available/memcache.ini \
 && phpenmod mcrypt memcache \
 && rm -rf /var/lib/apt/lists/*

# php-fpm: listen on TCP 9000 (nginx talks to it there), run in foreground later
RUN sed -i 's#^listen = .*#listen = 127.0.0.1:9000#' /etc/php/7.4/fpm/pool.d/www.conf \
 && { echo "error_reporting = E_ALL & ~E_NOTICE & ~E_DEPRECATED & ~E_STRICT & ~E_WARNING"; \
      echo "display_errors = Off"; echo "log_errors = On"; echo "memory_limit = 512M"; \
      echo "upload_max_filesize = 100M"; echo "post_max_size = 100M"; \
      echo "max_execution_time = 180"; echo "date.timezone = UTC"; \
      echo "short_open_tag = On"; \
    } > /etc/php/7.4/fpm/conf.d/zz-gazelle.ini

# nginx vhost
COPY config/nginx-default.conf /etc/nginx/sites-available/default

# supervisor + helper scripts + reconcile SQL
COPY config/supervisord.conf /etc/supervisor/supervisord.conf
COPY scripts/entrypoint.sh           /usr/local/bin/entrypoint.sh
COPY scripts/patch-gazelle.sh        /usr/local/bin/patch-gazelle.sh
COPY scripts/prepare-sphinx-conf.sh  /usr/local/bin/prepare-sphinx-conf.sh
COPY scripts/02-schema-reconcile.sql /usr/local/share/whatcd/02-schema-reconcile.sql
RUN chmod +x /usr/local/bin/*.sh \
 && mkdir -p /data /dump /gazelle /var/log/searchd /run/mysqld \
 && chown mysql:mysql /run/mysqld

# php-fpm on focal wants this runtime dir
RUN mkdir -p /run/php

EXPOSE 80
VOLUME ["/data"]

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
