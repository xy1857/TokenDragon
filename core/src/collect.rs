//! Read-only adapters. Never persist source paths, raw CLI replies or message text.
use crate::{Batch, Meter, Quota};
use chrono::DateTime;
use rusqlite::{Connection, OpenFlags};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::{self, BufRead, BufReader, Read, Seek, SeekFrom},
    path::{Path, PathBuf},
    time::UNIX_EPOCH,
};

mod codex;
mod live;
mod local;
#[cfg(test)]
mod tests;

const MAX: i64 = 1_000_000_000_000_000;
const MAX_ROW: usize = 4 * 1024 * 1024;

pub use live::cancel;
pub(crate) use live::epoch;

#[derive(Copy, Clone)]
struct Ticket(u64);
impl Ticket {
    fn cancelled(self) -> bool {
        self.0 != epoch()
    }
}

pub fn scan(home: &Path, now: i64, online: bool, cache: &mut Value) -> Batch {
    let ticket = Ticket(epoch());
    let mut batch = Batch::default();
    if !cache.is_object() {
        *cache = json!({});
    }
    codex::scan(home, now, &mut cache["codex"], &mut batch, ticket);
    if !ticket.cancelled() {
        local::scan(home, now, cache, &mut batch, ticket);
    }
    if online && !ticket.cancelled() {
        live::refresh(home, now, ticket.0, &mut batch);
    }
    batch
}

fn stamp(value: &str) -> i64 {
    if let Ok(n) = value.parse::<i64>() {
        return if n > 1_000_000_000_000 { n / 1000 } else { n };
    }
    DateTime::parse_from_rfc3339(value)
        .map(|v| v.timestamp())
        .unwrap_or(0)
}

fn timestamp(value: &Value) -> i64 {
    value
        .as_str()
        .map(stamp)
        .or_else(|| value.as_i64().map(|n| stamp(&n.to_string())))
        .unwrap_or(0)
}

fn digest(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn path_key(path: &Path) -> String {
    digest(path.as_os_str().as_encoded_bytes())
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 512 && !id.chars().any(char::is_control)
}

fn counter(n: i64) -> i64 {
    if (0..=MAX).contains(&n) {
        n
    } else {
        0
    }
}

fn root(home: &Path, env: &str, default: &str) -> PathBuf {
    // A custom/test home can't accidentally access the current user's real clients.
    if dirs::home_dir().as_deref() == Some(home) {
        if let Some(path) = std::env::var_os(env)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
        {
            return path;
        }
    }
    home.join(default)
}

fn walk(ticket: Ticket, path: &Path, depth: u8, visit: &mut impl FnMut(&Path)) {
    if ticket.cancelled() || !fs::symlink_metadata(path).is_ok_and(|m| m.is_dir()) {
        return;
    }
    let Ok(entries) = fs::read_dir(path) else {
        return;
    };
    for file in entries.flatten() {
        if ticket.cancelled() {
            return;
        }
        let Ok(ty) = file.file_type() else { continue };
        if ty.is_dir() && depth > 0 {
            walk(ticket, &file.path(), depth - 1, visit);
        } else if ty.is_file() {
            visit(&file.path());
        }
    }
}

fn read_db(path: &Path) -> Option<Connection> {
    if !fs::symlink_metadata(path).ok()?.is_file() {
        return None;
    }
    let db = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NOFOLLOW,
    )
    .ok()?;
    db.busy_timeout(std::time::Duration::from_millis(800))
        .ok()?;
    db.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;")
        .ok()?;
    Some(db)
}

fn metadata(path: &Path) -> Option<(u64, u64)> {
    let m = fs::symlink_metadata(path).ok()?;
    if !m.is_file() {
        return None;
    }
    Some((
        m.len(),
        m.modified()
            .ok()?
            .duration_since(UNIX_EPOCH)
            .ok()?
            .as_nanos() as u64,
    ))
}

#[derive(Default, Deserialize, Serialize)]
#[serde(default)]
struct Cursor {
    size: u64,
    modified: u64,
    offset: u64,
    anchor: u64,
    digest: String,
    previous: [i64; 4],
    fork: bool,
    fork_start: i64,
    found: bool,
}

