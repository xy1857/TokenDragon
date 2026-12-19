//! Fixed executables in documented install locations only. All calls use
//! explicit argument vectors and a clean working directory, never a shell.
use super::*;
use std::{
    io::Write,
    process::{Child, Command, Stdio},
    sync::{
        atomic::{AtomicU64, Ordering},
        mpsc, Mutex,
    },
    time::{Duration, Instant},
};
use wait_timeout::ChildExt;

static GENERATION: AtomicU64 = AtomicU64::new(0);
static ACTIVE: Mutex<Option<Child>> = Mutex::new(None);

pub(crate) fn epoch() -> u64 {
    GENERATION.load(Ordering::SeqCst)
}

fn reap(child: &mut Child) {
    if !matches!(child.wait_timeout(Duration::from_millis(120)), Ok(Some(_))) {
        let _ = child.kill();
        let _ = child.wait();
    }
}

/// Both desktop clients call this on pause and exit. Reap the process even
/// when its stdout is blocked, without waiting for the main request deadline.
pub fn cancel() {
    GENERATION.fetch_add(1, Ordering::SeqCst);
    if let Ok(mut guard) = ACTIVE.lock() {
        if let Some(mut child) = guard.take() {
            reap(&mut child);
        }
    }
}

fn resolve(home: &Path, name: &str) -> Option<PathBuf> {
    let file = format!("{}{}", name, std::env::consts::EXE_SUFFIX);
    let mut candidates = vec![home.join(".local/bin").join(&file)];
    if cfg!(windows) {
        let target = if cfg!(target_arch = "aarch64") {
            "aarch64-pc-windows-msvc"
        } else {
            "x86_64-pc-windows-msvc"
        };
        let pkg = if cfg!(target_arch = "aarch64") {
            "codex-win32-arm64"
        } else {
            "codex-win32-x64"
        };
        if name == "codex" {
            candidates.push(home.join("AppData/Local/Programs/Codex/resources/codex.exe"));
            let npm = home.join("AppData/Roaming/npm/node_modules/@openai/codex");
            for base in [npm.join("node_modules/@openai").join(pkg), npm] {
                candidates.push(base.join("vendor").join(target).join("codex/codex.exe"));
            }
        } else {
            candidates.push(home.join("AppData/Local/Programs/Antigravity/bin/agy.exe"));
            candidates.push(home.join(".antigravity/bin/agy.exe"));
        }
    } else {
        for prefix in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
            candidates.push(Path::new(prefix).join(&file));
        }
        if name == "agy" {
            candidates.push(home.join(".antigravity/bin/agy"));
        }
    }
    candidates
        .into_iter()
        .find(|p| p.is_absolute() && p.is_file())
}

fn talk(mut input: impl Write, output: impl Read, codex: bool) -> Option<Value> {
    let mut out = BufReader::new(output.take(1_048_577));
    if !codex {
        drop(input);
        let mut bytes = Vec::new();
        out.read_to_end(&mut bytes).ok()?;
        if bytes.len() > 1_048_576 {
            return None;
        }
        return serde_json::from_slice(&bytes).ok();
    }
    let mut bytes = Vec::new();
    for id in [1, 2] {
        let method = if id == 1 {
            "initialize"
        } else {
            "account/rateLimits/read"
        };
        let params = if id == 1 {
            json!({"clientInfo":{"name":"token_dragon","title":"TokenDragon","version":env!("CARGO_PKG_VERSION")}})
        } else {
            writeln!(input, "{}", json!({"method":"initialized"})).ok()?;
            json!({})
        };
        writeln!(
            input,
            "{}",
            json!({"id":id,"method":method,"params":params})
        )
        .ok()?;
        input.flush().ok()?;
        loop {
            let n = line(&mut out, &mut bytes, 1_048_576).ok()??;
            if n > 1_048_576 {
                return None;
            }
            let msg: Value = serde_json::from_slice(&bytes).ok()?;
            if msg["id"] != id || !msg["method"].is_null() {
                continue;
            }
            if !msg["error"].is_null() || !msg["result"].is_object() {
                return None;
            }
            if id == 2 {
                return Some(msg["result"].clone());
            }
            break;
        }
    }
    None
}

fn invoke(home: &Path, name: &str, generation: u64) -> Option<Value> {
    let binary = resolve(home, name)?;
    let codex = name == "codex";
    let mut cmd = Command::new(binary);
    if codex {
        cmd.arg("app-server");
    } else {
        cmd.args(["usage", "--json"]);
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
    }
    let mut active = ACTIVE.lock().ok()?;
    if generation != epoch() || active.is_some() {
        return None;
    }
    let mut child = cmd
        .current_dir(home)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let (Some(input), Some(output)) = (child.stdin.take(), child.stdout.take()) else {
        reap(&mut child);
        return None;
    };
    let pid = child.id();
    *active = Some(child);
    drop(active);
    let (tx, rx) = mpsc::channel();
    let _ = std::thread::Builder::new()
        .name("quota-stdio".into())
        .spawn(move || {
            let _ = tx.send(talk(input, output, codex));
        });
    let deadline = Instant::now() + Duration::from_secs(9);
    let value = loop {
        if epoch() != generation || Instant::now() >= deadline {
            break None;
        }
        match rx.recv_timeout(Duration::from_millis(100)) {
            Ok(v) => break v,
            Err(mpsc::RecvTimeoutError::Disconnected) => break None,
            _ => {}
        }
    };
    let mut active = ACTIVE.lock().ok()?;
    if active.as_ref().is_some_and(|c| c.id() == pid) {
        if let Some(mut child) = active.take() {
            reap(&mut child);
        }
    }
    if generation == epoch() {
        value
    } else {
        None
    }
}

