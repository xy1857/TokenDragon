export const englishNames = [
  "Dragon Egg", "Hatchling", "Sprout", "Ember", "Redscale", "Onehorn", "Twin Horn",
  "Skywing", "Flame", "Thunder", "Starwing", "Void", "Ancient", "Genesis",
];
export const strings = {
  language: ["语言", "Language"],
  system: ["跟随系统", "System default"],
  history: ["历史用量折算", "History credit"],
  explain: ["选择多少历史 Token 计入累计消耗和经验。新增用量始终按 1:1 计入。", "Choose how much past usage counts toward your total and EXP. Every new token counts in full."],
  ratio: ["历史计入比例", "Share of past usage"],
  off: ["关闭 · 0%", "Off · 0%"],
  apply: ["确认应用", "Apply"],
  paused: ["暂停监测", "Pause monitoring"],
  online: ["允许官方客户端在线查询额度", "Check quotas through official clients"],
  alerts: ["额度与进化提醒", "Quota and evolution alerts"],
  motion: ["像素动画", "Pixel animations"],
  login: ["开机时在后台启动", "Start in the background at login"],
  skip: ["跳过", "Skip"],
  resume: ["已暂停 · 继续", "Resume"],
  today: ["今日消耗", "Today"],
  seven: ["最近 7 天", "Last 7 days"],
  replay: ["重播进化动画", "Replay evolution"],
  trend: ["用量趋势", "Usage trend"],
  week: ["7 天", "7 days"],
  month: ["30 天", "30 days"],
  tools: ["工具明细", "By tool"],
  raw: ["今日 / 累计 Token", "Today / raw total"],
  dayRule: ["按上海时间统计，周一开始新的一周。每日用量只包含可核实的明细。缓存已计入输入。", "Dates follow Shanghai time. Weeks begin on Monday. Daily usage includes only verified records. Input includes cached tokens."],
  monitor: ["监测状态", "Monitoring"],
  monitorInfo: ["每 30 秒检查本机用量，每 5 分钟按需查询额度。暂停后停止读取，恢复后补计仍可用的记录。", "Checks local usage every 30 seconds and quotas every 5 minutes as needed. When monitoring resumes, available records are counted."],
  tray: ["关闭窗口后可从系统托盘或再次启动应用打开面板。", "Reopen the panel from the tray or launch the app again."],
  privacy: ["统计仅存本机。仅提取计量信息，不读取密钥。启用在线查询时，已登录的官方客户端可能访问其服务。", "Only metering data is kept on this device. TokenDragon does not read API keys. When online checks are enabled, signed-in official clients may contact their services."],
  save: ["换机存档", "Transfer saves"],
  transfer: ["手动迁移本地记录，不跨设备同步。合并产生变更时自动备份，重叠部分只计一次。", "Transfer records manually. There is no device sync. Changes create a backup. Overlapping usage counts once."],
  export: ["导出存档", "Export save"],
  import: ["导入并合并", "Import and merge"],
  restore: ["恢复导入前的备份", "Restore pre-import backup"],
  clear: ["清空本地统计…", "Clear local data…"],
  quit: ["退出 TokenDragon", "Quit TokenDragon"],
  overview: ["概览", "Overview"],
  gallery: ["成长图鉴", "Collection"],
  stats: ["使用统计", "Usage"],
  settings: ["设置", "Settings"],
  cancel: ["取消", "Cancel"],
  confirm: ["确认", "Confirm"],
  refresh: ["立即刷新", "Refresh"],
  source: ["选择编程工具", "Select a tool"],
  back: ["返回概览", "Back to overview"],
  nav: ["主导航", "Main navigation"],
};
export function applyLanguage(lang) {
  const index = lang === "en" ? 1 : 0;
  document.documentElement.lang = index ? "en" : "zh-CN";
  document.title = index ? "TokenDragon" : "TokenDragon · 算力小龙";
  for (const node of document.querySelectorAll("[data-i]")) {
    node.textContent = strings[node.dataset.i][index];
  }
  for (const node of document.querySelectorAll("[data-aria]")) {
    const value = strings[node.dataset.aria][index];
    node.setAttribute("aria-label", value);
    if (node.hasAttribute("title")) node.title = value;
  }
}
