//! The connection of our Windows session to a screen, for `crate::server::rdp_handover`.

use super::{
    get_current_process_session_id, get_current_session_id, installer_shell::get_system_executable,
    is_session_locked_flag, is_session_prelogin, lock_screen, ResultType,
};
use hbb_common::{anyhow::anyhow, bail};
use std::{
    io,
    os::windows::process::CommandExt,
    process::Command,
    time::{Duration, Instant},
};
use winapi::{
    shared::minwindef::{BOOL, DWORD, FALSE},
    um::winbase::CREATE_NO_WINDOW,
};

const TSCON: &str = "tscon.exe";
const TSCON_TIMEOUT: Duration = Duration::from_secs(5);
/// Shorter than the time the portable service has left when it is told to exit.
const LOCK_TIMEOUT: Duration = Duration::from_millis(1500);
const WAIT_INTERVAL: Duration = Duration::from_millis(100);

/// What the session is shown on.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionLink {
    /// A remote desktop client.
    Remote,
    /// The screen of the computer itself.
    Local,
    /// Nothing. There is nothing to capture, and no input is accepted.
    Disconnected,
    /// It cannot be read, or the session is just changing.
    Unknown,
}

extern "C" {
    fn get_session_link(session_id: DWORD) -> i32;
    fn disconnect_session(session_id: DWORD) -> BOOL;
}

fn current_session_id() -> ResultType<u32> {
    get_current_process_session_id().ok_or_else(|| anyhow!("Failed to get the session id"))
}

/// Returns what the session of this process is shown on.
pub fn current_session_link() -> SessionLink {
    // Same values as in windows.cc.
    const LINK_DISCONNECTED: i32 = 1;
    const LINK_LOCAL: i32 = 2;
    const LINK_REMOTE: i32 = 3;
    let Ok(session_id) = current_session_id() else {
        return SessionLink::Unknown;
    };
    match unsafe { get_session_link(session_id) } {
        LINK_DISCONNECTED => SessionLink::Disconnected,
        LINK_LOCAL => SessionLink::Local,
        LINK_REMOTE => SessionLink::Remote,
        _ => SessionLink::Unknown,
    }
}

/// Whether nobody is signed in at the computer itself. False if that cannot be read.
pub fn is_console_free() -> bool {
    let console = get_current_session_id(false);
    console != u32::MAX && is_session_prelogin(console) == Some(true)
}

/// Shows the session of this process on the computer itself. It stays unlocked.
/// Needs the rights of SYSTEM.
pub fn move_current_session_to_console() -> ResultType<()> {
    let mut tscon = Command::new(get_system_executable(TSCON)?)
        .arg(current_session_id()?.to_string())
        .arg("/dest:console")
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()?;
    let started = Instant::now();
    loop {
        if let Some(status) = tscon.try_wait()? {
            if !status.success() {
                bail!("{TSCON} failed: {status}");
            }
            return Ok(());
        }
        if started.elapsed() > TSCON_TIMEOUT {
            tscon.kill()?;
            tscon.wait()?;
            bail!("{TSCON} did not finish in time");
        }
        std::thread::sleep(WAIT_INTERVAL);
    }
}

/// Locks the session of this process. Disconnects it if Windows does not lock it, which asks for
/// the password as well.
pub fn lock_current_session() -> ResultType<()> {
    let session_id = current_session_id()?;
    lock_screen();
    // Windows locks asynchronously and reports nothing when it fails.
    let started = Instant::now();
    while started.elapsed() < LOCK_TIMEOUT {
        if is_session_locked_flag(session_id) == Some(true) {
            return Ok(());
        }
        std::thread::sleep(WAIT_INTERVAL);
    }
    if unsafe { disconnect_session(session_id) } == FALSE {
        return Err(io::Error::last_os_error().into());
    }
    Ok(())
}
