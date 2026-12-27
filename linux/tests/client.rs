//! Drive release-equivalent CLI commands against disposable server instances.
use serde_json::{Value, from_str};
use std::{
    fs,
    io::{BufRead, BufReader, Write},
    os::unix::fs::PermissionsExt,
    path::Path,
    process::{Child, Command, Stdio},
    sync::Once,
};
use tempfile::TempDir;

const CLIENT: &str = env!("CARGO_BIN_EXE_cheers");

fn server() -> Command {
    let path = Path::new(CLIENT).with_file_name("cheers-server");
    // cargo test --workspace builds both binaries. Support a clean
    // cargo test -p cheers-linux as well.
    static BUILD: Once = Once::new();
    BUILD.call_once(|| {
        if !path.exists() {
            let mut cmd = Command::new(env!("CARGO"));
            cmd.args(["build", "-p", "cheers-server"]);
            if !cfg!(debug_assertions) {
                cmd.arg("--release");
            }
            assert!(cmd.status().unwrap().success());
        }
    });
    Command::new(path)
}

struct Lab {
    root: TempDir,
    child: Child,
    endpoint: String,
}

impl Drop for Lab {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Lab {
    fn new(tls: bool) -> Self {
        let root = tempfile::tempdir().unwrap();
        let mut cmd = server();
        cmd.current_dir(root.path()).args(["serve", "--port", "0"]);
        if tls {
            let key = Command::new("openssl")
                .current_dir(root.path())
                .args([
                    "req",
                    "-x509",
                    "-nodes",
                    "-newkey",
                    "rsa:2048",
                    "-days",
                    "1",
                    "-keyout",
                    "key",
                    "-out",
                    "cert",
                    "-subj",
                    "/CN=localhost",
                ])
                .stderr(Stdio::null())
                .status()
                .unwrap();
            assert!(key.success());
            cmd.args(["--cert", "cert", "--key", "key"]);
        }
        let mut child = cmd.stdout(Stdio::piped()).spawn().unwrap();
        let mut endpoint = String::new();
        BufReader::new(child.stdout.take().unwrap())
            .read_line(&mut endpoint)
            .unwrap();
        assert!(endpoint.starts_with("http"));
        Self {
            root,
            child,
            endpoint: endpoint.trim().into(),
        }
    }

    fn admin(&self, args: &[&str]) -> String {
        let output = server()
            .current_dir(self.root.path())
            .args(args)
            .output()
            .unwrap();
        assert!(
            output.status.success(),
            "{}",
            String::from_utf8_lossy(&output.stderr)
        );
        String::from_utf8(output.stdout).unwrap().trim().to_owned()
    }

    fn call(&self, who: &str, args: &[&str], input: &str, offline: bool, ok: bool) -> String {
        let mut child = Command::new(CLIENT)
            .args(args)
            .env("CHEERS_DATA_DIR", self.root.path().join(who))
            .env("XDG_CACHE_HOME", self.root.path().join("cache"))
            .env("CHEERS_OFFLINE", if offline { "1" } else { "0" })
            .env("PATH", self.root.path())
            .env("BANNER_LOG", self.root.path().join("banners"))
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        child
            .stdin
            .take()
            .unwrap()
            .write_all(input.as_bytes())
            .unwrap();
        let out = child.wait_with_output().unwrap();
        let error = String::from_utf8(out.stderr).unwrap();
        let output = String::from_utf8(out.stdout).unwrap();
        assert_eq!(out.status.success(), ok, "{args:?}: {error}");
        if !input.is_empty() {
            assert!(!error.contains(input) && !output.contains(input));
        }
        if ok { output } else { error }
    }

    fn banner_prefix(&self) -> String {
        let icon = self.root.path().join("cache/cheers/cue-v1.png");
        assert_eq!(fs::read(&icon).unwrap(), include_bytes!("../cue.png"));
        format!("-a Cheers -i {} --", icon.display())
    }

    fn run(&self, who: &str, args: &[&str]) -> String {
        self.call(who, args, "", false, true)
    }

    fn rows(&self, who: &str, flags: &[&str]) -> Vec<Value> {
        from_str(&self.run(who, &[&["history", "--json"], flags].concat())).unwrap()
    }

