// Unit tests (Lab 49). Pure logic only: no browser, no database.
// Run with:  node --test tests/unit.test.mjs        (Node 18 or newer)
import test from "node:test";
import assert from "node:assert/strict";

// validation.js imports modules that expect a browser. Give them harmless stand-ins.
globalThis.window = {};
globalThis.document = { querySelector: () => null, getElementById: () => null };
Object.defineProperty(globalThis, "navigator", { value: { onLine: true }, configurable: true });
globalThis.localStorage = { getItem: () => null, setItem() {} };

const cfg = await import("../js/config.js");
const { V, BR, friendly, AppError, loginError } = await import("../js/validation.js");
const { paginate, esc, isSafeData, isSafeImg, fileLink, state } = await import("../js/helpers.js");

const ids = e => e.map(x => x.id);
const asRole = name => { state.ME = { id: 1, role_id: 1 }; state.ROLES = { 1: { name } }; };

// ---------- config: roles ----------
test("config: all 7 Lab 35 roles are defined and aliases map to them", () => {
  assert.deepEqual(cfg.ROLE_NAMES, ["Administrator", "Incident Officer", "Reporter", "Investigator", "Action Officer", "Supervisor", "Management"]);
  assert.equal(cfg.canonicalRole("Admin"), "Administrator");
  assert.equal(cfg.canonicalRole("Reporter Officer"), "Incident Officer");
  assert.equal(cfg.canonicalRole("Viewer"), "Management");
  assert.equal(cfg.canonicalRole("Supervisor"), "Supervisor");
});

test("config: every canonical role name is understood by PERM (or is deliberately read-only)", () => {
  const known = new Set(Object.values(cfg.PERM).flat());
  for (const r of cfg.ROLE_NAMES.filter(r => r !== "Management")) assert.ok(known.has(r), `${r} missing from PERM`);
  assert.ok(!known.has("Management") && !known.has("Viewer"), "Management/Viewer must have no write permission");
});

// ---------- permissions (can) ----------
const MATRIX = {
  //                       admin  reg    report inv    action verify close
  Administrator:          [true,  true,  true,  true,  true,  true,  true],
  "Incident Officer":     [false, true,  true,  false, false, false, false],
  Reporter:               [false, false, true,  false, false, false, false],
  Investigator:           [false, false, false, true,  true,  true,  false],
  "Action Officer":       [false, false, false, false, true,  false, false],
  Supervisor:             [false, false, true,  true,  true,  true,  true],
  Management:             [false, false, false, false, false, false, false],
  Viewer:                 [false, false, false, false, false, false, false]
};
const { can } = await import("../js/helpers.js");
for (const [role, row] of Object.entries(MATRIX)) {
  test(`permissions: ${role}`, () => {
    asRole(role);
    ["admin", "reg", "report", "inv", "action", "verify", "close"].forEach((p, i) => assert.equal(can(p), row[i], `${role} / ${p}`));
  });
}
test("permissions: nobody signed in has no permission", () => { state.ME = null; assert.equal(can("admin"), false); });

// ---------- V.isDate / V.isTime ----------
test("V.isDate accepts real dates only", () => {
  assert.ok(V.isDate("2026-02-28"));
  assert.ok(V.isDate("2028-02-29"));
  assert.ok(!V.isDate("2026-02-30"));
  assert.ok(!V.isDate("2026-13-01"));
  assert.ok(!V.isDate("26-01-01"));
  assert.ok(!V.isDate(""));
});
test("V.isTime accepts 00:00-23:59", () => {
  assert.ok(V.isTime("00:00") && V.isTime("23:59") && V.isTime("09:05"));
  assert.ok(!V.isTime("24:00") && !V.isTime("9:5") && !V.isTime("12:60") && !V.isTime(""));
});

// ---------- V.login ----------
test("V.login: username or email accepted, junk rejected", () => {
  assert.equal(V.login("admin", "x").length, 0);
  assert.equal(V.login("juan.dc", "x").length, 0);
  assert.equal(V.login("someone@example.com", "x").length, 0);
  assert.deepEqual(ids(V.login("", "x")), ["l_user"]);
  assert.deepEqual(ids(V.login("ab", "x")), ["l_user"]);
  assert.deepEqual(ids(V.login("has space", "x")), ["l_user"]);
  assert.deepEqual(ids(V.login("admin", "")), ["l_pass"]);
});