fn first<'a>(v: &'a Value, keys: &[&str]) -> Option<&'a Value> {
    keys.iter().find_map(|k| v.get(*k))
}

fn agy(out: &mut Batch, v: &Value, name: &str, now: i64, depth: usize) {
    if depth > 5 || v["disabled"] == true || out.quotas.len() >= 128 {
        return;
    }
    if let Value::Array(rows) = v {
        for row in rows.iter().take(128) {
            agy(out, row, name, now, depth + 1);
        }
        return;
    }
    let label = first(
        v,
        &[
            "bucket_id",
            "bucketId",
            "quotaId",
            "quota_id",
            "group",
            "groupName",
            "modelGroup",
            "model_group",
            "name",
            "id",
        ],
    )
    .and_then(Value::as_str)
    .unwrap_or(name);
    let label =
        if let Some(window) = first(v, &["limit", "window", "limitName"]).and_then(Value::as_str) {
            format!("{label} {window}")
        } else {
            label.into()
        };
    let fraction = first(v, &["remaining_fraction", "remainingFraction"]).and_then(Value::as_f64);
    let percentage = first(
        v,
        &[
            "remaining_percentage",
            "remaining_percent",
            "remainingPercent",
            "remainingPercentage",
        ],
    )
    .and_then(Value::as_f64);
    let reset = first(
        v,
        &[
            "reset_time",
            "resetTime",
            "resets_at",
            "resetsAt",
            "reset_at",
            "resetAt",
        ],
    )
    .map(timestamp)
    .unwrap_or_default();
    let left = fraction.map(|f| f * 100.0).or(percentage).or_else(|| {
        v.get("remaining")?
            .as_str()?
            .trim()
            .strip_suffix('%')?
            .parse()
            .ok()
    });
    if let Some(n) = left {
        if label.len() <= 90
            && label
                .chars()
                .all(|c| c.is_alphanumeric() || " -_./()".contains(c))
        {
            quota(out, "antigravity", &label, n, reset, now, "agy");
        }
        return;
    }
    for key in [
        "result",
        "response",
        "data",
        "quota",
        "quotas",
        "limits",
        "modelQuotas",
        "model_quotas",
        "groups",
        "buckets",
    ] {
        if let Some(child) = v.get(key) {
            if let Some(o) = child.as_object() {
                agy(out, child, &label, now, depth + 1);
                if ["quota", "quotas", "buckets", "limits"].contains(&key) {
                    for (id, item) in o.iter().take(128) {
                        if item.is_object() {
                            agy(out, item, id, now, depth + 1);
                        }
                    }
                }
            } else if let Some(text) = child.as_str() {
                if let Ok(nested) = serde_json::from_str::<Value>(text) {
                    agy(out, &nested, &label, now, depth + 1);
                }
            } else if child.is_array() {
                agy(out, child, &label, now, depth + 1);
            }
        }
    }
}

pub(super) fn refresh(home: &Path, now: i64, generation: u64, out: &mut Batch) {
    if dirs::home_dir().as_deref() != Some(home) {
        return;
    }
    if !cfg!(target_os = "macos") {
        if let Some(reply) = invoke(home, "codex", generation) {
            let limits = reply["rateLimitsByLimitId"]
                .get("codex")
                .unwrap_or(&reply["rateLimits"]);
            codex::limits(limits, now, "client", out);
        }
    }
    if let Some(reply) = invoke(home, "agy", generation) {
        agy(out, &reply, "", now, 0);
        if out.quotas.iter().any(|q| q.origin == "agy") {
            note(out, "antigravity", "官方 CLI 额度");
        } else if !out.quotas.iter().any(|q| q.source == "antigravity") {
            note(out, "antigravity", "未返回可识别的百分比");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn quota_percentages_only() {
        let mut result = Batch::default();
        agy(
            &mut result,
            &json!({"quota":{"gemini-weekly":{"remaining_fraction":0.85,"reset_time":"2026-07-06T07:50:32Z"},"n":{"remaining_amount":13}}}),
            "",
            1000,
            0,
        );
        assert_eq!(result.quotas.len(), 1);
        assert_eq!(result.quotas[0].remaining, 85.);
        assert!(result.quotas[0].reset > 0);
    }
    #[test]
    fn quota_stdio_skips_notifications() {
        let mut input = Vec::new();
        let output=b"{\"id\":1,\"result\":{}}\n{\"method\":\"banner\"}\n{\"id\":2,\"result\":{\"rateLimits\":{}}}\n";
        let result = talk(&mut input, &output[..], true).unwrap();
        assert_eq!(result, json!({"rateLimits":{}}));
        assert!(String::from_utf8(input)
            .unwrap()
            .contains("account/rateLimits/read"));
    }
}
