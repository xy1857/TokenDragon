import { test } from "node:test";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { dayKey, tools } from "../ui/model.mjs";

let instances = 0;
async function panel(t) {
  const html = readFileSync(new URL("../ui/index.html", import.meta.url), "utf8");
  const dom = new JSDOM(html, { pretendToBeVisual: true });
  const { window } = dom;
  globalThis.window = window;
  globalThis.document = window.document;
  const timeout = globalThis.setTimeout;
  globalThis.setTimeout = () => 0;
  t.after(() => {
    window.close();
    globalThis.setTimeout = timeout;
    delete globalThis.window;
    delete globalThis.document;
  });
  const $ = selector => window.document.querySelector(selector);
  const $$ = selector => Array.from(window.document.querySelectorAll(selector));
  window.matchMedia = () => ({ matches: false, addEventListener() {} });
  window.HTMLCanvasElement.prototype.getContext = () => ({ fillRect() {} });
  window.HTMLDialogElement.prototype.showModal = function () { this.open = true; };
  window.HTMLDialogElement.prototype.close = function () { this.open = false; };
  window.setInterval = () => 0;
  let emit;
  const calls = [];
  window.__TAURI__ = {
    event: { listen: async (name, cb) => {
      assert.equal(name, "changed");
      emit = payload => cb({payload});
    }},
    core: { invoke: async (key, arg) => {
      if (key === "snapshot") return {revision:0, prefs:{}, report:null};
      calls.push([key, arg]);
    }},
  };
  await import("../ui/app.mjs?instance=" + (++instances));
  const tokens = {total:600, input:400, output:200, cached:180};
  const report = {
    level: 5, stage: 1, experience: 288000, historyConfirmed:true, historyPercent:50, highestStage:1,
    total: 576000, estimated: 574800, historical: 576000, desktop:575400, cli:600,
    days: [{day:dayKey(Date.now()), desktop:tokens, cli:tokens, tools:{codex:1200}}],
    sources: Object.keys(tools).map(source => ({
      source, total:source === "codex" ? 576000 : 0, today:source === "codex" ? 1200 : 0,
      note: source === "claude" ? "<img src=secret>" : "",
    })),
    quotas:[{source:"codex", window:"7d", remaining:0, observed:100, reset:200, origin:"client"}],
    alerts:[], backup:true, unresolved:0,
  };
  const msg = {language:"zh",revision:1, updated:1, busy:false, report,
    prefs:{paused:false, online:true, motion:true, alerts:true, introduced:false}};
  return { $, $$, calls, emit, report, msg };
}

test("desktop panel renders native reports, handles actions and rejects stale events", async t => {
  const { $, $$, calls, emit, report, msg } = await panel(t);
  emit(msg);
  assert.deepEqual(calls.pop(), ["control", {action:"introduced"}]);
  assert.equal($("#skip").hidden, false);
  $("#skip").click();
  assert.equal($("#stage").textContent, "破壳幼龙");
  assert.equal($("#today").textContent, "1.20K");
  assert.equal($("#totalLabel").textContent, "累计消耗（含估算）");
  assert.equal($("#source").options.length, 6);
  assert.deepEqual($$("#windows strong").map(n => n.textContent), ["暂无数据", "0%"]);
  assert.match($("#windows").textContent, /待确认重置/);
  assert.equal($$("#miniGraph button").length, 7);
  assert.equal($$("#collectionGrid button:disabled").length, 12);
  $("nav [data-page=gallery]").click();
  $("#collectionGrid button").click();
  assert.equal($(".collection h3").textContent, "龙蛋");
  $("nav [data-page=stats]").click();
  $("#month").click();
  assert.equal($$("#graph button").length, 30);
  assert.equal($$("#tools button").length, 6);
  $$("#tools button")[1].click();
  assert.equal($("#overview").hidden, false);
  assert.equal($("#source").value, "claude");
  assert.equal($("#note").textContent, "<img src=secret>");
  assert.equal($$("img").length, 0);
  const next = {...msg, revision:2, updated:2, prefs:{...msg.prefs, introduced:true},
    report:{...report, total:576123, experience:288123}};
  emit(next);
  assert.equal($("#gain").hidden, false);
  assert.equal($("#gain").textContent, "+123 EXP");
  emit({...next, revision:3, updated:3,
    report:{...next.report, alerts:[{source:"codex",window:"7d",kind:"full"}]}});
  assert.match($("#notice").textContent, /满血复活/);
  emit({...next, revision:4, prefs:{...next.prefs, paused:true}});
  emit(next);
  assert.equal($("#refreshBtn").disabled, true);
  $("#resume").click();
  assert.deepEqual(calls.pop(), ["control", {action:"paused"}]);
  $("nav [data-page=settings]").click();
  $("#preferences input[name=online]").click();
  assert.deepEqual(calls.pop(), ["control",{action:"online"}]);
  $("#exportFile").click();
  assert.deepEqual(calls.pop(), ["archive", {save:true}]);
  $("#importFile").click();
  assert.deepEqual(calls.pop(), ["archive", {save:false}]);
  $("#restore").click();
  $("#confirm").returnValue = "cancel";
  $("#confirm").onclose();
  assert.equal(calls.length, 0);
  $("#clear").click();
  $("#confirm").returnValue = "ok";
  $("#confirm").onclose();
  assert.deepEqual(calls.pop(), ["control", {action:"clear"}]);
});

