import { DB, sb } from "./db.js";
import { CONFIG, PERM, FILE_TYPES } from "./config.js";

export const $ = s => document.querySelector(s);
export const app = () => $("#app");
export const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
export const opts = (list, label = "name") => list.map(x => `<option value="${x.id}">${esc(typeof label === "function" ? label(x) : x[label])}</option>`).join("");
export const byId = list => Object.fromEntries(list.map(x => [x.id, x]));
export const val = id => $("#" + id).value.trim();
export const nowISO = () => new Date().toISOString();
export const today = () => { const d = new Date(); return new Date(d - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 10); };

export const fmtD = s => {
  if (!s) return "—";
  const t = String(s);
  if (t.length > 10) {
    const d = new Date(t);
    if (!isNaN(d)) return esc(new Date(d - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 10));
  }
  return esc(t.slice(0, 10));
};

export const bd = (t, k = t) => `<span class="badge ${String(k).replace(/\s/g, "")}">${esc(t)}</span>`;
export const ph = t => `<option value="">${t}</option>`;
export const types3 = a => a.map(t => `<option>${t}</option>`).join("");

export function msg(text, ok = true) {
  const m = $("#msg");
  if (!m) return;
  m.textContent = text;
  m.className = "msg " + (ok ? "ok" : "fail");
  clearTimeout(msg.t);
  msg.t = setTimeout(() => (m.textContent = ""), 6000);
}

// Shared reactive application state
export const state = {
  ME: null,
  ROLES: {},
  A: {},
  S: {},
  CH: {},
  I: null,
  drawNav: () => {},
  route: () => {}
};

export const role = () => state.ROLES[state.ME?.role_id]?.name;
export const can = p => !!state.ME && PERM[p].includes(role());
export const canInv = () => can("inv");

export const audit = async (entity, entity_id, action, details = "", x = {}) => {
  const base = { user_id: state.ME.id, entity, entity_id, action, details, created_at: nowISO() };
  try {
    await DB.add("audit_logs", { ...base, incident_id: x.incident_id ?? null, old_value: x.old ?? null, new_value: x.new ?? null });
  } catch {
    await DB.add("audit_logs", base);
  }
};

// Only allow base64 data: URLs that readFile() could have produced. Anything else
// (javascript:, http:, a hand-edited row, ...) is rendered as plain text, never as a link.
const DATA_URL = /^data:[\w.+\/-]*(;[\w.=+-]+)*;base64,[A-Za-z0-9+/=]+$/;
const IMG_URL = /^data:image\/(png|jpeg|gif|webp);base64,[A-Za-z0-9+/=]+$/;
const OK_MIME = new Set(["", "application/octet-stream", ...Object.values(FILE_TYPES).flat()]);
export const isSafeData = s => typeof s === "string" && DATA_URL.test(s) && OK_MIME.has(s.slice(5, s.indexOf(";")).toLowerCase());
export const isSafeImg = s => typeof s === "string" && IMG_URL.test(s);
// Files live in the private Supabase Storage bucket; the table keeps only the path.
// Rows written before the move still hold a base64 data: URL, so both forms are supported.
const extOf = n => (String(n).match(/\.([A-Za-z0-9]{1,5})$/)?.[1] || "bin").toLowerCase();

export async function uploadFile(kind, id, file) {
  if (!sb) throw new Error("Supabase is not configured. Check js/config.js.");
  const path = `${kind}/${id}/${crypto.randomUUID()}.${extOf(file.name)}`;
  const { error } = await sb.storage.from(CONFIG.STORAGE_BUCKET)
    .upload(path, file, { contentType: file.type || "application/octet-stream", upsert: false });
  if (error) throw error;
  return path;
}

export async function signedUrl(path, downloadName) {
  const { data, error } = await sb.storage.from(CONFIG.STORAGE_BUCKET)
    .createSignedUrl(path, 60, downloadName ? { download: downloadName } : undefined);
  if (error) throw error;
  return data.signedUrl;
}

// Fill in the src of every <img data-path="..."> under root with a short-lived signed link.
export async function hydrateThumbs(root = document) {
  await Promise.all([...root.querySelectorAll("img[data-path]")].map(async im => {
    try { im.src = await signedUrl(im.dataset.path); } catch { im.remove(); }
  }));
}

export const fileLink = (data, name, path) => path
  ? `<button type="button" class="linkbtn" data-a="openfile" data-path="${esc(path)}" data-name="${esc(name)}">${esc(name)}</button>`
  : isSafeData(data)
    ? `<a href="${data}" download="${esc(name)}" rel="noopener">${esc(name)}</a>`
    : `${esc(name)} <small class="fail">(file data is missing or invalid)</small>`;

