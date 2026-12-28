//! Keeps the support going when the supported person closes their remote desktop connection.
//!
//! Windows then takes the screen and the input away from the session that eBizSupport runs in. The
//! portable service, which runs as SYSTEM, shows the session on the computer itself instead. As
//! that leaves it unlocked, the session is locked when the support ends.

use crate::platform::windows::{
    current_session_link, is_console_free, lock_current_session, move_current_session_to_console,
    SessionLink,
};
use hbb_common::log;
use std::{
    sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
    time::{Duration, Instant},
};

const POLL_INTERVAL: Duration = Duration::from_millis(500);
/// How long a session has to stay in a state to be believed. It is also disconnected for a moment
/// when it changes to another client, and may look local for a moment when it is disconnected.
const SETTLE_TIME: Duration = Duration::from_millis(1500);
const RETRY_INTERVAL: Duration = Duration::from_secs(3);
const MAX_ATTEMPTS: u32 = 5;
const IN_USE_LOG_INTERVAL: Duration = Duration::from_secs(60);

/// How long displays may be missing while the session changes its screen.
const DISPLAY_RETURN_TIMEOUT: Duration = Duration::from_secs(10);
/// Room for the frames of the computer's own screen, which can be larger than the remote desktop.
pub const MIN_FRAME_PIXELS: usize = 5120 * 2880;

static AGENT_COUNT: AtomicUsize = AtomicUsize::new(0);
static DETACHED: AtomicBool = AtomicBool::new(false);
static SCREEN_GENERATION: AtomicU64 = AtomicU64::new(0);

/// Sets how many agents control this computer.
pub fn set_agent_count(count: usize) {
    AGENT_COUNT.store(count, Ordering::SeqCst);
}

/// Whether the session has no screen, as last seen by [`watch`].
pub fn is_detached() -> bool {
    DETACHED.load(Ordering::SeqCst)
}

/// Changes whenever the session got another screen, so a capturer must be created again.
pub fn screen_generation() -> u64 {
    SCREEN_GENERATION.load(Ordering::SeqCst)
}

/// Waits for displays that are missing because the remote desktop was just closed.
#[derive(Default)]
pub struct DisplayWait {
    missing_since: Option<Instant>,
}

impl DisplayWait {
    /// Whether to look again later. False if the display is there, or did not return in time.
    pub fn should_wait(&mut self, is_found: bool, now: Instant) -> bool {
        if is_found {
            self.missing_since = None;
            return false;
        }
        let since = *self.missing_since.get_or_insert(now);
        now.duration_since(since) < DISPLAY_RETURN_TIMEOUT
    }
}

#[derive(Debug, PartialEq, Eq)]
enum Action {
    None,
    Move,
    Lock,
}

/// Decides when to move and to lock the session.
#[derive(Default)]
struct Handover {
    was_remote: bool,
    local_since: Option<Instant>,
    detached_since: Option<Instant>,
    attempts: u32,
    last_attempt: Option<Instant>,
    /// We showed the session on the computer itself, so we have to lock it.
    moved: bool,
}

impl Handover {
    fn update(
        &mut self,
        link: SessionLink,
        supported: bool,
        console_free: bool,
        now: Instant,
    ) -> Action {
        match link {
            SessionLink::Unknown => Action::None,
            SessionLink::Remote => {
                *self = Self {
                    was_remote: true,
                    ..Default::default()
                };
                Action::None
            }
            SessionLink::Local => {
                self.on_local(now);
                if supported {
                    Action::None
                } else {
                    self.finish(link)
                }
            }
            SessionLink::Disconnected => {
                // Whoever shows it on the computer again has to sign in.
                self.moved = false;
                self.local_since = None;
                self.on_disconnected(supported, console_free, now)
            }
        }
    }

    fn on_local(&mut self, now: Instant) {
        self.moved |= self.attempts > 0;
        self.detached_since = None;
        let since = *self.local_since.get_or_insert(now);
        if now.duration_since(since) >= SETTLE_TIME {
            // Now used at the computer itself, so it is not ours to move any more.
            *self = Self {
                local_since: Some(since),
                moved: self.moved,
                ..Default::default()
            };
        }
    }

