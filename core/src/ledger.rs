use super::*;
use base64::{engine::general_purpose::STANDARD, Engine};
use chrono::{DateTime, FixedOffset, NaiveDate};
use sha2::{Digest, Sha256};

pub type Result<T> = std::result::Result<T, &'static str>;
pub const INVALID: &str = "存档已损坏、格式不兼容或数据超出限制";
const MAX: i64 = 1_000_000_000_000_000;
pub const DEFAULT_HISTORY_PERCENT: u8 = 50;
pub const STAGE_COUNT: usize = LEVELS.len();
const LEVELS: [i64; 14] = [
    1, 5, 15, 30, 60, 100, 150, 220, 300, 420, 500, 650, 820, 1000,
];

pub fn key(source: &str, id: &str) -> String {
    // Preserve the digest used by the original Swift ledger.
    let mut digest = Sha256::new();
    if source != "codex" {
        digest.update(if source == "cursor" { "grok" } else { source });
        digest.update([0]);
    }
    digest.update(id);
    STANDARD.encode(digest.finalize())
}
fn is_key(k: &str) -> bool {
    k.len() == 44 && STANDARD.decode(k).is_ok_and(|d| d.len() == 32)
}
fn day(ts: i64) -> String {
    DateTime::from_timestamp(ts, 0)
        .map(|dt| {
            dt.with_timezone(&FixedOffset::east_opt(28800).unwrap())
                .format("%Y-%m-%d")
                .to_string()
        })
        .unwrap_or_default()
}

#[derive(Default, Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Tokens {
    pub total: i64,
    pub input: i64,
    pub output: i64,
    pub cached: i64,
}
impl Tokens {
    pub fn part(&self, n: i64) -> Self {
        let f = |v: i64| ((v as i128 * n as i128) / self.total as i128) as i64;
        Self {
            total: n,
            input: f(self.input),
            output: f(self.output),
            cached: f(self.cached),
        }
    }
    fn add(&mut self, t: &Self) {
        self.total += t.total;
        self.input += t.input;
        self.output += t.output;
        self.cached += t.cached;
    }
}
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Span {
    pub start: i64,
    pub tokens: Tokens,
    pub day: String,
    pub historical: bool,
}
impl Span {
    fn end(&self) -> i64 {
        self.start + self.tokens.total
    }
    fn subset(&self, start: i64, end: i64) -> Self {
        Self {
            start,
            tokens: self.tokens.part(end - start),
            day: self.day.clone(),
            historical: self.historical,
        }
    }
}
#[derive(Default, Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Session {
    pub source: String,
    pub cli: bool,
    pub baseline: i64,
    pub ranges: Vec<Span>,
}
impl Session {
    // Intervals are half-open and sorted. Only fill holes; preserve already
    // credited work, even when a replay is classified as historical elsewhere.
    pub fn insert(&mut self, s: Span) -> bool {
        let end = s.end();
        let mut at = s.start;
        let mut i = self.ranges.partition_point(|x| x.end() <= at);
        let mut conflict = false;
        while at < end {
            if let Some(old) = self.ranges.get(i) {
                if old.start <= at {
                    if !old.day.is_empty() && !s.day.is_empty() && old.day != s.day {
                        conflict = true;
                    }
                    if old.day.is_empty() && !s.day.is_empty() {
                        let upper = end.min(old.end());
                        let mut parts = vec![];
                        if old.start < at {
                            parts.push(old.subset(old.start, at))
                        }
                        let mut fill = s.subset(at, upper);
                        fill.historical = old.historical;
                        parts.push(fill);
                        if upper < old.end() {
                            parts.push(old.subset(upper, old.end()))
                        }
                        let n = parts.len();
                        self.ranges.splice(i..=i, parts);
                        at = upper;
                        i += n;
                    } else {
                        at = old.end();
                        i += 1
                    }
                    continue;
                }
            }
            let upper = self.ranges.get(i).map_or(end, |x| end.min(x.start));
            self.ranges.insert(i, s.subset(at, upper));
            at = upper;
            i += 1;
        }
        conflict
    }
}

#[derive(Default, Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Ledger {
    pub cutoffs: BTreeMap<String, i64>,
    pub sessions: BTreeMap<String, Session>,
    // Retain conflicting measurements separately from confirmed counts.
    pub pending: BTreeMap<String, Span>,
}

