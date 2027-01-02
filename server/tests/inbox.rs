//! Black-box protocol checks against the real binary, with private temporary databases.
use rusqlite::Connection;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpStream,
    path::Path,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tempfile::TempDir;
use tokio_rustls::rustls::{
    self,
    pki_types::{CertificateDer, pem::PemObject},
};
use uuid::Uuid;

struct Service {
    dir: TempDir,
    process: Child,
    address: String,
    first: String,
    second: String,
    cert: Option<CertificateDer<'static>>,
}

impl Drop for Service {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

fn command(db: &Path) -> Command {
    let mut run = Command::new(env!("CARGO_BIN_EXE_cheers-server"));
    for key in [
        "CHEERS_APNS_KEY_FILE",
        "CHEERS_APNS_KEY_ID",
        "CHEERS_APNS_TEAM_ID",
    ] {
        run.env_remove(key);
    }
    run.arg("--db").arg(db);
    run
}

impl Service {
    fn start() -> Self {
        Self::start_with_tls(false)
    }

    fn start_with_tls(tls: bool) -> Self {
        let dir = tempfile::tempdir().unwrap();
        let db = dir.path().join("db");
        let add = |name: &str| {
            let result = command(&db).args(["add-device", name]).output().unwrap();
            assert!(result.status.success());
            String::from_utf8(result.stdout).unwrap().trim().to_owned()
        };
        let first = add("Mac");
        let second = add("Pi");
        let mut cli = command(&db);
        cli.args(["serve", "--port", "0"]);
        let cert = if tls {
            let cert = dir.path().join("test.crt");
            let key = dir.path().join("test.key");
            let result = Command::new("openssl")
                .args([
                    "req",
                    "-x509",
                    "-nodes",
                    "-newkey",
                    "rsa:2048",
                    "-days",
                    "1",
                    "-subj",
                    "/CN=localhost",
                    "-addext",
                    "subjectAltName=IP:127.0.0.1",
                    "-addext",
                    "basicConstraints=critical,CA:FALSE",
                    "-keyout",
                ])
                .arg(&key)
                .arg("-out")
                .arg(&cert)
                .output()
                .unwrap();
            assert!(
                result.status.success(),
                "{}",
                String::from_utf8_lossy(&result.stderr)
            );
            cli.arg("--cert").arg(&cert).arg("--key").arg(key);
            Some(CertificateDer::from_pem_file(cert).unwrap())
        } else {
            None
        };
        let mut process = cli.stdout(Stdio::piped()).spawn().unwrap();
        let mut url = String::new();
        BufReader::new(process.stdout.take().unwrap())
            .read_line(&mut url)
            .unwrap();
        let address = url
            .trim()
            .strip_prefix(if tls { "https://" } else { "http://" })
            .unwrap()
            .to_owned();
        Self {
            dir,
            cert,
            process,
            address,
            first,
            second,
        }
    }

    fn db(&self) -> Connection {
        Connection::open(self.dir.path().join("db")).unwrap()
    }

    fn qr(&self, name: &str) -> Value {
        let endpoint = format!("https://{}", self.address);
        let pair = command(&self.dir.path().join("db"))
            .args(["pair", name, "--qr", "--endpoint", &endpoint, "--cert"])
            .arg(self.dir.path().join("test.crt"))
            .output()
            .unwrap();
        assert!(
            pair.status.success(),
            "{}",
            String::from_utf8_lossy(&pair.stderr)
        );
        let data = read_qr(&pair.stdout);
        assert_eq!(data["endpoint"], endpoint);
        assert_eq!(
            data["pin"],
            format!("{:x}", Sha256::digest(self.cert.as_ref().unwrap()))
        );
        data
    }

