import { BACKUP_TABLES, CONFIG } from "../config.js";
import { sb, DB } from "../db.js";
import { $, app, esc, nowISO, today, msg, can, audit, state } from "../helpers.js";
import { friendly, denied } from "../validation.js";

// Restoring a file must not be able to change who can log in, what role they have, or the audit history.
const RESTORE_SKIP = ["users", "roles", "audit_logs"];

async function sha256(str) {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(str));
  return [...new Uint8Array(buf)].map(b => b.toString(16).padStart(2, "0")).join("");
}

export async function backupPage() {
  if (!can("admin")) {
    denied("access Backup & Recovery");
    app().innerHTML = '<p class="card fail">Access denied. Administrator role is required for database backup and recovery.</p>';
    return;
  }

  let parsedBackup = null;

  app().innerHTML = `<div class="card">
      <h3>1. Create Database Backup</h3>
      <p>Export a complete JSON snapshot of all 17 system tables with a SHA-256 integrity checksum.</p>
      <div class="btn-row">
        <button type="button" data-a="exportBackup">Download Full JSON Backup</button>
        <button type="button" class="sec" data-a="checkRel">Run Integrity Check</button>
      </div>
      <p id="bk-status" style="margin-top:0.75rem"></p>
    </div>

    <div class="card">
      <h3>2. Verify &amp; Restore Backup</h3>
      <p>Upload a previously exported <code>irs-backup-*.json</code> file to verify its checksum, table counts, and foreign keys before restoring.</p>
      <label>Backup File (.json)<input type="file" id="bk_file" accept=".json,application/json"></label>
      <div id="bk-preview" style="margin-top:0.85rem"></div>
    </div>`;

  state.A.checkRel = async () => {
    const el = $("#bk-status");
    el.innerHTML = `<small>Checking all foreign-key references across 17 tables…</small>`;
    const bad = await DB.testRelations();
    el.innerHTML = bad.length
      ? `<strong class="fail">Broken references: ${esc(bad.join(", "))}</strong>`
      : `<strong class="ok">All foreign-key references verified intact.</strong>`;
  };

  state.A.exportBackup = async () => {
    const el = $("#bk-status");
    el.innerHTML = `<small>Exporting 17 tables…</small>`;
    const tables = {};
    const counts = {};
    const failed = [];
    for (const t of BACKUP_TABLES) {
      try {
        const rows = await DB.all(t, { fresh: true });
        tables[t] = rows;
        counts[t] = rows.length;
      } catch (x) {
        console.error(t, x);
        failed.push(`${t} (${friendly(x)})`);
      }
    }
    if (failed.length) {
      // Never hand out a backup with missing tables.
      el.innerHTML = `<strong class="fail">Backup cancelled. These tables could not be read: ${esc(failed.join("; "))}. Nothing was downloaded.</strong>`;
      return msg("Backup cancelled: some tables could not be read.", false);
    }
    const payload = { version: 1, exported_at: nowISO(), exported_by: state.ME.username, counts, tables };
    const checksum = await sha256(JSON.stringify(tables));
    payload.checksum = checksum;

    const blob = new Blob([JSON.stringify(payload, null, 2)], { type: "application/json" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = `irs-backup-${today()}.json`;
    a.click();
    URL.revokeObjectURL(a.href);

    const total = Object.values(counts).reduce((s, n) => s + n, 0);
    // The checksum is also written to the audit trail, so a restore can check the file against what this system really exported.
    await audit("system", 0, "backup", `Exported ${total} rows across ${BACKUP_TABLES.length} tables · sha256:${checksum}`);
    el.innerHTML = `<strong class="ok">Backup downloaded (${total} total records · SHA-256: ${esc(checksum.slice(0, 12))}…).</strong>`;
    msg("Database backup exported.");
  };

  state.CH.bk_file = async e => {
    const f = e.target.files[0];
    const box = $("#bk-preview");
    parsedBackup = null;
    if (!f) { box.innerHTML = ""; return; }
    try {
      const data = JSON.parse(await f.text());
      if (!data.tables || typeof data.tables !== "object") throw new Error("Invalid backup structure: missing tables object.");
      if (data.version !== 1) throw new Error("Unsupported backup version.");
      const problems = [];
      const missing = BACKUP_TABLES.filter(t => !Array.isArray(data.tables[t]));
      if (missing.length) problems.push(`missing tables: ${missing.join(", ")}`);
      const miscount = BACKUP_TABLES.filter(t => Array.isArray(data.tables[t]) && data.counts?.[t] !== data.tables[t].length);
      if (miscount.length) problems.push(`row counts do not match the file header for: ${miscount.join(", ")}`);
      if (!data.checksum) problems.push("the file has no checksum");
      const actualHash = await sha256(JSON.stringify(data.tables));
      if (data.checksum && data.checksum !== actualHash) problems.push("the checksum does not match the data");
      const hashOk = !problems.length;

      // Was this exact file exported by this system? (checksum recorded in the audit trail at export time)
      let known = false;
      try {
        known = (await DB.all("audit_logs", { fresh: true })).some(l => l.action === "backup" && String(l.details || "").includes("sha256:" + actualHash));
      } catch (x) { console.error(x); }

      // Verify FK references inside backup snapshot
      const badFks = [];
      for (const [fk, parent] of Object.entries(CONFIG.FKS)) {
        const [store, field] = fk.split(".");
        const ids = new Set((data.tables[parent] || []).map(r => r.id));
        (data.tables[store] || []).forEach(r => {
          if (r[field] != null && !ids.has(r[field])) badFks.push(`${fk} #${r.id}`);
        });
      }

      parsedBackup = hashOk ? data : null;
      const rowsHtml = BACKUP_TABLES.map(t => `<tr><td>${esc(t)}</td><td>${(data.tables[t] || []).length}</td><td>${RESTORE_SKIP.includes(t) ? "kept as-is (not restored)" : "restored"}</td></tr>`).join("");
      box.innerHTML = `<p><b>Exported:</b> ${esc(data.exported_at || "Unknown")} · <b>Checksum:</b> <span class="${hashOk ? "ok" : "fail"}">${hashOk ? "Verified" : "NOT verified"}</span> · <b>Exported by this system:</b> <span class="${known ? "ok" : "fail"}">${known ? "Yes" : "Not found in audit trail"}</span> · <b>Referential integrity:</b> <span class="${badFks.length ? "fail" : "ok"}">${badFks.length ? badFks.length + " issue(s)" : "Valid"}</span></p>
        <div class="table-wrap"><table><thead><tr><th>Table</th><th>Records</th><th>On restore</th></tr></thead><tbody>${rowsHtml}</tbody></table></div>
        ${hashOk ? `<label><input type="checkbox" id="bk_confirm"> I understand this will upsert records from the backup into the live database. Users, roles and the audit trail are never overwritten.</label>
        <div class="btn-row"><button type="button" data-a="restoreBackup">Restore &amp; Verify</button></div>` : `<p class="fail">Restore is blocked: ${esc(problems.join("; "))}.</p>`}`;
    } catch (err) {
      box.innerHTML = `<p class="fail">${esc(friendly(err))}</p>`;
    }
  };

  state.A.restoreBackup = async () => {
    if (!parsedBackup) return msg("Load a backup file first.", false);
    if (!$("#bk_confirm")?.checked) return msg("Please check the confirmation box before restoring.", false);

    let restored = 0;
    const errors = [];
    for (const t of BACKUP_TABLES) {
      if (RESTORE_SKIP.includes(t)) continue; // never rewrite accounts, roles or audit history from a file
      const rows = parsedBackup.tables[t] || [];
      if (!rows.length) continue;
      const { error } = await sb.from(t).upsert(rows, { onConflict: "id" });
      if (error) errors.push(`${t}: ${error.message}`);
      else restored += rows.length;
    }
    DB.invalidate();
    const bad = await DB.testRelations();
    await audit("system", 0, "restore", `Restored ${restored} rows (${errors.length} errors)`);
    if (errors.length) {
      msg(`Restored ${restored} records with ${errors.length} table error(s): ${errors[0]}`, false);
    } else {
      msg(`Restored ${restored} records. Post-restore integrity: ${bad.length ? bad.length + " broken link(s)" : "All valid"}.`, !bad.length);
    }
  };
}
