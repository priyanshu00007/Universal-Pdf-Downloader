#!/usr/bin/env bash
set -e

DIR="universal-ai-chat-pdf"
ZIP="universal-ai-chat-pdf.zip"
rm -rf "$DIR"
mkdir -p "$DIR"

cat << 'EOF' > "$DIR/manifest.json"
{
  "manifest_version": 3,
  "name": "Universal AI Chat to PDF",
  "version": "2.1.0",
  "description": "Fast Q&A PDF & Markdown exporter for ChatGPT, Claude, Gemini, DeepSeek, Qwen, Grok, Perplexity, Copilot, and any site.",
  "permissions": ["activeTab", "scripting", "storage", "unlimitedStorage"],
  "background": { "service_worker": "background.js" },
  "action": { "default_popup": "popup.html", "default_title": "Export AI Chat to PDF" },
  "content_scripts": [
    {
      "matches": [
        "https://chatgpt.com/*", "https://chat.openai.com/*",
        "https://claude.ai/*",
        "https://gemini.google.com/*", "https://aistudio.google.com/*",
        "https://chat.deepseek.com/*",
        "https://chat.qwen.ai/*", "https://www.qianwen.com/*",
        "https://grok.com/*",
        "https://www.perplexity.ai/*", "https://perplexity.ai/*",
        "https://chat.mistral.ai/*",
        "https://copilot.microsoft.com/*", "https://copilot.com/*",
        "https://poe.com/*",
        "https://www.kimi.com/*", "https://kimi.com/*", "https://www.kimi.ai/*",
        "https://www.meta.ai/*", "https://meta.ai/*",
        "https://huggingface.co/chat/*",
        "https://arena.ai/*", "https://lmarena.ai/*",
        "https://duck.ai/*", "https://chat.z.ai/*"
      ],
      "js": ["adapters.js", "content.js"],
      "run_at": "document_idle"
    }
  ]
}
EOF

cat << 'EOF' > "$DIR/background.js"
chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg) return;
  if (msg.type === "OPEN_PRINT_VIEW") {
    chrome.tabs.create({ url: chrome.runtime.getURL("print.html") });
    sendResponse({ ok: true });
  } else if (msg.type === "REFRESH_AND_EXPORT" && msg.tabId) {
    const tabId = msg.tabId;
    const onUpdated = (id, info) => {
      if (id === tabId && info.status === "complete") {
        chrome.tabs.onUpdated.removeListener(onUpdated);
        setTimeout(async () => {
          try {
            await chrome.scripting.executeScript({ target: { tabId }, files: ["adapters.js", "content.js"] });
            chrome.tabs.sendMessage(tabId, { type: "WAIT_AND_EXPORT" });
          } catch (_) {}
        }, 400);
      }
    };
    chrome.tabs.onUpdated.addListener(onUpdated);
    chrome.tabs.reload(tabId);
    sendResponse({ ok: true });
  }
});
EOF