export const readFile = f => new Promise((res, rej) => {
  const r = new FileReader();
  r.onload = () => res(r.result);
  r.onerror = () => rej(r.error);
  r.readAsDataURL(f);
});

export async function notesHTML() {
  const ns = (await DB.byIndex("notifications", "user_id", state.ME.id)).reverse();
  if (!ns.length) return "";
  return `<div class="card"><h3>Notifications (${ns.filter(n => !n.is_read).length} unread)</h3>${ns.slice(0, 5).map(n =>
    `<p>${n.is_read ? "" : '<span class="dot"></span>'}${esc(n.message)} <small>${fmtD(n.created_at)}</small> ${n.is_read ? "" : `<button class="sec" data-a="read" data-id="${n.id}">Mark read</button>`}</p>`
  ).join("")}</div>`;
}

// Reusable UI pagination for large datasets (Lab 56)
export function paginate(rows, page = 1, pageSize = 25) {
  const total = rows.length;
  const pages = Math.max(1, Math.ceil(total / pageSize));
  const cur = Math.min(Math.max(1, Number(page) || 1), pages);
  const start = (cur - 1) * pageSize;
  return {
    items: rows.slice(start, start + pageSize),
    page: cur,
    pages,
    total,
    from: total ? start + 1 : 0,
    to: Math.min(start + pageSize, total)
  };
}

export function pagerHTML(pg, action = "page") {
  if (pg.pages <= 1) return "";
  return `<div style="display:flex;justify-content:space-between;align-items:center;gap:0.75rem;margin-top:0.75rem;flex-wrap:wrap">
    <small>Showing ${pg.from}–${pg.to} of ${pg.total}</small>
    <div class="btn-row" style="margin:0">
      <button type="button" class="sec" data-a="${action}" data-id="${pg.page - 1}" ${pg.page <= 1 ? "disabled" : ""}>Prev</button>
      <small>Page ${pg.page} / ${pg.pages}</small>
      <button type="button" class="sec" data-a="${action}" data-id="${pg.page + 1}" ${pg.page >= pg.pages ? "disabled" : ""}>Next</button>
    </div>
  </div>`;
}

// In-page dialog that replaces the browser's prompt(). Resolves to the typed
// text (possibly empty) on OK, or null on Cancel / Esc / click outside.
export function askText(title, label, { okText = "OK", placeholder = "", maxLength = 500 } = {}) {
  return new Promise(resolve => {
    const prev = document.activeElement;
    const back = document.createElement("div");
    back.className = "dlg-back";
    back.innerHTML = `<div class="dlg" role="dialog" aria-modal="true" aria-labelledby="dlg_t">
      <h3 id="dlg_t">${esc(title)}</h3>
      <label>${esc(label)}<textarea id="dlg_in" rows="3" maxlength="${maxLength}" placeholder="${esc(placeholder)}"></textarea></label>
      <div class="dlg-btns"><button type="button" class="sec" id="dlg_no">Cancel</button><button type="button" id="dlg_ok">${esc(okText)}</button></div>
    </div>`;
    document.body.appendChild(back);
    const input = back.querySelector("#dlg_in");
    const done = v => {
      document.removeEventListener("keydown", onKey, true);
      back.remove();
      if (prev && prev.focus) prev.focus();
      resolve(v);
    };
    const onKey = e => {
      if (e.key === "Escape") { e.preventDefault(); done(null); }
      else if (e.key === "Enter" && !e.shiftKey && e.target === input) { e.preventDefault(); done(input.value); }
      else if (e.key === "Tab") {
        const f = [...back.querySelectorAll("textarea,button")];
        const i = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(i + (e.shiftKey ? -1 : 1) + f.length) % f.length].focus();
      }
    };
    document.addEventListener("keydown", onKey, true);
    back.addEventListener("mousedown", e => { if (e.target === back) done(null); });
    back.querySelector("#dlg_no").onclick = () => done(null);
    back.querySelector("#dlg_ok").onclick = () => done(input.value);
    input.focus();
  });
}

// Lab 37: previous and new values of only the fields that differ, for the audit trail.
export const changes = (before, after) => {
  const keys = Object.keys(after).filter(k => String(before[k] ?? "") !== String(after[k] ?? ""));
  const show = o => keys.map(k => `${k}: ${o[k] ?? "—"}`).join("; ");
  return { old: show(before), new: show(after) };
};
