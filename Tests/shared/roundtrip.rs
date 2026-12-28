//! End-to-end test with the preview Mac bundle, Linux CLI and actual HTTPS daemon.
//! Run with make test-shared on macOS. All profiles and credentials are disposable.
#![cfg(target_os = "macos")]

use serde_json::Value;
use std::env;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};
use tempfile::tempdir;

struct Process(Child);

impl Drop for Process {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn binary(name: &str) -> PathBuf {
    // Test binaries live under <target>/<profile>/deps even with CARGO_TARGET_DIR.
    env::current_exe()
        .unwrap()
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .join(name)
}

fn start(dir: &Path, port: u16) -> (Process, String) {
    let child = Command::new(binary("cheers-server"))
        .current_dir(dir)
        .args([
            "--db",
            "queue.sqlite3",
            "serve",
            "--host",
            "127.0.0.1",
            "--port",
            &port.to_string(),
            "--cert",
            "cert.pem",
            "--key",
            "server.key",
        ])
        .stdout(Stdio::piped())
        .spawn()
        .expect("build the daemon first with cargo build --workspace");
    let mut server = Process(child);
    let mut line = String::new();
    BufReader::new(server.0.stdout.take().unwrap())
        .read_line(&mut line)
        .unwrap();
    assert!(
        line.starts_with("https://127.0.0.1:"),
        "missing server address"
    );
    (server, line.trim().to_string())
}

struct Client {
    executable: PathBuf,
    profile: PathBuf,
}

impl Client {
    fn call(&self, args: &[&str], input: Option<&[u8]>, success: bool) -> String {
        let mut process = Command::new(&self.executable)
            .args(args)
            .env("CHEERS_DATA_DIR", &self.profile)
            .env("CHEERS_OFFLINE", "0")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .expect("build both clients first");
        if let Some(bytes) = input {
            process.stdin.take().unwrap().write_all(bytes).unwrap();
        }
        let output = process.wait_with_output().unwrap();
        assert_eq!(
            output.status.success(),
            success,
            "{args:?}: {}",
            String::from_utf8_lossy(&output.stderr)
        );
        String::from_utf8(output.stdout).unwrap()
    }

    fn run(&self, args: &[&str]) -> String {
        self.call(args, None, true)
    }

    fn rows(&self) -> Vec<Value> {
        serde_json::from_str(&self.run(&["history", "--json"])).unwrap()
    }

