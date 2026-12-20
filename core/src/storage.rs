use super::*;
use rusqlite::{params, Connection, OpenFlags, OptionalExtension, TransactionBehavior};
use std::path::PathBuf;
use std::{
    fs,
    io::{Read, Write},
    time::Duration,
};
const DB_ERROR: &str = "统计数据库读写失败，原有进度已保留";
const FILE_ERROR: &str = "存档读写失败，请检查文件与访问权限";
const INVALID_PERCENT: &str = "历史计入比例应为 0 到 100 之间的整数";
const LIMIT: u64 = 128 * 1024 * 1024;

#[derive(Default, Serialize, Deserialize)]
struct State {
    ledger: Ledger,
    cache: Value,
    windows: reminders::Windows,
    notes: BTreeMap<String, String>,
    // None is a pending choice, distinct from a confirmed 0% or 50%.
    #[serde(default)]
    history_percent: Option<u8>,
    // Only old SQLite snapshots lack the gallery watermark. An unconfirmed
    // fresh install writes Some(0), even if its 50% preview shows a high level.
    #[serde(default)]
    highest_stage: Option<usize>,
}

impl State {
    fn checked_highest(&self, now: i64) -> Result<usize> {
        self.ledger.validate(now)?;
        if self.history_percent.is_some_and(|n| n > 100) {
            return Err(INVALID);
        }
        match self.highest_stage {
            Some(stage) if stage < STAGE_COUNT => Ok(stage),
            None => Ok(legacy_stage(&self.ledger, now)),
            _ => Err(INVALID),
        }
    }
}

