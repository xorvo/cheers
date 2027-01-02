use crate::{
    Filter, Send,
    api::{Client, Credentials, Device, Item, Snapshot},
};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior::Immediate, params};
use serde_json::{Value, from_str, json, to_string};
use std::{
    collections::{HashMap, HashSet},
    env,
    fs::{self, File},
    path::PathBuf,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use uuid::Uuid;

const SCHEMA: &str = "
PRAGMA secure_delete=ON;
PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS session (
    id INTEGER PRIMARY KEY, credentials TEXT, device TEXT, revision TEXT
);
CREATE TABLE IF NOT EXISTS items (
    id TEXT PRIMARY KEY, origin TEXT, slot TEXT UNIQUE, data TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS detached (
    id TEXT PRIMARY KEY REFERENCES items(id) ON DELETE CASCADE, device TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS pending (seq INTEGER PRIMARY KEY AUTOINCREMENT, op TEXT);
";

pub struct Store {
    db: Connection,
    directory: PathBuf,
}

pub enum Edit {
    Read(bool),
    Save(bool),
    Remove,
}

fn now() -> Result<f64> {
    Ok(SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs_f64())
}

fn device(db: &Connection) -> Result<Option<Device>> {
    let encoded: Option<String> = db
        .query_row("SELECT device FROM session WHERE id=1", [], |r| r.get(0))
        .optional()?;
    Ok(encoded.as_deref().map(from_str).transpose()?)
}

fn pending(db: &Connection) -> Result<usize> {
    Ok(db.query_row("SELECT COUNT(*) FROM pending", [], |r| r.get(0))?)
}

fn enqueue(db: &Connection, mut change: Value) -> Result<()> {
    change["opID"] = Uuid::new_v4().to_string().into();
    db.execute("INSERT INTO pending(op) VALUES(?)", [to_string(&change)?])?;
    db.execute("UPDATE session SET revision=NULL", [])?;
    Ok(())
}

fn insert(db: &Connection, item: &Item, importing: bool) -> Result<()> {
    let slot = if let Some(id) = &item.replacement
        && !item.pinned
    {
        Some(to_string(&(&item.device_id, &item.source, id))?)
    } else {
        None
    };
    let sql = if importing {
        "INSERT INTO items VALUES(?,?,?,?)"
    } else {
        "INSERT OR REPLACE INTO items VALUES(?,?,?,?)"
    };
    db.prepare_cached(sql)?
        .execute(params![item.id, item.device_id, slot, to_string(item)?])?;
    Ok(())
}

// Older agents append a standalone URL. Keep it out of shared preview text
// without stripping inline links or turning a URL-only message into empty text.
fn trailing_link(message: &str) -> Option<(&str, &str)> {
    let (body, last) = message.trim_end().rsplit_once('\n')?;
    let body = body.trim_end();
    let link = last.trim_start();
    (!body.is_empty() && crate::web_link::valid_web_link(link)).then_some((body, link))
}

impl Store {
    pub fn open() -> Result<Self> {
        let directory = if let Some(path) = env::var_os("CHEERS_DATA_DIR") {
            path.into()
        } else if let Some(path) = env::var_os("XDG_STATE_HOME") {
            PathBuf::from(path).join("cheers")
        } else {
            PathBuf::from(env::var_os("HOME").context("Missing HOME directory.")?)
                .join(".local/state/cheers")
        };
        fs::create_dir_all(&directory)?;
        let db = Connection::open(directory.join("linux.sqlite3"))?;
        db.busy_timeout(Duration::from_secs(10))?;
        db.execute_batch(SCHEMA)?;
        db.execute(
            "DELETE FROM items WHERE origin IS NULL AND json_extract(data,'$.pinned')=0
                    AND json_extract(data,'$.date')<?",
            [now()? - 30.0 * 86400.0],
        )?;
        Ok(Self { db, directory })
    }

    pub fn send(&mut self, message: Send) -> Result<bool> {
        let mut item = Item {
            id: Uuid::new_v4().to_string(),
            date: now()?,
            device_id: None,
            device_name: None,
            title: message.title,
            message: message.message,
            source: message.source,
            thread: message.thread,
            url: message.link,
            progress: message.progress,
            attention: message.attention,
            subtitle: message.subtitle,
            replacement: message.id.filter(|_| !message.keep_history),
            read: false,
            pinned: false,
            question: None,
        };
        let db = self.db.transaction_with_behavior(Immediate)?;
        if !message.local_only
            && let Some(device) = device(&db)?
        {
            let mut original = None;
            if item.url.is_none()
                && let Some((body, link)) = trailing_link(&item.message)
            {
                item.url = Some(link.to_owned());
                let body = body.to_owned();
                original = Some(std::mem::replace(&mut item.message, body));
            }
            if to_string(&item)?.len() <= 65536 {
                enqueue(&db, json!({"kind":"put","item":item}))?;
                item.device_id = Some(device.id);
                item.device_name = Some(device.name);
            } else {
                if let Some(text) = original {
                    item.message = text;
                    item.url = None;
                }
                eprintln!("cheers: over 64 KiB, keeping this item local.");
            }
        }
        insert(&db, &item, false)?;
        if item.device_id.is_none() {
            db.execute("DELETE FROM items WHERE rowid IN (
                       SELECT rowid FROM items WHERE origin IS NULL AND json_extract(data,'$.pinned')=0
                       ORDER BY rowid DESC LIMIT -1 OFFSET 2000)", [])?;
        }
        db.commit()?;
        Ok(item.device_id.is_some())
    }

    pub fn edit(&mut self, id: Option<String>, change: Edit) -> Result<()> {
        let db = self.db.transaction_with_behavior(Immediate)?;
        let rows = db
            .prepare("SELECT data FROM items WHERE ?1 IS NULL OR id=?1")?
            .query_map([&id], |row| row.get::<_, String>(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        ensure!(id.is_none() || !rows.is_empty(), "Unknown notification ID.");
        for data in rows {
            let mut row: Item = from_str(&data)?;
            let mut op = json!({"kind":"patch","id":row.id});
            match change {
                Edit::Read(read) if read != row.read => {
                    row.read = read;
                    op["read"] = read.into();
                }
                Edit::Save(saved) if saved != row.pinned => {
                    row.pinned = saved;
                    op["pinned"] = saved.into();
                    if saved {
                        row.replacement = None;
                    }
                }
                Edit::Remove if id.is_some() || !row.pinned => {
                    db.execute("DELETE FROM items WHERE id=?", [&row.id])?;
                    op["kind"] = "delete".into();
                    if id.is_none() {
                        op["ifUnsaved"] = true.into();
                    }
                }
                _ => continue,
            }
            if !matches!(change, Edit::Remove) {
                db.execute(
                    "UPDATE items SET data=?,slot=CASE WHEN ? THEN NULL ELSE slot END WHERE id=?",
                    params![to_string(&row)?, row.pinned, row.id],
                )?;
            }
            if row.device_id.is_some() {
                enqueue(&db, op)?;
            }
        }
        db.commit()?;
        Ok(())
    }

    pub fn history(&self, filter: Filter) -> Result<()> {
        let mut rows = Vec::new();
        let mut stmt = self.db.prepare("SELECT data FROM items")?;
        for data in stmt.query_map([], |r| r.get::<_, String>(0))? {
            let item: Item = from_str(&data?)?;
            if (filter.unread && item.read)
                || (filter.saved && !item.pinned)
                || (filter.attention && (!item.attention || item.read))
                || filter.source.as_ref().is_some_and(|s| s != &item.source)
                || filter.device.is_some()
                    && filter.device != item.device_id
                    && filter.device != item.device_name
            {
                continue;
            }
            rows.push(item);
        }
        rows.sort_by(|a, b| b.date.total_cmp(&a.date));
        if filter.json {
            println!("{}", to_string(&rows)?);
        } else {
            for row in rows {
                let flag = if row.read {
                    " "
                } else if row.attention {
                    "!"
                } else {
                    "•"
                };
                let device = row.device_name.as_deref().unwrap_or("Local");
                let mut line =
                    [flag, &row.id, device, &row.source, &row.title, &row.message].join("  ");
                if let Some(q) = row.question {
                    let label = if q.answered {
                        "Answered".into()
                    } else if q.cancelled {
                        "Cancelled".into()
                    } else if now()? >= q.expires {
                        "Expired".into()
                    } else if q.choices.is_empty() {
                        "Reply requested".into()
                    } else {
                        q.choices.join(" / ")
                    };
                    line.push_str(&format!("  [{label}]"));
                }
                if let Some(url) = row.url {
                    line.push_str("  ");
                    line.push_str(&url);
                }
                println!("{}", line.replace(char::is_control, " "));
            }
        }
        Ok(())
    }

    // Serialize only network exchanges. Local edits can continue in other
    // processes during a slow sync without losing their place in the outbox.
    fn lock(&self) -> Result<File> {
        let file = File::options()
            .append(true)
            .create(true)
            .open(self.directory.join("sync.lock"))?;
        file.lock()?;
        Ok(file)
    }

    pub fn status(&self) -> Result<()> {
        if let Some(device) = device(&self.db)? {
            println!(
                "{} ({}) · {} pending",
                device.name,
                device.id,
                pending(&self.db)?
            );
        } else {
            println!("Local only");
        }
        Ok(())
    }

    pub fn connect(&mut self, config: Credentials) -> Result<()> {
        let _lock = self.lock()?;
        ensure!(
            device(&self.db)?.is_none(),
            "Disconnect before pairing again."
        );
        let snapshot = Client::new(&config)?
            .fetch(None)?
            .context("Missing initial snapshot.")?;
        self.apply(&config, snapshot)
    }

    pub fn disconnect(&mut self, force: bool) -> Result<()> {
        let _lock = self.lock()?;
        let db = self.db.transaction_with_behavior(Immediate)?;
        let Some(device) = device(&db)? else {
            return Ok(());
        };
        ensure!(
            force || pending(&db)? == 0,
            "Unsent changes. Sync first or disconnect with --force."
        );
        db.execute_batch("DELETE FROM session; DELETE FROM pending;")?;
        db.execute(
            "DELETE FROM items WHERE origin != ? AND id NOT IN (SELECT id FROM detached)",
            [device.id],
        )?;
        db.execute_batch("INSERT OR IGNORE INTO detached SELECT id,origin FROM items WHERE origin IS NOT NULL;
            UPDATE items SET origin=NULL,slot=NULL,data=json_remove(data,'$.deviceID','$.deviceName','$.replacement','$.question')
            WHERE origin IS NOT NULL;")?;
        db.commit()?;
        Ok(())
    }

    pub fn automatic(&mut self) -> Result<()> {
        if env::var("CHEERS_OFFLINE").as_deref() != Ok("1")
            && device(&self.db)?.is_some()
            && let Err(err) = self.sync()
        {
            eprintln!(
                "cheers: using local cache, {} pending. {err:#}",
                pending(&self.db)?
            );
        }
        Ok(())
    }

    fn credentials(&self) -> Result<Credentials> {
        ensure!(
            device(&self.db)?.is_some(),
            "Run cheers cloud connect first."
        );
        let config: Credentials = from_str(&self.db.query_row(
            "SELECT credentials FROM session",
            [],
            |row| row.get::<_, String>(0),
        )?)?;
        Ok(config)
    }

    pub fn question_client(&self) -> Result<Client> {
        ensure!(
            env::var("CHEERS_OFFLINE").as_deref() != Ok("1"),
            "Questions require an online connection."
        );
        Client::new(&self.credentials()?)
    }

    pub fn pair_client(&self) -> Result<Client> {
        Client::new(&self.credentials()?)
    }

    pub fn sync(&mut self) -> Result<()> {
        let _lock = self.lock()?;
        let device = device(&self.db)?.context("Run cheers cloud connect first.")?;
        let config = self.credentials()?;
        let client = Client::new(&config)?;
        // Freeze the upper bound for this pass. Thirty 64 KiB operations
        // including envelopes fit under the server's 2 MiB batch limit.
        let end: i64 = self
            .db
            .query_row("SELECT COALESCE(MAX(seq),0) FROM pending", [], |r| r.get(0))?;
        loop {
            let mut stmt = self
                .db
                .prepare("SELECT seq,op FROM pending WHERE seq<=? ORDER BY seq LIMIT 30")?;
            let mut batch = Vec::new();
            let mut last = 0_i64;
            for row in
                stmt.query_map([end], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))?
            {
                let (seq, op) = row?;
                batch.push(op);
                last = seq;
            }
            if batch.is_empty() {
                break;
            }
            client.send(&batch)?;
            self.db
                .execute("DELETE FROM pending WHERE seq<=?", [last])?;
        }
        let revision: Option<String> =
            self.db
                .query_row("SELECT revision FROM session", [], |r| r.get(0))?;
        if let Some(snapshot) = client.fetch(revision.as_deref())? {
            ensure!(device.id == snapshot.device.id, "Unexpected device ID.");
            self.apply(&config, snapshot)?;
        }
        Ok(())
    }

    fn apply(&mut self, config: &Credentials, snapshot: Snapshot) -> Result<()> {
        let db = self.db.transaction_with_behavior(Immediate)?;
        // A concurrent local write invalidates this snapshot. Upload it first.
        if pending(&db)? > 0 {
            return Ok(());
        }
        Uuid::parse_str(&snapshot.device.id)?;
        ensure!(
            !snapshot.device.name.trim().is_empty()
                && !snapshot.device.name.contains(char::is_control)
                && !snapshot.revision.is_empty(),
            "Malformed snapshot."
        );
        db.execute(
            "INSERT OR REPLACE INTO session VALUES(1,?,?,?)",
            params![
                to_string(config)?,
                to_string(&snapshot.device)?,
                snapshot.revision
            ],
        )?;
        let originals = db
            .prepare("SELECT id, device FROM detached")?
            .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))?
            .collect::<rusqlite::Result<HashMap<_, _>>>()?;
        let mut seen = HashSet::new();
        db.execute("DELETE FROM items WHERE origin IS NOT NULL", [])?;
        for row in snapshot.items {
            Uuid::parse_str(&row.id)?;
            let origin = row.device_id.as_deref().context("Missing origin.")?;
            Uuid::parse_str(origin)?;
            ensure!(
                seen.insert(row.id.clone())
                    && row.device_name.is_some()
                    && row
                        .url
                        .as_deref()
                        .is_none_or(crate::web_link::valid_web_link)
                    && row.progress.unwrap_or_default() <= 100
                    && (0.0..=253402300799.0).contains(&row.date),
                "Invalid shared item."
            );
            // Only known originals can reclaim a private row after re-pairing.
            let original = originals.get(&row.id) == row.device_id.as_ref();
            if original {
                db.execute("DELETE FROM items WHERE id=?", [&row.id])?;
            } else if db
                .prepare_cached("SELECT 1 FROM items WHERE id=?")?
                .exists([&row.id])?
            {
                continue;
            }
            insert(&db, &row, true)?;
            if original {
                db.execute("INSERT INTO detached VALUES(?,?)", params![row.id, origin])?;
            }
        }
        db.commit()?;
        Ok(())
    }
}
