use super::*;

use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::{aead::{Aead, KeyInit}, XChaCha20Poly1305, XNonce};
use serde::{Deserialize, Serialize};
use zeroize::Zeroize;

const PIN_MIN_LENGTH: usize = 6;
const SALT_LENGTH: usize = 16;
const NONCE_LENGTH: usize = 24;
const KEY_LENGTH: usize = 32;

fn pin_kdf(pin: &str, salt: &[u8]) -> Result<[u8; KEY_LENGTH], String> {
    if pin.len() < PIN_MIN_LENGTH || !pin.bytes().all(|byte| byte.is_ascii_digit()) {
        return Err("PIN must contain at least six digits".to_string());
    }
    let params = Params::new(65_536, 3, 1, Some(KEY_LENGTH))
        .map_err(|error| format!("Invalid PIN KDF parameters: {error}"))?;
    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    let mut key = [0u8; KEY_LENGTH];
    argon2.hash_password_into(pin.as_bytes(), salt, &mut key)
        .map_err(|error| format!("Could not derive PIN key: {error}"))?;
    Ok(key)
}

fn encode_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0x0f) as usize] as char);
    }
    output
}

fn decode_hex(value: &str) -> Result<Vec<u8>, String> {
    if value.len() % 2 != 0 {
        return Err("PIN credential envelope is malformed".to_string());
    }
    let mut output = Vec::with_capacity(value.len() / 2);
    for pair in value.as_bytes().chunks_exact(2) {
        let digit = |byte: u8| -> Option<u8> {
            match byte {
                b'0'..=b'9' => Some(byte - b'0'),
                b'a'..=b'f' => Some(byte - b'a' + 10),
                b'A'..=b'F' => Some(byte - b'A' + 10),
                _ => None,
            }
        };
        let high = digit(pair[0]).ok_or_else(|| "PIN credential envelope is malformed".to_string())?;
        let low = digit(pair[1]).ok_or_else(|| "PIN credential envelope is malformed".to_string())?;
        output.push((high << 4) | low);
    }
    Ok(output)
}

#[derive(Serialize, Deserialize)]
struct PinEnvelope {
    version: u32,
    kdf: String,
    salt: String,
    nonce: String,
    ciphertext: String,
}

fn wrap_passphrase(passphrase: &str, pin: &str) -> Result<String, String> {
    if passphrase.is_empty() {
        return Err("Storage passphrase must not be empty".to_string());
    }
    let mut salt = [0u8; SALT_LENGTH];
    let mut nonce = [0u8; NONCE_LENGTH];
    getrandom::getrandom(&mut salt).map_err(|error| format!("Could not generate PIN salt: {error}"))?;
    getrandom::getrandom(&mut nonce).map_err(|error| format!("Could not generate PIN nonce: {error}"))?;

    let mut key = pin_kdf(pin, &salt)?;
    let cipher = XChaCha20Poly1305::new((&key).into());
    let encrypted = cipher.encrypt(XNonce::from_slice(&nonce), passphrase.as_bytes());
    key.zeroize();
    let encrypted = encrypted
        .map_err(|_| "Could not protect the storage passphrase".to_string())?;

    let envelope = PinEnvelope {
        version: 1,
        kdf: "argon2id-m=65536,t=3,p=1".to_string(),
        salt: encode_hex(&salt),
        nonce: encode_hex(&nonce),
        ciphertext: encode_hex(&encrypted),
    };
    serde_json::to_string(&envelope)
        .map_err(|error| format!("Could not encode PIN credential: {error}"))
}