    fn pair(&self, server_dir: &Path, name: &str, endpoint: &str) {
        let output = Command::new(binary("cheers-server"))
            .current_dir(server_dir)
            .args([
                "--db",
                "queue.sqlite3",
                "pair",
                name,
                "--endpoint",
                endpoint,
                "--cert",
                "cert.pem",
            ])
            .output()
            .unwrap();
        assert!(output.status.success());
        let mut bad: Value = serde_json::from_slice(&output.stdout).unwrap();
        bad["pin"] = Value::String("0".repeat(64));
        self.call(
            &["cloud", "connect"],
            Some(&serde_json::to_vec(&bad).unwrap()),
            false,
        );
        self.call(&["cloud", "connect"], Some(&output.stdout), true);
    }
}

fn wait_for(mut check: impl FnMut() -> bool) {
    let deadline = Instant::now() + Duration::from_secs(35);
    while !check() {
        assert!(Instant::now() < deadline, "menu synchronization timed out");
        thread::sleep(Duration::from_millis(500));
    }
}

#[test]
#[ignore = "requires the preview bundle and both native binaries"]
fn round_trip() {
    let temp = tempdir().unwrap();
    let dir = temp.path();
    let app = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../build/preview/cheers.app/Contents");
    let mac = Client {
        executable: app.join("MacOS/cheers"),
        profile: dir.join("mac"),
    };
    let linux = Client {
        executable: binary("cheers"),
        profile: dir.join("linux"),
    };
    let generated = Command::new("openssl")
        .current_dir(dir)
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
            "-keyout",
            "server.key",
            "-out",
            "cert.pem",
            "-addext",
            "subjectAltName=IP:127.0.0.1",
        ])
        .output()
        .unwrap();
    assert!(
        generated.status.success(),
        "{}",
        String::from_utf8_lossy(&generated.stderr)
    );

    let (server, endpoint) = start(dir, 0);
    mac.run(&["send", "--inbox-only", "Preexisting"]);
    mac.pair(dir, "Mac", &endpoint);
    linux.pair(dir, "Linux", &endpoint);
    mac.run(&["send", "--inbox-only", "--local-only", "Private"]);
    mac.run(&["cloud", "sync"]);
    assert!(linux.rows().is_empty());

    let destination = "http://192.168.1.42:8080/?run=5&view=final";
    mac.run(&["send", "--inbox-only", "--link", destination, "Ready"]);
    mac.run(&["cloud", "sync"]);
    let shared = linux.rows();
    assert_eq!(shared[0]["url"], destination);
    linux.run(&["clear", shared[0]["id"].as_str().unwrap()]);
    linux.run(&["send", "--inbox-only", "--link", destination, "Review"]);
    mac.run(&["cloud", "sync"]);
    let received = mac.rows();
    assert_eq!(received[0]["sharedLink"], destination);
    assert!(received[0].get("url").is_none());
    mac.run(&["clear", received[0]["id"].as_str().unwrap()]);
    mac.run(&["cloud", "sync"]);
    assert!(linux.rows().is_empty());

    drop(server);
    mac.run(&[
        "send",
        "--inbox-only",
        "--source",
        "CI",
        "--id",
        "deploy",
        "--on-click",
        r#"["/bin/echo","secret"]"#,
        "--attention",
        "Review",
    ]);
    mac.call(&["cloud", "sync"], None, false);
    assert!(mac.run(&["cloud", "status"]).contains("1 pending"));
    mac.call(&["cloud", "disconnect"], None, false);

    let port = endpoint.rsplit_once(':').unwrap().1.parse().unwrap();
    let (_server, _) = start(dir, port);
    mac.run(&["cloud", "sync"]);
    mac.run(&["cloud", "sync"]);
    let rows = linux.rows();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["deviceName"], "Mac");
    assert_eq!(rows[0]["attention"], true);
    assert!(rows[0].get("onClick").is_none());
    let id = rows[0]["id"].as_str().unwrap();
    linux.run(&["read", id]);
    linux.run(&["save", id]);
    mac.run(&["clear", "--all"]);
    mac.run(&["cloud", "sync"]);
    let saved = mac.rows();
    assert_eq!(saved.len(), 1);
    assert_eq!(saved[0]["read"], true);
    assert_eq!(saved[0]["pinned"], true);
    mac.run(&["clear", id]);
    mac.run(&["cloud", "sync"]);
    assert!(linux.rows().is_empty());

    for (sender, receiver, choices, answer) in [
        (&mac, &linux, Some("Yes,No"), "No"),
        (&linux, &mac, None, "release/東京"),
    ] {
        let mut command = Command::new(&sender.executable);
        command
            .env("CHEERS_DATA_DIR", &sender.profile)
            .env("CHEERS_OFFLINE", "0")
            .args(["ask", "--timeout", "12", "--source", "Bot", "Question?"])
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        if let Some(labels) = choices {
            command.args(["--choices", labels]);
        }
        let mut child = command.spawn().unwrap();
        let mut line = String::new();
        BufReader::new(child.stderr.take().unwrap())
            .read_line(&mut line)
            .unwrap();
        let id = line.trim().strip_prefix("Question ").expect(&line);
        receiver.run(&["cloud", "sync"]);
        let rows = receiver.rows();
        assert_eq!(rows[0]["id"], id);
        assert_eq!(rows[0]["question"]["answered"], false);
        receiver.run(&["read", id]);
        receiver.run(&["cloud", "sync"]);
        assert!(child.try_wait().unwrap().is_none());
        receiver.run(&["reply", id, answer]);
        let output = child.wait_with_output().unwrap();
        assert!(output.status.success());
        assert_eq!(
            String::from_utf8(output.stdout).unwrap(),
            format!("{answer}\n")
        );
        sender.run(&["cloud", "sync"]);
        assert_eq!(sender.rows()[0]["question"]["answered"], true);
        sender.run(&["clear", id]);
        sender.run(&["cloud", "sync"]);
        receiver.run(&["cloud", "sync"]);
    }

    for client in [&mac, &linux] {
        let ask = |timeout: &str| {
            Command::new(&client.executable)
                .env("CHEERS_DATA_DIR", &client.profile)
                .env("CHEERS_OFFLINE", "0")
                .args(["ask", "--timeout", timeout, "Cancel?"])
                .stdout(Stdio::piped())
                .stderr(Stdio::piped())
                .spawn()
                .unwrap()
        };
        let mut child = ask("10");
        let mut line = String::new();
        let mut error = BufReader::new(child.stderr.take().unwrap());
        error.read_line(&mut line).unwrap();
        let id = line.trim().strip_prefix("Question ").expect(&line);
        client.run(&["cancel", id]);
        let cancelled = child.wait_with_output().unwrap();
        assert!(cancelled.stdout.is_empty());
        assert_eq!(cancelled.status.code(), Some(2));
        let timeout = ask("1").wait_with_output().unwrap();
        assert!(timeout.stdout.is_empty());
        assert_eq!(timeout.status.code(), Some(3));
    }
    linux.run(&["cloud", "sync"]);
    linux.run(&["clear", "--all"]);
    mac.run(&["cloud", "sync"]);

    if env::var("CHEERS_TEST_MENU").as_deref() != Ok("1") {
        return;
    }
    let mut helper = Process(
        Command::new(app.join("Helpers/Cheers Inbox.app/Contents/MacOS/cheers"))
            .arg("background")
            .env("CHEERS_DATA_DIR", &mac.profile)
            .spawn()
            .unwrap(),
    );
    for progress in ["25", "100"] {
        linux.run(&[
            "send",
            "--inbox-only",
            "--id",
            "build",
            "--progress",
            progress,
            "CI",
        ]);
    }
    wait_for(|| {
        assert!(helper.0.try_wait().unwrap().is_none());
        let current = mac.rows();
        current.len() == 1 && current[0]["progress"] == 100
    });
    mac.run(&["read", "--all"]);
    wait_for(|| linux.rows()[0]["read"] == true);
}
