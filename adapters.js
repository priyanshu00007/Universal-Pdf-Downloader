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
