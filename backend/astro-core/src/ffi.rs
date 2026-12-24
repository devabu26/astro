use crate::matrix_client::MatrixClientManager;
use crate::storage::StorageManager;
use livekit::webrtc::video_frame::I420Buffer;

use std::ffi::{c_char, c_void, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::Path;
use std::ptr;

unsafe fn read_input<'a>(value: *const c_char, name: &str) -> Result<&'a str, String> {
    if value.is_null() {
        return Err(format!("{name} must not be null"));
    }

    CStr::from_ptr(value)
        .to_str()
        .map_err(|_| format!("{name} is not valid UTF-8"))
}

/// Stable, language-independent error envelope used across the Rust/C++ FFI.
///
/// Rust owns the technical detail; the Qt layer owns user-facing wording.
/// The legacy set_error() wrapper keeps existing call sites working while
/// individual operations are migrated to stable error codes.
fn encode_error_payload(code: &str, detail: Option<&str>) -> String {
    serde_json::json!({
        "code": code,
        "detail": detail,
    })
    .to_string()
}

unsafe fn set_error_with_code(
    error_out: *mut *mut c_char,
    code: &str,
    detail: Option<&str>,
) {
    if error_out.is_null() {
        return;
    }

    let encoded = encode_error_payload(code, detail);
    let error = CString::new(encoded)
        .expect("JSON error envelopes cannot contain literal NUL bytes");

    *error_out = error.into_raw();
}

/// Backwards-compatible bridge for existing String-based Rust errors.
///
/// New and migrated call sites should use set_error_with_code() with a
/// stable, namespaced code. Legacy messages remain available as detail so
/// existing UI behaviour is preserved until their individual migration.
unsafe fn set_error(error_out: *mut *mut c_char, message: &str) {
    set_error_with_code(error_out, "rust.legacy", Some(message));
}

/// Classify common Matrix domain errors at the FFI boundary. Unrecognised
/// diagnostics remain legacy payloads until their owning operation is migrated.
unsafe fn set_operation_error(
    error_out: *mut *mut c_char,
    code: &str,
    message: &str,
) {
    if message == "No active Matrix session"
        || message.starts_with("Matrix room not found: ")
    {
        set_matrix_error(error_out, message);
    } else {
        set_error_with_code(error_out, code, Some(message));
    }
}

unsafe fn set_media_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "media.operation_failed", message);
}
unsafe fn set_room_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "rooms.operation_failed", message);
}
unsafe fn set_messaging_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "messaging.operation_failed", message);
}
unsafe fn set_rtc_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "rtc.operation_failed", message);
}
unsafe fn set_device_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "devices.operation_failed", message);
}
unsafe fn set_verification_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "verification.operation_failed", message);
}
unsafe fn set_account_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "account.operation_failed", message);
}
unsafe fn set_push_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "push.operation_failed", message);
}
unsafe fn set_session_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "session.operation_failed", message);
}
unsafe fn set_room_cache_error(error_out: *mut *mut c_char, message: &str) {
    set_operation_error(error_out, "room_cache.operation_failed", message);
}

unsafe fn set_matrix_error(error_out: *mut *mut c_char, message: &str) {
    if message == "No active Matrix session" {
        set_error_with_code(error_out, "matrix.session_missing", None);
    } else if let Some(room_id) = message.strip_prefix("Matrix room not found: ") {
        set_error_with_code(error_out, "matrix.room_not_found", Some(room_id));
    } else {
        set_error(error_out, message);
    }
}

/// Classify storage boundary failures without guessing whether an SDK failure
/// means an incorrect passphrase. SDK diagnostics remain attached as detail.
unsafe fn set_storage_error(error_out: *mut *mut c_char, message: &str) {
    let code = match message {
        "Storage path must not be empty" => "storage.path_required",
        "Passphrase must not be empty" => "storage.passphrase_required",
        "Storage path and passphrase must not be empty" => "storage.credentials_required",
        _ => "storage.open_failed",
    };
    let detail = if code == "storage.open_failed" {
        Some(message)
    } else {
        None
    };
    set_error_with_code(error_out, code, detail);
}

unsafe fn set_auth_error(error_out: *mut *mut c_char, message: &str) {
    if message == "Login fields must not be empty" {
        set_error_with_code(error_out, "auth.login_fields_required", None);
    } else {
        set_error_with_code(error_out, "auth.login_failed", Some(message));
    }
}

