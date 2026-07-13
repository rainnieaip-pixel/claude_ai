/* Application shell: state, navigation, upload handling, rendering, export.
   Everything below runs entirely client-side. No network calls are made. */

const State = {
  files: [],
  executed: false,
  sentenceIndex: [],
  step01: null,
  step02: null,
  step03: null,
  step04: null,
  step05: null,
  challenges: [],
  challengeCounter: 0
};

let editingFileId = null;
let fileCounter = 0;

const CATEGORY_LABELS = {
  operations: "Operations", ownership: "Ownership", products: "Products & Services",
  markets: "Markets & Customers", shareholders: "Shareholders", industry: "Industry / Sector",
  successFactors: "Industry Success Factors", barriersToEntry: "Barriers to Entry",
  competitivePosition: "Competitive Position", businessCycle: "Business Cycle",
  revenue: "Revenue", profit: "Net Profit", ebitda: "EBITDA", leverage: "Leverage / Gearing",
  dscr: "Debt Service Coverage (DSCR)", liquidity: "Liquidity", cashflow: "Cash Flow",
  npl: "Non-Performing Loans", margin: "Margins", capitalAdequacy: "Capital Adequacy",
  default: "Default", overdue: "Overdue / Past Due", deterioration: "Deterioration",
  impairment: "Impairment", loss: "Losses", concentration: "Concentration Risk",
  litigation: "Litigation", covenantBreach: "Covenant Breach", adverse: "Adverse Developments",
  collateral: "Collateral", guarantee: "Guarantees", covenant: "Covenants",
  repaymentTerms: "Repayment Terms", tenor: "Tenor", facilityStructure: "Facility Structure"
};

function escapeHtml(str) {
  return String(str == null ? "" : str).replace(/[&<>"']/g, ch => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
  }[ch]));
}

function formatSize(bytes) {
  if (bytes < 1024) return bytes + " B";
  if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + " KB";
  return (bytes / (1024 * 1024)).toFixed(1) + " MB";
}

function statusClassFor(status) {
  if (/error|unsupported/i.test(status)) return "status-error";
  if (/manual review/i.test(status)) return "status-warn";
  if (/extracted|manually entered/i.test(status)) return "status-ok";
  return "status-pending";
}

/* ---------------- Navigation ---------------- */
function goToStep(stepKey) {
  document.querySelectorAll(".panel").forEach(p => p.classList.remove("active"));
  const panel = document.querySelector(`.panel[data-panel="${stepKey}"]`);
  if (panel) panel.classList.add("active");
  document.querySelectorAll(".step-btn").forEach(b => b.classList.toggle("active", b.dataset.step === stepKey));

  if (stepKey === "step01") renderStep01();
  else if (stepKey === "step02") renderStep02();
  else if (stepKey === "step03") renderStep03();
  else if (stepKey === "step04") renderStep04();
  else if (stepKey === "step05") renderStep05();
  else if (stepKey === "step06") renderStep06();
  else if (stepKey === "step07") renderStep07();
  else if (stepKey === "step08") renderStep08();
}

document.getElementById("stepper").addEventListener("click", e => {
  const btn = e.target.closest(".step-btn");
  if (!btn || btn.disabled) return;
  goToStep(btn.dataset.step);
});

function setNavEnabled(enabled) {
  document.querySelectorAll('.step-btn[data-step^="step"]').forEach(b => { b.disabled = !enabled; });
  const badge = document.getElementById("caseStatusBadge");
  if (enabled) {
    badge.textContent = "Case In Progress";
    badge.className = "badge badge-active";
  } else {
    badge.textContent = "Empty Case";
    badge.className = "badge badge-empty";
  }
}

/* ---------------- Upload handling ---------------- */
const dropZone = document.getElementById("dropZone");
const fileInput = document.getElementById("fileInput");

fileInput.addEventListener("change", () => { addFiles(fileInput.files); fileInput.value = ""; });

["dragover"].forEach(evt => dropZone.addEventListener(evt, e => {
  e.preventDefault(); dropZone.classList.add("drag-over");
}));
["dragleave", "drop"].forEach(evt => dropZone.addEventListener(evt, e => {
  e.preventDefault(); dropZone.classList.remove("drag-over");
}));
dropZone.addEventListener("drop", e => {
  if (e.dataTransfer && e.dataTransfer.files) addFiles(e.dataTransfer.files);
});

