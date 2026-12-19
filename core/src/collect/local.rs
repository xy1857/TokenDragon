use super::*;

pub(super) fn scan(home: &Path, now: i64, cache: &mut Value, out: &mut Batch, ticket: Ticket) {
    let state = home.join(".tokendragon");
    let claude_dir = root(home, "CLAUDE_CONFIG_DIR", ".claude").join("projects");
    let mut claude_ok = false;
    let mut claude_cache = BTreeMap::new();
    walk(ticket, &claude_dir, 4, &mut |file| {
        if !file.extension().is_some_and(|v| v == "jsonl") {
            return;
        }
        let key = path_key(file);
        let mut cursor = from_cache(&cache["claude"][&key]);
        if lines(ticket, file, &mut cursor, |bytes, _| {
            claude(bytes, now, out)
        })
        .is_ok()
        {
            claude_ok |= cursor.found;
            claude_cache.insert(key, json!(cursor));
        }
    });
    cache["claude"] = json!(claude_cache);
    note(
        out,
        "claude",
        if claude_ok {
            "本机用量 · 额度需状态栏桥接"
        } else {
            "未找到项目计量"
        },
    );
    if ticket.cancelled() {
        return;
    }
    opencode(home, now, &mut cache["opencode"], out, ticket);
    let grok_dir = root(home, "GROK_HOME", ".grok").join("sessions");
    let grok_ok = updated_files(
        ticket,
        &grok_dir,
        3,
        &mut cache["grok"],
        |p| p.file_name().is_some_and(|x| x == "usage.json"),
        |p| grok(p, now, out),
    );
    note(
        out,
        "grok",
        if grok_ok {
            "Grok Build 会话计量"
        } else {
            "未找到 CLI 计量文件"
        },
    );
    for source in ["cursor", "grok"] {
        let ok = updated_files(
            ticket,
            &state.join(source),
            0,
            &mut cache[format!("{source}_csv")],
            |p| p.extension().is_some_and(|x| x.eq_ignore_ascii_case("csv")),
            |p| csv_export(p, source, now, out, ticket),
        );
        if ok {
            note(
                out,
                source,
                if source == "grok" && grok_ok {
                    "CLI 与 CSV · 注意来源重叠"
                } else {
                    "已导入本机用量 CSV"
                },
            );
        } else if source == "cursor" {
            note(out, source, "需导入用量 CSV");
        }
    }
    note(out, "antigravity", "可接入 agy 额度与状态栏");
    for source in ["claude", "antigravity"] {
        let path = state.join(source).join("status.jsonl");
        let key = format!("{source}_bridge");
        let mut cursor = from_cache(&cache[&key]);
        if !fs::symlink_metadata(state.join(source)).is_ok_and(|m| m.is_dir()) {
            continue;
        }
        if lines(ticket, &path, &mut cursor, |row, _| {
            bridge(row, source, now, &mut cache["status_meters"], out)
        })
        .is_ok()
            && cursor.found
        {
            cache[&key] = json!(cursor);
            let message = match (source, cache["status_meters"]["tier"].as_str()) {
                ("antigravity", Some("Pro")) => "Pro · 已收到状态栏计量",
                ("antigravity", Some("Ultra")) => "Ultra · 已收到状态栏计量",
                _ => "已收到状态栏计量",
            };
            note(out, source, message);
        }
    }
}

/// Complete CSV exports and per-session usage summaries are re-read only if
/// changed. Their logical event IDs (not paths) make overlapping imports safe.
fn updated_files(
    ticket: Ticket,
    dir: &Path,
    depth: u8,
    cache: &mut Value,
    keep: impl Fn(&Path) -> bool,
    mut parse: impl FnMut(&Path) -> bool,
) -> bool {
    let mut next = BTreeMap::new();
    walk(ticket, dir, depth, &mut |path| {
        if !keep(path) {
            return;
        }
        let Some((n, t)) = metadata(path) else { return };
        if n > 128 * 1024 * 1024 {
            return;
        }
        let key = path_key(path);
        let current = json!([n, t]);
        if cache[&key] == current || parse(path) {
            next.insert(key, current);
        }
    });
    *cache = json!(next);
    !next.is_empty()
}

