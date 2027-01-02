//! Authenticated, non-redirecting HTTP transport. System roots are used by
//! default. An explicit fingerprint instead authenticates a private TLS leaf.
use anyhow::{Result, bail, ensure};
use rustls::{
    ClientConfig, DigitallySignedStruct, Error, SignatureScheme,
    client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier},
    crypto::{WebPkiSupportedAlgorithms, ring, verify_tls12_signature, verify_tls13_signature},
    pki_types::{CertificateDer, ServerName, UnixTime},
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{sync::Arc, time::Duration};
use url::Url;

#[derive(Debug)]
struct PinnedLeaf {
    pin: String,
    algorithms: WebPkiSupportedAlgorithms,
}

impl ServerCertVerifier for PinnedLeaf {
    fn verify_server_cert(
        &self,
        leaf: &CertificateDer<'_>,
        _: &[CertificateDer<'_>],
        _: &ServerName<'_>,
        _: &[u8],
        _: UnixTime,
    ) -> Result<ServerCertVerified, Error> {
        if format!("{:x}", Sha256::digest(leaf.as_ref())) != self.pin {
            return Err(Error::General(
                "Server certificate fingerprint mismatch.".into(),
            ));
        }
        Ok(ServerCertVerified::assertion())
    }

    // Pinning changes the trust anchor only. Rustls must still verify that
    // the peer owns the matching private key before we send any request.
    fn verify_tls12_signature(
        &self,
        msg: &[u8],
        cert: &CertificateDer<'_>,
        sig: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        verify_tls12_signature(msg, cert, sig, &self.algorithms)
    }

    fn verify_tls13_signature(
        &self,
        msg: &[u8],
        cert: &CertificateDer<'_>,
        sig: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        verify_tls13_signature(msg, cert, sig, &self.algorithms)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.algorithms.supported_schemes()
    }
}

#[derive(Serialize, Deserialize)]
pub struct Credentials {
    pub endpoint: String,
    pub token: String,
    pub pin: String,
}

#[derive(Serialize, Deserialize)]
pub struct Device {
    pub id: String,
    pub name: String,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Item {
    pub id: String,
    pub date: f64,
    pub source: String,
    pub title: String,
    pub message: String,
    pub attention: bool,
    pub read: bool,
    pub pinned: bool,
    #[serde(rename = "deviceID", skip_serializing_if = "Option::is_none")]
    pub device_id: Option<String>,
    #[serde(rename = "deviceName", skip_serializing_if = "Option::is_none")]
    pub device_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub progress: Option<u8>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub replacement: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub subtitle: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub thread: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub url: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub question: Option<Question>,
}

#[derive(Serialize, Deserialize)]
pub struct Question {
    pub choices: Vec<String>,
    pub expires: f64,
    pub answered: bool,
    pub cancelled: bool,
}

#[derive(Deserialize)]
pub struct QuestionResult {
    pub id: String,
    pub state: String,
    pub answer: Option<String>,
    pub accepted: Option<bool>,
}

#[derive(Deserialize)]
pub struct Snapshot {
    pub revision: String,
    pub device: Device,
    pub items: Vec<Item>,
}

#[derive(Deserialize)]
struct InviteReply {
    invite: String,
}

pub struct Client {
    agent: ureq::Agent,
    base: String,
    pin: String,
    authorization: String,
}

impl Client {
    pub fn new(config: &Credentials) -> Result<Self> {
        let url = Url::parse(&config.endpoint)?;
        let host = url
            .host_str()
            .ok_or_else(|| anyhow::anyhow!("Missing host."))?;
        ensure!(
            url.username().is_empty()
                && url.password().is_none()
                && url.query().is_none()
                && url.fragment().is_none()
                && !config.token.is_empty()
                && config.token.bytes().all(|b| b.is_ascii_graphic()),
            "Invalid server address or token."
        );
        ensure!(
            url.scheme() == "https"
                || (url.scheme() == "http"
                    && config.pin.is_empty()
                    && matches!(host, "localhost" | "127.0.0.1" | "[::1]")),
            "Use HTTPS. Plain HTTP requires a loopback address and no pin."
        );
        let mut builder = ureq::AgentBuilder::new()
            .redirects(0)
            .timeout(Duration::from_secs(8));
        let mut normalized_pin = String::new();
        if !config.pin.is_empty() {
            let pin = config.pin.replace(':', "").to_ascii_lowercase();
            ensure!(
                pin.len() == 64 && pin.bytes().all(|b| b.is_ascii_hexdigit()),
                "Expected a SHA-256 certificate fingerprint."
            );
            normalized_pin = pin.clone();
            // Use the same small TLS provider as the server and ureq.
            #[allow(deprecated)]
            let provider = ring::default_provider();
            let verifier = PinnedLeaf {
                pin,
                algorithms: provider.signature_verification_algorithms,
            };
            let tls = ClientConfig::builder_with_provider(Arc::new(provider))
                .with_safe_default_protocol_versions()?
                .dangerous()
                .with_custom_certificate_verifier(Arc::new(verifier))
                .with_no_client_auth();
            builder = builder.tls_config(Arc::new(tls));
        }
        Ok(Self {
            agent: builder.build(),
            base: url.as_str().trim_end_matches('/').to_owned(),
            pin: normalized_pin,
            authorization: format!("Bearer {}", config.token),
        })
    }

