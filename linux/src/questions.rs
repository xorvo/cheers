use crate::api::Client;
use anyhow::{Context, Result, ensure};
use clap::Args;
use serde_json::json;
use std::{
    sync::atomic::{AtomicBool, Ordering},
    time::{Duration, Instant},
};

#[derive(Args)]
pub struct Ask {
    message: String,
    #[arg(long, default_value = "Cheers")]
    source: String,
    /// Comma-separated choices. Omit to request a short text reply.
    #[arg(long)]
    choices: Option<String>,
    /// Seconds to wait for an answer
    #[arg(long,default_value_t=300,value_parser=clap::value_parser!(u32).range(1..=86400))]
    timeout: u32,
}

static STOP: AtomicBool = AtomicBool::new(false);

extern "C" fn interrupt(_: libc::c_int) {
    STOP.store(true, Ordering::Relaxed);
}

pub fn submit(client: Client, id: String, answer: Option<String>) -> Result<()> {
    let request = match answer {
        Some(text) => json!({"kind":"reply","id":id,"answer":text}),
        None => json!({"kind":"cancel","id":id}),
    };
    let result = client.question(request)?;
    ensure!(
        result.accepted == Some(true),
        "Question already {}.",
        result.state
    );
    Ok(())
}

impl Ask {
    pub fn run(self, client: Client) -> Result<()> {
        let choices: Vec<_> = self
            .choices
            .as_deref()
            .map(|s| s.split(',').map(str::trim).collect())
            .unwrap_or_default();
        ensure!(
            choices.len() <= 8
                && choices.iter().enumerate().all(|(i, c)| !c.is_empty()
                    && c.len() <= 80
                    && !c.contains(char::is_control)
                    && !choices[..i].contains(c)),
            "Supply up to eight distinct, nonempty choices of at most 80 bytes each."
        );
        // SAFETY: the handler only stores to a lock-free atomic flag.
        unsafe {
            libc::signal(libc::SIGINT, interrupt as *const () as libc::sighandler_t);
            libc::signal(libc::SIGTERM, interrupt as *const () as libc::sighandler_t);
        }
        let created = client
            .question(
                json!({"kind":"ask","message":self.message,"source":self.source,
            "choices":choices,"timeout":self.timeout}),
            )
            .context("Could not ask. Check the question and use Cheers server 3.4 or newer.")?;
        ensure!(created.state == "pending", "Expected a new question.");
        let id = created.id;
        eprintln!("Question {id}");
        let deadline = Instant::now() + Duration::from_secs(self.timeout.into());
        let mut warned = false;
        loop {
            std::thread::sleep(
                Duration::from_millis(750).min(deadline.saturating_duration_since(Instant::now())),
            );
            if STOP.load(Ordering::Relaxed) {
                let _ = submit(client, id, None);
                std::process::exit(2);
            }
            match client.question(json!({"kind":"status","id":id})) {
                Ok(result) => match result.state.as_str() {
                    "answered" => {
                        let answer = result.answer.context("Missing answer.")?;
                        ensure!(
                            !answer.trim().is_empty()
                                && answer.len() <= 4096
                                && !answer.contains(char::is_control)
                                && (choices.is_empty() || choices.contains(&answer.as_str())),
                            "Invalid answer."
                        );
                        println!("{answer}");
                        return Ok(());
                    }
                    "expired" => break,
                    "removed" | "cancelled" => {
                        eprintln!("Question {}.", result.state);
                        std::process::exit(2)
                    }
                    "pending" => (),
                    _ => anyhow::bail!("Unknown question state."),
                },
                Err(err) => {
                    if !warned {
                        eprintln!("Waiting to reconnect. {err}");
                        warned = true;
                    }
                }
            }
            if Instant::now() >= deadline {
                break;
            }
        }
        eprintln!("Question timed out.");
        std::process::exit(3);
    }
}
