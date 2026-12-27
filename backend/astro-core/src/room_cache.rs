use matrix_sdk_store_encryption::StoreCipher;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

const MAGIC: &[u8; 8] = b"ASTROROM";
const HEADER_SIZE: usize = 16;
const MAX_FILE_SIZE: usize = 16 * 1024 * 1024;
static TEMP_COUNTER: AtomicU64 = AtomicU64::new(0);

fn cache_path(directory: &Path) -> PathBuf {
    directory.join("astro-room-cache.bin")
}

fn decode_file(data: &[u8]) -> Result<(&[u8], &[u8]), String> {
    if data.len() < HEADER_SIZE || &data[..8] != MAGIC {
        return Err("Invalid encrypted room cache".into());
    }
    let export_len = u32::from_le_bytes(data[8..12].try_into().unwrap()) as usize;
    let encrypted_len = u32::from_le_bytes(data[12..16].try_into().unwrap()) as usize;
    let expected_len = HEADER_SIZE
        .checked_add(export_len)
        .and_then(|length| length.checked_add(encrypted_len))
        .ok_or("Invalid encrypted room cache lengths")?;
    if expected_len != data.len() || expected_len > MAX_FILE_SIZE {
        return Err("Invalid encrypted room cache lengths".into());
    }
    let export_end = HEADER_SIZE + export_len;
    Ok((&data[HEADER_SIZE..export_end], &data[export_end..]))
}

fn read_file(path: &Path) -> Result<Vec<u8>, String> {
    let mut file = fs::File::open(path)
        .map_err(|error| format!("Could not read encrypted room cache: {error}"))?;
    let size = file
        .metadata()
        .map_err(|error| format!("Could not inspect encrypted room cache: {error}"))?
        .len();
    if size > MAX_FILE_SIZE as u64 {
        return Err("Encrypted room cache is too large".into());
    }
    let mut data = Vec::with_capacity(size as usize);
    file.read_to_end(&mut data)
        .map_err(|error| format!("Could not read encrypted room cache: {error}"))?;
    Ok(data)
}

fn write_atomic(path: &Path, data: &[u8]) -> Result<(), String> {
    let parent = path
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent)
        .map_err(|error| format!("Could not create room cache directory: {error}"))?;
    let file_name = path
        .file_name()
        .ok_or("Invalid room cache path")?
        .to_string_lossy();
    let counter = TEMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let temporary_path = parent.join(format!(
        ".{file_name}.{}.{}.tmp",
        std::process::id(),
        counter
    ));

    let result = (|| {
        let mut options = OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let mut file = options
            .open(&temporary_path)
            .map_err(|error| format!("Could not create temporary room cache: {error}"))?;
        file.write_all(data)
            .map_err(|error| format!("Could not write room cache: {error}"))?;
        file.sync_all()
            .map_err(|error| format!("Could not sync room cache: {error}"))?;
        fs::rename(&temporary_path, path)
            .map_err(|error| format!("Could not replace room cache: {error}"))?;
        if let Ok(directory) = fs::File::open(parent) {
            let _ = directory.sync_all();
        }
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temporary_path);
    }
    result
}

pub fn load_room_cache(directory: &Path, passphrase: &str) -> Result<Option<String>, String> {
    let path = cache_path(directory);
    let data = match read_file(&path) {
        Ok(data) => data,
        Err(_) if !path.exists() => return Ok(None),
        Err(error) => return Err(error),
    };
    let (export, encrypted) = decode_file(&data)?;
    let cipher = StoreCipher::import(passphrase, export)
        .map_err(|_| "Could not unlock encrypted room cache".to_string())?;
    let json: String = cipher
        .decrypt_value(encrypted)
        .map_err(|_| "Could not decrypt cached Matrix rooms".to_string())?;
    let value: serde_json::Value = serde_json::from_str(&json)
        .map_err(|_| "Cached Matrix room data is invalid".to_string())?;
    if !value.get("rooms").map_or(false, |rooms| rooms.is_array()) {
        return Err("Cached Matrix room data has an invalid structure".into());
    }
    Ok(Some(json))
}

pub fn save_room_cache(directory: &Path, passphrase: &str, json: &str) -> Result<(), String> {
    if passphrase.is_empty() {
        return Err("Storage passphrase must not be empty".into());
    }
    let value: serde_json::Value = serde_json::from_str(json)
        .map_err(|_| "Matrix room snapshot is not valid JSON".to_string())?;
    if !value.get("rooms").map_or(false, |rooms| rooms.is_array()) {
        return Err("Matrix room snapshot has an invalid structure".into());
    }
    let cipher = StoreCipher::new()
        .map_err(|error| format!("Could not create room cache encryption: {error}"))?;
    let export = cipher
        .export(passphrase)
        .map_err(|error| format!("Could not protect room cache encryption key: {error}"))?;
    let encrypted = cipher
        .encrypt_value(&json.to_owned())
        .map_err(|error| format!("Could not encrypt Matrix room snapshot: {error}"))?;
    let export_len =
        u32::try_from(export.len()).map_err(|_| "Room cache encryption key is too large")?;
    let encrypted_len = u32::try_from(encrypted.len())
        .map_err(|_| "Encrypted Matrix room snapshot is too large")?;
    let total = HEADER_SIZE
        .checked_add(export.len())
        .and_then(|length| length.checked_add(encrypted.len()))
        .ok_or("Encrypted Matrix room snapshot is too large")?;
    if total > MAX_FILE_SIZE {
        return Err("Encrypted Matrix room snapshot is too large".into());
    }
    let mut data = Vec::with_capacity(total);
    data.extend_from_slice(MAGIC);
    data.extend_from_slice(&export_len.to_le_bytes());
    data.extend_from_slice(&encrypted_len.to_le_bytes());
    data.extend_from_slice(&export);
    data.extend_from_slice(&encrypted);
    write_atomic(&cache_path(directory), &data)
}

pub fn delete_room_cache(directory: &Path) -> Result<(), String> {
    match fs::remove_file(cache_path(directory)) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(format!("Could not delete encrypted room cache: {error}")),
    }
}
