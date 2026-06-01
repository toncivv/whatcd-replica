# whatcd-replica

A single-container, offline, read-only replica of the What.CD website, built from
the What.CD "goodbye" database dump and the Gazelle source. It supports browsing
torrent groups, individual torrents, collages, and artists by ID, with
Sphinx-backed browse and search.

The container bundles the software (MariaDB, memcached, Sphinx, PHP-FPM, nginx)
behind a supervisor. The dump and the Gazelle source are not included; they are
mounted read-only at runtime, so this project redistributes neither the data nor
the application code.

## Scope

The goodbye dump is metadata only: artists, release groups, torrent rows, tags,
collages, and wikis. There are no audio files, no `.torrent` files, and no tracker
peers. Download links are inert and seeder/snatch counts are zero. This is an
offline catalog browser, not a working tracker.

## Requirements

- Docker and Docker Compose v2
- A copy of the `What.CD_Goodbye_Release` dump (the folder containing the `.7z` files)
- A Gazelle checkout: `git clone https://github.com/WhatCD/Gazelle.git Gazelle`
  (must contain `gazelle.sql` and `sphinx.conf`)

## Quick start (prebuilt image)

The image is published to the GitHub Container Registry, so no local build is
required.

1. Place the two inputs next to `docker-compose.yml` (or edit the mount paths):
   - `./What.CD_Goodbye_Release/`
   - `./Gazelle/`
2. Set the image and start the container:
   ```bash
   docker compose up -d
   docker compose logs -f whatcd
   ```
   The first run imports the dump and builds the Sphinx index. This is slow (the
   index pass over ~2.6M torrents takes roughly 15-20 minutes). Subsequent starts
   skip this and come up quickly.
3. Register the first account at <http://localhost:8080>. The first registered
   user is automatically granted SysOp.

## How it works

State is stored on the `whatcd_data` volume (`/data`): the MariaDB data directory,
the Sphinx index, and an initialization sentinel. The image holds software only.

On first run (no sentinel), the entrypoint initializes MariaDB, extracts the dump,
loads `gazelle.sql` followed by the dump tables, reconciles the schema, builds the
Sphinx index, and writes the sentinel. On subsequent runs it detects the sentinel
and starts services directly.

`config.php` and `sphinx.conf` are regenerated on every start, so configuration
stays consistent with the image.

Force a clean re-import by removing the volume:
```bash
docker compose down -v
docker compose up -d
```
(`-v` removes the named `whatcd_data` volume declared in the compose file.)

## Building locally

To build the image instead of pulling it, use the developer compose file:
```bash
docker compose -f docker-compose.build.yml up -d --build
```

## Schema differences

The dump's tables use an older, narrower schema than the current Gazelle code
expects, so the code selects columns the dump's tables lack.
`scripts/02-schema-reconcile.sql` re-adds every such column with a neutral default.
The statements are guarded against `information_schema`, so the file is safe to
re-run.

If a page reports `Unknown column 'X'` on a different snapshot, add a matching
column. Compare the expected and actual schema:
```bash
awk '/CREATE TABLE .THETABLE./,/ENGINE=/' Gazelle/gazelle.sql
docker compose exec whatcd mysql -uroot -pgazelle gazelle -e "SHOW COLUMNS FROM THETABLE;"
```
Add a `CALL _add_col('THETABLE','THECOL',"<definition>");` line to
`scripts/02-schema-reconcile.sql` and re-run it:
```bash
docker compose exec -T whatcd mysql -uroot -pgazelle gazelle < scripts/02-schema-reconcile.sql
```

## Notes and limitations

- Service start ordering is by supervisor priority (MariaDB first), but services
  are not gated on database readiness. In practice the database is ready before the
  first request; a slow disk could produce a transient error on the very first
  request after boot.
- `scripts/prepare-sphinx-conf.sh` rewrites the `sql_*`, `path`, and `pid_file`
  directives in Gazelle's `sphinx.conf`. Heavily customized configs should be
  reviewed after first boot at `/etc/sphinx/sphinx.conf`.
- `Misc::send_email()` is patched to a no-op because there is no mail server. Email
  flows (registration confirmation, password reset, invites) complete without
  sending mail.
- Artist and group cover images and bios are absent from the dump; the
  corresponding columns are backfilled empty. Textual metadata (names, years, tags,
  formats, sizes, log scores) is present.
- The database is MariaDB 10.3, chosen for compatibility with the 2016-era schema
  and SQL.

## License and redistribution

This repository contains only orchestration glue. It does not include or
redistribute the Gazelle source or the What.CD data. Respect the licenses and terms
attached to each.
