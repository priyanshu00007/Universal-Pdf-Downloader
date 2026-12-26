#!/usr/bin/env bash
set -e

DIR="universal-ai-chat-pdf"
ZIP="universal-ai-chat-pdf.zip"

cat << 'EOF' > "$DIR/adapters.js"
(function () {
  function detectPlatform(h) {
    if (h.includes("chatgpt.com") || h.includes("chat.openai.com")) return "ChatGPT";
    if (h.includes("claude.ai")) return "Claude";
    if (h.includes("gemini.google.com")) return "Gemini";
    if (h.includes("deepseek.com")) return "DeepSeek";
    return "Universal";
  }

  function dedupe(els) {
    return els.filter((el) => !els.some((o) => o !== el && o.contains(el)));
  }

  function cleanText(el) {
    return (el.textContent || "").replace(/[ \t]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  }

  function isActionBtn(btn) {
    if (btn.matches("[data-user-message-bubble]") || btn.querySelector("img, pre, code, p, h1, h2, h3, table, ul, ol")) {
      return false;
    }
    const rawTxt = (btn.textContent || "").trim();
    if (rawTxt.length > 35) return false;
    const label = ((btn.getAttribute("aria-label") || "") + " " + (btn.getAttribute("data-testid") || "") + " " + rawTxt).toLowerCase();
    if (/^(copy|copy code|good response|bad response|read aloud|regenerate|share|edit|retry|listen|thumbs|more options|show thinking|hide thinking|thought for)/.test(rawTxt.toLowerCase())) return true;
    if (/copy-turn|action-bar|thumb|regenerate|read-aloud|feedback/.test(label)) return true;
    return rawTxt.length === 0 && Boolean(btn.querySelector("svg"));
  }

  async function toDataUrl(url) {
    if (!url) return null;
    if (url.startsWith("data:")) return url;
    try { url = new URL(url, location.href).href; } catch (_) {}
    const ac = new AbortController();
    const t = setTimeout(() => ac.abort(), 4500);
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
    const sourceRoot = liveEl.shadowRoot || liveEl;
    const map = new Map();
    let uid = 0;
    const liveMedia = Array.from(sourceRoot.querySelectorAll("img, canvas, svg"));

    for (const el of liveMedia) {
      const id = "m" + uid++;
      el.setAttribute("data-aicpdf", id);
      const r = el.getBoundingClientRect();
      const tag = el.tagName.toLowerCase();
      if (tag === "canvas") {
        let d = null;
        try { if (el.width > 0 && el.height > 0) d = el.toDataURL("image/png"); } catch (_) {}
        map.set(id, { type: "canvas", d });
      } else if (tag === "svg") {
        map.set(id, {
          type: "svg", w: r.width, h: r.height, color: getComputedStyle(el).color,
          math: Boolean(el.closest(".katex, .MathJax")),
          shapes: el.querySelectorAll("path,rect,circle,polygon,polyline,line,text").length
        });
      } else {
        map.set(id, { type: "img", src: el.currentSrc || el.getAttribute("src") || "", fb: imgCanvasUrl(el) });
      }
    }

    const clone = document.createElement("div");
    if (liveEl.shadowRoot) {
      Array.from(liveEl.shadowRoot.childNodes).forEach((ch) => clone.appendChild(ch.cloneNode(true)));
    } else {
      clone.appendChild(liveEl.cloneNode(true));
    }
    liveMedia.forEach((e) => e.removeAttribute("data-aicpdf"));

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
      const info = map.get(n.getAttribute("data-aicpdf"));
      n.removeAttribute("data-aicpdf");
      if (!info) return;
      if (info.type === "canvas") {
        if (info.d) { const img = document.createElement("img"); img.src = info.d; n.replaceWith(img); }
        else n.remove();
      } else if (info.type === "svg") {
        if ((!info.math && (info.w <= 32 || info.h <= 32 || info.shapes < 3)) || info.w < 2 || info.h < 2) { n.remove(); return; }
        n.setAttribute("width", Math.round(info.w));
        n.setAttribute("height", Math.round(info.h));
        n.style.maxWidth = "100%"; n.style.height = "auto";
        if (isLight(info.color)) n.style.color = "#111827";
        n.querySelectorAll("*").forEach((s) => {
          if (isLight(s.getAttribute("fill"))) s.setAttribute("fill", "#111827");
          if (isLight(s.getAttribute("stroke"))) s.setAttribute("stroke", "#111827");
        });
      } else {
        n.removeAttribute("srcset"); n.removeAttribute("loading"); n.style.height = "auto";
        let abs = info.src;
        try { if (abs) abs = new URL(abs, location.href).href; } catch (_) {}
        const d = (await toDataUrl(abs)) || info.fb;
        if (d) n.src = d;
        else if (abs && !abs.startsWith("blob:")) n.src = abs;
        else n.remove();
      }
    }));

    for (const n of [clone, ...clone.querySelectorAll("*")]) {
      if (!n.attributes) continue;
      for (const a of Array.from(n.attributes)) {
        if (a.name.toLowerCase().startsWith("on")) n.removeAttribute(a.name);
        if ((a.name === "href" || a.name === "src") && a.value.trim().toLowerCase().startsWith("javascript:")) n.removeAttribute(a.name);
      }
      const tag = (n.tagName || "").toLowerCase();
      if (tag !== "img" && tag !== "svg" && !n.closest("svg") && !n.closest(".katex") && n.style) {
        if (n.style.display === "none" || n.style.visibility === "hidden") { n.remove(); continue; }
        n.style.height = ""; n.style.minHeight = ""; n.style.maxHeight = "";
        n.style.paddingBottom = ""; n.style.color = ""; n.style.backgroundColor = ""; n.style.position = "";
      }
    }
    return clone;
  }

  async function buildMsg(role, el) {
    if (!el) return null;
    const c = await cleanNode(el);
    const t = cleanText(c);
    if (!t && !c.querySelector("img,svg")) return null;
    return { role, html: c.innerHTML, text: t };
  }

  async function chatGPT(root = document) {
    // 1. Check full conversation turns first (<article data-testid="conversation-turn-...">)
    const turns = dedupe(Array.from(root.querySelectorAll(
      'article[data-testid^="conversation-turn-"], [data-testid^="conversation-turn-"], [data-turn], main article'
    )));
    if (turns.length) {
      const out = [];
      for (let i = 0; i < turns.length; i++) {
        const tr = turns[i];
        const attr = (tr.getAttribute("data-turn") || "").toLowerCase();
        const srTxt = (tr.querySelector("h5,h6,.sr-only")?.textContent || "").toLowerCase();
        const isUser =
          attr === "user" ||
          srTxt.includes("you said") ||
          Boolean(tr.querySelector('[data-message-author-role="user"], [data-message-role="user"], [data-user-message-bubble]'));
        const isAsst =
          attr === "assistant" ||
          srTxt.includes("chatgpt said") ||
          Boolean(tr.querySelector('[data-message-author-role="assistant"], [data-message-role="assistant"], .markdown, .prose'));

        const role = isUser && !isAsst ? "User" : isAsst && !isUser ? "Assistant" : (isUser ? "User" : i % 2 === 0 ? "User" : "Assistant");
        const m = await buildMsg(role, tr);
        if (m) out.push(m);
      }
      if (out.some((m) => m.role === "Assistant")) return out;
    }

    // 2. Check role attributes
    const roles = dedupe(Array.from(root.querySelectorAll("[data-message-author-role],[data-message-role]")));
    if (roles.length) {
      const out = [];
      for (const n of roles) {
        const r = (n.getAttribute("data-message-author-role") || n.getAttribute("data-message-role") || "").toLowerCase();
        if (r === "system" || r === "tool") continue;
        const role = r === "user" ? "User" : "Assistant";
        const m = await buildMsg(role, n);
        if (m) out.push(m);
      }
      if (out.some((m) => m.role === "Assistant")) return out;
    }

    // 3. Collect all user prompt bubbles + assistant markdown/prose blocks in document order
    const blocks = dedupe(Array.from(root.querySelectorAll(
      '[data-message-author-role="user"], [data-message-role="user"], [data-user-message-bubble], .markdown, .prose'
    )));
    if (blocks.length) {
      const out = [];
      for (const b of blocks) {
        const isUser = b.matches('[data-message-author-role="user"], [data-message-role="user"], [data-user-message-bubble]');
        const m = await buildMsg(isUser ? "User" : "Assistant", b);
        if (m) out.push(m);
      }
      if (out.length) return out;
    }

    return [];
  }

  async function claude(root = document) {
    const out = [];
    const renderTurns = Array.from(root.querySelectorAll("div[data-test-render-count]"));
    if (renderTurns.length >= 2) {
      for (const turn of renderTurns) {
        if (turn.querySelector("textarea,[contenteditable='true']")) continue;
        const uEl = turn.querySelector('[data-testid="user-message"]');
        if (uEl) {
          const um = await buildMsg("User", uEl);
          if (um) out.push(um);
          const cloneTurn = turn.cloneNode(true);
          cloneTurn.querySelectorAll('[data-testid="user-message"]').forEach((x) => x.remove());
          if (cleanText(cloneTurn).length > 5) {
            const am = await buildMsg("Assistant", cloneTurn);
            if (am) out.push(am);
          }
        } else {
          const t = cleanText(turn);
          if (t && !/^claude can make mistakes/i.test(t)) {
            const am = await buildMsg("Assistant", turn);
            if (am) out.push(am);
          }
        }
      }
      if (out.some((m) => m.role === "Assistant")) {
        const art = document.querySelector("#markdown-artifact, #wiggle-file-content, #artifacts-component-root-pdf, [data-testid='artifact-view']");
        if (art && cleanText(art).length > 10) {
          const am = await buildMsg("Assistant (Artifact)", art);
          if (am) out.push(am);
        }
        return out;
      }
      out.length = 0;
    }

    const matched = dedupe(Array.from(root.querySelectorAll(
      '[data-testid="user-message"], div.font-claude-response, div.font-claude-message, [data-is-streaming], .standard-markdown, .progressive-markdown'
    )));
    if (matched.some((n) => !n.matches('[data-testid="user-message"]'))) {
      for (const n of matched) {
        const m = await buildMsg(n.matches('[data-testid="user-message"]') ? "User" : "Assistant", n);
        if (m) out.push(m);
      }
      if (out.some((m) => m.role === "Assistant")) return out;
      out.length = 0;
    }

    const users = Array.from(root.querySelectorAll('[data-testid="user-message"]'));
    if (users.length > 0) {
      let listEl = null, cur = users[0].parentElement;
      while (cur && cur !== document.body) {
        const p = cur.parentElement;
        if (!p || p === document.body) break;
        const kids = Array.from(p.children).filter((k) => !k.querySelector("textarea,[contenteditable='true']") && cleanText(k).length > 0);
        if (users.length >= 2) { if (p.contains(users[1]) && kids.length >= users.length) { listEl = p; break; } }
        else if (kids.length >= 2) { listEl = p; break; }
        cur = p;
      }
      if (listEl) {
        for (const row of Array.from(listEl.children)) {
          if (row.querySelector("textarea,[contenteditable='true']")) continue;
          const t = cleanText(row);
          if (!t || /^claude can make mistakes/i.test(t)) continue;
          const uEl = row.querySelector('[data-testid="user-message"]');
          if (uEl) {
            const um = await buildMsg("User", uEl);
            if (um) out.push(um);
            const rest = row.cloneNode(true);
            rest.querySelectorAll('[data-testid="user-message"]').forEach((x) => x.remove());
            if (cleanText(rest).length > 5) {
              const am = await buildMsg("Assistant", rest);
              if (am) out.push(am);
            }
          } else {
            const am = await buildMsg("Assistant", row);
            if (am) out.push(am);
          }
        }
        if (out.some((m) => m.role === "Assistant")) return out;
      }
    }

    for (const n of matched) {
      const m = await buildMsg(n.matches('[data-testid="user-message"]') ? "User" : "Assistant", n);
      if (m) out.push(m);
    }
    return out;
  }

  async function gemini(root = document) {
    const nodes = dedupe(Array.from(root.querySelectorAll(
      'user-query, section[data-test-id="user-query"], [data-test-id="user-query"], model-response, response-container, section[data-test-id="model-response"], [data-test-id="model-response"]'
    )));
    if (nodes.length > 0) {
      const out = [];
      for (const n of nodes) {
        const isU = n.tagName.toLowerCase() === "user-query" || n.matches('[data-test-id="user-query"]');
        const m = await buildMsg(isU ? "User" : "Assistant", n);
        if (m && !/^gemini can make mistakes/i.test(m.text)) out.push(m);
      }
      if (out.some((m) => m.role === "Assistant")) return out;
    }

    const turns = dedupe(Array.from(root.querySelectorAll(
      '.conversation-container, main.chat-app article, #chat-history article, main article'
    )));
    if (turns.length > 0) {
      const out = [];
      for (let i = 0; i < turns.length; i++) {
        const tr = turns[i];
        const uNode = tr.querySelector('user-query, [data-test-id="user-query"], .user-query-container, .query-text');
        const mNode = tr.querySelector('model-response, response-container, message-content, [data-test-id="model-response"], .model-response-text, .markdown');
        if (uNode && mNode) {
          const um = await buildMsg("User", uNode);
          const am = await buildMsg("Assistant", mNode);
          if (um) out.push(um);
          if (am) out.push(am);
        } else {
          const isU = Boolean(uNode) || (!mNode && i % 2 === 0);
          const m = await buildMsg(isU ? "User" : "Assistant", mNode || uNode || tr);
          if (m) out.push(m);
        }
      }
      if (out.length) return out;
    }
    return [];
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
    const out = [];
    if (box) {
      for (const ch of Array.from(box.children).filter((x) => !x.querySelector("textarea"))) {
        const md = ch.querySelector(".ds-markdown");
        const m = await buildMsg(md ? "Assistant" : "User", md || ch);
        if (m) out.push(m);
      }
      if (out.length) return out;
    }
    for (const md of mds) {
      const m = await buildMsg("Assistant", md);
      if (m) out.push(m);
    }
    return out;
  }

  async function generic(rootEl = null) {
    const scope = rootEl || document;
    for (const sel of [
      "[data-message-author-role],[data-message-role]",
      "[data-role='user'],[data-role='assistant']",
      "main article", "[role='article']",
      ".chat-message,.message-content,.markdown,.prose"
    ]) {
      const found = dedupe(Array.from(scope.querySelectorAll(sel)));
      if (found.length >= 2) {
        const out = [];
        for (let i = 0; i < found.length; i++) {
          const n = found[i];
          const ra = (n.getAttribute("data-message-author-role") || n.getAttribute("data-message-role") || n.getAttribute("data-role") || "").toLowerCase();
          const role = ra.includes("user") ? "User" : (ra.includes("assistant") || ra.includes("bot")) ? "Assistant" : (i % 2 === 0 ? "User" : "Assistant");
          const m = await buildMsg(role, n);
          if (m) out.push(m);
        }
        if (out.length) return out;
      }
    }
    const root = rootEl || document.querySelector("main,[role='main'],article") || document.body;
    const single = await buildMsg(rootEl ? "Selected Chat Area" : "Extracted Conversation", root);
    return single ? [single] : [];
  }

  function getDebugSummary() {
    return [
      "turns=" + document.querySelectorAll('[data-testid^="conversation-turn-"]').length,
      "articles=" + document.querySelectorAll("main article").length,
      "roles=" + document.querySelectorAll("[data-message-author-role],[data-message-role]").length,
      "md=" + document.querySelectorAll(".markdown,.prose,.standard-markdown,.ds-markdown").length
    ].join(", ");
  }

  async function extractChat(root = document) {
    const platform = detectPlatform(location.hostname);
    let messages = [];
    if (platform === "ChatGPT") messages = await chatGPT(root);
    else if (platform === "Claude") messages = await claude(root);
    else if (platform === "Gemini") messages = await gemini(root);
    else if (platform === "DeepSeek") messages = await deepseek(root);
    if (!messages.length) messages = await generic(root === document ? null : root);
    return {
      title: document.title || `${platform} Chat`,
      url: location.href,
      platform,
      exportedAt: new Date().toISOString(),
      debugInfo: getDebugSummary(),
      messages
    };
  }

  async function extractFromElement(el) {
    const data = await extractChat(el);
    data.platform = data.platform + " (Selected)";
    return data;
  }

  window.AIChatPDFAdapters = { detectPlatform, extractChat, extractFromElement };
})();
EOF