// ---------- V.newUser (Create User Account form) ----------
const goodUser = { username: "investigator3", full_name: "Dr. Ricardo Lim", email: "", role_id: "4", department_id: "2", password: "Tr0ub4dor-Lantern", confirm: "Tr0ub4dor-Lantern" };
test("V.newUser: a complete, valid account passes", () => {
  assert.equal(V.newUser(goodUser).length, 0);
  assert.equal(V.newUser({ ...goodUser, email: "name@school.edu.ph", department_id: "" }).length, 0);
});
test("V.newUser: username and full name rules", () => {
  assert.deepEqual(ids(V.newUser({ ...goodUser, username: "" })), ["c_username"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, username: "ab" })), ["c_username"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, username: "has space" })), ["c_username"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, full_name: "" })), ["c_name"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, full_name: "X" })), ["c_name"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, full_name: "R2D2 <b>" })), ["c_name"]);
});
test("V.newUser: role and email rules", () => {
  assert.deepEqual(ids(V.newUser({ ...goodUser, role_id: "" })), ["c_role"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, email: "not-an-email" })), ["c_email"]);
});
test("V.newUser: temporary password must be strong, not the demo password, and confirmed", () => {
  assert.deepEqual(ids(V.newUser({ ...goodUser, password: "", confirm: "" })), ["c_pw"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, password: "Short1!", confirm: "Short1!" })), ["c_pw"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, password: "MyPassword-12345", confirm: "MyPassword-12345" })), ["c_pw"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, username: "longusername12", password: "LONGUSERNAME12", confirm: "LONGUSERNAME12" })), ["c_pw"]);
  assert.deepEqual(ids(V.newUser({ ...goodUser, confirm: "Different-Lantern1" })), ["c_pw2"]);
});

// ---------- V.reporter ----------
const goodReporter = { reporter_no: "EMP-0001", full_name: "Juan Dela Cruz", department_id: "1", reporter_type: "Employee", status: "Active", email: "", contact: "", position: "", address: "" };
test("V.reporter: Juan Dela Cruz is valid", () => assert.equal(V.reporter(goodReporter).length, 0));
test("V.reporter: rejects bad ID, bad name, missing department, bad type, bad email, bad phone", () => {
  assert.ok(ids(V.reporter({ ...goodReporter, reporter_no: "A" })).includes("reporter_no"));
  assert.ok(ids(V.reporter({ ...goodReporter, full_name: "J0hn 99" })).includes("full_name"));
  assert.ok(ids(V.reporter({ ...goodReporter, department_id: "" })).includes("department_id"));
  assert.ok(ids(V.reporter({ ...goodReporter, reporter_type: "Alien" })).includes("reporter_type"));
  assert.ok(ids(V.reporter({ ...goodReporter, email: "nope" })).includes("email"));
  assert.ok(ids(V.reporter({ ...goodReporter, contact: "12" })).includes("contact"));
});

// ---------- V.incident ----------
const yesterday = new Date(Date.now() - 864e5).toISOString().slice(0, 10);
const tomorrow = new Date(Date.now() + 2 * 864e5).toISOString().slice(0, 10);
const goodIncident = { reporter_id: "1", category_id: "1", type_id: "1", location_id: "1", incident_date: yesterday, incident_time: "10:30", description: "Exposed wiring near the server rack.", severity: "High", immediate_response: "Power cut." };
test("V.incident: the Lab 51 scenario is valid (Safety, High)", () => assert.equal(V.incident(goodIncident).length, 0));
test("V.incident: required fields", () => {
  const e = ids(V.incident({ ...goodIncident, reporter_id: "", category_id: "", type_id: "", location_id: "", description: "", severity: "" }));
  ["reporter_id", "category_id", "type_id", "location_id", "description", "severity"].forEach(k => assert.ok(e.includes(k), k));
});
test("V.incident: future date, short description, bad severity", () => {
  assert.ok(ids(V.incident({ ...goodIncident, incident_date: tomorrow })).includes("incident_date"));
  assert.ok(ids(V.incident({ ...goodIncident, description: "too short" })).includes("description"));
  assert.ok(ids(V.incident({ ...goodIncident, severity: "Extreme" })).includes("severity"));
});

