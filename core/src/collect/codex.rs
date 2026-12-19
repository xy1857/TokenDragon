use super::*;
use regex::bytes::Regex;
use std::sync::LazyLock;

struct Thread {
    id: String,
    path: PathBuf,
    cli: bool,
    total: i64,
    updated: i64,
}

fn threads(dir: &Path, ticket: Ticket) -> Option<Vec<Thread>> {
    let db_file = fs::read_dir(dir)
        .ok()?
        .flatten()
        .filter_map(|e| {
            let name = e.file_name().into_string().ok()?;
            let version = name
                .strip_prefix("state_")?
                .strip_suffix(".sqlite")?
                .parse::<u32>()
                .ok()?;
            e.file_type().ok()?.is_file().then_some((version, e.path()))
        })
        .max_by_key(|e| e.0)?
        .1;
    let db = read_db(&db_file)?;
    let has = |table: &str, column: &str| -> bool {
        db.query_row(
            "SELECT 1 FROM pragma_table_info(?1) WHERE name=?2",
            [table, column],
            |_| Ok(()),
        )
        .is_ok()
    };
    let updated = if has("threads", "updated_at") {
        "coalesce(updated_at,0)"
    } else {
        "0"
    };
    let mut sql = format!("SELECT id,coalesce(rollout_path,''),source,tokens_used,{updated} FROM threads WHERE (source='cli' OR (source='vscode' AND originator='Codex Desktop'))");
    if has("threads", "thread_source") {
        sql.push_str(" AND (thread_source IS NULL OR thread_source='user')");
    }
    if has("threads", "attached_thread_parent_id") {
        sql.push_str(" AND attached_thread_parent_id IS NULL");
    }
    if has("thread_spawn_edges", "child_thread_id") {
        sql.push_str(
            " AND NOT EXISTS (SELECT 1 FROM thread_spawn_edges WHERE child_thread_id=threads.id)",
        );
    }
    let mut st = db.prepare(&sql).ok()?;
    let mut rows = st.query([]).ok()?;
    let mut result = Vec::new();
    while let Some(row) = rows.next().ok()? {
        if ticket.cancelled() {
            return None;
        }
        let (Ok(id), Ok(total)) = (row.get::<_, String>(0), row.get::<_, i64>(3)) else {
            continue;
        };
        if !valid_id(&id) || !(0..=MAX).contains(&total) {
            continue;
        }
        let updated = row.get::<_, f64>(4).unwrap_or(0.0) as i64;
        result.push(Thread {
            id,
            total,
            path: PathBuf::from(row.get::<_, String>(1).unwrap_or_default()),
            cli: row.get::<_, String>(2).ok()? == "cli",
            updated: if updated > 1_000_000_000_000 {
                updated / 1000
            } else {
                updated
            },
        });
    }
    Some(result)
}

