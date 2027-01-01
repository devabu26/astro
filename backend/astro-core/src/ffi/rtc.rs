use super::*;

/// Configure the app-wide MatrixRTC media-key device trust policy.
#[no_mangle]
pub extern "C" fn astro_matrix_set_rtc_allow_unverified_devices(enabled: i32) {
    crate::rtc_e2ee::set_allow_unverified_devices(enabled != 0);
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_decline_rtc_call(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    notification_event_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let event_id = read_input(notification_event_id, "Call notification event ID")?;
        (&*handle).decline_rtc_call(room_id, event_id)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while declining MatrixRTC call",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_accept_rtc_call(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).accept_rtc_call(room_id)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while accepting MatrixRTC call",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_join_rtc_room(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).join_rtc_room(room_id)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while joining MatrixRTC presence",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_leave_rtc_room(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).leave_rtc_room(room_id)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while leaving MatrixRTC presence",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_start_rtc_audio(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    sample_rate: u32,
    channels: u32,
    echo_cancellation_enabled: i32,
    noise_suppression_enabled: i32,
    high_pass_filter_enabled: i32,
    automatic_microphone_gain_enabled: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    // Restored multi-account sessions can reach RTC without passing through
    // the login path. Ensure rustls has an explicitly selected provider before
    // LiveKit creates TLS work on its background runtime.
    crate::init_tracing();

    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).start_rtc_audio(
            room_id,
            sample_rate,
            channels,
            echo_cancellation_enabled != 0,
            noise_suppression_enabled != 0,
            high_pass_filter_enabled != 0,
            automatic_microphone_gain_enabled != 0,
        )
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while starting LiveKit audio",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_rtc_audio_processing_options(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    echo_cancellation_enabled: i32,
    noise_suppression_enabled: i32,
    high_pass_filter_enabled: i32,
    automatic_microphone_gain_enabled: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).set_rtc_audio_processing_options(
            room_id,
            echo_cancellation_enabled != 0,
            noise_suppression_enabled != 0,
            high_pass_filter_enabled != 0,
            automatic_microphone_gain_enabled != 0,
        )
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while updating call audio processing",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_push_rtc_remote_audio_reference_frame(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    pcm_data: *const i16,
    pcm_samples: u64,
    sample_rate: u32,
    channels: u32,
    delay_ms: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    if pcm_data.is_null() || pcm_samples == 0 || pcm_samples > 192000 {
        set_rtc_error(error_out, "Remote speaker-reference PCM frame is invalid");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let samples = std::slice::from_raw_parts(pcm_data, pcm_samples as usize);
        (&mut *handle).push_rtc_remote_audio_reference_frame(
            room_id,
            samples,
            sample_rate,
            channels,
            delay_ms,
        )
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while processing speaker-reference audio",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_start_rtc_video(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    width: u32,
    height: u32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).start_rtc_video(room_id, width, height)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while starting LiveKit video",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_start_rtc_screenshare(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    width: u32,
    height: u32,
    include_device_audio: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).start_rtc_screenshare(room_id, width, height, include_device_audio != 0)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while starting LiveKit screen share",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_push_rtc_video_frame(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    width: u32,
    height: u32,
    frame_data: *const u8,
    frame_data_len: u64,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    if frame_data.is_null() {
        set_rtc_error(error_out, "Video frame data must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;

        if width < 2
            || height < 2
            || width > 1920
            || height > 1080
            || width % 2 != 0
            || height % 2 != 0
        {
            return Err("Invalid video frame dimensions".to_string());
        }

        let y_size = (width as usize)
            .checked_mul(height as usize)
            .ok_or_else(|| "Video frame dimensions overflow".to_string())?;
        let expected_size = y_size
            .checked_add(y_size / 2)
            .ok_or_else(|| "Video frame size overflow".to_string())?;

        let supplied_size =
            usize::try_from(frame_data_len).map_err(|_| "Video frame is too large".to_string())?;

        if supplied_size != expected_size {
            return Err(format!(
                "Invalid I420 frame size: expected {expected_size} bytes, received {supplied_size}"
            ));
        }

        // The caller must keep frame_data valid for the duration of this call.
        // push_rtc_video_frame copies the data into a LiveKit-owned buffer.
        let bytes = std::slice::from_raw_parts(frame_data, supplied_size);

        (&mut *handle).push_rtc_video_frame(room_id, width, height, bytes)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while submitting LiveKit video frame",
            );
            -1
        }
    }
}

