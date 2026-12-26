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
    // NEVER delete prompt bubbles, images, code blocks, paragraphs, or cards with > 35 chars
    if (btn.matches("[data-user-message-bubble]") || btn.querySelector("img, pre, code, p, h1, h2, h3, table, ul, ol")) {
      return false;
    }
    const rawTxt = (btn.textContent || "").trim();
    if (rawTxt.length > 35) return false;

    const label = (
      (btn.getAttribute("aria-label") || "") + " " +
      (btn.getAttribute("data-testid") || "") + " " +
      rawTxt
    ).toLowerCase();

    if (/^(copy|copy code|good response|bad response|read aloud|regenerate|share|edit|retry|listen|thumbs|more options|show thinking|hide thinking|thought for)/.test(rawTxt.toLowerCase())) {
      return true;
    }
    if (/copy-turn|action-bar|thumb|regenerate|read-aloud|feedback/.test(label)) {
      return true;
    }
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
    const out = [];
    const roles = dedupe(Array.from(root.querySelectorAll("[data-message-author-role],[data-message-role]")));
    if (roles.length) {
      for (const n of roles) {
        const r = (n.getAttribute("data-message-author-role") || n.getAttribute("data-message-role") || "").toLowerCase();
        if (r === "system" || r === "tool") continue;
        const role = r === "user" ? "User" : "Assistant";
        const m = await buildMsg(role, n);
        if (m) out.push(m);
      }
      if (out.length) return out;
    }
    const turns = dedupe(Array.from(root.querySelectorAll('article[data-testid^="conversation-turn-"],[data-testid^="conversation-turn-"],[data-turn],main article')));
    if (turns.length) {
      for (let i = 0; i < turns.length; i++) {
        const tr = turns[i];
        const attr = (tr.getAttribute("data-turn") || "").toLowerCase();
        const role = attr === "user" || tr.querySelector("[data-user-message-bubble]") ? "User" : attr === "assistant" || tr.querySelector(".markdown,.prose") ? "Assistant" : i % 2 === 0 ? "User" : "Assistant";
        const m = await buildMsg(role, tr);
        if (m) out.push(m);
      }
      if (out.length) return out;
    }
    for (const b of dedupe(Array.from(root.querySelectorAll("[data-user-message-bubble],.markdown,.prose")))) {
      const m = await buildMsg(b.matches("[data-user-message-bubble]") ? "User" : "Assistant", b);
      if (m) out.push(m);
    }
    return out;
  }

  async function claude(root = document) {
    const out = [];

    // 1. Best strategy: Claude turn wrappers [data-test-render-count]
    const renderTurns = Array.from(root.querySelectorAll("div[data-test-render-count]"));
    if (renderTurns.length >= 2) {
      for (const turn of renderTurns) {
        if (turn.querySelector("textarea,[contenteditable='true']")) continue;
        const uEl = turn.querySelector('[data-testid="user-message"]');
        if (uEl) {
          const um = await buildMsg("User", uEl);
          if (um) out.push(um);
          // Check if the same wrapper also holds a non-user reply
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
        // Also append open Artifact code/preview panel if visible
        const art = document.querySelector("#markdown-artifact, #wiggle-file-content, #artifacts-component-root-pdf, [data-testid='artifact-view']");
        if (art && cleanText(art).length > 10) {
          const am = await buildMsg("Assistant (Artifact)", art);
          if (am) out.push(am);
        }
        return out;
      }
      out.length = 0;
    }

    // 2. Direct user + assistant selectors
    const matched = dedupe(Array.from(root.querySelectorAll(
      '[data-testid="user-message"], div.font-claude-response, div.font-claude-message, [data-is-streaming], .standard-markdown, .progressive-markdown'
    )));
    const hasAsst = matched.some((n) => !n.matches('[data-testid="user-message"]'));
    if (hasAsst) {
      for (const n of matched) {
        const isU = n.matches('[data-testid="user-message"]');
        const m = await buildMsg(isU ? "User" : "Assistant", n);
        if (m) out.push(m);
      }
      if (out.length) return out;
    }

    // 3. Structural climb from [data-testid="user-message"] (handles >= users.length too!)
    const users = Array.from(root.querySelectorAll('[data-testid="user-message"]'));
    if (users.length > 0) {
      let listEl = null;
      let cur = users[0].parentElement;
      while (cur && cur !== document.body) {
        const p = cur.parentElement;
        if (!p || p === document.body) break;
        const kids = Array.from(p.children).filter(
          (k) => !k.querySelector("textarea,[contenteditable='true']") && cleanText(k).length > 0
        );
        if (users.length >= 2) {
          if (p.contains(users[1]) && kids.length >= users.length) { listEl = p; break; }
        } else if (kids.length >= 2) {
          listEl = p; break;
        }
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
            // Extract everything in row OUTSIDE user-message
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
        if (out.length) return out;
      }
    }

    for (const n of matched) {
      const m = await buildMsg(n.matches('[data-testid="user-message"]') ? "User" : "Assistant", n);
      if (m) out.push(m);
    }
    return out;
  }

  async function gemini(root = document) {
    // 1. Direct query/response custom elements & React sections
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
      if (out.length) return out;
    }

    // 2. Dec-2026 Gemini main.chat-app / #chat-history turns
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

if command -v zip >/dev/null 2>&1; then
  rm -f "$ZIP" && zip -r "$ZIP" "$DIR" >/dev/null && echo "Updated ZIP: $ZIP"
elif command -v powershell.exe >/dev/null 2>&1; then
  powershell.exe -NoProfile -Command "Compress-Archive -Path '$DIR' -DestinationPath '$ZIP' -Force" && echo "Updated ZIP: $ZIP"
fi

echo "Done! Reload extension in chrome://extensions and refresh your tab."
