import {
  alertTitles, clock, compact, countdown, dayKey, exact, levels, names,
  poses, progress, quotaRows, quotaState, tools, totals, windowName,
} from "./model.mjs";

const $ = selector => document.querySelector(selector);
const $$ = selector => Array.from(document.querySelectorAll(selector));
const el = (tag, text = "", css = "") => {
  const result = document.createElement(tag);
  result.textContent = text;
  if (css) result.className = css;
  return result;
};
const text = (selector, value) => { $(selector).textContent = value; };
const now = () => Math.floor(Date.now() / 1000);
const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
const native = window.__TAURI__;
const titles = { gallery: "成长图鉴", stats: "使用统计", settings: "设置" };
const origins = { client: "官方客户端", log: "日志快照", agy: "官方客户端", bridge: "本机导入" };
let ui = { revision: -1, prefs: {} };
let page = "overview", range = 7, selected = 0, frame = 0;
let today = dayKey(Date.now());
let summary = totals([]), intro = null, announcing = false, noticeTimer;
let effect = "", effectUntil = 0, timers = [];

function notice(message, kind = "") {
  const box = $("#notice");
  box.dataset.kind = kind;
  box.textContent = message;
  box.hidden = false;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { box.hidden = true; }, 4200);
}
const fail = error => notice(String(error), "error");
const control = action => native.core.invoke("control", { action }).catch(fail);

function navigate(next) {
  page = next;
  if (next !== "overview") stopIntro();
  $("#overview").hidden = next !== "overview";
  $("#details").hidden = next === "overview";
  text("#details h2", titles[next] || "");
  for (const id of Object.keys(titles)) $("#" + id).hidden = id !== next;
  for (const button of $$("nav button")) {
    if (button.dataset.page === next) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  }
  $("main").scrollTop = 0;
  animate();
}

// An original low-resolution landscape, scaled with the same nearest-neighbour
// filtering as the Swift-generated animation sheets.
function drawSky() {
  const ctx = $("#skyline").getContext("2d");
  if (!ctx) return;
  function block(x, y, w, h, color) {
    ctx.fillStyle = color;
    ctx.fillRect(x, y, w, h);
  }
  for (let n = 0; n < 76; n++) {
    const x = n * 149 % 220, y = n * n * 11 % 55 + n % 5;
    block(x, y, 1, 1, n % 3 ? "#ddd7ff96" : "#fff2dc");
    if (n % 13 === 5) {
      block(x - 1, y, 3, 1, "#fff0d2");
      block(x, y - 1, 1, 3, "#fff0d2");
    }
  }
  for (let y = -8; y <= 8; y++) {
    for (let x = -8; x <= 8; x++) {
      if (x*x + y*y < 57 && (x-3)**2 + (y+3)**2 > 49)
        block(44+x, 33+y, 1, 1, "#ffe9ae");
    }
  }
  for (const [index, color] of ["#7265a3","#484084","#2f2c60","#191832"].entries()) {
    for (let x = 0; x < 220; x++) {
      const peak = Math.abs(x - 109) / 8 + 7 * Math.cos(x / 15 + index * 7) + 3 * Math.sin(x / 6);
      const y = Math.floor(58 + index * 8 - peak);
      block(x, y, 1, 116-y, color);
      if (index > 1 && (x < 61 || x > 162) && x % 5 === 1) {
        const h = x % 13 + 4;
        for (let j = 0; j < h; j++) {
          const r = Math.floor(j / 4);
          block(x-r, y-h+j, r*2+1, 1, color);
        }
      }
    }
  }
}

