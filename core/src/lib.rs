//! TokenDragon's local metering and portable save engine.
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::path::Path;

mod collect;

pub const SOURCES: [&str; 6] = [
    "codex",
    "claude",
    "opencode",
    "cursor",
    "antigravity",
    "grok",
];

#[derive(Default, Debug, Clone)]
pub struct Meter {
    pub source: String,
    pub id: String,
    pub start: i64,
    pub end: i64,
    pub ts: i64,
    pub input: i64,
    pub output: i64,
    pub cached: i64,
    pub cli: bool,
    pub baseline: bool,
}
#[derive(Default, Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Quota {
    pub source: String,
    pub window: String,
    pub remaining: f64,
    pub reset: i64,
    pub observed: i64,
    pub origin: String,
}
#[derive(Default, Debug)]
pub struct Batch {
    pub meters: Vec<Meter>,
    pub quotas: Vec<Quota>,
    pub notes: BTreeMap<String, String>,
}

mod ledger;
use ledger::*;
mod reminders;
mod storage;
mod translations;

use std::ffi::{c_char, CStr, CString};
use std::panic::catch_unwind;

pub fn run(dir: &Path, request: &str) -> String {
    let mut response = match catch_unwind(|| storage::request(dir, request)) {
        Ok(Ok(report)) => report,
        Ok(Err(message)) => json!({"ok":false,"error":message}),
        Err(_) => json!({"ok":false,"error":"统计引擎异常，未完成操作"}),
    };
    // Translate the response only. Old clients and existing SQLite notes keep
    // working without a rescan when a paused user changes the interface language.
    if serde_json::from_str::<Value>(request).is_ok_and(|r| r["language"] == "en") {
        translations::english(&mut response);
    }
    response.to_string()
}

/// All checks use isolated temporary storage, never the user's home.
pub fn self_test() -> bool {
    catch_unwind(|| storage::exercise().is_ok()).unwrap_or(false)
}

/// # Safety
/// Both inputs must be valid NUL-terminated UTF-8 strings. Free the return with td_release.
#[no_mangle]
pub unsafe extern "C" fn td_request(dir: *const c_char, request: *const c_char) -> *mut c_char {
    if dir.is_null() || request.is_null() {
        return std::ptr::null_mut();
    }
    let (Ok(dir), Ok(req)) = (
        CStr::from_ptr(dir).to_str(),
        CStr::from_ptr(request).to_str(),
    ) else {
        return std::ptr::null_mut();
    };
    CString::new(run(Path::new(dir), req)).map_or(std::ptr::null_mut(), CString::into_raw)
}

/// # Safety
/// The pointer must come from td_request and must not have been released.
#[no_mangle]
pub unsafe extern "C" fn td_release(data: *mut c_char) {
    if !data.is_null() {
        drop(CString::from_raw(data))
    }
}
#[no_mangle]
pub extern "C" fn td_test() -> bool {
    self_test()
}

/// Stop a running provider query before shutdown or pause.
pub fn cancel() {
    collect::cancel()
}
#[no_mangle]
pub extern "C" fn td_cancel() {
    cancel()
}

#[cfg(test)]
mod ledger_tests;
