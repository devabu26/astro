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
unsafe fn set_error_with_code(
    error_out: *mut *mut c_char,
    code: &str,
    detail: Option<&str>,
) {
    if error_out.is_null() {
        return;
    }

    let payload = serde_json::json!({
        "code": code,
        "detail": detail,
    });
    let encoded = payload.to_string();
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