    fn pair(&self, who: &str) -> String {
        let token = self.admin(&["add-device", who]);
        self.call(
            who,
            &["cloud", "connect", &self.endpoint],
            &token,
            false,
            true,
        );
        token
    }
}

#[test]
fn queue_and_ownership() {
    let lab = Lab::new(false);
    lab.run("a", &["--inbox-only", "private"]);
    lab.pair("a");
    lab.pair("b");
    lab.run("a", &["send", "--inbox-only", "--local-only", "local"]);
    lab.call(
        "a",
        &[
            "send",
            "--inbox-only",
            "--attention",
            "--source",
            "CI",
            "--thread",
            "payments",
            "--progress",
            "37",
            "--id",
            "job",
            "building",
        ],
        "",
        true,
        true,
    );
    assert!(lab.rows("b", &[]).is_empty());
    assert!(lab.run("a", &["cloud", "status"]).contains("1 pending"));
    lab.call("a", &["cloud", "disconnect"], "", false, false);
    lab.run("a", &["cloud", "sync"]);
    let rows = lab.rows("b", &["--attention"]);
    assert_eq!(rows.len(), 1);
    let row = &rows[0];
    assert_eq!(row["deviceName"], "a");
    assert_eq!(row["progress"], 37);
    assert_eq!(row["thread"], "payments");
    let id = row["id"].as_str().unwrap();
    lab.run("b", &["read", id]);
    assert!(lab.rows("a", &["--attention"]).is_empty());
    lab.run("a", &["read", id, "--unread"]);
    assert_eq!(lab.rows("b", &["--attention"]).len(), 1);
    lab.run("b", &["save", id]);
    lab.run(
        "a",
        &["--inbox-only", "--source", "CI", "--id", "job", "success"],
    );
    lab.run(
        "b",
        &["--inbox-only", "--source", "CI", "--id", "job", "other"],
    );
    assert_eq!(lab.rows("a", &["--device", "a"]).len(), 2);
    assert_eq!(lab.rows("b", &[]).len(), 3);
    lab.run("b", &["clear", "--all"]);
    assert_eq!(lab.rows("a", &[]).len(), 3);
    lab.run("a", &["clear", id]);
    assert!(lab.rows("b", &[]).is_empty());
    let local = lab.rows("a", &[]);
    assert_eq!(local.len(), 2);
    assert_eq!(local[0]["message"], "local");
    assert_eq!(local[1]["message"], "private");
}

#[test]
fn web_link_travels_separately_from_the_message() {
    let lab = Lab::new(false);
    lab.pair("Omarchy");
    lab.pair("phone");
    let url = "https://example.org/builds/123?step=test&file=a%20b#L12";
    lab.call(
        "Omarchy",
        &[
            "send",
            "--inbox-only",
            "--link",
            url,
            "--id",
            "run",
            "Ready",
        ],
        "",
        true,
        true,
    );
    assert!(lab.rows("phone", &[]).is_empty());
    lab.run("Omarchy", &["cloud", "sync"]);
    let rows = lab.rows("phone", &[]);
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["message"], "Ready");
    assert_eq!(rows[0]["url"], url);
    assert!(lab.run("phone", &["history"]).contains(url));
    lab.run("phone", &["read", rows[0]["id"].as_str().unwrap()]);
    assert_eq!(lab.rows("Omarchy", &[])[0]["url"], url);
    lab.run("Omarchy", &["--inbox-only", "--id", "run", "Finished"]);
    let rows = lab.rows("phone", &[]);
    assert_eq!(rows.len(), 1);
    assert!(rows[0].get("url").is_none());
}

#[test]
fn trailing_link_moves_out_of_shared_text_only() {
    let lab = Lab::new(false);
    let notifier = lab.root.path().join("notify-send");
    fs::write(&notifier, "#!/bin/sh\necho \"$*\" >> \"$BANNER_LOG\"\n").unwrap();
    fs::set_permissions(notifier, fs::Permissions::from_mode(0o700)).unwrap();
    let url = "http://192.0.2.1:8123/?view=review";
    let text = format!("Success\nPlease review.\r\n\r\n  {url}  \r\n");
    lab.pair("Omarchy");
    lab.pair("phone");
    lab.run("Omarchy", &["send", &text]);
    assert_eq!(
        fs::read_to_string(lab.root.path().join("banners")).unwrap(),
        format!("{} Cheers {text}\n", lab.banner_prefix())
    );
    let rows = lab.rows("phone", &[]);
    assert_eq!(rows[0]["message"], "Success\nPlease review.");
    assert_eq!(rows[0]["url"], url);
    lab.run("Omarchy", &["--local-only", "--inbox-only", &text]);
    let local = lab.rows("Omarchy", &[]);
    assert!(local[0].get("url").is_none());
    assert_eq!(local[0]["message"], text);
    lab.run(
        "Omarchy",
        &["--inbox-only", "--link", "https://example.org", &text],
    );
    let explicit = lab.rows("phone", &[]);
    assert_eq!(explicit[0]["message"], text);
    assert_eq!(explicit[0]["url"], "https://example.org");
    for plain in [
        url,
        " \nhttps://example.org",
        "See https://example.org",
        "Ready\nhttps://example.org for details",
        "Ready\nfile:///tmp/output",
    ] {
        lab.run("Omarchy", &["--inbox-only", plain]);
        let rows = lab.rows("phone", &[]);
        assert_eq!(rows[0]["message"], plain);
        assert!(rows[0].get("url").is_none());
    }
}