// ---------- V.investigation / V.action / V.resolution ----------
test("V.investigation: target before start is rejected", () => {
  const e = V.investigation({ incident_id: "1", investigator_id: "2", start_date: "2026-03-10", target_date: "2026-03-01" }, null);
  assert.ok(ids(e).includes("n_target"));
});
test("V.investigation: cannot start before the incident date", () => {
  const e = V.investigation({ incident_id: "1", investigator_id: "2", start_date: "2026-03-01", target_date: "2026-03-10" }, { incident_date: "2026-03-05" });
  assert.ok(ids(e).includes("n_start"));
});
test("V.action: past target date and unknown type are rejected", () => {
  const base = { investigation_id: "1", action_type: "Training", assigned_to: "2", description: "Train staff", requirements: "Two hours", priority: "High", due_date: "2999-01-01" };
  assert.equal(V.action(base, null).length, 0);
  assert.ok(ids(V.action({ ...base, due_date: "2000-01-01" }, null)).includes("a_due"));
  assert.ok(ids(V.action({ ...base, action_type: "Nope" }, null)).includes("a_type"));
});
test("V.resolution: resolution cannot precede the incident date", () => {
  const e = V.resolution({ incident_id: "1", type: "Corrected", description: "Fixed the wiring properly.", resolution_date: "2026-01-01" }, { incident_date: "2026-02-01" }, null);
  assert.ok(ids(e).includes("r_date"));
});

// ---------- V.file ----------
const file = (name, size, type) => ({ name, size, type });
test("V.file: allowed, wrong extension, too big, empty, mismatched type", () => {
  const chk = f => { const e = V.chk(); V.file(e, "f", f, true); return e.length; };
  assert.equal(chk(file("a.pdf", 1000, "application/pdf")), 0);
  assert.equal(chk(file("a.exe", 1000, "application/octet-stream")), 1);
  assert.equal(chk(file("a.png", 3 * 1024 * 1024, "image/png")), 1);
  assert.equal(chk(file("a.png", 0, "image/png")), 1);
  assert.equal(chk(file("a.png", 100, "application/pdf")), 1);
  assert.equal(chk(null), 1);
});

// ---------- business rules ----------
test("BR.transition follows Open → Under Investigation → Resolved → Closed", () => {
  assert.equal(BR.transition("Open", "Under Investigation", "Investigator"), null);
  assert.equal(BR.transition("Under Investigation", "Resolved", "Supervisor"), null);
  assert.equal(BR.transition("Resolved", "Closed", "Supervisor"), null);
  assert.match(BR.transition("Open", "Closed", "Administrator"), /Invalid status change/);
  assert.match(BR.transition("Resolved", "Open", "Administrator"), /Invalid status change/);
  assert.match(BR.transition("Resolved", "Closed", "Investigator"), /not allowed/);
  assert.match(BR.transition("Open", "Under Investigation", "Reporter"), /not allowed/);
});
test("BR.editable: closed incidents are administrator-only", () => {
  assert.equal(BR.editable({ status: "Open" }, "Reporter"), null);
  assert.ok(BR.editable({ status: "Closed" }, "Supervisor"));
  assert.equal(BR.editable({ status: "Closed" }, "Administrator"), null);
});
test("BR.typeInCategory", () => {
  assert.equal(BR.typeInCategory({ category_id: 1, active: true }, "1"), null);
  assert.ok(BR.typeInCategory({ category_id: 2, active: true }, "1"));
  assert.ok(BR.typeInCategory({ category_id: 1, active: false, name: "x" }, "1"));
});
test("BR.reporter / BR.location reject inactive records", () => {
  assert.ok(BR.reporter({ status: "Inactive", full_name: "X" }, true));
  assert.equal(BR.reporter({ status: "Active" }, true), null);
  assert.ok(BR.location({ status: "Inactive", name: "Lab" }, true));
  assert.ok(BR.reporter(null));
});
test("BR.investigable: only Open incidents without an investigation", () => {
  assert.deepEqual(BR.investigable({ status: "Open" }, false, {}, {}), []);
  assert.equal(BR.investigable({ status: "Resolved" }, false, {}, {}).length, 1);
  assert.equal(BR.investigable({ status: "Open" }, true, {}, {}).length, 1);
});
test("BR.findingsComplete / BR.actionsComplete gate resolution", () => {
  assert.ok(BR.findingsComplete(null, []));
  assert.ok(BR.findingsComplete({ status: "In Progress" }, [1]));
  assert.ok(BR.findingsComplete({ status: "Completed" }, []));
  assert.equal(BR.findingsComplete({ status: "Completed" }, [1]), null);
  assert.ok(BR.actionsComplete([]));
  assert.ok(BR.actionsComplete([{ status: "Completed" }, { status: "Pending" }]));
  assert.equal(BR.actionsComplete([{ status: "Completed" }, { status: "Verified" }]), null);
});
test("BR.deadline", () => {
  assert.ok(BR.deadline("2026-03-10", "2026-03-01"));
  assert.equal(BR.deadline("2026-03-01", "2026-03-10"), null);
});

