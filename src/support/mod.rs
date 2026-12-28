//! One-time remote support without registering the supported computer at the ID server.
//!
//! The host (support agent) shows a code, the guest (eBizSupport) types it in. Both
//! derive the same relay slot from the code and meet at the relay server. A password
//! authenticated key exchange then proves to each side that the other one knows the whole code
//! and yields the end-to-end key, so neither the relay server nor a third party can join in.

mod code;
#[cfg(any(feature = "support", test))]
pub mod guest;
mod handshake;
mod resume;

use hbb_common::{
    config::CONNECT_TIMEOUT,
    lazy_static,
    rendezvous_proto::{RendezvousMessage, RequestRelay},
    socket_client::connect_tcp,
    tokio::runtime::Runtime,
    ResultType, Stream,
};

lazy_static::lazy_static! {
    /// Outlives a single task: a connection stops working when the runtime that created it ends.
    static ref RUNTIME: Runtime = Runtime::new().expect("Failed to create the support runtime");
}

fn relay_server() -> String {
    use crate::branding::{RELAY_PORT, RENDEZVOUS_SERVER};
    format!("{RENDEZVOUS_SERVER}:{RELAY_PORT}")
}

/// Joins the relay `slot`. The relay server connects the first two clients that ask for the same
/// one, and drops a client that stays alone for about 30 seconds.
async fn join_relay(relay_server: &str, slot: String) -> ResultType<Stream> {
    let mut stream = connect_tcp(relay_server.to_owned(), CONNECT_TIMEOUT).await?;
    let mut msg = RendezvousMessage::new();
    msg.set_request_relay(RequestRelay {
        licence_key: crate::branding::RS_PUB_KEY.to_owned(),
        uuid: slot,
        ..Default::default()
    });
    stream.send(&msg).await?;
    Ok(stream)
}

async fn send_frame(stream: &mut Stream, data: Vec<u8>) -> ResultType<()> {
    stream.send_raw(data).await
}

