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