// ---------- helpers ----------
test("esc escapes HTML", () => assert.equal(esc(`<img src=x onerror="a()">&'`), "&lt;img src=x onerror=&quot;a()&quot;&gt;&amp;&#39;"));
test("paginate", () => {
  const rows = Array.from({ length: 60 }, (_, i) => i);
  const p = paginate(rows, 3, 25);
  assert.equal(p.items.length, 10); assert.equal(p.pages, 3); assert.equal(p.from, 51); assert.equal(p.to, 60);
  assert.equal(paginate(rows, 99, 25).page, 3);
  assert.equal(paginate([], 1, 25).total, 0);
});
test("isSafeData / isSafeImg block script and foreign URLs", () => {
  assert.ok(isSafeData("data:application/pdf;base64,AAAA"));
  assert.ok(!isSafeData("javascript:alert(1)"));
  assert.ok(!isSafeData("https://evil.example/x"));
  assert.ok(!isSafeData("data:text/html;base64,AAAA"));
  assert.ok(isSafeImg("data:image/png;base64,AAAA"));
  assert.ok(!isSafeImg("data:image/svg+xml;base64,AAAA"));
});

// ---------- error messages ----------
test("friendly maps database errors to plain language", () => {
  assert.match(friendly({ code: "23505", message: "dup incident_no" }), /incident number already exists/i);
  assert.match(friendly({ code: "23503", message: "fk" }), /refers to something/i);
  assert.match(friendly({ code: "42501", message: "row-level security" }), /not authorized/i);
  assert.equal(friendly(new AppError("custom rule")), "custom rule");
  assert.match(friendly(new Error("Failed to fetch")), /Cannot reach the database/);
});
test("loginError never reveals whether the username exists", () => {
  assert.equal(loginError({ status: 400, message: "Invalid login credentials" }), "Invalid username or password.");
});

test("fileLink: storage path renders a button, never a raw link", () => {
  const html = fileLink(null, "report.pdf", "evidence/5/abc.pdf");
  assert.ok(html.startsWith("<button"));
  assert.ok(html.includes('data-a="openfile"'));
  assert.ok(html.includes('data-path="evidence/5/abc.pdf"'));
  assert.ok(!html.includes("<a "));
});
test("fileLink: file name and path are HTML-escaped", () => {
  const html = fileLink(null, '"><img src=x onerror=alert(1)>.pdf', 'x"><script>');
  assert.ok(!html.includes("<img"));
  assert.ok(!html.includes("<script"));
});
test("fileLink: legacy base64 rows still work, bad data is flagged", () => {
  assert.ok(fileLink("data:application/pdf;base64,AAAA", "old.pdf", null).includes("<a href="));
  assert.ok(fileLink("javascript:alert(1)", "bad.pdf", null).includes("missing or invalid"));
});
test("config: storage bucket name is set", () => {
  assert.equal(cfg.CONFIG.STORAGE_BUCKET, "irs-files");
});
