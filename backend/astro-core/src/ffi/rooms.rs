#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_room_members_json(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &mut *handle };
        manager.room_members_json(room_id)
    }));
    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Room member data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while retrieving Matrix room members",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_sync_room_members_json(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &mut *handle };
        manager.sync_room_members_json(room_id)
    }));
    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Synchronized room member data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while synchronizing Matrix room members",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_room_has_joined_member(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    user_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let user_id = unsafe { read_input(user_id, "User ID")? };
        let manager = unsafe { &mut *handle };
        manager.room_has_joined_member(room_id, user_id)
    }));
    match result {
        Ok(Ok(true)) => 1,
        Ok(Ok(false)) => 0,
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while checking Matrix room membership",
            );
            -1
        }
    }
}


#[no_mangle]
pub unsafe extern "C" fn astro_matrix_shared_room_memberships_json(
    handle: *mut MatrixClientManager,
    room_ids_json: *const c_char,
    user_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_ids_json = unsafe { read_input(room_ids_json, "Room IDs")? };
        let user_id = unsafe { read_input(user_id, "User ID")? };
        let room_ids: Vec<String> = serde_json::from_str(&room_ids_json)
            .map_err(|error| format!("Invalid shared room candidate list: {error}"))?;
        let manager = unsafe { &mut *handle };
        manager.shared_room_memberships(room_ids, user_id.to_owned())
    }));
    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(error_out, "Shared room results contained an invalid null character");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(error_out, "Unexpected Rust panic while checking shared room membership");
            ptr::null_mut()
        }
    }
}

use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_cached_rooms_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.cached_rooms_json()
    }));

    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(error_out, "Room data contained an invalid null character");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while retrieving cached Matrix rooms",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_rooms_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.rooms_json()
    }));

    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(error_out, "Room data contained an invalid null character");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while retrieving Matrix rooms",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_room_timeline_json(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &mut *handle };
        manager.room_timeline_json(room_id)
    }));

    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Timeline data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while retrieving Matrix timeline",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_deactivate_room_timeline(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return 0;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &mut *handle };
        manager.deactivate_room_timeline(room_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            0
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while releasing Matrix room timeline",
            );
            0
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_room_notifications_muted(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    muted: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return 0;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &*handle };
        manager.set_room_notifications_muted(room_id, muted != 0)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            0
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while updating room notification settings",
            );
            0
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_leave_room(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return 0;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &*handle };
        manager.leave_room(room_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            0
        }
        Err(_) => {
            set_room_error(error_out, "Unexpected Rust panic while leaving Matrix room");
            0
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_mark_room_as_read(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    send_public_receipt: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &*handle };
        manager.mark_room_as_read(room_id, send_public_receipt != 0)
    }));

    match result {
        Ok(Ok(true)) => 1,
        Ok(Ok(false)) => 0,
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while sending Matrix read receipt",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_refresh_room_timeline_json(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &mut *handle };
        manager.refresh_room_timeline_json(room_id)
    }));

    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Timeline data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while refreshing Matrix timeline",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_paginate_room_timeline_json(
    handle: *mut MatrixClientManager,
    room_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let room_id = unsafe { read_input(room_id, "Room ID")? };
        let manager = unsafe { &mut *handle };
        manager.paginate_room_timeline_json(room_id)
    }));

    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Timeline data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while paginating room timeline",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_poll_room_timeline_updates_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.poll_room_timeline_updates_json()
    }));

    match result {
        Ok(json) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Timeline update data contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while polling Matrix timeline updates",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_resume_sync(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return 0;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.resume_sync()
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            0
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while resuming Matrix sync",
            );
            0
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_create_space(
    handle: *mut MatrixClientManager,
    name: *const c_char,
    topic: *const c_char,
    parent_space_id: *const c_char,
    is_public: i32,
    avatar_path: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let name = unsafe { read_input(name, "Space name")? };
        let topic = unsafe { read_input(topic, "Space description")? };
        let parent = unsafe { read_input(parent_space_id, "Parent Space ID")? };
        let avatar = unsafe { read_input(avatar_path, "Space avatar path")? };
        let manager = unsafe { &*handle };
        manager.create_space(name, topic, parent, is_public != 0, avatar)
    }));
    match result {
        Ok(Ok(room_id)) => match CString::new(room_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Created Space ID contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while creating Matrix Space",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_create_room(
    handle: *mut MatrixClientManager,
    name: *const c_char,
    topic: *const c_char,
    parent_space_id: *const c_char,
    is_public: i32,
    avatar_path: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_room_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let name = unsafe { read_input(name, "Room name")? };
        let topic = unsafe { read_input(topic, "Room description")? };
        let parent = unsafe { read_input(parent_space_id, "Parent Space ID")? };
        let avatar = unsafe { read_input(avatar_path, "Room avatar path")? };
        let manager = unsafe { &*handle };
        manager.create_room(name, topic, parent, is_public != 0, avatar)
    }));
    match result {
        Ok(Ok(room_id)) => match CString::new(room_id) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_room_error(
                    error_out,
                    "Created room ID contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_room_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_room_error(
                error_out,
                "Unexpected Rust panic while creating Matrix room",
            );
            ptr::null_mut()
        }
    }
}
