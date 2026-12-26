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
