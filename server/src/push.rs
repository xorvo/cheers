//! A push is queued in the same transaction as the first successful put.
//! The worker leases one job at a time and releases SQLite before any network I/O.
use crate::store::{Failure, Item};
use rusqlite::{Connection, OptionalExtension, Result, TransactionBehavior, params};
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::collections::{BTreeMap, BTreeSet};
use uuid::Uuid;

const MAX_JOBS: usize = 512;
const TTL: i64 = 900;
const MAX_ATTEMPTS: u32 = 6;
const SOUNDS: &[&str] = &[
    "silent", "default", "Bloom", "Clink", "Drift", "Failure", "Knock", "Pebble", "Pop", "Success",
];

#[derive(Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
struct Registration {
    device_token: Option<String>,
    settings: Settings,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
struct Settings {
    mode: Mode,
    sound: String,
    private_preview: bool,
    source_sounds: BTreeMap<String, String>,
    muted_devices: BTreeSet<String>,
    // Keep older registrations byte-identical when a phone has no source mutes.
    #[serde(default, skip_serializing_if = "BTreeSet::is_empty")]
    muted_sources: BTreeSet<String>,
}

#[derive(Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Mode {
    Off,
    Attention,
    All,
}

pub fn configure(db: &Connection, device: &str, raw: &[u8], enabled: bool) -> Result<(), Failure> {
    let Registration {
        device_token,
        mut settings,
    } = serde_json::from_slice(raw).map_err(|_| Failure::Invalid)?;
    if settings.source_sounds.len() > 256
        || settings.muted_devices.len() > 256
        || settings.muted_sources.len() > 256
        || !SOUNDS.contains(&settings.sound.as_str())
        || settings
            .source_sounds
            .values()
            .any(|s| !SOUNDS.contains(&s.as_str()))
        || settings
            .muted_devices
            .iter()
            .any(|id| id.len() != 36 || Uuid::try_parse(id).is_err())
    {
        return Err(Failure::Invalid);
    }
    if settings.mode == Mode::Off {
        db.execute("DELETE FROM push_devices WHERE device=?", [device])?;
        return Ok(());
    }
    let token = device_token.ok_or(Failure::Invalid)?;
    if !(32..=512).contains(&token.len())
        || token.len() % 2 != 0
        || !token
            .bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
    {
        return Err(Failure::Invalid);
    }
    if !enabled {
        db.execute("DELETE FROM push_devices WHERE device=?", [device])?;
        return Err(Failure::PushUnavailable);
    }
    settings.muted_devices = settings
        .muted_devices
        .into_iter()
        .map(|id| id.to_ascii_lowercase())
        .collect();
    let config = serde_json::to_string(&settings).map_err(|_| Failure::Invalid)?;
    // Canonical settings make an unchanged re-registration a no-op. On a
    // re-pair, move the APNs token and drop any prior pairing's pending alerts.
    db.execute(
        "DELETE FROM push_devices WHERE (device=?1 OR token=?2)
         AND NOT (device=?1 AND token=?2 AND settings=?3)",
        params![device, token, config],
    )?;
    db.execute(
        "INSERT INTO push_devices(device,token,settings) VALUES(?,?,?)
         ON CONFLICT(device) DO NOTHING",
        params![device, token, config],
    )?;
    Ok(())
}

// Keep each character within four JSON bytes, even for untrusted control
// characters. Preserve line breaks in the message only.
fn preview(text: &str, max: usize, multiline: bool) -> String {
    let mut chars = text.chars();
    let mut s: String = chars
        .by_ref()
        .take(max)
        .map(|c| {
            if c.is_control() && !(multiline && c == '\n') {
                ' '
            } else {
                c
            }
        })
        .collect();
    if chars.next().is_some() {
        s.push('…');
    }
    s
}