#[derive(Default, Serialize)]
struct Daily {
    day: String,
    desktop: Tokens,
    cli: Tokens,
    tools: BTreeMap<String, i64>,
}
#[derive(Default, Serialize)]
struct Source {
    source: String,
    total: i64,
    desktop: i64,
    cli: i64,
    today: i64,
    note: String,
}
impl Ledger {
    pub fn validate(&self, now: i64) -> Result<()> {
        if self.sessions.len() > 500_000
            || self.pending.len() > 100_000
            || self
                .cutoffs
                .iter()
                .any(|(s, t)| !SOURCES.contains(&s.as_str()) || !(1..=now + 86400).contains(t))
        {
            return Err(INVALID);
        }
        let valid = |r: &Span| {
            let t = &r.tokens;
            (0..MAX).contains(&r.start)
                && (1..=MAX - r.start).contains(&t.total)
                && (0..=t.total).contains(&t.input)
                && (0..=t.total).contains(&t.output)
                && (0..=t.input).contains(&t.cached)
                && (r.day.is_empty()
                    || (r.day.len() == 10 && NaiveDate::parse_from_str(&r.day, "%Y-%m-%d").is_ok()))
        };
        let mut sum = 0i128;
        for (id, item) in &self.sessions {
            if !is_key(id)
                || !SOURCES.contains(&item.source.as_str())
                || !(0..=MAX).contains(&item.baseline)
            {
                return Err(INVALID);
            }
            sum += item.baseline as i128;
            let mut pos = 0;
            for r in &item.ranges {
                if r.start < pos || !valid(r) {
                    return Err(INVALID);
                }
                pos = r.end();
                sum += r.tokens.total as i128;
            }
        }
        if sum > 9_000_000_000_000_000 || self.pending.iter().any(|(k, v)| !is_key(k) || !valid(v))
        {
            return Err(INVALID);
        }
        Ok(())
    }
    fn add_span(&mut self, id: &str, r: Span) {
        if self.sessions.get_mut(id).unwrap().insert(r.clone()) {
            let tag = key(
                "conflict",
                &format!("{id}:{}:{}:{}", r.start, r.end(), r.day),
            );
            self.pending.insert(tag, r);
        }
    }
    pub fn ingest(&mut self, mut meters: Vec<Meter>, now: i64) {
        let previous = self.cutoffs.clone();
        meters.sort_by_key(|m| !m.baseline);
        for m in meters {
            if !SOURCES.contains(&m.source.as_str())
                || m.id.is_empty()
                || m.ts > now
                || m.ts < 0
                || m.end < m.start
                || m.end > MAX
                || m.start < 0
            {
                continue;
            }
            let first = !previous.contains_key(&m.source);
            let cutoff = *self.cutoffs.entry(m.source.clone()).or_insert(now);
            let id = key(&m.source, &m.id);
            let new = !self.sessions.contains_key(&id);
            let session = self.sessions.entry(id.clone()).or_insert_with(|| Session {
                source: m.source.clone(),
                cli: m.cli,
                ..Default::default()
            });
            if m.baseline {
                // A newly located fork header invalidates its inherited index estimate.
                if m.source == "codex" && m.end == 0 {
                    session.baseline = 0;
                } else if new && (first || (m.ts > 0 && m.ts < cutoff)) {
                    session.baseline = m.end
                }
                continue;
            }
            let n = m.end - m.start;
            if n == 0 {
                continue;
            }
            let input = m.input.clamp(0, n);
            let tokens = Tokens {
                total: n,
                input,
                output: m.output.clamp(0, n),
                cached: m.cached.clamp(0, input),
            };
            let span = Span {
                start: m.start,
                tokens,
                day: if m.ts > 0 { day(m.ts) } else { String::new() },
                historical: m.ts == 0 || m.ts <= cutoff,
            };
            self.add_span(&id, span);
        }
    }
    pub fn merge(&mut self, other: Ledger) {
        for (source, t) in other.cutoffs {
            self.cutoffs.entry(source).or_insert(t);
        }
        self.pending.extend(other.pending);
        for (id, mut incoming) in other.sessions {
            if let Some(item) = self.sessions.get_mut(&id) {
                // Do not allow a larger historical estimate to convert live
                // credit on this computer into discounted historical credit.
                let old = item.baseline;
                let new = incoming.baseline;
                if new > old {
                    let mut from = old;
                    for r in &item.ranges {
                        if r.start > from && from < new {
                            let n = new.min(r.start) - from;
                            incoming.ranges.push(Span {
                                start: from,
                                tokens: Tokens {
                                    total: n,
                                    ..Default::default()
                                },
                                day: String::new(),
                                historical: true,
                            });
                        }
                        from = from.max(r.end());
                    }
                    if from < new {
                        incoming.ranges.push(Span {
                            start: from,
                            tokens: Tokens {
                                total: new - from,
                                ..Default::default()
                            },
                            day: String::new(),
                            historical: true,
                        })
                    }
                }
                for r in incoming.ranges {
                    let mut r = r;
                    if r.start < new && !r.historical {
                        let mut h = r.subset(r.start, new.min(r.end()));
                        h.historical = true;
                        self.add_span(&id, h);
                        if r.end() <= new {
                            continue;
                        }
                        r = r.subset(new, r.end());
                    }
                    self.add_span(&id, r);
                }
            } else {
                self.sessions.insert(id, incoming);
            }
        }
    }
    #[cfg(test)]
    pub fn report(&self, notes: &BTreeMap<String, String>, now: i64) -> Value {
        self.report_with_percent(notes, now, DEFAULT_HISTORY_PERCENT)
            .0
    }
    pub fn report_with_percent(
        &self,
        notes: &BTreeMap<String, String>,
        now: i64,
        percent: u8,
    ) -> (Value, usize) {
        let today = day(now);
        let mut days: BTreeMap<String, Daily> = BTreeMap::new();
        let mut sources: BTreeMap<&str, Source> = SOURCES
            .iter()
            .map(|&s| {
                (
                    s,
                    Source {
                        source: s.into(),
                        note: notes.get(s).cloned().unwrap_or_default(),
                        ..Default::default()
                    },
                )
            })
            .collect();
        let (mut historical, mut estimated) = (0, 0);
        for item in self.sessions.values() {
            let src = sources.get_mut(item.source.as_str()).unwrap();
            let mut amount = item.baseline;
            historical += amount;
            estimated += amount;
            for r in &item.ranges {
                let covered = (item.baseline.min(r.end()) - r.start).max(0);
                amount += r.tokens.total - covered;
                if r.historical {
                    historical += r.tokens.total - covered
                }
                if r.day.is_empty() {
                    estimated += r.tokens.total - covered;
                    continue;
                }
                estimated -= covered;
                let d = days.entry(r.day.clone()).or_insert_with(|| Daily {
                    day: r.day.clone(),
                    ..Default::default()
                });
                *d.tools.entry(item.source.clone()).or_default() += r.tokens.total;
                if r.day == today {
                    src.today += r.tokens.total
                }
                if item.cli {
                    d.cli.add(&r.tokens)
                } else {
                    d.desktop.add(&r.tokens)
                }
            }
            if item.cli {
                src.cli += amount
            } else {
                src.desktop += amount
            }
            src.total += amount;
        }
        let cli: i64 = sources.values().map(|s| s.cli).sum();
        let desktop: i64 = sources.values().map(|s| s.desktop).sum();
        let total = cli + desktop;
        // Round once across all tools. The validated ledger is bounded by
        // 9e15 raw tokens; widen the multiplication before integer division.
        let weighted = (i128::from(historical) * i128::from(percent) / 100) as i64;
        let experience = total - historical + weighted;
        let level = (1 + (experience / 18000).isqrt()).min(1000);
        let stage = LEVELS.partition_point(|&v| v <= level) - 1;
        let sources: Vec<_> = SOURCES.iter().map(|s| &sources[s]).collect();
        let report = json!({
            "ok": true, "total": total, "desktop": desktop, "cli": cli,
            "historical": historical, "estimated": estimated,
            "historyPercent": percent, "experience": experience,
            "level": level, "stage": stage,
            "days": days.into_values().collect::<Vec<_>>(),
            "sources": sources, "unresolved": self.pending.len(),
        });
        (report, stage)
    }
}