function sprite(node, stage, pose = "idle", index = 0) {
  node.style.backgroundImage = 'url("./art/' + stage + '.png")';
  node.style.backgroundPosition = (100 * index / 31) + "% " + (100 * poses.indexOf(pose) / 6) + "%";
}
const motion = () => ui.prefs.motion && !reduced.matches;
function animate() {
  if (document.hidden) return;
  if (intro && (!motion() || ui.prefs.paused || Date.now() >= intro.end)) stopIntro();
  const active = motion() && !ui.prefs.paused;
  const index = active ? frame++ % 32 : 0;
  if (page === "gallery") sprite($("#selectedDragon"), selected, "idle", index);
  if (page !== "overview") return;
  const playing = active && Date.now() < effectUntil;
  let pose = playing ? effect : quotaState(ui.report?.quotas || [], now());
  let stage = ui.report?.stage || 0;
  if (intro) {
    stage = Math.min(stage, intro.from + Math.floor((Date.now()-intro.start) / intro.speed));
    pose = "evolving";
    text("#stage", names[stage]);
    text("#level", "Lv." + levels[stage]);
  }
  $("#gain").hidden = !playing || pose !== "feeding";
  $("#dragon").classList.toggle("feeding", playing && pose === "feeding");
  sprite($("#dragon"), stage, pose, index);
}
function stopIntro() {
  intro = null;
  $("#skip").hidden = true;
  text("#stage", names[ui.report?.stage || 0]);
  text("#level", "Lv." + (ui.report?.level || 1));
}
function play(from) {
  if (!motion() || ui.prefs.paused || !ui.report) return;
  navigate("overview");
  const speed = from ? 900 : 420;
  const start = Date.now();
  intro = { from, start, speed, end: start + (ui.report.stage - from + 1) * speed };
  $("#skip").hidden = false;
}
function effectFor(pose, ms) {
  effect = pose;
  effectUntil = Date.now() + ms;
}

function updateTimers() {
  const t = now();
  for (const { label, reset, row } of timers) {
    label.textContent = countdown(reset - t);
    row.classList.toggle("expired", reset <= t);
  }
  if (today !== dayKey(Date.now())) {
    today = dayKey(Date.now());
    render();
  }
}

function renderQuota() {
  const source = $("#source").value;
  const rows = quotaRows(ui.report?.quotas || [], source);
  const newest = rows.reduce((best, q) => (q.observed || 0) > best.observed ? q : best, { observed: 0 });
  text("#quotaTime", newest.observed
    ? (origins[newest.origin] || "快照") + " · " + clock(newest.observed)
    : "暂无额度数据");
  text("#note", ui.report?.sources.find(r => r.source === source)?.note || "");
  timers = [];
  $("#windows").replaceChildren(...rows.map(q => {
    const missing = q.remaining == null;
    const item = el("div", "", "quotaItem" + (missing ? " missing" : ""));
    const ink = missing ? "secondary" : q.remaining < 20 ? "gold" : q.window === "5h" ? "violet" : "aqua";
    item.style.setProperty("--ink", "var(--" + ink + ")");
    const name = el("span", windowName(q.window));
    name.title = name.textContent;
    const line = el("div", "", "row");
    const timer = el("span", "", "hint");
    if (q.reset) {
      timers.push({ label: timer, reset: q.reset, row: item });
      timer.title = "重置于 " + clock(q.reset) + "（上海时间）";
    }
    if (q.observed) item.title = "更新于 " + clock(q.observed) + "（上海时间）";
    line.append(name, timer, el("strong", missing ? "暂无数据" : Math.floor(q.remaining) + "%"));
    item.append(line);
    if (!missing) {
      const bar = el("div", "", "meter"), fill = el("i");
      fill.style.width = q.remaining + "%";
      bar.append(fill);
      item.append(bar);
    }
    return item;
  }));
  updateTimers();
}