function addFiles(fileList) {
  Array.from(fileList).forEach(file => {
    const rec = {
      id: "f" + (++fileCounter),
      file,
      name: file.name,
      size: file.size,
      type: Extraction.classify(file.name),
      status: "Pending",
      text: "",
      language: [],
      needsManual: false
    };
    State.files.push(rec);
    Audit.record("File added", `${file.name} (${rec.type})`);
  });
  renderFileTable();
}

function removeFile(id) {
  const rec = State.files.find(f => f.id === id);
  State.files = State.files.filter(f => f.id !== id);
  if (rec) Audit.record("File removed", rec.name);
  renderFileTable();
}

function renderFileTable() {
  const tbody = document.getElementById("fileTableBody");
  tbody.innerHTML = "";
  State.files.forEach(rec => {
    const tr = document.createElement("tr");
    const statusClass = statusClassFor(rec.status);
    tr.innerHTML = `
      <td>${escapeHtml(rec.name)}</td>
      <td>${escapeHtml(rec.type)}</td>
      <td>${formatSize(rec.size)}</td>
      <td class="${statusClass}">${escapeHtml(rec.status)}</td>
      <td class="action-cell"></td>
    `;
    const actionTd = tr.querySelector(".action-cell");

    if (editingFileId === rec.id) {
      const wrap = document.createElement("div");
      wrap.className = "manual-entry";
      const ta = document.createElement("textarea");
      ta.value = rec.text || "";
      ta.placeholder = "Paste extracted or manually transcribed text here";
      const saveBtn = document.createElement("button");
      saveBtn.className = "btn btn-small btn-primary";
      saveBtn.textContent = "Save";
      saveBtn.onclick = () => {
        rec.text = ta.value.trim();
        rec.status = rec.text ? "Manually entered" : "Pending";
        rec.needsManual = false;
        editingFileId = null;
        Audit.record("Manual text entry saved", rec.name);
        renderFileTable();
      };
      const cancelBtn = document.createElement("button");
      cancelBtn.className = "btn btn-small";
      cancelBtn.textContent = "Cancel";
      cancelBtn.onclick = () => { editingFileId = null; renderFileTable(); };
      wrap.appendChild(ta);
      wrap.appendChild(saveBtn);
      wrap.appendChild(cancelBtn);
      actionTd.appendChild(wrap);
    } else {
      const manualBtn = document.createElement("button");
      manualBtn.className = "btn btn-small";
      manualBtn.textContent = rec.needsManual || rec.type === "unsupported" ? "Enter Text Manually" : "Edit Text";
      manualBtn.onclick = () => { editingFileId = rec.id; renderFileTable(); };
      actionTd.appendChild(manualBtn);

      if (!State.executed) {
        const removeBtn = document.createElement("button");
        removeBtn.className = "btn btn-small btn-danger";
        removeBtn.style.marginLeft = "6px";
        removeBtn.textContent = "Remove";
        removeBtn.onclick = () => removeFile(rec.id);
        actionTd.appendChild(removeBtn);
      }
    }
    tbody.appendChild(tr);
  });
  document.getElementById("executeUploadBtn").disabled = State.files.length === 0;
}

/* ---------------- Execute Upload Data ---------------- */
document.getElementById("executeUploadBtn").addEventListener("click", executeUpload);

async function executeUpload() {
  const btn = document.getElementById("executeUploadBtn");
  const progress = document.getElementById("uploadProgress");
  btn.disabled = true;
  Audit.record("Execute Upload Data", `${State.files.length} file(s) queued`);

  const pending = State.files.filter(f => f.status === "Pending");
  for (let i = 0; i < pending.length; i++) {
    const rec = pending[i];
    progress.textContent = `Processing ${i + 1} of ${pending.length}: ${rec.name}...`;
    await Extraction.process(rec, m => {
      if (m && m.status) progress.textContent = `OCR (${rec.name}): ${m.status} ${Math.round((m.progress || 0) * 100)}%`;
    });
    renderFileTable();
  }
  progress.textContent = "Building evidence package and running analysis...";

  runAnalysisPipeline();

  progress.textContent = `Done. ${State.files.length} document(s) in evidence package.`;
  btn.disabled = false;
  State.executed = true;
  setNavEnabled(true);
  Audit.record("Analysis pipeline complete", `${State.sentenceIndex.length} evidence anchors identified`);
  goToStep("step01");
}

