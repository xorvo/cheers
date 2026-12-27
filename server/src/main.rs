//! A single user's shared notification queue.
mod apns;
mod http;
mod push;
mod store;
#[path = "../../Shared/web_link.rs"]
mod web_link;

use anyhow::{Context, Result, ensure};
use clap::{Parser, Subcommand};
use qrcodegen::{QrCode, QrCodeEcc};
use rusqlite::Connection;
use serde_json::json;
use sha2::{Digest, Sha256};
use std::{
    io::Write,
    net::{IpAddr, SocketAddr},
    path::{Path, PathBuf},
    sync::Arc,
};
use tokio_rustls::{
    TlsAcceptor,
    rustls::{
        ServerConfig,
        pki_types::{CertificateDer, PrivateKeyDer, pem::PemObject},
    },
};
use url::Url;

#[derive(Parser)]
#[command(version, about = "Private Cheers Inbox")]
struct Args {
    #[arg(long, default_value = "cheers.sqlite3")]
    db: PathBuf,
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Issue one device token on stdout.
    AddDevice { name: String },
    /// Pair a single installation with private JSON or a one-time QR code.
    Pair {
        name: String,
        #[arg(long)]
        endpoint: String,
        #[arg(long)]
        cert: Option<PathBuf>,
        /// Display a single-use pairing code valid for five minutes.
        #[arg(long)]
        qr: bool,
    },
    /// List device identifiers, status and names.
    ListDevices,
    /// Disable a token without removing the device's shared history.
    Revoke { id: String },
    /// Start the shared queue listener. A LAN address requires TLS.
    Serve {
        #[arg(long, default_value = "127.0.0.1")]
        host: IpAddr,
        #[arg(long, default_value_t = 8743)]
        port: u16,
        #[arg(long, requires = "key")]
        cert: Option<PathBuf>,
        #[arg(long, requires = "cert")]
        key: Option<PathBuf>,
    },
}

fn print_qr(payload: &[u8]) -> Result<()> {
    let code = QrCode::encode_binary(payload, QrCodeEcc::Medium)
        .context("Pairing data is too long for a QR code. Use a shorter server address.")?;
    // Each terminal cell holds two modules. Out-of-bounds modules are white,
    // so a four-module quiet zone surrounds the code even on dark terminals.
    let range = -4..code.size() + 4;
    let mut out = std::io::stdout().lock();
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

fn tls(cert: &Path, key: &Path) -> Result<TlsAcceptor> {
    let chain = CertificateDer::pem_file_iter(cert)?.collect::<Result<Vec<_>, _>>()?;
    let key = PrivateKeyDer::from_pem_file(key)?;
    // Keep the ring backend for small hosts without an additional toolchain.
    #[allow(deprecated)]
    let config = ServerConfig::builder_with_provider(Arc::new(
        tokio_rustls::rustls::crypto::ring::default_provider(),
    ))
    .with_safe_default_protocol_versions()?
    .with_no_client_auth()
    .with_single_cert(chain, key)?;
    Ok(TlsAcceptor::from(Arc::new(config)))
}

fn list(db: &Connection) -> Result<()> {
    let mut stmt = db.prepare("SELECT id,name,digest IS NULL FROM devices ORDER BY rowid")?;
    let mut rows = stmt.query([])?;
    let mut out = std::io::stdout().lock();
    while let Some(row) = rows.next()? {
        let state = if row.get::<_, bool>(2)? {
            "revoked"
        } else {
            "active"
        };
        writeln!(
            out,
            "{}\t{state}\t{}",
            row.get::<_, String>(0)?,
            row.get::<_, String>(1)?
        )?;
    }
    Ok(())
}

fn main() -> Result<()> {
    // SAFETY: set the process-wide mask once, before starting any workers.
    unsafe {
        libc::umask(0o077);
    }
    let args = Args::parse();
    let db = store::open(&args.db).context("Cannot open the inbox database")?;
    match args.command {
        Command::AddDevice { name } => println!("{}", store::add_device(&db, &name)?),
        Command::Pair {
            name,
            endpoint,
            cert,
            qr,
        } => {
            let url = Url::parse(&endpoint)?;
            ensure!(
                url.scheme() == "https"
                    && url.host().is_some()
                    && url.username().is_empty()
                    && url.password().is_none()
                    && url.query().is_none()
                    && url.fragment().is_none(),
                "Supply an HTTPS endpoint without credentials, query or fragment."
            );
            let pin = match cert {
                Some(path) => format!("{:x}", Sha256::digest(CertificateDer::from_pem_file(path)?)),
                None => String::new(),
            };
            if qr {
                let invite = store::create_invite(&db, &name)?;
                let payload = json!({"endpoint":endpoint,"pin":pin,"invite":invite});
                print_qr(&serde_json::to_vec(&payload)?)?;
            } else {
                let token = store::add_device(&db, &name)?;
                println!("{}", json!({"endpoint":endpoint,"pin":pin,"token":token}));
            }
        }
        Command::ListDevices => list(&db)?,
        Command::Revoke { id } => ensure!(
            db.execute("UPDATE devices SET digest=NULL WHERE id=?", [id])? == 1,
            "Unknown device."
        ),
        Command::Serve {
            host,
            port,
            cert,
            key,
        } => {
            let transport = match (cert, key) {
                (Some(cert), Some(key)) => Some(tls(&cert, &key)?),
                _ if host.is_loopback() => None,
                _ => clap::Error::raw(
                    clap::error::ErrorKind::MissingRequiredArgument,
                    "Use both --cert and --key outside loopback.\n",
                )
                .exit(),
            };
            let push_enabled = apns::start(&args.db)?;
            tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()?
                .block_on(http::serve(
                    SocketAddr::new(host, port),
                    transport,
                    db,
                    push_enabled,
                ))?;
        }
    }
    Ok(())
}
