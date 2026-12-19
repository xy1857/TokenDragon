import { test } from "node:test";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { dayKey, tools } from "../ui/model.mjs";

test("desktop panel renders native reports, handles actions and rejects stale events", async t => {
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
  await import("../ui/app.mjs");
  const tokens = {total:600, input:400, output:200, cached:180};
  const report = {
    level: 5, stage: 1, experience: 288000,
    total: 576000, estimated: 574800, historical: 576000, desktop:575400, cli:600,
    days: [{day:dayKey(Date.now()), desktop:tokens, cli:tokens}],
    sources: Object.keys(tools).map(source => ({
      source, total:source === "codex" ? 576000 : 0, today:source === "codex" ? 1200 : 0,
      note: source === "claude" ? "<img src=secret>" : "",
    })),
    quotas:[{source:"codex", window:"7d", remaining:0, observed:100, reset:200, origin:"client"}],
    alerts:[], backup:true, unresolved:0,
  };
  const msg = {revision:1, updated:1, busy:false, report,
    prefs:{paused:false, online:true, motion:true, alerts:true, introduced:false}};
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
