// ---------------------------------------------------------------------------
// build.rs — Embeds the ARKUI3_SFX_KEY into the launcher binary.
//
// The key is a 256-bit (32-byte) AES-GCM key, provided as 64 hex chars.
// If the env var is unset, a development-only default is used.
//
//   export ARKUI3_SFX_KEY="abcdef0123456789..."
//   cargo build --release
//
// The same key must be passed to `pack.mjs --encrypt-key <hex>` when
// packaging the payload.
// ---------------------------------------------------------------------------

use sha2::{Digest, Sha256};

fn main() {
    // Read the key from environment or derive a dev default.
    let key_hex = match std::env::var("ARKUI3_SFX_KEY") {
        Ok(k) => {
            let k = k.trim().to_string();
            // Strip optional 0x prefix
            let k = k.strip_prefix("0x").unwrap_or(&k).to_string();
            if k.len() != 64 {
                panic!(
                    "ARKUI3_SFX_KEY must be exactly 64 hex chars (256 bits), got {} chars",
                    k.len()
                );
            }
            k
        }
        Err(_) => {
            // Dev default: SHA-256("arkui3-sfx-dev-key").
            let hash = Sha256::digest(b"arkui3-sfx-dev-key");
            hex::encode(hash)
        }
    };

    let key_bytes: Vec<u8> = (0..key_hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&key_hex[i..i + 2], 16).unwrap())
        .collect();

    assert_eq!(key_bytes.len(), 32);

    // Write a generated .rs file with the key constant.
    let out_dir = std::env::var("OUT_DIR").expect("OUT_DIR not set");
    let dest = std::path::Path::new(&out_dir).join("builtin_key.rs");
    std::fs::write(
        &dest,
        format!("pub const ARKUI3_SFX_KEY_BYTES: [u8; 32] = {:?};", key_bytes),
    )
    .expect("failed to write builtin_key.rs");

    // Rerun build.rs only when the key env var changes.
    println!("cargo:rerun-if-env-changed=ARKUI3_SFX_KEY");
}
