use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_create_direct_chat(
    handle: *mut MatrixClientManager,
    user_id: *const c_char,
    encrypted: i32,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let user_id = read_input(user_id, "Matrix username")?;
        let manager = &*handle;
        manager.create_direct_chat(user_id, encrypted != 0)
    }));

    match result {
        Ok(Ok(room_id)) => match CString::new(room_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid room ID returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while creating direct chat",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_invite_user_to_room(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    user_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let user_id = read_input(user_id, "Matrix user ID")?;
        (&*handle).invite_user_to_room(room_id, user_id)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while inviting Matrix user",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_send_room_message(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    message: *const c_char,
    mention_user_ids_json: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let message = read_input(message, "Message")?;
        let mentions_json = read_input(mention_user_ids_json, "Mention user IDs")?;
        let mention_user_ids: Vec<String> = serde_json::from_str(mentions_json)
            .map_err(|error| format!("Invalid mention user IDs: {error}"))?;

        let manager = &*handle;
        manager.send_room_message(room_id, message, &mention_user_ids)
    }));

    match result {
        Ok(Ok(event_id)) => match CString::new(event_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid event ID returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while sending Matrix message",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_create_room_poll(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    question: *const c_char,
    answers_json: *const c_char,
    max_selections: u32,
    disclosed: i32,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let question = read_input(question, "Poll question")?;
        let answers_json = read_input(answers_json, "Poll answers")?;
        let answers: Vec<String> = serde_json::from_str(answers_json)
            .map_err(|error| format!("Invalid poll answers: {error}"))?;
        (&*handle).create_room_poll(
            room_id,
            question,
            &answers,
            max_selections,
            disclosed != 0,
        )
    }));

    match result {
        Ok(Ok(event_id)) => match CString::new(event_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid poll event ID returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(error_out, "Unexpected Rust panic while creating Matrix poll");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_vote_room_poll(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    poll_event_id: *const c_char,
    answers_json: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let poll_event_id = read_input(poll_event_id, "Poll event ID")?;
        let answers_json = read_input(answers_json, "Poll answers")?;
        let answers: Vec<String> = serde_json::from_str(answers_json)
            .map_err(|error| format!("Invalid poll answers: {error}"))?;
        (&*handle).vote_room_poll(room_id, poll_event_id, &answers)
    }));

    match result {
        Ok(Ok(event_id)) => match CString::new(event_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid vote event ID returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(error_out, "Unexpected Rust panic while voting in Matrix poll");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_end_room_poll(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    poll_event_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let poll_event_id = read_input(poll_event_id, "Poll event ID")?;
        (&*handle).end_room_poll(room_id, poll_event_id)
    }));

    match result {
        Ok(Ok(event_id)) => match CString::new(event_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid poll end event ID returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(error_out, "Unexpected Rust panic while ending Matrix poll");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_subscribe_room_typing(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).subscribe_room_typing(room_id)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(e)) => {
            set_messaging_error(error_out, &e);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while subscribing to typing updates",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_unsubscribe_room_typing(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&mut *handle).unsubscribe_room_typing(room_id);
        Ok::<(), String>(())
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(e)) => {
            set_messaging_error(error_out, &e);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while unsubscribing from typing updates",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_room_typing(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    typing: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&*handle).set_room_typing_notice(room_id, typing != 0)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(e)) => {
            set_messaging_error(error_out, &e);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while updating typing notice",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_poll_room_typing(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        (&*handle).poll_room_typing(room_id)
    }));
    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(v) => v.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid typing data returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(e)) => {
            set_messaging_error(error_out, &e);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while polling typing updates",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_send_room_attachment(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    file_path: *const c_char,
    content_type: *const c_char,
    caption: *const c_char,
    progress_callback: Option<extern "C" fn(*mut c_void, usize, usize)>,
    progress_context: *mut c_void,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let file_path = read_input(file_path, "Attachment file path")?;
        let content_type = read_input(content_type, "Attachment MIME type")?;
        let caption = read_input(caption, "Attachment caption")?;

        let manager = &*handle;

        manager.send_room_attachment(
            room_id,
            file_path,
            content_type,
            caption,
            progress_callback,
            progress_context,
        )
    }));

    match result {
        Ok(Ok(event_id)) => match CString::new(event_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid event ID returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while sending Matrix attachment",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_send_room_voice_message(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    file_path: *const c_char,
    duration_ms: u64,
    progress_callback: Option<extern "C" fn(*mut c_void, usize, usize)>,
    progress_context: *mut c_void,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let file_path = read_input(file_path, "Voice recording path")?;
        (&*handle).send_room_voice_message(
            room_id,
            file_path,
            duration_ms,
            progress_callback,
            progress_context,
        )
    }));

    match result {
        Ok(Ok(event_id)) => match CString::new(event_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_messaging_error(error_out, "Invalid event ID returned by Matrix");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while sending Matrix voice message",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_toggle_room_reaction(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    event_id: *const c_char,
    reaction_key: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let event_id = read_input(event_id, "Event ID")?;
        let reaction_key = read_input(reaction_key, "Reaction key")?;

        let manager = &*handle;
        manager.toggle_room_reaction(room_id, event_id, reaction_key)
    }));

    match result {
        Ok(Ok(added)) => {
            if added {
                1
            } else {
                0
            }
        }
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while toggling Matrix reaction",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_send_room_reply(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    event_id: *const c_char,
    message: *const c_char,
    mention_user_ids_json: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let event_id = read_input(event_id, "Event ID")?;
        let message = read_input(message, "Message")?;
        let mentions_json = read_input(mention_user_ids_json, "Mention user IDs")?;
        let mention_user_ids: Vec<String> = serde_json::from_str(mentions_json)
            .map_err(|error| format!("Invalid mention user IDs: {error}"))?;
        (&*handle).send_room_reply(room_id, event_id, message, &mention_user_ids)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while sending Matrix reply",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_edit_room_message(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    event_id: *const c_char,
    message: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let event_id = read_input(event_id, "Event ID")?;
        let message = read_input(message, "Message")?;
        (&*handle).edit_room_message(room_id, event_id, message)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while editing Matrix message",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_redact_room_event(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    event_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_messaging_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = read_input(room_id, "Room ID")?;
        let event_id = read_input(event_id, "Event ID")?;
        (&*handle).redact_room_event(room_id, event_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_messaging_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_messaging_error(
                error_out,
                "Unexpected Rust panic while redacting Matrix event",
            );
            -1
        }
    }
}
