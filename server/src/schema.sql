CREATE TABLE IF NOT EXISTS devices (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, digest BLOB UNIQUE
);
CREATE TABLE IF NOT EXISTS invites (
    digest BLOB PRIMARY KEY, name TEXT NOT NULL, expires INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS inbox (
    id TEXT PRIMARY KEY, device TEXT NOT NULL REFERENCES devices(id),
    source TEXT NOT NULL, replacement TEXT, created REAL NOT NULL,
    pinned INTEGER NOT NULL, data BLOB NOT NULL,
    UNIQUE(device, source, replacement)
);
CREATE INDEX IF NOT EXISTS expiry ON inbox(pinned, created);
-- Keep receipts after expiry/deletion so retries never resurrect an old put.
CREATE TABLE IF NOT EXISTS receipts (
    op TEXT PRIMARY KEY, device TEXT NOT NULL, digest BLOB NOT NULL, put_id TEXT UNIQUE
);
CREATE TABLE IF NOT EXISTS state (id INTEGER PRIMARY KEY, revision TEXT NOT NULL);
INSERT OR IGNORE INTO state VALUES(1, hex(randomblob(16)));

-- One subscription per paired device. Deleting a subscription cancels queued
-- alerts. Item replacement, expiry and deletion cancel them via the second FK.
CREATE TABLE IF NOT EXISTS push_devices (
    device TEXT PRIMARY KEY REFERENCES devices(id) ON DELETE CASCADE,
    token TEXT NOT NULL UNIQUE,
    settings TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS push_jobs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    device TEXT NOT NULL REFERENCES push_devices(device) ON DELETE CASCADE,
    item TEXT NOT NULL REFERENCES inbox(id) ON DELETE CASCADE,
    payload BLOB NOT NULL,
    due INTEGER NOT NULL DEFAULT (unixepoch()),
    expires INTEGER NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    UNIQUE(device, item)
);
CREATE INDEX IF NOT EXISTS push_item ON push_jobs(item);
CREATE INDEX IF NOT EXISTS push_due ON push_jobs(due);
CREATE TRIGGER IF NOT EXISTS unsubscribe_on_revoke
AFTER UPDATE OF digest ON devices WHEN NEW.digest IS NULL BEGIN
    DELETE FROM push_devices WHERE device=NEW.id;
END;

-- Keep replies out of inbox snapshots. Only the asking device can poll for text.
CREATE TABLE IF NOT EXISTS questions (
    item TEXT PRIMARY KEY REFERENCES inbox(id) ON DELETE CASCADE,
    choices TEXT NOT NULL, expires REAL NOT NULL,
    answer TEXT, cancelled INTEGER NOT NULL DEFAULT 0
);