function runAnalysisPipeline() {
  const sources = State.files.filter(f => f.text && f.text.trim().length > 0)
    .map(f => ({ id: f.id, name: f.name, text: f.text }));
  State.sentenceIndex = Engine.buildSentenceIndex(sources);
  State.step01 = Engine.runStep01(State.sentenceIndex);
  State.step02 = Engine.runStep02(State.sentenceIndex);
  State.step03 = Engine.runStep03(State.sentenceIndex);
  State.step04 = Engine.runStep04(State.sentenceIndex);
  State.step05 = Engine.runStep05(State.sentenceIndex);
  if (State.challenges.length === 0) {
    State.challenges = Engine.generateChallenges(State.step02, State.step03, State.step04, State.step05);
  }
}

/* ---------------- Renderers ---------------- */
function fieldCard(label, fieldResult, valueKey) {
  if (!fieldResult) {
    return `<div class="field-card"><div class="label">${escapeHtml(label)}</div><div class="value unidentified">Unidentified</div></div>`;
  }
  const value = valueKey ? fieldResult[valueKey] : fieldResult.value;
  return `<div class="field-card">
    <div class="label">${escapeHtml(label)}</div>
    <div class="value">${escapeHtml(value)}</div>
    <div class="src">Source: ${escapeHtml(fieldResult.sourceName)}</div>
  </div>`;
}

function evidenceListHtml(matches) {
  if (!matches || !matches.length) return `<p class="no-evidence">No evidence found in uploaded documents.</p>`;
  return `<ul class="evidence-list">${matches.map(m => `
    <li>${escapeHtml(m.sentence)}<span class="src">Source: ${escapeHtml(m.sourceName)}</span></li>
  `).join("")}</ul>`;
}

function renderStep01() {
  const s = State.step01;
  const html = `
    <div class="field-grid">
      ${fieldCard("Borrower / Counterparty", s.borrower)}
      ${fieldCard("Case ID", s.caseId)}
      ${fieldCard("Facility Amount", s.facilityAmount)}
      ${fieldCard("Review Type", s.reviewType)}
      <div class="field-card"><div class="label">Detected Languages</div>
        <div class="value">${s.languages.length ? escapeHtml(s.languages.join(", ")) : '<span class="unidentified">None detected</span>'}</div></div>
      <div class="field-card"><div class="label">Evidence Anchor Count</div><div class="value">${s.evidenceAnchorCount}</div></div>
    </div>
    <h3>Extracted Source Passages (for verification)</h3>
    ${State.files.map(f => `
      <div class="category-block">
        <h4>${escapeHtml(f.name)} <span class="hint">(${escapeHtml(f.status)})</span></h4>
        ${f.text ? `<details><summary>Show extracted text</summary><pre style="white-space:pre-wrap;max-height:220px;overflow:auto;background:#fbfcfe;border:1px solid var(--border);padding:8px;">${escapeHtml(f.text)}</pre></details>` : `<p class="no-evidence">No text extracted from this source.</p>`}
      </div>
    `).join("")}
  `;
  document.getElementById("step01Content").innerHTML = html;
}

function renderStep02() {
  const s = State.step02;
  const html = s.available
    ? `<div class="info-box">Historical comparison evidence was found in the uploaded documents.</div>${evidenceListHtml(s.matches)}`
    : `<div class="warning-box">Historical comparison is unavailable. No prior-period evidence (previous reviews, historical statements, monitoring reports, or earlier credit memoranda) was found among the uploaded documents. This application never inserts an artificial previous case.</div>`;
  document.getElementById("step02Content").innerHTML = html;
}

function renderStep03() {
  const s = State.step03;
  const html = Object.keys(Engine.COMPANY_CATEGORIES).map(key => `
    <div class="category-block">
      <h4>${escapeHtml(CATEGORY_LABELS[key])}</h4>
      ${evidenceListHtml(s[key])}
    </div>
  `).join("");
  document.getElementById("step03Content").innerHTML = html;
}

