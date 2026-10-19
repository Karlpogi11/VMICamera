# QR from Selection

A lightweight Chromium (Chrome / Edge / Brave / Arc) extension that turns selected
text into a QR code, so you can scan it on your phone instead of typing it.

## Install (unpacked, for development)

1. Open `chrome://extensions`
2. Enable **Developer mode** (top right)
3. Click **Load unpacked**
4. Select this `qr-selection` folder

## Use

1. Select any text on a page
2. Right-click the selection
3. Choose **Show QR for selection**
4. Scan the code with your phone

A small draggable card appears in the bottom-right corner showing nothing but the
QR code. `Esc`, the **✕**, or a click on the page dismisses it.

## Details

- **Manifest V3**, plain JavaScript, no build step and no `node_modules`.
- **No host permissions.** The extension requests only `contextMenus`, `activeTab`
  and `scripting`, so it asks for nothing at install time and cannot read pages
  unless you invoke it on one. `activeTab` is granted by the context-menu click,
  which is all the content script needs.
- **Offline.** The QR encoder (`vendor/qrcode.js`, [qrcode-generator] by Kazuhiko
  Arase, MIT) is vendored in-repo rather than loaded from a CDN, because MV3
  forbids remote code and because it needs to work with no network.
- **Isolated UI.** The card is injected into a shadow root, so page CSS cannot
  break it and its styles cannot leak out. It follows `prefers-color-scheme`.
- Text is encoded at error-correction level **M** with automatic QR version
  selection. The practical ceiling is roughly 2,300 characters; longer selections
  show a "too long to encode" message rather than failing silently.
- Re-injection is guarded by `window.__qrSelection`, so repeated right-clicks
  reuse the same card.

[qrcode-generator]: https://github.com/kazuhikoarase/qrcode-generator

## Regenerating icons

```
python3 make_icons.py
```

## Files

| Path | Purpose |
| --- | --- |
| `manifest.json` | MV3 manifest |
| `background.js` | Service worker: context menu, reads selection, injects the card |
| `content.js` | Shadow-DOM floating card |
| `vendor/qrcode.js` | Vendored QR encoder (MIT) |
| `make_icons.py` | Dependency-free icon generator |
| `icons/` | Generated extension icons |