    fn request(&self, path: &str, token: &str, body: Option<&str>, expected: u16) -> Value {
        let socket = TcpStream::connect(&self.address).unwrap();
        socket
            .set_read_timeout(Some(Duration::from_secs(5)))
            .unwrap();
        trait Stream: Read + Write {}
        impl<T: Read + Write> Stream for T {}
        let mut socket: Box<dyn Stream> = if let Some(cert) = &self.cert {
            let mut roots = rustls::RootCertStore::empty();
            roots.add(cert.clone()).unwrap();
            #[allow(deprecated)]
            let config = rustls::ClientConfig::builder_with_provider(
                rustls::crypto::ring::default_provider().into(),
            )
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_root_certificates(roots)
            .with_no_client_auth();
            let conn =
                rustls::ClientConnection::new(config.into(), "127.0.0.1".try_into().unwrap())
                    .unwrap();
            Box::new(rustls::StreamOwned::new(conn, socket))
        } else {
            Box::new(socket)
        };
        let verb = if body.is_some() { "POST" } else { "GET" };
        let auth = if token.is_empty() {
            String::new()
        } else {
            format!("Authorization: Bearer {token}\r\n")
        };
        let raw = body.unwrap_or("");
        write!(socket,"{verb} {path} HTTP/1.1\r\nHost: localhost\r\n{auth}Content-Length: {}\r\nConnection: close\r\n\r\n",raw.len()).unwrap();
        // Oversized requests are rejected based on the headers alone.
        if expected != 413 {
            socket.write_all(raw.as_bytes()).unwrap();
        }
        let mut buf = String::new();
        socket.read_to_string(&mut buf).unwrap();
        let (head, content) = buf.split_once("\r\n\r\n").unwrap();
        assert!(head.starts_with(&format!("HTTP/1.1 {expected} ")), "{head}");
        assert!(
            head.to_ascii_lowercase()
                .contains("cache-control: no-store")
        );
        if expected == 304 {
            assert!(content.is_empty());
            return Value::Null;
        }
        let result: Value = serde_json::from_str(content).unwrap();
        if expected >= 400 {
            assert!(result["error"].is_string());
        }
        result
    }
    fn submit(&self, token: &str, changes: &[Value], status: u16) {
        self.request(
            "/v1/changes",
            token,
            Some(&json!({"changes":changes}).to_string()),
            status,
        );
    }
    fn get(&self) -> Value {
        self.request("/v1/inbox", &self.second, None, 200)
    }
}

fn id() -> String {
    Uuid::new_v4().to_string()
}
fn put() -> Value {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_secs_f64();
    json!({"kind":"put","opID":id(),"item":{"id":id(),"source":"Build","title":"Testing","message":"Cheers 🥂","date":now,"attention":true,"read":false,"pinned":false}})
}
fn patch(row: &Value) -> Value {
    json!({"kind":"patch","opID":id(),"id":row["item"]["id"]})
}
fn delete(row: &Value) -> Value {
    json!({"kind":"delete","opID":id(),"id":row["item"]["id"]})
}

#[test]
fn existing_v1_receipt_is_an_exact_noop() {
    let s = Service::start();
    // Prior v1 digest includes sorted fields, fractional Unix seconds and UTF-8.
    let db = s.db();
    db.execute_batch(
        "INSERT INTO receipts SELECT '10000000-0000-4000-8000-000000000000',id,
        x'b3541c69043cbb642f16cf8fec4812604a3b76ddcc986c1201e06ec31d2e1d0d',
        '00000000-0000-4000-8000-000000000000' FROM devices WHERE name='Mac'",
    )
    .unwrap();
    let saved = s.get();
    let raw = r#"{"changes":[{"opID":"10000000-0000-4000-8000-000000000000","kind":"put","item":{"id":"00000000-0000-4000-8000-000000000000","title":"Testing","source":"Build","message":"Cheers 🥂","pinned":false,"date":1798301632.407592,"attention":false,"read":false}}]}"#;
    s.request("/v1/changes", &s.first, Some(raw), 200);
    s.request("/v1/changes", &s.second, Some(raw), 400);
    s.request(
        "/v1/changes",
        &s.first,
        Some(&raw.replace("Testing", "Changed")),
        400,
    );
    assert_eq!(s.get(), saved);
}

#[test]
fn device_admin_and_auth() {
    let s = Service::start();
    assert_eq!(s.request("/health", "", None, 200), json!({"ok":true}));
    s.request("/v1/inbox", "", None, 401);
    s.request("/v1/inbox", "invalid", None, 401);
    s.request("/nowhere", &s.first, None, 404);
    s.submit("wrong", &[put()], 401);
    let id = s.get()["device"]["id"].as_str().unwrap().to_string();
    let cli = || command(&s.dir.path().join("db"));
    let list = String::from_utf8(cli().arg("list-devices").output().unwrap().stdout).unwrap();
    assert!(list.contains(&id) && !list.contains(&s.second));
    assert!(cli().args(["revoke", &id]).status().unwrap().success());
    s.request("/v1/inbox", &s.second, None, 401);
    s.request("/v1/inbox", &s.first, None, 200);
    assert_eq!(
        cli()
            .args(["serve", "--host", "0.0.0.0"])
            .output()
            .unwrap()
            .status
            .code(),
        Some(2)
    );
}

#[test]
fn progress_saving_and_idempotency() {
    let s = Service::start();
    let task = || {
        let mut item = put();
        item["item"]["replacement"] = "job".into();
        item
    };
    let first = task();
    let mut update = patch(&first);
    update["read"] = true.into();
    update["pinned"] = true.into();
    s.submit(&s.first, std::slice::from_ref(&first), 200);
    s.submit(&s.second, &[update.clone(), task()], 200);
    let mut unpin = patch(&first);
    unpin["pinned"] = false.into();
    let last = task();
    s.submit(&s.first, &[unpin, task(), last.clone()], 200);
    let before = s.get();
    let rows = before["items"].as_array().unwrap();
    assert_eq!(rows.len(), 3);
    assert_eq!(rows[0]["id"], last["item"]["id"]);
    assert_eq!(rows[1]["deviceName"], "Pi");
    assert_eq!(rows[2]["deviceName"], "Mac");
    assert!(rows[2].get("replacement").is_none());
    assert_eq!(rows[2]["read"], true);
    assert_eq!(rows[2]["pinned"], false);
    s.submit(&s.second, &[update], 200);
    let path = format!(
        "/v1/inbox?revision={}",
        before["revision"].as_str().unwrap()
    );
    s.request(&path, &s.first, None, 304);
    s.submit(&s.second, &[delete(&last)], 200);
    s.submit(&s.first, std::slice::from_ref(&last), 200);
    assert_eq!(s.get()["items"].as_array().unwrap().len(), 2);
    let mut duplicate = last;
    duplicate["opID"] = id().into();
    s.submit(&s.first, &[duplicate], 400);
}

#[test]
fn stale_bulk_clear_keeps_concurrent_saves() {
    let s = Service::start();
    let first = put();
    let second = put();
    s.submit(&s.first, &[first.clone(), second.clone()], 200);
    let mut pin = patch(&first);
    pin["pinned"] = true.into();
    s.submit(&s.second, &[pin], 200);
    let clear = |r: &Value| {
        let mut d = delete(r);
        d["ifUnsaved"] = true.into();
        d
    };
    s.submit(&s.first, &[clear(&first), clear(&second)], 200);
    let current = s.get();
    assert_eq!(current["items"].as_array().unwrap().len(), 1);
    assert_eq!(current["items"][0]["id"], first["item"]["id"]);
    s.submit(&s.first, &[delete(&first)], 200);
    assert_eq!(s.get()["items"], json!([]));
}

#[test]
fn optional_web_link_round_trips_separately_from_text() {
    let s = Service::start();
    let mut linked = put();
    linked["item"]["url"] = "https://example.org:1234/report?q=hi%20there#build".into();
    s.submit(&s.first, std::slice::from_ref(&linked), 200);
    s.submit(&s.first, std::slice::from_ref(&linked), 200);
    let mut read = patch(&linked);
    read["read"] = true.into();
    s.submit(&s.second, &[read], 200);
    let current = s.get();
    assert_eq!(current["items"].as_array().unwrap().len(), 1);
    assert_eq!(current["items"][0]["url"], linked["item"]["url"]);
    assert_eq!(current["items"][0]["message"], linked["item"]["message"]);
}

#[test]
fn rejects_unshareable_fields_and_rolls_back_batch() {
    let s = Service::start();
    let good = put();
    for (key, value) in [
        ("onClick", json!(["/bin/sh"])),
        ("url", json!("file:///")),
        ("url", json!("javascript:alert(1)")),
        ("url", json!("https:///missing-host")),
        ("url", json!("https://user:pw@example.org")),
        ("url", json!("https://example.org/a b")),
        ("url", json!("https://example.org/a\nb")),
        ("url", json!("https://example.org\\foo")),
        (
            "url",
            json!(format!("https://example.org/{}", "a".repeat(2048))),
        ),
        ("url", Value::Null),
        ("reveal", json!("~/")),
        ("deviceID", json!(id())),
        ("preview", json!("a")),
        ("progress", json!(-1)),
        ("progress", json!(101)),
        ("progress", json!(1.2)),
        ("progress", json!(true)),
        ("id", json!("bad")),
        ("read", json!("false")),
        ("date", json!(-1)),
        ("date", json!(253402300800_u64)),
        ("thread", Value::Null),
        ("message", json!("x".repeat(65536))),
    ] {
        let mut bad = put();
        bad["item"][key] = value;
        s.submit(&s.first, &[good.clone(), bad], 400);
    }
    let mut unknown = patch(&good);
    unknown["title"] = "updated".into();
    for bad in [
        Value::Null,
        json!({}),
        patch(&good),
        unknown,
        json!({"kind":"other","opID":id()}),
    ] {
        s.submit(&s.first, &[good.clone(), bad], 400);
    }
    for raw in ["null", "{", "[[]]"] {
        s.request("/v1/changes", &s.first, Some(raw), 400);
    }
    s.request(
        "/v1/changes",
        &s.first,
        Some(&"x".repeat(2 * 1024 * 1024 + 1)),
        413,
    );
    s.submit(&s.first, &[], 400);
    s.submit(&s.first, &vec![good; 101], 400);
    assert_eq!(s.get()["items"], json!([]));
}

#[test]
fn retention_and_conditional_expiry() {
    let s = Service::start();
    let mut saved = put();
    saved["item"]["pinned"] = true.into();
    saved["item"]["date"] = 1.into();
    s.submit(&s.first, &[saved], 200);
    for _ in 0..20 {
        s.submit(&s.first, &(0..100).map(|_| put()).collect::<Vec<_>>(), 200);
    }
    s.submit(&s.first, &[put()], 200);
    let before = s.get();
    assert_eq!(before["items"].as_array().unwrap().len(), 2001);
    s.db().execute("UPDATE inbox SET created=0", []).unwrap();
    let path = format!(
        "/v1/inbox?revision={}",
        before["revision"].as_str().unwrap()
    );
    let current = s.request(&path, &s.first, None, 200);
    assert_eq!(current["items"].as_array().unwrap().len(), 1);
    assert_eq!(current["items"][0]["pinned"], true);
    assert_ne!(current["revision"], before["revision"]);
}

#[test]
fn concurrent_batches() {
    let s = Service::start();
    let first = put();
    s.submit(&s.first, std::slice::from_ref(&first), 200);
    thread::scope(|scope| {
        for _ in 0..8 {
            scope.spawn(|| {
                for _ in 0..4 {
                    s.submit(&s.first, &[first.clone(), put()], 200)
                }
            });
        }
        scope.spawn(|| {
            let mut update = patch(&first);
            update["read"] = true.into();
            s.submit(&s.first, &[update], 200);
        });
        scope.spawn(|| {
            let mut update = patch(&first);
            update["pinned"] = true.into();
            s.submit(&s.second, &[update], 200);
        });
    });
    let result = s.get();
    let rows = result["items"].as_array().unwrap();
    assert_eq!(rows.len(), 33);
    let first = rows.last().unwrap();
    assert_eq!(first["read"], true);
    assert_eq!(first["pinned"], true);
}

#[test]
fn qr_code_exchanges_once_and_never_authenticates_inbox_requests() {
    let s = Service::start_with_tls(true);
    let data = s.qr("Phone");
    let invite = data["invite"].as_str().unwrap();
    let db = s.db();
    let ttl: i64 = db
        .query_row(
            "SELECT expires-unixepoch() FROM invites WHERE digest=?",
            [Sha256::digest(invite).as_slice()],
            |r| r.get(0),
        )
        .unwrap();
    assert!((1..=300).contains(&ttl));
    s.request("/v1/inbox", invite, None, 401);
    s.submit(invite, &[put()], 401);
    s.request("/v1/pair", &s.first, Some(""), 401);
    s.request("/v1/pair", invite, Some("{}"), 400);
    s.request("/v1/pair", invite, None, 404);
    // A failed device insert must leave the same code usable for a retry.
    db.execute_batch(
        "CREATE TRIGGER fail_insert BEFORE INSERT ON devices
         BEGIN SELECT RAISE(ABORT, 'test failure'); END;",
    )
    .unwrap();
    s.request("/v1/pair", invite, Some(""), 503);
    db.execute_batch("DROP TRIGGER fail_insert").unwrap();
    let reply = s.request("/v1/pair", invite, Some(""), 200);
    let token = reply["token"].as_str().unwrap();
    assert_ne!(token, invite);
    s.request("/v1/pair", invite, Some(""), 401);
    s.request("/v1/pair", token, Some(""), 401);
    s.request("/v1/inbox", invite, None, 401);
    let snapshot = s.request("/v1/inbox", token, None, 200);
    assert_eq!(snapshot["device"]["name"], "Phone");
    let count: i64 = db
        .query_row("SELECT count(*) FROM devices", [], |r| r.get(0))
        .unwrap();
    assert_eq!(count, 3);
}

#[test]
fn expired_invite_never_adds_a_device_and_is_cleaned_up() {
    let s = Service::start_with_tls(true);
    let data = s.qr("Expired");
    let db = s.db();
    db.execute("UPDATE invites SET expires=unixepoch()", [])
        .unwrap();
    s.request("/v1/pair", data["invite"].as_str().unwrap(), Some(""), 401);
    s.qr("Replacement");
    let invites: i64 = db
        .query_row("SELECT count(*) FROM invites", [], |r| r.get(0))
        .unwrap();
    let devices: i64 = db
        .query_row("SELECT count(*) FROM devices", [], |r| r.get(0))
        .unwrap();
    assert_eq!((invites, devices), (1, 2));
}

#[test]
fn tls_pairing_uses_leaf_fingerprint_and_revocable_auth() {
    let s = Service::start_with_tls(true);
    let endpoint = format!("https://{}", s.address);
    let cli = || command(&s.dir.path().join("db"));
    let pair = cli()
        .args(["pair", "Phone", "--endpoint", &endpoint, "--cert"])
        .arg(s.dir.path().join("test.crt"))
        .output()
        .unwrap();
    assert!(pair.status.success());
    let credentials: Value = serde_json::from_slice(&pair.stdout).unwrap();
    assert_eq!(credentials["endpoint"], endpoint);
    assert_eq!(
        credentials["pin"],
        format!("{:x}", Sha256::digest(s.cert.as_ref().unwrap()))
    );
    let token = credentials["token"].as_str().unwrap();
    let snapshot = s.request("/v1/inbox", token, None, 200);
    assert_eq!(snapshot["device"]["name"], "Phone");
    let uid = snapshot["device"]["id"].as_str().unwrap();
    assert!(cli().args(["revoke", uid]).status().unwrap().success());
    s.request("/v1/inbox", token, None, 401);
    s.request("/v1/inbox", &s.second, None, 200);
}

// Rasterize the actual terminal output at 4 pixels per module. An independent
// decoder checks that the two half-block rows survive the CLI round trip.
fn read_qr(bytes: &[u8]) -> Value {
    let mut pixels = Vec::new();
    let mut width = 0;
    for line in std::str::from_utf8(bytes).unwrap().lines() {
        let row = line
            .strip_prefix("\x1b[0;30;107m")
            .unwrap()
            .strip_suffix("\x1b[0m")
            .unwrap();
        assert!(row.starts_with("    ") && row.ends_with("    "));
        for half in ['▀', '▄'] {
            let mut scanline = Vec::new();
            for cell in row.chars() {
                assert!(matches!(cell, ' ' | '▀' | '▄' | '█'));
                let black = cell == '█' || cell == half;
                scanline.extend_from_slice(&[if black { 0 } else { 255 }; 4]);
            }
            width = scanline.len();
            pixels.extend(scanline.repeat(4));
        }
    }
    assert!((1..=80 * 4).contains(&width));
    let mut decoder = quircs::Quirc::default();
    let mut codes = decoder.identify(width, pixels.len() / width, &pixels);
    let code = codes.next().unwrap().unwrap().decode().unwrap();
    assert!(codes.next().is_none());
    let config: Value = serde_json::from_slice(&code.payload).unwrap();
    assert_eq!(config.as_object().unwrap().len(), 3);
    assert!(config.get("token").is_none());
    assert_eq!(config["invite"].as_str().unwrap().len(), 43);
    config
}

#[test]
fn qr_pairing_requires_https_and_supports_system_trust() {
    let dir = tempfile::tempdir().unwrap();
    let pair = |endpoint: &str| {
        command(&dir.path().join("db"))
            .args(["pair", "Phone", "--qr", "--endpoint", endpoint])
            .output()
            .unwrap()
    };
    let invalid = pair("http://example.org");
    assert!(!invalid.status.success());
    assert!(invalid.stdout.is_empty());
    let valid = pair("https://example.org");
    assert!(valid.status.success());
    let config = read_qr(&valid.stdout);
    assert_eq!(config["pin"], "");
    assert_eq!(config["endpoint"], "https://example.org");
}

#[test]
fn paired_device_can_create_single_use_invite_for_new_device() {
    let s = Service::start_with_tls(true);
    let body = json!({"name": "Z Fold 8"}).to_string();
    s.request("/v1/invites", "", Some(&body), 401);
    s.request("/v1/invites", "wrong", Some(&body), 401);
    s.request("/v1/invites", &s.first, None, 404);
    for bad in [
        "{}".to_string(),
        json!({"name": ""}).to_string(),
        json!({"name": "   "}).to_string(),
        json!({"name": "x".repeat(101)}).to_string(),
        json!({"name": "bad\nname"}).to_string(),
        json!({"name": "ok", "extra": true}).to_string(),
    ] {
        s.request("/v1/invites", &s.first, Some(&bad), 400);
    }

    let created = s.request("/v1/invites", &s.first, Some(&body), 200);
    let invite = created["invite"].as_str().unwrap();
    assert_eq!(invite.len(), 43);
    assert!(created["expires"].as_i64().unwrap() > 0);
    // Invites cannot read the inbox directly.
    s.request("/v1/inbox", invite, None, 401);

    let paired = s.request("/v1/pair", invite, Some(""), 200);
    let device_token = paired["token"].as_str().unwrap();
    assert_ne!(device_token, invite);
    // Single-use: second redemption must fail.
    s.request("/v1/pair", invite, Some(""), 401);

    let snapshot = s.request("/v1/inbox", device_token, None, 200);
    assert_eq!(snapshot["device"]["name"], "Z Fold 8");
    let first_snapshot = s.request("/v1/inbox", &s.first, None, 200);
    assert_ne!(snapshot["device"]["id"], first_snapshot["device"]["id"]);
}

#[test]
fn push_registration_is_authenticated_and_optional() {
    let s = Service::start_with_tls(true);
    let mut registration = json!({
        "settings":{"mode":"off","sound":"silent","privatePreview":true,
                    "sourceSounds":{},"mutedDevices":[]}
    });
    let raw = registration.to_string();
    s.request("/v1/push", "", Some(&raw), 401);
    s.request("/v1/push", "wrong", Some(&raw), 401);
    s.request("/v1/push", &s.first, None, 404);
    s.request("/v1/push", &s.first, Some("{}"), 400);
    s.request("/v1/push", &s.first, Some(&"x".repeat(128 * 1024 + 1)), 413);
    assert_eq!(
        s.request("/v1/push", &s.first, Some(&raw), 200),
        json!({"ok":true})
    );
    registration["settings"]["mode"] = "all".into();
    registration["deviceToken"] = "ab".repeat(32).into();
    // A full list of 128-byte source names can appear in both settings.
    for i in 0..256 {
        let name = format!("{i:0128}");
        registration["settings"]["sourceSounds"][&name] = "Clink".into();
    }
    registration["settings"]["mutedSources"] =
        json!((0..256).map(|i| format!("{i:0128}")).collect::<Vec<_>>());
    // No provider credentials were configured on this server.
    s.request("/v1/push", &s.first, Some(&registration.to_string()), 503);
    s.submit(&s.first, &[put()], 200);
    assert_eq!(s.get()["items"].as_array().unwrap().len(), 1);
}

#[test]
fn questions_are_private_first_wins_and_compatible() {
    let s = Service::start();
    let ask = |token: &str, body: Value, code| {
        s.request("/v1/questions", token, Some(&body.to_string()), code)
    };
    let mut prompt = json!({"kind":"ask","message":"Run tests?","choices":["Yes","No"],"timeout":60,"source":"Agent"});
    ask("", prompt.clone(), 401);
    for choices in [
        json!(["Yes", "Yes"]),
        json!([""]),
        json!(["bad\nchoice"]),
        json!(["x".repeat(81)]),
    ] {
        let mut bad = prompt.clone();
        bad["choices"] = choices;
        ask(&s.first, bad, 400);
    }
    let id = ask(&s.first, prompt.clone(), 200)["id"].clone();
    let snapshot = || s.request("/v1/inbox?questions=1", &s.second, None, 200);
    let legacy = s.get();
    assert!(legacy["items"][0].get("question").is_none());
    let initial = snapshot();
    assert_ne!(legacy["revision"], initial["revision"]);
    assert_eq!(
        initial["items"][0]["question"]["choices"],
        prompt["choices"]
    );
    s.submit(
        &s.second,
        &[json!({"kind":"patch","opID":Uuid::new_v4().to_string(),"id":id,"read":true})],
        200,
    );
    let status = json!({"kind":"status","id":id});
    assert_eq!(ask(&s.first, status.clone(), 200)["state"], "pending");
    ask(&s.second, status.clone(), 401);
    ask(&s.second, json!({"kind":"cancel","id":id}), 401);
    ask(
        &s.second,
        json!({"kind":"reply","id":id,"answer":"Maybe"}),
        400,
    );
    let reply = |answer: &str| {
        ask(
            &s.second,
            json!({"kind":"reply","id":id,"answer":answer}),
            200,
        )
    };
    let (a, b) = thread::scope(|scope| {
        let first = scope.spawn(|| reply("Yes"));
        let second = scope.spawn(|| reply("No"));
        (first.join().unwrap(), second.join().unwrap())
    });
    assert_ne!(a["accepted"] == true, b["accepted"] == true);
    assert!(a.get("answer").is_none() && b.get("answer").is_none());
    assert_eq!(
        ask(&s.first, status, 200)["answer"],
        if a["accepted"] == true { "Yes" } else { "No" }
    );
    assert_eq!(snapshot()["items"][0]["question"]["answered"], true);
    assert_ne!(
        ask(&s.first, json!({"kind":"cancel","id":id}), 200)["accepted"],
        true
    );
    prompt["choices"] = json!([]);
    let text = ask(&s.first, prompt, 200)["id"].clone();
    for bad in ["   ", "x\ny", &"x".repeat(4097)] {
        ask(
            &s.second,
            json!({"kind":"reply","id":text,"answer":bad}),
            400,
        );
    }
    ask(
        &s.second,
        json!({"kind":"reply","id":text,"answer":"秘密 branch"}),
        200,
    );
    assert!(!snapshot().to_string().contains("秘密"));
    assert!(!s.get().to_string().contains("秘密"));
    assert_eq!(
        ask(&s.first, json!({"kind":"status","id":text}), 200)["answer"],
        "秘密 branch"
    );
}

#[test]
fn cancelled_expired_and_deleted_questions_reject_late_replies() {
    let s = Service::start();
    let command = |body: Value| s.request("/v1/questions", &s.first, Some(&body.to_string()), 200);
    for state in ["cancelled", "expired", "removed"] {
        let id = command(
            json!({"kind":"ask","message":"Name?","choices":[],"timeout":1,"source":"Bot"}),
        )["id"]
            .clone();
        match state {
            "cancelled" => assert_eq!(command(json!({"kind":"cancel","id":id}))["accepted"], true),
            "expired" => {
                s.db()
                    .execute("UPDATE questions SET expires=0", [])
                    .unwrap();
            }
            _ => s.submit(
                &s.first,
                &[json!({"kind":"delete","opID":Uuid::new_v4().to_string(),"id":id})],
                200,
            ),
        }
        let late = command(json!({"kind":"reply","id":id,"answer":"late"}));
        assert_eq!(late["state"], state);
        assert_ne!(late["accepted"], true);
        assert_eq!(command(json!({"kind":"status","id":id}))["state"], state);
    }
}
