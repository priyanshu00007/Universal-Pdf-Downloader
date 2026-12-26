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