#[test]
fn invalid_web_links_never_reach_the_inbox_or_banner() {
    let lab = Lab::new(false);
    let notifier = lab.root.path().join("notify-send");
    fs::write(&notifier, "#!/bin/sh\necho \"$*\" >> \"$BANNER_LOG\"\n").unwrap();
    fs::set_permissions(notifier, fs::Permissions::from_mode(0o700)).unwrap();
    for url in [
        "file:///etc/passwd",
        "javascript:alert(1)",
        "cheers://open",
        "https:///example.org",
        "https://",
        "https://user:password@example.org",
        "https://@example.org",
        "https://example.org:99999",
        "https://example.org/a b",
        "https://exam\nple.org",
        "https://example.org\\test",
        &format!("https://example.org/{}", "a".repeat(2029)),
    ] {
        let error = lab.call("a", &["-o", url, "blocked"], "", false, false);
        assert!(error.contains("--link"), "{error}");
        assert!(!error.contains("password"));
    }
    lab.call(
        "a",
        &["--open", "https://example.org", "--no-history", "blocked"],
        "",
        false,
        false,
    );
    assert!(!lab.root.path().join("banners").exists());
    assert!(lab.rows("a", &[]).is_empty());
    let url = "http://[::1]:8080/@agent";
    lab.run("a", &["--open", url, "URL attached"]);
    assert_eq!(lab.rows("a", &[])[0]["url"], url);
    assert_eq!(
        fs::read_to_string(lab.root.path().join("banners")).unwrap(),
        format!("{} Cheers URL attached\n", lab.banner_prefix())
    );
}

#[test]
fn repair_and_stale_clear() {
    let lab = Lab::new(false);
    let token = lab.pair("a");
    lab.pair("b");
    lab.run("a", &["--inbox-only", "save me"]);
    let rows = lab.rows("b", &[]);
    let id = rows[0]["id"].as_str().unwrap();
    lab.run("b", &["save", id]);
    lab.call("a", &["clear", "--all"], "", true, true);
    assert_eq!(
        lab.call("a", &["history", "--json"], "", true, true).trim(),
        "[]"
    );
    assert_eq!(lab.rows("a", &["--saved"]).len(), 1);
    lab.run("a", &["cloud", "disconnect"]);
    assert!(lab.rows("a", &[])[0].get("deviceID").is_none());
    lab.run("a", &["read", id]);
    lab.call(
        "a",
        &["cloud", "connect", &lab.endpoint],
        &token,
        false,
        true,
    );
    assert_eq!(lab.rows("a", &[])[0]["read"], false);
    lab.run("a", &["cloud", "disconnect"]);
    lab.pair("a");
    assert_eq!(lab.rows("a", &[])[0]["deviceID"], rows[0]["deviceID"]);
    lab.run("b", &["read", id]);
    assert_eq!(lab.rows("a", &[])[0]["read"], true);
    lab.run("a", &["cloud", "disconnect"]);
    assert!(lab.rows("a", &[])[0].get("deviceID").is_none());
}

#[test]
fn incoming_items_are_silent_and_no_history_is_private() {
    let lab = Lab::new(false);
    let notifier = lab.root.path().join("notify-send");
    fs::write(&notifier, "#!/bin/sh\necho \"$*\" >> \"$BANNER_LOG\"\n").unwrap();
    fs::set_permissions(notifier, fs::Permissions::from_mode(0o700)).unwrap();
    lab.pair("a");
    lab.pair("b");
    lab.run("a", &["--no-history", "private banner"]);
    lab.run("a", &["--inbox-only", "silent"]);
    lab.run("a", &["send", "-t", "Local", "visible"]);
    let rows = lab.rows("b", &[]);
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[1]["message"], "silent");
    lab.run("b", &["cloud", "sync"]);
    assert_eq!(
        fs::read_to_string(lab.root.path().join("banners")).unwrap(),
        format!(
            "{0} Cheers private banner\n{0} Local visible\n",
            lab.banner_prefix()
        )
    );
}

