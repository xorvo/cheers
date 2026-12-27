//! Production APNs provider for the TestFlight app. Only this module has the
//! provider key. Neither device tokens nor HTTP error bodies belong in logs.
use crate::{
    push::{self, Job, Outcome},
    store,
};
use anyhow::{Context, Result, ensure};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use reqwest::{blocking::Client, header::HeaderValue, redirect::Policy};
use ring::{
    rand::SystemRandom,
    signature::{ECDSA_P256_SHA256_FIXED_SIGNING, EcdsaKeyPair},
};
use serde_json::json;
use std::{
    env, fs,
    os::unix::fs::PermissionsExt,
    path::Path,
    thread,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio_rustls::rustls::pki_types::{PrivatePkcs8KeyDer, pem::PemObject};

const TOPIC: &str = "com.xorvo.cheers.inbox.ios";

struct Provider {
    key: EcdsaKeyPair,
    kid: String,
    team: String,
    cached: Option<(u64, HeaderValue)>,
}

impl Provider {
    fn load() -> Result<Option<Self>> {
        let path = env::var_os("CHEERS_APNS_KEY_FILE");
        let kid = env::var("CHEERS_APNS_KEY_ID").ok();
        let team = env::var("CHEERS_APNS_TEAM_ID").ok();
        if path.is_none() && kid.is_none() && team.is_none() {
            return Ok(None);
        }
        let path = path.context("Missing CHEERS_APNS_KEY_FILE")?;
        let kid = kid.context("Missing CHEERS_APNS_KEY_ID")?;
        let team = team.context("Missing CHEERS_APNS_TEAM_ID")?;
        for id in [&kid, &team] {
            ensure!(
                id.len() == 10
                    && id
                        .bytes()
                        .all(|b| b.is_ascii_uppercase() || b.is_ascii_digit()),
                "Invalid APNs key or team ID"
            );
        }
        ensure!(
            fs::metadata(&path)?.permissions().mode() & 0o077 == 0,
            "APNs private key must be owner-only"
        );
        let der = PrivatePkcs8KeyDer::from_pem_file(path).context("Cannot load APNs key")?;
        let key = EcdsaKeyPair::from_pkcs8(
            &ECDSA_P256_SHA256_FIXED_SIGNING,
            der.secret_pkcs8_der(),
            &SystemRandom::new(),
        )
        .map_err(|_| anyhow::anyhow!("Invalid APNs signing key"))?;
        Ok(Some(Self {
            key,
            kid,
            team,
            cached: None,
        }))
    }

    fn authorization(&mut self, now: u64) -> Result<HeaderValue> {
        if let Some((issued, token)) = &self.cached
            && now.checked_sub(*issued).is_some_and(|age| age < 45 * 60)
        {
            return Ok(token.clone());
        }
        let header = URL_SAFE_NO_PAD.encode(json!({"alg":"ES256","kid":self.kid}).to_string());
        let claims = URL_SAFE_NO_PAD.encode(json!({"iss":self.team,"iat":now}).to_string());
        let signing_input = format!("{header}.{claims}");
        let sig = self
            .key
            .sign(&SystemRandom::new(), signing_input.as_bytes())
            .map_err(|_| anyhow::anyhow!("APNs signing failed"))?;
        let mut token = HeaderValue::from_str(&format!(
            "bearer {signing_input}.{}",
            URL_SAFE_NO_PAD.encode(sig.as_ref())
        ))?;
        token.set_sensitive(true);
        self.cached = Some((now, token.clone()));
        Ok(token)
    }

    fn deliver(&mut self, client: &Client, job: &Job) -> Result<Outcome> {
        let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
        let response = client
            .post(format!("https://api.push.apple.com/3/device/{}", job.token))
            .header("authorization", self.authorization(now)?)
            .header("apns-topic", TOPIC)
            .header("apns-push-type", "alert")
            .header("apns-priority", "10")
            .header("apns-expiration", "0")
            .header("content-type", "application/json")
            .body(job.payload.clone())
            .send()?;
        let status = response.status().as_u16();
        if status == 200 {
            return Ok(Outcome::Sent);
        }
        let data = response.bytes()?;
        let error: serde_json::Value = serde_json::from_slice(&data).unwrap_or_default();
        let reason = error["reason"].as_str().unwrap_or_default();
        let label = match reason {
            "BadDeviceToken"
            | "DeviceTokenNotForTopic"
            | "Unregistered"
            | "ExpiredProviderToken"
            | "InvalidProviderToken"
            | "TopicDisallowed"
            | "TooManyProviderTokenUpdates"
            | "BadTopic"
            | "PayloadTooLarge" => reason,
            _ => "request failed",
        };
        eprintln!("APNs HTTP {status} ({label}), attempt {}", job.attempts);
        if status == 403 && reason == "ExpiredProviderToken" {
            self.cached = None;
        }
        Ok(classify(status, reason))
    }
}

fn classify(status: u16, reason: &str) -> Outcome {
    match (status, reason) {
        (410, _) | (400, "BadDeviceToken" | "DeviceTokenNotForTopic") => Outcome::InvalidToken,
        (403 | 408 | 429 | 500..=599, _) => Outcome::Retry,
        _ => Outcome::Drop,
    }
}

/// Independent SQLite connection and HTTP/2 pool. No network call holds a
/// transaction or blocks the inbox listener. The queue survives restarts.
pub fn start(path: &Path) -> Result<bool> {
    let Some(mut provider) = Provider::load()? else {
        return Ok(false);
    };
    let mut db = store::open(path)?;
    let client = Client::builder()
        .https_only(true)
        .http2_prior_knowledge()
        .redirect(Policy::none())
        .connect_timeout(Duration::from_secs(8))
        .timeout(Duration::from_secs(20))
        .build()?;
    thread::Builder::new().name("apns".into()).spawn(move || {
        loop {
            match push::next(&mut db) {
                Ok(Some(job)) => {
                    let result = provider.deliver(&client, &job).unwrap_or_else(|_| {
                        eprintln!("APNs delivery failed, scheduling retry");
                        Outcome::Retry
                    });
                    if push::finish(&mut db, &job, result).is_err() {
                        eprintln!("Cannot record APNs delivery result");
                    }
                }
                Ok(None) => thread::sleep(Duration::from_secs(1)),
                Err(_) => {
                    eprintln!("Cannot read pending APNs alerts");
                    thread::sleep(Duration::from_secs(10))
                }
            }
        }
    })?;
    eprintln!("Cheers APNs provider enabled for {TOPIC}");
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;
    use ring::signature::{ECDSA_P256_SHA256_FIXED, KeyPair, UnparsedPublicKey};

    #[test]
    fn provider_signs_es256_and_reuses_authorization() {
        let rng = SystemRandom::new();
        let der = EcdsaKeyPair::generate_pkcs8(&ECDSA_P256_SHA256_FIXED_SIGNING, &rng).unwrap();
        let key =
            EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_FIXED_SIGNING, der.as_ref(), &rng).unwrap();
        let mut provider = Provider {
            key,
            kid: "TESTKEY123".into(),
            team: "TESTTEAM12".into(),
            cached: None,
        };
        let auth = provider.authorization(10000).unwrap();
        assert!(auth.is_sensitive());
        let token = auth.to_str().unwrap().strip_prefix("bearer ").unwrap();
        let (input, signature) = token.rsplit_once('.').unwrap();
        let (header, claims) = input.split_once('.').unwrap();
        let decode = |part| {
            serde_json::from_slice::<serde_json::Value>(&URL_SAFE_NO_PAD.decode(part).unwrap())
                .unwrap()
        };
        assert_eq!(decode(header), json!({"alg":"ES256","kid":"TESTKEY123"}));
        assert_eq!(decode(claims), json!({"iss":"TESTTEAM12","iat":10000}));
        UnparsedPublicKey::new(&ECDSA_P256_SHA256_FIXED, provider.key.public_key().as_ref())
            .verify(
                input.as_bytes(),
                &URL_SAFE_NO_PAD.decode(signature).unwrap(),
            )
            .unwrap();
        assert_eq!(auth, provider.authorization(12699).unwrap());
        assert_ne!(auth, provider.authorization(12700).unwrap());
    }

    #[test]
    fn errors_distinguish_invalid_devices_and_transient_failures() {
        assert!(matches!(
            classify(410, "Unregistered"),
            Outcome::InvalidToken
        ));
        assert!(matches!(
            classify(400, "BadDeviceToken"),
            Outcome::InvalidToken
        ));
        assert!(matches!(classify(400, "BadTopic"), Outcome::Drop));
        for code in [403, 429, 500, 503] {
            assert!(matches!(classify(code, ""), Outcome::Retry));
        }
    }
}