cat << 'EOF' > "$DIR/print.js"
function toMarkdown(data) {
  const lines = [`# ${data.title}`, "", `- **Platform:** ${data.platform}`, `- **Source:** ${data.url}`, `- **Exported:** ${new Date(data.exportedAt).toLocaleString()}`, "", "---", ""];
  let q = 0, a = 0;
  for (const m of data.messages) {
    const isU = m.role.toLowerCase().includes("user");
    lines.push(`## ${isU ? `Question ${++q} (You)` : `Answer ${++a} (${data.platform})`}`, "", m.text, "", "---", "");
  }
  return lines.join("\n");
}

async function waitForImages(container) {
  const imgs = Array.from(container.querySelectorAll("img"));
  await Promise.race([
    Promise.all(imgs.map((img) => img.complete ? Promise.resolve() : new Promise((res) => {
      img.addEventListener("load", res, { once: true });
      img.addEventListener("error", () => { img.remove(); res(); }, { once: true });
    }))),
    new Promise((res) => setTimeout(res, 2500))
  ]);
}

chrome.storage.local.get("latestChatExport", async ({ latestChatExport: data }) => {
  const titleEl = document.getElementById("docTitle");
  const statsEl = document.getElementById("docStats");
  const metaEl = document.getElementById("docMeta");
  const box = document.getElementById("messagesContainer");
  if (!data || !data.messages || !data.messages.length) { titleEl.textContent = "No exported chat found."; return; }

  document.title = data.title + " - Q&A PDF";
  titleEl.textContent = data.title;
  metaEl.textContent = data.url;

  let qCount = 0, aCount = 0;
  for (const msg of data.messages) {
    const rl = msg.role.toLowerCase();
    const isU = rl.includes("user");
    const isA = rl.includes("assistant");
    const w = document.createElement("div");
    w.className = "message " + (isU ? "user" : "assistant");
    const bar = document.createElement("div");
    bar.className = "role-bar";
    const pill = document.createElement("span");
    pill.className = "role-pill";
    const who = document.createElement("span");
    who.className = "role-who";

    if (isU) { pill.textContent = `Question ${++qCount}`; who.textContent = "You"; }
    else if (isA) { pill.textContent = `Answer ${++aCount}`; who.textContent = msg.role.includes("Artifact") ? `${data.platform} Artifact` : data.platform; }
    else { pill.textContent = msg.role; who.textContent = data.platform; }

    bar.append(pill, who);
    const c = document.createElement("div");
    c.className = "content";
    c.innerHTML = msg.html;
    w.append(bar, c);
    box.appendChild(w);
  }

  [`Platform: ${data.platform}`, `Questions: ${qCount}`, `Answers: ${aCount}`, `Exported: ${new Date(data.exportedAt).toLocaleString()}`].forEach((t) => {
    const s = document.createElement("span");
    s.className = "stat-pill";
    s.textContent = t;
    statsEl.appendChild(s);
  });

  if (aCount === 0 && data.debugInfo) {
    const warn = document.createElement("div");
    warn.className = "no-print";
    warn.style.cssText = "margin-bottom:16px;padding:10px 14px;background:#fef3c7;border:1px solid #f59e0b;border-radius:8px;font-size:12px;color:#92400e;";
    warn.textContent = "Debug (0 answers detected): " + data.debugInfo;
    box.prepend(warn);
  }

  document.getElementById("showQChk").addEventListener("change", (e) => {
    document.body.classList.toggle("hide-questions", !e.target.checked);
  });
  document.getElementById("printBtn").addEventListener("click", () => window.print());
  document.getElementById("downloadMdBtn").addEventListener("click", () => {
    const blob = new Blob([toMarkdown(data)], { type: "text/markdown;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = (data.title || "chat-qa").replace(/[^a-z0-9-_]+/gi, "_").slice(0, 60) + ".md";
    a.click();
    URL.revokeObjectURL(url);
  });

  await waitForImages(box);
  setTimeout(() => window.print(), 300);
});
EOF

if command -v zip >/dev/null 2>&1; then
  rm -f "$ZIP" && zip -r "$ZIP" "$DIR" >/dev/null && echo "Updated ZIP: $ZIP"
elif command -v powershell.exe >/dev/null 2>&1; then
  powershell.exe -NoProfile -Command "Compress-Archive -Path '$DIR' -DestinationPath '$ZIP' -Force" && echo "Updated ZIP: $ZIP"
fi

echo "Done! Reload extension in chrome://extensions and refresh ChatGPT."