// Deserialize only the billing envelope. serde skips unknown fields including
// message.content, tool inputs, attachments, account metadata and user text.
#[derive(Deserialize)]
struct ClaudeLine {
    #[serde(rename = "type")]
    kind: String,
    timestamp: String,
    message: ClaudeMessage,
}
#[derive(Deserialize)]
struct ClaudeMessage {
    id: String,
    usage: ClaudeUsage,
}
#[derive(Deserialize)]
struct ClaudeUsage {
    input_tokens: i64,
    output_tokens: i64,
    #[serde(default)]
    cache_creation_input_tokens: i64,
    #[serde(default)]
    cache_read_input_tokens: i64,
}
fn claude(bytes: &[u8], now: i64, out: &mut Batch) -> Row {
    if !bytes.windows(7).any(|w| w == b"\"usage\"") {
        return Row::Skip;
    }
    let Ok(line) = serde_json::from_slice::<ClaudeLine>(bytes) else {
        return Row::Skip;
    };
    if line.kind != "assistant" || !valid_id(&line.message.id) {
        return Row::Skip;
    }
    let ts = stamp(&line.timestamp);
    if ts > now {
        return Row::Retry;
    }
    if ts <= 0 {
        return Row::Skip;
    }
    let usage = line.message.usage;
    let cached = counter(usage.cache_read_input_tokens);
    let input = counter(usage.input_tokens) + counter(usage.cache_creation_input_tokens) + cached;
    let output = counter(usage.output_tokens);
    let end = counter(input + output);
    if end == 0 {
        return Row::Skip;
    }
    out.meters.push(Meter {
        source: "claude".into(),
        id: line.message.id,
        ts,
        input,
        output,
        cached,
        end,
        cli: true,
        ..Meter::default()
    });
    Row::Count
}

fn opencode(home: &Path, now: i64, cache: &mut Value, out: &mut Batch, ticket: Ticket) {
    let mut paths = vec![root(home, "XDG_DATA_HOME", ".local/share").join("opencode/opencode.db")];
    if cfg!(windows) {
        paths.push(home.join("AppData/Local/opencode/opencode.db"));
    }
    for path in paths {
        if let Some(db) = read_db(&path) {
            if opencode_db(&db, now, cache, out, ticket).is_ok() {
                note(out, "opencode", "本机数据库 · 额度未提供");
                return;
            }
        }
    }
    note(out, "opencode", "未找到兼容的本机数据库");
}

fn opencode_db(
    db: &Connection,
    now: i64,
    cache: &mut Value,
    out: &mut Batch,
    ticket: Ticket,
) -> rusqlite::Result<()> {
    let updated = db.query_row(
        "SELECT EXISTS(SELECT 1 FROM pragma_table_info('message') WHERE name='time_updated')",
        [],
        |r| r.get::<_, bool>(0),
    )?;
    let time = if updated {
        "time_updated"
    } else {
        "time_created"
    };
    // Revisit a small interval for delayed rows, then periodically replay every
    // measurement. SQL only returns numeric usage and message identifiers.
    let replay = cache["full"].as_i64().unwrap_or(0);
    let full = !updated || now < replay || now - replay >= 3600;
    let since = if full {
        0
    } else {
        cache["last"].as_i64().unwrap_or(0).saturating_sub(60_000)
    };
    let mut stmt = db.prepare(&format!(
        "SELECT id,time_created,{time},json_extract(data,'$.tokens.input'),
         json_extract(data,'$.tokens.output'),json_extract(data,'$.tokens.cache.read'),
         json_extract(data,'$.tokens.cache.write'),json_extract(data,'$.tokens.reasoning'),
         json_extract(data,'$.tokens.total')
         FROM message WHERE {time}>=?1 AND json_valid(data)
         AND json_extract(data,'$.role')='assistant' AND json_type(data,'$.tokens')='object'"
    ))?;
    let mut rows = stmt.query([since])?;
    let mut max_updated = 0;
    while let Some(row) = rows.next()? {
        if ticket.cancelled() {
            return Ok(());
        }
        let id: String = row.get(0)?;
        let ts = stamp(&row.get::<_, i64>(1)?.to_string());
        if !valid_id(&id) || ts <= 0 || ts > now {
            continue;
        }
        let changed = row.get::<_, i64>(2)?;
        if changed <= now.saturating_mul(1000) {
            max_updated = max_updated.max(changed);
        }
        let n = |i: usize| counter(row.get::<_, i64>(i).unwrap_or(0));
        let cached = n(5);
        let mut input = n(3) + cached + n(6);
        let mut output = n(4) + n(7);
        let end = if n(8) > 0 {
            n(8)
        } else {
            counter(input + output)
        };
        if end == 0 {
            continue;
        }
        // A provider may include reasoning or cache in its aggregate already.
        output = output.min(end);
        input = input.min(end - output);
        out.meters.push(Meter {
            source: "opencode".into(),
            id,
            ts,
            input,
            output,
            cached: cached.min(input),
            end,
            cli: true,
            ..Meter::default()
        });
    }
    *cache = json!({"full":if full {now} else {replay},"last":max_updated});
    Ok(())
}

fn grok(path: &Path, now: i64, out: &mut Batch) -> bool {
    let Some(v) = File::open(path)
        .ok()
        .and_then(|file| serde_json::from_reader::<_, Value>(file.take(16 * 1024 * 1024)).ok())
    else {
        return false;
    };
    let Some(session) = v["sessionId"].as_str().filter(|s| valid_id(s)) else {
        return false;
    };
    let Some(turns) = v["turns"].as_array() else {
        return false;
    };
    let mut ok = false;
    for turn in turns {
        let ts = timestamp(&turn["endedAt"]);
        let Some(index) = turn["turnNumber"].as_u64() else {
            continue;
        };
        let n = |key: &str| counter(turn[key].as_i64().unwrap_or_default());
        let end = n("totalTokens");
        if ts > now || ts <= 0 || end == 0 || turn["usageIsIncomplete"] == true {
            continue;
        }
        let cached = n("cachedReadTokens");
        let output = n("outputTokens").min(end);
        let input = (n("inputTokens") + n("cacheCreationTokens") + cached).min(end - output);
        out.meters.push(Meter {
            source: "grok".into(),
            id: format!("turn:{session}:{index}"),
            end,
            ts,
            input,
            output,
            cached: cached.min(input),
            cli: true,
            ..Meter::default()
        });
        ok = true;
    }
    ok
}

