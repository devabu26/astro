use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_thumbnail(
    handle: *mut MatrixClientManager,
    mxc_uri: *const c_char,
    width: u32,
    height: u32,
    data_out: *mut *mut u8,
    len_out: *mut usize,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if !data_out.is_null() {
        *data_out = ptr::null_mut();
    }

    if !len_out.is_null() {
        *len_out = 0;
    }

    if handle.is_null() {
        set_media_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    if mxc_uri.is_null() {
        set_media_error(error_out, "MXC URI must not be null");
        return -1;
    }

    if data_out.is_null() || len_out.is_null() {
        set_media_error(error_out, "Media output pointers must not be null");
        return -1;
    }

    if width == 0 || height == 0 {
        set_media_error(error_out, "Thumbnail dimensions must be greater than zero");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = &*handle;
        let uri = CStr::from_ptr(mxc_uri)
            .to_str()
            .map_err(|_| "MXC URI is not valid UTF-8".to_string())?;

        let owned_uri = matrix_sdk::ruma::OwnedMxcUri::from(uri);

        if !owned_uri.is_valid() {
            return Err(format!("Invalid MXC URI: {uri}"));
        }

        let source = matrix_sdk::ruma::events::room::MediaSource::Plain(owned_uri);

        manager.thumbnail(source, width, height)
    }));

    match result {
        Ok(Ok(data)) => {
            let (data_ptr, len) = media_bytes_into_raw(data);

            if len == 0 {
                return 0;
            }

            *data_out = data_ptr;
            *len_out = len;

            1
        }

        Ok(Err(message)) => {
            set_media_error(error_out, &message);
            -1
        }

        Err(_) => {
            set_media_error(
                error_out,
                "Unexpected Rust panic while downloading thumbnail",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_media_thumbnail(
    handle: *mut MatrixClientManager,
    media_source_json: *const c_char,
    width: u32,
    height: u32,
    data_out: *mut *mut u8,
    len_out: *mut usize,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if !data_out.is_null() {
        *data_out = ptr::null_mut();
    }

    if !len_out.is_null() {
        *len_out = 0;
    }

    if handle.is_null() {
        set_media_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    if media_source_json.is_null() {
        set_media_error(error_out, "Media source JSON must not be null");
        return -1;
    }

    if data_out.is_null() || len_out.is_null() {
        set_media_error(error_out, "Media output pointers must not be null");
        return -1;
    }

    if width == 0 || height == 0 {
        set_media_error(error_out, "Thumbnail dimensions must be greater than zero");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = &*handle;

        let source_json = CStr::from_ptr(media_source_json)
            .to_str()
            .map_err(|_| "Media source JSON is not valid UTF-8".to_string())?;

        let source: matrix_sdk::ruma::events::room::MediaSource = serde_json::from_str(source_json)
            .map_err(|e| format!("Invalid Matrix media source: {e}"))?;

        manager.thumbnail(source, width, height)
    }));

    match result {
        Ok(Ok(data)) => {
            let (data_ptr, len) = media_bytes_into_raw(data);

            if len == 0 {
                return 0;
            }

            *data_out = data_ptr;
            *len_out = len;

            1
        }

        Ok(Err(message)) => {
            set_media_error(error_out, &message);
            -1
        }

        Err(_) => {
            set_media_error(
                error_out,
                "Unexpected Rust panic while downloading media thumbnail",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_image(
    handle: *mut MatrixClientManager,
    media_source_json: *const c_char,
    data_out: *mut *mut u8,
    len_out: *mut usize,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if !data_out.is_null() {
        *data_out = ptr::null_mut();
    }

    if !len_out.is_null() {
        *len_out = 0;
    }

    if handle.is_null() {
        set_media_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    if media_source_json.is_null() {
        set_media_error(error_out, "Media source JSON must not be null");
        return -1;
    }

    if data_out.is_null() || len_out.is_null() {
        set_media_error(error_out, "Media output pointers must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = &*handle;

        let source_json = CStr::from_ptr(media_source_json)
            .to_str()
            .map_err(|_| "Media source JSON is not valid UTF-8".to_string())?;

        let source: matrix_sdk::ruma::events::room::MediaSource = serde_json::from_str(source_json)
            .map_err(|e| format!("Invalid Matrix media source: {e}"))?;

        manager.image(source)
    }));

    match result {
        Ok(Ok(data)) => {
            let (data_ptr, len) = media_bytes_into_raw(data);

            if len == 0 {
                return 0;
            }

            *data_out = data_ptr;
            *len_out = len;

            1
        }

        Ok(Err(message)) => {
            set_media_error(error_out, &message);
            -1
        }

        Err(_) => {
            set_media_error(error_out, "Unexpected Rust panic while downloading image");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_video(
    handle: *mut MatrixClientManager,
    media_source_json: *const c_char,
    data_out: *mut *mut u8,
    len_out: *mut usize,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if !data_out.is_null() {
        *data_out = ptr::null_mut();
    }

    if !len_out.is_null() {
        *len_out = 0;
    }

    if handle.is_null() {
        set_media_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    if media_source_json.is_null() {
        set_media_error(error_out, "Media source JSON must not be null");
        return -1;
    }

    if data_out.is_null() || len_out.is_null() {
        set_media_error(error_out, "Media output pointers must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = &*handle;

        let source_json = CStr::from_ptr(media_source_json)
            .to_str()
            .map_err(|_| "Media source JSON is not valid UTF-8".to_string())?;

        let source: matrix_sdk::ruma::events::room::MediaSource = serde_json::from_str(source_json)
            .map_err(|e| format!("Invalid Matrix media source: {e}"))?;

        manager.video(source)
    }));

    match result {
        Ok(Ok(data)) => {
            let (data_ptr, len) = media_bytes_into_raw(data);

            if len == 0 {
                return 0;
            }

            *data_out = data_ptr;
            *len_out = len;

            1
        }

        Ok(Err(message)) => {
            set_media_error(error_out, &message);
            -1
        }

        Err(_) => {
            set_media_error(error_out, "Unexpected Rust panic while downloading video");
            -1
        }
    }
}

/// Transfer a Rust byte vector to the C ABI as an owned pointer/length pair.
///
/// Converting to a boxed slice normalizes the allocation to exactly its length,
/// so the C side does not need to know the Vec's original capacity.
fn media_bytes_into_raw(data: Vec<u8>) -> (*mut u8, usize) {
    let boxed = data.into_boxed_slice();
    let len = boxed.len();
    (Box::into_raw(boxed) as *mut u8, len)
}

/// Release a pointer/length pair produced by media_bytes_into_raw.
///
/// # Safety
/// data must be a live pointer returned by media_bytes_into_raw, and len
/// must be the length returned alongside it. The pair must be freed exactly once.
unsafe fn media_bytes_free(data: *mut u8, len: usize) {
    if !data.is_null() {
        let slice = ptr::slice_from_raw_parts_mut(data, len);
        drop(Box::from_raw(slice));
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_media_bytes_free(data: *mut u8, len: usize) {
    media_bytes_free(data, len);
}

#[cfg(test)]
mod tests {
    use super::{media_bytes_free, media_bytes_into_raw};

    #[test]
    fn media_bytes_round_trip_frees_overallocated_vec() {
        let mut data = Vec::with_capacity(1024);
        data.extend(0u8..37);
        assert!(data.capacity() > data.len());

        let expected = data.clone();
        let (raw, len) = media_bytes_into_raw(data);

        assert!(!raw.is_null());
        assert_eq!(len, expected.len());
        assert_eq!(unsafe { std::slice::from_raw_parts(raw, len) }, expected);

        unsafe {
            media_bytes_free(raw, len);
        }
    }
}
