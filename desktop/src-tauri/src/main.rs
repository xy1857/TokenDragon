#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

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
        .map_err(|_| "无法读取面板状态".into())
}

#[tauri::command]
fn control(action: String, state: State<'_, Panel>) -> Result<(), String> {
    if matches!(action.as_str(), "quit" | "paused") {
        dragon_core::cancel();
    }
    state
        .tx
        .send(Action::Command(action))
        .map_err(|_| "监测任务已结束".into())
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

fn read_report(dir: &Path, request: Value) -> Result<Value, String> {
    let raw = dragon_core::run(dir, &request.to_string());
    let result: Value = serde_json::from_str(&raw).map_err(|_| "统计格式不可用".to_string())?;
    if result["ok"] != true {
        return Err(result["error"]
            .as_str()
            .unwrap_or("统计操作未完成")
            .to_owned());
    }
    Ok(result)
}

fn notify(app: &AppHandle, ui: &Snapshot, previous_stage: Option<u64>) {
    if !ui.prefs.alerts || ui.prefs.paused {
        return;
    }
    let mut messages = Vec::new();
    if let (Some(old), Some(stage)) = (previous_stage, ui.report["stage"].as_u64()) {
        if old < stage {
            messages.push(format!("小龙进化成功 · 第 {} 阶", stage + 1));
        }
    }
    if let Some(alerts) = ui.report["alerts"].as_array() {
        for alert in alerts {
            let status = match alert["kind"].as_str() {
                Some("rest") => "30 分钟内重置，小龙进入休息状态",
                Some("charge") => "10 分钟内重置，小龙正在蓄力",
                Some("full") => "额度已回满，满血复活！",
                Some("low") => "额度剩余不足 20%",
                _ => continue,
            };
            messages.push(format!(
                "{} {} · {}",
                alert["source"].as_str().unwrap_or(""),
                alert["window"].as_str().unwrap_or(""),
                status
            ));
        }
    }
    if !messages.is_empty() {
        let _ = app
            .notification()
            .builder()
            .title("TokenDragon")
            .body(messages.join("\n"))
            .show();
    }
}

// One worker owns all disk operations, including imports, so refresh cannot race a restore.
// Timers keep working if the webview is hidden or throttled by the desktop compositor.
fn worker(app: AppHandle, dir: PathBuf, rx: Receiver<Action>, pause: MenuItem<tauri::Wry>) {
    let prefs = fs::read(dir.join("settings.json"))
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default();
    let mut ui = Snapshot {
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
        last_tick = t;
        if deadline.is_some_and(|reset| t >= reset) {
            deadline = None;
            poll_at = 0;
            online_at = 0;
        }
        let mut request = Value::Null;
        let mut changed = false;
        if let Some(action) = action {
            ui.error.clear();
            ui.message.clear();
            match action {
                Action::File(op, path) => {
                    if let Some(path) = path.to_str() {
                        request = json!({"op":op, "path":path});
                    } else {
                        ui.error = "请使用 UTF-8 文件路径".into();
                    }
                }
                Action::Command(action) => match action.as_str() {
                    "quit" => {
                        app.exit(0);
                        return;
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
                            ui.error = "无法更新系统登录项，请检查系统权限。".into();
                        }
                        ui.login = manager.is_enabled().unwrap_or(false);
                    }
                    "clear" | "cached" | "restore" => request = json!({"op":action}),
                    _ => continue,
                },
            }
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
            publish(&app, &mut ui);
            match read_report(&dir, request.clone()) {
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
                            notify(&app, &ui, previous);
                        }
                        "export" => ui.message = "存档已导出".into(),
                        "import" => ui.message = "已合并存档，重叠部分不会重复计入".into(),
                        "restore" => ui.message = "已恢复备份".into(),
                        "clear" => {
                            ui.updated = 0;
                            ui.prefs.paused = true;
                            ui.prefs.introduced = false;
                            ui.message = "已清空本地统计并暂停监测".into();
                            changed = true;
                        }
                        _ => {}
                    }
                }
                Err(message) if message == "已停止采集" => {}
                Err(message) => ui.error = message,
            }
            ui.busy = false;
        }
        if changed && save_preferences(&dir, &ui.prefs).is_err() {
            ui.error = "设置未能保存，请检查磁盘和文件权限。".into();
        }
        let _ = pause.set_text(if ui.prefs.paused {
            "继续监测"
        } else {
            "暂停监测"
        });
        if let Some(tray) = app.tray_by_id("dragon") {
            let suffix = if ui.prefs.paused {
                "已暂停".to_owned()
            } else {
                let left = ui.report["quotas"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter(|q| match q["reset"].as_u64() {
                        Some(r) if r > 0 => r > t,
                        _ => q["observed"]
                            .as_u64()
                            .is_some_and(|o| t.saturating_sub(o) < 1800),
                    })
                    .filter_map(|q| q["remaining"].as_f64())
                    .reduce(f64::min);
                left.map(|p| format!("剩余 {:.0}%", p.floor()))
                    .unwrap_or("等待额度数据".into())
            };
            let _ = tray.set_tooltip(Some(format!(
                "TokenDragon · Lv.{} · {suffix}",
                ui.report["level"].as_u64().unwrap_or(1)
            )));
        }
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
        let ok = ["index.html", "style.css", "app.mjs", "model.mjs"]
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
            let (tx, rx) = mpsc::channel();
            app.manage(Panel {
                tx,
                latest: Default::default(),
            });
            let show = MenuItem::with_id(app, "show", "打开算力小龙", true, None::<&str>)?;
            let pause = MenuItem::with_id(app, "paused", "暂停监测", true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", "退出 TokenDragon", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&show, &pause, &quit])?;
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
            if !background || tray.is_err() {
                present(app.handle());
            }
            let handle = app.handle().clone();
            std::thread::spawn(move || worker(handle, dir, rx, pause));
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
