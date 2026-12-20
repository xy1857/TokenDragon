import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  compact, countdown, dayKey, exact, levels, historyPreview, names, poses, progress,
  quotaRows, quotaState, tools, totals,
} from "../ui/model.mjs";

const file = name => readFileSync(new URL(name, import.meta.url));

test("each evolution stage has its own 32-frame x 7-pose Swift atlas", () => {
  assert.equal(names.length, 14);
  assert.equal(levels.length, 14);
  assert.equal(poses.length, 7);
  const seen = new Set();
  for (let stage = 0; stage < names.length; stage++) {
    const png = file("../ui/art/" + stage + ".png");
    assert.equal(png.subarray(1, 4).toString(), "PNG");
    assert.equal(png.readUInt32BE(16), 52 * 32);
    assert.equal(png.readUInt32BE(20), 48 * poses.length);
    seen.add(png.toString("base64"));
  }
  assert.equal(seen.size, 14);
});

test("all supported providers, source calendars and missing windows", () => {
  assert.deepEqual(Object.keys(tools).sort(),
    ["antigravity", "claude", "codex", "cursor", "grok", "opencode"]);
  const weekly = { source: "codex", window: "7d", remaining: 0 };
  const model = { source: "antigravity", window: "Gemini", remaining: 100 };
  const quotas = [weekly, model];
  assert.deepEqual(quotaRows(quotas, "codex"), [{source:"codex", window:"5h"}, weekly]);
  assert.deepEqual(quotaRows(quotas, "claude"), []);
  assert.deepEqual(quotaRows(quotas, "antigravity"), [model]);
  assert.equal(countdown(86400+13*3600+127), "1天 13:02:07");
  assert.equal(countdown(1), "00:00:01");
  assert.equal(countdown(0), "待确认重置");
});

test("deadline and low quota poses ignore expired and full windows", () => {
  const pose = (remain, reset) => quotaState([{remaining: remain, reset}], 100);
  assert.equal(pose(19, 0), "tired");
  assert.equal(pose(20, 0), "idle");
  assert.equal(pose(19, 100), "idle");
  assert.equal(quotaState([{remaining:2,reset:0,observed:100}], 1900), "idle");
  assert.equal(pose(19, 1900), "resting");
  assert.equal(pose(19, 700), "charging");
  assert.equal(pose(100, 700), "idle");
  assert.equal(quotaState([{remaining:2,reset:0},{remaining:92,reset:500}], 100), "charging");
});

test("Shanghai midnight, ISO Monday, calendar month and sparse daily trend", () => {
  const ms = Date.parse("2026-05-31T16:00:00Z");
  assert.equal(dayKey(ms-1), "2026-05-31");
  assert.equal(dayKey(ms), "2026-06-01");
  const row = day => ({
    day,
    desktop: {total: 100, input: 60, output:40, cached:25},
    cli: {total: 30, input: 15, output:15, cached:8},
  });
  const rows = ["2026-05-01", "2026-05-31","2026-06-01", "2026-06-02"].map(row);
  const a = totals(rows, ms-1), b = totals(rows, ms);
  assert.equal(a.month, 260);
  assert.equal(b.month, 130);
  assert.equal(b.week, 130);
  assert.equal(b.verified, 390);
  assert.equal(b.input, 225);
  assert.equal(b.cached, 99);
  assert.equal(b.output, 165);
  assert.equal(b.last30.length, 30);
  assert.deepEqual(b.last30.slice(27).map(day => day.total), [0,130,130]);
});

test("level boundaries, capped XP and display strings", () => {
  assert.deepEqual(progress(1, 9000), {ratio:0.5,left:9000});
  assert.deepEqual(progress(5, 288000), {ratio:0,left:162000});
  assert.deepEqual(progress(1000, 20000000000), {ratio:1,left:0});
  assert.equal(compact(10862000000), "10.86B");
  assert.equal(exact(1234567), "1,234,567");
  assert.equal(compact(null), "—");
});

test("history preview rounds down once and stays exact near the ledger bound", () => {
  const report = {total:11000001,historical:10000001};
  for (const percent of [0,37,50,100]) {
    assert.equal(historyPreview(report,percent).experience, 1000000 + percent*100000 + (percent===100 ? 1 : 0));
  }
  assert.equal(historyPreview({total:8999999999999999,historical:8999999999999999},37).experience,3329999999999999);
  assert.equal(historyPreview(report,100).level,25);
  assert.equal(historyPreview(report,20).stage,1);
  assert.throws(() => historyPreview(report,100.2),RangeError);
  assert.throws(() => historyPreview(report,-1),RangeError);
  assert.equal(countdown(0,"en"),"Awaiting reset");
  assert.equal(countdown(86400,"en"),"1d 00:00:00");
});