/// Match the event discriminator before decoding a metering record. A quoted
/// token_count example in a user message must never be parsed or counted.
static EVENT: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
    r#"^\s*\{(?:\s*"(?:timestamp|ordinal)"\s*:\s*(?:"[^"]*"|\d+)\s*,)*\s*"type"\s*:\s*"event_msg"\s*,\s*"payload"\s*:\s*\{\s*"type"\s*:\s*"token_count""#).unwrap()
});
static META: LazyLock<Regex> = LazyLock::new(|| Regex::new(r#""id"\s*:\s*"([^"]+)""#).unwrap());
static FORK: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r#""forked_from_id"\s*:\s*"[^"]+""#).unwrap());
static TIME: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r#""timestamp"\s*:\s*"([^"]+)""#).unwrap());

fn counts(v: &Value) -> [i64; 4] {
    let get = |k: &str| counter(v[k].as_i64().unwrap_or_default());
    let total = get("total_tokens");
    let input = get("input_tokens").min(total);
    [
        total,
        input,
        get("output_tokens").min(total),
        get("cached_input_tokens").min(input),
    ]
}

fn parse_row(bytes: &[u8], cursor: &mut Cursor, row: &Thread, now: i64, out: &mut Batch) -> Row {
    if cursor.offset == 0 {
        let meta = &bytes[..bytes.len().min(2048)];
        if !meta[..meta.len().min(200)]
            .windows(14)
            .any(|s| s == b"\"session_meta\"")
            || META.captures(meta).as_ref().map(|cap| &cap[1]) != Some(row.id.as_bytes())
        {
            return Row::Stop;
        }
        cursor.fork = FORK.is_match(meta);
        if cursor.fork {
            cursor.fork_start = TIME
                .captures(meta)
                .and_then(|c| std::str::from_utf8(&c[1]).ok().map(stamp))
                .unwrap_or_default();
        }
        return Row::Skip;
    }
    if !EVENT.is_match(&bytes[..bytes.len().min(512)]) {
        return Row::Skip;
    }
    let Ok(event) = serde_json::from_slice::<Value>(bytes) else {
        return Row::Skip;
    };
    let ts = timestamp(&event["timestamp"]);
    let payload = &event["payload"];
    if ts <= 0
        || payload["type"] != "token_count"
        || (cursor.fork && (cursor.fork_start == 0 || ts < cursor.fork_start))
    {
        return Row::Skip;
    }
    if ts > now {
        return Row::Retry;
    }
    limits(&payload["rate_limits"], ts, "log", out);
    let info = &payload["info"];
    let current = counts(&info["total_token_usage"]);
    let prior = cursor.previous;
    let end = current[0];
    // A rollout may be ahead of SQLite. Re-read its tail after the index catches up.
    if end > row.total {
        return Row::Retry;
    }
    if end <= prior[0] {
        return Row::Count;
    }
    cursor.previous = current;
    let mut delta = counts(&info["last_token_usage"]);
    if delta[0] == 0 && prior[0] > 0 {
        for i in 0..4 {
            delta[i] = (current[i] - prior[i]).max(0);
        }
    }
    if delta[0] == 0 {
        return Row::Count;
    }
    let start = prior[0].max(end - delta[0]);
    let clip = |n: i64| (n as i128 * (end - start) as i128 / delta[0] as i128) as i64;
    let input = clip(delta[1]).min(end - start);
    out.meters.push(Meter {
        source: "codex".into(),
        id: row.id.clone(),
        start,
        end,
        ts,
        cli: row.cli,
        input,
        output: clip(delta[2]).min(end - start),
        cached: clip(delta[3]).min(input),
        baseline: false,
    });
    Row::Count
}

pub(super) fn scan(home: &Path, now: i64, cache: &mut Value, out: &mut Batch, ticket: Ticket) {
    let Ok(dir) = root(home, "CODEX_HOME", ".codex").canonicalize() else {
        note(out, "codex", "未找到本机索引");
        return;
    };
    let Some(rows) = threads(&dir, ticket) else {
        note(out, "codex", "会话索引暂不可用");
        return;
    };
    let mut next = BTreeMap::new();
    let mut seen = 0;
    for row in rows {
        if ticket.cancelled() {
            return;
        }
        let key = digest(row.id.as_bytes());
        let mut state = from_cache(&cache[&key]);
        if row.path.extension().is_some_and(|s| s == "jsonl")
            && fs::symlink_metadata(&row.path).is_ok_and(|m| m.is_file())
        {
            if let Ok(path) = row.path.canonicalize() {
                if path.starts_with(dir.join("sessions"))
                    || path.starts_with(dir.join("archived_sessions"))
                {
                    let _ = lines(ticket, &path, &mut state, |bytes, cursor| {
                        parse_row(bytes, cursor, &row, now, out)
                    });
                    if state.found {
                        seen += 1;
                    }
                }
            }
        }
        if state.size > 0 || state.fork {
            next.insert(key, json!(&state));
        }
        // An archived/missing rollout may surface after the initial estimate.
        // Revoke an inherited fork baseline, keeping verified own intervals.
        if row.total > 0 || state.fork {
            out.meters.push(Meter {
                source: "codex".into(),
                id: row.id,
                cli: row.cli,
                end: if state.fork { 0 } else { row.total },
                ts: if state.fork { 0 } else { row.updated },
                baseline: true,
                ..Meter::default()
            });
        }
    }
    *cache = json!(next);
    note(
        out,
        "codex",
        if seen > 0 {
            "本机计量与索引"
        } else {
            "索引可用，明细不足"
        },
    );
}

pub(super) fn limits(v: &Value, ts: i64, origin: &str, out: &mut Batch) {
    if v.get("limitId")
        .or_else(|| v.get("limit_id"))
        .and_then(Value::as_str)
        .is_some_and(|id| !id.is_empty() && id != "codex")
    {
        return;
    }
    for k in ["primary", "secondary"] {
        let w = &v[k];
        let window = match w
            .get("windowDurationMins")
            .or_else(|| w.get("window_minutes"))
            .and_then(Value::as_i64)
        {
            Some(300) => "5h",
            Some(10080) => "7d",
            _ => continue,
        };
        if let Some(used) = w
            .get("usedPercent")
            .or_else(|| w.get("used_percent"))
            .and_then(Value::as_f64)
            .filter(|n| *n >= 0.0)
        {
            let reset = w
                .get("resetsAt")
                .or_else(|| w.get("resets_at"))
                .map(timestamp)
                .unwrap_or(0);
            quota(
                out,
                "codex",
                window,
                (100.0 - used).max(0.0),
                reset,
                ts,
                origin,
            );
        }
    }
}
