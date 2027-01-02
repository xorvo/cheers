use std::{
    io,
    os::unix::fs::PermissionsExt,
    path::Path,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use crate::push;
use anyhow::{Result, ensure};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use rand::{RngCore, rngs::OsRng};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior, params};
use serde::{Deserialize, Serialize};
use serde_json::{
    Value, json,
    ser::{CompactFormatter, Formatter},
};
use sha2::{Digest, Sha256};
use uuid::Uuid;

const MAX_UNSAVED: u32 = 2000;
const MAX_AGE: f64 = 30. * 86_400.;
const MAX_ITEM: usize = 64 * 1024;
const MAX_INVITES: u32 = 32;

pub fn open(path: &Path) -> Result<Connection> {
    let db = Connection::open(path)?;
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))?;
    db.busy_timeout(Duration::from_secs(10))?;
    db.execute_batch("PRAGMA foreign_keys=ON; PRAGMA secure_delete=ON; PRAGMA journal_mode=WAL;")?;
    db.execute_batch(include_str!("schema.sql"))?;
    Ok(db)
}

pub fn digest(data: impl AsRef<[u8]>) -> [u8; 32] {
    Sha256::digest(data).into()
}

fn new_secret(name: &str) -> Result<String> {
    ensure!(
        !name.trim().is_empty()
            && name.chars().count() <= 100
            && !name
                .chars()
                .any(|c| c.is_control() || (c != ' ' && c.is_whitespace())),
        "Use a printable device name of 1–100 characters."
    );
    let mut raw = [0; 32];
    OsRng.try_fill_bytes(&mut raw)?;
    Ok(URL_SAFE_NO_PAD.encode(raw))
}

pub fn create_invite(db: &Connection, name: &str) -> Result<String> {
    let (invite, _) = create_invite_with_expiry(db, name)?;
    Ok(invite)
}

fn create_invite_with_expiry(db: &Connection, name: &str) -> Result<(String, i64)> {
    let invite = new_secret(name)?;
    let hash = digest(&invite);
    db.execute("DELETE FROM invites WHERE expires <= unixepoch()", [])?;
    db.execute(
        "INSERT INTO invites (digest,name,expires) VALUES (?,?,unixepoch()+300)",
        params![hash, name],
    )?;
    db.execute(
        "DELETE FROM invites WHERE rowid IN (
            SELECT rowid FROM invites ORDER BY rowid DESC LIMIT -1 OFFSET ?)",
        [MAX_INVITES],
    )?;
    let expires: i64 = db.query_row(
        "SELECT expires FROM invites WHERE digest=?",
        [hash],
        |row| row.get(0),
    )?;
    Ok((invite, expires))
}

pub fn add_device(db: &Connection, name: &str) -> Result<String> {
    let token = new_secret(name)?;
    db.execute(
        "INSERT INTO devices VALUES (?,?,?)",
        params![Uuid::new_v4().to_string(), name, digest(&token)],
    )?;
    Ok(token)
}

#[derive(Debug)]
pub enum Failure {
    Unauthorized,
    Invalid,
    Database,
    PushUnavailable,
}

impl From<rusqlite::Error> for Failure {
    fn from(_: rusqlite::Error) -> Self {
        Self::Database
    }
}

type Outcome<T> = std::result::Result<T, Failure>;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Batch {
    changes: Vec<Value>,
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase", deny_unknown_fields)]
enum Change<'a> {
    Put {
        #[serde(rename = "opID")]
        op: &'a str,
        #[serde(borrow)]
        item: Item<'a>,
    },
    Patch {
        #[serde(rename = "opID")]
        op: &'a str,
        id: &'a str,
        read: Option<bool>,
        pinned: Option<bool>,
    },
    Delete {
        #[serde(rename = "opID")]
        op: &'a str,
        id: &'a str,
        #[serde(rename = "ifUnsaved", default)]
        if_unsaved: bool,
    },
}

// The wire format is an explicit allowlist. Local actions and file paths
// have no place in records delivered to another device.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Item<'a> {
    pub id: &'a str,
    pub date: f64,
    pub source: &'a str,
    pub message: &'a str,
    pub title: &'a str,
    pub attention: bool,
    pub read: bool,
    pinned: bool,
    #[serde(rename = "thread")]
    _thread: Option<&'a str>,
    pub subtitle: Option<&'a str>,
    url: Option<&'a str>,
    replacement: Option<&'a str>,
    pub progress: Option<u8>,
}

fn valid_id(s: &str) -> bool {
    s.len() == 36 && Uuid::try_parse(s).is_ok()
}