fn unwrap_passphrase(pin: &str, encoded: &str) -> Result<String, String> {
    let envelope: PinEnvelope = serde_json::from_str(encoded)
        .map_err(|_| "PIN credential envelope is invalid".to_string())?;
    if envelope.version != 1 || envelope.kdf != "argon2id-m=65536,t=3,p=1" {
        return Err("PIN credential uses an unsupported format".to_string());
    }
    let salt = decode_hex(&envelope.salt)?;
    let nonce = decode_hex(&envelope.nonce)?;
    let ciphertext = decode_hex(&envelope.ciphertext)?;
    if salt.len() != SALT_LENGTH || nonce.len() != NONCE_LENGTH || ciphertext.len() < 16 {
        return Err("PIN credential envelope is malformed".to_string());
    }

    let mut key = pin_kdf(pin, &salt)?;
    let cipher = XChaCha20Poly1305::new((&key).into());
    let plaintext = cipher.decrypt(XNonce::from_slice(&nonce), ciphertext.as_ref());
    key.zeroize();
    let plaintext = plaintext
        .map_err(|_| "Incorrect PIN or damaged PIN credential".to_string())?;
    let passphrase = match String::from_utf8(plaintext) {
        Ok(value) => value,
        Err(error) => {
            let mut bytes = error.into_bytes();
            bytes.zeroize();
            return Err("Recovered storage credential is not valid UTF-8".to_string());
        }
    };
    if passphrase.is_empty() {
        return Err("Recovered storage credential is empty".to_string());
    }
    Ok(passphrase)
}

#[no_mangle]
pub unsafe extern "C" fn astro_storage_pin_wrap(
    passphrase: *const c_char, pin: *const c_char,
    envelope_out: *mut *mut c_char, error_out: *mut *mut c_char,
) -> i32 {
    if !envelope_out.is_null() { *envelope_out = ptr::null_mut(); }
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let passphrase = read_input(passphrase, "Storage passphrase")?;
        let pin = read_input(pin, "PIN")?;
        wrap_passphrase(passphrase, pin)
    }));
    match result {
        Ok(Ok(value)) => match CString::new(value) {
            Ok(value) if !envelope_out.is_null() => { *envelope_out = value.into_raw(); 1 }
            _ => { set_error(error_out, "Could not return PIN credential envelope"); -1 }
        },
        Ok(Err(message)) => { set_error(error_out, &message); -1 }
        Err(_) => { set_error(error_out, "Unexpected error while protecting storage credential"); -1 }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_storage_pin_unwrap(
    pin: *const c_char, envelope: *const c_char,
    passphrase_out: *mut *mut c_char, error_out: *mut *mut c_char,
) -> i32 {
    if !passphrase_out.is_null() { *passphrase_out = ptr::null_mut(); }
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let pin = read_input(pin, "PIN")?;
        let envelope = read_input(envelope, "PIN credential envelope")?;
        unwrap_passphrase(pin, envelope)
    }));
    match result {
        Ok(Ok(mut value)) => {
            let output = CString::new(value.as_bytes());
            value.zeroize();
            match output {
                Ok(output) if !passphrase_out.is_null() => { *passphrase_out = output.into_raw(); 1 }
                _ => { set_error(error_out, "Could not return recovered storage credential"); -1 }
            }
        }
        Ok(Err(message)) => { set_error(error_out, &message); -1 }
        Err(_) => { set_error(error_out, "Unexpected error while recovering storage credential"); -1 }
    }
}


#[no_mangle]
pub unsafe extern "C" fn astro_storage_pin_secret_free(value: *mut c_char) {
    if value.is_null() {
        return;
    }
    let value = CString::from_raw(value);
    let mut bytes = value.into_bytes_with_nul();
    bytes.zeroize();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pin_wrap_round_trip() {
        let envelope = wrap_passphrase("existing-storage-passphrase", "123456").unwrap();
        assert_eq!(unwrap_passphrase("123456", &envelope).unwrap(), "existing-storage-passphrase");
    }

    #[test]
    fn rejects_short_or_non_numeric_pins() {
        assert!(wrap_passphrase("secret", "12345").is_err());
        assert!(wrap_passphrase("secret", "12a456").is_err());
    }

    #[test]
    fn rejects_wrong_pin_and_tampering() {
        let envelope = wrap_passphrase("secret", "123456").unwrap();
        assert!(unwrap_passphrase("654321", &envelope).is_err());
        let mut parsed: PinEnvelope = serde_json::from_str(&envelope).unwrap();
        let replacement = if parsed.ciphertext.starts_with('0') { "1" } else { "0" };
        parsed.ciphertext.replace_range(0..1, replacement);
        assert!(unwrap_passphrase("123456", &serde_json::to_string(&parsed).unwrap()).is_err());
    }
}
