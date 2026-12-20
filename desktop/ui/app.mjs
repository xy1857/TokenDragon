import {
  alertTitles, clock, compact, countdown, dayKey, exact, levels, historyPreview, names as chineseNames,
  poses, progress, quotaRows, quotaState, tools, totals, windowName,
} from "./model.mjs";
import { englishNames, strings, applyLanguage } from "./i18n.mjs";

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
const sections = ["gallery", "stats", "settings"];
let language = "zh", names = chineseNames;
const tr = (zh, en) => language === "en" ? en : zh;
const label = key => tr(...strings[key]);
const noData = () => tr("暂无数据", "No data");
const confirmed = r => !!r?.historyConfirmed;
const currentStage = () => confirmed(ui.report) ? ui.report.stage : 0;
const originLabels = {
  client: ["官方客户端", "Official client"], log: ["日志快照", "Local logs"],
  agy: ["官方客户端", "Official client"], bridge: ["本机导入","Local import"],
};
const englishAlerts = {
  low: "Under 20% remaining", rest: "Your dragon is resting",
  charge: "Your dragon is charging", full: "Back at full power!",
};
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
function fail(error) {
  const detail = error === "worker"
    ? tr("监测任务已结束", "The monitoring process has stopped.")
    : tr("无法读取面板状态", "Unable to read panel data.");
  if ($("#history").open) { historyError(detail); settings(); }
  else notice(detail, "error");
}
const control = action => native.core.invoke("control", { action }).catch(fail);