fn csv_export(path: &Path, source: &str, now: i64, out: &mut Batch, ticket: Ticket) -> bool {
    let Ok(mut csv) = csv::ReaderBuilder::new()
        .trim(csv::Trim::All)
        .from_path(path)
    else {
        return false;
    };
    let Ok(headers) = csv.headers().cloned() else {
        return false;
    };
    let header = |names: &[&str]| {
        headers
            .iter()
            .position(|name| names.iter().any(|n| n.eq_ignore_ascii_case(name)))
    };
    let Some(date) = header(&["Date", "Timestamp", "Created At", "created_at"]) else {
        return false;
    };
    let Some(total) = header(&["Total Tokens", "total_tokens", "TotalTokens"]) else {
        return false;
    };
    let request = header(&["Request ID", "requestId", "request_id"]);
    let output = header(&["Output Tokens", "output_tokens", "Output"]);
    let cached = header(&["Cache Read", "Cache Read Tokens", "cache_read_input_tokens"]);
    let model = header(&["Model"]);
    let mut ok = false;
    for record in csv.records().flatten() {
        if ticket.cancelled() {
            return false;
        }
        let field = |idx: Option<usize>| idx.and_then(|i| record.get(i)).unwrap_or_default();
        let n =
            |idx: Option<usize>| counter(field(idx).replace(',', "").parse::<i64>().unwrap_or(0));
        let end = n(Some(total));
        let date = field(Some(date));
        let ts = stamp(date);
        if ts <= 0 || ts > now || end == 0 {
            continue;
        }
        let out_tokens = n(output).min(end);
        let input = if output.is_some() {
            end - out_tokens
        } else {
            0
        };
        let cached = n(cached).min(input);
        // Old dashboard files lack a request ID. Fingerprint only billing fields
        // so re-exporting the same time range cannot award it twice.
        let id = if valid_id(field(request)) {
            format!("request:{}", field(request))
        } else {
            format!(
                "csv:{}",
                digest(format!("{date}|{}|{end}|{out_tokens}|{cached}", field(model)).as_bytes())
            )
        };
        out.meters.push(Meter {
            source: source.into(),
            id,
            ts,
            end,
            input,
            output: out_tokens,
            cached,
            ..Meter::default()
        });
        ok = true;
    }
    ok
}

fn bridge(bytes: &[u8], source: &str, now: i64, meters: &mut Value, out: &mut Batch) -> Row {
    let Ok(v) = serde_json::from_slice::<Value>(bytes) else {
        return Row::Skip;
    };
    let ts = timestamp(&v["ts"]);
    if ts > now {
        return Row::Retry;
    }
    if ts <= 0 {
        return Row::Skip;
    }
    if source == "antigravity" {
        meters["tier"] = match v["tier"].as_str() {
            Some("Pro" | "Ultra") => v["tier"].clone(),
            _ => Value::Null,
        };
        if let (Some(id), Some(input), Some(output)) = (
            v["session"]
                .as_str()
                .filter(|s| s.len() == 64 && s.bytes().all(|c| c.is_ascii_hexdigit())),
            v["input"].as_i64().filter(|n| (0..=MAX).contains(n)),
            v["output"].as_i64().filter(|n| (0..=MAX).contains(n)),
        ) {
            // Only a pair of cumulative snapshots can establish a dated delta.
            // Keep the first nonzero snapshot in undated historical amounts.
            let previous = &meters[id];
            let old_input = previous[0].as_i64().unwrap_or(0);
            let old_output = previous[1].as_i64().unwrap_or(0);
            let start = old_input + old_output;
            let end = input + output;
            if end <= MAX && input >= old_input && output >= old_output {
                if end > start {
                    out.meters.push(Meter {
                        source: source.into(),
                        id: id.into(),
                        ts: if previous.is_null() { 0 } else { ts },
                        start,
                        end,
                        input: input - old_input,
                        output: output - old_output,
                        cli: true,
                        ..Meter::default()
                    });
                }
                meters[id] = json!([input, output]);
            }
        }
    }
    if let Some(limits) = v["limits"].as_array() {
        for w in limits {
            if let (Some(name), Some(left)) = (w["window"].as_str(), w["remaining"].as_f64()) {
                quota(
                    out,
                    source,
                    name,
                    left,
                    timestamp(&w["reset"]),
                    ts,
                    "bridge",
                );
            }
        }
    }
    Row::Count
}