fn payload(item: &Item<'_>, device_name: &str, settings: &Settings) -> Vec<u8> {
    let mut aps = json!({"alert":{"title":"Cheers","body":"You have a new notification."}});
    if !settings.private_preview {
        let mut context = vec![];
        for field in [
            preview(item.source.trim(), 80, false),
            preview(device_name.trim(), 100, false),
            item.progress.map(|n| format!("{n}%")).unwrap_or_default(),
            preview(item.subtitle.unwrap_or_default().trim(), 120, false),
        ] {
            if !field.is_empty() && !context.contains(&field) {
                context.push(field);
            }
        }
        aps["alert"] = json!({
            "title":preview(item.title, 120, false),
            "subtitle":context.join(" · "),
            "body":preview(item.message, 440, true)
        });
    }
    let sound = settings
        .source_sounds
        .get(item.source)
        .unwrap_or(&settings.sound);
    match sound.as_str() {
        "silent" => (),
        "default" => aps["sound"] = "default".into(),
        name => aps["sound"] = format!("{name}.aiff").into(),
    }
    // 860 characters at up to four bytes each leave space for separators,
    // progress, keys, UUID and sound within the 4096-byte APNs limit. The
    // validated, case-sensitive UUID routes taps even with private previews.
    json!({"aps":aps, "itemID":item.id})
        .to_string()
        .into_bytes()
}

pub fn enqueue(db: &Connection, origin: &str, device_name: &str, item: &Item<'_>) -> Result<()> {
    if item.read || (!item.attention && item.progress.is_some_and(|n| n < 100)) {
        return Ok(());
    }
    let mut stmt = db.prepare_cached(
        "SELECT device,settings FROM push_devices WHERE device != ?1
         AND ?2 >= unixepoch() - ?3",
    )?;
    let mut rows = stmt.query(params![origin, item.date, TTL])?;
    let mut added = false;
    while let Some(row) = rows.next()? {
        let device: String = row.get(0)?;
        let config: String = row.get(1)?;
        let Ok(settings) = serde_json::from_str::<Settings>(&config) else {
            continue;
        };
        if settings.muted_devices.contains(origin)
            || settings.muted_sources.contains(item.source)
            || settings.mode == Mode::Off
            || (settings.mode == Mode::Attention && !item.attention)
        {
            continue;
        }
        db.execute(
            "INSERT INTO push_jobs(device,item,payload,expires) VALUES(?,?,?,unixepoch()+?)",
            params![device, item.id, payload(item, device_name, &settings), TTL],
        )?;
        added = true;
    }
    if added {
        db.execute(
            "DELETE FROM push_jobs WHERE id IN
                (SELECT id FROM push_jobs ORDER BY id DESC LIMIT -1 OFFSET ?)",
            [MAX_JOBS],
        )?;
    }
    Ok(())
}

pub struct Job {
    pub id: i64,
    pub token: String,
    pub payload: Vec<u8>,
    pub attempts: u32,
}

pub enum Outcome {
    Sent,
    Retry,
    InvalidToken,
    Drop,
}

pub fn next(db: &mut Connection) -> Result<Option<Job>> {
    let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
    tx.execute(
        "DELETE FROM push_jobs WHERE expires<=unixepoch()
          OR (attempts>=? AND due<=unixepoch())",
        [MAX_ATTEMPTS],
    )?;
    let job = tx
        .query_row(
            "SELECT j.id,d.token,j.payload,j.attempts FROM push_jobs j
         JOIN push_devices d ON j.device=d.device
         WHERE j.due<=unixepoch() ORDER BY j.due,j.id LIMIT 1",
            [],
            |row| {
                Ok(Job {
                    id: row.get(0)?,
                    token: row.get(1)?,
                    payload: row.get(2)?,
                    attempts: row.get::<_, u32>(3)? + 1,
                })
            },
        )
        .optional()?;
    if let Some(ref job) = job {
        tx.execute(
            "UPDATE push_jobs SET attempts=attempts+1,due=unixepoch()+60 WHERE id=?",
            [job.id],
        )?;
    }
    tx.commit()?;
    Ok(job)
}