function plot(id, count) {
  const graph = $(id);
  const rows = summary.last30.slice(-count);
  const max = Math.max(1, ...rows.map(d => d.total));
  graph.classList.toggle("dense", count > 7);
  graph.replaceChildren(...rows.map(({ day, total, desktop, cli }, i) => {
    const button = el("button");
    const bar = el("i", "", total ? "" : "zero");
    bar.style.height = (total / max) * (count === 7 ? 76 : 94) + "%";
    button.append(bar);
    if (count === 7) button.append(i === 6 ? "今日" : day.slice(5).replace("-", "/"));
    button.title = day + " · " + exact(total) + " Token\nDesktop " + exact(desktop) + " · CLI " + exact(cli);
    button.setAttribute("aria-label", button.title);
    button.onclick = () => notice(button.title);
    return button;
  }));
  return rows.reduce((n, day) => n + day.total, 0);
}
function trend() {
  $("#week").setAttribute("aria-pressed", String(range === 7));
  $("#month").setAttribute("aria-pressed", String(range === 30));
  text("#periodTotal", "最近 " + range + " 天 · 合计 " + exact(plot("#graph", range)) + " Token");
}
function line(label, value, tag = "div") {
  const row = el(tag, "", "line");
  row.append(el("span", label), el("strong", value));
  return row;
}
function showNumber(node, n) {
  node.textContent = compact(n);
  node.title = exact(n) + " Token";
}
function renderStats(report) {
  trend();
  $("#periods").replaceChildren(...[
    ["今日", summary.today], ["本周", summary.week], ["本月", summary.month],
  ].map(([title, n]) => {
    const item = el("div"), number = el("strong");
    showNumber(number, n);
    item.append(el("span", title), number);
    return item;
  }));
  $("#tools").replaceChildren(...report.sources.map(r => {
    const item = line(tools[r.source],
      r.total ? compact(r.today) + " / " + compact(r.total) : "暂无用量记录", "button");
    if (r.total) item.title = exact(r.today) + " / " + exact(r.total) + " Token";
    if (r.note) item.append(el("small", r.note));
    item.onclick = () => {
      $("#source").value = r.source;
      renderQuota();
      navigate("overview");
    };
    return item;
  }));
  const share = n => report.total
    ? exact(n) + " · " + (100 * n / report.total).toFixed(1) + "%"
    : "—";
  $("#numbers").replaceChildren(
    line("历史累计", exact(report.total)),
    line("可核实用量", exact(summary.verified)),
    line("估算用量", exact(report.estimated)),
    line("Desktop", share(report.desktop)),
    line("CLI", share(report.cli)),
    line("输入", exact(summary.input)),
    line("其中缓存", exact(summary.cached)),
    line("输出", exact(summary.output)),
    line("历史导入", exact(report.historical)),
    line("历史折算经验", exact(Math.floor(report.historical / 2)) + " EXP"),
    line("累计经验", exact(report.experience) + " EXP"),
  );
}
function collection() {
  const stage = ui.report?.stage || 0;
  const next = levels[stage + 1];
  text(".collection h3", names[selected]);
  text(".collection p", "第 " + (selected + 1) + " 阶 · Lv." + levels[selected] + " 解锁");
  text(".collection small", next ? "下一阶段 · Lv." + next : "已解锁全部形态");
  for (const [i, button] of $$("#collectionGrid button").entries()) {
    button.disabled = i > stage;
    button.querySelector("span:last-of-type").textContent = i > stage ? "未解锁" : names[i];
    button.setAttribute("aria-pressed", String(selected === i));
  }
  sprite($("#selectedDragon"), selected);
  $("#replay").disabled = !motion() || ui.prefs.paused || !ui.report;
}
function settings() {
  for (const box of $$("#preferences input")) {
    box.checked = box.name === "login" ? ui.login : ui.prefs[box.name];
    box.disabled = ui.revision <= 0 || (ui.busy && box.name !== "paused");
  }
  text("#lastCheck", ui.prefs.paused ? "已暂停" : ui.busy ? "正在更新…"
    : ui.updated ? clock(ui.updated) : "尚未更新");
  text("#overlap", ui.report?.unresolved ? ui.report.unresolved + " 条记录有冲突，已保留，重叠用量不重复计入。" : "");
  $("#restore").disabled = ui.busy || !ui.report?.backup;
  for (const id of ["exportFile","importFile","clear"]) $("#" + id).disabled = ui.busy || !ui.report;
}
function render() {
  settings();
  collection();
  const { report, prefs, busy } = ui;
  $("#refreshBtn").classList.toggle("busy", busy);
  $("#refreshBtn").disabled = busy || prefs.paused;
  $("#resume").hidden = !prefs.paused;
  renderQuota();
  if (!report) {
    if (ui.error) text("#nextLevel", ui.error);
    return;
  }
  summary = totals(report.days);
  if (!intro) stopIntro();
  const { ratio, left } = progress(report.level, report.experience);
  $("#xpBar").style.width = ratio * 100 + "%";
  text("#percent", Math.floor(ratio * 100) + "%");
  text("#nextLevel", left ? "距离升级还需 " + compact(left) + " EXP" : "已满级 · " + compact(report.experience) + " EXP");
  showNumber($("#today"), summary.today);
  showNumber($("#all"), report.total);
  text("#totalLabel", report.estimated ? "累计消耗（含估算）" : "累计消耗");
  text("#seven", compact(plot("#miniGraph", 7)) + " Token");
  renderStats(report);
  animate();
}

