use super::*;

#[derive(Default, Serialize, Deserialize)]
pub struct Windows(BTreeMap<String, Cycle>);
#[derive(Serialize, Deserialize)]
struct Cycle {
    q: Quota,
    fired: u8,
}

impl Windows {
    pub fn observe(&mut self, mut incoming: Vec<Quota>, now: i64) -> Vec<Value> {
        let mut alerts = vec![];
        incoming.sort_by_key(|q| q.observed);
        for q in incoming {
            if q.observed > now + 60
                || q.observed <= 0
                || !(0.0..=100.0).contains(&q.remaining)
                || !SOURCES.contains(&q.source.as_str())
                || q.window.len() > 200
                || !(0..253402300800).contains(&q.reset)
            {
                continue;
            }
            let id = format!("{}:{}", q.source, q.window);
            let mut fired = 0;
            if let Some(c) = self.0.get(&id) {
                if c.q.observed >= q.observed {
                    continue;
                }
                if c.q.reset == q.reset {
                    fired = c.fired
                } else if c.q.reset > 0
                    && c.q.remaining < 100.
                    && q.observed >= c.q.reset
                    && q.remaining == 100.
                    && now - q.observed < 300
                    && (q.reset == 0 || q.reset > now)
                {
                    alerts.push(json!({"source":q.source,"window":q.window,"kind":"full"}))
                }
            }
            self.0.insert(id, Cycle { q, fired });
        }
        for c in self.0.values_mut() {
            let q = &c.q;
            if q.remaining >= 100.
                || (q.reset > 0 && q.reset <= now)
                || (q.reset == 0 && now - q.observed >= 1800)
            {
                continue;
            }
            let (level, kind) = if q.reset > 0 && q.reset - now <= 600 {
                (3, "charge")
            } else if q.reset > 0 && q.reset - now <= 1800 {
                (2, "rest")
            } else if q.remaining < 20. {
                (1, "low")
            } else {
                continue;
            };
            if c.fired < level {
                alerts.push(json!({"source":q.source,"window":q.window,"kind":kind}));
                c.fired = level;
            }
        }
        alerts
    }
    pub fn quotas(&self) -> Vec<&Quota> {
        self.0.values().map(|c| &c.q).collect()
    }
}
