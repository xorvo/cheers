//! A small bounded HTTP/1 service. The single SQLite connection lives behind
//! a mutex and runs on blocking workers, never on the socket event loop.
use crate::store;
use http_body_util::{BodyExt, Full, Limited};
use hyper::{
    Method, Request, Response, StatusCode,
    body::{Bytes, Incoming},
    header,
    server::conn::http1,
    service::service_fn,
};
use hyper_util::rt::TokioIo;
use rusqlite::Connection;
use serde_json::json;
use std::{
    convert::Infallible,
    io::Write,
    net::SocketAddr,
    sync::{Arc, Mutex},
    time::Duration,
};
use tokio::{
    io::{AsyncRead, AsyncWrite},
    net::TcpListener,
    sync::Semaphore,
    time::timeout,
};
use tokio_rustls::TlsAcceptor;

type Database = Arc<Mutex<Connection>>;
type Reply = Response<Full<Bytes>>;
const LIMIT: usize = 2 * 1024 * 1024;

fn response(code: StatusCode, data: Vec<u8>) -> Reply {
    Response::builder()
        .status(code)
        .header(header::CACHE_CONTROL, "no-store")
        .header(header::CONTENT_TYPE, "application/json")
        .body(Full::new(data.into()))
        .unwrap()
}

async fn dispatch(
    req: Request<Incoming>,
    db: Database,
    push_enabled: bool,
) -> Result<Reply, StatusCode> {
    use StatusCode as S;
    let (parts, body) = req.into_parts();
    if parts.method == Method::GET && parts.uri.path() == "/health" {
        return Ok(response(S::OK, br#"{"ok":true}"#.to_vec()));
    }
    let mut headers = parts.headers.get_all(header::AUTHORIZATION).iter();
    let token = headers
        .next()
        .and_then(|v| v.as_bytes().strip_prefix(b"Bearer "))
        .ok_or(S::UNAUTHORIZED)?;
    if headers.next().is_some() {
        return Err(S::UNAUTHORIZED);
    }
    let digest = store::digest(token);
    let payload = match (&parts.method, parts.uri.path()) {
        (&Method::GET, "/v1/inbox") => None,
        (&Method::POST, "/v1/pair") => {
            Limited::new(body, 0)
                .collect()
                .await
                .map_err(|_| S::BAD_REQUEST)?;
            None
        }
        (&Method::POST, path @ ("/v1/changes" | "/v1/push" | "/v1/questions" | "/v1/invites")) => {
            // Leave room for the device list, source sound overrides and source mutes.
            let limit = match path {
                "/v1/changes" => LIMIT,
                "/v1/invites" => 4 * 1024,
                _ => 128 * 1024,
            };
            let size = parts
                .headers
                .get(header::CONTENT_LENGTH)
                .and_then(|h| h.to_str().ok()?.parse::<usize>().ok())
                .ok_or(S::LENGTH_REQUIRED)?;
            if size > limit {
                return Err(S::PAYLOAD_TOO_LARGE);
            }
            let data = Limited::new(body, limit)
                .collect()
                .await
                .map_err(|_| S::BAD_REQUEST)?;
            Some(data.to_bytes())
        }
        _ => return Err(S::NOT_FOUND),
    };
    let questions = url::form_urlencoded::parse(parts.uri.query().unwrap_or("").as_bytes())
        .any(|(k, v)| k == "questions" && v == "1");
    let revision = url::form_urlencoded::parse(parts.uri.query().unwrap_or("").as_bytes())
        .find(|(k, _)| k == "revision")
        .map(|(_, v)| v.into_owned());
    tokio::task::spawn_blocking(move || {
        let action = match &payload {
            Some(raw) if parts.uri.path() == "/v1/push" => store::Request::Push(raw, push_enabled),
            Some(raw) if parts.uri.path() == "/v1/questions" => {
                store::Request::Question(raw, push_enabled)
            }
            Some(raw) if parts.uri.path() == "/v1/invites" => store::Request::Invite(raw),
            Some(raw) => store::Request::Changes(raw, push_enabled),
            None if parts.method == Method::POST => store::Request::Pair,
            None => store::Request::Snapshot(revision.as_deref(), questions),
        };
        let result = store::transact(
            &mut *db.lock().map_err(|_| S::SERVICE_UNAVAILABLE)?,
            &digest,
            action,
        );
        match result {
            Ok(Some(body)) => Ok(response(
                S::OK,
                serde_json::to_vec(&body).map_err(|_| S::INTERNAL_SERVER_ERROR)?,
            )),
            Ok(None) => Ok(response(S::NOT_MODIFIED, vec![])),
            Err(store::Failure::Invalid) => Err(S::BAD_REQUEST),
            Err(store::Failure::Unauthorized) => Err(S::UNAUTHORIZED),
            Err(store::Failure::Database | store::Failure::PushUnavailable) => {
                Err(S::SERVICE_UNAVAILABLE)
            }
        }
    })
    .await
    .map_err(|_| S::SERVICE_UNAVAILABLE)?
}

async fn respond(stream: impl AsyncRead + AsyncWrite + Unpin, db: Database, push_enabled: bool) {
    let service = service_fn(move |request| {
        let db = db.clone();
        async move {
            let reply = dispatch(request, db, push_enabled)
                .await
                .unwrap_or_else(|status| {
                    let reason = status.canonical_reason().unwrap_or("Request failed");
                    response(status, json!({"error":reason}).to_string().into_bytes())
                });
            Ok::<_, Infallible>(reply)
        }
    });
    let _ = http1::Builder::new()
        .keep_alive(false)
        .max_buf_size(32768)
        .serve_connection(TokioIo::new(stream), service)
        .await;
}

pub async fn serve(
    address: SocketAddr,
    tls: Option<TlsAcceptor>,
    db: Connection,
    push_enabled: bool,
) -> anyhow::Result<()> {
    let listener = TcpListener::bind(address).await?;
    let scheme = if tls.is_some() { "https" } else { "http" };
    println!("{scheme}://{}", listener.local_addr()?);
    std::io::stdout().flush()?;
    let capacity = Arc::new(Semaphore::new(16));
    let db = Arc::new(Mutex::new(db));
    loop {
        let permit = capacity.clone().acquire_owned().await?;
        let (socket, _) = listener.accept().await?;
        let tls = tls.clone();
        let db = db.clone();
        tokio::spawn(async move {
            let _permit = permit;
            let _ = timeout(Duration::from_secs(20), async move {
                if let Some(acceptor) = tls {
                    if let Ok(stream) = acceptor.accept(socket).await {
                        respond(stream, db, push_enabled).await;
                    }
                } else {
                    respond(socket, db, push_enabled).await;
                }
            })
            .await;
        });
    }
}