function renderStep04() {
  const s = State.step04;
  const financialBlocks = Object.keys(Engine.FINANCIAL_CATEGORIES).map(key => `
    <div class="category-block">
      <h4>${escapeHtml(CATEGORY_LABELS[key])}</h4>
      ${evidenceListHtml(s.categories[key])}
    </div>
  `).join("");

  const html = `
    <div class="field-grid">
      <div class="field-card"><div class="label">Audit Status</div>
        <div class="value ${s.auditStatus.value === "Not identified" ? "unidentified" : ""}">${escapeHtml(s.auditStatus.value)}</div>
        ${s.auditStatus.evidence ? `<div class="src">Source: ${escapeHtml(s.auditStatus.evidence.sourceName)}</div>` : ""}
      </div>
    </div>
    <h3>Financial Indicators</h3>
    ${financialBlocks}
    <h3>Supporting Proof (invoices, tax filings, bank statements, audit reports)</h3>
    ${evidenceListHtml(s.supportingProof)}
    <h3>Significant Changes</h3>
    ${evidenceListHtml(s.significantChanges)}
    <h3>Sector / Peer Comparison</h3>
    ${evidenceListHtml(s.sectorComparison)}
  `;
  document.getElementById("step04Content").innerHTML = html;
}

function renderStep05() {
  const s = State.step05;
  const flagBlocks = Object.keys(Engine.RISK_CATEGORIES).map(key => {
    const matches = s.flags[key];
    if (!matches.length) return "";
    return `<div class="category-block"><h4>${escapeHtml(CATEGORY_LABELS[key])}</h4>
      <ul class="evidence-list">${matches.map(m => `<li class="risk-flag">${escapeHtml(m.sentence)}<span class="src">Source: ${escapeHtml(m.sourceName)}</span></li>`).join("")}</ul>
    </div>`;
  }).join("");

  const structureBlocks = Object.keys(Engine.STRUCTURE_CATEGORIES).map(key => `
    <div class="category-block"><h4>${escapeHtml(CATEGORY_LABELS[key])}</h4>${evidenceListHtml(s.structure[key])}</div>
  `).join("");

  const html = `
    ${s.anyFlag ? `<h3>Risk Indicators Detected</h3>${flagBlocks}` :
      `<div class="warning-box">No risk-related language was detected in the uploaded documents. This requires manual review by the underwriter — it is NOT to be interpreted as a low-risk classification.</div>`}
    <h3>Collateral, Guarantees, Covenants &amp; Facility Structure</h3>
    ${structureBlocks}
  `;
  document.getElementById("step05Content").innerHTML = html;
}

function renderStep06() {
  const container = document.getElementById("step06Content");
  container.innerHTML = `<div id="challengeList"></div>
    <button id="addChallengeBtn" class="btn">+ Add Case-Specific Challenge</button>
    <button id="saveChallengesBtn" class="btn btn-primary" style="margin-left:8px;">Save Responses</button>
    <button id="skipChallengesBtn" class="btn" style="margin-left:8px;">Skip This Step</button>`;

  renderChallengeList();

  document.getElementById("addChallengeBtn").onclick = () => {
    State.challenges.push({
      id: "custom" + (++State.challengeCounter), category: "Case-Specific",
      question: "", answer: "", evidenceRef: "", followUp: "", custom: true
    });
    renderChallengeList();
  };
  document.getElementById("saveChallengesBtn").onclick = () => {
    Audit.record("Challenge responses saved", `${State.challenges.length} item(s)`);
    alert("Challenge responses saved for this session.");
  };
  document.getElementById("skipChallengesBtn").onclick = () => {
    Audit.record("Step 06 skipped", "AI Challenge step skipped by underwriter");
    goToStep("step07");
  };
}

function renderChallengeList() {
  const list = document.getElementById("challengeList");
  if (!State.challenges.length) {
    list.innerHTML = `<p class="no-evidence">No challenges generated. Documentation coverage appears complete, or add a case-specific challenge manually.</p>`;
    return;
  }
  list.innerHTML = State.challenges.map((c, idx) => `
    <div class="challenge-item" data-idx="${idx}">
      ${c.custom
        ? `<label>Question / Category: ${escapeHtml(c.category)}</label><input type="text" class="q-input" value="${escapeHtml(c.question)}" placeholder="Enter your case-specific challenge question">`
        : `<div class="question">[${escapeHtml(c.category)}] ${escapeHtml(c.question)}</div>`}
      <label>Underwriter Answer</label>
      <textarea class="a-input" rows="2">${escapeHtml(c.answer)}</textarea>
      <label>Evidence Reference</label>
      <input type="text" class="e-input" value="${escapeHtml(c.evidenceRef)}" placeholder="Cite source document / passage">
      <label>Follow-up Action</label>
      <input type="text" class="f-input" value="${escapeHtml(c.followUp)}" placeholder="Required follow-up, if any">
      <button class="btn btn-small btn-danger remove-challenge" style="margin-top:8px;">Remove</button>
    </div>
  `).join("");

  list.querySelectorAll(".challenge-item").forEach(itemEl => {
    const idx = Number(itemEl.dataset.idx);
    const c = State.challenges[idx];
    const qInput = itemEl.querySelector(".q-input");
    if (qInput) qInput.oninput = () => { c.question = qInput.value; };
    itemEl.querySelector(".a-input").oninput = e => { c.answer = e.target.value; };
    itemEl.querySelector(".e-input").oninput = e => { c.evidenceRef = e.target.value; };
    itemEl.querySelector(".f-input").oninput = e => { c.followUp = e.target.value; };
    itemEl.querySelector(".remove-challenge").onclick = () => {
      State.challenges.splice(idx, 1);
      renderChallengeList();
    };
  });
}

