use super::{Snapshot, Value};
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Default, Debug, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Language {
    #[default]
    System,
    Zh,
    En,
}

// A later or damaged language value must never reset unrelated choices,
// especially an existing pause or a disabled network preference.
impl<'de> Deserialize<'de> for Language {
    fn deserialize<D: serde::Deserializer<'de>>(reader: D) -> Result<Self, D::Error> {
        Ok(match Value::deserialize(reader)?.as_str() {
            Some("zh") => Self::Zh,
            Some("en") => Self::En,
            _ => Self::System,
        })
    }
}

#[cfg(windows)]
fn system_language() -> Language {
    // A LANGID's low ten bits identify its primary language, including
    // Simplified and Traditional Chinese locales. No user data is read.
    #[link(name = "kernel32")]
    extern "system" {
        fn GetUserDefaultUILanguage() -> u16;
    }
    if unsafe { GetUserDefaultUILanguage() } & 0x3ff == 4 {
        Language::Zh
    } else {
        Language::En
    }
}

#[cfg(any(not(windows), test))]
fn from_locale(tag: &str) -> Language {
    if tag
        .split(['-', '_', '.', ':', '@'])
        .next()
        .is_some_and(|lang| lang.eq_ignore_ascii_case("zh"))
    {
        Language::Zh
    } else {
        Language::En
    }
}
#[cfg(not(windows))]
fn system_language() -> Language {
    let tag = ["LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"]
        .iter()
        .find_map(|key| std::env::var(key).ok().filter(|v| !v.is_empty()))
        .unwrap_or_default();
    from_locale(&tag)
}

impl Language {
    pub(super) fn resolve(self) -> Self {
        if self == Self::System {
            system_language()
        } else {
            self
        }
    }
    pub(super) fn text<'a>(self, zh: &'a str, en: &'a str) -> &'a str {
        if self.resolve() == Self::Zh {
            zh
        } else {
            en
        }
    }
}

fn provider(raw: &str) -> &str {
    match raw {
        "codex" => "Codex",
        "claude" => "Claude Code",
        "cursor" => "Cursor",
        "opencode" => "OpenCode",
        "grok" => "Grok Build",
        "antigravity" => "Antigravity",
        other => other,
    }
}

fn alert_line(lang: Language, alert: &Value) -> Option<String> {
    let status = match alert["kind"].as_str()? {
        "rest" => lang.text(
            "30 分钟内重置，小龙进入休息状态",
            "Reset within 30 minutes. Your dragon is resting.",
        ),
        "charge" => lang.text(
            "10 分钟内重置，小龙正在蓄力",
            "Reset within 10 minutes. Your dragon is charging.",
        ),
        "full" => lang.text(
            "额度已回满，满血复活！",
            "Quota restored. Back at full power!",
        ),
        "low" => lang.text("额度剩余不足 20%", "Less than 20% remaining"),
        _ => return None,
    };
    let window = match alert["window"].as_str()? {
        "5h" => lang.text("5 小时额度", "5-hour quota"),
        "7d" => lang.text("每周额度", "Weekly quota"),
        other => other,
    };
    Some(format!(
        "{} {window} · {status}",
        provider(alert["source"].as_str()?)
    ))
}

pub(super) fn notifications(ui: &Snapshot, previous_stage: Option<u64>) -> Vec<String> {
    if !ui.prefs.alerts || ui.prefs.paused {
        return vec![];
    }
    let mut messages = Vec::new();
    if let (Some(old), Some(stage)) = (previous_stage, ui.report["stage"].as_u64()) {
        if old < stage && ui.report["historyConfirmed"] == true {
            messages.push(
                format!(
                    "{} {}",
                    ui.language
                        .text("小龙进化成功 · 第", "Your dragon evolved · Stage"),
                    stage + 1
                ) + ui.language.text(" 阶", ""),
            );
        }
    }
    if let Some(alerts) = ui.report["alerts"].as_array() {
        messages.extend(
            alerts
                .iter()
                .filter_map(|alert| alert_line(ui.language, alert)),
        );
    }
    messages
}

fn grouped(n: u64) -> String {
    let raw = n.to_string();
    let mut value = String::new();
    for (i, c) in raw.chars().enumerate() {
        if i > 0 && (raw.len() - i).is_multiple_of(3) {
            value.push(',');
        }
        value.push(c);
    }
    value
}

pub(super) fn tray_summary(ui: &Snapshot, now: u64) -> String {
    let lang = ui.language;
    let suffix = if ui.prefs.paused {
        lang.text("已暂停", "Paused").to_owned()
    } else {
        let left = ui.report["quotas"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|q| match q["reset"].as_u64() {
                Some(r) if r > 0 => r > now,
                _ => q["observed"]
                    .as_u64()
                    .is_some_and(|o| now.saturating_sub(o) < 1800),
            })
            .filter_map(|q| q["remaining"].as_f64())
            .reduce(f64::min);
        match left {
            Some(p) => format!(
                "{}{:.0}%{}",
                lang.text("剩余 ", ""),
                p.floor(),
                lang.text("", " left")
            ),
            None => lang.text("暂无额度数据", "Quota unavailable").into(),
        }
    };
    let level = if ui.report["historyConfirmed"] == true {
        format!("Lv.{}", ui.report["level"].as_u64().unwrap_or(1))
    } else {
        lang.text("待定级", "Level pending").into()
    };
    let today = ui.report["sources"]
        .as_array()
        .map(|sources| {
            sources
                .iter()
                .filter_map(|s| s["today"].as_u64())
                .sum::<u64>()
        })
        .map(grouped)
        .unwrap_or_else(|| "—".into());
    format!(
        "{} {today} Token{} · {level} · {suffix}",
        lang.text("今日", "Today"),
        lang.text("", "s")
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn system_tags() {
        for l in ["zh_CN.UTF-8", "zh-Hant", "ZH:en", "zh"] {
            assert_eq!(from_locale(l), Language::Zh);
        }
        for l in ["en-GB", "de_DE", "C", "", "fr:zh"] {
            assert_eq!(from_locale(l), Language::En);
        }
    }

    #[test]
    fn tray_and_notification_languages() {
        let mut ui = Snapshot {
            language: Language::En,
            report: json!({"sources":[{"today":739},{"today":300}],"level":19,"stage":2,
                "historyConfirmed":true,"quotas":[{"reset":240,"remaining":0},{"reset":600,"remaining":15.5}],
                "alerts":[{"source":"codex","window":"7d","kind":"charge"}]}),
            ..Default::default()
        };
        assert_eq!(
            tray_summary(&ui, 250),
            "Today 1,039 Tokens · Lv.19 · 15% left"
        );
        assert!(tray_summary(&ui, 222).ends_with("0% left"));
        assert!(tray_summary(&ui, 600).ends_with("Quota unavailable"));
        let messages = notifications(&ui, Some(1));
        assert_eq!(messages.len(), 2);
        assert!(messages[1].contains("Codex Weekly quota"));
        ui.report["historyConfirmed"] = json!(false);
        assert_eq!(notifications(&ui, Some(1)).len(), 1);
        ui.language = Language::Zh;
        assert!(tray_summary(&ui, 250).contains("待定级"));
        assert!(notifications(&ui, None)[0].contains("蓄力"));
        ui.prefs.paused = true;
        assert!(tray_summary(&ui, 250).ends_with("已暂停"));
        assert!(notifications(&ui, Some(1)).is_empty());
    }
}