function receive(next) {
  if (next.revision <= ui.revision) return;
  const old = ui;
  ui = next;
  const r = ui.report;
  if (r && old.report?.stage !== r.stage) selected = r.stage;
  if (ui.prefs.introduced || !ui.updated) announcing = false;
  if (ui.error) notice(ui.error, "error");
  else if (ui.message) notice(ui.message);
  if (r && ui.updated && !ui.busy && !ui.prefs.paused) {
    if (!ui.prefs.introduced && !announcing && r.total > 0) {
      announcing = true;
      if (page === "overview") play(0);
      control("introduced");
    } else if (old.updated && ui.updated !== old.updated && old.report) {
      const gain = r.experience - old.report.experience;
      if (r.stage > old.report.stage && page === "overview") play(old.report.stage);
      else if (gain > 0 && r.total - r.historical > old.report.total - old.report.historical) {
        text("#gain", "+" + compact(gain) + " EXP");
        effectFor("feeding", 2700);
      }
    }
    if (ui.prefs.alerts && ui.updated !== old.updated && r.alerts.length) {
      const alert = r.alerts.find(a => a.kind === "full") || r.alerts[0];
      if (alert.kind === "full") effectFor("restored", 4000);
      notice(tools[alert.source] + " · " + windowName(alert.window) + "\n" + alertTitles[alert.kind], alert.kind);
    }
  }
  render();
}

function confirmAction(action, title, detail) {
  const dialog = $("#confirm");
  text("#confirm h3", title);
  text("#confirm p", detail);
  dialog.returnValue = "";
  dialog.onclose = () => { if (dialog.returnValue === "ok") control(action); };
  dialog.showModal();
}
function init() {
  drawSky();
  for (const button of $$("[data-page]")) button.onclick = () => navigate(button.dataset.page);
  for (const [source, name] of Object.entries(tools)) {
    const option = el("option", name);
    option.value = source;
    $("#source").append(option);
  }
  $("#source").onchange = renderQuota;
  for (const [stage, level] of levels.entries()) {
    const button = el("button");
    const dragon = el("span", "", "dragon");
    sprite(dragon, stage);
    button.append(dragon, el("span"), el("small", "Lv." + level));
    button.onclick = () => { selected = stage; collection(); };
    $("#collectionGrid").append(button);
  }
  for (const [key, label] of Object.entries({
    paused: "暂停监测", online: "允许官方客户端在线查询额度",
    alerts: "额度与进化提醒", motion: "像素动画", login: "开机时在后台启动",
  })) {
    const row = el("label", label), check = el("input");
    check.type = "checkbox";
    check.name = key;
    check.onchange = () => { check.disabled = true; control(key); };
    row.append(check);
    $("#preferences").append(row);
  }
  $("#replay").onclick = () => play(0);
  $("#skip").onclick = stopIntro;
  $("#week").onclick = () => { range = 7; trend(); };
  $("#month").onclick = () => { range = 30; trend(); };
  $("#refreshBtn").onclick = () => control("refresh");
  $("#resume").onclick = () => control("paused");
  $("#quit").onclick = () => control("quit");
  $("#exportFile").onclick = () => native.core.invoke("archive", { save: true }).catch(fail);
  $("#importFile").onclick = () => native.core.invoke("archive", { save: false }).catch(fail);
  $("#restore").onclick = () => confirmAction("restore", "恢复备份？",
    "将回到上次合并存档前的进度，撤销此后的变更。建议先导出当前存档。");
  $("#clear").onclick = () => confirmAction("clear", "清空本地统计？",
    "将删除本机进度和自动备份，随后暂停监测。原工具日志和已导出的存档会保留。恢复监测时会重新导入可用历史。");
  reduced.addEventListener("change", collection);
  text("#version", "TokenDragon · 2.0.0-preview.1 · 个人免费使用");
  render();
  animate();
  window.setInterval(updateTimers, 1000);
  window.setInterval(animate, 125);
  native.event.listen("changed", event => receive(event.payload))
    .then(() => native.core.invoke("snapshot")).then(receive).catch(fail);
}
init();