function renderStep07() {
  const r = Engine.buildRecommendation(State);
  const html = `
    <div class="field-grid">
      <div class="field-card"><div class="label">Document Coverage</div><div class="value">${r.processedFiles} / ${r.totalFiles} (${r.docCoveragePct}%)</div></div>
      <div class="field-card"><div class="label">Financial Signals Found</div><div class="value">${r.financialFound} / ${r.financialTotal}</div></div>
      <div class="field-card"><div class="label">Risk Indicators Found</div><div class="value">${r.riskFound} / ${r.riskTotal}</div></div>
      <div class="field-card"><div class="label">Evidence Anchors</div><div class="value">${r.evidenceAnchorCount}</div></div>
    </div>
    <h3>Required Analysis Areas</h3>
    <ul class="checklist">
      ${r.requiredAreas.map(a => `<li class="${a.ok ? "check-yes" : "check-no"}">${escapeHtml(a.label)}</li>`).join("")}
    </ul>
    <h3>Outstanding Challenge Items</h3>
    <p class="hint">${State.challenges.filter(c => !c.answer).length} of ${State.challenges.length} challenge item(s) remain unanswered.</p>
    <div class="disclaimer-box">
      This tool does not automatically choose approval, conditional approval, escalation, or decline.
      Final judgment remains with the authorized underwriter.
    </div>
  `;
  document.getElementById("step07Content").innerHTML = html;
}

function renderStep08() {
  const events = Audit.all();
  const html = `
    <h3>Session Audit Trail</h3>
    <table class="audit-table">
      <thead><tr><th>Time</th><th>Action</th><th>Detail</th></tr></thead>
      <tbody>
        ${events.map(ev => `<tr><td>${escapeHtml(ev.time)}</td><td>${escapeHtml(ev.action)}</td><td>${escapeHtml(ev.detail)}</td></tr>`).join("")}
      </tbody>
    </table>
    <div class="export-actions">
      <button id="printBtn" class="btn btn-primary">Print / Save as PDF</button>
      <button id="exportJsonBtn" class="btn">Export Evidence JSON</button>
      <button id="clearSessionBtn" class="btn btn-danger">Clear Session</button>
    </div>
    <p class="hint">Uploaded documents and analysis exist only in this browser session's memory and disappear when the browser session is closed or cleared.</p>
  `;
  document.getElementById("step08Content").innerHTML = html;

  document.getElementById("printBtn").onclick = () => {
    Audit.record("Print / Save as PDF triggered", "");
    buildPrintReport();
    window.print();
  };
  document.getElementById("exportJsonBtn").onclick = exportEvidenceJson;
  document.getElementById("clearSessionBtn").onclick = clearSession;
}