cat << 'EOF' > "$DIR/adapters.js"
(function () {
  function detectPlatform(h, href = location.href) {
    if (h.includes("chatgpt.com") || h.includes("chat.openai.com")) return "ChatGPT";
    if (h.includes("claude.ai")) return "Claude";
    if (h.includes("gemini.google.com")) return "Gemini";
    if (h.includes("aistudio.google.com")) return "Google AI Studio";
    if (h.includes("deepseek.com")) return "DeepSeek";
    if (h.includes("qwen.ai") || h.includes("qianwen.com")) return "Qwen";
    if (h.includes("grok.com")) return "Grok";
    if (h.includes("perplexity.ai")) return "Perplexity";
    if (h.includes("mistral.ai")) return "Mistral";
    if (h.includes("copilot.microsoft.com") || h.includes("copilot.com")) return "Copilot";
    if (h.includes("poe.com")) return "Poe";
    if (h.includes("kimi.com") || h.includes("kimi.ai")) return "Kimi";
    if (h.includes("meta.ai")) return "Meta AI";
    if (href.includes("huggingface.co/chat")) return "HuggingChat";
    if (h.includes("arena.ai") || h.includes("lmarena.ai")) return "Arena AI";
    if (h.includes("chat.z.ai")) return "Z.ai";
    if (h.includes("duck.ai")) return "Duck.ai";
    return "Universal";
  }

  const dedupe = (els) => els.filter((el) => !els.some((o) => o !== el && o.contains(el)));
  const cleanText = (el) => (el.textContent || "").replace(/[ \t]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  function queryFastOrDeep(root, selector) {
    const light = Array.from(root.querySelectorAll(selector));
    if (light.length > 0) return light;
    const out = [], seen = new Set();
    function walk(node) {
      if (!node || !node.querySelectorAll) return;
      node.querySelectorAll(selector).forEach((el) => { if (!seen.has(el)) { seen.add(el); out.push(el); } });
      node.querySelectorAll("*").forEach((el) => { if (el.shadowRoot) walk(el.shadowRoot); });
    }
    walk(root);
    return out;
  }

  function escHtml(s) {
    return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  function mdToHtml(md) {
    const blocks = [];
    let src = escHtml(md).replace(/```([\w-]*)\n([\s\S]*?)```/g, (_, lang, code) => {
      blocks.push(`<pre><code>${code.trimEnd()}</code></pre>`);
      return `@@BLOCK${blocks.length - 1}@@`;
    });
    src = src.replace(/(^\|.+\|\n\|[-:| ]+\|\n(?:\|.+\|\n?)*)/gm, (tbl) => {
      const rows = tbl.trim().split("\n").filter((r) => !/^\|[\s\-:|]+\|$/.test(r));
      if (rows.length < 1) return tbl;
      const toCells = (r, tag) => "<tr>" + r.slice(1, -1).split("|").map((c) => `<${tag}>${c.trim()}</${tag}>`).join("") + "</tr>";
      blocks.push(`<table><thead>${toCells(rows[0], "th")}</thead>${rows.length > 1 ? `<tbody>${rows.slice(1).map((r) => toCells(r, "td")).join("")}</tbody>` : ""}</table>`);
      return `@@BLOCK${blocks.length - 1}@@`;
    });
    src = src.replace(/(^(?:[-*]|\d+\.) .+)\n{2,}(?=(?:[-*]|\d+\.) )/gm, "$1\n");
    src = src
      .replace(/^### (.+)$/gm, "<h3>$1</h3>").replace(/^## (.+)$/gm, "<h2>$1</h2>").replace(/^# (.+)$/gm, "<h1>$1</h1>")
      .replace(/^&gt; (.+)$/gm, "<blockquote>$1</blockquote>")
      .replace(/\*\*(.+?)\*\*/g, "<strong>$1</strong>").replace(/\*([^*\n]+)\*/g, "<em>$1</em>")
      .replace(/`([^`\n]+)`/g, "<code>$1</code>")
      .replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, '<a href="$2" target="_blank" rel="noopener noreferrer">$1</a>')
      .replace(/^[-*] (.+)$/gm, "<li>$1</li>").replace(/(<li>.*<\/li>\n?)+/g, (m) => `<ul>${m}</ul>`)
      .replace(/\n{2,}/g, "</p><p>").replace(/\n/g, "<br>");
    src = `<p>${src}</p>`.replace(/<p>(<(?:h[1-3]|ul|blockquote)>)/g, "$1").replace(/(<\/(?:h[1-3]|ul|blockquote)>)<\/p>/g, "$1").replace(/<p>(@@BLOCK\d+@@)<\/p>/g, "$1");
    return src.replace(/@@BLOCK(\d+)@@/g, (_, i) => blocks[+i] || "");
  }

  function isActionBtn(btn) {
    if (btn.matches("[data-user-message-bubble]") || btn.querySelector("img,pre,code,p,h1,h2,h3,table,ul,ol")) return false;
    const raw = (btn.textContent || "").trim();
    if (raw.length > 35) return false;
    const lbl = ((btn.getAttribute("aria-label") || "") + " " + (btn.getAttribute("data-testid") || "") + " " + raw).toLowerCase();
    if (/^(copy|copy code|good response|bad response|read aloud|regenerate|share|edit|retry|listen|thumbs|more options|show thinking|hide thinking|thought for)/.test(raw.toLowerCase())) return true;
    if (/copy-turn|action-bar|thumb|regenerate|read-aloud|feedback/.test(lbl)) return true;
    return raw.length === 0 && Boolean(btn.querySelector("svg"));
  }

  async function toDataUrlFast(url) {
    if (!url) return null;
    if (url.startsWith("data:")) return url;
    const ac = new AbortController(), t = setTimeout(() => ac.abort(), 1000);
    try {
      const r = await fetch(url, { credentials: "include", signal: ac.signal });
      clearTimeout(t);
      if (!r.ok) return null;
      const b = await r.blob();
      if (!b || !b.size) return null;
      return await new Promise((res) => {
        const fr = new FileReader();
        fr.onloadend = () => res(fr.result || null);
        fr.onerror = () => res(null);
        fr.readAsDataURL(b);
      });
    } catch (_) { clearTimeout(t); return null; }
  }

  function imgCanvasUrl(img) {
    try {
      if (!img.complete || !img.naturalWidth) return null;
      const c = document.createElement("canvas");
      c.width = img.naturalWidth; c.height = img.naturalHeight;
      c.getContext("2d").drawImage(img, 0, 0);
      return c.toDataURL("image/png");
    } catch (_) { return null; }
  }

  function isLight(v) {
    if (!v) return false;
    const s = v.trim().toLowerCase();
    if (s === "#fff" || s === "#ffffff" || s === "white") return true;
    const m = s.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/);
    return m ? (+m[1] > 215 && +m[2] > 215 && +m[3] > 215) : false;
  }

  async function cleanNode(liveEl) {
    const srcRoot = liveEl.shadowRoot || liveEl;
    // Skip measuring icons inside action buttons to prevent forced reflows
    const mediaList = Array.from(srcRoot.querySelectorAll("img, canvas, svg")).filter((el) => {
      const b = el.closest("button,[role='button']");
      return !b || !isActionBtn(b);
    });

    // Pass 1: Read all geometry & styles BEFORE any DOM writes (zero layout thrashing!)
    const rects = mediaList.map((el) => el.getBoundingClientRect());
    const colors = mediaList.map((el) => (el.tagName.toLowerCase() === "svg" ? getComputedStyle(el).color : ""));

    // Pass 2: Write data-aicpdf attributes in one batch
    const mediaInfo = new Map();
    mediaList.forEach((el, i) => {
      const id = "m" + i;
      el.setAttribute("data-aicpdf", id);
      const r = rects[i];
      const tag = el.tagName.toLowerCase();
      if (tag === "canvas") {
        let d = null;
        try { if (el.width > 0 && el.height > 0) d = el.toDataURL("image/png"); } catch (_) {}
        mediaInfo.set(id, { type: "canvas", d });
      } else if (tag === "svg") {
        mediaInfo.set(id, { type: "svg", w: r.width, h: r.height, color: colors[i], math: Boolean(el.closest(".katex,.MathJax")), shapes: el.querySelectorAll("path,rect,circle,polygon,polyline,line,text").length });
      } else {
        mediaInfo.set(id, { type: "img", w: r.width, h: r.height, src: el.currentSrc || el.getAttribute("src") || "", fb: imgCanvasUrl(el) });
      }
    });

    const clone = document.createElement("div");
    if (liveEl.shadowRoot) Array.from(liveEl.shadowRoot.childNodes).forEach((ch) => clone.appendChild(ch.cloneNode(true)));
    else clone.appendChild(liveEl.cloneNode(true));
    mediaList.forEach((e) => e.removeAttribute("data-aicpdf"));

    clone.querySelectorAll("script,style,noscript,iframe,textarea,input,[data-testid='action-bar-copy'],[data-testid='copy-turn-action-button'],.sr-only").forEach((n) => n.remove());
    clone.querySelectorAll("button,[role='button']").forEach((btn) => {
      if (isActionBtn(btn)) btn.remove();
      else {
        const div = document.createElement("div");
        while (btn.firstChild) div.appendChild(btn.firstChild);
        btn.replaceWith(div);
      }
    });

    await Promise.all(Array.from(clone.querySelectorAll("[data-aicpdf]")).map(async (n) => {
      const info = mediaInfo.get(n.getAttribute("data-aicpdf"));
      n.removeAttribute("data-aicpdf");
      if (!info) return;
      if (info.type === "canvas") {
        if (info.d) { const img = document.createElement("img"); img.src = info.d; n.replaceWith(img); } else n.remove();
      } else if (info.type === "svg") {
        if ((!info.math && (info.w <= 32 || info.h <= 32 || info.shapes < 3)) || info.w < 2 || info.h < 2) { n.remove(); return; }
        n.setAttribute("width", Math.round(info.w)); n.setAttribute("height", Math.round(info.h));
        n.style.maxWidth = "100%"; n.style.height = "auto";
        if (isLight(info.color)) n.style.color = "#111827";
        n.querySelectorAll("*").forEach((s) => {
          if (isLight(s.getAttribute("fill"))) s.setAttribute("fill", "#111827");
          if (isLight(s.getAttribute("stroke"))) s.setAttribute("stroke", "#111827");
        });
      } else {
        if (info.w > 0 && info.w <= 32 && info.h > 0 && info.h <= 32) { n.remove(); return; }
        n.removeAttribute("srcset"); n.removeAttribute("loading"); n.style.height = "auto";
        let abs = info.src;
        try { if (abs) abs = new URL(abs, location.href).href; } catch (_) {}
        const needsFetch = abs && (abs.startsWith("blob:") || abs.startsWith(location.origin));
        if (info.fb) n.src = info.fb;
        else if (needsFetch) {
          const d = await toDataUrlFast(abs);
          if (d) n.src = d; else if (!abs.startsWith("blob:")) n.src = abs; else n.remove();
        } else if (abs) n.src = abs;
        else n.remove();
      }
    }));

    // Fast targeted attribute/style cleanup (avoids walking thousands of empty wrappers)
    clone.querySelectorAll("[style]").forEach((n) => {
      const tag = (n.tagName || "").toLowerCase();
      if (tag === "img" || tag === "svg" || n.closest("svg") || n.closest(".katex")) return;
      if (n.style.display === "none" || n.style.visibility === "hidden") { n.remove(); return; }
      n.style.height = ""; n.style.minHeight = ""; n.style.maxHeight = "";
      n.style.paddingBottom = ""; n.style.color = ""; n.style.backgroundColor = ""; n.style.position = "";
    });
    clone.querySelectorAll("[href^='javascript:' i],[src^='javascript:' i]").forEach((n) => {
      n.removeAttribute("href"); n.removeAttribute("src");
    });
    clone.querySelectorAll("[onclick],[onload],[onerror],[onmouseover]").forEach((n) => {
      for (const a of Array.from(n.attributes)) if (a.name.toLowerCase().startsWith("on")) n.removeAttribute(a.name);
    });
    return clone;
  }

  async function buildMsg(role, el) {
    if (!el) return null;
    const c = await cleanNode(el);
    const t = cleanText(c);
    if (!t && !c.querySelector("img,svg")) return null;
    return { role, html: c.innerHTML, text: t };
  }

  async function buildParallel(items) {
    return (await Promise.all(items.map(([role, el]) => buildMsg(role, el)))).filter(Boolean);
  }

  function isNoise(el) {
    if (!el || el.matches("header,nav,footer,aside,form") || el.querySelector("textarea,[contenteditable='true']")) return true;
    const t = cleanText(el);
    if (!t && !el.querySelector("img,svg,canvas")) return true;
    return /^(chatgpt|claude|gemini|deepseek|qwen|grok|copilot|mistral) can make mistakes/i.test(t);
  }

  async function byUserAnchors(userNodes, userSel) {
    if (!userNodes.length) return [];
    let listEl = null;
    if (userNodes.length >= 2) {
      let p = userNodes[0].parentElement;
      while (p && p !== document.body && p !== document.documentElement) {
        if (p.contains(userNodes[1])) {
          const kids = Array.from(p.children);
          const c0 = kids.find((k) => k.contains(userNodes[0]));
          const c1 = kids.find((k) => k.contains(userNodes[1]));
          if (c0 && c1 && c0 !== c1) { listEl = p; break; }
        }
        p = p.parentElement;
      }
    } else {
      let cur = userNodes[0].parentElement;
      while (cur && cur.parentElement && cur.parentElement !== document.body) {
        const p = cur.parentElement;
        if (Array.from(p.children).filter((k) => !isNoise(k)).length >= 2) { listEl = p; break; }
        cur = p;
      }
    }
    if (!listEl) return [];
    const pairs = [];
    for (const row of Array.from(listEl.children)) {
      if (isNoise(row)) continue;
      const uIn = row.matches(userSel) ? row : row.querySelector(userSel);
      if (uIn) {
        pairs.push(["User", uIn]);
        if (uIn !== row) {
          const rc = row.cloneNode(true);
          rc.querySelectorAll(userSel).forEach((x) => x.remove());
          if (cleanText(rc).length > 8 || rc.querySelector("img,svg,canvas")) pairs.push(["Assistant", rc]);
        }
      } else pairs.push(["Assistant", row]);
    }
    return buildParallel(pairs);
  }

  async function fetchChatGPTApi() {
    const m = location.pathname.match(/\/c\/([0-9a-f-]{36})/i);
    if (!m) return null;
    try {
      const sr = await fetch("/api/auth/session", { credentials: "include" });
      if (!sr.ok) return null;
      const token = (await sr.json())?.accessToken;
      if (!token) return null;
      const cr = await fetch(`/backend-api/conversation/${m[1]}`, { credentials: "include", headers: { Authorization: `Bearer ${token}` } });
      if (!cr.ok) return null;
      const chat = await cr.json();
      if (!chat?.mapping || !chat?.current_node) return null;
      const path = [];
      for (let id = chat.current_node; id; id = chat.mapping[id]?.parent) path.push(id);
      path.reverse();
      const msgs = [];
      for (const id of path) {
        const msg = chat.mapping[id]?.message;
        const role = msg?.author?.role;
        if (role !== "user" && role !== "assistant") continue;
        if (msg?.metadata?.is_visually_hidden_from_conversation) continue;
        const text = (msg.content?.parts ?? []).filter((p) => typeof p === "string").join("\n\n").trim();
        if (text) msgs.push({ role: role === "user" ? "User" : "Assistant", html: mdToHtml(text), text });
      }
      return msgs.length ? msgs : null;
    } catch (_) { return null; }
  }

  async function chatGPT(root = document) {
    const turns = dedupe(Array.from(root.querySelectorAll('article[data-testid^="conversation-turn-"],section[data-testid^="conversation-turn-"],[data-testid^="conversation-turn-"],[data-turn],main article')));
    if (turns.length) {
      const pairs = turns.map((tr, i) => {
        const attr = (tr.getAttribute("data-turn") || "").toLowerCase();
        const sr = (tr.querySelector("h5,h6,.sr-only")?.textContent || "").toLowerCase();
        const isU = attr === "user" || sr.includes("you said") || Boolean(tr.querySelector('[data-message-author-role="user"],[data-message-role="user"],[data-user-message-bubble]'));
        const isA = attr === "assistant" || sr.includes("chatgpt said") || Boolean(tr.querySelector('[data-message-author-role="assistant"],[data-message-role="assistant"],.markdown,.prose'));
        return [isU && !isA ? "User" : isA && !isU ? "Assistant" : (isU ? "User" : i % 2 === 0 ? "User" : "Assistant"), tr];
      });
      const out = await buildParallel(pairs);
      if (out.some((m) => m.role === "Assistant")) return out;
    }
    const roles = dedupe(Array.from(root.querySelectorAll("[data-message-author-role],[data-message-role],[data-chatgpt-search-unit-key]")));
    if (roles.length) {
      const pairs = [];
      for (const n of roles) {
        const k = n.getAttribute("data-chatgpt-search-unit-key") || "";
        const r = (n.getAttribute("data-message-author-role") || n.getAttribute("data-message-role") || (k.endsWith(":user") ? "user" : k.endsWith(":assistant") ? "assistant" : "")).toLowerCase();
        if (r !== "system" && r !== "tool") pairs.push([r === "user" ? "User" : "Assistant", n]);
      }
      const out = await buildParallel(pairs);
      if (out.some((m) => m.role === "Assistant")) return out;
    }
    const userSel = '[data-message-author-role="user"],[data-message-role="user"],[data-user-message-bubble]';
    const userNodes = dedupe(Array.from(root.querySelectorAll(userSel)));
    if (userNodes.length) {
      const anchored = await byUserAnchors(userNodes, userSel);
      if (anchored.some((m) => m.role === "Assistant")) return anchored;
    }
    if (root === document) { const apiMsgs = await fetchChatGPTApi(); if (apiMsgs) return apiMsgs; }
    return [];
  }

  async function fetchClaudeApi() {
    const convMatch = location.pathname.match(/\/chat\/([0-9a-f-]{36})/i);
    if (!convMatch) return null;
    const convId = convMatch[1], orgIds = [];
    const ck = document.cookie.match(/(?:^|;\s*)lastActiveOrg=([^;]+)/);
    if (ck && ck[1]) orgIds.push(decodeURIComponent(ck[1]));
    try {
      const r = await fetch("/api/organizations", { credentials: "include" });
      if (r.ok) { const orgs = await r.json(); if (Array.isArray(orgs)) orgs.forEach((o) => { if (o?.uuid && !orgIds.includes(o.uuid)) orgIds.push(o.uuid); }); }
    } catch (_) {}

    for (const orgId of orgIds) {
      try {
        const res = await fetch(`/api/organizations/${orgId}/chat_conversations/${convId}?tree=True&rendering_mode=messages&render_all_tools=true`, { credentials: "include" });
        if (!res.ok) continue;
        const data = await res.json();
        const allMsgs = Array.isArray(data?.chat_messages) ? data.chat_messages : [];
        if (!allMsgs.length) continue;

        let ordered = allMsgs;
        if (data.current_leaf_message_uuid) {
          const byId = new Map(allMsgs.map((m) => [m.uuid, m]));
          const branch = [], seen = new Set();
          let curId = data.current_leaf_message_uuid;
          while (curId && byId.has(curId) && !seen.has(curId)) {
            seen.add(curId);
            const node = byId.get(curId);
            branch.push(node);
            curId = node.parent_message_uuid;
          }
          if (branch.length) ordered = branch.reverse();
        }

        const out = [];
        for (const msg of ordered) {
          const s = (msg.sender || "").toLowerCase();
          if (s !== "human" && s !== "assistant") continue;
          const role = s === "human" ? "User" : "Assistant";
          const chunks = [];
          if (Array.isArray(msg.attachments) && msg.attachments.length) {
            chunks.push(msg.attachments.map((a) => `*[Attachment: ${a.file_name || "file"}]*`).join(" "));
          }
          if (Array.isArray(msg.content) && msg.content.length) {
            for (const b of msg.content) {
              if (!b) continue;
              if (b.type === "text" && b.text) chunks.push(b.text);
              else if (b.type === "tool_use" && b.input) {
                const code = b.input.content || b.input.code || b.input.new_str || "";
                if (code) {
                  const title = b.input.title || b.input.file_path || b.input.id || "Artifact";
                  const lang = b.input.language || (b.input.type?.includes("html") ? "html" : "");
                  chunks.push(`### Artifact: ${title}\n\`\`\`${lang}\n${code}\n\`\`\``);
                }
              }
            }
          } else if (msg.text) chunks.push(msg.text);
          const combined = chunks.join("\n\n").trim();
          if (combined) out.push({ role, html: mdToHtml(combined), text: combined });
        }
        if (out.length) return { title: data.name || document.title, messages: out };
      } catch (_) {}
    }
    return null;
  }

  async function claude(root = document) {
    if (root === document) {
      const apiRes = await fetchClaudeApi();
      if (apiRes && apiRes.messages.length) return apiRes;
    }
    const collect = new Map();
    const grab = async () => {
      const pairs = [];
      for (const t of Array.from(root.querySelectorAll("div[data-test-render-count]"))) {
        if (isNoise(t)) continue;
        const u = t.querySelector('[data-testid="user-message"]');
        if (u) {
          pairs.push(["User", u]);
          const rc = t.cloneNode(true); rc.querySelectorAll('[data-testid="user-message"]').forEach((x) => x.remove());
          if (cleanText(rc).length > 5) pairs.push(["Assistant", rc]);
        } else pairs.push(["Assistant", t]);
      }
      for (const m of await buildParallel(pairs)) {
        const k = `${m.role}:${m.text.slice(0, 90)}`;
        if (!collect.has(k)) collect.set(k, m);
      }
    };
    const firstTurn = root.querySelector('div[data-test-render-count],[data-testid="user-message"]');
    let sc = firstTurn ? firstTurn.parentElement : null;
    while (sc && sc !== document.documentElement) {
      if (/auto|scroll/.test(getComputedStyle(sc).overflowY) && sc.scrollHeight > sc.clientHeight + 80) break;
      sc = sc.parentElement;
    }
    if (sc && sc !== document.documentElement) {
      const orig = sc.scrollTop, step = Math.max(450, Math.floor(sc.clientHeight * 0.85));
      sc.scrollTop = 0; await sleep(180); await grab();
      for (let i = 0; i < 30; i++) {
        const prev = sc.scrollTop; sc.scrollTop = prev + step; await sleep(140); await grab();
        if (sc.scrollTop === prev || sc.scrollTop + sc.clientHeight >= sc.scrollHeight - 10) break;
      }
      sc.scrollTop = orig;
    } else await grab();
    const scrolled = Array.from(collect.values());
    if (scrolled.some((m) => m.role === "Assistant")) return { messages: scrolled };

    const userSel = '[data-testid="user-message"]';
    const uNodes = dedupe(Array.from(root.querySelectorAll(userSel)));
    if (uNodes.length) {
      const anchored = await byUserAnchors(uNodes, userSel);
      if (anchored.some((m) => m.role === "Assistant")) return { messages: anchored };
    }
    const matched = dedupe(Array.from(root.querySelectorAll('[data-testid="user-message"],.font-claude-response,.font-claude-message,.standard-markdown,.progressive-markdown')));
    return { messages: await buildParallel(matched.map((n) => [n.matches(userSel) ? "User" : "Assistant", n])) };
  }

  async function gemini(root = document) {
    // Pick concise inner query & markdown response nodes to avoid cloning Angular menu/thinking overhead
    const pairsEl = dedupe(queryFastOrDeep(root, ".conversation-container"));
    if (pairsEl.length) {
      const pairs = [];
      for (const p of pairsEl) {
        const u = p.querySelector("user-query .query-text,user-query-content,user-query,[data-test-id='user-query'],.query-text");
        const a = p.querySelector("model-response message-content .markdown,model-response message-content,model-response .model-response-text,model-response,response-container,[data-test-id='model-response']");
        if (u) pairs.push(["User", u]);
        if (a) pairs.push(["Assistant", a]);
      }
      const out = await buildParallel(pairs);
      if (out.length) return out;
    }
    const nodes = dedupe(queryFastOrDeep(root, 'user-query,user-query-content,section[data-test-id="user-query"],[data-test-id="user-query"],model-response,response-container,section[data-test-id="model-response"],[data-test-id="model-response"]'));
    if (nodes.length) {
      const out = await buildParallel(nodes.map((n) => {
        const isU = n.tagName.toLowerCase().startsWith("user-query") || n.matches('[data-test-id="user-query"]');
        const target = isU
          ? (n.querySelector(".query-text,user-query-content") || n)
          : (n.querySelector("message-content .markdown,message-content,.model-response-text") || n);
        return [isU ? "User" : "Assistant", target];
      }));
      return out.filter((m) => !/^gemini can make mistakes/i.test(m.text));
    }
    const arts = dedupe(queryFastOrDeep(root, "main.chat-app article,#chat-history article,main article"));
    return buildParallel(arts.map((a, i) => [i % 2 === 0 ? "User" : "Assistant", a]));
  }

  async function deepseek(root = document) {
    const mds = Array.from(root.querySelectorAll(".ds-markdown"));
    if (!mds.length) return [];
    let box = null;
    if (mds.length >= 2) {
      let p = mds[0].parentElement;
      while (p && p !== document.body) { if (p.contains(mds[1])) { box = p; break; } p = p.parentElement; }
    } else {
      let p = mds[0].parentElement;
      for (let i = 0; i < 4 && p && p.parentElement && !p.parentElement.querySelector("textarea"); i++) p = p.parentElement;
      box = p;
    }
    if (box) {
      const pairs = Array.from(box.children).filter((x) => !x.querySelector("textarea")).map((ch) => {
        const md = ch.querySelector(".ds-markdown");
        return [md ? "Assistant" : "User", md || ch];
      });
      const out = await buildParallel(pairs);
      if (out.length) return out;
    }
    return buildParallel(mds.map((md) => ["Assistant", md]));
  }

  async function qwen(root = document) {
    const userSel = '.user-message-content, [data-role="user"], [class*="user-message"]';
    const asstSel = '.qwen-markdown, .markdown-body, .markdown, [data-role="assistant"], [class*="assistant-message"]';
    const nodes = dedupe(Array.from(root.querySelectorAll(`${userSel}, ${asstSel}`)));
    if (nodes.length) {
      const out = await buildParallel(nodes.map((n) => [n.matches(userSel) ? "User" : "Assistant", n]));
      if (out.some((m) => m.role === "Assistant")) return out;
    }
    const uNodes = dedupe(Array.from(root.querySelectorAll(userSel)));
    if (uNodes.length) {
      const anchored = await byUserAnchors(uNodes, userSel);
      if (anchored.some((m) => m.role === "Assistant")) return anchored;
    }
    return [];
  }

  async function perplexity(root = document) {
    const nodes = dedupe(Array.from(root.querySelectorAll('h1,[data-testid="user-query"],.prose.text-pretty,[class*="prose"][class*="prose-invert"],[data-testid="answer"]')));
    return nodes.length ? buildParallel(nodes.map((n) => [n.matches('h1,[data-testid="user-query"]') ? "User" : "Assistant", n])) : [];
  }

  async function grok(root = document) {
    const uSel = '[data-testid*="user"], [class*="user-message"]';
    const aSel = '[data-testid*="assistant"], .prose, .markdown, [class*="assistant-message"]';
    const nodes = dedupe(Array.from(root.querySelectorAll(`${uSel}, ${aSel}`)));
    if (nodes.length >= 2) {
      const out = await buildParallel(nodes.map((n) => [n.matches(uSel) ? "User" : "Assistant", n]));
      if (out.some((m) => m.role === "Assistant")) return out;
    }
    const bubbles = dedupe(Array.from(root.querySelectorAll('.message-bubble, [data-testid="message-container"]')));
    return bubbles.length >= 2 ? buildParallel(bubbles.map((b, i) => [b.querySelector('.prose,.markdown') || i % 2 === 1 ? "Assistant" : "User", b])) : [];
  }

  async function copilot(root = document) {
    const uSel = '[data-content="user-message"], [data-testid="user-message"], [data-author="user"]';
    const aSel = '[data-content="ai-message"], [data-testid="ai-message"], [data-author="bot"], .ac-textBlock';
    const nodes = dedupe(Array.from(root.querySelectorAll(`${uSel}, ${aSel}`)));
    return nodes.length ? buildParallel(nodes.map((n) => [n.matches(uSel) ? "User" : "Assistant", n])) : [];
  }

  async function generic(rootEl = null) {
    const scope = rootEl || document;
    for (const sel of ["[data-message-author-role],[data-message-role]", "[data-role='user'],[data-role='assistant']", "ms-chat-turn", "[class*='ChatMessage_messageWrapper'],[class*='chat-message']", "main article", "[role='article']", ".markdown-body,.markdown,.prose"]) {
      const found = dedupe(Array.from(scope.querySelectorAll(sel)));
      if (found.length >= 2) {
        const out = await buildParallel(found.map((n, i) => {
          const ra = (n.getAttribute("data-message-author-role") || n.getAttribute("data-message-role") || n.getAttribute("data-role") || "").toLowerCase();
          const cl = (n.className || "").toString().toLowerCase();
          const role = (ra.includes("user") || ra.includes("human") || cl.includes("user")) ? "User" : (ra.includes("assistant") || ra.includes("bot") || ra.includes("model") || cl.includes("bot") || cl.includes("assistant")) ? "Assistant" : (i % 2 === 0 ? "User" : "Assistant");
          return [role, n];
        }));
        if (out.length) return out;
      }
    }
    const root = rootEl || document.querySelector("main,[role='main'],article") || document.body;
    const single = await buildMsg(rootEl ? "Selected Chat Area" : "Extracted Conversation", root);
    return single ? [single] : [];
  }

  async function extractChat(root = document) {
    const p = detectPlatform(location.hostname);
    let messages = [], customTitle = null;
    if (p === "ChatGPT") messages = await chatGPT(root);
    else if (p === "Claude") { const cr = await claude(root); messages = cr.messages || []; customTitle = cr.title || null; }
    else if (p === "Gemini") messages = await gemini(root);
    else if (p === "DeepSeek") messages = await deepseek(root);
    else if (p === "Qwen") messages = await qwen(root);
    else if (p === "Perplexity") messages = await perplexity(root);
    else if (p === "Grok") messages = await grok(root);
    else if (p === "Copilot") messages = await copilot(root);
    if (!messages.length) messages = await generic(root === document ? null : root);
    return { title: customTitle || document.title || `${p} Chat`, url: location.href, platform: p, exportedAt: new Date().toISOString(), messages };
  }

  async function extractFromElement(el) {
    const data = await extractChat(el);
    data.platform = data.platform + " (Selected)";
    return data;
  }

  window.AIChatPDFAdapters = { detectPlatform, extractChat, extractFromElement };
})();
EOF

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

