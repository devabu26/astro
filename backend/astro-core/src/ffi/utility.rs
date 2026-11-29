use super::*;


#[no_mangle]
pub unsafe extern "C" fn astro_string_free(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}