test("hover, click and focus show exact daily usage, raw totals, tool breakdowns, stale quotas and XP", async t => {
  const { $, $$, emit, msg, report } = await panel(t);
  emit({...msg, prefs:{...msg.prefs,introduced:true}});
  assert.equal($("#all").textContent, "288.0K");
  const tip = $("#usageTip");
  const hover = selector => $(selector).dispatchEvent(new window.MouseEvent("mouseenter"));
  hover("#dailyMetric");
  assert.equal(tip.hidden, false);
  assert.match(tip.textContent, /1,200 Token\n输入  800\n其中缓存  360\n输出  400/);
  $("#dailyMetric").dispatchEvent(new window.MouseEvent("mouseleave"));
  assert.equal(tip.hidden, true);
  $("#totalMetric").focus();
  assert.match(tip.textContent, /原始历史  576,000/);
  assert.match(tip.textContent, /574,800/);
  assert.match(tip.textContent, /50%  ·  288,000/);
  hover("#miniGraph button:last-child");
  assert.match(tip.textContent, /Desktop 600   ·   CLI 600\nCodex  1,200/);
  hover("#miniGraph button:first-child");
  assert.match(tip.textContent, /暂无数据/);
  assert.doesNotMatch(tip.textContent, /Codex/);
  $("#windows .quotaItem:last-child").click();
  assert.match(tip.textContent, /快照已过期/);
  assert.match(tip.textContent, /已用 100%   ·   剩余 0%/);
  assert.match(tip.textContent, /更新 .*上海时间/);
  assert.match(tip.textContent, /今日实测  1,200 Token/);
  $("#windows .quotaItem:first-child").click();
  assert.match(tip.textContent, /5 小时额度\n暂无数据/);
  $(".xp").focus();
  assert.match(tip.textContent,/累计经验  288,000\n距离升级  162,000 EXP\n下一形态  Lv.15/);
  emit({...msg,revision:2, report:{...report, level:1000,stage:13,highestStage:13,
      total:20000000000,historical:0,estimated:0,experience:20000000000},
      prefs:{...msg.prefs,introduced:true}});
  $(".xp").click();
  assert.match(tip.textContent,/累计经验  20,000,000,000\n已满级/);
  assert.doesNotMatch(tip.textContent,/下一形态/);
  assert.equal($$("#collectionGrid button:disabled").length,0);
});

test("first launch previews 50%, requires confirmation, keeps past forms after lowering credit", async t => {
  const { $, $$, emit, msg, calls, report } = await panel(t);
  const pending = {...report,level:19,stage:2,total:11000000,historical:10000000,
    historyConfirmed:false,highestStage:0,experience:6000000};
  emit({...msg,report:pending});
  const modal = $("#history");
  assert.equal(modal.open,true);
  assert.equal($("#historyRate").value,"50");
  assert.equal($("#previewLevel").textContent,"Lv.19 · 萌芽龙");
  assert.equal($("#level").textContent,"Lv.1");
  assert.equal($("#skip").hidden,true);
  assert.equal($$("#collectionGrid button:disabled").length,13);
  $("[data-rate='0']").click();
  assert.equal($("#previewEXP").textContent,"1,000,000 EXP");
  $("[data-rate='100']").click();
  assert.equal($("#previewEXP").textContent,"11,000,000 EXP");
  assert.equal($$("#collectionGrid button:disabled").length,13);
  assert.equal(calls.length,0);
  $("[data-rate='50']").click();
  $("#saveRate").click();
  assert.deepEqual(calls.pop(),["control",{action:"history:50"}]);
  const accepted = {...pending,historyConfirmed:true,highestStage:2};
  emit({...msg,revision:2,report:accepted});
  assert.equal(modal.open,false);
  assert.deepEqual(calls.pop(),["control",{action:"introduced"}]);
  $("#skip").click();
  assert.equal($("#all").textContent,"6.00M");
  assert.match($("#numbers").textContent,/原始累计11,000,000/);
  $("nav [data-page=settings]").click();
  $("#adjustHistory").click();
  $("#historyRate").value = "20";
  $("#historyRate").dispatchEvent(new window.Event("input"));
  assert.match($("#previewLevel").textContent,/Lv.13 · 破壳幼龙/);
  $("#saveRate").click();
  assert.deepEqual(calls.pop(),["control",{action:"history:20"}]);
  emit({...msg,revision:3,report:{...accepted,historyPercent:20,experience:3000000,level:13,stage:1},
    prefs:{...msg.prefs,introduced:true}});
  assert.equal($("#all").textContent,"3.00M");
  assert.equal($("#level").textContent,"Lv.13");
  assert.equal($("#gain").hidden,true);
  assert.equal($$("#collectionGrid button:disabled").length,11);
  $$("#collectionGrid button")[2].click();
  assert.equal($(".collection h3").textContent,"萌芽龙");
  assert.equal(calls.length,0);
});