/* ---------------- Print report ---------------- */
function buildPrintReport() {
  const s01 = State.step01, s02 = State.step02, s03 = State.step03, s04 = State.step04, s05 = State.step05;
  const r = Engine.buildRecommendation(State);
  const section = (title, bodyHtml) => `<div class="category-block"><h3>${escapeHtml(title)}</h3>${bodyHtml}</div>`;

  const html = `
    <h2>Super Underwriter Offline AI &mdash; Credit Analysis Report</h2>
    <p class="hint">Generated ${escapeHtml(new Date().toISOString())} &middot; China Banking Credit Risk Analysis Platform</p>

    ${section("Case Identification", `
      <div class="field-grid">
        ${fieldCard("Borrower / Counterparty", s01.borrower)}
        ${fieldCard("Case ID", s01.caseId)}
        ${fieldCard("Facility Amount", s01.facilityAmount)}
        ${fieldCard("Review Type", s01.reviewType)}
      </div>`)}

    ${section("Historical Data", s02.available ? evidenceListHtml(s02.matches) : "<p>Historical comparison unavailable - no prior-period evidence uploaded.</p>")}

    ${section("Company Introduction", Object.keys(Engine.COMPANY_CATEGORIES).map(key =>
      `<h4>${escapeHtml(CATEGORY_LABELS[key])}</h4>${evidenceListHtml(s03[key])}`).join(""))}

    ${section("Financial Summary", Object.keys(Engine.FINANCIAL_CATEGORIES).map(key =>
      `<h4>${escapeHtml(CATEGORY_LABELS[key])}</h4>${evidenceListHtml(s04.categories[key])}`).join("") +
      `<h4>Audit Status</h4><p>${escapeHtml(s04.auditStatus.value)}</p>`)}

    ${section("Risk Analysis", s05.anyFlag ? Object.keys(Engine.RISK_CATEGORIES).map(key =>
      s05.flags[key].length ? `<h4>${escapeHtml(CATEGORY_LABELS[key])}</h4>${evidenceListHtml(s05.flags[key])}` : "").join("")
      : "<p>No risk-related language detected - requires manual review.</p>")}

    ${section("Underwriter Challenge & Response", State.challenges.map(c => `
      <p><strong>[${escapeHtml(c.category)}]</strong> ${escapeHtml(c.question)}<br>
      <em>Answer:</em> ${escapeHtml(c.answer || "(not answered)")}<br>
      <em>Evidence Reference:</em> ${escapeHtml(c.evidenceRef || "-")} &nbsp; <em>Follow-up:</em> ${escapeHtml(c.followUp || "-")}</p>
    `).join(""))}

    ${section("Recommendation Summary", `
      <p>Document coverage: ${r.processedFiles}/${r.totalFiles} (${r.docCoveragePct}%) &middot;
      Financial signals: ${r.financialFound}/${r.financialTotal} &middot;
      Risk indicators: ${r.riskFound}/${r.riskTotal} &middot; Evidence anchors: ${r.evidenceAnchorCount}</p>
      <ul class="checklist">${r.requiredAreas.map(a => `<li class="${a.ok ? "check-yes" : "check-no"}">${escapeHtml(a.label)}</li>`).join("")}</ul>
      <div class="disclaimer-box">This tool does not automatically choose approval, conditional approval, escalation, or decline. Final judgment remains with the authorized underwriter.</div>
    `)}

    ${section("Session Audit Trail", `
      <table class="audit-table"><thead><tr><th>Time</th><th>Action</th><th>Detail</th></tr></thead>
      <tbody>${Audit.all().map(ev => `<tr><td>${escapeHtml(ev.time)}</td><td>${escapeHtml(ev.action)}</td><td>${escapeHtml(ev.detail)}</td></tr>`).join("")}</tbody></table>
    `)}
  `;
  document.getElementById("printReport").innerHTML = html;
}

/* ---------------- Export / Clear ---------------- */
function exportEvidenceJson() {
  const payload = {
    generatedAt: new Date().toISOString(),
    files: State.files.map(f => ({ name: f.name, type: f.type, status: f.status, language: f.language, text: f.text })),
    step01: State.step01, step02: State.step02, step03: State.step03,
    step04: State.step04, step05: State.step05,
    challenges: State.challenges,
    recommendation: Engine.buildRecommendation(State),
    auditLog: Audit.all()
  };
  const blob = new Blob([JSON.stringify(payload, null, 2)], { type: "application/json" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = `evidence-package-${Date.now()}.json`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  URL.revokeObjectURL(url);
  Audit.record("Export evidence JSON", a.download);
}

function clearSession() {
  if (!confirm("Clear this session? All uploaded documents and analysis will be permanently discarded from browser memory.")) return;
  State.files = [];
  State.executed = false;
  State.sentenceIndex = [];
  State.step01 = State.step02 = State.step03 = State.step04 = State.step05 = null;
  State.challenges = [];
  State.challengeCounter = 0;
  editingFileId = null;
  Audit.clear();
  Audit.record("Session cleared", "");
  setNavEnabled(false);
  renderFileTable();
  document.getElementById("uploadProgress").textContent = "";
  goToStep("upload");
}

/* ---------------- Init ---------------- */
setNavEnabled(false);
renderFileTable();
