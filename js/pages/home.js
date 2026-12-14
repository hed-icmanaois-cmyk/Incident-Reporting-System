import { DB } from "../db.js";
import { $, app, esc, today, notesHTML, can, state } from "../helpers.js";

export async function homePage() {
  const [S, notes] = await Promise.all([
    DB.rpc("irs_dashboard", { p_today: today() }),
    notesHTML()
  ]);

  const n = st => S.by_status[st] || 0, late = S.overdue_active;
  const tile = (cls, href, num, label) => `<a class="stat ${cls}" href="#${href}"><b>${num}</b><span>${label}</span></a>`;

  app().innerHTML = `<p class="lead">Welcome back, ${esc(state.ME.full_name)}.</p>
    ${notes}
    <div class="stats">
      ${tile("s-open", "incidents", n("Open"), "Open incidents")}
      ${tile("s-inv", "investigations", n("Under Investigation"), "Under investigation")}
      ${tile("s-res", "closure", n("Resolved"), "Resolved, awaiting closure")}
      ${tile(late ? "s-late" : "s-ok", "overdue", late, "Overdue actions")}
      ${tile("", "incidents", S.total, "Total incidents")}
    </div>
    <div class="card health">
      <div class="health-row">
        <div>
          <h3>System Status</h3>
          <p>Database: <strong class="ok">Connected</strong></p>
          <p>Investigations: <strong>${S.investigations_total}</strong> &middot; Actions: <strong>${S.actions_total}</strong></p>
          <p id="rel-status">Record links: <small>Not checked yet</small></p>
        </div>
        <div class="btn-row" style="margin:0"><button type="button" class="sec" data-a="checkRel">Run Integrity Check</button>${can("admin") ? `<a href="#backup" class="sec">Backup &amp; Recovery</a>` : ""}</div>
      </div>
    </div>`;

  state.A.checkRel = async () => {
    const el = $("#rel-status");
    el.innerHTML = `Record links: <small>Checking…</small>`;
    const bad = await DB.testRelations();
    el.innerHTML = `Record links: <strong class="${bad.length ? "fail" : "ok"}">${bad.length ? "Broken: " + esc(bad.join(", ")) : "All references valid"}</strong>`;
  };
}