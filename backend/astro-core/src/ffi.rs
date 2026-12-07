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

unsafe fn set_error(error_out: *mut *mut c_char, message: &str) {
    if error_out.is_null() {
        return;
    }

    let safe_message = message.replace('\0', "�");
    let error = CString::new(safe_message).expect("NUL characters were replaced");

    *error_out = error.into_raw();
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
mod pin;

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
pub use pin::*;