test("paused upgrade and language changes keep the preview, usage, and alerts independent", async t => {
  const { $, $$, emit, msg, calls, report } = await panel(t);
  const upgraded = {...msg,updated:0,language:"en",prefs:{...msg.prefs,
    introduced:true,paused:true,language:"system",online:false},report:{...report,historyConfirmed:false}};
  emit(upgraded);
  assert.equal($("#history").open,true);
  assert.equal($("#historyHeading").textContent,"History credit");
  assert.equal($("#historyRate").value,"50");
  $("#historyRate").value = "37";
  $("#historyRate").dispatchEvent(new window.Event("input"));
  assert.equal($("#previewEXP").textContent,"213,120 EXP");
  const select = $("#history select");
  select.value="zh";
  select.dispatchEvent(new window.Event("change"));
  assert.deepEqual(calls.pop(),["control",{action:"language:zh"}]);
  emit({...upgraded,language:"zh",prefs:{...upgraded.prefs,language:"zh"},revision:2});
  assert.equal($("#historyHeading").textContent,"历史用量折算");
  assert.equal($("#historyRate").value,"37");
  $("#saveRate").click();
  assert.deepEqual(calls.pop(),["control",{action:"history:37"}]);
  const adjusted = {...report,stage:0,level:4,historyPercent:37,experience:213120,
    alerts:[{source:"codex",window:"7d",kind:"full"}]};
  emit({...upgraded,language:"zh",report:adjusted,revision:3});
  assert.equal($("#history").open,false);
  assert.equal($("#all").textContent,"213.1K");
  assert.equal($("#gain").hidden,true);
  $("nav [data-page=settings]").click();
  const settings = $("#settings select");
  settings.value="system";
  settings.dispatchEvent(new window.Event("change"));
  assert.deepEqual(calls.pop(),["control",{action:"language:system"}]);
  emit({...upgraded,report:adjusted,revision:4});
  assert.equal($("#details h2").textContent,"Settings");
  assert.equal($("#all").textContent,"213.1K");
  assert.equal($("#notice").hidden,true);
  assert.equal($("#lastCheck").textContent,"Paused");
  assert.equal($("#stage").textContent,"Dragon Egg");
  assert.deepEqual($$("#windows strong").map(n => n.textContent),["No data","0%"]);
  assert.match($("#windows").textContent,/Awaiting reset/);
  assert.match($("#numbers").textContent,/Raw total576,000/);
  $("#dailyMetric").click();
  assert.match($("#usageTip").textContent,/Cached input/);
  assert.equal(calls.length,0);
});

test("empty startup waits for a completed scan, errors keep the choice, and cleared data stays paused", async t => {
  const { $, emit, msg, calls, report } = await panel(t);
  const pending = {...msg, language:"en", system:"en", version:"2.0.0", updated:0, busy:true, report:null};
  emit(pending);
  assert.equal($("#history").open,false);
  assert.match($("#nextLevel").textContent,/Loading/);
  assert.equal($("#xpBar").style.width,"0%");
  const empty = {...report,total:0,historical:0,experience:0,estimated:0,days:[],sources:[],
    level:1,stage:0,highestStage:0,historyConfirmed:false};
  emit({...pending,revision:2,busy:false,report:empty});
  assert.equal($("#history").open,false);
  assert.equal($("#adjustHistory").disabled,true);
  const ready = {...pending,revision:3,busy:false,report:empty,updated:1};
  emit(ready);
  assert.equal($("#history").open,true);
  $("[data-rate='0']").click();
  $("#saveRate").click();
  assert.deepEqual(calls.pop(),["control",{action:"history:0"}]);
  emit({...ready,revision:4,error:"Cannot save."});
  assert.equal($("#historyError").textContent,"Cannot save.");
  assert.equal($("#historyRate").value,"0");
  assert.equal($("#saveRate").disabled,false);
  $("#saveRate").click();
  assert.deepEqual(calls.pop(),["control",{action:"history:0"}]);
  emit({...ready,revision:5,report:{...empty,historyConfirmed:true,historyPercent:0}});
  assert.equal($("#history").open,false);
  assert.equal($("#skip").hidden,true);
  $("#dailyMetric").click();
  assert.match($("#usageTip").textContent,/No data/);
  emit({...ready,updated:0,revision:6,cleared:true,prefs:{...ready.prefs,paused:true}});
  assert.equal($("#history").open,false);
  assert.equal($("#resume").hidden,false);
  assert.equal(calls.length,0);
});
