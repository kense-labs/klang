const assetVer = new URL(location.href).searchParams.get("v") || "";
const verQuery = assetVer ? `?v=${encodeURIComponent(assetVer)}` : "";
const wasmUrl = new URL(`./pkg/klang_tutorial_gpui_bg.wasm${verQuery}`, import.meta.url);
const fontUrl = new URL("./fonts/KUIInputSans.ttf", import.meta.url);

// Fetch WASM binary + CJK display/input font + JS glue in parallel.
const wasmDownload = fetch(wasmUrl);
const fontDownload = fetch(fontUrl)
  .then((r) => (r.ok ? r.arrayBuffer() : new ArrayBuffer(0)))
  .then((buf) => new Uint8Array(buf))
  .catch(() => new Uint8Array(0));

const statusEl = document.getElementById("boot-status");
const spinnerEl = document.getElementById("boot-spinner");
const msgEl = document.getElementById("boot-msg");

const motion = matchMedia("(prefers-reduced-motion: reduce)");
let frame;
try {
  frame = window.frameElement;
} catch {}

let running = false;
let dark = readInitialDark();
let accentPair = readInitialAccent();
let start, set_preferences, set_accent, load_code, select_lesson, select_step, set_inspector, set_edit_mode, set_illustration, request_snapshot;

const loadedArt = new Set();
const pendingArt = new Map();

function scheduleArtRepaint() {
  requestAnimationFrame(() => {
    if (running) request_snapshot();
  });
  // WASM JPEG decoding finishes asynchronously after the first paint triggers it;
  // nudge GPUI-Web once decoding completes so the opening plate never waits for a hover.
  setTimeout(() => {
    if (running) request_snapshot();
  }, 140);
  setTimeout(() => {
    if (running) request_snapshot();
  }, 360);
}

function pushIllustration(slug, bytes) {
  if (!bytes || !bytes.length) return;
  if (running && set_illustration) {
    set_illustration(slug, bytes);
    scheduleArtRepaint();
  } else {
    pendingArt.set(slug, bytes);
  }
}

window.klangLoadArt = (slug) => {
  if (!slug || loadedArt.has(slug)) return;
  loadedArt.add(slug);
  const artUrl = new URL(`./illustrations/${slug}.jpg`, import.meta.url);
  fetch(artUrl)
    .then((r) => (r.ok ? r.arrayBuffer() : null))
    .then((buf) => {
      if (buf) pushIllustration(slug, new Uint8Array(buf));
    })
    .catch(() => {});
};

// Preload Chapter 00's opening anime illustration right alongside WASM + font.
window.klangLoadArt("ch00_welcome");

function readInitialDark() {
  const hostTheme = frame?.ownerDocument.documentElement.dataset.theme;
  if (hostTheme === "dark") return true;
  if (hostTheme === "light") return false;
  return matchMedia("(prefers-color-scheme: dark)").matches;
}

