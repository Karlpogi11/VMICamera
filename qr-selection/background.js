const MENU_ID = "qr-selection-show";

function createMenu() {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: MENU_ID,
      title: "Show QR for selection",
      contexts: ["selection"]
    });
  });
}

chrome.runtime.onInstalled.addListener(createMenu);
chrome.runtime.onStartup.addListener(createMenu);

function readSelection(tabId) {
  return chrome.scripting.executeScript({
    target: { tabId },
    func: () => (window.getSelection() || "").toString()
  }).then((results) => {
    const text = results && results[0] ? results[0].result : "";
    return typeof text === "string" ? text : "";
  });
}

function showCard(tabId, text) {
  return chrome.scripting.executeScript({
    target: { tabId },
    files: ["vendor/qrcode.js", "content.js"]
  }).then(() => chrome.scripting.executeScript({
    target: { tabId },
    func: (payload) => {
      window.__qrSelection.show(payload.text);
    },
    args: [{ text }]
  }));
}

function showNotice(tabId, message) {
  return chrome.scripting.executeScript({
    target: { tabId },
    files: ["vendor/qrcode.js", "content.js"]
  }).then(() => chrome.scripting.executeScript({
    target: { tabId },
    func: (payload) => {
      window.__qrSelection.notify(payload.message);
    },
    args: [{ message }]
  }));
}

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId !== MENU_ID || !tab || tab.id == null) return;

  readSelection(tab.id)
    .then((text) => {
      if (text.trim()) return showCard(tab.id, text);
      return showNotice(tab.id, "No text selected");
    })
    .catch((error) => {
      console.error("[QR from Selection]", error);
      showNotice(tab.id, "Could not read the selection");
    });
});