cat << 'EOF' > "$DIR/popup.js"
const badge = document.getElementById("platformBadge");
const statusEl = document.getElementById("status");
const exportBtn = document.getElementById("exportBtn");
const refreshBtn = document.getElementById("refreshBtn");
const pickerBtn = document.getElementById("pickerBtn");

function labelFor(url) {
  if (!url) return "Unknown Page";
  if (url.includes("chatgpt.com") || url.includes("chat.openai.com")) return "ChatGPT Detected";
  if (url.includes("claude.ai")) return "Claude Detected";
  if (url.includes("gemini.google.com")) return "Gemini Detected";
  if (url.includes("aistudio.google.com")) return "Google AI Studio Detected";
  if (url.includes("deepseek.com")) return "DeepSeek Detected";
  if (url.includes("qwen.ai") || url.includes("qianwen.com")) return "Qwen Detected";
  if (url.includes("grok.com")) return "Grok Detected";
  if (url.includes("perplexity.ai")) return "Perplexity Detected";
  if (url.includes("mistral.ai")) return "Mistral Detected";
  if (url.includes("copilot.microsoft.com") || url.includes("copilot.com")) return "Copilot Detected";
  if (url.includes("poe.com")) return "Poe Detected";
  if (url.includes("kimi.com") || url.includes("kimi.ai")) return "Kimi Detected";
  if (url.includes("meta.ai")) return "Meta AI Detected";
  if (url.includes("huggingface.co/chat")) return "HuggingChat Detected";
  if (url.includes("arena.ai") || url.includes("lmarena.ai")) return "Arena AI Detected";
  return "Universal Mode (Any Site)";
}

