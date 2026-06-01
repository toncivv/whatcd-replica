-- ---------------------------------------------------------------------------
-- Schema reconciliation: the goodbye dump's tables are an older/narrower schema
-- than the public Gazelle code expects, so the code SELECTs columns the dump's
-- tables don't have. Each ALTER below re-adds a column the code needs, with the
-- definition copied from gazelle.sql and a neutral default so backfilled rows
-- render as "empty" rather than changing meaning.
--
-- This whole file is re-runnable: every ALTER is guarded so re-running it on an
-- already-fixed DB is a no-op instead of an "column already exists" error. The
-- guard uses a stored procedure because MySQL lacks "ADD COLUMN IF NOT EXISTS"
-- on 5.7.
-- ---------------------------------------------------------------------------

DELIMITER $$

DROP PROCEDURE IF EXISTS _add_col $$
CREATE PROCEDURE _add_col(
  IN tbl  VARCHAR(64),
  IN col  VARCHAR(64),
  IN ddl  VARCHAR(255)   -- the column definition, e.g. "int(10) NOT NULL DEFAULT '0'"
)
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = tbl AND COLUMN_NAME = col
  ) THEN
    SET @s = CONCAT('ALTER TABLE `', tbl, '` ADD COLUMN `', col, '` ', ddl);
    PREPARE st FROM @s; EXECUTE st; DEALLOCATE PREPARE st;
  END IF;
END $$

DELIMITER ;

-- collages
CALL _add_col('collages', 'Deleted',          "enum('0','1') NOT NULL DEFAULT '0'");
CALL _add_col('collages', 'Description',       "text NOT NULL");
CALL _add_col('collages', 'UserID',            "int(10) NOT NULL DEFAULT '0'");
CALL _add_col('collages', 'Locked',            "enum('0','1') NOT NULL DEFAULT '0'");
CALL _add_col('collages', 'MaxGroups',         "int(10) NOT NULL DEFAULT '0'");
CALL _add_col('collages', 'MaxGroupsPerUser',  "int(10) NOT NULL DEFAULT '0'");
CALL _add_col('collages', 'Featured',          "tinyint(4) NOT NULL DEFAULT '0'");

-- collages_torrents
CALL _add_col('collages_torrents', 'UserID', "int(10) NOT NULL DEFAULT '0'");
CALL _add_col('collages_torrents', 'Sort',   "int(10) NOT NULL DEFAULT '0'");

-- torrents_group
CALL _add_col('torrents_group', 'WikiBody',    "text NOT NULL");
CALL _add_col('torrents_group', 'WikiImage',   "varchar(255) NOT NULL DEFAULT ''");
CALL _add_col('torrents_group', 'VanityHouse', "enum('0','1') NOT NULL DEFAULT '0'");
CALL _add_col('torrents_group', 'RevisionID',  "int(12) DEFAULT NULL");

-- torrents
CALL _add_col('torrents', 'UserID',            "int(10) DEFAULT NULL");
CALL _add_col('torrents', 'FileCount',         "int(6) NOT NULL DEFAULT '0'");
CALL _add_col('torrents', 'Leechers',          "int(6) NOT NULL DEFAULT '0'");
CALL _add_col('torrents', 'Seeders',           "int(6) NOT NULL DEFAULT '0'");
CALL _add_col('torrents', 'last_action',       "datetime NOT NULL DEFAULT '0000-00-00 00:00:00'");
CALL _add_col('torrents', 'FreeTorrent',       "enum('0','1','2') NOT NULL DEFAULT '0'");
CALL _add_col('torrents', 'FreeLeechType',     "enum('0','1','2','3','4','5','6','7') NOT NULL DEFAULT '0'");
CALL _add_col('torrents', 'Description',        "text");
CALL _add_col('torrents', 'Snatched',          "int(10) unsigned NOT NULL DEFAULT '0'");
CALL _add_col('torrents', 'balance',           "bigint(20) NOT NULL DEFAULT '0'");
CALL _add_col('torrents', 'LastReseedRequest', "datetime NOT NULL DEFAULT '0000-00-00 00:00:00'");
CALL _add_col('torrents', 'TranscodedFrom',    "int(10) NOT NULL DEFAULT '0'");

-- torrents_tags
CALL _add_col('torrents_tags', 'PositiveVotes', "int(6) NOT NULL DEFAULT '1'");
CALL _add_col('torrents_tags', 'NegativeVotes', "int(6) NOT NULL DEFAULT '1'");
CALL _add_col('torrents_tags', 'UserID',        "int(10) DEFAULT NULL");

-- torrents_artists (user.php profile reads COUNT(...) WHERE UserID = ...)
CALL _add_col('torrents_artists', 'UserID', "int(10) unsigned NOT NULL DEFAULT '0'");

-- artists_group
CALL _add_col('artists_group', 'RevisionID',    "int(12) DEFAULT NULL");
CALL _add_col('artists_group', 'VanityHouse',   "tinyint(1) DEFAULT '0'");
CALL _add_col('artists_group', 'LastCommentID', "int(10) NOT NULL DEFAULT '0'");

DROP PROCEDURE IF EXISTS _add_col;
