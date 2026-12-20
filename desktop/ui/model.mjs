// Renderer utilities. Accounting, deduplication and portable saves stay in dragon-core.
export const tools = {
  codex: "Codex", claude: "Claude Code", cursor: "Cursor",
  antigravity: "Antigravity", opencode: "OpenCode", grok: "Grok Build",
};
export const levels = [1, 5, 15, 30, 60, 100, 150, 220, 300, 420, 500, 650, 820, 1000];
export const names = ["龙蛋", "破壳幼龙", "萌芽龙", "火苗龙", "赤鳞龙", "独角龙", "双角龙",
  "飞翼龙", "烈焰龙", "雷霆龙", "星翼龙", "虚空龙", "远古神龙", "创世龙"];
export const poses = ["idle", "feeding", "tired", "resting", "charging", "restored", "evolving"];
export const alertTitles = {
  low: "小龙有点累了", rest: "小龙进入休息状态", charge: "小龙正在蓄力", full: "满血复活！",
};
export const compact = (n) => {
  if (n == null) return "—";
  for (const [unit, k] of [["T", 1e12], ["B", 1e9], ["M", 1e6], ["K", 1e3]]) {
    if (n >= k) return (n / k).toFixed(n >= 100 * k ? 1 : 2) + unit;
  }
  return String(n);
};
export const exact = (n) => n == null ? "—" : n.toLocaleString("en-US");
export function progress(level, xp) {
  if (level >= 1000) return { ratio: 1, left: 0 };
  const start = 18000 * (level - 1) ** 2, end = 18000 * level ** 2;
  return { ratio: Math.min(1, Math.max(0, (xp - start) / (end - start))), left: end - xp };
}

// All daily buckets use the same calendar as the Swift client, regardless of host zone.
const dayMs = 86400000;
const iso = ms => new Date(ms + 8 * 3600000).toISOString();
export const dayKey = ms => iso(ms).slice(0, 10);
export const clock = seconds => iso(seconds * 1000).slice(5, 16).replace("T", " ").replace("-", "/");

export function totals(rows, ms = Date.now()) {
  const key = dayKey(ms);
  const weekStart = dayKey(ms - ((new Date(key).getUTCDay() + 6) % 7) * dayMs);
  const monthStart = key.slice(0, 7) + "-01";
  const days = new Map();
  let week = 0, month = 0, verified = 0, input = 0, output = 0, cached = 0;
  for (const { day, desktop: d, cli: c, tools } of rows) {
    if (day > key) continue;
    const total = d.total + c.total;
    days.set(day, { day, total, desktop: d.total, cli: c.total, tools,
      input: d.input + c.input, output: d.output + c.output, cached: d.cached + c.cached });
    if (day >= weekStart) week += total;
    if (day >= monthStart) month += total;
    verified += total;
    input += d.input + c.input;
    output += d.output + c.output;
    cached += d.cached + c.cached;
  }
  const last30 = Array.from({ length: 30 }, (_, i) => {
    const day = dayKey(ms - (29 - i) * dayMs);
    return days.get(day) || { day, total: 0, desktop: 0, cli: 0 };
  });
  return { last30, today: last30[29].total, week, month, verified, input, output, cached };
}

export function windowName(w, lang) {
  const en = lang === "en";
  if (w === "5h") return en ? "5-hour quota" : "5 小时额度";
  if (w === "7d") return en ? "Weekly quota" : "每周额度";
  return w;
}
export function quotaRows(quotas, source) {
  const rows = quotas.filter(q => q.source === source);
  // Unreported Codex windows are unknown. Never fabricate a percentage or a reset.
  if (source === "codex") {
    const fixed = ["5h", "7d"];
    return [...fixed.map(window => rows.find(q => q.window === window) || { source, window }),
      ...rows.filter(q => !fixed.includes(q.window))];
  }
  return rows;
}
export function countdown(seconds, lang) {
  if (seconds <= 0) return lang === "en" ? "Awaiting reset" : "待确认重置";
  const digits = n => String(Math.floor(n)).padStart(2, "0");
  return (seconds >= 86400 ? Math.floor(seconds / 86400) + (lang === "en" ? "d " : "天 ") : "") +
    [seconds / 3600 % 24, seconds / 60 % 60, seconds % 60].map(digits).join(":");
}
export function quotaState(quotas, now) {
  let pose = "idle", minutes = Infinity, remaining = Infinity;
  for (const q of quotas) {
    if (q.remaining == null || q.remaining >= 100 || q.reset && q.reset <= now) continue;
    if (!q.reset && q.observed && now - q.observed >= 1800) continue;
    remaining = Math.min(remaining, q.remaining);
    if (q.reset) minutes = Math.min(minutes, (q.reset - now) / 60);
  }
  if (minutes <= 10) pose = "charging";
  else if (minutes <= 30) pose = "resting";
  else if (remaining < 20) pose = "tired";
  return pose;
}

// Preview only. The shared ledger remains authoritative after confirmation.
// Multiply once for all sources, rounding down before adding new usage.
export function historyPreview(report, percent) {
  if (!Number.isInteger(percent) || percent < 0 || percent > 100) throw new RangeError();
  const historical = Number(BigInt(report.historical) * BigInt(percent) / 100n);
  const fresh = report.total - report.historical;
  const experience = fresh + historical;
  const level = Math.min(1000, 1 + Math.floor(Math.sqrt(Math.floor(experience / 18000))));
  const stage = levels.filter(threshold => level >= threshold).length - 1;
  return { historical, fresh, experience, level, stage };
}