fn legacy_stage(ledger: &Ledger, now: i64) -> usize {
    // Only the level in the old ledger is recoverable, not earlier peaks.
    ledger
        .report_with_percent(&BTreeMap::new(), now, DEFAULT_HISTORY_PERCENT)
        .1
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Save {
    version: u32,
    ledger: Ledger,
    #[serde(default, rename = "highestStage", deserialize_with = "present_stage")]
    highest_stage: Option<usize>,
}

// Absence is valid for v2, but an explicit null is invalid in both formats.
fn present_stage<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> std::result::Result<Option<usize>, D::Error> {
    usize::deserialize(d).map(Some)
}

#[derive(Deserialize)]
struct Old {
    cli: bool,
    baseline: i64,
    ceiling: i64,
    ranges: Vec<Span>,
}
fn migrate(db: &Connection) -> Result<Ledger> {
    let mut ledger = Ledger::default();
    if !db.table_exists(None, "ledger_v1").map_err(|_| DB_ERROR)? {
        return Ok(ledger);
    }
    let mut st = db
        .prepare("SELECT k,v FROM ledger_v1")
        .map_err(|_| DB_ERROR)?;
    let mut rows = st.query([]).map_err(|_| DB_ERROR)?;
    while let Some(row) = rows.next().map_err(|_| DB_ERROR)? {
        let k: String = row.get(0).map_err(|_| INVALID)?;
        let bytes: Vec<u8> = row.get(1).map_err(|_| INVALID)?;
        if k == "import" {
            let meta: Value = serde_json::from_slice(&bytes).map_err(|_| INVALID)?;
            // Swift Codable Date uses the 2001 epoch.
            let cutoff = (meta["cutoff"].as_f64().ok_or(INVALID)? + 978307200.) as i64;
            ledger.cutoffs.insert("codex".into(), cutoff);
            continue;
        }
        let old: Old = serde_json::from_slice(&bytes).map_err(|_| INVALID)?;
        let mut item = Session {
            source: "codex".into(),
            cli: old.cli,
            baseline: old.baseline,
            ..Default::default()
        };
        for mut r in old.ranges {
            if r.start >= old.ceiling {
                continue;
            }
            if r.tokens.total <= 0 || r.start < 0 || old.ceiling > 1_000_000_000_000_000 {
                return Err(INVALID);
            }
            if r.tokens.total > old.ceiling - r.start {
                r.tokens = r.tokens.part(old.ceiling - r.start)
            }
            item.ranges.push(r)
        }
        ledger.sessions.insert(k, item);
    }
    Ok(ledger)
}

fn read_save(path: &Path, now: i64) -> Result<(Ledger, usize)> {
    let meta = fs::symlink_metadata(path).map_err(|_| FILE_ERROR)?;
    if !meta.is_file() || meta.len() > LIMIT {
        return Err(INVALID);
    }
    let mut data = Vec::new();
    fs::File::open(path)
        .map_err(|_| FILE_ERROR)?
        .take(LIMIT + 1)
        .read_to_end(&mut data)
        .map_err(|_| FILE_ERROR)?;
    if data.len() as u64 > LIMIT {
        return Err(INVALID);
    }
    let save: Save = serde_json::from_slice(&data).map_err(|_| INVALID)?;
    save.ledger.validate(now)?;
    let highest = match (save.version, save.highest_stage) {
        (2, None) => legacy_stage(&save.ledger, now),
        (3, Some(stage)) if stage < STAGE_COUNT => stage,
        _ => return Err(INVALID),
    };
    Ok((save.ledger, highest))
}
fn export(path: &Path, ledger: &Ledger, highest: usize) -> Result<()> {
    if path.extension().and_then(|s| s.to_str()) != Some("tdsave") {
        return Err("请使用 .tdsave 存档文件名");
    }
    let bytes = serde_json::to_vec(&json!({
        "version": 3, "ledger": ledger, "highestStage": highest,
    }))
    .map_err(|_| FILE_ERROR)?;
    if bytes.len() as u64 > LIMIT {
        return Err("存档超出 128 MB 限制");
    }
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = options
        .open(path)
        .map_err(|_| "请选择未使用的文件名，已有存档不会被覆盖")?;
    if file
        .write_all(&bytes)
        .and_then(|_| file.sync_all())
        .is_err()
    {
        drop(file);
        let _ = fs::remove_file(path);
        return Err(FILE_ERROR);
    }
    Ok(())
}

#[derive(Deserialize)]
struct Request {
    op: String,
    #[serde(default)]
    online: bool,
    #[serde(default)]
    path: Option<PathBuf>,
    #[serde(default, rename = "historyPercent")]
    history_percent: Value,
}
fn connect(dir: &Path) -> Result<Connection> {
    let path = dir.join("usage.sqlite");
    let mut builder = fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        builder.mode(0o700);
    }
    builder.create(dir).map_err(|_| DB_ERROR)?;
    let path = dir
        .canonicalize()
        .map_err(|_| DB_ERROR)?
        .join(path.file_name().unwrap());
    let db = Connection::open_with_flags(
        &path,
        OpenFlags::SQLITE_OPEN_NOFOLLOW
            | OpenFlags::SQLITE_OPEN_READ_WRITE
            | OpenFlags::SQLITE_OPEN_CREATE,
    )
    .map_err(|_| DB_ERROR)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o600)).map_err(|_| DB_ERROR)?;
    }
    db.busy_timeout(Duration::from_secs(10))
        .map_err(|_| DB_ERROR)?;
    db.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS dragon_v2(k TEXT PRIMARY KEY,v BLOB NOT NULL)").map_err(|_|DB_ERROR)?;
    Ok(db)
}
fn read(db: &Connection, k: &str) -> Result<Option<Vec<u8>>> {
    db.query_row("SELECT v FROM dragon_v2 WHERE k=?1", [k], |r| r.get(0))
        .optional()
        .map_err(|_| DB_ERROR)
}
fn store(db: &Connection, k: &str, data: &[u8]) -> Result<()> {
    db.execute(
        "INSERT OR REPLACE INTO dragon_v2 VALUES(?1,?2)",
        params![k, data],
    )
    .map_err(|_| DB_ERROR)?;
    Ok(())
}

