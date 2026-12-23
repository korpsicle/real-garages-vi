//! From phone-kit 0.3.0 by dazacode (MIT OR Apache-2.0, third_party/phone-kit), cut down to what Sunshine needs.
//!
//! Apps live in `scripts/real_garages_phone/apps/<id>/` with an `app.json`:
//! `{"label": "Sunshine", "entry": "index.html", "icon": "icon.png"}` (entry and icon optional).
//! The folder name is the app's id: lowercase letters, digits and `-`.

use std::path::Path;

use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Deserialize)]
struct Manifest {
    label: String,
    #[serde(default)]
    entry: Option<String>,
    #[serde(default)]
    icon: Option<String>,
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 40 && id.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

fn safe_file(name: &str) -> bool {
    !name.is_empty() && !name.contains("..") && !name.starts_with(['/', '\\']) && !name.contains(':')
}

fn read(root: &Path, id: &str) -> Option<Manifest> {
    if !valid_id(id) {
        return None;
    }
    let text = std::fs::read_to_string(root.join("apps").join(id).join("app.json")).ok()?;
    match serde_json::from_str::<Manifest>(text.trim_start_matches('\u{feff}')) {
        Ok(m) => Some(m),
        Err(e) => {
            crate::log(format!("apps/{id}/app.json: {e}"));
            None
        }
    }
}

/// Every app, sorted by id, as the runtime wants it: id, label and the icon's path inside scripts\.
pub fn scan(root: &Path) -> Vec<Value> {
    let mut ids: Vec<String> = std::fs::read_dir(root.join("apps"))
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.path().is_dir())
        .filter_map(|e| e.file_name().into_string().ok())
        .collect();
    ids.sort();
    let mut list = Vec::new();
    for id in ids {
        let Some(m) = read(root, &id) else { continue };
        let entry = m.entry.clone().unwrap_or_else(|| "index.html".into());
        if !safe_file(&entry) || !root.join("apps").join(&id).join(&entry).is_file() {
            crate::log(format!("apps/{id}: entry {entry} is missing"));
            continue;
        }
        let icon = m
            .icon
            .filter(|i| safe_file(i) && root.join("apps").join(&id).join(i).is_file())
            .map(|i| format!("real_garages_phone/apps/{id}/{i}"));
        list.push(json!({"id": id, "label": m.label, "icon": icon}));
    }
    list
}

/// The page an app opens with, if the app exists.
pub fn entry(root: &Path, id: &str) -> Option<String> {
    let m = read(root, id)?;
    let entry = m.entry.unwrap_or_else(|| "index.html".into());
    (safe_file(&entry) && root.join("apps").join(id).join(&entry).is_file()).then_some(entry.replace('\\', "/"))
}