function parseCssHexToRgbaU32(hex) {
  const clean = (hex || "").trim();
  if (!/^#[0-9a-f]{6}$/i.test(clean)) return 0;
  return (parseInt(clean.slice(1), 16) * 256 + 255) >>> 0;
}

function readInitialAccent() {
  const host = frame?.ownerDocument.documentElement;
  if (!host?.dataset.accent || host.dataset.accent === "neutral") return [0, 0];
  const styles = host.ownerDocument.defaultView.getComputedStyle(host);
  const custom = styles.getPropertyValue("--custom-accent").trim();
  if (custom) {
    const c = parseCssHexToRgbaU32(custom);
    return [c, c];
  }
  const light = parseCssHexToRgbaU32(styles.getPropertyValue("--accent-light"));
  const darkCol = parseCssHexToRgbaU32(styles.getPropertyValue("--accent-dark"));
  const fallback = parseCssHexToRgbaU32(styles.getPropertyValue("--accent"));
  return [light || fallback, darkCol || fallback];
}

// Keep callback stub defined for KUI EditorScrollRegion hook.
window.klangEditorScroll = () => {};

function syncHostAppearance(nextDark, nextAccent) {
  dark = !!nextDark;
  document.documentElement.dataset.theme = dark ? "dark" : "light";
  if (Array.isArray(nextAccent) && nextAccent.length === 2) {
    accentPair = [nextAccent[0] >>> 0, nextAccent[1] >>> 0];
  }
  if (running) {
    set_preferences(dark, motion.matches);
    set_accent(accentPair[0], accentPair[1]);
    requestAnimationFrame(() => {
      if (running) request_snapshot();
      requestAnimationFrame(() => {
        if (running) request_snapshot();
      });
    });
    setTimeout(() => {
      if (running) request_snapshot();
    }, 60);
    setTimeout(() => {
      if (running) request_snapshot();
    }, 180);
  }
}

window.klangTutorialReady = () => {
  running = true;
  document.body.removeAttribute("aria-busy");
  if (statusEl) {
    statusEl.classList.add("is-ready");
    setTimeout(() => {
      statusEl.hidden = true;
    }, 220);
  }
  set_preferences(dark, motion.matches);
  set_accent(accentPair[0], accentPair[1]);
  if (set_illustration && pendingArt.size > 0) {
    for (const [slug, bytes] of pendingArt.entries()) {
      set_illustration(slug, bytes);
    }
    pendingArt.clear();
    scheduleArtRepaint();
  }
  if (window !== parent) {
    parent.postMessage({ type: "klang-tutorial:ready" }, location.origin);
  }
};

window.addEventListener("message", (event) => {
  if (event.origin !== location.origin) return;
  const data = event.data;
  if (!data || typeof data !== "object") return;
  if (data.type === "klang:theme") {
    syncHostAppearance(data.dark, [data.accentLight || 0, data.accentDark || 0]);
  } else if (data.type === "klang:load-code" && typeof data.code === "string") {
    if (running) load_code(data.code);
  } else if (data.type === "klang:select-lesson" && typeof data.index === "number") {
    if (running) select_lesson(data.index);
  } else if (data.type === "klang:select-step" && typeof data.step === "number") {
    if (running && select_step) select_step(data.step);
  } else if (data.type === "klang:set-inspector" && typeof data.tab === "number") {
    if (running && set_inspector) set_inspector(data.tab);
  } else if (data.type === "klang:set-edit-mode" && typeof data.edit === "boolean") {
    if (running && set_edit_mode) set_edit_mode(data.edit);
  }
});

motion.addEventListener("change", () => {
  if (running) set_preferences(dark, motion.matches);
});

let resizeQueued = false;
function syncViewport() {
  if (!running || resizeQueued) return;
  resizeQueued = true;
  queueMicrotask(() => {
    resizeQueued = false;
    if (running) request_snapshot();
  });
}
new ResizeObserver(syncViewport).observe(document.documentElement);
window.addEventListener("resize", syncViewport);

if (frame?.ownerDocument) {
  const hostRoot = frame.ownerDocument.documentElement;
  new MutationObserver(() => {
    syncHostAppearance(readInitialDark(), readInitialAccent());
  }).observe(hostRoot, {
    attributes: true,
    attributeFilter: ["data-theme", "data-accent", "style"],
  });
}

try {
  const [mod, cjkBytes] = await Promise.all([
    import(`./pkg/klang_tutorial_gpui.js${verQuery}`),
    fontDownload,
  ]);
  const { default: init } = mod;
  ({
    start,
    set_preferences,
    set_accent,
    load_code,
    select_lesson,
    select_step,
    set_inspector,
    set_edit_mode,
    set_illustration,
    request_snapshot,
  } = mod);
  await init({ module_or_path: wasmDownload });
  start(dark, motion.matches, accentPair[0], accentPair[1], cjkBytes);
} catch (error) {
  console.error("Failed to boot GPUI tutorial:", error);
  if (spinnerEl) spinnerEl.style.display = "none";
  if (msgEl) {
    msgEl.textContent = "交互课堂未能启动，请检查浏览器 WebGL/WebGPU 支持后刷新重试。";
  }
  document.body.removeAttribute("aria-busy");
}
