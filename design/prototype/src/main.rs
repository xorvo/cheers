// A one-reviewer prototype. The HTTP process can store a decision, never execute it.
use http_body_util::{BodyExt, Full, Limited};
use hyper::{
    Method, Request, Response,
    body::{Bytes, Incoming},
    server::conn::http1,
    service::service_fn,
};
use hyper_util::rt::TokioIo;
use qrcodegen::{QrCode, QrCodeEcc};
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::{
    collections::BTreeMap,
    convert::Infallible,
    env, fs,
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::PathBuf,
    rc::Rc,
    time::Duration,
};
use tokio::{net::TcpListener, task::LocalSet, time::timeout};

#[derive(Deserialize, Serialize)]
struct Sound {
    id: String,
    name: String,
    #[serde(default, rename = "atPress")]
    at_press: bool,
}
#[derive(Default, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
enum Interaction {
    #[default]
    Open,
    Dismiss,
    Undo,
    Reveal,
    Selection,
    Action,
}
#[derive(Deserialize, Serialize)]
struct Round {
    id: String,
    title: String,
    prompt: String,
    #[serde(default)]
    interaction: Interaction,
    #[serde(default, rename = "previewDrawer")]
    preview_drawer: bool,
    sounds: Vec<Sound>,
}
#[derive(Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Action {
    Revise,
    Approve,
}
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Decision {
    round: String,
    action: Action,
    favorite: Option<String>,
    notes: String,
    heard: Vec<String>,
    reactions: BTreeMap<String, String>,
}
impl Round {
    fn valid(&self, d: &Decision) -> bool {
        let known = |s: &String| self.sounds.iter().any(|v| v.id == *s);
        d.round == self.id
            && d.notes.chars().count() <= 1200
            && !d.heard.is_empty()
            && d.heard.len() <= self.sounds.len()
            && d.heard.iter().all(known)
            && d.reactions
                .iter()
                .all(|(s, r)| d.heard.contains(s) && matches!(r.as_str(), "keep" | "pass"))
            && d.favorite.as_ref().is_none_or(|id| {
                d.heard.contains(id) && d.reactions.get(id).is_none_or(|r| r != "pass")
            })
            && (d.action != Action::Approve || d.favorite.is_some())
    }
}
struct Studio {
    addr: String,
    key: String,
    round: Round,
    files: BTreeMap<String, Bytes>,
    receipt: PathBuf,
}
impl Studio {
    fn link(&self) -> String {
        format!("http://{}/#{}", self.addr, self.key)
    }
    fn qr(&self) -> String {
        let q = QrCode::encode_text(&self.link(), QrCodeEcc::Medium).unwrap();
        let n = q.size() + 8;
        let mut svg = format!(
            r#"<svg xmlns="http://www.w3.org/2000/svg" width="410" height="410" viewBox="0 0 {n} {n}" shape-rendering="crispEdges"><rect width="100%" height="100%" fill="white"/><path d=""#
        );
        for y in 0..q.size() {
            for x in 0..q.size() {
                if q.get_module(x, y) {
                    svg.push_str(&format!("M{} {}h1v1h-1z", x + 4, y + 4))
                }
            }
        }
        svg.push_str("\"/></svg>");
        svg
    }
    fn decision(&self) -> Option<Decision> {
        fs::read(&self.receipt)
            .ok()
            .and_then(|s| serde_json::from_slice(&s).ok())
    }
    fn save(&self, d: &Decision) -> std::io::Result<()> {
        let tmp = self.receipt.with_extension("tmp");
        let mut f = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&tmp)?;
        f.write_all(&serde_json::to_vec_pretty(d)?)?;
        f.sync_all()?;
        // A duplicate tap or a second device must never overwrite the original vote.
        fs::hard_link(&tmp, &self.receipt)?;
        fs::remove_file(tmp)?;
        fs::File::open("state")?.sync_all()
    }
}
type Reply = Response<Full<Bytes>>;
fn send(status: u16, mime: &str, data: impl Into<Bytes>) -> Reply {
    Response::builder().status(status).header("content-type",mime)
        .header("cache-control","no-store").header("referrer-policy","no-referrer")
        .header("x-content-type-options","nosniff")
        .header("content-security-policy","default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' blob: data:; media-src 'self' blob:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        .body(Full::new(data.into())).unwrap()
}
async fn respond(s: Rc<Studio>, r: Request<Incoming>) -> Reply {
    let error = |code| send(code, "text/plain", "Review unavailable");
    let authorized = r
        .headers()
        .get("authorization")
        .is_some_and(|h| h.as_bytes() == format!("Bearer {}", s.key).as_bytes());
    let path = r.uri().path();
    if r.method() == Method::GET {
        return match path {
            "/" => send(
                200,
                "text/html; charset=utf-8",
                include_str!("../web/index.html"),
            ),
            "/studio.js" => send(200, "text/javascript", include_str!("../web/studio.js")),
            "/studio.css" => send(200, "text/css", include_str!("../web/studio.css")),
            "/tokens.css" => send(200, "text/css", include_str!("../../tokens.css")),
            "/qr" if authorized => send(200, "image/svg+xml", s.qr()),
            "/round" => {
                let status = authorized
                    .then(|| s.decision())
                    .flatten()
                    .map(|d| json!({"action":d.action,"favorite":d.favorite}));
                send(
                    200,
                    "application/json",
                    json!({"round":s.round,"authorized":authorized,"decision":status}).to_string(),
                )
            }
            name if s.files.contains_key(name) => send(200, "audio/wav", s.files[name].clone()),
            _ => error(404),
        };
    }
    if r.method() != Method::POST || path != "/review" {
        return error(404);
    }
    if !authorized
        || r.headers()
            .get("origin")
            .is_none_or(|o| o.as_bytes() != format!("http://{}", s.addr).as_bytes())
    {
        return error(403);
    }
    let Ok(b) = Limited::new(r.into_body(), 8192).collect().await else {
        return error(413);
    };
    let Ok(d) = serde_json::from_slice::<Decision>(&b.to_bytes()) else {
        return error(400);
    };
    if s.round.id != d.round || s.receipt.exists() {
        return error(409);
    }
    if !s.round.valid(&d) {
        return error(422);
    }
    match s.save(&d) {
        Ok(()) => send(201, "application/json", "{}"),
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => error(409),
        Err(_) => error(500),
    }
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let addr = env::var("LISTEN").unwrap_or_else(|_| "127.0.0.1:8744".into());
    let dir = PathBuf::from(env::var("ROUND").unwrap_or_else(|_| "rounds/01".into()));
    let round: Round = serde_json::from_slice(&fs::read(dir.join("round.json"))?)?;
    assert!(!round.id.is_empty() && round.id.bytes().all(|x| x.is_ascii_digit()));
    assert!((2..=5).contains(&round.sounds.len()));
    let mut files = BTreeMap::new();
    for sound in &round.sounds {
        assert!(sound.id.len() == 1 && sound.id.as_bytes()[0].is_ascii_uppercase());
        let wav = fs::read(dir.join(format!("{}.wav", sound.id)))?;
        assert!(wav.starts_with(b"RIFF"));
        files.insert(format!("/{}/{}.wav", round.id, sound.id), Bytes::from(wav));
    }
    assert_eq!(files.len(), round.sounds.len());
    // Approved references are independent of the candidates for this round.
    if !matches!(round.interaction, Interaction::Open) {
        files.insert(
            "/open.wav".into(),
            Bytes::from_static(include_bytes!("../rounds/08/C.wav")),
        );
    }
    if matches!(round.interaction, Interaction::Selection) {
        files.insert(
            "/reveal.wav".into(),
            Bytes::from_static(include_bytes!("../rounds/13/B.wav")),
        );
    }
    if matches!(round.interaction, Interaction::Undo) {
        files.insert(
            "/dismiss.wav".into(),
            Bytes::from_static(include_bytes!("../rounds/10/A.wav")),
        );
    }
    fs::create_dir_all("state")?;
    if !std::path::Path::new("state/key").exists() {
        let mut b = [0u8; 16];
        fs::File::open("/dev/urandom")?.read_exact(&mut b)?;
        let mut f = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open("state/key")?;
        write!(f, "{:032x}", u128::from_ne_bytes(b))?;
    }
    let key = fs::read_to_string("state/key")?;
    assert_eq!(key.len(), 32);
    let receipt = format!("state/{}.json", round.id).into();
    let s = Rc::new(Studio {
        addr,
        key,
        round,
        files,
        receipt,
    });
    match env::args().nth(1).as_deref() {
        Some("link") => {
            println!("{}", s.link());
            return Ok(());
        }
        Some("qr") => {
            println!("{}", s.qr());
            return Ok(());
        }
        _ => {
            if std::io::IsTerminal::is_terminal(&std::io::stdout()) {
                println!("Review at {}", s.link())
            }
        }
    }
    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?;
    LocalSet::new().block_on(&rt, async {
        let listener = TcpListener::bind(&s.addr).await?;
        let limit = std::sync::Arc::new(tokio::sync::Semaphore::new(64));
        loop {
            let permit = limit.clone().acquire_owned().await?;
            let (stream, _) = listener.accept().await?;
            let studio = s.clone();
            tokio::task::spawn_local(async move {
                let _permit = permit;
                let service = service_fn(move |req| {
                    let s = studio.clone();
                    async move { Ok::<_, Infallible>(respond(s, req).await) }
                });
                let _ = timeout(
                    Duration::from_secs(15),
                    http1::Builder::new().serve_connection(TokioIo::new(stream), service),
                )
                .await;
            });
        }
    })
}