async function runAction(type) {
  exportBtn.disabled = refreshBtn.disabled = pickerBtn.disabled = true;
  statusEl.textContent = type === "EXPORT_CHAT" ? "Extracting Q&A..." : "Activating picker...";
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (!tab || !tab.url || tab.url.startsWith("chrome://") || tab.url.startsWith("edge://")) {
    statusEl.textContent = "Cannot run on browser system pages.";
    exportBtn.disabled = refreshBtn.disabled = pickerBtn.disabled = false;
    return;
  }
  try {
    await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["adapters.js", "content.js"] });
    chrome.tabs.sendMessage(tab.id, { type }, () => {
      if (chrome.runtime.lastError) {
        statusEl.textContent = "Click 'Refresh Tab & Export' above.";
        exportBtn.disabled = refreshBtn.disabled = pickerBtn.disabled = false;
        return;
      }
      window.close();
    });
  } catch (err) {
    statusEl.textContent = "Error: " + err.message;
    exportBtn.disabled = refreshBtn.disabled = pickerBtn.disabled = false;
  }
}

refreshBtn.addEventListener("click", async () => {
  exportBtn.disabled = refreshBtn.disabled = pickerBtn.disabled = true;
  statusEl.textContent = "Refreshing & exporting...";
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (!tab) return;
  chrome.runtime.sendMessage({ type: "REFRESH_AND_EXPORT", tabId: tab.id }, () => window.close());
});

