//! The supported computer's side (eBizSupport): no registration, no listening, one connection.

use super::{
    code::Code,
    handshake::{self, Failure},
    join_relay, relay_server,
    resume::{self, Ticket},
    RUNTIME,
};
use crate::{
    server::{ConnectionMeta, ServerPtr},
    ui_cm_interface::{self, Client, ConnectionManager, InvokeUiCM},
};
use base::message_proto::{Message, Misc};
use hbb_common::{
    allow_err,
    config::Config,
    lazy_static, log,
    tokio::{self, task::JoinHandle},
    Stream,
};
use serde_derive::Serialize;
use std::{
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};

/// Time for the last message to reach the agent.
const FAREWELL_DELAY: Duration = Duration::from_secs(1);
/// The words keep the agent's side from trying to reconnect, see `check_if_retry`.
const FAREWELL: &str = "Closed manually by the peer";

#[derive(Clone, Copy, Default, PartialEq, Eq, Debug, Serialize)]
#[serde(rename_all = "snake_case")]
enum Status {
    /// Waits for a code. There is no connection to any server.
    #[default]
    Idle,
    Connecting,
    Controlled,
    /// The connection was lost. The agent may come back without a new code.
    Reconnecting,
    Ended,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug, Serialize)]
#[serde(rename_all = "snake_case")]
enum Error {
    Network,
    NotFound,
    Mismatch,
}

impl From<Failure> for Error {
    fn from(failure: Failure) -> Self {
        match failure {
            Failure::NotFound => Self::NotFound,
            Failure::Mismatch => Self::Mismatch,
        }
    }
}

#[derive(Default)]
struct State {
    status: Status,
    error: Option<Error>,
    controlled_since: Option<Instant>,
    connection_id: Option<i32>,
    task: Option<JoinHandle<()>>,
}

#[derive(Serialize)]
struct StateView {
    status: Status,
    error: Option<Error>,
    seconds: u64,
    /// For the UI to ask for the service, which it does only when the person agrees.
    connection_id: Option<i32>,
    /// Closing the remote desktop would stop the support, see `needs_service`.
    ends_with_remote_desktop: bool,
}

lazy_static::lazy_static! {
    static ref STATE: Mutex<State> = Default::default();
    static ref SERVER: ServerPtr = crate::server::new();
}

/// Prepares this process for being controlled. Does not connect to anything.
pub fn init() {
    crate::server::input_service::fix_key_down_timeout_loop();
    allow_err!(crate::trusted_devices::initialize());
    #[cfg(windows)]
    crate::platform::try_kill_broker();
    crate::server::check_zombie();
    // Blocks as long as the program runs.
    ui_cm_interface::start_ipc(ConnectionManager { ui_handler: Ui });
}

/// Connects to the agent who gave out `code`.
pub fn connect(code: &str) {
    let mut state = STATE.lock().unwrap();
    if matches!(
        state.status,
        Status::Connecting | Status::Controlled | Status::Reconnecting
    ) {
        return;
    }
    *state = State::default();
    let Some(code) = Code::parse(code) else {
        state.error = Some(Error::NotFound);
        return;
    };
    state.status = Status::Connecting;
    state.task = Some(RUNTIME.spawn(run(code)));
}

/// Ends the support, or cancels connecting.
pub fn close() {
    let mut state = STATE.lock().unwrap();
    match (state.status, state.connection_id) {
        // Tells the agent. `run` returns after that.
        (Status::Controlled, Some(id)) => ui_cm_interface::close(id),
        (Status::Connecting, _) => {
            if let Some(task) = state.task.take() {
                task.abort();
            }
            *state = State::default();
        }
        // `resume` tells the agent if they still meet.
        (Status::Reconnecting, _) => *state = ended(),
        _ => {}
    }
}

/// Whether the support goes on, although the agent may not be connected right now.
#[cfg(all(windows, feature = "support"))]
pub fn is_supported() -> bool {
    is_going_on(STATE.lock().unwrap().status)
}

#[cfg(any(all(windows, feature = "support"), test))]
fn is_going_on(status: Status) -> bool {
    matches!(status, Status::Controlled | Status::Reconnecting)
}

/// The current state as JSON, for the UI.
pub fn state() -> String {
    let state = STATE.lock().unwrap();
    serde_json::to_string(&StateView {
        status: state.status,
        error: state.error,
        seconds: state.controlled_since.map_or(0, |t| t.elapsed().as_secs()),
        connection_id: state.connection_id,
        ends_with_remote_desktop: state.status == Status::Controlled && needs_service(),
    })
    .unwrap_or_default()
}

/// Whether the person uses this computer by remote desktop, and the service that keeps the support
/// going without it does not run, see `crate::server::rdp_handover`.
#[cfg(all(windows, feature = "support"))]
fn needs_service() -> bool {
    use crate::platform::windows::{current_session_link, SessionLink};

    is_service_needed(
        current_session_link() == SessionLink::Remote,
        crate::portable_service::client::running(),
    )
}

#[cfg(not(all(windows, feature = "support")))]
fn needs_service() -> bool {
    false
}

#[cfg(any(all(windows, feature = "support"), test))]
fn is_service_needed(is_remote_desktop: bool, is_service_running: bool) -> bool {
    is_remote_desktop && !is_service_running
}

