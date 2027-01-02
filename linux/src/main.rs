mod api;
mod questions;
mod store;
#[path = "../../Shared/web_link.rs"]
mod web_link;

use anyhow::{Context, Result, bail, ensure};
use clap::{Args, Parser, Subcommand};
use qrcodegen::{QrCode, QrCodeEcc};
use std::io::{self, IsTerminal, Read, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::Duration;
use std::{env, fs};
use wait_timeout::ChildExt;

use api::Credentials;
use store::Store;

#[derive(Parser)]
#[command(
    name = "cheers",
    version,
    about = "Local notifications and a private shared Inbox"
)]
struct Cli {
    #[command(subcommand)]
    command: Action,
}

#[derive(Subcommand)]
enum Action {
    /// Show a desktop banner and record the notification
    Send(Send),
    /// Ask paired devices and print the first answer
    Ask(questions::Ask),
    /// Answer a shared question by its Inbox UUID
    Reply { id: String, answer: String },
    /// Cancel a question sent by this device
    Cancel { id: String },
    /// List notifications, newest first
    History(Filter),
    /// Mark an item or all items read
    Read {
        #[command(flatten)]
        target: Target,
        #[arg(long)]
        unread: bool,
    },
    /// Save a notification on all devices
    Save {
        id: String,
        #[arg(long)]
        unsave: bool,
    },
    /// Remove an item or all unsaved items on all devices
    Clear(Target),
    /// Manage the shared Inbox
    #[command(subcommand)]
    Cloud(Cloud),
}

#[derive(Args)]
#[group(required = true, multiple = false)]
struct Target {
    id: Option<String>,
    #[arg(long)]
    all: bool,
}

#[derive(Subcommand)]
enum Cloud {
    /// Read pairing JSON from stdin, or give a URL and pipe in the raw token
    Connect {
        url: Option<String>,
        #[arg(long, requires = "url")]
        pin: Option<String>,
    },
    /// Show a single-use QR code to pair another device
    Pair {
        /// Name for the new device (1–100 characters)
        name: String,
        /// Print the raw QR invitation JSON instead of terminal QR art
        #[arg(long)]
        json: bool,
    },
    /// Show local device identity and pending count
    Status,
    /// Send pending edits and refresh the local cache
    Sync,
    /// Remove local credentials and remote rows
    Disconnect {
        /// Discard pending edits
        #[arg(long)]
        force: bool,
    },
}

#[derive(Args)]
#[command(
    after_long_help = "Example for agents\n  cheers send --source Codex --title 'Review ready' --link 'https://example.org/pr/42' 'All 18 tests passed.'"
)]
struct Send {
    message: String,
    #[arg(short, long, default_value = "Cheers")]
    title: String,
    #[arg(short, long)]
    subtitle: Option<String>,
    /// Attach an HTTP(S) link to the Inbox item. Keep the URL out of the message.
    #[arg(
        short = 'o',
        long,
        visible_alias = "open",
        value_name = "URL",
        conflicts_with = "no_history"
    )]
    link: Option<String>,
    #[arg(long, default_value = "Cheers")]
    source: String,
    #[arg(long)]
    thread: Option<String>,
    #[arg(long)]
    id: Option<String>,
    #[arg(long, value_parser = clap::value_parser!(u8).range(0..=100))]
    progress: Option<u8>,
    #[arg(long)]
    attention: bool,
    #[arg(long)]
    keep_history: bool,
    /// Record without a desktop banner
    #[arg(long, conflicts_with = "no_history")]
    inbox_only: bool,
    /// Record only on this device
    #[arg(long)]
    local_only: bool,
    /// Show a desktop banner without local or shared history
    #[arg(long)]
    no_history: bool,
}

#[derive(Args)]
struct Filter {
    #[arg(long)]
    source: Option<String>,
    #[arg(long)]
    device: Option<String>,
    #[arg(long)]
    json: bool,
    #[arg(long)]
    attention: bool,
    #[arg(long)]
    saved: bool,
    #[arg(long)]
    unread: bool,
}

// notify-send needs a persistent absolute path. Keep the single-binary install
// and never store notification contents here, even for --no-history.
fn banner_icon() -> Option<PathBuf> {
    let cache = env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| Some(PathBuf::from(env::var_os("HOME")?).join(".cache")))?;
    let dir = cache.join("cheers");
    let path = dir.join("cue-v1.png");
    if !path.is_absolute() {
        return None;
    }
    let png = include_bytes!("../cue.png");
    if !path.is_file() {
        fs::create_dir_all(&dir).ok()?;
        let temp = dir.join(uuid::Uuid::new_v4().to_string());
        let mut file = fs::File::create_new(&temp).ok()?;
        use std::io::Write;
        if file
            .write_all(png)
            .and_then(|_| fs::rename(&temp, &path))
            .is_err()
        {
            let _ = fs::remove_file(temp);
            return None;
        }
    }
    Some(path)
}

