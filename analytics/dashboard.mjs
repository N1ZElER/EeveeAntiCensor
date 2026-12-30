const number = n => Number(n).toLocaleString("ru-RU");
const date = day => new Date(day * 86400000).toLocaleDateString("ru-RU", {
  day:"2-digit", month:"2-digit", timeZone:"UTC"
});
const escape = s => String(s).replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");

export function dashboard({total, today, week, month, trend, versions}) {
  const peak = Math.max(1, ...trend.map(d => d.active));
  const first = trend.reduce((sum, d) => sum + d.first_seen, 0);
  const counters = [["За всё время",total],["Сегодня",today],["7 дней",week],["30 дней",month]];
  return `<!doctype html>
<html lang="ru"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Статистика · EeveeAntiCensor</title>
<style>
*{box-sizing:border-box}body{margin:0 auto;padding:36px 16px 48px;max-width:900px;background:#101313;color:#f5f5f5;font:16px/1.45 system-ui,sans-serif}
header,.axis,.row{display:flex;align-items:center;justify-content:space-between;gap:12px}
header{color:#52e38d;font-weight:650}small,p,.axis,summary,dt{font-size:14px;color:#b1bfba}
h1{font-size:clamp(23px,5vw,36px);margin:26px 0 16px}h2{font-size:19px;margin:0 0 12px}
dl{display:grid;grid-template-columns:repeat(4,1fr);gap:10px}section,dl div{background:#1b201f;border:1px solid #29302e;border-radius:16px;padding:20px}
dd{font-size:clamp(22px,4vw,36px);font-weight:bold;margin:4px 0 0}section{margin-top:16px}
.bars{display:flex;align-items:flex-end;gap:1%;height:160px;margin-bottom:8px}
.bar{flex:1;background:#49d281;min-height:2px;border-radius:4px 4px 0 0}.bar:last-child{background:#a3fbc7}
.row{padding:9px 0;border-top:1px solid #323b38}details{margin-top:20px}summary{cursor:pointer;padding-bottom:10px}
table{width:100%;text-align:right;font-size:14px}td:first-child,th:first-child{text-align:left}td,th{padding:4px 0}
@media(max-width:640px){dl{grid-template-columns:repeat(2,1fr)}section,dl div{padding:14px}header{font-size:14px}}
</style></head>
<body><header>EeveeAntiCensor <small>${date(trend.at(-1).day)} · UTC</small></header>
<h1>Активные установки</h1>
<dl>${counters.map(([label, count]) => `<div><dt>${label}</dt><dd>${number(count)}</dd></div>`).join("")}</dl>
<section><h2>Активность по дням</h2>
<p>За 30 дней впервые отметились ${number(first)} установок. Максимум за день — ${number(Math.max(...trend.map(d => d.active)))}.</p>
<div aria-hidden="true" class="bars">${trend.map(d => `<div class="bar" title="${date(d.day)} · ${number(d.active)}" style="height:${d.active / peak * 100}%"></div>`).join("")}</div>
<div class="axis"><span>${date(trend[0].day)}</span><span>Сегодня</span></div>
<details><summary>Посмотреть числа за каждый день</summary>
<table><thead><tr><th>Дата</th><th>Активных</th><th>Новых</th></tr></thead><tbody>
${[...trend].reverse().map(d => `<tr><td>${date(d.day)}</td><td>${number(d.active)}</td><td>${number(d.first_seen)}</td></tr>`).join("")}
</tbody></table></details></section>
<section><h2>Версии сегодня</h2>
${versions.map(v => `<div class="row"><span>${escape(v.version)}</span><b>${number(v.n)}</b></div>`).join("") || "<p>Сегодня отметок ещё нет.</p>"}</section>
<p>Периоды включают сегодня. Учитываются установки с включённой статистикой и успешной отметкой. Повторные установки и пропуски связи влияют на точность.</p>
</body></html>`;
}
