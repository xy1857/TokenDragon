use super::*;
use crate::ledger::Ledger;
use std::{
    io::Write,
    sync::atomic::{AtomicUsize, Ordering},
};
const NOW: i64 = 1767225620;
static SERIAL: AtomicUsize = AtomicUsize::new(0);

struct Home(PathBuf);
impl Home {
    fn new() -> Self {
        let path = std::env::temp_dir().join(format!(
            "dragon-fixture-{}-{}",
            std::process::id(),
            SERIAL.fetch_add(1, Ordering::SeqCst)
        ));
        fs::create_dir(&path).unwrap();
        Self(path.canonicalize().unwrap())
    }
    fn file(&self, relative: &str, text: &str) -> PathBuf {
        let path = self.0.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, text).unwrap();
        path
    }
}
impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

const HEADER: &str =
    r#"{"timestamp":"2026-01-01T00:00:01Z","type":"session_meta","payload":{"id":"main"}}"#;
const EVENT: &str = r#"{"timestamp":"2026-01-01T00:00:10Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":100},"last_token_usage":{"total_tokens":40,"input_tokens":28,"cached_input_tokens":12,"output_tokens":12}},"rate_limits":{"primary":{"window_minutes":10080,"used_percent":35,"resets_at":1767825620}}}}"#;
const LATER: &str = r#"{"timestamp":"2026-01-01T00:00:25Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":120},"last_token_usage":{"total_tokens":20}}}}"#;
fn index(home: &Home, path: &Path) -> Connection {
    let db = Connection::open(home.0.join(".codex/state_5.sqlite")).unwrap();
    db.execute_batch("CREATE TABLE threads(id TEXT PRIMARY KEY, rollout_path TEXT, source TEXT, originator TEXT, tokens_used INTEGER, updated_at INTEGER, attached_thread_parent_id TEXT);
    CREATE TABLE thread_spawn_edges(child_thread_id TEXT);
    INSERT INTO threads VALUES ('child',NULL,'cli','',999,0,'main'), ('spawn',NULL,'cli','',1000,0,NULL), ('editor',NULL,'vscode','Other',500,0,NULL);
    INSERT INTO thread_spawn_edges VALUES('spawn');").unwrap();
    db.execute(
        "INSERT INTO threads VALUES ('main',?1,'vscode','Codex Desktop',100,0,NULL)",
        [path.to_str().unwrap()],
    )
    .unwrap();
    db
}

#[test]
fn codex_missing_history_archive_and_torn_write() {
    let home = Home::new();
    let path = home.file(
        ".codex/sessions/test.jsonl",
        &format!("{HEADER}\n{EVENT}\n{EVENT}\n{LATER}"),
    );
    let db = index(&home, &path);
    db.execute_batch("INSERT INTO threads VALUES ('missing',NULL,'cli','',50,0,NULL)")
        .unwrap();
    let mut cache = Value::Null;
    let mut ledger = Ledger::default();
    let b = scan(&home.0, NOW, false, &mut cache);
    assert_eq!(b.quotas.len(), 1);
    assert_eq!((&*b.quotas[0].window, b.quotas[0].remaining), ("7d", 65.));
    assert_eq!(b.meters.len(), 3);
    ledger.ingest(b.meters, NOW);
    let report = ledger.report(&b.notes, NOW);
    assert_eq!(report["total"], 150);
    assert_eq!(report["historical"], 150);
    assert_eq!(report["estimated"], 110);
    assert_eq!(report["days"][0]["desktop"]["cached"], 12);
    assert_eq!(report["experience"], 75);
    let mut file = fs::OpenOptions::new().append(true).open(&path).unwrap();
    writeln!(file).unwrap();
    drop(file);
    // First the timestamp, then the index can lag the rollout.
    for now in [NOW, NOW + 10] {
        let b = scan(&home.0, now, false, &mut cache);
        assert!(b.meters.iter().all(|m| m.baseline));
    }
    let archived = home.0.join(".codex/archived_sessions/archive.jsonl");
    fs::create_dir_all(archived.parent().unwrap()).unwrap();
    fs::rename(path, &archived).unwrap();
    db.execute(
        "UPDATE threads SET tokens_used=120,rollout_path=?1 WHERE id='main'",
        [archived.to_str().unwrap()],
    )
    .unwrap();
    for reset in [false, true] {
        if reset {
            cache = Value::Null;
        }
        let b = scan(&home.0, NOW + 10, false, &mut cache);
        ledger.ingest(b.meters, NOW + 10);
        let report = ledger.report(&b.notes, NOW + 10);
        assert_eq!(report["total"], 170);
        assert_eq!(report["experience"], 95);
        assert_eq!(report["days"][0]["desktop"]["total"], 60);
        assert_eq!(report["unresolved"], 0);
        assert!(!cache.to_string().contains("main"));
    }
}

#[test]
fn fork_omits_inherited_events_and_estimate() {
    let home = Home::new();
    let header = HEADER
        .replace("00:00:01", "00:00:20")
        .replace(r#""id":"main""#, r#""id":"main","forked_from_id":"other""#);
    let path = home.file(
        ".codex/sessions/fork.jsonl",
        &format!("{header}\n{EVENT}\n{LATER}\n"),
    );
    let db = index(&home, &path);
    db.execute("UPDATE threads SET tokens_used=120 WHERE id='main'", [])
        .unwrap();
    let b = scan(&home.0, NOW + 10, false, &mut Value::Null);
    assert_eq!(b.meters.len(), 2);
    assert!(b.meters.iter().any(|m| m.baseline && m.end == 0));
    let m = b.meters.iter().find(|m| !m.baseline).unwrap();
    assert_eq!((m.baseline, m.start, m.end), (false, 100, 120));
}

#[test]
fn imports_usage_only_and_deduplicates_replays() {
    let home = Home::new();
    let claude = r#"{"type":"assistant","timestamp":"2026-01-01T00:00:00Z","message":{"id":"same-id","content":"sensitive","usage":{"input_tokens":8,"output_tokens":2,"cache_creation_input_tokens":4,"cache_read_input_tokens":6}}}"#;
    home.file(
        ".claude/projects/work/transcript.jsonl",
        &format!(
            "{claude}\n{claude}\n{}\n",
            claude
                .replace("assistant", "user")
                .replace("same-id", "ignored")
        ),
    );
    let db = Connection::open(home.file(".local/share/opencode/opencode.db", "")).unwrap();
    db.execute_batch(r#"CREATE TABLE message(id TEXT,time_created INTEGER,time_updated INTEGER,data TEXT);
    INSERT INTO message VALUES ('same-id',1767225600000,1767225600000,'{"role":"assistant","tokens":{"total":30,"input":15,"output":10,"cache":{"read":5}}}');"#).unwrap();
    let grok = r#"{"sessionId":"my-session","session":{"totalTokens":900},"turns":[{"turnNumber":1,"endedAt":"2026-01-01T00:00:00Z","totalTokens":50,"inputTokens":40,"outputTokens":10},{"turnNumber":2,"endedAt":"2026-01-01T00:00:01Z","totalTokens":850,"usageIsIncomplete":true}]}"#;
    home.file(".grok/sessions/user/id/usage.json", grok);
    let csv="Date,Model,Request ID,Total Tokens,Output Tokens,Cache Read\n2026-01-01T00:00:00Z,example,req,100,20,5\n2026-01-01T00:00:00Z,example,,60,20,5\n";
    for source in ["grok", "cursor"] {
        home.file(&format!(".tokendragon/{source}/export.csv"), csv);
    }
    home.file(".tokendragon/claude/status.jsonl", "{\"ts\":1767225601,\"limits\":[{\"window\":\"5h\",\"remaining\":80,\"reset\":1767231100}]}\n");
    let status = |input, ts| {
        json!({"ts":ts,"session":digest(b"session"), "tier":"Ultra","input":input,"output":5,"limits":[{"window":"weekly","remaining":55}]}).to_string()
    };
    let path = home.file(
        ".tokendragon/antigravity/status.jsonl",
        &format!("{}\n{}\n", status(15, NOW - 5), status(35, NOW - 4)),
    );
    let mut cache = Value::Null;
    let mut ledger = Ledger::default();
    for _ in 0..2 {
        let b = scan(&home.0, NOW, false, &mut cache);
        ledger.ingest(b.meters, NOW);
        let report = ledger.report(&b.notes, NOW);
        assert_eq!(report["total"], 300);
        assert_eq!(report["experience"], 150);
        assert_eq!(report["estimated"], 20);
        assert_eq!(report["days"][0]["cli"]["total"], 120);
        assert_eq!(report["days"][0]["desktop"]["total"], 160);
        assert_eq!(report["unresolved"], 0);
        assert_eq!(b.quotas.len(), 2);
        assert!(b.notes["antigravity"].contains("Ultra"));
        let sanitized = format!("{}{}", cache, serde_json::to_string(&ledger).unwrap());
        for private in ["sensitive", "my-session", "same-id", "transcript.jsonl"] {
            assert!(!sanitized.contains(private));
        }
        cache = Value::Null;
    }
    let mut f = fs::OpenOptions::new().append(true).open(&path).unwrap();
    writeln!(f, "{}", status(45, NOW + 86400)).unwrap();
    let batch = scan(&home.0, NOW + 86400, false, &mut cache);
    ledger.ingest(batch.meters, NOW + 86400);
    let report = ledger.report(&batch.notes, NOW + 86400);
    assert_eq!(report["experience"], 160);
    assert_eq!(report["days"][1]["cli"]["total"], 10);
    assert_eq!(report["unresolved"], 0);
    ledger.validate(NOW + 86400).unwrap();
}

#[test]
fn no_data_or_unrecognized_windows_never_give_full_quota() {
    let home = Home::new();
    let mut out = scan(&home.0, NOW, false, &mut Value::Null);
    assert_eq!(out.notes.len(), 6);
    assert!(out.quotas.is_empty() && out.meters.is_empty());
    codex::limits(
        &json!({"primary":{"windowDurationMins":300},"secondary":{"windowDurationMins":600,"usedPercent":0}}),
        NOW,
        "client",
        &mut out,
    );
    assert!(out.quotas.is_empty());
    codex::limits(
        &json!({"primary":{"windowDurationMins":300,"usedPercent":15,"resetsAt":1767231100}}),
        NOW,
        "client",
        &mut out,
    );
    assert_eq!(
        (&*out.quotas[0].window, out.quotas[0].remaining),
        ("5h", 85.)
    );
}

#[test]
fn late_fork_header_revokes_only_the_inherited_estimate() {
    let home = Home::new();
    let path = home.0.join(".codex/sessions/fork.jsonl");
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    let db = index(&home, &path);
    db.execute("UPDATE threads SET tokens_used=120 WHERE id='main'", [])
        .unwrap();
    let mut cache = Value::Null;
    let mut l = Ledger::default();
    let b = scan(&home.0, NOW, false, &mut cache);
    l.ingest(b.meters, NOW);
    let r = l.report(&b.notes, NOW);
    assert_eq!(r["estimated"], 120);
    assert_eq!(r["experience"], 60);
    let header = HEADER
        .replace("00:00:01", "00:00:20")
        .replace(r#""id":"main""#, r#""id":"main","forked_from_id":"other""#);
    home.file(
        ".codex/sessions/fork.jsonl",
        &format!("{header}\n{EVENT}\n{LATER}\n"),
    );
    for _ in 0..2 {
        let b = scan(&home.0, NOW + 10, false, &mut cache);
        l.ingest(b.meters, NOW + 10);
        let r = l.report(&b.notes, NOW + 10);
        assert_eq!(r["total"], 20);
        assert_eq!(r["experience"], 20);
        assert_eq!(r["estimated"], 0);
        assert_eq!(r["days"][0]["desktop"]["total"], 20);
    }
}

#[test]
fn cancellation_skips_file_and_tree_without_touching_cursors() {
    let home = Home::new();
    let path = home.file(".claude/projects/only.jsonl", "{}\n");
    // Use an obsolete ticket rather than cancelling parallel test workers.
    let ticket = Ticket(epoch().wrapping_sub(1));
    let mut cursor = Cursor::default();
    let err = lines(ticket, &path, &mut cursor, |_, _| panic!("stale scan")).unwrap_err();
    assert_eq!(err.kind(), io::ErrorKind::Interrupted);
    assert_eq!(cursor.offset, 0);
    walk(ticket, &home.0, 4, &mut |_| panic!("stale scan"));
}

#[cfg(unix)]
#[test]
fn symlinked_files_and_outside_rollouts_cannot_supply_meter_details() {
    use std::os::unix::fs::symlink;
    let home = Home::new();
    let outside = home.file(
        "not-client-data/other.jsonl",
        &format!("{HEADER}\n{EVENT}\n"),
    );
    let fake = home.file(
        "not-client-data/only.csv",
        "Date,Total Tokens\n2026-01-01T00:00:00Z,90\n",
    );
    fs::create_dir_all(home.0.join(".codex/sessions")).unwrap();
    fs::create_dir_all(home.0.join(".tokendragon/cursor")).unwrap();
    symlink(fake, home.0.join(".tokendragon/cursor/billing.csv")).unwrap();
    let db = index(&home, &outside);
    let linked = home.0.join(".codex/sessions/linked.jsonl");
    symlink(&outside, &linked).unwrap();
    for path in [outside, linked] {
        db.execute(
            "UPDATE threads SET rollout_path=?1 WHERE id='main'",
            [path.to_str().unwrap()],
        )
        .unwrap();
        let b = scan(&home.0, NOW, false, &mut Value::Null);
        assert!(b.quotas.is_empty());
        assert_eq!(b.meters.len(), 1);
        assert!(b.meters[0].baseline && b.meters[0].end == 100);
    }
}