fn banner(message: &Send) -> Result<()> {
    let mut command = Command::new("notify-send");
    command.args(["-a", "Cheers"]);
    if let Some(icon) = banner_icon() {
        command.arg("-i").arg(icon);
    }
    let mut child = command
        .args(["--", &message.title, &message.message])
        .stdin(Stdio::null())
        .spawn()?;
    let Some(status) = child.wait_timeout(Duration::from_secs(5))? else {
        let _ = child.kill();
        child.wait()?;
        bail!("desktop notifier timed out")
    };
    ensure!(status.success(), "desktop notifier failed");
    Ok(())
}

fn print_qr(payload: &[u8]) -> Result<()> {
    let code = QrCode::encode_binary(payload, QrCodeEcc::Medium)
        .context("Pairing data is too long for a QR code.")?;
    let range = -4..code.size() + 4;
    let mut out = io::stdout().lock();
    for y in range.clone().step_by(2) {
        let mut row = String::from("\x1b[0;30;107m");
        for x in range.clone() {
            row.push(match (code.get_module(x, y), code.get_module(x, y + 1)) {
                (true, true) => '█',
                (true, false) => '▀',
                (false, true) => '▄',
                (false, false) => ' ',
            });
        }
        writeln!(out, "{row}\x1b[0m")?;
    }
    Ok(())
}

fn pairing(url: Option<String>, pin: Option<String>) -> Result<Credentials> {
    ensure!(
        !io::stdin().is_terminal(),
        "Pipe pairing JSON or a device token to stdin."
    );
    let mut input = String::new();
    io::stdin().take(65537).read_to_string(&mut input)?;
    ensure!(input.len() <= 65536, "Pairing input is too large.");
    match url {
        Some(endpoint) => Ok(Credentials {
            endpoint,
            token: input.trim().to_owned(),
            pin: pin.unwrap_or_default(),
        }),
        None => serde_json::from_str(input.trim())
            .map_err(|_| anyhow::anyhow!("Expected pairing JSON with endpoint, token and pin.")),
    }
}

fn run() -> Result<()> {
    let mut argv: Vec<_> = env::args_os().collect();
    if let Some(first) = argv.get(1)
        && !matches!(
            first.to_str(),
            Some(
                "send"
                    | "ask"
                    | "reply"
                    | "cancel"
                    | "history"
                    | "read"
                    | "save"
                    | "clear"
                    | "cloud"
                    | "--help"
                    | "-h"
                    | "help"
                    | "--version"
                    | "-V"
            )
        )
    {
        argv.insert(1, "send".into());
    }
    let action = Cli::parse_from(argv).command;
    // A remote row never takes the local banner path. --no-history also
    // avoids opening the database or touching the user's profile directory.
    if let Action::Send(ref message) = action {
        if let Some(url) = &message.link {
            ensure!(
                web_link::valid_web_link(url),
                "--link requires an HTTP(S) URL without credentials, up to 2048 bytes."
            );
        }
        if !message.inbox_only && banner(message).is_err() {
            ensure!(!message.no_history, "Local banner unavailable.");
            eprintln!("cheers: banner unavailable. Recording in Inbox only.");
        }
        if message.no_history {
            return Ok(());
        }
    }
    let mut db = Store::open()?;
    match action {
        Action::Ask(ask) => return ask.run(db.question_client()?),
        Action::Reply { id, answer } => {
            return questions::submit(db.question_client()?, id, Some(answer));
        }
        Action::Cancel { id } => return questions::submit(db.question_client()?, id, None),
        Action::Send(message) => {
            if !db.send(message)? {
                return Ok(());
            }
        }
        Action::History(filter) => {
            db.automatic()?;
            return db.history(filter);
        }
        Action::Read { target, unread } => db.edit(target.id, store::Edit::Read(!unread))?,
        Action::Save { id, unsave } => db.edit(Some(id), store::Edit::Save(!unsave))?,
        Action::Clear(target) => db.edit(target.id, store::Edit::Remove)?,
        Action::Cloud(command) => {
            match command {
                Cloud::Connect { url, pin } => db.connect(pairing(url, pin)?)?,
                Cloud::Pair { name, json } => {
                    let payload = db.pair_client()?.create_invite(&name)?;
                    if json {
                        println!("{}", std::str::from_utf8(&payload)?);
                    } else {
                        print_qr(&payload)?;
                        eprintln!(
                            "Scan this code in Cheers on {}. Single-use, expires in 5 minutes.",
                            name.trim()
                        );
                    }
                    return Ok(());
                }
                Cloud::Disconnect { force } => db.disconnect(force)?,
                Cloud::Sync => db.sync()?,
                Cloud::Status => (),
            }
            return db.status();
        }
    }
    db.automatic()
}

fn main() {
    // This single-threaded process creates owner-only SQLite files and journals.
    unsafe { libc::umask(0o077) };
    if let Err(err) = run() {
        eprintln!("cheers: {err:#}");
        std::process::exit(1);
    }
}
