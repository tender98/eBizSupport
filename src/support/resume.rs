//! Meeting again after the connection was lost, without a new code.
//!
//! Both sides keep a [`Ticket`] from the first handshake in memory until the support ends. They
//! meet at a relay slot that only they know, and run the handshake again with the secret of the
//! ticket. That secret cannot be guessed, unlike the code, so it may be used more than once.

#[cfg(any(feature = "support", test))]
use super::handshake::Failure;
use super::{handshake, join_relay};
#[cfg(any(not(feature = "support"), test))]
use hbb_common::timeout;
use hbb_common::{
    log,
    sodiumoxide::crypto::auth::hmacsha256::Tag,
    tokio::time::{sleep, Duration, Instant},
    Stream,
};

/// How long both sides try to meet again.
pub const LIMIT: Duration = Duration::from_secs(10 * 60);
/// The relay server drops a lonely client earlier. This only covers a server that vanished.
pub const SLOT_TIMEOUT_MS: u64 = 45_000;
/// After this time the relay server has certainly dropped a lonely client.
const SLOT_LIFETIME: Duration = Duration::from_secs(31);
pub const RETRY_DELAY: Duration = Duration::from_secs(1);
const SLOT_PREFIX: &str = "ebizsupport-r";
/// Characters of the slot after the prefix. 128 bits are enough to be unique and unknown.
const SLOT_LEN: usize = 32;

/// What proves that somebody took part in the support before. Never logged.
#[derive(Clone)]
pub struct Ticket {
    secret: String,
    slot: String,
}

impl Ticket {
    pub fn new(secret: &Tag, slot: &Tag) -> Self {
        Self {
            secret: to_hex(secret),
            slot: format!("{SLOT_PREFIX}{}", &to_hex(slot)[..SLOT_LEN]),
        }
    }
}

fn to_hex(tag: &Tag) -> String {
    tag.0.iter().map(|byte| format!("{byte:02x}")).collect()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Side {
    #[cfg(any(feature = "support", test))]
    Guest,
}

/// Waits for the other side once. An error is the time to wait before the next attempt.
pub async fn meet(relay_server: &str, ticket: &Ticket, side: Side) -> Result<Stream, Duration> {
    let mut stream = match join_relay(relay_server, ticket.slot.clone()).await {
        Ok(stream) => stream,
        Err(err) => {
            log::warn!("One-time support: failed to reach the relay server, {err}");
            return Err(RETRY_DELAY);
        }
    };
    let joined = Instant::now();
    let is_alone = match side {
        #[cfg(any(feature = "support", test))]
        Side::Guest => {
            match handshake::run_as_guest(&mut stream, &ticket.secret, SLOT_TIMEOUT_MS).await {
                Ok(_) => return Ok(stream),
                Err(failure) => failure == Failure::NotFound,
            }
        }
    };
    Err(if is_alone {
        // If the network changed, the relay server does not know yet that this attempt is over.
        // Joining again too early would pair us with ourselves, from two different addresses.
        SLOT_LIFETIME
            .saturating_sub(joined.elapsed())
            .max(RETRY_DELAY)
    } else {
        RETRY_DELAY
    })
}

/// Tries until both sides have met. The caller limits the time.
#[cfg(any(feature = "support", test))]
pub async fn resume_as_guest(relay_server: &str, ticket: &Ticket) -> Stream {
    loop {
        match meet(relay_server, ticket, Side::Guest).await {
            Ok(stream) => return stream,
            Err(delay) => sleep(delay).await,
        }
    }
}

