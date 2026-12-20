#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod locale;
use locale::{notifications, tray_summary, Language};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{
        mpsc::{self, Receiver, Sender},
        Arc, Mutex,
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Manager, State, WindowEvent,
};
use tauri_plugin_autostart::ManagerExt;
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_notification::NotificationExt;

fn enabled() -> bool {
    true
}

#[derive(Clone, Serialize, Deserialize)]
struct Preferences {
    #[serde(default)]
    language: Language,
    #[serde(default)]
    paused: bool,
    #[serde(default = "enabled")]
    online: bool,
    #[serde(default = "enabled")]
    alerts: bool,
    #[serde(default = "enabled")]
    motion: bool,
    #[serde(default)]
    introduced: bool,
}

impl Default for Preferences {
    fn default() -> Self {
        Self {
            language: Language::System,
            paused: false,
            online: true,
            alerts: true,
            motion: true,
            introduced: false,
        }
    }
}

#[derive(Clone, Default, Serialize)]
struct Snapshot {
    language: Language,
    version: &'static str,
    system: Language,
    scans: u64,
    cleared: bool,
    prefs: Preferences,
    login: bool,
    busy: bool,
    updated: u64,
    report: Value,
    error: String,
    message: String,
    revision: u64,
}

enum Action {
    Command(String),
    File(&'static str, PathBuf),
}
struct Panel {
    tx: Sender<Action>,
    latest: Arc<Mutex<Snapshot>>,
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

#[tauri::command]
fn snapshot(state: State<'_, Panel>) -> Result<Snapshot, String> {
    state
        .latest
        .lock()
        .map(|s| s.clone())
        .map_err(|_| "snapshot".into())
}

#[tauri::command]
fn control(action: String, state: State<'_, Panel>) -> Result<(), String> {
    if matches!(action.as_str(), "quit" | "paused") {
        dragon_core::cancel();
    }
    state
        .tx
        .send(Action::Command(action))
        .map_err(|_| "worker".into())
}

// Paths come exclusively from the native picker. The webview never receives file-system APIs.
#[tauri::command]
fn archive(app: AppHandle, save: bool, state: State<'_, Panel>) {
    let tx = state.tx.clone();
    let picker = app.dialog().file().add_filter("TokenDragon", &["tdsave"]);
    if save {
        let name = format!("TokenDragon-{}.tdsave", now());
        picker.set_file_name(&name).save_file(move |file| {
            if let Some(Ok(mut path)) = file.map(|f| f.into_path()) {
                if path.extension().is_none() {
                    path.set_extension("tdsave");
                }
                let _ = tx.send(Action::File("export", path));
            }
        });
    } else {
        picker.pick_file(move |file| {
            if let Some(Ok(path)) = file.map(|f| f.into_path()) {
                let _ = tx.send(Action::File("import", path));
            }
        });
    }
}

fn present(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
}

fn publish(app: &AppHandle, ui: &mut Snapshot) {
    ui.revision += 1;
    if let Ok(mut current) = app.state::<Panel>().latest.lock() {
        *current = ui.clone();
    }
    let _ = app.emit("changed", &*ui);
}

fn save_preferences(dir: &Path, prefs: &Preferences) -> std::io::Result<()> {
    let tmp = dir.join("settings.tmp");
    fs::write(&tmp, serde_json::to_vec(prefs)?)?;
    fs::rename(tmp, dir.join("settings.json"))
}

fn read_report(dir: &Path, mut request: Value, lang: Language) -> Result<Value, String> {
    request["language"] = json!(lang);
    let raw = dragon_core::run(dir, &request.to_string());
    let result: Value = serde_json::from_str(&raw).map_err(|_| {
        lang.text("统计格式不可用", "Cannot read the usage report.")
            .to_owned()
    })?;
    if result["ok"] != true {
        return Err(result["error"]
            .as_str()
            .unwrap_or(lang.text("统计操作未完成", "The operation did not finish."))
            .to_owned());
    }
    Ok(result)
}

fn notify(app: &AppHandle, ui: &Snapshot, previous_stage: Option<u64>) {
    let messages = notifications(ui, previous_stage);
    if !messages.is_empty() {
        let _ = app
            .notification()
            .builder()
            .title("TokenDragon")
            .body(messages.join("\n"))
            .show();
    }
}

struct TrayLabels {
    summary: MenuItem<tauri::Wry>,
    show: MenuItem<tauri::Wry>,
    pause: MenuItem<tauri::Wry>,
    quit: MenuItem<tauri::Wry>,
}
impl TrayLabels {
    fn update(&self, app: &AppHandle, ui: &Snapshot) {
        let lang = ui.language;
        let summary = tray_summary(ui, now());
        // AppIndicator desktops can ignore native tooltips. Keep the same
        // information visible as the first item in the tray menu.
        let _ = self.summary.set_text(&summary);
        let _ = self
            .show
            .set_text(lang.text("打开算力小龙", "Open TokenDragon"));
        let _ = self.pause.set_text(if ui.prefs.paused {
            lang.text("继续监测", "Resume monitoring")
        } else {
            lang.text("暂停监测", "Pause monitoring")
        });
        let _ = self
            .quit
            .set_text(lang.text("退出 TokenDragon", "Quit TokenDragon"));
        if let Some(tray) = app.tray_by_id("dragon") {
            let _ = tray.set_tooltip(Some(format!("TokenDragon · {summary}")));
        }
        if let Some(window) = app.get_webview_window("main") {
            let _ = window.set_title(lang.text("TokenDragon · 算力小龙", "TokenDragon"));
        }
    }
}

// One worker owns all disk operations, including imports, so refresh cannot race a restore.
// Timers keep working if the webview is hidden or throttled by the desktop compositor.
fn worker(
    app: AppHandle,
    dir: PathBuf,
    rx: Receiver<Action>,
    labels: TrayLabels,
    prefs: Preferences,
) {
    let mut ui = Snapshot {
        language: prefs.language.resolve(),
        version: env!("CARGO_PKG_VERSION"),
        system: Language::System.resolve(),
        prefs,
        login: app.autolaunch().is_enabled().unwrap_or(false),
        ..Default::default()
    };
    let mut poll_at = 0;
    let mut online_at = 0;
    let mut deadline = None;
    let mut last_tick = now();
    let mut pending = Some(Action::Command("cached".into()));
    loop {
        let action = pending
            .take()
            .or_else(|| rx.recv_timeout(Duration::from_secs(1)).ok());
        let t = now();
        if t < last_tick || t > last_tick + 10 {
            poll_at = 0;
            online_at = 0;
        }
        let day_changed = (last_tick + 28800) / 86400 != (t + 28800) / 86400;
        last_tick = t;
        if deadline.is_some_and(|reset| t >= reset) {
            deadline = None;
            poll_at = 0;
            online_at = 0;
        }
        let mut request = Value::Null;
        let lang = ui.language;
        ui.system = Language::System.resolve();
        let mut changed = false;
        if let Some(action) = action {
            ui.error.clear();
            ui.message.clear();
            match action {
                Action::File(op, path) => {
                    if let Some(path) = path.to_str() {
                        request = json!({"op":op, "path":path});
                    } else {
                        ui.error = lang
                            .text("请使用 UTF-8 文件路径", "Please use a UTF-8 file path.")
                            .into();
                    }
                }
                Action::Command(action) => {
                    match action.as_str() {
                        "quit" => {
                            app.exit(0);
                            return;
                        }
                        "language:zh" | "language:en" | "language:system" => {
                            ui.prefs.language = match action.as_str() {
                                "language:zh" => Language::Zh,
                                "language:en" => Language::En,
                                _ => Language::System,
                            };
                            ui.language = ui.prefs.language.resolve();
                            changed = true;
                            request = json!({"op":"cached"});
                        }
                        cmd if cmd.starts_with("history:") => {
                            let Ok(percent @ 0..=100) = cmd[8..].parse::<u8>() else {
                                continue;
                            };
                            request = json!({"op":"configure","historyPercent":percent});
                        }
                        "focus" if ui.prefs.language.resolve() != lang => {
                            ui.language = ui.prefs.language.resolve();
                            request = json!({"op":"cached"});
                        }
                        "refresh" => {
                            poll_at = 0;
                            online_at = 0;
                        }
                        "focus" if ui.updated + 30 <= t => {
                            poll_at = 0;
                        }
                        "online" => {
                            ui.prefs.online = !ui.prefs.online;
                            changed = true;
                            poll_at = 0;
                            online_at = 0;
                        }
                        "paused" => {
                            ui.prefs.paused = !ui.prefs.paused;
                            changed = true;
                            poll_at = 0;
                            online_at = 0;
                        }
                        "alerts" => {
                            ui.prefs.alerts = !ui.prefs.alerts;
                            changed = true;
                        }
                        "motion" => {
                            ui.prefs.motion = !ui.prefs.motion;
                            changed = true;
                        }
                        "introduced" => {
                            ui.prefs.introduced = true;
                            changed = true;
                        }
                        "login" => {
                            let manager = app.autolaunch();
                            let set = if ui.login {
                                manager.disable()
                            } else {
                                manager.enable()
                            };
                            if set.is_err() {
                                ui.error = lang.text("无法更新系统登录项，请检查系统权限。","Could not update startup settings. Check system permissions.").into();
                            }
                            ui.login = manager.is_enabled().unwrap_or(false);
                        }
                        "clear" | "cached" | "restore" => request = json!({"op":action}),
                        _ => continue,
                    }
                }
            }
        } else if ui.prefs.language.resolve() != lang || day_changed {
            // Refresh local dates and tray labels even with the panel hidden
            // or monitoring paused. Reading the ledger runs no provider.
            ui.language = ui.prefs.language.resolve();
            request = json!({"op":"cached"});
        } else if ui.prefs.paused || t < poll_at {
            continue;
        }

        if request.is_null() && !ui.prefs.paused && t >= poll_at {
            let online = ui.prefs.online && t >= online_at;
            request = json!({"op":"scan","online":online});
            poll_at = t + 30;
            if online {
                online_at = t + 300;
            }
        }
        if let Some(op) = request["op"].as_str() {
            ui.busy = true;
            ui.error.clear();
            ui.message.clear();
            // Never publish translated UI with stale source notes or alerts.
            if ui.language != lang {
                labels.update(&app, &ui);
                if let Some(sources) = ui.report["sources"].as_array_mut() {
                    for source in sources {
                        source["note"] = json!("");
                    }
                }
            }
            publish(&app, &mut ui);
            match read_report(&dir, request.clone(), ui.language) {
                Ok(value) => {
                    let previous = ui.report["stage"]
                        .as_u64()
                        .filter(|_| ui.report["total"].as_u64().unwrap_or(0) != 0);
                    ui.report = value;
                    if let Some(quotas) = ui.report["quotas"].as_array() {
                        deadline = quotas
                            .iter()
                            .filter_map(|q| q["reset"].as_u64())
                            .filter(|&reset| reset > t)
                            .min();
                    }
                    match op {
                        "scan" => {
                            ui.updated = now();
                            ui.scans += 1;
                            ui.cleared = false;
                            notify(&app, &ui, previous);
                        }
                        "export" => ui.message = lang.text("存档已导出", "Save exported.").into(),
                        "import" => {
                            ui.message = lang
                                .text(
                                    "已合并存档，重叠部分不会重复计入",
                                    "Save merged. Overlapping usage is counted once.",
                                )
                                .into()
                        }
                        "restore" => {
                            ui.message = lang.text("已恢复备份", "Backup restored.").into()
                        }
                        "clear" => {
                            ui.updated = 0;
                            ui.cleared = true;
                            ui.prefs.paused = true;
                            ui.prefs.introduced = false;
                            ui.message = lang
                                .text(
                                    "已清空本地统计并暂停监测",
                                    "Local usage cleared. Monitoring paused.",
                                )
                                .into();
                            changed = true;
                        }
                        _ => {}
                    }
                }
                Err(message)
                    if matches!(message.as_str(), "已停止采集" | "Monitoring stopped.") => {}
                Err(message) => ui.error = message,
            }
            ui.busy = false;
        }
        if changed && save_preferences(&dir, &ui.prefs).is_err() {
            ui.error = ui
                .language
                .text(
                    "设置未能保存，请检查磁盘和文件权限。",
                    "Could not save preferences. Check disk space and permissions.",
                )
                .into();
        }
        labels.update(&app, &ui);
        publish(&app, &mut ui);
    }
}

fn main() {
    let context = tauri::generate_context!();
    if std::env::args_os().any(|s| s == "--self-test") {
        // Headless package checks run before autostart, storage, webview or real clients.
        let contains = |path: &str| {
            context
                .assets()
                .get(&path.into())
                .is_some_and(|data| !data.is_empty())
        };
        let ok = [
            "index.html",
            "style.css",
            "app.mjs",
            "model.mjs",
            "i18n.mjs",
        ]
        .into_iter()
        .all(contains)
            && (0..14).all(|stage| contains(&format!("art/{stage}.png")))
            && dragon_core::self_test();
        println!(
            "TokenDragon {} {} self-test: {ok}",
            std::env::consts::OS,
            std::env::consts::ARCH
        );
        std::process::exit(if ok { 0 } else { 1 });
    }
    let background = std::env::args_os().any(|s| s == "--background");
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| present(app)))
        .plugin(
            tauri_plugin_autostart::Builder::new()
                .arg("--background")
                .build(),
        )
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_notification::init())
        .invoke_handler(tauri::generate_handler![snapshot, control, archive])
        .setup(move |app| {
            let dir = app.path().app_local_data_dir()?;
            fs::create_dir_all(&dir)?;
            let prefs: Preferences = fs::read(dir.join("settings.json"))
                .ok()
                .and_then(|bytes| serde_json::from_slice(&bytes).ok())
                .unwrap_or_default();
            let lang = prefs.language.resolve();
            let (tx, rx) = mpsc::channel();
            app.manage(Panel {
                tx,
                latest: Arc::new(Mutex::new(Snapshot {
                    language: lang,
                    prefs: prefs.clone(),
                    version: env!("CARGO_PKG_VERSION"),
                    system: Language::System.resolve(),
                    ..Default::default()
                })),
            });
            let labels = TrayLabels {
                summary: MenuItem::with_id(app, "summary", "TokenDragon", false, None::<&str>)?,
                show: MenuItem::with_id(
                    app,
                    "show",
                    lang.text("打开算力小龙", "Open TokenDragon"),
                    true,
                    None::<&str>,
                )?,
                pause: MenuItem::with_id(
                    app,
                    "paused",
                    lang.text("暂停监测", "Pause monitoring"),
                    true,
                    None::<&str>,
                )?,
                quit: MenuItem::with_id(
                    app,
                    "quit",
                    lang.text("退出 TokenDragon", "Quit TokenDragon"),
                    true,
                    None::<&str>,
                )?,
            };
            let menu = Menu::with_items(
                app,
                &[&labels.summary, &labels.show, &labels.pause, &labels.quit],
            )?;
            let tray = TrayIconBuilder::with_id("dragon")
                .tooltip("TokenDragon")
                .icon(tauri::include_image!("./icons/32x32.png"))
                .menu(&menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| {
                    if event.id.as_ref() == "show" {
                        present(app);
                    } else {
                        let _ = control(event.id.as_ref().to_string(), app.state::<Panel>());
                    }
                })
                .on_tray_icon_event(|tray, event| {
                    if matches!(
                        event,
                        TrayIconEvent::Click {
                            button: MouseButton::Left,
                            button_state: MouseButtonState::Up,
                            ..
                        }
                    ) {
                        present(tray.app_handle());
                    }
                })
                .build(app);
            if let Some(window) = app.get_webview_window("main") {
                let _ = window.set_title(lang.text("TokenDragon · 算力小龙", "TokenDragon"));
            }
            if !background || tray.is_err() {
                present(app.handle());
            }
            let handle = app.handle().clone();
            std::thread::spawn(move || worker(handle, dir, rx, labels, prefs));
            Ok(())
        })
        .on_window_event(|window, event| match event {
            WindowEvent::CloseRequested { api, .. } => {
                if window.app_handle().tray_by_id("dragon").is_some() {
                    api.prevent_close();
                    let _ = window.hide();
                }
            }
            WindowEvent::Focused(true) => {
                if let Some(panel) = window.try_state::<Panel>() {
                    let _ = panel.tx.send(Action::Command("focus".into()));
                }
            }
            _ => {}
        })
        .build(context)
        .expect("TokenDragon failed to start")
        .run(|_, event| {
            if matches!(event, tauri::RunEvent::ExitRequested { .. }) {
                dragon_core::cancel();
            }
        });
}

#[test]
fn old_preferences_keep_every_existing_choice() {
    let old = r#"{"paused":true,"online":false,"motion":false,"alerts":false,"introduced":true}"#;
    let mut prefs: Preferences = serde_json::from_str(old).unwrap();
    assert!(prefs.paused && !prefs.online && !prefs.motion && !prefs.alerts && prefs.introduced);
    assert_eq!(prefs.language, Language::System);
    prefs.language = Language::En;
    let saved: Preferences = serde_json::from_slice(&serde_json::to_vec(&prefs).unwrap()).unwrap();
    assert_eq!(saved.language, Language::En);
    assert!(saved.paused && !saved.online);
}

#[test]
fn unknown_language_keeps_pause_and_privacy_preferences() {
    for field in [json!("ja"), json!(null), json!(5), json!({"id":"zh-Hant"})] {
        let prefs: Preferences = serde_json::from_value(json!({
            "paused":true, "online":false, "language":field, "alerts":false, "motion":false,
        }))
        .unwrap();
        assert_eq!(prefs.language, Language::System);
        assert!(prefs.paused && !prefs.online && !prefs.motion && !prefs.alerts);
    }
}