chrome.tabs.query({ active: true, currentWindow: true }, ([tab]) => {
  badge.textContent = labelFor(tab && tab.url);
});
exportBtn.addEventListener("click", () => runAction("EXPORT_CHAT"));
pickerBtn.addEventListener("click", () => runAction("START_PICKER"));
EOF

cat << 'EOF' > "$DIR/print.html"
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>Exported Q&amp;A Chat - PDF</title>
  <style>
    @page { margin: 14mm; }
    * { box-sizing: border-box; }
    :root { --accent: #2563eb; --asst-accent: #10b981; --user-bg: #f0f7ff; --user-border: #bfdbfe; --asst-bg: #ffffff; --asst-border: #e2e8f0; --font-size: 14.5px; }
    body.theme-indigo { --accent: #4f46e5; --asst-accent: #0ea5e9; --user-bg: #eef2ff; --user-border: #c7d2fe; }
    body.theme-minimal { --accent: #0f172a; --asst-accent: #475569; --user-bg: #f8fafc; --user-border: #cbd5e1; }
    body.size-sm { --font-size: 13px; } body.size-lg { --font-size: 16px; }
    body { margin: 0; font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: #0f172a; background: #e2e8f0; line-height: 1.62; font-size: var(--font-size); -webkit-print-color-adjust: exact; print-color-adjust: exact; }
    .toolbar { position: sticky; top: 0; z-index: 100; display: flex; flex-wrap: wrap; gap: 10px; align-items: center; justify-content: space-between; padding: 10px 22px; background: #0f172a; color: #f8fafc; box-shadow: 0 2px 12px rgba(15,23,42,0.25); font-size: 13px; }
    .toolbar-left { display: flex; align-items: center; gap: 10px; }
    .toolbar-logo { width: 22px; height: 22px; border-radius: 5px; background: linear-gradient(135deg, #3b82f6, #10b981); display: inline-flex; align-items: center; justify-content: center; font-weight: 800; font-size: 10px; }
    .toolbar-controls { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
    .toolbar select { background: #1e293b; color: #f8fafc; border: 1px solid #334155; border-radius: 6px; padding: 6px 8px; font-size: 12px; cursor: pointer; }
    .toggle-lbl { display: inline-flex; align-items: center; gap: 5px; font-size: 12px; color: #cbd5e1; cursor: pointer; }
    .btn { padding: 7px 13px; border-radius: 6px; border: none; font-weight: 600; font-size: 12.5px; cursor: pointer; }
    .btn-primary { background: #2563eb; color: #fff; } .btn-secondary { background: #334155; color: #f8fafc; }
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
    .toc-list { margin: 0; padding-left: 18px; font-size: 12.5px; color: #334155; } .toc-list li { margin: 3px 0; }
    .message { margin-bottom: 12px; padding: 15px 20px; border-radius: 10px; border: 1px solid var(--asst-border); }
    .message.user { background: var(--user-bg); border-color: var(--user-border); border-left: 5px solid var(--accent); margin-top: 18px; }
    .message.assistant { background: var(--asst-bg); border-color: var(--asst-border); border-left: 5px solid var(--asst-accent); margin-bottom: 22px; }
    .role-bar { display: flex; align-items: center; gap: 8px; margin-bottom: 9px; }
    .role-pill { font-size: 10px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.06em; padding: 2.5px 8px; border-radius: 4px; }
    .message.user .role-pill { background: var(--accent); color: #fff; } .message.assistant .role-pill { background: var(--asst-accent); color: #fff; }
    .role-who { font-size: 12px; font-weight: 600; color: #475569; } .message.user .content { font-weight: 500; color: #1e293b; }
    .content > :first-child { margin-top: 0; } .content > :last-child { margin-bottom: 0; }
    .content h1,.content h2,.content h3 { color: #0f172a; margin: 14px 0 6px; line-height: 1.3; }
    .content h1 { font-size: 1.22em; } .content h2 { font-size: 1.1em; } .content h3 { font-size: 1em; }
    .content p { margin: 7px 0; } .content ul,.content ol { margin: 6px 0; padding-left: 22px; } .content li { margin: 3px 0; } .content li p { margin: 2px 0; }
    .content a { color: var(--accent); text-decoration: underline; }
    .content img,.content svg { max-width: 100%; height: auto !important; display: block; margin: 12px 0; border-radius: 8px; border: 1px solid #e2e8f0; break-inside: avoid; }
    .content pre { background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 7px; padding: 12px 14px; overflow-x: auto; white-space: pre-wrap; word-break: break-word; font-family: ui-monospace, Consolas, monospace; font-size: 0.86em; line-height: 1.5; break-inside: avoid; }
    .content code { background: #f1f5f9; padding: 2px 5px; border-radius: 4px; font-family: ui-monospace, Consolas, monospace; font-size: 0.88em; }
    .content pre code { background: transparent; padding: 0; }
    .content table { border-collapse: collapse; width: 100%; margin: 12px 0; font-size: 0.9em; } .content tr { break-inside: avoid; }
    .content th,.content td { border: 1px solid #cbd5e1; padding: 7px 10px; text-align: left; vertical-align: top; }
    .content th { background: #f1f5f9; font-weight: 600; } .content tbody tr:nth-child(even) { background: #f8fafc; }
    .content blockquote { margin: 10px 0; padding: 6px 14px; border-left: 3px solid #94a3b8; color: #475569; background: #f8fafc; border-radius: 0 6px 6px 0; break-inside: avoid; }
    body.hide-questions .message.user { display: none; } body.hide-toc .toc { display: none; }
    @media print { body { background: #fff; } .no-print { display: none !important; } .page { max-width: 100%; margin: 0; padding: 0; box-shadow: none; border-radius: 0; border-top: none; } }
  </style>
</head>
<body>
  <div class="toolbar no-print">
    <div class="toolbar-left"><span class="toolbar-logo">AI</span><strong>Q&amp;A Print Studio</strong></div>
    <div class="toolbar-controls">
      <select id="themeSel"><option value="">Classic (Blue/Green)</option><option value="theme-indigo">Executive Indigo</option><option value="theme-minimal">Minimal Print</option></select>
      <select id="sizeSel"><option value="size-sm">Compact Text</option><option value="" selected>Standard Text</option><option value="size-lg">Large Text</option></select>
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
    <div id="tocBox" class="toc" style="display:none"><div class="toc-title">Questions Overview</div><ol id="tocList" class="toc-list"></ol></div>
    <div id="messagesContainer"></div>
  </div>
  <script src="print.js"></script>
</body>
</html>
EOF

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
    new Promise((res) => setTimeout(res, 1200))
  ]);
}

chrome.storage.local.get("latestChatExport", async ({ latestChatExport: data }) => {
  const titleEl = document.getElementById("docTitle"), statsEl = document.getElementById("docStats"), metaEl = document.getElementById("docMeta");
  const tocBox = document.getElementById("tocBox"), tocList = document.getElementById("tocList"), box = document.getElementById("messagesContainer");
  if (!data || !data.messages || !data.messages.length) { titleEl.textContent = "No exported chat found."; return; }

  document.title = data.title + " - Q&A PDF";
  titleEl.textContent = data.title;
  metaEl.textContent = data.url;

  let qCount = 0, aCount = 0;
  const qSummary = [];

  for (const msg of data.messages) {
    const rl = msg.role.toLowerCase(), isU = rl.includes("user"), isA = rl.includes("assistant");
    const w = document.createElement("div");
    w.className = "message " + (isU ? "user" : "assistant");
    const bar = document.createElement("div"); bar.className = "role-bar";
    const pill = document.createElement("span"); pill.className = "role-pill";
    const who = document.createElement("span"); who.className = "role-who";

    if (isU) {
      qCount++; pill.textContent = `Question ${qCount}`; who.textContent = "You";
      const sn = msg.text.replace(/\s+/g, " ").trim();
      qSummary.push(sn.length > 105 ? sn.slice(0, 105) + "..." : sn);
    } else if (isA) {
      aCount++; pill.textContent = `Answer ${aCount}`; who.textContent = msg.role.includes("Artifact") ? `${data.platform} Artifact` : data.platform;
    } else {
      pill.textContent = msg.role; who.textContent = data.platform;
    }

    bar.append(pill, who);
    const c = document.createElement("div"); c.className = "content"; c.innerHTML = tightenLists(msg.html);
    w.append(bar, c);
    box.appendChild(w);
  }

  if (qSummary.length >= 2) {
    tocBox.style.display = "block";
    qSummary.forEach((q) => { const li = document.createElement("li"); li.textContent = q; tocList.appendChild(li); });
  }

  [`Platform: ${data.platform}`, `Questions: ${qCount}`, `Answers: ${aCount}`, `Exported: ${new Date(data.exportedAt).toLocaleString()}`].forEach((t) => {
    const s = document.createElement("span"); s.className = "stat-pill"; s.textContent = t; statsEl.appendChild(s);
  });

  const themeSel = document.getElementById("themeSel"), sizeSel = document.getElementById("sizeSel");
  function applyPrefs() {
    document.body.className = [themeSel.value, sizeSel.value, document.getElementById("showQChk").checked ? "" : "hide-questions", document.getElementById("showTocChk").checked ? "" : "hide-toc"].filter(Boolean).join(" ");
  }
  themeSel.addEventListener("change", applyPrefs); sizeSel.addEventListener("change", applyPrefs);
  document.getElementById("showQChk").addEventListener("change", applyPrefs);
  document.getElementById("showTocChk").addEventListener("change", applyPrefs);
  document.getElementById("printBtn").addEventListener("click", () => { document.title = (titleEl.textContent.trim() || data.title) + " - Q&A PDF"; window.print(); });
  document.getElementById("copyBtn").addEventListener("click", async (e) => {
    await navigator.clipboard.writeText(toMarkdown(data, titleEl.textContent.trim()));
    const b = e.target; b.textContent = "Copied!"; setTimeout(() => (b.textContent = "Copy Text"), 1400);
  });
  document.getElementById("downloadMdBtn").addEventListener("click", () => {
    const t = titleEl.textContent.trim() || data.title;
    const blob = new Blob([toMarkdown(data, t)], { type: "text/markdown;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a"); a.href = url; a.download = t.replace(/[^a-z0-9-_]+/gi, "_").slice(0, 60) + ".md"; a.click(); URL.revokeObjectURL(url);
  });

  await waitForImages(box);
  if (aCount > 0 || qCount === 0) setTimeout(() => window.print(), 200);
});
EOF

if command -v zip >/dev/null 2>&1; then
  rm -f "$ZIP" && zip -r "$ZIP" "$DIR" >/dev/null && echo "Created ZIP: $ZIP"
elif command -v powershell.exe >/dev/null 2>&1; then
  powershell.exe -NoProfile -Command "Compress-Archive -Path '$DIR' -DestinationPath '$ZIP' -Force" && echo "Created ZIP: $ZIP"
fi

echo "SUCCESS! Version 2.1.0 ready in ./$DIR:"
ls -1 "$DIR"