    fn request(&self, method: &str, path: &str) -> ureq::Request {
        self.agent
            .request(method, &format!("{}{}", self.base, path))
            .set("Authorization", &self.authorization)
            .set("Content-Type", "application/json")
    }

    fn response(result: Result<ureq::Response, ureq::Error>) -> Result<ureq::Response> {
        match result {
            Ok(response) => Ok(response),
            Err(ureq::Error::Status(code, _)) => bail!("Server returned HTTP {code}."),
            Err(ureq::Error::Transport(error)) => Err(error.into()),
        }
    }

    pub fn fetch(&self, revision: Option<&str>) -> Result<Option<Snapshot>> {
        let mut request = self.request("GET", "/v1/inbox").query("questions", "1");
        if let Some(revision) = revision {
            request = request.query("revision", revision);
        }
        let response = Self::response(request.call())?;
        match response.status() {
            304 if revision.is_some() => Ok(None),
            200 => Ok(Some(serde_json::from_reader(response.into_reader())?)),
            code => bail!("Server returned HTTP {code}."),
        }
    }

    pub fn question(&self, body: serde_json::Value) -> Result<QuestionResult> {
        let response = Self::response(
            self.request("POST", "/v1/questions")
                .timeout(Duration::from_secs(5))
                .send_bytes(&serde_json::to_vec(&body)?),
        )?;
        ensure!(response.status() == 200, "Expected a question response.");
        let result: QuestionResult = serde_json::from_reader(response.into_reader())?;
        uuid::Uuid::parse_str(&result.id)?;
        ensure!(
            body.get("id").is_none_or(|id| id == &result.id),
            "Unexpected question ID."
        );
        Ok(result)
    }

    pub fn create_invite(&self, name: &str) -> Result<Vec<u8>> {
        let trimmed = name.trim();
        ensure!(
            !trimmed.is_empty()
                && trimmed.chars().count() <= 100
                && !trimmed
                    .chars()
                    .any(|c| c.is_control() || (c != ' ' && c.is_whitespace())),
            "Use a printable device name of 1–100 characters."
        );
        ensure!(
            self.base.starts_with("https://"),
            "QR pairing requires an HTTPS server."
        );
        let body = serde_json::to_vec(&serde_json::json!({"name": trimmed}))?;
        let response = match self.request("POST", "/v1/invites").send_bytes(&body) {
            Ok(response) => response,
            Err(ureq::Error::Status(404, _)) => {
                bail!("Pairing from a client requires a newer Cheers server.")
            }
            Err(ureq::Error::Status(400, _)) => {
                bail!("Use a printable device name of 1–100 characters.")
            }
            Err(ureq::Error::Status(code, _)) => bail!("Server returned HTTP {code}."),
            Err(ureq::Error::Transport(error)) => return Err(error.into()),
        };
        ensure!(response.status() == 200, "Missing pairing response.");
        let reply: InviteReply = serde_json::from_reader(response.into_reader())?;
        ensure!(
            reply.invite.len() == 43
                && reply
                    .invite
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'),
            "The server did not return a valid pairing code."
        );
        Ok(serde_json::to_vec(&serde_json::json!({
            "endpoint": self.base,
            "pin": self.pin,
            "invite": reply.invite,
        }))?)
    }

    pub fn send(&self, operations: &[String]) -> Result<()> {
        // Reuse the exact encoded operations from SQLite across retries.
        let batch = format!("{{\"changes\":[{}]}}", operations.join(","));
        let response = Self::response(
            self.request("POST", "/v1/changes")
                .send_bytes(batch.as_bytes()),
        )?;
        ensure!(
            response.status() == 200,
            "Server returned HTTP {}.",
            response.status()
        );
        let receipt: serde_json::Value = serde_json::from_reader(response.into_reader())?;
        ensure!(
            receipt["ok"] == true,
            "The server did not acknowledge the batch."
        );
        Ok(())
    }
}