function navigate(next) {
  hideTip();
  page = next;
  if (next !== "overview") stopIntro();
  $("#overview").hidden = next !== "overview";
  $("#details").hidden = next === "overview";
  text("#details h2", next === "overview" ? "" : label(next));
  for (const id of sections) $("#" + id).hidden = id !== next;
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
  const active = motion() && !ui.prefs.paused && confirmed(ui.report);
  const index = active ? frame++ % 32 : 0;
  if (page === "gallery") sprite($("#selectedDragon"), selected, "idle", index);
  if (page !== "overview") return;
  const playing = active && Date.now() < effectUntil;
  let pose = playing ? effect : quotaState(ui.report?.quotas || [], now());
  let stage = currentStage();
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
  text("#stage", names[currentStage()]);
  text("#level", "Lv." + (confirmed(ui.report) ? ui.report.level : 1));
}
function play(from) {
  if (!motion() || ui.prefs.paused || !confirmed(ui.report)) return;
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

// Instant local popovers support pointer, keyboard and tap. Never wait for
// system title delays or leave a stale tooltip over an adjacent day.
let tipOwner = null;
function hideTip() {
  $("#usageTip").hidden = true;
  tipOwner = null;
}
function showTip(node) {
  const tip = $("#usageTip");
  const info = node.dataset.detail;
  if (!info || !node.isConnected) return hideTip();
  tipOwner = node;
  tip.textContent = info;
  tip.hidden = false;
  const r = node.getBoundingClientRect();
  const w = tip.offsetWidth, h = tip.offsetHeight;
  const above = r.top - h - 8;
  tip.style.top = Math.max(6, above > 6 ? above : Math.min(r.bottom + 8, window.innerHeight - h - 6)) + "px";
  tip.style.left = Math.max(6, Math.min((r.left + r.right - w) / 2, window.innerWidth - w - 6)) + "px";
}
function detail(node, rows) {
  node.dataset.detail = rows.filter(Boolean).join("\n");
  node.setAttribute("aria-label", node.dataset.detail);
  node.tabIndex = 0;
  node.onmouseenter = node.onfocus = node.onclick = () => showTip(node);
  node.onmouseleave = node.onblur = () => { if (tipOwner === node) hideTip(); };
  if (tipOwner === node) showTip(node);
}
function dayDetail(d) {
  const usage = d.total ? [
    tr("可核实用量 ", "Verified ") + exact(d.total) + " Token",
    "Desktop " + exact(d.desktop) + "   ·   CLI " + exact(d.cli),
    ...Object.entries(tools).filter(([source]) => d.tools?.[source] > 0)
      .map(([source, name]) => name + "  " + exact(d.tools[source])),
  ] : [noData()];
  return [d.day, ...usage];
}
function metricsDetail(report, left) {
  const d = summary.last30[29];
  detail($("#dailyMetric"), d.total ? [
    label("today") + "  " + exact(d.total) + " Token",
    tr("输入  ", "Input  ") + exact(d.input),
    tr("其中缓存  ", "Cached input  ") + exact(d.cached),
    tr("输出  ", "Output  ") + exact(d.output),
  ] : [label("today"), noData()]);
  const rate = report.historyPercent;
  const fresh = report.total - report.historical;
  detail($("#totalMetric"), [
    tr("累计计入  ", "Total credited  ") + exact(report.experience) + " Token",
    tr("原始历史  ", "Raw history  ") + exact(report.historical),
    tr("其中估算  ", "Estimated  ") + exact(report.estimated),
    tr("历史折算 ", "History at ") + rate + "%  ·  " + exact(report.experience - fresh),
    tr("新增用量  ", "New usage  ") + exact(fresh),
  ]);
  const next = levels[report.stage + 1];
  detail($(".xp"), [
    tr("累计经验  ", "Total EXP  ") + exact(report.experience),
    left ? tr("距离升级  ", "To next level  ") + exact(left) + " EXP" : tr("已满级", "Max level"),
    next && tr("下一形态  Lv.", "Next form  Lv.") + next,
  ]);
}

function quotaDetail(node, q) {
  const expired = q.reset ? q.reset <= now() : q.observed && now() - q.observed >= 1800;
  node.classList.toggle("expired", !!expired);
  const measured = summary.last30[29].tools?.[q.source];
  const percent = n => Number(n.toFixed(2)) + "%";
  const when = ts => ts ? clock(ts) + tr("（上海时间）", " (UTC+8)") : noData();
  detail(node, [
    tools[q.source] + " · " + windowName(q.window, language),
    expired && tr("快照已过期，等待确认", "Expired snapshot · awaiting update"),
    q.remaining == null ? noData()
      : tr("已用 ", "Used ") + percent(100 - q.remaining) + "   ·   " + tr("剩余 ", "Left ") + percent(q.remaining),
    tr("重置  ", "Resets  ") + when(q.reset),
    tr("更新  ", "Updated  ") + when(q.observed),
    tr("今日实测  ", "Measured today  ") + (measured ? exact(measured) + " Token" : noData()),
  ]);
}
function updateTimers() {
  const t = now();
  for (const { label, q, row } of timers) {
    if (q.reset) label.textContent = countdown(q.reset - t, language);
    if (!row.classList.contains("expired") && t >= (q.reset || q.observed + 1800)) quotaDetail(row, q);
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
    ? tr(...(originLabels[newest.origin] || ["快照","Snapshot"])) + " · " + clock(newest.observed)
    : tr("暂无额度数据", "Quota unavailable"));
  text("#note", language !== ui.language ? "" : ui.report?.sources.find(r => r.source === source)?.note || "");
  timers = [];
  $("#windows").replaceChildren(...rows.map(q => {
    const missing = q.remaining == null;
    const item = el("div", "", "quotaItem" + (missing ? " missing" : ""));
    const ink = missing ? "secondary" : q.remaining < 20 ? "gold" : q.window === "5h" ? "violet" : "aqua";
    item.style.setProperty("--ink", "var(--" + ink + ")");
    const line = el("div", "", "row");
    const timer = el("span", "", "hint");
    if (q.reset || q.observed) timers.push({ label: timer, q, row: item });
    line.append(el("span", windowName(q.window, language)), timer,
      el("strong", missing ? noData() : Math.floor(q.remaining) + "%"));
    item.append(line);
    if (!missing) {
      const bar = el("div", "", "meter"), fill = el("i");
      fill.style.width = q.remaining + "%";
      bar.append(fill);
      item.append(bar);
    }
    quotaDetail(item, q);
    return item;
  }));
  if (tipOwner && !tipOwner.isConnected) hideTip();
  updateTimers();
}

function plot(id, count) {
  const graph = $(id);
  const rows = summary.last30.slice(-count);
  const max = Math.max(1, ...rows.map(d => d.total));
  graph.classList.toggle("dense", count > 7);
  // Preserve keyboard focus and hover across scans when the date is unchanged.
  if (graph.children.length !== count)
    graph.replaceChildren(...rows.map(() => el("button")));
  rows.forEach((day, i) => {
    const button = graph.children[i];
    const bar = el("i", "", day.total ? "" : "zero");
    bar.style.height = (day.total / max) * (count === 7 ? 76 : 94) + "%";
    button.replaceChildren(bar);
    if (count === 7) button.append(i === 6 ? label("today") : day.day.slice(5).replace("-", "/"));
    detail(button, dayDetail(day));
  });
  if (tipOwner && !tipOwner.isConnected) hideTip();
  return rows.reduce((n, day) => n + day.total, 0);
}
function trend() {
  $("#week").setAttribute("aria-pressed", String(range === 7));
  $("#month").setAttribute("aria-pressed", String(range === 30));
  text("#periodTotal", tr("最近 " + range + " 天 · 合计 ", "Last " + range + " days · ") + exact(plot("#graph", range)) + " Token");
}
function line(label, value, tag = "div") {
  const row = el(tag, "", "line");
  row.append(el("span", label), el("strong", value));
  return row;
}
function showNumber(node, n) {
  node.textContent = compact(n);
}
function renderStats(report) {
  trend();
  $("#periods").replaceChildren(...[
    [label("today"), summary.today], [tr("本周","Week"), summary.week], [tr("本月","Month"), summary.month],
  ].map(([title, n]) => {
    const item = el("div"), number = el("strong");
    showNumber(number, n);
    item.append(el("span", title), number);
    detail(item,[title + "  " + exact(n) + " Token"]);
    return item;
  }));
  $("#tools").replaceChildren(...report.sources.map(r => {
    const measured = summary.last30[29].tools?.[r.source] || 0;
    const item = line(tools[r.source],
      r.total ? compact(measured) + " / " + compact(r.total) : tr("暂无用量记录", "No usage recorded"), "button");
    if (r.total) item.title = exact(measured) + " / " + exact(r.total) + " Token";
    if (r.note && language === ui.language) item.append(el("small", r.note));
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
  const fresh = report.total - report.historical;
  $("#numbers").replaceChildren(
    line(tr("原始累计", "Raw total"), exact(report.total)),
    line(tr("可核实用量","Verified usage"), exact(summary.verified)),
    line(tr("估算用量","Estimated usage"), exact(report.estimated)),
    line("Desktop", share(report.desktop)),
    line("CLI", share(report.cli)),
    line(tr("输入","Input"), exact(summary.input)),
    line(tr("其中缓存","Cached input"), exact(summary.cached)),
    line(tr("输出","Output"), exact(summary.output)),
    line(tr("原始历史","Raw history"), exact(report.historical)),
    line(tr("历史折算 ","Credited at ") + report.historyPercent + "%", exact(report.experience - fresh)),
    line(tr("新增用量","New usage"), exact(fresh)),
    line(tr("累计经验","Total EXP"), exact(report.experience) + " EXP"),
  );
}

function collection() {
  const stage = currentStage();
  const highest = Math.max(stage, ui.report?.highestStage ?? 0);
  const next = levels[highest + 1];
  text(".collection h3", names[selected]);
  text(".collection p", tr("第 " + (selected + 1) + " 阶 · Lv." + levels[selected] + " 解锁",
    "Stage " + (selected + 1) + " · Unlocks at Lv." + levels[selected]));
  text(".collection small", next ? tr("下一解锁 · Lv.", "Next unlock · Lv.") + next
    : tr("已解锁全部形态","All forms unlocked"));
  for (const [i, button] of $$("#collectionGrid button").entries()) {
    button.disabled = i > highest;
    button.querySelector("span:last-of-type").textContent = i > highest ? tr("未解锁","Locked") : names[i];
    button.setAttribute("aria-pressed", String(selected === i));
  }
  sprite($("#selectedDragon"), selected);
  $("#replay").disabled = !motion() || ui.prefs.paused || !confirmed(ui.report);
}

let committing = null, requestedLanguage = null;
function historyError(message = "") {
  $("#historyError").hidden = !message;
  text("#historyError", message);
  if (message) committing = null;
}
function previewHistory() {
  const r = ui.report;
  if (!r) return;
  const percent = Number($("#historyRate").value);
  const result = historyPreview(r, percent);
  text("#selectedRate", percent + "%");
  text("#previewLevel", "Lv." + result.level + " · " + names[result.stage]);
  text("#previewEXP", exact(result.experience) + " EXP");
  sprite($("#previewDragon"), result.stage);
  $("#previewTotals").replaceChildren(
    line(tr("原始历史","Raw history"), exact(r.historical)),
    line(tr("历史折算","Credited history"), exact(result.historical)),
    line(tr("新增用量","New usage"), exact(result.fresh)),
    line(tr("累计计入","Credited total"), exact(result.experience)),
  );
  text("#historyNote", tr("确认后才会改变等级。已解锁的图鉴会保留，原始用量可在统计里查看。",
    "Your level changes only when you apply. Unlocked forms are kept. See Usage for raw totals."));
  text("#cancelRate", confirmed(r) ? label("cancel") : label("quit"));
  for (const preset of $$("[data-rate]"))
    preset.setAttribute("aria-pressed", String(Number(preset.dataset.rate) === percent));
}
function openHistory() {
  hideTip();
  if (!ui.report || $("#history").open) return;
  $("#historyRate").value = String(ui.report.historyPercent ?? 50);
  historyError();
  previewHistory();
  $("#history").showModal();
}
function settings() {
  for (const box of $$("#preferences input")) {
    box.checked = box.name === "login" ? ui.login : ui.prefs[box.name];
    box.disabled = ui.revision <= 0 || (ui.busy && box.name !== "paused");
  }
  for (const select of $$(".language select")) {
    select.value = requestedLanguage || ui.prefs.language || "system";
    select.disabled = ui.revision <= 0 || committing !== null || requestedLanguage !== null;
  }
  $("#adjustHistory").disabled = ui.busy || !ui.report || (!ui.updated && !ui.prefs.paused && !confirmed(ui.report));
  text("#adjustHistory strong", ui.report ? ui.report.historyPercent + "% ›" : "—");
  $("#saveRate").disabled = ui.busy || !ui.report || committing !== null;
  $("#historyRate").disabled = committing !== null;
  for (const button of $$("[data-rate]")) button.disabled = committing !== null;
  text("#lastCheck", ui.prefs.paused ? tr("已暂停","Paused") : ui.busy ? tr("正在更新…","Updating…")
    : ui.updated ? clock(ui.updated) : tr("尚未更新","Not updated yet"));
  text("#overlap", ui.report?.unresolved ? ui.report.unresolved + tr(" 条记录有冲突，已保留，重叠用量不重复计入。",
    " conflicting records kept. Overlapping usage counts once.") : "");
  $("#restore").disabled = ui.busy || !ui.report?.backup;
  for (const id of ["exportFile","importFile","clear"]) $("#" + id).disabled = ui.busy || !ui.report;
  text("#version", ["TokenDragon", ui.version, tr("个人免费使用","Free for personal use")].filter(Boolean).join(" · "));
}
function render() {
  settings();
  collection();
  const { report, prefs, busy } = ui;
  $("#refreshBtn").classList.toggle("busy", busy);
  $("#refreshBtn").disabled = busy || prefs.paused;
  $("#resume").hidden = !prefs.paused;
  summary = totals(report?.days || []);
  renderQuota();
  if (!report) {
    $("#xpBar").style.width = "0%";
    text("#percent", "—");
    text("#nextLevel", ui.error || tr("正在读取本机统计…", "Loading local usage…"));
    text("#stage", names[0]);
    text("#totalLabel", tr("累计消耗","Total"));
    return;
  }
  if (!intro) stopIntro();
  const { ratio, left } = progress(report.level, report.experience);
  const ready = confirmed(report);
  $("#xpBar").style.width = (ready ? ratio * 100 : 0) + "%";
  text("#percent", ready ? Math.floor(ratio * 100) + "%" : "—");
  text("#nextLevel", !ready ? tr("待确认历史比例", "History credit pending")
    : left ? tr("距离升级还需 " + compact(left) + " EXP", compact(left) + " EXP to next level")
    : tr("已满级 · ", "Max level · ") + compact(report.experience) + " EXP");
  showNumber($("#today"), summary.today);
  showNumber($("#all"), ready ? report.experience : null);
  text("#totalLabel", report.estimated && report.historyPercent > 0
    ? tr("累计消耗（含估算）","Total (incl. est.)") : tr("累计消耗","Total"));
  if (ready) metricsDetail(report, left);
  else for (const node of $$("#dailyMetric, #totalMetric, .xp")) detail(node, [tr("待定级","Level pending")]);
  text("#seven", compact(plot("#miniGraph", 7)) + " Token");
  renderStats(report);
  if ($("#history").open) previewHistory();
  else if (!ready && !busy && !ui.cleared && (ui.updated || prefs.paused)) openHistory();
  animate();
}
function setLanguage(lang) {
  hideTip();
  $("#notice").hidden = true;
  language = lang;
  names = lang === "en" ? englishNames : chineseNames;
  applyLanguage(lang);
  if (page !== "overview") text("#details h2", label(page));
  if ($("#confirm").open) describeConfirm();
  if ($("#history").open) historyError();
}

function receive(next) {
  if (next.revision <= ui.revision) return;
  const old = ui;
  ui = next;
  const r = ui.report;
  if (ui.prefs.language === requestedLanguage) requestedLanguage = null;
  const target = requestedLanguage === "system" ? ui.system : requestedLanguage;
  const resolved = target || ui.language || "zh";
  const switched = !!old.report && (old.language !== ui.language || requestedLanguage !== null);
  if (resolved !== language) setLanguage(resolved);
  if (r && (old.report?.stage !== r.stage || confirmed(old.report) !== confirmed(r))) selected = currentStage();
  if (ui.prefs.introduced || !ui.updated) announcing = false;
  if (ui.error) {
    if ($("#history").open) historyError(ui.error);
    else notice(ui.error, "error");
  } else if (ui.message) notice(ui.message);
  if (!ui.busy && confirmed(r) && committing === r.historyPercent && !ui.error) {
    committing = null;
    $("#history").close();
    if (confirmed(old.report)) notice(tr("已更新历史折算比例", "History credit updated."));
  }
  const scanned = (ui.scans ?? ui.updated) > (old.scans ?? old.updated ?? 0);
  const changedRate = old.report && r && old.report.historyPercent !== r.historyPercent;
  if (changedRate || !confirmed(r)) { effectUntil = 0; stopIntro(); }
  if (r && ui.updated && !ui.busy && !ui.prefs.paused) {
    if (confirmed(r) && !ui.prefs.introduced && !announcing && r.total > 0 && !switched) {
      announcing = true;
      if (page === "overview") play(0);
      control("introduced");
    } else if (confirmed(r) && confirmed(old.report) && scanned && !changedRate && !switched) {
      const gain = (r.total - r.historical) - (old.report.total - old.report.historical);
      if (gain > 0 && r.stage > old.report.stage && page === "overview") play(old.report.stage);
      else if (gain > 0) {
        text("#gain", "+" + compact(gain) + " EXP");
        effectFor("feeding", 2700);
      }
    }
    if (ui.prefs.alerts && scanned && !switched && r.alerts.length) {
      const alert = r.alerts.find(a => a.kind === "full") || r.alerts[0];
      if (alert.kind === "full") effectFor("restored", 4000);
      const title = tr(alertTitles[alert.kind],englishAlerts[alert.kind]);
      notice(tools[alert.source] + " · " + windowName(alert.window, language) + "\n" + title, alert.kind);
    }
  }
  render();
}

let confirmOp;
function describeConfirm() {
  const restore = confirmOp === "restore";
  text("#confirm h3", restore ? tr("恢复备份？","Restore backup?") : tr("清空本地统计？","Clear local usage?"));
  text("#confirm p", restore
    ? tr("将回到上次合并存档前的进度，撤销此后的变更。建议先导出当前存档。",
      "Restore progress from before the last merge. Later changes will be undone. Export the current save first to keep it.")
    : tr("将删除本机进度和自动备份，随后暂停监测。原工具日志和已导出的存档会保留。恢复监测时会重新导入可用历史。",
      "Deletes local progress and the automatic backup, then pauses monitoring. Original logs and exported saves are kept. Available history will be imported again when monitoring resumes."));
}
function confirmAction(action) {
  const dialog = $("#confirm");
  confirmOp = action;
  describeConfirm();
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
  for (const key of ["paused","online","alerts","motion","login"]) {
    const row = el("label"), check = el("input"), caption = el("span");
    caption.dataset.i = key;
    check.type = "checkbox";
    check.name = key;
    check.onchange = () => { check.disabled = true; control(key); };
    row.append(caption, check);
    $("#preferences").append(row);
  }
  for (const select of $$(".language select")) select.onchange = () => {
    requestedLanguage = select.value;
    setLanguage(requestedLanguage === "system" ? ui.system || ui.language : requestedLanguage);
    render();
    native.core.invoke("control", { action: "language:" + requestedLanguage }).catch(error => {
      requestedLanguage = null;
      setLanguage(ui.language);
      render();
      fail(error);
    });
  };
  $("#adjustHistory").onclick = openHistory;
  $("#historyRate").oninput = previewHistory;
  for (const button of $$("[data-rate]")) button.onclick = () => {
    $("#historyRate").value = button.dataset.rate;
    previewHistory();
  };
  $("#saveRate").onclick = () => {
    committing = Number($("#historyRate").value);
    historyError();
    settings();
    control("history:" + committing);
  };
  $("#cancelRate").onclick = () => {
    if (!confirmed(ui.report)) control("quit");
    else if (committing === null) $("#history").close();
  };
  $("#history").oncancel = event => {
    if (!confirmed(ui.report) || committing !== null) event.preventDefault();
  };
  document.addEventListener("keydown", e => { if (e.key === "Escape") hideTip(); });
  document.addEventListener("pointerdown", e => { if (!tipOwner?.contains(e.target)) hideTip(); });
  $("main").addEventListener("scroll", hideTip);
  window.addEventListener("blur", hideTip);
  window.addEventListener("resize", hideTip);
  $("#replay").onclick = () => play(0);
  $("#skip").onclick = stopIntro;
  $("#week").onclick = () => { range = 7; trend(); };
  $("#month").onclick = () => { range = 30; trend(); };
  $("#refreshBtn").onclick = () => control("refresh");
  $("#resume").onclick = () => control("paused");
  $("#quit").onclick = () => control("quit");
  $("#exportFile").onclick = () => native.core.invoke("archive", { save: true }).catch(fail);
  $("#importFile").onclick = () => native.core.invoke("archive", { save: false }).catch(fail);
  $("#restore").onclick = () => confirmAction("restore");
  $("#clear").onclick = () => confirmAction("clear");
  reduced.addEventListener("change", collection);
  setLanguage(window.navigator.language.toLowerCase().startsWith("zh") ? "zh" : "en");
  render();
  animate();
  window.setInterval(updateTimers, 1000);
  window.setInterval(animate, 125);
  native.event.listen("changed", event => receive(event.payload))
    .then(() => native.core.invoke("snapshot")).then(receive).catch(fail);
}
init();
