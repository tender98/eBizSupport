//! Defaults of our programs: the name and the self-hosted server it connects to.
//!
//! Everything specific to this client is kept here, so merging upstream stays simple.

use hbb_common::config;

/// Name shown to the user. Also names the install folder, the service and the config folder, so
/// it may only contain ASCII letters, digits, `-` and `_`.
#[cfg(feature = "support")]
pub const APP_NAME: &str = "eBizSupport";


/// The relay server where eBizSupport meets the agent. It is not part of the source: the build
/// script takes it from `-Server`, see `README.md`.
#[cfg(feature = "support")]
pub const RENDEZVOUS_SERVER: &str = set_by_build(option_env!("EBIZ_SUPPORT_SERVER"));

/// Content of that server's `id_ed25519.pub`, from `-PublicKey`. Never use the private key.
#[cfg(feature = "support")]
pub const RS_PUB_KEY: &str = set_by_build(option_env!("EBIZ_SUPPORT_KEY"));

/// Port of that server, from `-Port`.
#[cfg(feature = "support")]
pub const RELAY_PORT: &str = set_by_build(option_env!("EBIZ_SUPPORT_PORT"));

#[cfg(feature = "support")]
const fn set_by_build(value: Option<&'static str>) -> &'static str {
    match value {
        Some(value) => value,
        None => "",
    }
}

/// Length of a base64 encoded Ed25519 public key.
const ENCODED_PUB_KEY_LEN: usize = 44;

// Stops the build instead of shipping a client that cannot reach or verify its server.
const _: () = assert!(
    !RENDEZVOUS_SERVER.is_empty(),
    "Set the address of your own server, see README.md"
);
const _: () = assert!(
    RS_PUB_KEY.len() == ENCODED_PUB_KEY_LEN,
    "Set the public key to the content of your server's id_ed25519.pub, see README.md"
);

const _: () = assert!(
    is_port(RELAY_PORT),
    "Set the port of your own server, see README.md"
);

const fn is_port(value: &str) -> bool {
    const MAX_PORT: u32 = 65535;
    let digits = value.as_bytes();
    let mut port = 0;
    let mut i = 0;
    while i < digits.len() {
        if !digits[i].is_ascii_digit() || port > MAX_PORT {
            return false;
        }
        port = port * 10 + (digits[i] - b'0') as u32;
        i += 1;
    }
    0 < port && port <= MAX_PORT
}

/// Hides the "Powered by RustDesk" link of the main window. The settings still show the copyright
/// and the license, as does the "About this program" link of eBizSupport.
const OPTION_HIDE_POWERED_BY: &str = "hide-powered-by-me";

/// Turns off the login and what needs it: the address book, the accessible devices and the notes
/// of a connection.
#[cfg(feature = "support")]
const OPTION_DISABLE_ACCOUNT: &str = "disable-account";

/// Day and count of the build, such as `261224.001`. Set by the build scripts in `ebiz`.
const BUILD_NUMBER: Option<&str> = option_env!("EBIZ_BUILD_NUMBER");

/// The version shown to the user, such as `1.5.5.261224.001`. The other computer must get
/// `crate::VERSION` instead, because it derives the supported features from it.
pub fn display_version() -> String {
    version_with_build(crate::VERSION, BUILD_NUMBER)
}

fn version_with_build(version: &str, build_number: Option<&str>) -> String {
    match build_number {
        Some(number) if !number.is_empty() => format!("{version}.{number}"),
        _ => version.to_owned(),
    }
}

/// Applies the name and the default server. Must run before the config is first loaded, because
/// the config folder is named after the app. A server set by the user still takes precedence.
pub fn apply() {
    *config::APP_NAME.write().unwrap() = APP_NAME.to_owned();
    *config::PROD_RENDEZVOUS_SERVER.write().unwrap() = RENDEZVOUS_SERVER.to_owned();
    hide_powered_by();
    #[cfg(feature = "support")]
    {
        disable_account();
        restrict_to_support();
    }
}

fn hide_powered_by() {
    config::BUILTIN_SETTINGS
        .write()
        .unwrap()
        .insert(OPTION_HIDE_POWERED_BY.to_owned(), "Y".to_owned());
}


#[cfg(feature = "support")]
fn disable_account() {
    config::HARD_SETTINGS
        .write()
        .unwrap()
        .insert(OPTION_DISABLE_ACCOUNT.to_owned(), "Y".to_owned());
}

/// Removes what eBizSupport must not offer, neither to its user nor to the agent.
#[cfg(feature = "support")]
fn restrict_to_support() {
    use base::config::keys;

    let set = |settings: &std::sync::RwLock<std::collections::HashMap<String, String>>,
               values: &[(&str, &str)]| {
        settings.write().unwrap().extend(
            values
                .iter()
                .map(|(key, value)| (key.to_string(), value.to_string())),
        );
    };
    set(
        &config::HARD_SETTINGS,
        &[
            ("conn-type", "incoming"),
            ("disable-installation", "Y"),
            ("disable-tcp-listen", "Y"),
        ],
    );
    // The supported person must always see the screen, keep mouse and keyboard, and be able to
    // end the support.
    set(
        &config::OVERWRITE_SETTINGS,
        &[
            (keys::OPTION_ENABLE_PRIVACY_MODE, "N"),
            (keys::OPTION_ENABLE_BLOCK_INPUT, "N"),
            (keys::OPTION_ENABLE_REMOTE_RESTART, "N"),
            (keys::OPTION_ENABLE_TERMINAL, "N"),
            (keys::OPTION_ENABLE_TUNNEL, "N"),
            (keys::OPTION_ENABLE_CAMERA, "N"),
            (keys::OPTION_ENABLE_REMOTE_PRINTER, "N"),
        ],
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn app_name_is_installable() {
        assert!(!APP_NAME.is_empty());
        assert!(APP_NAME
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'));
    }

    #[test]
    fn pub_key_is_valid_and_not_the_public_server_one() {
        assert!(crate::common::get_rs_pk(RS_PUB_KEY).is_some());
        assert_ne!(RS_PUB_KEY, config::RS_PUB_KEY);
    }

    #[test]
    fn only_numbers_of_ports_are_ports() {
        for port in ["1", "443", "65535"] {
            assert!(is_port(port), "{port}");
        }
        for port in ["", "0", "65536", "99999999999", "-1", "80a"] {
            assert!(!is_port(port), "{port}");
        }
    }

    #[test]
    fn powered_by_link_is_hidden() {
        hide_powered_by();
        assert_eq!(crate::get_builtin_option(OPTION_HIDE_POWERED_BY), "Y");
    }

    #[test]
    fn version_contains_the_build_number() {
        assert_eq!(
            version_with_build("1.5.5", Some("261224.001")),
            "1.5.5.261224.001"
        );
        assert_eq!(version_with_build("1.5.5", Some("")), "1.5.5");
        assert_eq!(version_with_build("1.5.5", None), "1.5.5");
    }


    #[cfg(feature = "support")]
    #[test]
    fn account_is_disabled() {
        disable_account();
        assert!(config::is_disable_account());
    }

    #[test]
    fn server_is_self_hosted() {
        assert!(!RENDEZVOUS_SERVER.is_empty());
        assert!(!crate::common::is_public(RENDEZVOUS_SERVER));
    }
}
