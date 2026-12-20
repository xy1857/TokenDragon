//! Both front ends consume the same translated provider notes and storage
//! errors. Match only the human-readable fields, never tool IDs or save data.
use serde_json::Value;

pub(super) fn english(response: &mut Value) {
    if let Some(Value::String(message)) = response.get_mut("error") {
        *message = match message.as_str() {
            super::INVALID => "The save is damaged, incompatible or exceeds the supported limits.",
            "历史计入比例应为 0 到 100 之间的整数" => {
                "Enter a whole percentage from 0 to 100."
            }
            "统计数据库读写失败，原有进度已保留" => {
                "Cannot access usage data. Your progress has been preserved."
            }
            "存档读写失败，请检查文件与访问权限" => {
                "Cannot open the save. Check the file and access permissions."
            }
            "请使用 .tdsave 存档文件名" => "Use the .tdsave file extension.",
            "存档超出 128 MB 限制" => "The save exceeds the 128 MB limit.",
            "请选择未使用的文件名，已有存档不会被覆盖" => {
                "Choose a new file name. Existing saves will not be overwritten."
            }
            "已停止采集" => "Monitoring stopped.",
            "找不到系统用户目录" => "Cannot find the home directory.",
            "没有可恢复的备份" => "No backup available to restore.",
            "未知操作" => "Unknown operation.",
            _ => "The usage engine could not complete the operation.",
        }
        .to_owned();
    }
    if let Some(sources) = response.get_mut("sources").and_then(Value::as_array_mut) {
        for source in sources {
            if let Some(Value::String(note)) = source.get_mut("note") {
                *note = match note.as_str() {
                    "" => continue,
                    "本机用量 · 额度需状态栏桥接" => {
                        "Local usage · status line needed for quota"
                    }
                    "未找到项目计量" => "No project usage found",
                    "Grok Build 会话计量" => "Grok Build session usage",
                    "未找到 CLI 计量文件" => "No CLI usage file found",
                    "CLI 与 CSV · 注意来源重叠" => "CLI and CSV may overlap",
                    "已导入本机用量 CSV" => "Imported local usage CSV",
                    "需导入用量 CSV" => "Import a usage CSV",
                    "可接入 agy 额度与状态栏" => "Supports agy quota and status line",
                    "Pro · 已收到状态栏计量" => "Pro · status line connected",
                    "Ultra · 已收到状态栏计量" => "Ultra · status line connected",
                    "已收到状态栏计量" => "Status line connected",
                    "本机数据库 · 额度未提供" => "Local database · quota unavailable",
                    "未找到兼容的本机数据库" => "No compatible local database found",
                    "未找到本机索引" => "No local index found",
                    "会话索引暂不可用" => "Session index unavailable",
                    "本机计量与索引" => "Local usage and index",
                    "索引可用，明细不足" => "Index available · partial details",
                    "官方 CLI 额度" => "Official CLI quota",
                    "未返回可识别的百分比" => "No quota percentage reported",
                    _ => "Status unavailable",
                }
                .to_owned();
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn cached_notes_can_change_language_without_rewriting_the_ledger() {
        let original = json!({
            "experience": 123,
            "highestStage": 3,
            "sources":[{"source":"codex","note":"索引可用，明细不足"},
                       {"source":"antigravity","note":"Ultra · 已收到状态栏计量"},
                       {"source":"cursor","note":""}]
        });
        let mut report = original.clone();
        english(&mut report);
        assert_eq!(
            report["sources"][0]["note"],
            "Index available · partial details"
        );
        assert_eq!(
            report["sources"][1]["note"],
            "Ultra · status line connected"
        );
        assert_eq!(report["sources"][2]["note"], "");
        report["sources"] = original["sources"].clone();
        assert_eq!(report, original);
    }

    #[test]
    fn language_is_per_request_and_invalid_ratios_leave_the_choice_pending() {
        let path = std::env::temp_dir().join(format!(
            "dragon-locale-{}-{}",
            std::process::id(),
            chrono::Utc::now().timestamp_nanos_opt().unwrap()
        ));
        let perform = |input: Value| {
            serde_json::from_str::<Value>(&crate::run(&path, &input.to_string())).unwrap()
        };
        let mut req = json!({"op":"configure","historyPercent":123,"language":"en"});
        assert_eq!(
            perform(req.clone())["error"],
            "Enter a whole percentage from 0 to 100."
        );
        req["language"] = json!("zh");
        assert_eq!(
            perform(req)["error"],
            "历史计入比例应为 0 到 100 之间的整数"
        );
        let first = perform(json!({"op":"cached","language":"en"}));
        assert_eq!(first["historyConfirmed"], false);
        assert_eq!(perform(json!({"op":"cached","language":"zh"})), first);
        std::fs::remove_dir_all(path).unwrap();
    }
}
