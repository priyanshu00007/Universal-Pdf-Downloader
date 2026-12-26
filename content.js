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