    fn on_disconnected(&mut self, supported: bool, console_free: bool, now: Instant) -> Action {
        let since = *self.detached_since.get_or_insert(now);
        let settled = now.duration_since(since) >= SETTLE_TIME;
        let may_retry = self
            .last_attempt
            .map_or(true, |last| now.duration_since(last) >= RETRY_INTERVAL);
        if !self.was_remote
            || !supported
            || !console_free
            || !settled
            || !may_retry
            || self.attempts >= MAX_ATTEMPTS
        {
            return Action::None;
        }
        self.attempts += 1;
        self.last_attempt = Some(now);
        Action::Move
    }

    /// The support has ended.
    fn finish(&mut self, link: SessionLink) -> Action {
        let moved = self.moved || self.attempts > 0;
        // Unknown may still be the computer's own screen. Rather lock once too often.
        if !moved || !matches!(link, SessionLink::Local | SessionLink::Unknown) {
            return Action::None;
        }
        *self = Default::default();
        Action::Lock
    }
}

/// Watches the session until `stopped` returns true, and locks it then if it was moved.
pub fn watch(stopped: impl Fn() -> bool) {
    let mut handover = Handover::default();
    let mut last_link = SessionLink::Unknown;
    loop {
        let stop = stopped();
        let link = current_session_link();
        if link != SessionLink::Unknown && link != last_link {
            log::info!("Session link changed: {last_link:?} -> {link:?}");
            DETACHED.store(link == SessionLink::Disconnected, Ordering::SeqCst);
            if last_link != SessionLink::Unknown {
                SCREEN_GENERATION.fetch_add(1, Ordering::SeqCst);
            }
            last_link = link;
        }
        let action = if stop {
            handover.finish(link)
        } else {
            let supported = AGENT_COUNT.load(Ordering::SeqCst) > 0;
            let console_free = link == SessionLink::Disconnected && is_console_free();
            if link == SessionLink::Disconnected && supported && !console_free {
                hbb_common::throttled_log!(
                    IN_USE_LOG_INTERVAL,
                    warn,
                    "The session has no screen, but someone else may use the computer"
                );
            }
            handover.update(link, supported, console_free, Instant::now())
        };
        match action {
            Action::None => {}
            Action::Move => match move_current_session_to_console() {
                Ok(()) => log::info!("Remote desktop closed, moved the session to the console"),
                Err(err) => log::error!("Failed to move the session to the console: {err}"),
            },
            Action::Lock => match lock_current_session() {
                Ok(()) => log::info!("Support ended, locked the session"),
                Err(err) => log::error!("Failed to lock the session: {err}"),
            },
        }
        if stop {
            break;
        }
        std::thread::sleep(POLL_INTERVAL);
    }
}

#[cfg(test)]
mod tests {
    use super::{SessionLink::*, *};

    #[test]
    fn waits_for_a_display_that_is_missing_for_a_while() {
        let start = Instant::now();
        let mut wait = DisplayWait::default();
        assert!(!wait.should_wait(true, start));
        assert!(wait.should_wait(false, start));
        assert!(!wait.should_wait(false, start + DISPLAY_RETURN_TIMEOUT));
        // The time counts anew after the display was back.
        assert!(!wait.should_wait(true, start + DISPLAY_RETURN_TIMEOUT));
        assert!(wait.should_wait(false, start + DISPLAY_RETURN_TIMEOUT));
    }

    /// A handover whose remote desktop was closed long enough ago to act.
    fn closed_remote_desktop(start: Instant) -> Handover {
        let mut handover = Handover::default();
        assert_eq!(handover.update(Remote, true, false, start), Action::None);
        assert_eq!(
            handover.update(Disconnected, true, true, start),
            Action::None
        );
        handover
    }

    #[test]
    fn moves_after_the_remote_desktop_is_closed_and_locks_at_the_end() {
        let start = Instant::now();
        let now = start + SETTLE_TIME;
        let mut handover = closed_remote_desktop(start);
        assert_eq!(handover.update(Disconnected, true, true, now), Action::Move);
        assert_eq!(handover.update(Local, true, false, now), Action::None);
        assert_eq!(handover.update(Local, false, false, now), Action::Lock);
        assert_eq!(handover.update(Local, false, false, now), Action::None);
        assert_eq!(handover.finish(Local), Action::None);
    }