// Existing v1 receipt hashes use compact, sorted UTF-8 JSON, with exponents
// padded to two digits for dates smaller than 0.0001.
struct ReceiptFormat;
impl Formatter for ReceiptFormat {
    fn write_f64<W: io::Write + ?Sized>(&mut self, w: &mut W, value: f64) -> io::Result<()> {
        if value > 0. && value < 1e-4 {
            let s = format!("{value:e}");
            if let Some((base, exponent)) = s.split_once("e-") {
                return write!(w, "{base}e-{exponent:0>2}");
            }
        }
        CompactFormatter.write_f64(w, value)
    }
}

fn encode(value: &Value) -> Vec<u8> {
    let mut bytes = vec![];
    value
        .serialize(&mut serde_json::Serializer::with_formatter(
            &mut bytes,
            ReceiptFormat,
        ))
        .expect("JSON values serialize to bytes");
    bytes
}

fn apply(
    db: &Connection,
    device: &str,
    device_name: &str,
    value: &Value,
    push_enabled: bool,
) -> Outcome<bool> {
    // Optional v1 fields must be omitted, not explicitly null.
    for obj in [value, &value["item"]] {
        if obj
            .as_object()
            .is_some_and(|fields| fields.values().any(Value::is_null))
        {
            return Err(Failure::Invalid);
        }
    }
    if !value.is_object() || value.get("item").is_some_and(|item| !item.is_object()) {
        return Err(Failure::Invalid);
    }
    let change = Change::deserialize(value).map_err(|_| Failure::Invalid)?;
    let (op, id) = match &change {
        Change::Put { op, item } => (*op, item.id),
        Change::Patch { op, id, .. } | Change::Delete { op, id, .. } => (*op, *id),
    };
    if !valid_id(op) || !valid_id(id) {
        return Err(Failure::Invalid);
    }
    let hash = digest(encode(value));
    let receipt = db
        .query_row("SELECT device,digest FROM receipts WHERE op=?", [op], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, Vec<u8>>(1)?))
        })
        .optional()?;
    if let Some((owner, old_hash)) = receipt {
        return if owner == device && old_hash == hash {
            Ok(false)
        } else {
            Err(Failure::Invalid)
        };
    }
    let mut put_id = None;
    match change {
        Change::Put { item, .. } => {
            if !(0.0..=253_402_300_799.0).contains(&item.date)
                || item.progress.is_some_and(|p| p > 100)
                || item
                    .url
                    .is_some_and(|url| !crate::web_link::valid_web_link(url))
                || encode(&value["item"]).len() > MAX_ITEM
                || db
                    .prepare_cached("SELECT 1 FROM receipts WHERE put_id=?")?
                    .exists([id])?
            {
                return Err(Failure::Invalid);
            }
            let mut data = value["item"].clone();
            let replacement = if item.pinned {
                data.as_object_mut().unwrap().remove("replacement");
                None
            } else {
                item.replacement
            };
            db.execute(
                "INSERT OR REPLACE INTO inbox VALUES (?,?,?,?,?,?,?)",
                params![
                    id,
                    device,
                    item.source,
                    replacement,
                    item.date,
                    item.pinned,
                    encode(&data)
                ],
            )?;
            if push_enabled {
                push::enqueue(db, device, device_name, &item)?;
            }
            put_id = Some(id);
        }
        Change::Patch { read, pinned, .. } => {
            if read.is_none() && pinned.is_none() {
                return Err(Failure::Invalid);
            }
            let row: Option<Vec<u8>> = db
                .query_row("SELECT data FROM inbox WHERE id=?", [id], |r| r.get(0))
                .optional()?;
            if let Some(raw) = row {
                let mut data: Value =
                    serde_json::from_slice(&raw).map_err(|_| Failure::Database)?;
                if let Some(read) = read {
                    data["read"] = read.into();
                    if read {
                        db.execute("DELETE FROM push_jobs WHERE item=?", [id])?;
                    }
                }
                if let Some(pinned) = pinned {
                    data["pinned"] = pinned.into();
                }
                let saved = data["pinned"] == true;
                if saved {
                    data.as_object_mut()
                        .ok_or(Failure::Database)?
                        .remove("replacement");
                }
                db.execute(
                    "UPDATE inbox SET data=?, pinned=?, replacement=? WHERE id=?",
                    params![encode(&data), saved, data["replacement"].as_str(), id],
                )?;
            }
        }
        Change::Delete { if_unsaved, .. } => {
            db.execute(
                "DELETE FROM inbox WHERE id=? AND (pinned=0 OR ?=0)",
                params![id, if_unsaved],
            )?;
        }
    }
    db.execute(
        "INSERT INTO receipts VALUES (?,?,?,?)",
        params![op, device, hash, put_id],
    )?;
    Ok(true)
}

