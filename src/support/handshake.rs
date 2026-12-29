//! Mutual authentication with the one-time code (SPAKE2), and the encryption key from it.
//!
//! 1. guest -> host: SPAKE2 message
//! 2. host -> guest: SPAKE2 message, proof
//! 3. guest -> host: proof
//!
//! Each side learns only whether the other one used the same code. Recorded traffic does not
//! allow testing codes afterwards. A wrong guess ends the exchange, and the host drops the code
//! after a few of them.
//!
//! After a lost connection, the secret of a [`Ticket`] takes the place of the code.

use super::{resume::Ticket, send_frame};
use hbb_common::{
    anyhow::anyhow,
    bytes::BytesMut,
    sodiumoxide::crypto::{
        auth::hmacsha256::{self, Tag},
        secretbox,
    },
    tcp::{KxTranscript, KX_VERSION_LATEST},
    timeout, ResultType, Stream,
};
use spake2::{Ed25519Group, Identity, Password, Spake2};

const HOST_ID: &[u8] = b"ebizsupport host v1";
const GUEST_ID: &[u8] = b"ebizsupport guest v1";
const SESSION_CONTEXT: &[u8] = b"ebizsupport session v1";
const RESUME_SECRET_CONTEXT: &[u8] = b"ebizsupport resume secret v1";
const RESUME_SLOT_CONTEXT: &[u8] = b"ebizsupport resume slot v1";
/// One byte for the side, then the group element.
const PAKE_MSG_LEN: usize = 33;
/// How long the other side may take for one step. Both are programs, nobody types here.
pub const STEP_TIMEOUT_MS: u64 = 10_000;

/// Why the guest could not connect.
#[derive(Debug, PartialEq, Eq)]
pub enum Failure {
    /// Nobody waits for this code.
    NotFound,
    /// The other side used another code.
    Mismatch,
}

type Pake = Spake2<Ed25519Group>;

struct Keys {
    host_proof: Tag,
    guest_proof: Tag,
    session: secretbox::Key,
    ticket: Ticket,
}

fn derive_keys(shared: &[u8], guest_msg: &[u8], host_msg: &[u8]) -> ResultType<Keys> {
    let key = hmacsha256::Key::from_slice(shared).ok_or(anyhow!("unexpected key length"))?;
    let derive = |context: &[u8]| {
        let mut input = context.to_vec();
        input.extend_from_slice(guest_msg);
        input.extend_from_slice(host_msg);
        hmacsha256::authenticate(&input, &key)
    };
    Ok(Keys {
        host_proof: derive(HOST_ID),
        guest_proof: derive(GUEST_ID),
        session: secretbox::Key(derive(SESSION_CONTEXT).0),
        ticket: Ticket::new(
            &derive(RESUME_SECRET_CONTEXT),
            &derive(RESUME_SLOT_CONTEXT),
        ),
    })
}

/// Comparing [`Tag`]s takes the same time wherever they differ.
fn is_proof(received: &[u8], expected: &Tag) -> bool {
    Tag::from_slice(received).map_or(false, |tag| tag == *expected)
}

fn encrypt(
    stream: &mut Stream,
    keys: Keys,
    is_host: bool,
    guest_msg: &[u8],
    host_msg: &[u8],
) -> ResultType<Ticket> {
    stream.set_negotiated_key(
        keys.session,
        is_host,
        &KxTranscript {
            initiator_pk: &host_msg[1..],
            responder_pk: &guest_msg[1..],
            advertised: KX_VERSION_LATEST,
            picked: KX_VERSION_LATEST,
        },
    )?;
    Ok(keys.ticket)
}

async fn receive(stream: &mut Stream, timeout_ms: u64) -> Option<BytesMut> {
    timeout(timeout_ms, stream.next()).await.ok()??.ok()
}

/// Runs the guest's side. On success the stream is encrypted. `secret` is the code or the secret of
/// a ticket, and the host may take `host_timeout_ms` to appear.
pub async fn run_as_guest(
    stream: &mut Stream,
    secret: &str,
    host_timeout_ms: u64,
) -> Result<Ticket, Failure> {
    let (pake, guest_msg) = Pake::start_b(
        &Password::new(secret),
        &Identity::new(HOST_ID),
        &Identity::new(GUEST_ID),
    );
    send_frame(stream, guest_msg.clone())
        .await
        .map_err(|_| Failure::NotFound)?;
    let reply = receive(stream, host_timeout_ms)
        .await
        .ok_or(Failure::NotFound)?;
    if reply.len() <= PAKE_MSG_LEN {
        return Err(Failure::Mismatch);
    }
    let (host_msg, proof) = reply.split_at(PAKE_MSG_LEN);
    let shared = pake.finish(host_msg).map_err(|_| Failure::Mismatch)?;
    let keys = derive_keys(&shared, &guest_msg, host_msg).map_err(|_| Failure::Mismatch)?;
    if !is_proof(proof, &keys.host_proof) {
        return Err(Failure::Mismatch);
    }
    send_frame(stream, keys.guest_proof.0.to_vec())
        .await
        .map_err(|_| Failure::Mismatch)?;
    encrypt(stream, keys, false, &guest_msg, host_msg).map_err(|_| Failure::Mismatch)
}