fn from_cache(cache: &Value) -> Cursor {
    serde_json::from_value(cache.clone()).unwrap_or_default()
}

// Consume one physical line while retaining at most max bytes. A partial last
// line remains uncommitted. Long transcript rows are skipped without buffering.
fn line(r: &mut impl BufRead, buf: &mut Vec<u8>, max: usize) -> io::Result<Option<u64>> {
    buf.clear();
    let start = epoch();
    let mut len = 0;
    loop {
        if start != epoch() {
            return Err(io::ErrorKind::Interrupted.into());
        }
        let bytes = r.fill_buf()?;
        if bytes.is_empty() {
            return Ok(None);
        }
        let pos = bytes.iter().position(|b| *b == b'\n');
        let take = pos.map_or(bytes.len(), |p| p + 1);
        buf.extend_from_slice(&bytes[..take.min(max - buf.len())]);
        len += take as u64;
        r.consume(take);
        if pos.is_some() {
            return Ok(Some(len));
        }
    }
}

enum Row {
    Skip,
    Count,
    Retry,
    Stop,
}

fn lines(
    ticket: Ticket,
    path: &Path,
    state: &mut Cursor,
    mut read: impl FnMut(&[u8], &mut Cursor) -> Row,
) -> io::Result<()> {
    if ticket.cancelled() {
        return Err(io::ErrorKind::Interrupted.into());
    }
    let (size, modified) = metadata(path).ok_or(io::ErrorKind::InvalidInput)?;
    if state.size == size && state.offset == size && state.modified == modified {
        return Ok(());
    }
    let mut file = BufReader::with_capacity(65536, File::open(path)?);
    let mut row = Vec::new();
    let mut resume = state.offset > 0
        && size >= state.size
        && state.offset <= state.size
        && state.anchor < state.offset
        && (size > state.size || modified == state.modified)
        && !state.digest.is_empty();
    if resume {
        file.seek(SeekFrom::Start(state.anchor))?;
        resume = line(&mut file, &mut row, MAX_ROW)?.is_some() && digest(&row) == state.digest;
    }
    if !resume {
        *state = Cursor::default();
    }
    file.seek(SeekFrom::Start(state.offset))?;
    // Cap reads to the size at open so appends remain eligible next time.
    let mut r = file.take(size - state.offset);
    state.size = size;
    state.modified = modified;
    while let Some(n) = line(&mut r, &mut row, MAX_ROW)? {
        if ticket.cancelled() {
            return Err(io::ErrorKind::Interrupted.into());
        }
        if n <= MAX_ROW as u64 || state.offset == 0 {
            match read(&row, state) {
                Row::Skip => {}
                Row::Count => {
                    state.found = true;
                    state.anchor = state.offset;
                    state.digest = digest(&row);
                }
                Row::Stop => {
                    *state = Cursor::default();
                    break;
                }
                Row::Retry => break,
            }
        }
        state.offset += n;
    }
    Ok(())
}

fn note(out: &mut Batch, source: &str, message: &str) {
    out.notes.insert(source.into(), message.into());
}

fn quota(
    out: &mut Batch,
    source: &str,
    window: &str,
    left: f64,
    reset: i64,
    observed: i64,
    origin: &str,
) {
    if !left.is_finite()
        || !(0.0..=100.0).contains(&left)
        || observed <= 0
        || window.is_empty()
        || window.chars().count() > 90
        || window.chars().any(char::is_control)
    {
        return;
    }
    let q = Quota {
        source: source.into(),
        window: window.into(),
        remaining: left.floor(),
        observed,
        reset: if (1..253_402_300_800).contains(&reset) {
            reset
        } else {
            0
        },
        origin: origin.into(),
    };
    if let Some(old) = out
        .quotas
        .iter_mut()
        .find(|w| w.source == source && w.window == window)
    {
        if old.observed <= observed {
            *old = q;
        }
    } else {
        out.quotas.push(q);
    }
}
