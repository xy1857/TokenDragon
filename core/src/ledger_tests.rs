//! Portable saves, growth and reminder regression tests with synthetic data only.
use crate::{ledger::Ledger, reminders::Windows, Meter, Quota};
use serde_json::{json, Value};

const T: i64 = 1_767_225_600;

fn measure(id: &str, start: i64, end: i64) -> Meter {
    Meter {
        source: "codex".into(),
        id: id.into(),
        start,
        end,
        ts: T,
        input: end - start,
        ..Default::default()
    }
}
fn estimate(id: &str, total: i64) -> Meter {
    Meter {
        baseline: true,
        input: 0,
        ..measure(id, 0, total)
    }
}
fn report(ledger: &Ledger) -> Value {
    ledger.validate(T + 86_400).unwrap();
    ledger.report(&Default::default(), T)
}
fn ledger(items: Vec<Meter>) -> Ledger {
    let mut l = Ledger::default();
    l.ingest(items, T);
    l
}
fn with_exp(amount: i64) -> Value {
    report(&ledger(vec![measure("history", 0, 2 * amount)]))
}

#[test]
fn exact_stage_thresholds_and_growth_above_maximum() {
    let levels: [i64; 14] = [
        1, 5, 15, 30, 60, 100, 150, 220, 300, 420, 500, 650, 820, 1000,
    ];
    for (stage, level) in levels.into_iter().enumerate() {
        let threshold = (level - 1).pow(2) * 18_000;
        let r = with_exp(threshold);
        assert_eq!(r["experience"], threshold);
        assert_eq!(r["level"], level);
        assert_eq!(r["stage"], stage);
        if stage > 0 {
            let prior = with_exp(threshold - 1);
            assert_eq!(prior["level"], level - 1);
            assert_eq!(prior["stage"], stage - 1);
        }
    }
    let r = with_exp(20_000_000_000);
    assert_eq!(r["level"], 1000);
    assert_eq!(r["stage"], 13);
    assert_eq!(r["experience"], 20_000_000_000_i64);
    assert_eq!(r["total"], 40_000_000_000_i64);
}

#[test]
fn three_estimates_only_missing_detail_counts_as_estimated() {
    let mut items = vec![];
    for (id, total, verified) in [("a", 1000, 700), ("b", 400, 200), ("c", 60, 60)] {
        items.push(measure(id, total - verified, total));
        items.push(estimate(id, total));
    }
    let mut l = ledger(items);
    let r = report(&l);
    assert_eq!(r["total"], 1460);
    assert_eq!(r["estimated"], 500);
    assert_eq!(r["historical"], 1460);
    assert_eq!(r["days"][0]["desktop"]["total"], 960);
    assert_eq!(r["experience"], 730);
    l.ingest(vec![measure("a", 0, 300), measure("b", 0, 200)], T + 1);
    let updated = report(&l);
    assert_eq!(updated["total"], 1460);
    assert_eq!(updated["estimated"], 0);
    assert_eq!(updated["experience"], 730);
    assert_eq!(updated["days"][0]["desktop"]["total"], 1460);
    l.ingest(
        vec![Meter {
            ts: T + 2,
            ..measure("c", 60, 120)
        }],
        T + 2,
    );
    assert_eq!(report(&l)["experience"], 790);
}

#[test]
fn two_clients_reporting_one_request_and_complete_details() {
    let mut l = ledger(vec![Meter {
        source: "cursor".into(),
        ..measure("request:r", 0, 200)
    }]);
    let detail = |n| Meter {
        source: "grok".into(),
        ..measure("request:r", 0, n)
    };
    l.ingest(vec![detail(200)], T + 1);
    assert_eq!(report(&l)["total"], 200);
    l.ingest(vec![detail(500), detail(500)], T + 2);
    let r = report(&l);
    assert_eq!(r["total"], 500);
    assert_eq!(r["days"][0]["desktop"]["total"], 500);
    assert_eq!(r["unresolved"], 0);
    assert_eq!(r["experience"], 250);
}