pub fn request(dir: &Path, text: &str) -> Result<Value> {
    let epoch = collect::epoch();
    let req: Request = serde_json::from_str(text).map_err(|_| INVALID)?;
    let now = chrono::Utc::now().timestamp();
    let mut db = connect(dir)?;
    let tx = db
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(|_| DB_ERROR)?;
    let prior = read(&tx, "state")?;
    let mut state: State = if let Some(bytes) = prior.as_ref() {
        serde_json::from_slice(bytes).map_err(|_| DB_ERROR)?
    } else {
        State {
            ledger: migrate(&tx)?,
            ..Default::default()
        }
    };
    // Snapshot the old gallery before any scan, merge, or percentage change.
    let mut highest = state.checked_highest(now)?;
    let mut alerts = vec![];
    match req.op.as_str() {
        "cached" => {}
        "configure" => {
            let percent = req
                .history_percent
                .as_u64()
                .filter(|&p| p <= 100)
                .ok_or(INVALID_PERCENT)?;
            state.history_percent = Some(percent as u8);
        }
        "scan" => {
            if epoch != collect::epoch() {
                return Err("已停止采集");
            }
            let home = dirs::home_dir().ok_or("找不到系统用户目录")?;
            let batch = collect::scan(&home, now, req.online, &mut state.cache);
            state.ledger.ingest(batch.meters, now);
            state.notes = batch.notes;
            alerts = state.windows.observe(batch.quotas, now);
        }
        "export" => export(
            req.path.as_deref().ok_or(FILE_ERROR)?,
            &state.ledger,
            highest,
        )?,
        "import" => {
            let (incoming, incoming_stage) =
                read_save(req.path.as_deref().ok_or(FILE_ERROR)?, now)?;
            highest = highest.max(incoming_stage);
            let before = serde_json::to_vec(&state).map_err(|_| DB_ERROR)?;
            state.ledger.merge(incoming);
            if serde_json::to_vec(&state).map_err(|_| DB_ERROR)? != before {
                // The backup and replacement become visible in a single commit.
                store(&tx, "previous", &before)?;
            }
        }
        "restore" => {
            let bytes = read(&tx, "previous")?.ok_or("没有可恢复的备份")?;
            let local_percent = state.history_percent;
            state = serde_json::from_slice(&bytes).map_err(|_| INVALID)?;
            highest = highest.max(state.checked_highest(now)?);
            state.history_percent = local_percent;
            tx.execute("DELETE FROM dragon_v2 WHERE k='previous'", [])
                .map_err(|_| DB_ERROR)?;
        }
        "clear" => {
            tx.execute("DELETE FROM dragon_v2", [])
                .map_err(|_| DB_ERROR)?;
            if tx.table_exists(None, "ledger_v1").map_err(|_| DB_ERROR)? {
                tx.execute("DELETE FROM ledger_v1", [])
                    .map_err(|_| DB_ERROR)?;
            }
            state = State::default();
            highest = 0;
        }
        _ => return Err("未知操作"),
    }
    state.ledger.validate(now)?;
    let (mut report, stage) = state.ledger.report_with_percent(
        &state.notes,
        now,
        state.history_percent.unwrap_or(DEFAULT_HISTORY_PERCENT),
    );
    if state.history_percent.is_some() {
        highest = highest.max(stage);
    }
    state.highest_stage = Some(highest);
    report["historyConfirmed"] = json!(state.history_percent.is_some());
    report["highestStage"] = json!(highest);
    let data = serde_json::to_vec(&state).map_err(|_| DB_ERROR)?;
    if prior.as_deref() != Some(data.as_slice()) || req.op == "clear" {
        store(&tx, "state", &data)?;
    }
    let backup: bool = tx
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM dragon_v2 WHERE k='previous')",
            [],
            |r| r.get(0),
        )
        .map_err(|_| DB_ERROR)?;
    if req.op == "scan" && epoch != collect::epoch() {
        return Err("已停止采集");
    }
    tx.commit().map_err(|_| DB_ERROR)?;
    report["quotas"] = json!(state.windows.quotas());
    report["alerts"] = json!(alerts);
    report["backup"] = json!(backup);
    Ok(report)
}
pub fn exercise() -> Result<()> {
    let root = std::env::temp_dir().join(format!(
        "td-check-{}-{}",
        std::process::id(),
        chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
    ));
    fs::create_dir(&root).map_err(|_| DB_ERROR)?;
    let result = (|| {
        let now = chrono::Utc::now().timestamp();
        let mut state = State::default();
        // Offline fallback must preserve the measurement and must not turn
        // an expired snapshot into a newly confirmed 100% reset.
        let q = Quota {
            source: "codex".into(),
            window: "7d".into(),
            remaining: 42.,
            reset: now - 10,
            observed: now - 500,
            origin: "log".into(),
        };
        if !state.windows.observe(vec![q.clone()], now).is_empty()
            || !state.windows.observe(vec![], now).is_empty()
            || state.windows.quotas() != vec![&q]
        {
            return Err(INVALID);
        }
        let make = |id: &str, n: i64| Meter {
            source: "codex".into(),
            id: id.into(),
            end: n,
            ts: now,
            ..Default::default()
        };
        state.ledger.ingest(vec![make("common", 600)], now);
        for (name, n) in [("a", 40), ("b", 80)] {
            let mut s = state.ledger.clone();
            s.ingest(
                vec![Meter {
                    ts: now + 1,
                    ..make(name, n)
                }],
                now + 1,
            );
            let db = connect(&root.join(name))?;
            store(
                &db,
                "state",
                &serde_json::to_vec(&State {
                    ledger: s,
                    ..Default::default()
                })
                .unwrap(),
            )?;
        }
        let file = root.join("portable.tdsave");
        request(
            &root.join("a"),
            &json!({"op":"export","path":file}).to_string(),
        )?;
        let empty = root.join("empty");
        let first = request(&empty, &json!({"op":"import","path":file}).to_string())?;
        if first["experience"] != 340
            || first["total"] != 640
            || first["historyConfirmed"] != false
            || !first["quotas"].as_array().is_some_and(Vec::is_empty)
        {
            return Err(INVALID);
        }
        let custom = request(&empty, r#"{"op":"configure","historyPercent":37}"#)?;
        if custom["experience"] != 262
            || custom["total"] != 640
            || custom["historyConfirmed"] != true
            || request(&empty, r#"{"op":"cached"}"#)?["historyPercent"] != 37
        {
            return Err(INVALID);
        }
        let target = root.join("b");
        for _ in 0..2 {
            let r = request(&target, &json!({"op":"import","path":file}).to_string())?;
            if r["experience"] != 420 || r["quotas"] != json!([]) || r["backup"] != true {
                return Err(INVALID);
            }
        }
        if request(&target, r#"{"op":"cached"}"#)?["experience"] != 420 {
            return Err(INVALID);
        }
        let r = request(&target, r#"{"op":"restore"}"#)?;
        if r["experience"] != 380 {
            return Err(INVALID);
        }
        Ok(())
    })();
    let _ = fs::remove_dir_all(root);
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Sandbox(PathBuf);
    impl Sandbox {
        fn new() -> Self {
            let dir = std::env::temp_dir().join(format!(
                "td-{}-{}-{:?}",
                std::process::id(),
                chrono::Utc::now().timestamp_nanos_opt().unwrap(),
                std::thread::current().id()
            ));
            fs::create_dir(&dir).unwrap();
            Self(dir)
        }
    }
    impl Drop for Sandbox {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }
    #[test]
    fn packaged_self_test() {
        exercise().unwrap()
    }
    const CACHED: &str = r#"{"op":"cached"}"#;
    fn configure(dir: &Path, percent: u8) -> Value {
        request(
            dir,
            &json!({"op":"configure","historyPercent":percent}).to_string(),
        )
        .unwrap()
    }
    fn sample() -> Ledger {
        let t = 1_750_000_000;
        let meter = |source: &str, id: &str, end, ts| Meter {
            source: source.into(),
            id: id.into(),
            cli: source == "claude",
            end,
            ts,
            ..Default::default()
        };
        let mut ledger = Ledger::default();
        ledger.ingest(
            vec![
                meter("codex", "a", 6_000_002, t),
                meter("claude", "b", 4_000_001, t),
                meter("cursor", "undated", 5, 0),
            ],
            t,
        );
        ledger.ingest(vec![meter("codex", "c", 1_000_000, t + 1)], t + 1);
        ledger
    }
    fn seed_preview(dir: &Path) {
        let state = State {
            ledger: sample(),
            highest_stage: Some(0),
            ..State::default()
        };
        store(
            &connect(dir).unwrap(),
            "state",
            &serde_json::to_vec(&state).unwrap(),
        )
        .unwrap();
    }
    #[test]
    fn preview_never_unlocks_and_reweighting_keeps_raw_data() {
        let root = Sandbox::new();
        let dir = &root.0;
        seed_preview(dir);
        let preview = request(dir, CACHED).unwrap();
        assert_eq!(preview["historyConfirmed"], false);
        assert_eq!(preview["historyPercent"], 50);
        assert_eq!(preview["stage"], 2);
        assert_eq!(preview["highestStage"], 0);
        assert_eq!(
            preview["days"][0]["tools"],
            json!({"codex":7_000_002,"claude":4_000_001})
        );
        assert_eq!(request(dir, CACHED).unwrap(), preview);
        for (p, expected, highest) in [
            (0, 1_000_000, 1),
            (37, 4_700_002, 2),
            (50, 6_000_004, 2),
            (100, 11_000_008, 2),
            (0, 1_000_000, 2),
        ] {
            let r = configure(dir, p);
            assert_eq!(r["historyConfirmed"], true);
            assert_eq!(r["historyPercent"], p);
            assert_eq!(r["experience"], expected);
            assert_eq!(r["highestStage"], highest);
            assert_eq!(r["total"], 11_000_008);
            assert_eq!(r["historical"], 10_000_008);
            assert_eq!(r["estimated"], 5);
            assert_eq!(r["days"], preview["days"]);
            assert_eq!(r["sources"], preview["sources"]);
            assert_eq!(r["alerts"], json!([]));
            assert_eq!(r, request(dir, CACHED).unwrap());
        }
    }
    #[test]
    fn configuration_is_atomic_and_rejects_invalid_percentages() {
        let root = Sandbox::new();
        let dir = &root.0;
        seed_preview(dir);
        let original = configure(dir, 0);
        for p in [
            json!(-1),
            json!(101),
            json!(0.5),
            json!(null),
            json!("50"),
            json!(true),
        ] {
            let req = json!({"op":"configure","historyPercent":p}).to_string();
            assert_eq!(request(dir, &req), Err(INVALID_PERCENT));
        }
        assert_eq!(request(dir, r#"{"op":"configure"}"#), Err(INVALID_PERCENT));
        let db = connect(dir).unwrap();
        db.execute_batch("CREATE TRIGGER fail BEFORE INSERT ON dragon_v2 BEGIN SELECT RAISE(ABORT, 'full'); END;").unwrap();
        assert_eq!(
            request(dir, r#"{"op":"configure","historyPercent":100}"#),
            Err(DB_ERROR)
        );
        assert_eq!(request(dir, CACHED).unwrap(), original);
    }
    #[test]
    fn v3_keeps_local_settings_and_highest_unlock_across_import_and_restore() {
        let root = Sandbox::new();
        let source = root.0.join("source");
        let target = root.0.join("target");
        let path = root.0.join("test.tdsave");
        seed_preview(&source);
        configure(&source, 100);
        assert_eq!(configure(&source, 20)["stage"], 1);
        request(&source, &json!({"op":"export","path":path}).to_string()).unwrap();
        let save: Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
        assert_eq!(
            save,
            json!({"version":3,"highestStage":2,"ledger":sample()})
        );
        configure(&target, 0);
        for _ in 0..2 {
            let r = request(&target, &json!({"op":"import","path":path}).to_string()).unwrap();
            assert_eq!(r["experience"], 1_000_000);
            assert_eq!(r["historyPercent"], 0);
            assert_eq!(r["highestStage"], 2);
            assert_eq!(r["stage"], 1);
            assert_eq!(r["backup"], true);
        }
        configure(&target, 37);
        let restored = request(&target, r#"{"op":"restore"}"#).unwrap();
        assert_eq!(restored["total"], 0);
        assert_eq!(restored["highestStage"], 2);
        assert_eq!(restored["historyPercent"], 37);
        assert_eq!(restored["historyConfirmed"], true);
        let clear = request(&target, r#"{"op":"clear"}"#).unwrap();
        assert_eq!(clear["highestStage"], 0);
        assert_eq!(clear["historyConfirmed"], false);
    }
    #[test]
    fn v2_local_state_backup_and_portable_save_recover_old_stage_before_new_rate() {
        let root = Sandbox::new();
        let legacy = json!({"ledger":sample(),"cache":null,"windows":reminders::Windows::default(),"notes":{}});
        for key in ["state", "previous"] {
            let dir = root.0.join(key);
            let db = connect(&dir).unwrap();
            store(&db, key, &serde_json::to_vec(&legacy).unwrap()).unwrap();
            let mut r = configure(&dir, 0);
            if key == "previous" {
                r = request(&dir, r#"{"op":"restore"}"#).unwrap();
            }
            assert_eq!(r["highestStage"], 2);
            assert_eq!(r["stage"], 1);
            assert_eq!(r["historyPercent"], 0);
        }
        let file = root.0.join("legacy.tdsave");
        let import = json!({"op":"import","path":file}).to_string();
        let dir = root.0.join("new");
        configure(&dir, 0);
        for save in [
            json!({"version":3,"ledger":sample()}),
            json!({"version":3,"ledger":sample(),"highestStage":14}),
            json!({"version":2,"ledger":sample(),"highestStage":null}),
            json!({"version":2,"ledger":sample(),"highestStage":0}),
            json!({"version":3,"ledger":sample(),"highestStage":1,"historyPercent":37}),
        ] {
            fs::write(&file, save.to_string()).unwrap();
            assert_eq!(request(&dir, &import), Err(INVALID));
            assert_eq!(request(&dir, CACHED).unwrap()["total"], 0);
        }
        fs::write(&file, json!({"version":2,"ledger":sample()}).to_string()).unwrap();
        let r = request(&dir, &import).unwrap();
        assert_eq!(r["highestStage"], 2);
        assert_eq!(r["stage"], 1);
        assert_eq!(r["historyPercent"], 0);
    }
    #[test]
    fn old_swift_ledger_recovers_stage_even_if_first_request_disables_history() {
        let root = Sandbox::new();
        let db = connect(&root.0).unwrap();
        db.execute_batch("CREATE TABLE ledger_v1(k TEXT PRIMARY KEY, v BLOB NOT NULL);")
            .unwrap();
        let old = json!({"cli":false,"baseline":10_000_000,"ceiling":10_000_000,"ranges":[]});
        db.execute(
            "INSERT INTO ledger_v1 VALUES(?1,?2)",
            params![key("codex", "a"), serde_json::to_vec(&old).unwrap()],
        )
        .unwrap();
        let r = configure(&root.0, 0);
        assert_eq!(r["stage"], 0);
        assert_eq!(r["highestStage"], 2);
        assert_eq!(r["historyPercent"], 0);
    }
    #[test]
    fn separate_tool_history_and_new_usage() {
        let t = 1_750_000_000;
        let mut l = Ledger::default();
        let meter = |source: &str, id: &str, n, ts| Meter {
            source: source.to_owned(),
            id: id.to_owned(),
            end: n,
            ts,
            ..Default::default()
        };
        l.ingest(vec![meter("codex", "history", 600, t - 90000)], t);
        l.ingest(vec![meter("codex", "live", 400, t + 1)], t + 1);
        let before = l.report(&Default::default(), t + 1);
        assert_eq!(before["experience"], 700);
        l.ingest(vec![meter("claude", "unknown", 400, 0)], t + 2);
        l.ingest(vec![meter("claude", "live", 60, t + 3)], t + 3);
        let after = l.report(&Default::default(), t + 3);
        assert_eq!(after["experience"], 960);
        assert_eq!(after["estimated"], 400);
        assert_eq!(after["total"], 1460);
        assert_eq!(after["sources"][1]["today"], 60);
    }
    #[test]
    fn failed_migration_is_atomic_and_can_retry() {
        let root = Sandbox::new();
        let dir = &root.0;
        let db = connect(dir).unwrap();
        db.execute_batch("CREATE TABLE ledger_v1(k TEXT PRIMARY KEY, v BLOB NOT NULL);
            CREATE TRIGGER fail BEFORE INSERT ON dragon_v2 BEGIN SELECT RAISE(ABORT, 'write failure'); END;").unwrap();
        let seed = |k: &str, v: Value| {
            db.execute(
                "INSERT INTO ledger_v1 VALUES(?1,?2)",
                params![k, serde_json::to_vec(&v).unwrap()],
            )
            .unwrap();
        };
        seed("import", json!({"cutoff":760000000.25}));
        seed(
            &key("codex", "synthetic"),
            json!({"cli":true,"baseline":600,"ceiling":1000,"cursor":{},
            "ranges":[{"start":600,"tokens":{"total":400,"cached":50,"input":300,"output":100},"day":"2025-02-01","historical":false}]}),
        );
        let cached = r#"{"op":"cached"}"#;
        assert!(request(dir, cached).is_err());
        assert!(read(&db, "state").unwrap().is_none());
        db.execute_batch("DROP TRIGGER fail").unwrap();
        let migrated = request(dir, cached).unwrap();
        assert_eq!(migrated["total"], 1000);
        assert_eq!(migrated["experience"], 700);
        assert_eq!(migrated["estimated"], 600);
        assert_eq!(migrated["days"][0]["cli"]["cached"], 50);
        assert_eq!(migrated, request(dir, cached).unwrap());
        assert_eq!(
            2,
            db.query_row("SELECT count(*) FROM ledger_v1", [], |r| r.get::<_, i64>(0))
                .unwrap()
        );
        let save = dir.join("测试.tdsave");
        let export = json!({"op":"export","path":save}).to_string();
        request(dir, &export).unwrap();
        assert!(request(dir, &export).is_err());
        let raw = fs::read_to_string(&save).unwrap();
        for forbidden in [
            "synthetic",
            "quotas",
            "cursor",
            "/Users/",
            "cache\":",
            "usage.sqlite",
        ] {
            assert!(!raw.contains(forbidden));
        }
        let repo = dir.join("target");
        let import = json!({"op":"import","path":save}).to_string();
        let target = connect(&repo).unwrap();
        target.execute_batch("CREATE TRIGGER fail BEFORE INSERT ON dragon_v2 WHEN NEW.k='previous' BEGIN SELECT RAISE(ABORT,'full'); END;").unwrap();
        assert!(request(&repo, &import).is_err());
        assert_eq!(request(&repo, cached).unwrap()["total"], 0);
        target.execute_batch("DROP TRIGGER fail").unwrap();
        assert_eq!(request(&repo, &import).unwrap()["total"], 1000);
        for bad in [
            "{".to_owned(),
            raw.replace("\"version\":3", "\"version\":4"),
            raw.replace("\"total\":400", "\"total\":-1"),
        ] {
            fs::write(&save, bad).unwrap();
            assert!(request(&repo, &import).is_err());
            assert_eq!(request(&repo, cached).unwrap()["total"], 1000);
        }
        assert_eq!(request(&repo, r#"{"op":"restore"}"#).unwrap()["total"], 0);
        assert_eq!(request(dir, r#"{"op":"clear"}"#).unwrap()["total"], 0);
        assert_eq!(request(dir, cached).unwrap()["total"], 0);
    }
}