// Opaque Rust-owned I420 allocation used by the Mir screen capture path.
// C++ writes into the returned planes, then transfers this object to submit.
// submit consumes it on every path because LiveKit may retain the frame.
pub struct AstroRtcI420Frame {
    buffer: Option<I420Buffer>,
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_create_rtc_screenshare_frame(
    width: u32,
    height: u32,
    frame_out: *mut *mut AstroRtcI420Frame,
    plane_y_out: *mut *mut u8,
    stride_y_out: *mut u32,
    plane_u_out: *mut *mut u8,
    stride_u_out: *mut u32,
    plane_v_out: *mut *mut u8,
    stride_v_out: *mut u32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if !frame_out.is_null() {
        *frame_out = ptr::null_mut();
    }
    if !plane_y_out.is_null() {
        *plane_y_out = ptr::null_mut();
    }
    if !plane_u_out.is_null() {
        *plane_u_out = ptr::null_mut();
    }
    if !plane_v_out.is_null() {
        *plane_v_out = ptr::null_mut();
    }
    if !stride_y_out.is_null() {
        *stride_y_out = 0;
    }
    if !stride_u_out.is_null() {
        *stride_u_out = 0;
    }
    if !stride_v_out.is_null() {
        *stride_v_out = 0;
    }

    if frame_out.is_null()
        || plane_y_out.is_null()
        || stride_y_out.is_null()
        || plane_u_out.is_null()
        || stride_u_out.is_null()
        || plane_v_out.is_null()
        || stride_v_out.is_null()
    {
        set_rtc_error(
            error_out,
            "Screen-share frame output pointers must not be null",
        );
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(
        || -> Result<*mut AstroRtcI420Frame, String> {
            let pixels = (width as u64)
                .checked_mul(height as u64)
                .ok_or_else(|| "Screen-share frame dimensions overflow".to_string())?;
            if width < 2
                || height < 2
                || width > 1920
                || height > 1920
                || width % 2 != 0
                || height % 2 != 0
                || pixels > 2_073_600
            {
                return Err("Screen-share frame dimensions must be even, no larger than 1920 pixels per side, and within a 1080p pixel budget".into());
            }

            let mut buffer = I420Buffer::new(width, height);
            let (stride_y, stride_u, stride_v) = buffer.strides();
            let (plane_y, plane_u, plane_v) = buffer.data_mut();
            let min_y = (stride_y as usize)
                .checked_mul(height as usize)
                .ok_or_else(|| "I420 luma plane size overflow".to_string())?;
            let chroma_height = (height / 2) as usize;
            let min_u = (stride_u as usize)
                .checked_mul(chroma_height)
                .ok_or_else(|| "I420 U plane size overflow".to_string())?;
            let min_v = (stride_v as usize)
                .checked_mul(chroma_height)
                .ok_or_else(|| "I420 V plane size overflow".to_string())?;
            if plane_y.len() < min_y || plane_u.len() < min_u || plane_v.len() < min_v {
                return Err("LiveKit allocated an unexpectedly small I420 frame".into());
            }

            *plane_y_out = plane_y.as_mut_ptr();
            *stride_y_out = stride_y;
            *plane_u_out = plane_u.as_mut_ptr();
            *stride_u_out = stride_u;
            *plane_v_out = plane_v.as_mut_ptr();
            *stride_v_out = stride_v;

            Ok(Box::into_raw(Box::new(AstroRtcI420Frame {
                buffer: Some(buffer),
            })))
        },
    ));

    match result {
        Ok(Ok(frame)) => {
            *frame_out = frame;
            0
        }
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while allocating LiveKit screen-share frame",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_free_rtc_screenshare_frame(frame: *mut AstroRtcI420Frame) {
    if !frame.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| drop(Box::from_raw(frame))));
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_submit_rtc_screenshare_frame(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    frame: *mut AstroRtcI420Frame,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if frame.is_null() {
        set_rtc_error(error_out, "Screen-share I420 frame must not be null");
        return -1;
    }

    // Consume immediately, including error paths.
    let frame = Box::from_raw(frame);
    if handle.is_null() {
        drop(frame);
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let buffer = frame
            .buffer
            .ok_or_else(|| "Screen-share I420 frame was already consumed".to_string())?;
        (&mut *handle).push_rtc_screenshare_i420_buffer(room_id, buffer)
    }));

    // On success the buffer has moved into VideoFrame. On failure it is
    // released when the owned wrapper is dropped here.
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while submitting LiveKit screen-share frame",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_stop_rtc_video(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).stop_rtc_video(room_id)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while stopping LiveKit video",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_push_rtc_microphone_audio_frame(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    pcm_data: *const i16,
    pcm_samples: u64,
    capture_delay_ms: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    if pcm_data.is_null() || pcm_samples == 0 || pcm_samples > 1920 {
        set_rtc_error(error_out, "Microphone PCM frame is invalid");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let samples = std::slice::from_raw_parts(pcm_data, pcm_samples as usize);
        (&mut *handle).push_rtc_microphone_audio_frame(room_id, samples, capture_delay_ms)
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while submitting microphone audio",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_push_rtc_screenshare_audio_frame(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    pcm_data: *const i16,
    pcm_samples: u64,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    if pcm_data.is_null() {
        set_rtc_error(error_out, "Screen-share audio data must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let sample_count = usize::try_from(pcm_samples)
            .map_err(|_| "Screen-share audio frame is too large".to_string())?;
        if sample_count != 960 {
            return Err(format!(
                "Invalid screen-share audio frame: expected 960 samples, received {sample_count}"
            ));
        }
        let samples = std::slice::from_raw_parts(pcm_data, sample_count);
        (&mut *handle).push_rtc_screenshare_audio_frame(room_id, samples)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while submitting screen-share audio",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_stop_rtc_screenshare(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).stop_rtc_screenshare(room_id)
    }));

    match result {
        Ok(Ok(true)) => 1,
        Ok(Ok(false)) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while starting asynchronous screen-share teardown",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_poll_rtc_screenshare_stop(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).poll_rtc_screenshare_stop(room_id)
    }));

    match result {
        Ok(Ok(None)) => 1,
        Ok(Ok(Some(Ok(())))) => 0,
        Ok(Ok(Some(Err(message)))) | Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while polling screen-share teardown",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_stop_rtc_audio(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).stop_rtc_audio(room_id)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while stopping LiveKit audio",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_rtc_audio_muted(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    muted: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).set_rtc_audio_muted(room_id, muted != 0)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_rtc_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while changing LiveKit microphone mute state",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_poll_rtc_memberships_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.poll_rtc_memberships_json()
    }));

    match result {
        Ok(json) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_rtc_error(
                    error_out,
                    "MatrixRTC membership data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while polling MatrixRTC memberships",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_poll_rtc_audio_events_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.poll_rtc_audio_events_json()
    }));

    match result {
        Ok(json) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_rtc_error(
                    error_out,
                    "LiveKit audio event data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while polling LiveKit audio events",
            );
            ptr::null_mut()
        }
    }
}