    /// Seen in the log of a test: Remote -> Local -> Disconnected, half a second each.
    #[test]
    fn moves_although_the_session_looked_local_for_a_moment() {
        let start = Instant::now();
        let mut handover = Handover::default();
        assert_eq!(handover.update(Remote, true, false, start), Action::None);
        assert_eq!(handover.update(Local, true, false, start), Action::None);
        let closed = start + POLL_INTERVAL;
        assert_eq!(
            handover.update(Disconnected, true, true, closed),
            Action::None
        );
        let now = closed + SETTLE_TIME;
        assert_eq!(handover.update(Disconnected, true, true, now), Action::Move);
        assert_eq!(handover.update(Local, true, false, now), Action::None);
        assert_eq!(handover.update(Local, false, false, now), Action::Lock);
    }

    #[test]
    fn neither_moves_nor_locks_a_session_that_is_used_at_the_computer_again() {
        let start = Instant::now();
        let mut handover = Handover::default();
        assert_eq!(handover.update(Remote, true, false, start), Action::None);
        assert_eq!(handover.update(Local, true, false, start), Action::None);
        let settled = start + SETTLE_TIME;
        assert_eq!(handover.update(Local, true, false, settled), Action::None);
        for now in [settled, settled + SETTLE_TIME] {
            assert_eq!(handover.update(Disconnected, true, true, now), Action::None);
        }
        assert_eq!(handover.finish(Local), Action::None);
    }

    #[test]
    fn looking_local_for_a_moment_does_not_allow_more_attempts() {
        let start = Instant::now();
        let mut handover = closed_remote_desktop(start);
        let mut moves = 0;
        let mut now = start;
        for _ in 0..MAX_ATTEMPTS * 2 {
            now += RETRY_INTERVAL;
            handover.update(Disconnected, true, true, now);
            now += SETTLE_TIME;
            if handover.update(Disconnected, true, true, now) == Action::Move {
                moves += 1;
            }
            handover.update(Local, true, false, now);
        }
        assert!(moves <= MAX_ATTEMPTS);
    }

    #[test]
    fn locks_when_the_program_ends() {
        let start = Instant::now();
        let now = start + SETTLE_TIME;
        let mut handover = closed_remote_desktop(start);
        assert_eq!(handover.update(Disconnected, true, true, now), Action::Move);
        assert_eq!(handover.finish(Local), Action::Lock);
    }

    #[test]
    fn does_not_move_without_an_agent_or_when_the_console_is_in_use() {
        let start = Instant::now();
        let now = start + SETTLE_TIME;
        let mut handover = closed_remote_desktop(start);
        assert_eq!(
            handover.update(Disconnected, false, true, now),
            Action::None
        );
        assert_eq!(
            handover.update(Disconnected, true, false, now),
            Action::None
        );
        assert_eq!(handover.update(Disconnected, true, true, now), Action::Move);
    }

    #[test]
    fn never_moves_or_locks_a_session_that_was_always_local() {
        let start = Instant::now();
        let later = start + SETTLE_TIME;
        let mut handover = Handover::default();
        assert_eq!(handover.update(Local, true, false, start), Action::None);
        assert_eq!(
            handover.update(Disconnected, true, true, start),
            Action::None
        );
        assert_eq!(
            handover.update(Disconnected, true, true, later),
            Action::None
        );
        assert_eq!(handover.update(Local, false, false, later), Action::None);
        assert_eq!(handover.finish(Local), Action::None);
    }

    #[test]
    fn does_not_lock_after_the_person_returned_with_remote_desktop() {
        let start = Instant::now();
        let now = start + SETTLE_TIME;
        let mut handover = closed_remote_desktop(start);
        assert_eq!(handover.update(Disconnected, true, true, now), Action::Move);
        assert_eq!(handover.update(Local, true, false, now), Action::None);
        assert_eq!(handover.update(Remote, true, false, now), Action::None);
        assert_eq!(handover.finish(Remote), Action::None);
    }

    #[test]
    fn retries_only_a_few_times() {
        let start = Instant::now();
        let mut handover = closed_remote_desktop(start);
        let moves = (0..MAX_ATTEMPTS * 2)
            .map(|i| start + SETTLE_TIME + RETRY_INTERVAL * i)
            .filter(|now| handover.update(Disconnected, true, true, *now) == Action::Move)
            .count();
        assert_eq!(moves, MAX_ATTEMPTS as usize);
    }
}