pub enum Request<'a> {
    Pair,
    Invite(&'a [u8]),
    Push(&'a [u8], bool),
    Changes(&'a [u8], bool),
    Snapshot(Option<&'a str>, bool),
    Question(&'a [u8], bool),
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct InviteRequest {
    name: String,
}

pub fn transact(
    db: &mut Connection,
    token: &[u8; 32],
    request: Request<'_>,
) -> Outcome<Option<Value>> {
    let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
    if let Request::Pair = request {
        // Consume the invitation and issue the device token in the same transaction.
        let name: String = tx
            .query_row(
                "DELETE FROM invites WHERE digest=? AND expires > unixepoch() RETURNING name",
                [token],
                |row| row.get(0),
            )
            .optional()?
            .ok_or(Failure::Unauthorized)?;
        let device_token = add_device(&tx, &name).map_err(|_| Failure::Database)?;
        tx.commit()?;
        return Ok(Some(json!({"token":device_token})));
    }
    let (id, name): (String, String) = tx
        .query_row(
            "SELECT id,name FROM devices WHERE digest=?",
            [token],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )
        .optional()?
        .ok_or(Failure::Unauthorized)?;
    if let Request::Invite(raw) = request {
        let req: InviteRequest = serde_json::from_slice(raw).map_err(|_| Failure::Invalid)?;
        let (invite, expires) =
            create_invite_with_expiry(&tx, &req.name).map_err(|_| Failure::Invalid)?;
        tx.commit()?;
        return Ok(Some(json!({"invite": invite, "expires": expires})));
    }
    if let Request::Push(raw, enabled) = request {
        let result = push::configure(&tx, &id, raw, enabled);
        // When the service is disabled, discard any old subscription so a
        // future restart cannot resume a less private setting.
        if result.is_ok() || matches!(result, Err(Failure::PushUnavailable)) {
            tx.commit()?;
        }
        return result.map(|()| Some(json!({"ok": true})));
    }
    let mut changed = false;
    if let Request::Changes(raw, enabled) = request {
        if raw.iter().find(|b| !b.is_ascii_whitespace()) != Some(&b'{') {
            return Err(Failure::Invalid);
        }
        let batch: Batch = serde_json::from_slice(raw).map_err(|_| Failure::Invalid)?;
        if !(1..=100).contains(&batch.changes.len()) {
            return Err(Failure::Invalid);
        }
        for mut value in batch.changes {
            value.sort_all_objects();
            changed |= apply(&tx, &id, &name, &value, enabled)?;
        }
    }
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f64();
    let mut result = json!({"ok":true});
    if let Request::Question(raw, enabled) = request {
        (result, changed) = question(&tx, &id, &name, raw, enabled, now)?;
    }
    let expired = tx.execute(
        "DELETE FROM inbox WHERE pinned=0 AND created<?",
        [now - MAX_AGE],
    )?;
    if changed {
        tx.execute(
            "DELETE FROM inbox WHERE rowid IN (
                    SELECT rowid FROM inbox WHERE pinned=0
                    ORDER BY created DESC, rowid DESC LIMIT -1 OFFSET ?)",
            [MAX_UNSAVED],
        )?;
    }
    if changed || expired > 0 {
        tx.execute(
            "UPDATE state SET revision=hex(randomblob(16)) WHERE id=1",
            [],
        )?;
    }
    let Request::Snapshot(since, questions) = request else {
        tx.commit()?;
        return Ok(Some(result));
    };
    let revision: String =
        tx.query_row("SELECT revision FROM state WHERE id=1", [], |r| r.get(0))?;
    // A client upgrading with a cached legacy revision needs a fresh snapshot.
    let revision = if questions {
        format!("q-{revision}")
    } else {
        revision
    };
    if Some(revision.as_str()) == since {
        tx.commit()?;
        return Ok(None);
    }
    let mut items = Vec::new();
    {
        let mut query = tx.prepare(
            "SELECT i.data,d.id,d.name,q.choices,q.expires,q.answer IS NOT NULL,q.cancelled
                    FROM inbox i JOIN devices d ON d.id=i.device
                    LEFT JOIN questions q ON q.item=i.id ORDER BY i.created DESC, i.rowid DESC",
        )?;
        let mut rows = query.query([])?;
        while let Some(row) = rows.next()? {
            let data = row.get_ref(0)?.as_blob().map_err(|_| Failure::Database)?;
            let mut item: Value = serde_json::from_slice(data).map_err(|_| Failure::Database)?;
            item["deviceID"] = row.get::<_, String>(1)?.into();
            item["deviceName"] = row.get::<_, String>(2)?.into();
            if questions && let Some(raw) = row.get::<_, Option<String>>(3)? {
                let choices: Vec<String> =
                    serde_json::from_str(&raw).map_err(|_| Failure::Database)?;
                item["question"] = json!({"choices":choices,"expires":row.get::<_,f64>(4)?,
                    "answered":row.get::<_,bool>(5)?, "cancelled":row.get::<_,bool>(6)?});
            }
            items.push(item);
        }
    }
    tx.commit()?;
    let mut snapshot = json!({"revision":revision,"device":{"id":id,"name":name}});
    snapshot["items"] = Value::Array(items);
    Ok(Some(snapshot))
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase", deny_unknown_fields)]
enum Question {
    Ask {
        source: String,
        message: String,
        choices: Vec<String>,
        timeout: u32,
    },
    Reply {
        id: String,
        answer: String,
    },
    Status {
        id: String,
    },
    Cancel {
        id: String,
    },
}

// All transitions run inside the same immediate transaction as normal inbox
// changes. Losing a race is a terminal result, never a retryable outbox edit.
fn question(
    db: &Connection,
    device: &str,
    name: &str,
    raw: &[u8],
    push: bool,
    now: f64,
) -> Outcome<(Value, bool)> {
    let request: Question = serde_json::from_slice(raw).map_err(|_| Failure::Invalid)?;
    let id = match &request {
        Question::Ask {
            source,
            message,
            choices,
            timeout,
        } => {
            if !(1..=86400).contains(timeout)
                || source.trim().is_empty()
                || source.len() > 256
                || source.contains(char::is_control)
                || message.trim().is_empty()
                || choices.len() > 8
                || choices.iter().enumerate().any(|(i, c)| {
                    c.is_empty()
                        || c.trim() != c
                        || c.len() > 80
                        || c.contains(char::is_control)
                        || choices[..i].contains(c)
                })
            {
                return Err(Failure::Invalid);
            }
            let id = Uuid::new_v4().to_string();
            let expires = now + f64::from(*timeout);
            let put = json!({"kind":"put","opID":Uuid::new_v4().to_string(),"item":{
                "id":id,"date":now,"title":"Cheers","source":source,"message":message,
                "attention":true,"read":false,"pinned":false}});
            apply(db, device, name, &put, push)?;
            db.execute(
                "INSERT INTO questions(item,choices,expires) VALUES(?,?,?)",
                params![id, json!(choices).to_string(), expires],
            )?;
            db.execute(
                "UPDATE push_jobs SET expires=min(expires,?) WHERE item=?",
                params![expires.ceil() as i64, id],
            )?;
            return Ok((json!({"id":id,"state":"pending"}), true));
        }
        Question::Reply { id, .. } | Question::Status { id } | Question::Cancel { id } => id,
    };
    if !valid_id(id) {
        return Err(Failure::Invalid);
    }
    let row = db
        .query_row(
            "SELECT i.device, q.choices, q.expires, q.answer, q.cancelled
         FROM questions q JOIN inbox i ON i.id=q.item WHERE q.item=?",
            [id],
            |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, f64>(2)?,
                    r.get::<_, Option<String>>(3)?,
                    r.get::<_, bool>(4)?,
                ))
            },
        )
        .optional()?;
    let Some((owner, choices, expires, answer, cancelled)) = row else {
        return Ok((json!({"id":id,"state":"removed"}), false));
    };
    if owner != device && !matches!(request, Question::Reply { .. }) {
        return Err(Failure::Unauthorized);
    }
    if let Some(answer) = answer {
        let mut result = json!({"id":id,"state":"answered"});
        if matches!(request, Question::Status { .. }) {
            result["answer"] = answer.into();
        }
        return Ok((result, false));
    }
    if cancelled || now >= expires {
        return Ok((
            json!({"id":id,"state":if cancelled {"cancelled"}else{"expired"}}),
            false,
        ));
    }
    let state = match &request {
        Question::Reply { answer, .. } => {
            let labels: Vec<String> =
                serde_json::from_str(&choices).map_err(|_| Failure::Database)?;
            if answer.trim().is_empty()
                || answer.len() > 4096
                || answer.contains(char::is_control)
                || (!labels.is_empty() && !labels.contains(answer))
            {
                return Err(Failure::Invalid);
            }
            db.execute(
                "UPDATE questions SET answer=? WHERE item=?",
                params![answer, id],
            )?;
            "answered"
        }
        Question::Cancel { .. } => {
            db.execute("UPDATE questions SET cancelled=1 WHERE item=?", [id])?;
            "cancelled"
        }
        _ => return Ok((json!({"id":id,"state":"pending"}), false)),
    };
    db.execute("DELETE FROM push_jobs WHERE item=?", [id])?;
    Ok((json!({"id":id,"state":state,"accepted":true}), true))
}
