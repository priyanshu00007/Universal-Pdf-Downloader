#!/usr/bin/env bash
set -e

DIR="universal-ai-chat-pdf"
ZIP="universal-ai-chat-pdf.zip"

if [ ! -d "$DIR" ]; then
  echo "Error: '$DIR' folder not found. Run ./create-extension.sh first."
  exit 1
fi

# 1. Modern Popup UI (popup.html)
cat << 'EOF' > "$DIR/popup.html"
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>Universal AI Chat to PDF</title>
  <style>
    * { box-sizing: border-box; }
    body { width: 310px; margin: 0; font-family: system-ui, -apple-system, "Segoe UI", sans-serif; background: #f8fafc; color: #0f172a; }
    .header { background: linear-gradient(135deg, #0f172a 0%, #1e293b 100%); color: #fff; padding: 16px 18px 14px; }
    .title-row { display: flex; align-items: center; gap: 9px; margin-bottom: 8px; }
    .logo { width: 26px; height: 26px; border-radius: 7px; background: linear-gradient(135deg, #3b82f6, #10b981); display: flex; align-items: center; justify-content: center; font-size: 13px; font-weight: 800; color: #fff; }
    h1 { font-size: 14.5px; font-weight: 700; margin: 0; letter-spacing: -0.01em; }
    .badge { display: inline-flex; align-items: center; gap: 6px; font-size: 11px; font-weight: 600; padding: 4px 10px; border-radius: 999px; background: rgba(255,255,255,0.12); color: #e2e8f0; }
    .dot { width: 7px; height: 7px; border-radius: 50%; background: #34d399; }
    .body { padding: 14px 16px 12px; }
    button { width: 100%; padding: 10px 14px; margin-bottom: 8px; border-radius: 9px; border: 1px solid #e2e8f0; font-size: 13px; font-weight: 600; cursor: pointer; display: flex; align-items: center; justify-content: center; gap: 8px; transition: all 0.15s ease; }
    button:disabled { opacity: 0.6; cursor: wait; }
    #exportBtn { background: linear-gradient(135deg, #2563eb, #1d4ed8); color: #fff; border: none; box-shadow: 0 2px 8px rgba(37,99,235,0.28); }
    #exportBtn:hover:not(:disabled) { transform: translateY(-1px); box-shadow: 0 4px 12px rgba(37,99,235,0.35); }
    #refreshBtn { background: #eff6ff; color: #1d4ed8; border-color: #bfdbfe; }
    #refreshBtn:hover:not(:disabled) { background: #dbeafe; }
    #pickerBtn { background: #ffffff; color: #334155; }
    #pickerBtn:hover:not(:disabled) { background: #f1f5f9; }
    #status { margin-top: 4px; font-size: 11.5px; color: #475569; min-height: 16px; text-align: center; }
    .footer { padding: 8px 16px 12px; font-size: 10.5px; color: #64748b; text-align: center; border-top: 1px solid #e2e8f0; background: #f1f5f9; }
  </style>
</head>
<body>
  <div class="header">
    <div class="title-row">
      <div class="logo">AI</div>
      <h1>Universal Chat to PDF</h1>
    </div>
    <div class="badge"><span class="dot"></span><span id="platformBadge">Detecting...</span></div>
  </div>
  <div class="body">
    <button id="exportBtn">Export Q&amp;A Chat to PDF</button>
    <button id="refreshBtn">Refresh Tab &amp; Export (SPA)</button>
    <button id="pickerBtn">Pick Chat Area (Any Website)</button>
    <div id="status"></div>
  </div>
  <div class="footer">ChatGPT • Claude • Gemini • DeepSeek • Qwen • Grok • +More</div>
  <script src="popup.js"></script>
</body>
</html>
EOF

# 2. Refined Floating Button (content.js)
cat << 'EOF' > "$DIR/content.js"
(function () {
  if (window.__AI_CHAT_PDF_INIT__) return;
  window.__AI_CHAT_PDF_INIT__ = true;
  const HOSTS = [
    "chatgpt.com", "chat.openai.com", "claude.ai", "gemini.google.com", "aistudio.google.com",
    "deepseek.com", "qwen.ai", "qianwen.com", "grok.com", "perplexity.ai",
    "mistral.ai", "copilot.microsoft.com", "copilot.com", "poe.com",
    "kimi.com", "kimi.ai", "meta.ai", "huggingface.co", "arena.ai", "lmarena.ai", "duck.ai", "z.ai"
  ];

  async function saveAndPrint(data) {
    if (!data || !data.messages || !data.messages.length) {
      alert("No conversation found. Try 'Refresh Tab & Export' or 'Pick Chat Area' from the extension popup.");
      return false;
    }
    return new Promise((res) => {
      chrome.storage.local.set({ latestChatExport: data }, () => {
        if (chrome.runtime.lastError) { alert("Storage error: " + chrome.runtime.lastError.message); res(false); return; }
        chrome.runtime.sendMessage({ type: "OPEN_PRINT_VIEW" });
        res(true);
      });
    });
  }

  function ensureFab() {
    if (!HOSTS.some((h) => location.hostname.includes(h)) || document.getElementById("ai-chat-pdf-fab")) return;
    if (location.hostname.includes("huggingface.co") && !location.pathname.startsWith("/chat")) return;
    const btn = document.createElement("button");
    btn.id = "ai-chat-pdf-fab";
    btn.innerHTML = `<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" style="flex-shrink:0"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/><line x1="12" y1="18" x2="12" y2="12"/><polyline points="9 15 12 18 15 15"/></svg><span>Export PDF</span>`;
    Object.assign(btn.style, {
      position: "fixed", bottom: "20px", right: "20px", zIndex: "2147483646",
      display: "inline-flex", alignItems: "center", gap: "7px",
      padding: "10px 16px", background: "linear-gradient(135deg, #0f172a, #1e293b)", color: "#fff",
      border: "1px solid rgba(255,255,255,0.18)", borderRadius: "9999px",
      fontFamily: "system-ui,-apple-system,sans-serif", fontSize: "13px", fontWeight: "600",
      cursor: "pointer", boxShadow: "0 6px 20px rgba(15,23,42,0.32)", transition: "transform 0.15s ease, background 0.15s ease"
    });
    btn.onmouseenter = () => { btn.style.background = "linear-gradient(135deg, #2563eb, #1d4ed8)"; btn.style.transform = "translateY(-1px)"; };
    btn.onmouseleave = () => { btn.style.background = "linear-gradient(135deg, #0f172a, #1e293b)"; btn.style.transform = "translateY(0)"; };
    btn.onclick = async () => {
      const span = btn.querySelector("span");
      btn.disabled = true; if (span) span.textContent = "Exporting...";
      try { await saveAndPrint(await window.AIChatPDFAdapters.extractChat()); }
      finally { btn.disabled = false; if (span) span.textContent = "Export PDF"; }
    };
    document.body.appendChild(btn);
  }
  ensureFab();
  setInterval(ensureFab, 2000);

  let active = false, box = null, banner = null, hovered = null;
  function stopPicker() {
    active = false;
    document.removeEventListener("mousemove", onMove, true);
    document.removeEventListener("click", onClick, true);
    document.removeEventListener("keydown", onKey, true);
    if (box) box.remove(); if (banner) banner.remove();
    box = banner = hovered = null;
  }
  function onMove(e) {
    if (!active) return;
    const el = document.elementFromPoint(e.clientX, e.clientY);
    if (!el || el === box || el === banner) return;
    hovered = el;
    const r = el.getBoundingClientRect();
    Object.assign(box.style, { top: r.top + "px", left: r.left + "px", width: r.width + "px", height: r.height + "px", display: "block" });
  }
  async function onClick(e) {
    if (!active) return;
    e.preventDefault(); e.stopPropagation();
    const target = hovered || e.target;
    stopPicker();
    if (target) await saveAndPrint(await window.AIChatPDFAdapters.extractFromElement(target));
  }
  function onKey(e) { if (e.key === "Escape") stopPicker(); }

  function startPicker() {
    if (active) return;
    active = true;
    box = document.createElement("div");
    Object.assign(box.style, { position: "fixed", zIndex: "2147483645", border: "2px solid #2563eb", backgroundColor: "rgba(37,99,235,0.12)", pointerEvents: "none", display: "none", borderRadius: "6px" });
    banner = document.createElement("div");
    banner.textContent = "Click the chat container to export PDF (ESC to cancel)";
    Object.assign(banner.style, { position: "fixed", top: "14px", left: "50%", transform: "translateX(-50%)", zIndex: "2147483647", backgroundColor: "#0f172a", color: "#fff", padding: "10px 18px", borderRadius: "8px", fontFamily: "system-ui,sans-serif", fontSize: "13px", fontWeight: "600", boxShadow: "0 4px 16px rgba(0,0,0,0.3)" });
    document.body.append(box, banner);
    document.addEventListener("mousemove", onMove, true);
    document.addEventListener("click", onClick, true);
    document.addEventListener("keydown", onKey, true);
  }

  async function waitForChatReady() {
    const sel = '[data-testid="user-message"],user-query,.conversation-container,[data-message-author-role],[data-testid^="conversation-turn-"],.ds-markdown,.user-message-content,.qwen-markdown,.message-bubble';
    for (let i = 0; i < 20; i++) {
      if (document.querySelector(sel)) return;
      await new Promise((r) => setTimeout(r, 150));
    }
  }

  chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
    if (!msg) return;
    if (msg.type === "EXPORT_CHAT" || msg.type === "WAIT_AND_EXPORT") {
      (async () => {
        try {
          if (msg.type === "WAIT_AND_EXPORT") await waitForChatReady();
          const data = await window.AIChatPDFAdapters.extractChat();
          const ok = await saveAndPrint(data);
          sendResponse({ ok, count: data.messages.length });
        } catch (err) { sendResponse({ ok: false, error: err.message }); }
      })();
      return true;
    } else if (msg.type === "START_PICKER") {
      startPicker();
      sendResponse({ ok: true });
    }
  });
})();
EOF

# 3. Executive Print View UI (print.html)
cat << 'EOF' > "$DIR/print.html"
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>Exported Q&amp;A Chat - PDF</title>
  <style>
    @page { margin: 14mm; }
    * { box-sizing: border-box; }
    :root {
      --accent: #2563eb;
      --asst-accent: #10b981;
      --user-bg: #f0f7ff;
      --user-border: #bfdbfe;
      --asst-bg: #ffffff;
      --asst-border: #e2e8f0;
      --font-size: 14.5px;
    }
    body.theme-indigo { --accent: #4f46e5; --asst-accent: #0ea5e9; --user-bg: #eef2ff; --user-border: #c7d2fe; }
    body.theme-minimal { --accent: #0f172a; --asst-accent: #475569; --user-bg: #f8fafc; --user-border: #cbd5e1; }
    body.size-sm { --font-size: 13px; }
    body.size-lg { --font-size: 16px; }

    body { margin: 0; font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: #0f172a; background: #e2e8f0; line-height: 1.62; font-size: var(--font-size); -webkit-print-color-adjust: exact; print-color-adjust: exact; }
    .toolbar { position: sticky; top: 0; z-index: 100; display: flex; flex-wrap: wrap; gap: 10px; align-items: center; justify-content: space-between; padding: 10px 22px; background: #0f172a; color: #f8fafc; box-shadow: 0 2px 12px rgba(15,23,42,0.25); font-size: 13px; }
    .toolbar-left { display: flex; align-items: center; gap: 10px; }
    .toolbar-logo { width: 22px; height: 22px; border-radius: 5px; background: linear-gradient(135deg, #3b82f6, #10b981); display: inline-flex; align-items: center; justify-content: center; font-weight: 800; font-size: 10px; }
    .toolbar-controls { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
    .toolbar select { background: #1e293b; color: #f8fafc; border: 1px solid #334155; border-radius: 6px; padding: 6px 8px; font-size: 12px; cursor: pointer; }
    .toggle-lbl { display: inline-flex; align-items: center; gap: 5px; font-size: 12px; color: #cbd5e1; cursor: pointer; }
    .btn { padding: 7px 13px; border-radius: 6px; border: none; font-weight: 600; font-size: 12.5px; cursor: pointer; }
    .btn-primary { background: #2563eb; color: #fff; }
    .btn-secondary { background: #334155; color: #f8fafc; }

    .page { max-width: 850px; margin: 26px auto; padding: 36px 44px; background: #fff; border-radius: 12px; box-shadow: 0 8px 30px rgba(15,23,42,0.08); border-top: 5px solid var(--accent); }
    .doc-eyebrow { font-size: 10.5px; font-weight: 700; letter-spacing: 0.1em; text-transform: uppercase; color: var(--accent); margin-bottom: 6px; }
    .doc-header { border-bottom: 1.5px solid #e2e8f0; padding-bottom: 16px; margin-bottom: 22px; }
    .doc-title { margin: 0 0 10px; font-size: 24px; font-weight: 800; color: #0f172a; letter-spacing: -0.02em; line-height: 1.25; outline: none; border-radius: 4px; }
    .doc-title:focus { background: #f8fafc; box-shadow: 0 0 0 2px #bfdbfe; padding: 2px 6px; }
    .doc-stats { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 8px; }
    .stat-pill { font-size: 11px; font-weight: 600; padding: 3px 10px; border-radius: 999px; background: #f1f5f9; color: #334155; border: 1px solid #e2e8f0; }
    .doc-meta { font-size: 11px; color: #64748b; word-break: break-all; }

    .toc { background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 9px; padding: 12px 16px; margin-bottom: 22px; }
    .toc-title { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.06em; color: #475569; margin: 0 0 8px; }
    .toc-list { margin: 0; padding-left: 18px; font-size: 12.5px; color: #334155; }
    .toc-list li { margin: 3px 0; }

    .message { margin-bottom: 12px; padding: 15px 20px; border-radius: 10px; border: 1px solid var(--asst-border); }
    .message.user { background: var(--user-bg); border-color: var(--user-border); border-left: 5px solid var(--accent); margin-top: 18px; }
    .message.assistant { background: var(--asst-bg); border-color: var(--asst-border); border-left: 5px solid var(--asst-accent); margin-bottom: 22px; }
    .role-bar { display: flex; align-items: center; justify-content: space-between; margin-bottom: 9px; }
    .role-left { display: flex; align-items: center; gap: 8px; }
    .role-pill { font-size: 10px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.06em; padding: 2.5px 8px; border-radius: 4px; }
    .message.user .role-pill { background: var(--accent); color: #fff; }
    .message.assistant .role-pill { background: var(--asst-accent); color: #fff; }
    .role-who { font-size: 12px; font-weight: 600; color: #475569; }
    .message.user .content { font-weight: 500; color: #1e293b; }

    .content > :first-child { margin-top: 0; } .content > :last-child { margin-bottom: 0; }
    .content h1,.content h2,.content h3 { color: #0f172a; margin: 14px 0 6px; line-height: 1.3; }
    .content h1 { font-size: 1.22em; } .content h2 { font-size: 1.1em; } .content h3 { font-size: 1em; }
    .content p { margin: 7px 0; }
    .content ul,.content ol { margin: 6px 0; padding-left: 22px; }
    .content li { margin: 3px 0; }
    .content li p { margin: 2px 0; }
    .content a { color: var(--accent); text-decoration: underline; }
    .content img,.content svg { max-width: 100%; height: auto !important; display: block; margin: 12px 0; border-radius: 8px; border: 1px solid #e2e8f0; break-inside: avoid; }
    .content pre { background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 7px; padding: 12px 14px; overflow-x: auto; white-space: pre-wrap; word-break: break-word; font-family: ui-monospace, Consolas, monospace; font-size: 0.86em; line-height: 1.5; break-inside: avoid; }
    .content code { background: #f1f5f9; padding: 2px 5px; border-radius: 4px; font-family: ui-monospace, Consolas, monospace; font-size: 0.88em; }
    .content pre code { background: transparent; padding: 0; }
    .content table { border-collapse: collapse; width: 100%; margin: 12px 0; font-size: 0.9em; }
    .content tr { break-inside: avoid; }
    .content th,.content td { border: 1px solid #cbd5e1; padding: 7px 10px; text-align: left; vertical-align: top; }
    .content th { background: #f1f5f9; font-weight: 600; }
    .content tbody tr:nth-child(even) { background: #f8fafc; }
    .content blockquote { margin: 10px 0; padding: 6px 14px; border-left: 3px solid #94a3b8; color: #475569; background: #f8fafc; border-radius: 0 6px 6px 0; break-inside: avoid; }

    body.hide-questions .message.user { display: none; }
    body.hide-toc .toc { display: none; }
    @media print {
      body { background: #fff; }
      .no-print { display: none !important; }
      .page { max-width: 100%; margin: 0; padding: 0; box-shadow: none; border-radius: 0; border-top: none; }
    }
  </style>
</head>
<body>
  <div class="toolbar no-print">
    <div class="toolbar-left">
      <span class="toolbar-logo">AI</span>
      <strong>Q&amp;A Print Studio</strong>
    </div>
    <div class="toolbar-controls">
      <select id="themeSel" title="PDF Theme">
        <option value="">Classic (Blue/Green)</option>
        <option value="theme-indigo">Executive Indigo</option>
        <option value="theme-minimal">Minimal Print</option>
      </select>
      <select id="sizeSel" title="Text Size">
        <option value="size-sm">Compact Text</option>
        <option value="" selected>Standard Text</option>
        <option value="size-lg">Large Text</option>
      </select>
      <label class="toggle-lbl"><input type="checkbox" id="showQChk" checked /> Questions</label>
      <label class="toggle-lbl"><input type="checkbox" id="showTocChk" checked /> Index</label>
      <button id="copyBtn" class="btn btn-secondary">Copy Text</button>
      <button id="downloadMdBtn" class="btn btn-secondary">Download .md</button>
      <button id="printBtn" class="btn btn-primary">Print / Save PDF</button>
    </div>
  </div>
  <div class="page">
    <div class="doc-header">
      <div class="doc-eyebrow">AI Conversation Transcript</div>
      <h1 id="docTitle" class="doc-title" contenteditable="true" spellcheck="false">Loading...</h1>
      <div id="docStats" class="doc-stats"></div>
      <div id="docMeta" class="doc-meta"></div>
    </div>
    <div id="tocBox" class="toc" style="display:none">
      <div class="toc-title">Questions Overview</div>
      <ol id="tocList" class="toc-list"></ol>
    </div>
    <div id="messagesContainer"></div>
  </div>
  <script src="print.js"></script>
</body>
</html>
EOF

# 4. print.js (with Index, Theme switcher, Copy Text, Editable Title & Clean Bullet Lists)
cat << 'EOF' > "$DIR/print.js"
function toMarkdown(data, customTitle) {
  const title = customTitle || data.title;
  const lines = [`# ${title}`, "", `- **Platform:** ${data.platform}`, `- **Source:** ${data.url}`, `- **Exported:** ${new Date(data.exportedAt).toLocaleString()}`, "", "---", ""];
  let q = 0, a = 0;
  for (const m of data.messages) {
    const isU = m.role.toLowerCase().includes("user");
    lines.push(`## ${isU ? `Question ${++q} (You)` : `Answer ${++a} (${data.platform})`}`, "", m.text, "", "---", "");
  }
  return lines.join("\n");
}

function tightenLists(html) {
  return String(html || "").replace(/<\/ul>(?:\s*<br\s*\/?>|\s*<\/p>\s*<p>|\s)*<ul>/gi, "");
}

async function waitForImages(container) {
  const imgs = Array.from(container.querySelectorAll("img"));
  await Promise.race([
    Promise.all(imgs.map((img) => img.complete ? Promise.resolve() : new Promise((res) => {
      img.addEventListener("load", res, { once: true });
      img.addEventListener("error", () => { img.remove(); res(); }, { once: true });
    }))),
    new Promise((res) => setTimeout(res, 1500))
  ]);
}

chrome.storage.local.get("latestChatExport", async ({ latestChatExport: data }) => {
  const titleEl = document.getElementById("docTitle");
  const statsEl = document.getElementById("docStats");
  const metaEl = document.getElementById("docMeta");
  const tocBox = document.getElementById("tocBox");
  const tocList = document.getElementById("tocList");
  const box = document.getElementById("messagesContainer");
  if (!data || !data.messages || !data.messages.length) { titleEl.textContent = "No exported chat found."; return; }

  document.title = data.title + " - Q&A PDF";
  titleEl.textContent = data.title;
  metaEl.textContent = data.url;

  let qCount = 0, aCount = 0;
  const questionsSummary = [];

  for (const msg of data.messages) {
    const rl = msg.role.toLowerCase();
    const isU = rl.includes("user");
    const isA = rl.includes("assistant");
    const w = document.createElement("div");
    w.className = "message " + (isU ? "user" : "assistant");
    const bar = document.createElement("div");
    bar.className = "role-bar";
    const left = document.createElement("div");
    left.className = "role-left";
    const pill = document.createElement("span");
    pill.className = "role-pill";
    const who = document.createElement("span");
    who.className = "role-who";

    if (isU) {
      qCount++;
      pill.textContent = `Question ${qCount}`;
      who.textContent = "You";
      const snippet = msg.text.replace(/\s+/g, " ").trim();
      questionsSummary.push(snippet.length > 105 ? snippet.slice(0, 105) + "..." : snippet);
    } else if (isA) {
      aCount++;
      pill.textContent = `Answer ${aCount}`;
      who.textContent = msg.role.includes("Artifact") ? `${data.platform} Artifact` : data.platform;
    } else {
      pill.textContent = msg.role;
      who.textContent = data.platform;
    }

    left.append(pill, who);
    bar.appendChild(left);

    const c = document.createElement("div");
    c.className = "content";
    c.innerHTML = tightenLists(msg.html);
    w.append(bar, c);
    box.appendChild(w);
  }

  if (questionsSummary.length >= 2) {
    tocBox.style.display = "block";
    questionsSummary.forEach((q) => {
      const li = document.createElement("li");
      li.textContent = q;
      tocList.appendChild(li);
    });
  }

  [`Platform: ${data.platform}`, `Questions: ${qCount}`, `Answers: ${aCount}`, `Exported: ${new Date(data.exportedAt).toLocaleString()}`].forEach((t) => {
    const s = document.createElement("span");
    s.className = "stat-pill";
    s.textContent = t;
    statsEl.appendChild(s);
  });

  const themeSel = document.getElementById("themeSel");
  const sizeSel = document.getElementById("sizeSel");
  function applyPrefs() {
    document.body.className = [
      themeSel.value,
      sizeSel.value,
      document.getElementById("showQChk").checked ? "" : "hide-questions",
      document.getElementById("showTocChk").checked ? "" : "hide-toc"
    ].filter(Boolean).join(" ");
  }

  themeSel.addEventListener("change", applyPrefs);
  sizeSel.addEventListener("change", applyPrefs);
  document.getElementById("showQChk").addEventListener("change", applyPrefs);
  document.getElementById("showTocChk").addEventListener("change", applyPrefs);
  document.getElementById("printBtn").addEventListener("click", () => {
    document.title = (titleEl.textContent.trim() || data.title) + " - Q&A PDF";
    window.print();
  });

  document.getElementById("copyBtn").addEventListener("click", async (e) => {
    await navigator.clipboard.writeText(toMarkdown(data, titleEl.textContent.trim()));
    const b = e.target; b.textContent = "Copied!"; setTimeout(() => (b.textContent = "Copy Text"), 1400);
  });

  document.getElementById("downloadMdBtn").addEventListener("click", () => {
    const t = titleEl.textContent.trim() || data.title;
    const blob = new Blob([toMarkdown(data, t)], { type: "text/markdown;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = t.replace(/[^a-z0-9-_]+/gi, "_").slice(0, 60) + ".md";
    a.click();
    URL.revokeObjectURL(url);
  });

  await waitForImages(box);
  if (aCount > 0 || qCount === 0) setTimeout(() => window.print(), 250);
});
EOF

if command -v zip >/dev/null 2>&1; then
  rm -f "$ZIP" && zip -r "$ZIP" "$DIR" >/dev/null && echo "Updated ZIP: $ZIP"
elif command -v powershell.exe >/dev/null 2>&1; then
  powershell.exe -NoProfile -Command "Compress-Archive -Path '$DIR' -DestinationPath '$ZIP' -Force" && echo "Updated ZIP: $ZIP"
fi

echo "SUCCESS! UI Upgrade Complete."