#[repr(C)]
pub struct AstroRtcAudioFrame {
    pub room_id: *mut c_char,
    pub identity: *mut c_char,
    pub sample_rate: u32,
    pub channels: u32,
    pub data: *mut u8,
    pub len: usize,
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_take_rtc_audio_frame(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut AstroRtcAudioFrame {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.take_rtc_audio_frame()
    }));

    match result {
        Ok(Some((room_id, identity, sample_rate, channels, data))) => {
            let room_id = match CString::new(room_id) {
                Ok(value) => value.into_raw(),
                Err(_) => {
                    set_rtc_error(error_out, "Audio frame room ID contained a null byte");
                    return ptr::null_mut();
                }
            };
            let identity = match CString::new(identity) {
                Ok(value) => value.into_raw(),
                Err(_) => {
                    unsafe {
                        drop(CString::from_raw(room_id));
                    }
                    set_rtc_error(error_out, "Audio frame identity contained a null byte");
                    return ptr::null_mut();
                }
            };
            let data = data.into_boxed_slice();
            let len = data.len();
            let data_ptr = Box::into_raw(data) as *mut u8;
            Box::into_raw(Box::new(AstroRtcAudioFrame {
                room_id,
                identity,
                sample_rate,
                channels,
                data: data_ptr,
                len,
            }))
        }
        Ok(None) => ptr::null_mut(),
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while retrieving a LiveKit audio frame",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_rtc_audio_frame_free(frame: *mut AstroRtcAudioFrame) {
    if frame.is_null() {
        return;
    }
    let frame = unsafe { Box::from_raw(frame) };
    if !frame.room_id.is_null() {
        unsafe {
            drop(CString::from_raw(frame.room_id));
        }
    }
    if !frame.identity.is_null() {
        unsafe {
            drop(CString::from_raw(frame.identity));
        }
    }
    if !frame.data.is_null() {
        let slice = ptr::slice_from_raw_parts_mut(frame.data, frame.len);
        unsafe {
            drop(Box::from_raw(slice));
        }
    }
}