#[test]
fn save_merge_unions_ranges_and_detects_replayed_conflicts_once() {
    let left = ledger(vec![measure("common", 0, 300), measure("left", 0, 100)]);
    let right = ledger(vec![measure("common", 200, 500), measure("right", 0, 50)]);
    for (mut local, incoming) in [(left.clone(), right.clone()), (right, left)] {
        for _ in 0..2 {
            local.merge(incoming.clone());
            let r = report(&local);
            assert_eq!(r["total"], 650);
            assert_eq!(r["experience"], 325);
            assert_eq!(r["unresolved"], 0);
        }
        let conflict = ledger(vec![Meter {
            ts: T - 86400,
            ..measure("common", 0, 250)
        }]);
        for _ in 0..2 {
            local.merge(conflict.clone());
            let r = report(&local);
            assert_eq!(r["total"], 650);
            assert_eq!(r["unresolved"], 1);
            assert_eq!(r["days"].as_array().unwrap().len(), 1);
        }
    }
}

#[test]
fn merging_a_larger_estimate_cannot_reduce_live_credit() {
    let mut local = ledger(vec![estimate("session", 200)]);
    local.ingest(
        vec![Meter {
            ts: T + 1,
            ..measure("session", 200, 400)
        }],
        T + 1,
    );
    assert_eq!(report(&local)["experience"], 300);
    let incoming = ledger(vec![estimate("session", 500)]);
    for _ in 0..2 {
        local.merge(incoming.clone());
        let r = report(&local);
        assert_eq!(r["experience"], 350);
        assert_eq!(r["total"], 500);
        assert_eq!(r["estimated"], 300);
    }
    local.ingest(vec![measure("session", 0, 500)], T + 2);
    let r = report(&local);
    assert_eq!(r["estimated"], 0);
    assert_eq!(r["total"], 500);
    assert_eq!(r["experience"], 350);
}

fn quota(at: i64, reset: i64, percent: f64) -> Quota {
    Quota {
        source: "codex".into(),
        window: "5h".into(),
        remaining: percent,
        observed: T + at,
        reset: T + reset,
        origin: "client".into(),
    }
}

#[test]
fn reminders_survive_restart_and_need_new_confirmation() {
    let mut w = Windows::default();
    let expected = |kind: &str| vec![json!({"source":"codex","window":"5h","kind":kind})];
    assert_eq!(w.observe(vec![quota(0, 3600, 19.)], T), expected("low"));
    assert!(w.observe(vec![quota(5, 3600, 12.)], T + 5).is_empty());
    assert!(w.observe(vec![], T + 1799).is_empty());
    assert_eq!(w.observe(vec![], T + 1800), expected("rest"));
    let mut w: Windows = serde_json::from_value(serde_json::to_value(w).unwrap()).unwrap();
    assert!(w.observe(vec![quota(2000, 3600, 8.)], T + 2000).is_empty());
    assert_eq!(w.observe(vec![], T + 3000), expected("charge"));
    assert!(w.observe(vec![], T + 3600).is_empty());
    assert!(w
        .observe(vec![quota(1000, 3600, 100.)], T + 3601)
        .is_empty());
    assert_eq!(
        w.observe(vec![quota(3602, 8000, 100.)], T + 3602),
        expected("full")
    );
    assert!(w
        .observe(vec![quota(3603, 8000, 100.)], T + 3603)
        .is_empty());
    assert_eq!(
        w.observe(vec![quota(4100, 8000, 1.)], T + 4100),
        expected("low")
    );
    assert!(w
        .observe(vec![quota(8000, 12000, 100.)], T + 8400)
        .is_empty());
}

#[test]
fn expired_and_undated_snapshots_do_not_trigger_reset() {
    let mut w = Windows::default();
    let expired = quota(-300, -10, 15.);
    let undated = Quota {
        reset: 0,
        ..quota(-1801, 0, 15.)
    };
    assert!(w.observe(vec![expired], T).is_empty());
    let mut w = Windows::default();
    assert!(w.observe(vec![undated], T).is_empty());
    assert!(w.observe(vec![quota(1, 3600, 100.)], T + 1).is_empty());
    assert!(w.observe(vec![quota(2, 3600, 20.)], T + 2).is_empty());
}

#[test]
fn notification_cycles_are_independent_by_source_and_window() {
    let mut w = Windows::default();
    let q = quota(0, 400, 12.);
    let week = Quota {
        window: "7d".into(),
        ..q.clone()
    };
    let claude = Quota {
        source: "claude".into(),
        ..q.clone()
    };
    let current = vec![q, week, claude];
    let alerts = w.observe(current.clone(), T);
    assert_eq!(alerts.len(), 3);
    assert!(alerts.iter().all(|a| a["kind"] == "charge"));
    assert!(w.observe(current, T + 5).is_empty());
}