pub fn finish(db: &mut Connection, job: &Job, outcome: Outcome) -> Result<()> {
    // A late result must never affect a newer subscription or another claim.
    match outcome {
        Outcome::InvalidToken => {
            db.execute(
                "DELETE FROM push_devices WHERE token=? AND device IN
                 (SELECT device FROM push_jobs WHERE id=? AND attempts=?)",
                params![job.token, job.id, job.attempts],
            )?;
        }
        Outcome::Retry if job.attempts < MAX_ATTEMPTS => {
            let delay = 5 << job.attempts;
            db.execute(
                "UPDATE push_jobs SET due=unixepoch()+? WHERE id=? AND attempts=?",
                params![delay, job.id, job.attempts],
            )?;
        }
        _ => {
            db.execute(
                "DELETE FROM push_jobs WHERE id=? AND attempts=?",
                params![job.id, job.attempts],
            )?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::store::{self, Request};
    use serde_json::Value;
    use std::time::{SystemTime, UNIX_EPOCH};

    struct Inbox {
        db: Connection,
        mac: [u8; 32],
        phone: [u8; 32],
    }

    fn id() -> String {
        Uuid::new_v4().to_string()
    }

    fn put() -> Value {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_secs_f64();
        json!({"opID":id(),"kind":"put","item":{"id":id(),"date":now,"source":"CI",
               "title":"Build status","message":"Private 🥂","read":false,"pinned":false,
               "attention":false,"thread":"Internal"}})
    }

    fn registration() -> Value {
        json!({"deviceToken":"ab".repeat(32),"settings":{"mode":"all","privatePreview":true,
               "sound":"silent","sourceSounds":{},"mutedDevices":[]}})
    }

    impl Inbox {
        fn new() -> Self {
            let db = Connection::open_in_memory().unwrap();
            db.execute_batch("PRAGMA foreign_keys=ON").unwrap();
            db.execute_batch(include_str!("schema.sql")).unwrap();
            let mac = store::digest(store::add_device(&db, "Mac").unwrap());
            let phone = store::digest(store::add_device(&db, "Phone").unwrap());
            Self { db, mac, phone }
        }

        fn register(&mut self, reg: &Value) {
            let raw = reg.to_string();
            store::transact(
                &mut self.db,
                &self.phone,
                Request::Push(raw.as_bytes(), true),
            )
            .unwrap();
        }

        fn submit(&mut self, changes: &[Value]) {
            let raw = json!({"changes":changes}).to_string();
            store::transact(
                &mut self.db,
                &self.mac,
                Request::Changes(raw.as_bytes(), true),
            )
            .unwrap();
        }

        fn take(&mut self) -> Value {
            let job = next(&mut self.db).unwrap().unwrap();
            finish(&mut self.db, &job, Outcome::Sent).unwrap();
            serde_json::from_slice(&job.payload).unwrap()
        }

        fn empty(&self) {
            let count: i32 = self
                .db
                .query_row("SELECT count(*) FROM push_jobs", [], |r| r.get(0))
                .unwrap();
            assert_eq!(count, 0);
        }
    }

    #[test]
    fn private_alerts_require_opt_in_and_only_add_route_and_sound() {
        let mut s = Inbox::new();
        let old = put();
        s.submit(std::slice::from_ref(&old));
        let mut reg = registration();
        s.register(&reg);
        s.submit(&[old]); // Receipt replay does not notify.
        let own = json!({"changes":[put()]}).to_string();
        store::transact(&mut s.db, &s.phone, Request::Changes(own.as_bytes(), true)).unwrap();
        s.empty();
        let mut new = put();
        new["item"]["id"] = id().to_uppercase().into();
        new["item"]["url"] = "https://example.org/private".into();
        new["item"]["subtitle"] = "Hidden".into();
        new["item"]["progress"] = 100.into();
        s.submit(&[new.clone(), new.clone()]);
        s.register(&reg); // App returning to foreground must not drop the queue.
        let generic = |put: &Value| json!({"itemID":put["item"]["id"],"aps":{"alert":{"title":"Cheers","body":"You have a new notification."}}});
        assert_eq!(s.take(), generic(&new));
        s.submit(&[new]);
        s.empty();
        reg["settings"]["sound"] = "default".into();
        reg["settings"]["sourceSounds"] = json!({"CI":"Clink","Notes":"silent"});
        s.register(&reg);
        let mut notes = put();
        notes["item"]["source"] = "Notes".into();
        let mut other = put();
        other["item"]["source"] = "Backup".into();
        let ci = put();
        let mut clink = generic(&ci);
        let silent = generic(&notes);
        s.submit(&[ci, notes, other]);
        clink["aps"]["sound"] = "Clink.aiff".into();
        assert_eq!(s.take(), clink);
        assert_eq!(s.take(), silent);
        assert_eq!(s.take()["aps"]["sound"], "default");
    }

    #[test]
    fn full_previews_allow_only_display_text_and_fit_apns() {
        let mut s = Inbox::new();
        let mut reg = registration();
        reg["settings"]["privatePreview"] = false.into();
        reg["settings"]["sound"] = "Success".into();
        s.register(&reg);
        let mut alert = put();
        alert["item"]["subtitle"] = "Unit tests".into();
        alert["item"]["progress"] = 100.into();
        alert["item"]["url"] = "https://example.org/results".into();
        s.submit(std::slice::from_ref(&alert));
        assert_eq!(
            s.take(),
            json!({"itemID":alert["item"]["id"], "aps":{"alert":{
                "title":"Build status","subtitle":"CI · Mac · 100% · Unit tests","body":"Private 🥂"
            },"sound":"Success.aiff"}})
        );
        let mut plain = put();
        plain["item"]["source"] = "Mac".into();
        s.submit(&[plain]);
        assert_eq!(s.take()["aps"]["alert"]["subtitle"], "Mac");
        s.db.execute(
            "UPDATE devices SET name=? WHERE digest=?",
            params!["🥂".repeat(100), s.mac],
        )
        .unwrap();
        for (a, b) in [("🥂", "🐘"), ("\u{0001}", "\u{0002}")] {
            let mut huge = put();
            huge["item"]["progress"] = 100.into();
            for key in ["title", "source", "message"] {
                huge["item"][key] = a.repeat(1000).into();
            }
            huge["item"]["subtitle"] = b.repeat(1000).into();
            s.submit(&[huge]);
            let job = next(&mut s.db).unwrap().unwrap();
            assert!(job.payload.len() <= 4096);
            let value: Value = serde_json::from_slice(&job.payload).unwrap();
            assert!(
                value["aps"]["alert"]["body"]
                    .as_str()
                    .unwrap()
                    .ends_with('…')
            );
            finish(&mut s.db, &job, Outcome::Sent).unwrap();
        }
    }

    #[test]
    fn suppresses_read_deleted_replaced_stale_muted_and_progress_items() {
        let mut s = Inbox::new();
        let mut reg = registration();
        s.register(&reg);
        let item = put();
        let mut read = put();
        read["item"]["read"] = true.into();
        let mut stale = put();
        stale["item"]["date"] = 1.into();
        let mut progress = put();
        progress["item"]["progress"] = 45.into();
        progress["item"]["replacement"] = "job".into();
        let mut replaced = put();
        replaced["item"]["replacement"] = "job".into();
        let gone = put();
        s.submit(&[item.clone(), gone.clone(), read, stale, replaced, progress]);
        s.submit(&[
            json!({"opID":id(),"kind":"patch","id":item["item"]["id"],"read":true}),
            json!({"opID":id(),"kind":"patch","id":item["item"]["id"],"read":false}),
            json!({"opID":id(),"kind":"delete","id":gone["item"]["id"]}),
        ]);
        s.empty();
        let mut completed = put();
        completed["item"]["progress"] = 100.into();
        s.submit(&[completed]);
        s.take();
        reg["settings"]["mode"] = "attention".into();
        s.register(&reg);
        let mut important = put();
        important["item"]["attention"] = true.into();
        s.submit(&[put(), important]);
        s.take();
        s.empty();
        let mac: String =
            s.db.query_row("SELECT id FROM devices WHERE name='Mac'", [], |r| r.get(0))
                .unwrap();
        reg["settings"]["mutedDevices"] = json!([mac.to_uppercase()]);
        s.register(&reg);
        let mut important = put();
        important["item"]["attention"] = true.into();
        s.submit(&[important]);
        s.empty();
    }

    #[test]
    fn source_mutes_only_suppress_alerts_for_the_subscribing_phone() {
        let mut s = Inbox::new();
        let mut reg = registration();
        reg["settings"]["mode"] = "attention".into();
        reg["settings"]["sourceSounds"] = json!({"CI":"Clink"});
        reg["settings"]["mutedSources"] = json!(["CI"]);
        s.register(&reg);

        let mut alert = put();
        alert["item"]["attention"] = true.into();
        s.submit(&[alert]);
        s.empty();
        let snapshot = store::transact(&mut s.db, &s.phone, Request::Snapshot(None, false))
            .unwrap()
            .unwrap();
        assert_eq!(snapshot["items"][0]["source"], "CI");

        let mut other = put();
        other["item"]["attention"] = true.into();
        other["item"]["source"] = "ci".into();
        s.submit(std::slice::from_ref(&other));
        assert_eq!(s.take()["itemID"], other["item"]["id"]);

        let first = s.phone;
        s.phone = store::digest(store::add_device(&s.db, "Second phone").unwrap());
        let mut second = registration();
        second["deviceToken"] = "cd".repeat(32).into();
        s.register(&second);
        let mut alert = put();
        alert["item"]["attention"] = true.into();
        s.submit(&[alert]);
        second["settings"]["mutedSources"] = json!([]);
        s.register(&second); // Empty and absent are equivalent, preserving queued jobs.
        let job = next(&mut s.db).unwrap().unwrap();
        assert_eq!(job.token, "cd".repeat(32));
        finish(&mut s.db, &job, Outcome::Sent).unwrap();
        s.empty();

        second["settings"]["mode"] = "off".into();
        s.register(&second);
        s.phone = first;
        reg["settings"]["mutedSources"] = json!([]);
        s.register(&reg);
        let mut alert = put();
        alert["item"]["attention"] = true.into();
        s.submit(&[alert]);
        assert_eq!(s.take()["aps"]["sound"], "Clink.aiff");
    }

    #[test]
    fn changing_privacy_repairing_revoking_and_disabling_cancel_alerts() {
        let mut s = Inbox::new();
        let mut reg = registration();
        reg["settings"]["privatePreview"] = false.into();
        s.register(&reg);
        s.submit(&[put()]);
        let stale = next(&mut s.db).unwrap().unwrap();
        reg["settings"]["privatePreview"] = true.into();
        s.register(&reg);
        s.empty();
        s.submit(&[put()]);
        finish(&mut s.db, &stale, Outcome::InvalidToken).unwrap();
        s.take();
        s.submit(&[put()]);
        let old = s.phone;
        s.phone = store::digest(store::add_device(&s.db, "New phone").unwrap());
        s.register(&reg);
        s.empty();
        let mut off = reg.clone();
        off["settings"]["mode"] = "off".into();
        off.as_object_mut().unwrap().remove("deviceToken");
        store::transact(
            &mut s.db,
            &old,
            Request::Push(off.to_string().as_bytes(), true),
        )
        .unwrap();
        s.submit(&[put()]);
        s.take();
        s.submit(&[put()]);
        s.register(&off);
        s.empty();
        s.register(&reg);
        s.submit(&[put()]);
        s.db.execute("UPDATE devices SET digest=NULL WHERE digest=?", [s.phone])
            .unwrap();
        s.submit(&[put()]);
        s.empty();
        assert!(matches!(
            store::transact(
                &mut s.db,
                &s.phone,
                Request::Push(reg.to_string().as_bytes(), true)
            ),
            Err(Failure::Unauthorized)
        ));
    }

    #[test]
    fn registration_is_strict_and_unavailable_provider_fails_closed() {
        let mut s = Inbox::new();
        let reg = registration();
        s.register(&reg);
        let mut invalid = vec![];
        for (k, v) in [
            ("sound", json!("../bad")),
            ("sourceSounds", json!({"CI":"oops"})),
            ("mode", json!("always")),
            ("mutedDevices", json!(["bad"])),
            ("mutedSources", json!([1])),
            (
                "mutedSources",
                json!((0..257).map(|n| n.to_string()).collect::<Vec<_>>()),
            ),
            ("unknown", json!(0)),
        ] {
            let mut r = reg.clone();
            r["settings"][k] = v;
            invalid.push(r);
        }
        let mut missing = reg.clone();
        missing["settings"]
            .as_object_mut()
            .unwrap()
            .remove("privatePreview");
        invalid.push(missing);
        for token in [
            json!(null),
            json!("z".repeat(64)),
            json!("00"),
            json!("ab".repeat(257)),
            json!("AA".repeat(32)),
        ] {
            let mut r = reg.clone();
            r["deviceToken"] = token;
            invalid.push(r);
        }
        for bad in invalid {
            assert!(matches!(
                store::transact(
                    &mut s.db,
                    &s.phone,
                    Request::Push(bad.to_string().as_bytes(), true)
                ),
                Err(Failure::Invalid)
            ));
        }
        s.submit(&[put()]);
        s.take();
        s.submit(&[put()]);
        assert!(matches!(
            store::transact(
                &mut s.db,
                &s.phone,
                Request::Push(reg.to_string().as_bytes(), false)
            ),
            Err(Failure::PushUnavailable)
        ));
        s.submit(&[put()]);
        s.empty();
    }

    #[test]
    fn bounded_queue_lease_recovery_retry_and_invalid_token() {
        let mut s = Inbox::new();
        s.register(&registration());
        let changes: Vec<_> = (0..MAX_JOBS + 1).map(|_| put()).collect();
        for group in changes.chunks(100) {
            s.submit(group)
        }
        let count: usize =
            s.db.query_row("SELECT count(*) FROM push_jobs", [], |r| r.get(0))
                .unwrap();
        assert_eq!(count, MAX_JOBS);
        s.db.execute("UPDATE push_jobs SET expires=0", []).unwrap();
        assert!(next(&mut s.db).unwrap().is_none());
        s.empty();
        s.submit(&[put()]);
        for attempt in 1..=MAX_ATTEMPTS {
            let job = next(&mut s.db).unwrap().unwrap();
            assert_eq!(job.attempts, attempt);
            assert!(next(&mut s.db).unwrap().is_none());
            if attempt > 1 {
                finish(&mut s.db, &job, Outcome::Retry).unwrap();
            }
            assert!(next(&mut s.db).unwrap().is_none());
            s.db.execute("UPDATE push_jobs SET due=0", []).unwrap();
        }
        s.empty();
        s.submit(&[put(), put(), put()]);
        let first = next(&mut s.db).unwrap().unwrap();
        finish(&mut s.db, &first, Outcome::Drop).unwrap();
        let second = next(&mut s.db).unwrap().unwrap();
        finish(&mut s.db, &second, Outcome::InvalidToken).unwrap();
        s.submit(&[put()]);
        s.empty();
    }
}
