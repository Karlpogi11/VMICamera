(() => {
  "use strict";

  if (window.__qrSelection) return;

  const HOST_ID = "qr-selection-extension-host";
  const CARD_WIDTH = 244;
  const CARD_HEIGHT = 292;
  const QR_SIZE = 216;
  const MODULE_PADDING = 4; // quiet zone, in modules

  let card = null;
  let drag = null;

  const STYLES = `
    :host { all: initial; }
    .backdrop {
      position: fixed;
      inset: 0;
      z-index: 2147483647;
    }
    .card {
      position: fixed;
      z-index: 2147483647;
      width: ${CARD_WIDTH}px;
      box-sizing: border-box;
      display: flex;
      flex-direction: column;
      overflow: hidden;
      border-radius: 14px;
      background: #ffffff;
      color: #16181d;
      box-shadow: 0 10px 30px rgba(0, 0, 0, 0.28), 0 2px 6px rgba(0, 0, 0, 0.16);
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
      -webkit-font-smoothing: antialiased;
    }
    .head {
      display: flex;
      align-items: center;
      gap: 6px;
      padding: 6px 6px 6px 12px;
      background: #f4f5f7;
      border-bottom: 1px solid #e3e5e9;
      cursor: move;
      user-select: none;
      touch-action: none;
    }
    .head-title {
      flex: 1;
      font-size: 12px;
      font-weight: 600;
      letter-spacing: 0.01em;
      color: #5b6170;
    }
    .icon-btn {
      flex: none;
      width: 24px;
      height: 24px;
      display: flex;
      align-items: center;
      justify-content: center;
      border: 0;
      border-radius: 6px;
      background: transparent;
      color: #5b6170;
      font-size: 15px;
      line-height: 1;
      cursor: pointer;
    }
    .icon-btn:hover { background: #e6e8ec; color: #16181d; }
    .body {
      padding: 14px;
      display: flex;
      align-items: center;
      justify-content: center;
    }
    .qr-wrap {
      width: ${QR_SIZE}px;
      height: ${QR_SIZE}px;
      display: flex;
      align-items: center;
      justify-content: center;
      text-align: center;
      background: #ffffff;
      color: #6b7280;
      font-size: 13px;
      line-height: 1.4;
    }
    .qr-wrap canvas { display: block; image-rendering: pixelated; }
    @media (prefers-color-scheme: dark) {
      .card { background: #1c1e24; box-shadow: 0 10px 30px rgba(0, 0, 0, 0.6); }
      .head { background: #262931; border-bottom-color: #33373f; }
      .head-title { color: #9aa1ae; }
      .icon-btn { color: #9aa1ae; }
      .icon-btn:hover { background: #33373f; color: #e8eaf0; }
      .qr-wrap { background: #ffffff; color: #6b7280; }
    }
  `;

  function defaultPosition() {
    const margin = 20;
    return {
      left: Math.max(margin, window.innerWidth - CARD_WIDTH - margin),
      top: Math.max(margin, window.innerHeight - CARD_HEIGHT - margin)
    };
  }

  function clamp(left, top, el) {
    const rect = el.getBoundingClientRect();
    return {
      left: Math.min(Math.max(0, left), Math.max(0, window.innerWidth - rect.width)),
      top: Math.min(Math.max(0, top), Math.max(0, window.innerHeight - rect.height))
    };
  }

  function buildCard() {
    if (card) return card;

    const host = document.createElement("div");
    host.id = HOST_ID;
    host.style.cssText = "all: initial; position: static;";

    const shadow = host.attachShadow({ mode: "open" });
    const style = document.createElement("style");
    style.textContent = STYLES;
    shadow.appendChild(style);

    const backdrop = document.createElement("div");
    backdrop.className = "backdrop";

    const el = document.createElement("div");
    el.className = "card";
    el.setAttribute("role", "dialog");
    el.setAttribute("aria-label", "QR code for selection");
    el.innerHTML = `
      <div class="head">
        <div class="head-title">QR Code</div>
        <button class="icon-btn" data-act="close" title="Close" aria-label="Close">&times;</button>
      </div>
      <div class="body">
        <div class="qr-wrap"></div>
      </div>
    `;

    const initial = defaultPosition();
    el.style.left = initial.left + "px";
    el.style.top = initial.top + "px";
    el.style.visibility = "hidden";

    shadow.append(backdrop, el);
    document.documentElement.appendChild(host);

    card = { host, shadow, el, qrWrap: el.querySelector(".qr-wrap"), backdrop };

    bindEvents(card);
    el.style.visibility = "visible";
    return card;
  }

  function bindEvents(c) {
    c.el.addEventListener("click", (event) => {
      if (event.target.closest('[data-act="close"]')) hide();
    });

    c.backdrop.addEventListener("click", hide);

    const head = c.el.querySelector(".head");
    head.addEventListener("pointerdown", (event) => {
      if (event.target.closest("button")) return;
      const rect = c.el.getBoundingClientRect();
      drag = { dx: event.clientX - rect.left, dy: event.clientY - rect.top };
      head.setPointerCapture(event.pointerId);
      event.preventDefault();
    });
    head.addEventListener("pointermove", (event) => {
      if (!drag) return;
      const pos = clamp(event.clientX - drag.dx, event.clientY - drag.dy, c.el);
      c.el.style.left = pos.left + "px";
      c.el.style.top = pos.top + "px";
    });
    const endDrag = (event) => {
      if (!drag) return;
      drag = null;
      if (head.hasPointerCapture && head.hasPointerCapture(event.pointerId)) {
        head.releasePointerCapture(event.pointerId);
      }
    };
    head.addEventListener("pointerup", endDrag);
    head.addEventListener("pointercancel", endDrag);

    window.addEventListener("resize", () => {
      if (card) {
        const pos = clamp(c.el.offsetLeft, c.el.offsetTop, c.el);
        c.el.style.left = pos.left + "px";
        c.el.style.top = pos.top + "px";
      }
    });
  }

  function drawQR(text) {
    const c = card;
    c.qrWrap.replaceChildren();

    let qr = null;
    try {
      qr = qrcode(0, "M");
      qr.addData(text);
      qr.make();
    } catch (error) {
      console.error("[QR from Selection]", error);
      showMessage("This text is too long to encode as a QR code.");
      return;
    }

    const count = qr.getModuleCount();
    const total = count + MODULE_PADDING * 2;
    const scale = Math.max(1, Math.floor(QR_SIZE / total));

    const canvas = document.createElement("canvas");
    canvas.width = total * scale;
    canvas.height = total * scale;
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#ffffff";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.fillStyle = "#000000";

    for (let row = 0; row < count; row++) {
      for (let col = 0; col < count; col++) {
        if (qr.isDark(row, col)) {
          ctx.fillRect((col + MODULE_PADDING) * scale, (row + MODULE_PADDING) * scale, scale, scale);
        }
      }
    }

    if (canvas.width < QR_SIZE) {
      canvas.style.width = QR_SIZE + "px";
      canvas.style.height = QR_SIZE + "px";
    }

    c.qrWrap.appendChild(canvas);
  }

  function showMessage(message) {
    const c = card;
    c.qrWrap.replaceChildren();
    const box = document.createElement("div");
    box.textContent = message;
    c.qrWrap.appendChild(box);
  }

  function show(text) {
    buildCard();
    drawQR(text);
    card.el.style.display = "flex";
    card.backdrop.style.display = "block";
  }

  function notify(message) {
    buildCard();
    showMessage(message);
    card.el.style.display = "flex";
    card.backdrop.style.display = "block";
  }

  function hide() {
    if (!card) return;
    card.el.style.display = "none";
    card.backdrop.style.display = "none";
  }

  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && card && card.el.style.display !== "none") hide();
  });

  window.__qrSelection = { show, notify, hide };
})();