#[test]
fn failed_auth_preserves_queue_and_rejects_invalid_flags() {
    let lab = Lab::new(false);
    lab.pair("a");
    let devices = lab.admin(&["list-devices"]);
    lab.admin(&["revoke", devices.split_whitespace().next().unwrap()]);
    lab.run("a", &["--inbox-only", "queued"]);
    assert!(lab.run("a", &["cloud", "status"]).contains("1 pending"));
    assert!(
        lab.call("a", &["cloud", "sync"], "", false, false)
            .contains("401")
    );
    assert_eq!(lab.rows("a", &[])[0]["message"], "queued");
    lab.run("a", &["cloud", "disconnect", "--force"]);
    lab.call("a", &["clear"], "", false, false);
    lab.call(
        "a",
        &["--no-history", "--inbox-only", "bad"],
        "",
        false,
        false,
    );
    lab.call(
        "a",
        &["--inbox-only", "--progress", "101", "bad"],
        "",
        false,
        false,
    );
    lab.call(
        "a",
        &["cloud", "connect", "http://192.0.2.1"],
        "test",
        false,
        false,
    );
}

#[test]
fn tls_pinning_and_private_storage() {
    let lab = Lab::new(true);
    let pairing = lab.admin(&["pair", "a", "--endpoint", &lab.endpoint, "--cert", "cert"]);
    let mut bad: Value = from_str(&pairing).unwrap();
    bad["pin"] = "f".repeat(64).into();
    let error = lab.call("a", &["cloud", "connect"], &bad.to_string(), false, false);
    assert!(error.contains("fingerprint mismatch"), "{error}");
    lab.call("a", &["cloud", "connect"], &pairing, false, true);
    let meta = fs::metadata(lab.root.path().join("a/linux.sqlite3")).unwrap();
    assert_eq!(meta.permissions().mode() & 0o777, 0o600);
    lab.run("a", &["cloud", "sync"]);
}

#[test]
fn existing_profile_keeps_credentials_and_unacknowledged_operations() {
    let lab = Lab::new(false);
    // A profile created before this client was installed, left with a pending
    // edit whose acknowledgment was lost just before shutdown.
    let token = lab.admin(&["add-device", "original"]);
    let listing = lab.admin(&["list-devices"]);
    let sender = listing.split_whitespace().next().unwrap();
    let home = lab.root.path().join("a");
    fs::create_dir(&home).unwrap();
    let db = rusqlite::Connection::open(home.join("linux.sqlite3")).unwrap();
    db.execute_batch(
        "
        CREATE TABLE session (id INTEGER PRIMARY KEY, credentials TEXT, device TEXT, revision TEXT);
        CREATE TABLE items (id TEXT PRIMARY KEY, origin TEXT, slot TEXT UNIQUE, data TEXT NOT NULL);
        CREATE TABLE pending (seq INTEGER PRIMARY KEY AUTOINCREMENT, op TEXT);
    ",
    )
    .unwrap();
    let credentials = serde_json::json!({"endpoint":lab.endpoint, "pin":"", "token":token});
    let device = serde_json::json!({"id":sender, "name":"original"});
    db.execute(
        "INSERT INTO session VALUES(1,?,?,NULL)",
        [credentials.to_string(), device.to_string()],
    )
    .unwrap();
    let id = "92E10E0E-E8A3-48A1-8BE7-8A9401A70011";
    let op = serde_json::json!({
        "kind":"put", "opID":"198bae09-fc1e-4cb4-98c1-4865790e365c",
        "item":{"id":id, "source":"ci", "title":"Queued 🥂", "message":"ready",
        "attention":false, "read":false, "pinned":false, "replacement":"job",
        "date":std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs_f64()}
    }).to_string();
    db.execute("INSERT INTO pending VALUES(42,?)", [&op])
        .unwrap();
    assert!(lab.run("a", &["cloud", "status"]).contains("1 pending"));
    lab.run("a", &["cloud", "sync"]);
    db.execute("INSERT INTO pending VALUES(43,?)", [&op])
        .unwrap();
    assert!(lab.run("a", &["cloud", "sync"]).contains("0 pending"));
    lab.pair("b");
    let rows = lab.rows("b", &[]);
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["id"], id);
    assert_eq!(rows[0]["deviceID"], sender);
    lab.run(
        "a",
        &["--inbox-only", "--source", "ci", "--id", "job", "replaced"],
    );
    let rows = lab.rows("b", &[]);
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["message"], "replaced");
}

#[test]
fn banner_works_without_writable_icon_cache() {
    let lab = Lab::new(false);
    fs::write(lab.root.path().join("cache"), "blocked").unwrap();
    let notifier = lab.root.path().join("notify-send");
    fs::write(&notifier, "#!/bin/sh\necho \"$*\" >> \"$BANNER_LOG\"\n").unwrap();
    fs::set_permissions(notifier, fs::Permissions::from_mode(0o700)).unwrap();
    lab.run("a", &["--no-history", "still visible"]);
    assert_eq!(
        fs::read_to_string(lab.root.path().join("banners")).unwrap(),
        "-a Cheers -- Cheers still visible\n"
    );
    assert!(!lab.root.path().join("a").exists());
}