async fn run(code: Code) {
    let result = match join_relay(&relay_server(), code.slot()).await {
        Ok(mut stream) => {
            handshake::run_as_guest(&mut stream, code.as_str(), handshake::STEP_TIMEOUT_MS)
                .await
                .map(|ticket| (stream, ticket))
                .map_err(Error::from)
        }
        Err(err) => {
            log::warn!("Failed to reach the relay server: {err}");
            Err(Error::Network)
        }
    };
    match result {
        Ok((stream, ticket)) => {
            support(stream, ticket).await;
            log::info!("One-time support ended");
        }
        Err(err) => {
            log::warn!("One-time support failed: {err:?}");
            set_state(failed(err));
        }
    }
}

/// Lets the agent control this computer until one of the two ends it, and waits for the agent when
/// the connection is lost.
async fn support(mut stream: Stream, ticket: Ticket) {
    let mut give_up = tokio::time::Instant::now();
    loop {
        let is_lost = serve(stream).await;
        {
            let mut state = STATE.lock().unwrap();
            if state.controlled_since.is_none() {
                *state = failed(Error::Network);
                return;
            }
            if !is_lost {
                *state = ended();
                return;
            }
            // Otherwise it was lost again before the agent was back in control.
            if state.status == Status::Controlled {
                log::info!("One-time support: connection lost");
                give_up = tokio::time::Instant::now() + resume::LIMIT;
                state.status = Status::Reconnecting;
            }
            state.connection_id = None;
        }
        let relay = relay_server();
        let resumed = resume::resume_as_guest(&relay, &ticket);
        let Ok(resumed) = tokio::time::timeout_at(give_up, resumed).await else {
            set_state(ended());
            return;
        };
        log::info!("One-time support: agent is back");
        stream = resumed;
        if STATE.lock().unwrap().status == Status::Ended {
            say_farewell(&mut stream).await;
            return;
        }
    }
}

/// Tells an agent who came back that the person has ended the support meanwhile.
async fn say_farewell(stream: &mut Stream) {
    let mut misc = Misc::new();
    misc.set_close_reason(FAREWELL.to_owned());
    let mut msg = Message::new();
    msg.set_misc(misc);
    allow_err!(stream.send(&msg).await);
    tokio::time::sleep(FAREWELL_DELAY).await;
}

fn ended() -> State {
    State {
        status: Status::Ended,
        ..Default::default()
    }
}

fn failed(error: Error) -> State {
    State {
        error: Some(error),
        ..Default::default()
    }
}

fn set_state(state: State) {
    *STATE.lock().unwrap() = state;
}

/// Returns whether the connection was lost, rather than ended by one of the two.
async fn serve(stream: Stream) -> bool {
    let is_lost = Arc::new(AtomicBool::new(false));
    let meta = ConnectionMeta {
        one_time_support: true,
        is_lost: is_lost.clone(),
        ..Default::default()
    };
    // The agent's address is not known here, and nothing depends on it.
    let addr = Config::get_any_listen_addr(true);
    // The stream is already encrypted, so the usual key exchange is skipped.
    allow_err!(
        crate::server::create_tcp_connection(SERVER.clone(), stream, addr, false, meta).await
    );
    is_lost.load(Ordering::SeqCst)
}

/// Replaces the connection manager window: this program only shows who is in control.
#[derive(Clone)]
struct Ui;

impl InvokeUiCM for Ui {
    fn add_connection(&self, client: &Client) {
        if !client.authorized {
            return;
        }
        let mut state = STATE.lock().unwrap();
        state.status = Status::Controlled;
        // Counts from the start of the support, also after a lost connection.
        state.controlled_since.get_or_insert_with(Instant::now);
        state.connection_id = Some(client.id);
    }

    // `run` notices the end of the connection.
    fn remove_connection(&self, _id: i32, _close: bool) {}
    fn new_message(&self, _id: i32, _text: String) {}
    fn change_theme(&self, _dark: String) {}
    fn change_language(&self) {}
    fn show_elevation(&self, _show: bool) {}
    fn update_voice_call_state(&self, _client: &Client) {}
    fn file_transfer_log(&self, _action: &str, _log: &str) {}
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_incomplete_code_never_connects() {
        connect("1234");
        let state = STATE.lock().unwrap();
        assert_eq!(state.status, Status::Idle);
        assert_eq!(state.error, Some(Error::NotFound));
        assert!(state.task.is_none());
    }

    #[test]
    fn the_service_is_needed_only_by_remote_desktop() {
        assert!(is_service_needed(true, false));
        assert!(!is_service_needed(true, true));
        assert!(!is_service_needed(false, false));
    }

    #[test]
    fn the_support_goes_on_while_waiting_for_the_agent() {
        assert!(is_going_on(Status::Controlled));
        assert!(is_going_on(Status::Reconnecting));
        assert!(!is_going_on(Status::Ended));
        assert!(!is_going_on(Status::Idle));
    }

    #[test]
    fn the_agent_does_not_reconnect_after_the_farewell() {
        assert!(!crate::client::check_if_retry(
            "error",
            "Connection Error",
            FAREWELL,
            false
        ));
    }

    #[test]
    fn nothing_warns_about_the_remote_desktop_without_a_connection() {
        let state: serde_json::Value = serde_json::from_str(&state()).unwrap();
        assert_eq!(state["ends_with_remote_desktop"], false);
        assert!(state["connection_id"].is_null());
    }
}
