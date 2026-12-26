//! Generates the migration registry from `migrations/`, sorted by version.
//!
//! Any `V<int>__*.sql` name builds; the rule that new versions are UTC
//! timestamps is enforced by the unit tests in `src/migrations.rs`.

use std::error::Error;
use std::fmt::Write as _;
use std::path::PathBuf;

fn main() -> Result<(), Box<dyn Error>> {
    println!("cargo:rerun-if-changed=migrations");
    let manifest = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR")?);
    let mut files = Vec::new();
    for entry in std::fs::read_dir(manifest.join("migrations"))? {
        let name = entry?
            .file_name()
            .into_string()
            .map_err(|name| format!("migration name is not UTF-8: {name:?}"))?;
        if !name.ends_with(".sql") {
            continue;
        }
        let version: i64 = name
            .strip_prefix('V')
            .and_then(|rest| rest.split_once("__"))
            .and_then(|(version, _)| version.parse().ok())
            .ok_or_else(|| format!("migration {name} is not named V<version>__<name>.sql"))?;
        files.push((version, name));
    }
    files.sort();
    let mut registry = String::from("&[\n");
    for (version, name) in files {
        writeln!(registry, "    migration!({version}, {name:?}),")?;
    }
    registry.push(']');
    let out = PathBuf::from(std::env::var("OUT_DIR")?);
    std::fs::write(out.join("migrations.rs"), registry)?;
    Ok(())
}