unsafe fn set_session_restore_error(error_out: *mut *mut c_char, message: &str) {
    if message == "Storage path and passphrase must not be empty" {
        set_error_with_code(error_out, "storage.credentials_required", None);
    } else if message == "The Matrix store associated with this session is missing" {
        set_error_with_code(error_out, "session.store_missing", None);
    } else if message == "Incorrect passphrase or damaged session file" {
        set_error_with_code(error_out, "session.invalid_passphrase_or_damaged_file", None);
    } else if message == "Could not decrypt Matrix session" {
        set_error_with_code(error_out, "session.decrypt_failed", None);
    } else if let Some(detail) = message.strip_prefix("Could not restore Matrix session: ") {
        set_error_with_code(error_out, "session.restore_failed", Some(detail));
    } else if let Some(detail) = message.strip_prefix("Matrix session restore task failed: ") {
        set_error_with_code(error_out, "session.restore_failed", Some(detail));
    } else {
        set_error_with_code(error_out, "session.restore_failed", Some(message));
    }
}

unsafe fn set_key_transfer_error(
    error_out: *mut *mut c_char,
    message: &str,
    importing: bool,
) {
    let (validation, code, fallback_code) = if importing {
        (
            "Import file path and password are required",
            "keys.import_credentials_required",
            "keys.import_failed",
        )
    } else {
        (
            "Export file path and password are required",
            "keys.export_credentials_required",
            "keys.export_failed",
        )
    };
    if message == validation {
        set_error_with_code(error_out, code, None);
    } else if message == "No active Matrix session"
        || message.starts_with("Matrix room not found: ")
    {
        set_matrix_error(error_out, message);
    } else {
        set_error_with_code(error_out, fallback_code, Some(message));
    }
}

mod storage;
mod room_cache;
mod session;
mod push;
mod messaging;
mod rtc;
mod verification;
mod devices;
mod account;
mod rooms;
mod media;
mod utility;
mod key_export;

pub use storage::*;
pub use room_cache::*;
pub use session::*;
pub use push::*;
pub use messaging::*;
pub use rtc::*;
pub use verification::*;
pub use devices::*;
pub use account::*;
pub use rooms::*;
pub use media::*;
pub use utility::*;
pub use key_export::*;


#[cfg(test)]
mod ffi_error_tests {
    use super::{encode_error_payload, set_media_error, set_room_error};
    use std::ffi::{CStr, CString};
    use std::ptr;

    #[test]
    fn error_envelope_contains_stable_code_and_detail() {
        let encoded = encode_error_payload(
            "matrix.room_not_found",
            Some("Room !abc:example.org was not found"),
        );
        let value: serde_json::Value = serde_json::from_str(&encoded).unwrap();

        assert_eq!(value["code"], "matrix.room_not_found");
        assert_eq!(value["detail"], "Room !abc:example.org was not found");
    }

    #[test]
    fn error_envelope_escapes_embedded_null_characters() {
        let encoded = encode_error_payload("storage.failure", Some("bad\0detail"));
        let value: serde_json::Value = serde_json::from_str(&encoded).unwrap();

        assert_eq!(value["detail"], "bad\0detail");
        assert!(!encoded.as_bytes().contains(&0));
    }

    #[test]
    fn media_operation_errors_use_a_translatable_domain_code() {
        let mut raw = ptr::null_mut();
        unsafe {
            set_media_error(&mut raw, "Could not download Matrix media: network failure");
            assert!(!raw.is_null());
            let value: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(raw).to_str().unwrap()).unwrap();
            assert_eq!(value["code"], "media.operation_failed");
            assert_eq!(
                value["detail"],
                "Could not download Matrix media: network failure"
            );
            drop(CString::from_raw(raw));
        }
    }

    #[test]
    fn common_matrix_errors_keep_their_shared_codes() {
        let mut raw = ptr::null_mut();
        unsafe {
            set_room_error(&mut raw, "No active Matrix session");
            let value: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(raw).to_str().unwrap()).unwrap();
            assert_eq!(value["code"], "matrix.session_missing");
            assert!(value["detail"].is_null());
            drop(CString::from_raw(raw));
        }
    }

    #[test]
    fn error_envelope_allows_missing_detail() {
        let encoded = encode_error_payload("matrix.session_missing", None);
        let value: serde_json::Value = serde_json::from_str(&encoded).unwrap();

        assert_eq!(value["code"], "matrix.session_missing");
        assert!(value["detail"].is_null());
    }
}
