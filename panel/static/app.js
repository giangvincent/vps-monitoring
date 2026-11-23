/* VPS Monitor panel — vanilla JS, no dependencies. */
"use strict";

const $ = (sel) => document.querySelector(sel);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));
const esc = (s) => String(s ?? "").replace(/[&<>"']/g,
  (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const fmtBytes = (b) => {
  if (b == null) return "—";
  const u = ["B", "KB", "MB", "GB", "TB"];
  let i = 0;
  while (b >= 1024 && i < u.length - 1) { b /= 1024; i++; }
  return b.toFixed(i ? 1 : 0) + " " + u[i];
};

async function api(path, opts = {}) {
  const res = await fetch(path, {
    headers: { "Content-Type": "application/json" },
    credentials: "same-origin",
    ...opts,
  });
  if (res.status === 401) { showLogin("Session expired — unlock again."); throw new Error("unauthorized"); }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || res.statusText);
  return data;
}

/* ---------------- login ---------------- */
function showLogin(msg) {
  $("#login").classList.remove("hidden");
  if (msg) $("#login-error").textContent = msg;
}

$("#login-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  $("#login-error").textContent = "";
  try {
    await api("/api/login", { method: "POST", body: JSON.stringify({ token: $("#login-token").value }) });
    $("#login").classList.add("hidden");
    $("#login-token").value = "";
    refreshAll();
  } catch (err) {
    $("#login-error").textContent = err.message;
  }
});

/* ---------------- tabs ---------------- */
$$("nav button").forEach((btn) => btn.addEventListener("click", () => {
  $$("nav button").forEach((b) => b.classList.remove("active"));
  $$(".tab").forEach((t) => t.classList.remove("active"));
  btn.classList.add("active");
  $("#tab-" + btn.dataset.tab).classList.add("active");
  if (btn.dataset.tab === "setup") loadDetect();
  if (btn.dataset.tab === "events") loadEvents();
  if (btn.dataset.tab === "deploys") loadDeploySites();
}));

/* ---------------- overview ---------------- */
async function loadStatus() {
  try {
    const s = await api("/api/status");
    const memUsed = s.mem.total && s.mem.available != null ? s.mem.total - s.mem.available : null;
    $("#mini-stats").innerHTML =
      `disk ${s.disk.pct}% · mem ${memUsed != null ? fmtBytes(memUsed) : "—"} · load ${s.load.join(" ")}` +
      (s.cpu != null ? ` · cpu ${s.cpu}%` : "");
    const up = s.uptime != null ? Math.floor(s.uptime / 86400) + "d " + Math.floor(s.uptime % 86400 / 3600) + "h" : "—";
    $("#overview-cards").innerHTML = [
      card("Disk", `${fmtBytes(s.disk.used)} / ${fmtBytes(s.disk.total)}`, s.disk.pct + "%", s.disk.pct),
      card("Memory", memUsed != null ? `${fmtBytes(memUsed)} used` : "—",
        s.mem.total ? `of ${fmtBytes(s.mem.total)}` : "", memUsed != null && s.mem.total ? memUsed / s.mem.total * 100 : null),
      card("Load average", s.load.join(" / "), s.cpu != null ? "cpu " + s.cpu + "%" : "", null),
      card("Uptime", up, "public ip: " + esc(s.public_ip || "—"), null),
    ].join("");
  } catch (err) { /* unauthorized handled in api() */ }
}

function card(title, value, sub, pct) {
  const bar = pct != null
    ? `<div class="bar"><div class="bar-fill ${pct > 90 ? "red" : pct > 75 ? "amber" : ""}" style="width:${Math.min(pct, 100)}%"></div></div>`
    : "";
  return `<div class="card"><h3>${esc(title)}</h3><div class="big">${esc(value)}</div>
    <div class="muted">${esc(sub)}</div>${bar}</div>`;
}

/* ---------------- sites ---------------- */
const TYPE_NAMES = { "1": "PHP/Laravel", "2": "Node.js", "3": "Static", "4": "Vite+Node", "5": "Laravel+Python", "6": "Python" };

function dot(state, code, ms) {
  const label = code ? `${code}${ms ? " · " + ms + "ms" : ""}` : "no answer";
  return `<span class="dot ${esc(state)}" title="${esc(state)}"></span>${esc(label)}`;
}

let SITES = [];

async function loadSites() {
  try {
    const { sites } = await api("/api/sites");
    SITES = sites;
    const tbody = $("#sites-table tbody");
    tbody.innerHTML = sites.map((s) => {
      const lp = s.probe ? s.probe.local : null;
      const pp = s.probe ? s.probe.public : null;
      const tls = s.probe?.tls_days;
      const db = s.db ? `${esc(s.db.engine)}: ${esc(s.db.name)}` : "—";
      const actions = [];
      if (s.managed && s.service) actions.push(`<button data-act="restart" data-svc="${esc(s.service)}">Restart</button>`);
      if (s.managed) actions.push(`<button data-act="deploy" data-domain="${esc(s.domain)}">Deploy</button>`);
      ["access", "error", "journal"].forEach((k) =>
        actions.push(`<button data-act="log" data-domain="${esc(s.domain)}" data-kind="${k}">${k[0].toUpperCase() + k.slice(1)}</button>`));
      return `<tr>
        <td><strong>${esc(s.domain)}</strong>${s.managed ? ` <span class="badge">${esc(TYPE_NAMES[s.type] || s.type)}</span>` : ' <span class="badge dim">unmanaged</span>'}
            ${s.github_repo ? `<div class="muted small">${esc(s.github_repo)}</div>` : ""}</td>
        <td>${lp ? dot(lp.state, lp.code, lp.ms) : '<span class="muted">probing…</span>'}</td>
        <td>${pp ? dot(pp.state, pp.code, pp.ms) : "—"}</td>
        <td>${s.probe ? (s.probe.dns_ok ? '<span class="ok">pointed</span>' : `<span class="warn">${esc(s.probe.dns_ip || "no A record")}</span>`) : "—"}</td>
        <td>${tls != null ? (tls < 14 ? `<span class="warn">${tls}d</span>` : tls + "d") : "—"}</td>
        <td>${fmtBytes(s.size)}</td>
        <td class="small">${db}</td>
        <td class="actions">${actions.join(" ")}</td>
      </tr>`;
    }).join("") || '<tr><td colspan="8" class="muted">No Nginx sites enabled.</td></tr>';
  } catch (err) { /* ignore */ }
}

$("#btn-refresh-sites").addEventListener("click", loadSites);

$("#sites-table").addEventListener("click", (e) => {
  const btn = e.target.closest("button[data-act]");
  if (!btn) return;
  const { act, svc, domain, kind } = btn.dataset;
  if (act === "restart") runAction("restart", { service: svc }, "Restart " + svc);
  if (act === "deploy") runAction("deploy", { domain }, "Deploy " + domain);
  if (act === "log") showLog(domain, kind);
});

async function showLog(domain, kind) {
  try {
    const { lines } = await api(`/api/logs?domain=${encodeURIComponent(domain)}&kind=${kind}`);
    $("#log-view").classList.remove("hidden");
    $("#log-title").textContent = `${domain} — ${kind}`;
    $("#log-output").textContent = lines.join("\n") || "(empty)";
  } catch (err) { $("#log-output").textContent = err.message; }
}
$("#btn-log-close").addEventListener("click", () => $("#log-view").classList.add("hidden"));

/* ---------------- setup / detection ---------------- */
const TOOL_LABELS = { nginx: "Nginx", mariadb: "MariaDB", postgresql: "PostgreSQL", php: "PHP 8.3 + extensions",
  composer: "Composer", git: "Git", node: "Node.js", npm: "npm", python: "Python 3", certbot: "Certbot" };

async function loadDetect() {
  try {
    const d = await api("/api/detect");
    const rows = Object.entries(TOOL_LABELS).map(([key, label]) => {
      const t = d[key] || { installed: false, version: "" };
      return `<tr><td>${esc(label)}</td>
        <td>${t.installed ? '<span class="ok">installed</span>' : '<span class="warn">missing</span>'}</td>
        <td>${esc(t.version || "—")}</td>
        <td>${t.installed ? "" : `<button data-tool="${key}">Install</button>`}</td></tr>`;
    }).join("");
    $("#detect-table tbody").innerHTML = rows;
    const ex = d.extras || {};
    $("#security-cards").innerHTML =
      securityCard("Firewall (ufw)", ex.ufw_active, "ufw",
        "Enables ufw with OpenSSH + Nginx Full allowed. Make sure your SSH port is reachable before enabling.") +
      securityCard("GitHub Actions CI/CD", ex.deploy_user, "cicd",
        "Creates the deploy user, sudoers drop-in and one workflow per tracked site.");
  } catch (err) { /* ignore */ }
}

function securityCard(title, done, action, warnText) {
  return `<div class="card"><h3>${esc(title)}</h3>
    <div class="muted small">${esc(warnText)}</div>
    ${done ? '<span class="ok">active</span>' : `<button data-action="${action}">${esc(action)}</button>`}</div>`;
}

$("#tab-setup").addEventListener("click", async (e) => {
  const tool = e.target.closest("button[data-tool]");
  if (tool) return runAction("install", { tool: tool.dataset.tool }, "Install " + (TOOL_LABELS[tool.dataset.tool] || tool.dataset.tool));
  const act = e.target.closest("button[data-action]");
  if (act && act.dataset.action === "ufw") {
    return runAction("ufw", {}, "Enable firewall", () => loadDetect());
  }
  if (act && act.dataset.action === "cicd") {
    return runAction("cicd", {}, "CI/CD preparation", () => loadDetect());
  }
});

$("#add-site-form").addEventListener("submit", (e) => {
  e.preventDefault();
  const f = e.target;
  const repo = f.repo.value.trim();
  if (f.type.value === "auto" && !repo && !f.domain.value.trim()) return;
  if (f.type.value === "auto" && !repo) {
    $("#add-site-note").textContent = "auto-detect needs a git URL (or pick a type manually).";
    return;
  }
  runAction("add_site", {
    domain: f.domain.value.trim().toLowerCase(),
    type: f.type.value,
    repo,
    db: f.db.value,
    github: f.github.value.trim(),
  }, "Provision " + f.domain.value.trim().toLowerCase(), () => loadSites());
  $("#add-site-note").textContent = "Provisioning streams below. DB credentials appear once in the log.";
});

/* ---------------- deploys ---------------- */
async function loadDeploySites() {
  const managed = SITES.filter((s) => s.managed && s.github_repo);
  const sel = $("#deploy-site-select");
  sel.innerHTML = managed.map((s) => `<option value="${esc(s.domain)}" data-repo="${esc(s.github_repo)}">${esc(s.domain)} (${esc(s.github_repo)})</option>`).join("")
    || '<option value="">no managed sites with a GitHub repo</option>';
}

$("#btn-load-runs").addEventListener("click", loadRuns);

async function loadRuns() {
  const sel = $("#deploy-site-select");
  const domain = sel.value;
  if (!domain) return;
  $("#runs-list").innerHTML = "<p class='muted'>Loading…</p>";
  try {
    const data = await api(`/api/gh/runs?domain=${encodeURIComponent(domain)}`);
    if (!data.enabled) return $("#runs-list").innerHTML = `<p class="muted">${esc(data.reason || "unavailable")}</p>`;
    $("#runs-list").innerHTML = data.runs.map((r) => `
      <div class="run">
        <div class="run-head">
          <span class="dot ${r.conclusion === "success" ? "live" : r.conclusion === "failure" ? "error" : r.status === "in_progress" || r.status === "queued" ? "amber" : "up"}"></span>
          <strong>#${r.run_number}</strong> ${esc(r.event)} on ${esc(r.branch)}
          <span class="muted small">${esc(r.status)}${r.conclusion ? " · " + esc(r.conclusion) : ""}</span>
          <a class="muted small" href="${esc(r.html_url)}" target="_blank" rel="noopener">open ↗</a>
          <button data-run="${r.id}" data-repo="${esc(r.repo)}">Steps</button>
        </div>
        <div class="steps" id="steps-${r.id}"></div>
      </div>`).join("") || "<p class='muted'>No runs yet.</p>";
  } catch (err) { $("#runs-list").innerHTML = `<p class="error">${esc(err.message)}</p>`; }
}

$("#runs-list").addEventListener("click", async (e) => {
  const btn = e.target.closest("button[data-run]");
  if (!btn) return;
  const box = $("#steps-" + btn.dataset.run);
  if (box.innerHTML) { box.innerHTML = ""; return; }
  try {
    const data = await api(`/api/gh/jobs?repo=${encodeURIComponent(btn.dataset.repo)}&run_id=${btn.dataset.run}`);
    box.innerHTML = (data.jobs || []).map((j) => `
      <div class="job"><strong>${esc(j.name)}</strong> <span class="muted small">${esc(j.status)}${j.conclusion ? " · " + esc(j.conclusion) : ""}</span>
        <ul>${(j.steps || []).map((s) => `<li>${esc(s.name)} <span class="muted small">${esc(s.status)}${s.conclusion ? " · " + esc(s.conclusion) : ""}</span></li>`).join("")}</ul>
      </div>`).join("") || "<p class='muted'>No job data.</p>";
  } catch (err) { box.innerHTML = `<p class="error">${esc(err.message)}</p>`; }
});

$("#btn-deploy-local").addEventListener("click", () => {
  const domain = $("#deploy-site-select").value;
  if (domain) runAction("deploy", { domain }, "Deploy " + domain, () => loadSites());
});

/* ---------------- events ---------------- */
async function loadEvents() {
  try {
    const { events } = await api("/api/events");
    $("#events-table tbody").innerHTML = events.map((ev) => `
      <tr><td>${new Date(ev.ts * 1000).toLocaleString()}</td>
      <td>${esc(ev.kind)}</td><td>${esc(ev.domain || "—")}</td><td>${esc(ev.message)}</td></tr>`).join("")
      || '<tr><td colspan="4" class="muted">No events yet.</td></tr>';
  } catch (err) { /* ignore */ }
}

/* ---------------- action runner + SSE ---------------- */
function runAction(name, params, title, onDone) {
  $("#stream-title").textContent = title || name;
  $("#stream-output").textContent = "";
  $("#stream-modal").classList.remove("hidden");
  $("#btn-stream-close").textContent = "Hide";
  api("/api/action", { method: "POST", body: JSON.stringify({ name, params }) })
    .then(({ id }) => {
      const es = new EventSource("/api/stream/" + id);
      es.onmessage = (ev) => {
        const d = JSON.parse(ev.data);
        if (d.type === "log" || d.type === "start") {
          $("#stream-output").textContent += (d.line || d.cmd || "") + "\n";
          $("#stream-output").scrollTop = 1e9;
        }
        if (d.type === "done") {
          es.close();
          $("#stream-title").textContent = (title || name) + (d.code === 0 ? " — done" : " — FAILED (exit " + d.code + ")");
          $("#btn-stream-close").textContent = "Close";
          if (onDone) onDone();
          loadSites();
        }
      };
      es.onerror = () => { es.close(); };
    })
    .catch((err) => { $("#stream-output").textContent = "Error: " + err.message; });
}

$("#btn-stream-close").addEventListener("click", () => $("#stream-modal").classList.add("hidden"));

/* ---------------- boot + polling ---------------- */
function refreshAll() { loadStatus(); loadSites(); loadEvents(); }
loadStatus().then(() => { if ($("#login").classList.contains("hidden")) loadSites(); });
setInterval(loadStatus, 15000);
setInterval(loadSites, 30000);