#[repr(C)]
pub struct AstroRtcVideoFrame {
    pub room_id: *mut c_char,
    pub identity: *mut c_char,
    pub source: *mut c_char,
    pub width: u32,
    pub height: u32,
    pub data: *mut u8,
    pub len: usize,
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_take_rtc_video_frame(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut AstroRtcVideoFrame {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_rtc_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.take_rtc_video_frame()
    }));

    match result {
        Ok(Some((room_id, identity, source, width, height, data))) => {
            let room_id = match CString::new(room_id) {
                Ok(value) => value.into_raw(),
                Err(_) => {
                    set_rtc_error(error_out, "Video frame room ID contained a null byte");
                    return ptr::null_mut();
                }
            };
            let identity = match CString::new(identity) {
                Ok(value) => value.into_raw(),
                Err(_) => {
                    unsafe {
                        drop(CString::from_raw(room_id));
                    }
                    set_rtc_error(error_out, "Video frame identity contained a null byte");
                    return ptr::null_mut();
                }
            };
            let source = match CString::new(source) {
                Ok(value) => value.into_raw(),
                Err(_) => {
                    unsafe {
                        drop(CString::from_raw(room_id));
                        drop(CString::from_raw(identity));
                    }
                    set_rtc_error(error_out, "Video frame source contained a null byte");
                    return ptr::null_mut();
                }
            };
            let data = data.into_boxed_slice();
            let len = data.len();
            let data_ptr = Box::into_raw(data) as *mut u8;
            Box::into_raw(Box::new(AstroRtcVideoFrame {
                room_id,
                identity,
                source,
                width,
                height,
                data: data_ptr,
                len,
            }))
        }
        Ok(None) => ptr::null_mut(),
        Err(_) => {
            set_rtc_error(
                error_out,
                "Unexpected Rust panic while retrieving a LiveKit video frame",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_rtc_video_frame_free(frame: *mut AstroRtcVideoFrame) {
    if frame.is_null() {
        return;
    }
    let frame = unsafe { Box::from_raw(frame) };
    if !frame.room_id.is_null() {
        unsafe {
            drop(CString::from_raw(frame.room_id));
        }
    }
    if !frame.identity.is_null() {
        unsafe {
            drop(CString::from_raw(frame.identity));
        }
    }
    if !frame.source.is_null() {
        unsafe {
            drop(CString::from_raw(frame.source));
        }
    }
    if !frame.data.is_null() {
        let slice = ptr::slice_from_raw_parts_mut(frame.data, frame.len);
        unsafe {
            drop(Box::from_raw(slice));
        }
    }
}
