// Complete KUI / Kense / KWork Client Runtime (ES Module).
// Exact 1:1 port of KUI website/client/src/{lib,shell,docs,navigation,cover,company,kwork}.rs.

import { initSolids } from "./solids.js";
import { initKenseGuide, initCompanyAmbient } from "./company_fx.js";
import { initKworkFx } from "./kwork_fx.js";
import { initCoverAffectUi } from "./cover_fx.js";
import { initCompanyNav, initCompanyIntro, initCoverIntro } from "./intro_nav.js";

// =========================================================================
// Exact Accent Engine (1:1 port of shell/accent.rs + palette.rs)
// =========================================================================

const PRESET_RGB = {
  neutral: [0x000000, 0xffffff],
  blue:    [0x245bc4, 0x8bb4ff],
  violet:  [0x7142b6, 0xbc9cff],
  teal:    [0x08776d, 0x68d4c4],
  rose:    [0xb93c67, 0xff94b3],
  amber:   [0x955a08, 0xf4be69],
};

function parseHexRgb(val) {
  const digits = (val || "").trim().replace(/^#/, "");
  if (!/^[0-9a-f]+$/i.test(digits)) return null;
  const n = parseInt(digits, 16);
  if (digits.length === 3) {
    return ((n & 0xf00) * 0x1100) | ((n & 0xf0) * 0x110) | ((n & 0xf) * 0x11);
  }
  if (digits.length === 6) return n;
  return null;
}

function rgbToHex(rgb) {
  return "#" + ((rgb >>> 0) & 0xffffff).toString(16).padStart(6, "0");
}

function rgbToHsv(rgb, fallbackH = 0) {
  const r = ((rgb >> 16) & 255) / 255;
  const g = ((rgb >> 8) & 255) / 255;
  const b = (rgb & 255) / 255;
  const v = Math.max(r, g, b);
  const d = v - Math.min(r, g, b);
  let h = fallbackH;
  if (d !== 0) {
    let sector;
    if (r === v) sector = (g - b) / d;
    else if (g === v) sector = 2 + (b - r) / d;
    else sector = 4 + (r - g) / d;
    h = ((sector * 60) % 360 + 360) % 360;
  }
  return { h, s: v === 0 ? 0 : d / v, v };
}

function hsvToRgb(h, s, v) {
  const c = s * v;
  const sector = (((h % 360) + 360) % 360) / 60;
  const x = c * (1 - Math.abs((sector % 2) - 1));
  let r = 0, g = 0, b = 0;
  const si = Math.floor(sector);
  if (si === 0) [r, g, b] = [c, x, 0];
  else if (si === 1) [r, g, b] = [x, c, 0];
  else if (si === 2) [r, g, b] = [0, c, x];
  else if (si === 3) [r, g, b] = [0, x, c];
  else if (si === 4) [r, g, b] = [x, 0, c];
  else [r, g, b] = [c, 0, x];
  const m = v - c;
  return (
    (Math.round((r + m) * 255) << 16) |
    (Math.round((g + m) * 255) << 8) |
    Math.round((b + m) * 255)
  );
}

function wcagInk(rgb) {
  const lin = (c) => {
    const u = c / 255;
    return u <= 0.04045 ? u / 12.92 : Math.pow((u + 0.055) / 1.055, 2.4);
  };
  const lum = 0.2126 * lin((rgb >> 16) & 255) + 0.7152 * lin((rgb >> 8) & 255) + 0.0722 * lin(rgb & 255);
  return lum > 0.179129 ? "#000000" : "#ffffff";
}

function accentEndpoint(val) {
  if (val in PRESET_RGB) {
    if (val === "neutral") return [0, 0];
    const [l, d] = PRESET_RGB[val];
    return [((l << 8) | 255) >>> 0, ((d << 8) | 255) >>> 0];
  }
  const rgb = parseHexRgb(val);
  if (rgb === null) return null;
  const packed = ((rgb << 8) | 255) >>> 0;
  return [packed, packed];
}

function mixRgba(a, b, t) {
  const first = (a & 255) * (1 - t);
  const second = (b & 255) * t;
  const op = first + second;
  if (op === 0) return 0;
  let color = Math.round(op) >>> 0;
  for (const shift of [24, 16, 8]) {
    const v = ((((a >>> shift) & 255) * first + ((b >>> shift) & 255) * second) / op);
    color = (color | ((Math.round(v) & 255) << shift)) >>> 0;
  }
  return color;
}

function opaqueOver(rgba, baseRgb) {
  return (mixRgba(((baseRgb << 8) | 255) >>> 0, (rgba | 255) >>> 0, (rgba & 255) / 255) >>> 8) & 0xffffff;
}

const isReducedMotion = () => !!window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;

function syncAllPreviewIframes() {
  const root = document.documentElement;
  const theme = root.dataset.theme === "dark" ? "dark" : "light";
  const accent = root.dataset.accent || "neutral";
  const lang = root.lang && root.lang.startsWith("en") ? "en" : "zh";
  document.querySelectorAll("iframe.rust-story, iframe[data-story]").forEach((f) => {
    try {
      f.contentWindow?.postMessage({ type: "kui-preview-config", theme, intent: root.dataset.kuiThemeIntent, accent, lang, motion: isReducedMotion() ? "off" : "on" }, "*");
    } catch {}
  });
}

// =========================================================================
// Reversible Frozen-Viewport Theme Wipe (1:1 port of shell/surface.rs + theme.rs)
// =========================================================================

function elementOpening(el) {
  const r = el.getBoundingClientRect();
  const cs = getComputedStyle(el);
  const radius = [
    "border-top-left-radius",
    "border-top-right-radius",
    "border-bottom-right-radius",
    "border-bottom-left-radius",
  ].map((k) => parseFloat(cs.getPropertyValue(k)) || 0);
  return { x: r.x, y: r.y, w: r.width, h: r.height, radius };
}

function openingMaskPath(o) {
  const half = Math.min(o.w, o.h) / 2;
  const [tl, tr, br, bl] = o.radius.map((n) => Math.max(0, Math.min(half, n)));
  const l = o.x, t = o.y, r = o.x + o.w, b = o.y + o.h;
  return `<path fill="black" d="M${l + tl} ${t}H${r - tr}Q${r} ${t} ${r} ${t + tr}V${b - br}Q${r} ${b} ${r - br} ${b}H${l + bl}Q${l} ${b} ${l} ${b - bl}V${t + tl}Q${l} ${t} ${l + tl} ${t}Z"/>`;
}

function isVisibleEl(el) {
  const r = el.getBoundingClientRect();
  return !document.hidden && r.width > 0 && r.height > 0 && r.bottom > 0 && r.right > 0
    && r.top < (window.innerHeight || 0) && r.left < (document.documentElement.clientWidth || 0)
    && !el.closest("details:not([open]),[hidden]");
}

function freezeSurface(fromTheme, opening) {
  const body = document.body;
  if (!body) return null;
  const layer = document.createElement("div");
  layer.setAttribute("data-kui-surface", fromTheme);
  layer.setAttribute("data-kui-frozen", fromTheme);
  layer.setAttribute("inert", "");
  layer.setAttribute("aria-hidden", "true");
  const vp = document.createElement("div");
  vp.className = "kui-frozen-viewport";
  const scrolls = [];
  const holes = [];

  function cloneNode(src) {
    if (src.nodeType === Node.TEXT_NODE) return src.cloneNode(false);
    if (src.nodeType !== Node.ELEMENT_NODE) return null;
    const tag = src.tagName;
    if (tag === "SCRIPT" || tag === "STYLE" || tag === "LINK" || tag === "TEMPLATE" || src.hasAttribute("data-kui-surface")) {
      return null;
    }
    if (tag === "IFRAME") {
      const c = document.createElement("canvas");
      if (src.className) c.className = src.className;
      if (src.getAttribute("style")) c.setAttribute("style", src.getAttribute("style"));
      if (isVisibleEl(src)) {
        const r = src.getBoundingClientRect();
        c.style.width = `${r.width}px`;
        c.style.height = `${r.height}px`;
        // Keep the original theme surface frozen, leaving only the measured
        // button exposed so the sun and moon can follow a reversal.
        const live = src.matches(".theme-preview") && src.contentDocument?.getElementById("kui-canvas");
        if (live?.width && live.height) {
          c.width = live.width;
          c.height = live.height;
          c.getContext("2d").drawImage(live, 0, 0);
        } else { holes.push(elementOpening(src)); }
      }
      return c;
    }
    const copy = src.cloneNode(false);
    copy.removeAttribute("id");
    copy.removeAttribute("autofocus");
    if (tag === "INPUT") {
      copy.value = src.value;
      copy.checked = src.checked;
    } else if (tag === "CANVAS") {
      try {
        const ctx = copy.getContext("2d");
        if (ctx && src.width > 0 && src.height > 0) ctx.drawImage(src, 0, 0);
      } catch {}
    }
    if (src.scrollTop !== 0 || src.scrollLeft !== 0) {
      scrolls.push([copy, src.scrollLeft, src.scrollTop]);
    }
    if (!src.hasAttribute("hidden")) {
      const closed = tag === "DETAILS" && !src.hasAttribute("open");
      for (let ch = src.firstChild; ch; ch = ch.nextSibling) {
        if (closed && ch.nodeName !== "SUMMARY") continue;
        const c = cloneNode(ch);
        if (c) copy.appendChild(c);
      }
    }
    return copy;
  }

  for (const child of body.children) {
    const c = cloneNode(child);
    if (c) vp.appendChild(c);
  }
  if (opening) holes.push(opening);
  if (holes.length) {
    const paths = holes.map(openingMaskPath).join("");
    const w = document.documentElement.clientWidth || window.innerWidth || 1;
    const h = window.innerHeight || 1;
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}"><mask id="cuts"><rect width="100%" height="100%" fill="white"/>${paths}</mask><rect width="100%" height="100%" fill="white" mask="url(#cuts)"/></svg>`;
    vp.style.maskImage = `url("data:image/svg+xml,${encodeURIComponent(svg)}")`;
    vp.style.webkitMaskImage = vp.style.maskImage;
  }
  layer.appendChild(vp);
  body.appendChild(layer);
  vp.scrollTo(window.scrollX || 0, window.scrollY || 0);
  for (const [el, x, y] of scrolls) { el.scrollLeft = x; el.scrollTop = y; }
  return { layer, vp };
}

function revealSurface(surf, mode) {
  const opts = (duration) => ({ duration, easing: "cubic-bezier(.22,1,.36,1)", fill: "both" });
  if (mode === "reveal" || mode === "rise") {
    const axis = mode === "rise" ? "Y" : "X";
    const n = mode === "rise" ? -100 : 100;
    const dur = mode === "rise" ? 360 : 380;
    return [
      surf.layer.animate({ transform: [`translate${axis}(0%)`, `translate${axis}(${n}%)`] }, opts(dur)),
      surf.vp.animate({ transform: [`translate${axis}(0%)`, `translate${axis}(${-n}%)`] }, opts(dur)),
    ];
  }
  const cutout = (pts) => `polygon(evenodd,0% 0%,100% 0%,100% 100%,0% 100%,0% 0%,${pts})`;
  if (mode === "split") {
    const sp = (a, b) => cutout(`0% ${a}%,0% ${b}%,100% ${b}%,100% ${a}%,0% ${a}%`);
    return [surf.layer.animate({ clipPath: [sp(50, 50), sp(0, 100)] }, opts(390))];
  }
  const ellipse = (rx) => {
    const pts = [];
    for (let i = 0; i <= 96; i++) {
      const a = (i * Math.PI * 2) / 96;
      pts.push(`${(50 + rx * Math.cos(a)).toFixed(3)}% ${(50 + 110 * Math.sin(a)).toFixed(3)}%`);
    }
    return cutout(pts.join(","));
  };
  return [surf.layer.animate({ clipPath: [ellipse(0), ellipse(80)] }, opts(430))];
}

function initShell() {
  const root = document.documentElement;

  // --- Theme Manager (1:1 port of shell/theme.rs) ---
  let wipe = null;
  let press = null;
  let version = 0;
  let followSystem = true;
  try {
    const st = localStorage.getItem("theme");
    followSystem = st !== "light" && st !== "dark";
  } catch {}

  const isDark = () => root.dataset.theme === "dark";
  const themeIntent = () => (wipe ? wipe.intent : isDark());

  function applyTheme(dark) {
    root.dataset.theme = dark ? "dark" : "light";
    root.style.colorScheme = dark ? "dark" : "light";
    root.style.backgroundColor = dark ? "#000000" : "#ffffff";
    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.content = dark ? "#000000" : "#ffffff";
    window.dispatchEvent(new Event("kui:theme-change"));
    syncAllPreviewIframes();
  }

  function releaseWipe() {
    if (wipe) {
      wipe.layer.remove();
      for (const a of wipe.animations) { try { a.cancel(); } catch {} }
      wipe = null;
    }
    root.removeAttribute("data-kui-theme-intent");
    root.removeAttribute("data-kui-theme-transition");
  }

  function settleWipe() {
    if (wipe) {
      const dark = themeIntent();
      version++;
      releaseWipe();
      applyTheme(dark);
    }
  }

  function moveThemeTo(dark, mode = "reveal", hole = null) {
    if (dark === themeIntent()) return;
    const epoch = ++version;
    if (wipe) {
      wipe.intent = dark;
      const reversing = dark !== wipe.to;
      const instant = reversing && (wipe.animations[0]?.currentTime || 0) <= 0;
      for (const a of wipe.animations) {
        if (instant) { a.pause(); a.currentTime = 0; }
        else { a.updatePlaybackRate(reversing ? -1 : 1); a.play(); }
      }
      root.setAttribute("data-kui-theme-intent", dark ? "dark" : "light");
      if (!reversing && isDark() !== dark) applyTheme(dark);
      else syncAllPreviewIframes();
      const watchP = instant ? Promise.resolve() : (wipe.animations[0]?.finished || Promise.resolve());
      watchP.then(() => {
        if (version !== epoch) return;
        if (reversing) applyTheme(dark);
        if (version === epoch) releaseWipe();
      }).catch(() => {});
      return;
    }
    if (isReducedMotion() || document.hidden || !Element.prototype.animate) {
      applyTheme(dark);
      return;
    }
    const frozen = freezeSurface(dark ? "light" : "dark", hole);
    if (!frozen) { applyTheme(dark); return; }
    let animations;
    try { animations = revealSurface(frozen, mode); }
    catch { frozen.layer.remove(); applyTheme(dark); return; }
    wipe = { layer: frozen.layer, animations, to: dark, intent: dark };
    root.setAttribute("data-kui-theme-transition", "playing");
    root.setAttribute("data-kui-theme-intent", dark ? "dark" : "light");
    applyTheme(dark);
    (animations[0]?.finished || Promise.resolve()).then(() => {
      if (version === epoch) releaseWipe();
    }).catch(() => {});
  }

  function chooseTheme(dark, mode = "reveal", hole = null) {
    followSystem = false;
    try { localStorage.setItem("theme", dark ? "dark" : "light"); } catch {}
    moveThemeTo(dark, mode, hole);
  }

  // The K control owns its trigger and transition. Only accept requests from
  // a mounted theme preview in this document.
  window.addEventListener("message", event => {
    if (event.origin !== location.origin || !["kui-theme-change", "kui-theme-gesture"].includes(event.data?.type)) return;
    const frame = [...document.querySelectorAll('iframe.theme-preview, iframe[data-story="user-menu"]')].find(f => f.contentWindow === event.source);
    if (!frame) return;
    const { phase, trigger, mode, type } = event.data;
    if (type === "kui-theme-gesture" && (phase === "commit" || phase === "cancel")) {
      finishThemePress(frame, phase === "commit" && isVisibleEl(frame));
      return;
    }
    if (!isVisibleEl(frame)) return;
    const key = frame.dataset.storyKey || frame.dataset.story;
    if (key === "user-menu") {
      if (type === "kui-theme-change") setThemePref(event.data.preference, true);
      return;
    }
    const match = /^theme-switch(?:[:-](eclipse|rise|split|reveal))?$/.exec(key);
    if (match && type === "kui-theme-gesture") {
      if (mode !== (match[1] || "reveal") || !trigger ||
          ![trigger.x, trigger.y, trigger.w, trigger.h, trigger.radius].every(Number.isFinite)) return;
      const r = frame.getBoundingClientRect();
      const sx = r.width / (frame.offsetWidth || 1), sy = r.height / (frame.offsetHeight || 1);
      const hole = { x: r.left + (frame.clientLeft + trigger.x) * sx, y: r.top + (frame.clientTop + trigger.y) * sy,
        w: trigger.w * sx, h: trigger.h * sy, radius: Array(4).fill(trigger.radius * Math.min(sx, sy)) };
      if (phase === "begin") {
        if (press) finishThemePress(press.owner, false);
        const prior = themeIntent();
        chooseTheme(!prior, mode, hole);
        press = { owner: frame, prior, mode, hole };
      } else if (phase === "activate" && ["light", "dark"].includes(event.data.theme)) {
        chooseTheme(wipe ? !themeIntent() : event.data.theme === "dark", mode, hole);
      }
      return;
    }
    if (match && ["light", "dark"].includes(event.data.theme)) {
      chooseTheme(event.data.theme === "dark", match[1] || "reveal");
    }
  });

  function setThemePref(pref, persist) {
    let dark;
    if (pref === "light") dark = false;
    else if (pref === "dark") dark = true;
    else if (pref === "system") dark = !!window.matchMedia?.("(prefers-color-scheme: dark)").matches;
    else return;
    followSystem = pref === "system";
    if (persist) { try { localStorage.setItem("theme", pref); } catch {} }
    moveThemeTo(dark, "reveal", null);
  }

  function finishThemePress(owner, commit) {
    if (!press || press.owner !== owner) return;
    const p = press;
    press = null;
    if (!commit) chooseTheme(p.prior, p.mode, p.hole);
  }

  document.addEventListener("pointerdown", (e) => {
    if (!e.isPrimary || e.button !== 0) return;
    const btn = e.target?.closest?.("[data-theme-toggle]");
    if (!btn) return;
    try { btn.setPointerCapture(e.pointerId); } catch {}
    const hole = elementOpening(btn);
    if (press) finishThemePress(press.owner, false);
    const prior = themeIntent();
    chooseTheme(!prior, "reveal", hole);
    press = { owner: btn, prior, mode: "reveal", hole, pointer: e.pointerId };
  });
  for (const evName of ["pointerup", "lostpointercapture", "pointercancel"]) {
    document.addEventListener(evName, (e) => {
      if (!press || press.pointer !== e.pointerId) return;
      const owner = press.owner;
      const hit = document.elementFromPoint(e.clientX, e.clientY);
      finishThemePress(owner, evName === "pointerup" && !!hit && owner.contains(hit));
    });
  }
  document.addEventListener("click", (e) => {
    if (e.detail === 0) {
      const btn = e.target?.closest?.("[data-theme-toggle]");
      if (btn) chooseTheme(!themeIntent(), "reveal", elementOpening(btn));
    }
  });
  window.matchMedia?.("(prefers-color-scheme: dark)")?.addEventListener?.("change", () => {
    if (followSystem) setThemePref("system", false);
  });
  window.addEventListener("resize", settleWipe);
  window.addEventListener("scroll", (e) => {
    if (!e.target?.closest?.("[data-kui-surface]")) settleWipe();
  }, { capture: true, passive: true });
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) {
      if (press) finishThemePress(press.owner, false);
      settleWipe();
    }
  });

  // --- Accent Manager (1:1 port of shell/accent.rs) ---
  let committedAccent = "neutral";
  let savedCustomRgb = PRESET_RGB.blue[0];
  try {
    const saved = localStorage.getItem("kui-accent") || root.dataset.accent || "neutral";
    if (accentEndpoint(saved)) committedAccent = saved;
    const customStr = localStorage.getItem("kui-custom-accent");
    savedCustomRgb = parseHexRgb(customStr) ?? parseHexRgb(committedAccent) ?? PRESET_RGB.blue[0];
  } catch {}
  let currentColors = accentEndpoint(committedAccent) || [0, 0];
  let accentFrame = 0;
  let draftHsv = null;

  function presentAccent(colors, settled) {
    if (settled) {
      for (const k of ["--accent-light", "--accent-dark", "--ink-light", "--ink-dark", "--accent-wash"]) {
        root.style.removeProperty(k);
      }
    } else {
      for (let i = 0; i < 2; i++) {
        const suffix = i === 0 ? "light" : "dark";
        const rgb = opaqueOver(colors[i], i === 0 ? 0 : 0xffffff);
        root.style.setProperty(`--accent-${suffix}`, rgbToHex(rgb));
        root.style.setProperty(`--ink-${suffix}`, wcagInk(rgb));
      }
      root.style.setProperty("--accent-wash", `${(((colors[0] & 255) * 16) / 255).toFixed(3)}%`);
    }
    currentColors = colors;
    syncAllPreviewIframes();
    window.dispatchEvent(new Event("kui:accent-change"));
  }

  function stepAccent(frame, prev, elapsed, from, to) {
    requestAnimationFrame((now) => {
      if (accentFrame !== frame) return;
      const el = elapsed + Math.max(0, Math.min(50, now - prev));
      const t = (document.hidden || isReducedMotion()) ? 1 : Math.min(1, el / 180);
      const ease = 1 - Math.pow(1 - t, 3);
      presentAccent([mixRgba(from[0], to[0], ease), mixRgba(from[1], to[1], ease)], t === 1);
      if (t < 1) stepAccent(frame, now, el, from, to);
    });
  }

  function showAccent(value, animate) {
    const to = accentEndpoint(value);
    if (!to) return;
    const from = currentColors;
    const frame = ++accentFrame;
    root.dataset.accent = value;
    const rgb = parseHexRgb(value);
    if (rgb !== null) {
      root.style.setProperty("--custom-accent", rgbToHex(rgb));
      root.style.setProperty("--custom-ink", wcagInk(rgb));
    } else {
      root.style.removeProperty("--custom-accent");
      root.style.removeProperty("--custom-ink");
    }
    if (!animate || isReducedMotion() || document.hidden || (from[0] === to[0] && from[1] === to[1])) {
      presentAccent(to, true);
    } else {
      presentAccent(from, false);
      stepAccent(frame, performance.now(), 0, from, to);
    }
  }

  function markAccentSelected() {
    const which = committedAccent.startsWith("#") ? "custom" : committedAccent;
    const sw = document.querySelector("[data-custom-swatch]");
    if (sw) sw.style.setProperty("--saved-custom", rgbToHex(savedCustomRgb));
    const trigger = document.querySelector("[data-accent-trigger]");
    const menu = document.querySelector("[data-accent-menu]");
    document.querySelectorAll("[data-accent-value]").forEach((el) => {
      const sel = el.dataset.accentValue === which;
      el.setAttribute("aria-checked", sel ? "true" : "false");
      if (sel && trigger && menu) {
        let lbl = `${menu.getAttribute("aria-label") || ""} · ${(el.textContent || "").trim()}`;
        if (which === "custom") lbl += ` · ${committedAccent.toUpperCase()}`;
        trigger.setAttribute("aria-label", lbl);
        trigger.setAttribute("title", lbl);
      }
    });
  }

  function commitAccent(val) {
    if (!accentEndpoint(val)) return;
    committedAccent = val;
    const rgb = parseHexRgb(val);
    if (rgb !== null) {
      savedCustomRgb = rgb;
      try { localStorage.setItem("kui-custom-accent", val); } catch {}
    }
    try { localStorage.setItem("kui-accent", val); } catch {}
    showAccent(val, true);
    markAccentSelected();
  }

  showAccent(committedAccent, false);
  markAccentSelected();

  const picker = document.querySelector("[data-accent-picker]");
  if (picker) {
    const trigger = picker.querySelector("[data-accent-trigger]");
    const menu = picker.querySelector("[data-accent-menu]");
    const editor = picker.querySelector("[data-custom-accent-editor]");
    const sv = editor?.querySelector("[data-sv-surface]");
    const hueInput = editor?.querySelector("[data-hue]");
    const satInput = editor?.querySelector("[data-saturation]");
    const valInput = editor?.querySelector("[data-brightness]");
    const hexInput = editor?.querySelector("[data-hex-input]");
    const hexErr = editor?.querySelector("[data-hex-error]");
    const applyBtn = editor?.querySelector("[data-custom-apply]");

    function setHexValid(ok) {
      hexInput?.setAttribute("aria-invalid", ok ? "false" : "true");
      if (hexErr) hexErr.hidden = ok;
      if (applyBtn) applyBtn.disabled = !ok;
    }

    function renderEditor(hsv, keepInput) {
      if (!editor) return;
      draftHsv = hsv;
      const val = rgbToHex(hsvToRgb(hsv.h, hsv.s, hsv.v));
      editor.style.setProperty("--hue", String(hsv.h));
      editor.style.setProperty("--saturation", `${(100 * hsv.s).toFixed(2)}%`);
      editor.style.setProperty("--top", `${(100 * (1 - hsv.v)).toFixed(2)}%`);
      editor.style.setProperty("--draft", val);
      if (!keepInput && hexInput) hexInput.value = val.toUpperCase();
      for (const [k, v, u] of [["hue", hsv.h, "°"], ["saturation", hsv.s * 100, "%"], ["brightness", hsv.v * 100, "%"]]) {
        const n = String(Math.round(v));
        const inp = editor.querySelector(`[data-${k}]`);
        if (inp) { inp.value = n; inp.setAttribute("aria-valuetext", `${n}${u}`); }
        const txt = editor.querySelector(`[data-${k}-text]`);
        if (txt) txt.textContent = `${n}${u}`;
      }
      setHexValid(true);
      showAccent(val, false);
    }

    function openMenu() {
      if (menu) { menu.removeAttribute("inert"); menu.dataset.open = "1"; }
      picker.removeAttribute("data-editing");
      if (editor) editor.hidden = true;
      trigger?.setAttribute("aria-expanded", "true");
      trigger?.setAttribute("aria-controls", "site-accent-menu");
    }

    function closeEditor() {
      if (draftHsv) { draftHsv = null; showAccent(committedAccent, true); }
      picker.removeAttribute("data-editing");
      if (editor) editor.hidden = true;
      trigger?.setAttribute("aria-controls", "site-accent-menu");
    }

    function closeAll() {
      closeEditor();
      if (menu) { menu.setAttribute("inert", ""); delete menu.dataset.open; }
      trigger?.setAttribute("aria-expanded", "false");
    }

    trigger?.addEventListener("click", (e) => {
      e.stopPropagation();
      if (menu?.dataset.open || (editor && !editor.hidden)) closeAll();
      else openMenu();
    });

    picker.querySelectorAll("[data-accent-value]").forEach((opt) => {
      opt.addEventListener("click", () => {
        const v = opt.dataset.accentValue;
        if (v === "custom") {
          picker.setAttribute("data-editing", "");
          if (menu) { menu.setAttribute("inert", ""); delete menu.dataset.open; }
          trigger?.setAttribute("aria-controls", "site-custom-accent");
          if (editor) editor.hidden = false;
          renderEditor(rgbToHsv(savedCustomRgb, 0), false);
          satInput?.focus();
        } else {
          commitAccent(v);
          closeAll();
        }
      });
    });

    if (sv) {
      let ptrId = null;
      const moveSv = (e) => {
        if (!draftHsv) return;
        const r = sv.getBoundingClientRect();
        if (r.width <= 0 || r.height <= 0) return;
        renderEditor({
          h: draftHsv.h,
          s: Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)),
          v: Math.max(0, Math.min(1, 1 - (e.clientY - r.top) / r.height)),
        }, false);
      };
      sv.addEventListener("pointerdown", (e) => {
        if (!e.isPrimary || e.button !== 0) return;
        e.preventDefault();
        try { sv.setPointerCapture(e.pointerId); } catch {}
        ptrId = e.pointerId;
        satInput?.focus();
        moveSv(e);
      });
      sv.addEventListener("pointermove", (e) => { if (ptrId === e.pointerId) moveSv(e); });
      sv.addEventListener("pointerup", (e) => { if (ptrId === e.pointerId) { moveSv(e); ptrId = null; } });
      sv.addEventListener("lostpointercapture", (e) => { if (ptrId === e.pointerId) ptrId = null; });
    }

    hueInput?.addEventListener("input", () => { if (draftHsv) renderEditor({ ...draftHsv, h: Number(hueInput.value) }, false); });
    satInput?.addEventListener("input", () => { if (draftHsv) renderEditor({ ...draftHsv, s: Number(satInput.value) / 100 }, false); });
    valInput?.addEventListener("input", () => { if (draftHsv) renderEditor({ ...draftHsv, v: Number(valInput.value) / 100 }, false); });
    hexInput?.addEventListener("input", () => {
      if (!draftHsv) return;
      const rgb = parseHexRgb(hexInput.value);
      if (rgb !== null) renderEditor(rgbToHsv(rgb, draftHsv.h), true);
      else setHexValid(false);
    });
    const saveCustom = () => {
      const rgb = parseHexRgb(hexInput?.value || "");
      if (rgb !== null) {
        draftHsv = null;
        commitAccent(rgbToHex(rgb));
        closeAll();
      }
    };
    applyBtn?.addEventListener("click", saveCustom);
    editor?.querySelector("[data-custom-cancel]")?.addEventListener("click", closeAll);
    editor?.querySelector("[data-custom-back]")?.addEventListener("click", () => {
      closeEditor();
      openMenu();
      picker.querySelector('[data-accent-value="custom"]')?.focus();
    });
    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape") { closeAll(); return; }
      if (!draftHsv) return;
      if (e.key === "Enter" && e.target === hexInput && !e.isComposing) { e.preventDefault(); saveCustom(); return; }
      if (e.target?.closest?.("[data-sv-surface]")) {
        const d = e.shiftKey ? 0.1 : 0.01;
        if (e.key === "ArrowRight") { e.preventDefault(); renderEditor({ ...draftHsv, s: Math.min(1, draftHsv.s + d) }, false); }
        else if (e.key === "ArrowLeft") { e.preventDefault(); renderEditor({ ...draftHsv, s: Math.max(0, draftHsv.s - d) }, false); }
        else if (e.key === "ArrowUp") { e.preventDefault(); renderEditor({ ...draftHsv, v: Math.min(1, draftHsv.v + d) }, false); }
        else if (e.key === "ArrowDown") { e.preventDefault(); renderEditor({ ...draftHsv, v: Math.max(0, draftHsv.v - d) }, false); }
      }
    });
    document.addEventListener("click", (e) => { if (!picker.contains(e.target)) closeAll(); });
  }

  // --- Language Switcher ---
  const langBox = document.querySelector("[data-lang]");
  if (langBox) {
    const trig = langBox.querySelector("[data-lang-trigger]");
    const menu = langBox.querySelector("[data-lang-menu]");
    const curPath = location.pathname;
    const isEn = curPath === "/en" || curPath.startsWith("/en/");
    const bare = isEn ? curPath.replace(/^\/en(?=\/|$)/, "") || "/" : curPath;
    langBox.querySelectorAll(".lang-option").forEach((a) => {
      a.href = a.dataset.locale === "en" ? (bare === "/" ? "/en/" : `/en${bare}`) : bare;
    });
    trig?.addEventListener("click", (e) => {
      e.stopPropagation();
      const open = menu.hidden;
      menu.hidden = !open;
      trig.setAttribute("aria-expanded", open ? "true" : "false");
    });
    document.addEventListener("click", (e) => {
      if (!langBox.contains(e.target)) { menu.hidden = true; trig?.setAttribute("aria-expanded", "false"); }
    });
  }

  // --- Copy Actions (exact port of lib.rs copy_actions) ---
  let copySeq = 0;
  document.addEventListener("click", async (e) => {
    const src = e.target?.closest?.("button[data-copy],button[aria-busy=true],[data-close-copy]");
    if (!src) return;
    if (src.hasAttribute("data-close-copy")) { src.closest("dialog")?.close(); return; }
    if (src.getAttribute("aria-busy") === "true") { e.preventDefault(); e.stopImmediatePropagation(); return; }
    const text = src.getAttribute("data-copy");
    if (text === null) return;
    const seq = ++copySeq;
    let ok = false;
    try { await navigator.clipboard.writeText(text); ok = true; } catch {}
    if (seq !== copySeq || !src.isConnected) return;
    if (ok) {
      src.dataset.copied = String(seq);
      const kind = src.dataset.kind;
      const evName = kind === "prompt" ? "kense:copied-prompt" : kind === "command" ? "kense:copied-cmd" : "kense:copied-text";
      document.dispatchEvent(new Event(evName));
      const st = document.getElementById("site-copy-status");
      const en = root.lang?.startsWith("en");
      if (st) st.textContent = kind === "command" ? (en ? "Command copied." : "命令已复制。") : (en ? "Copied to clipboard." : "已复制到剪贴板。");
      setTimeout(() => {
        if (src.dataset.copied === String(seq)) delete src.dataset.copied;
        if (st && copySeq === seq) st.textContent = "";
      }, 2000);
    } else {
      const dlg = document.getElementById("site-manual-copy");
      const ta = dlg?.querySelector("textarea");
      if (dlg && ta) { ta.value = text; if (!dlg.open) dlg.showModal(); ta.focus(); ta.select(); }
    }
  });

  // --- Arm KUI Intro on Navigation (exact port of lib.rs arm_kui_intro) ---
  document.addEventListener("click", (e) => {
    if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    const a = e.target?.closest?.("a[href]");
    if (!a || (a.target && a.target !== "_self")) return;
    let url;
    try { url = new URL(a.href, location.href); } catch { return; }
    if (url.hash || url.origin !== location.origin) return;
    const dest = url.pathname;
    if (dest === "/kui" || dest === "/kui/" || dest === "/en/kui" || dest === "/en/kui/") {
      const cur = location.pathname;
      if (cur.replace(/\/$/, "") !== dest.replace(/\/$/, "") && !cur.startsWith("/kui/") && !cur.startsWith("/en/kui/")) {
        try { sessionStorage.setItem("kui:product-intro:armed", "1"); } catch {}
      }
    }
  });

  // --- Back-to-top Button ---
  const backTop = document.querySelector("[data-back-top]");
  if (backTop) {
    const onScroll = () => {
      const show = window.scrollY > 420;
      backTop.dataset.visible = show ? "1" : "";
      backTop.setAttribute("aria-hidden", show ? "false" : "true");
      backTop.tabIndex = show ? 0 : -1;
    };
    window.addEventListener("scroll", onScroll, { passive: true });
    backTop.addEventListener("click", () => window.scrollTo({ top: 0, behavior: "smooth" }));
    onScroll();
  }
}

// =========================================================================
// Lazy Iframes + Story Paint Handshake
// =========================================================================

function markShellPainted(ifr) {
  const shell = ifr?.closest?.(".kense-gpui-shell, .live-frame, [data-cover-live-shell], [data-preview-screen]");
  if (shell) shell.setAttribute("data-gpui-painted", "1");
}

function hydrateLazyIframes(container = document) {
  const theme = document.documentElement.dataset.theme === "dark" ? "dark" : "light";
  const withTheme = (raw) => {
    try {
      const u = new URL(raw, location.href);
      u.searchParams.set("theme", theme);
      return u.pathname + u.search;
    } catch { return raw; }
  };
  container.querySelectorAll("iframe[data-src]").forEach((f) => {
    if (!f.getAttribute("src") && f.dataset.src) {
      f.src = withTheme(f.dataset.src);
      f.addEventListener("load", syncAllPreviewIframes, { once: true });
    }
  });
  container.querySelectorAll("iframe[src]").forEach((f) => {
    f.addEventListener("load", syncAllPreviewIframes, { once: true });
    try {
      if (f.contentWindow?.kuiPreview?.painted) markShellPainted(f);
      else f.contentWindow?.postMessage({ type: "kui-story-ping" }, "*");
    } catch {}
  });
}

function initStoryPaintHandshake() {
  window.addEventListener("message", (ev) => {
    const msg = ev.data;
    if (!msg || typeof msg !== "object") return;
    if (ev.origin !== location.origin) return;
    if (msg.type === "kui:preview-exit" || msg.type === "kui:story-leave") {
      const expanded = document.querySelector("[data-preview-expanded]");
      const scope = expanded || document;
      const stops = [...scope.querySelectorAll("a[href],button:enabled,input:enabled,select:enabled,summary,iframe,[tabindex='0']")]
        .filter(el => el.tabIndex >= 0 && !el.closest("[inert],[hidden]") && el.getBoundingClientRect().height > 0);
      const index = stops.findIndex(el => el.matches("iframe[data-story]") && el.contentWindow === ev.source);
      if (index < 0) return;
      if (msg.type === "kui:preview-exit") {
        expanded?.querySelector("[data-preview-close]")?.click();
        return;
      }
      const next = index + (msg.back ? -1 : 1);
      stops[expanded ? (next + stops.length) % stops.length : next]?.focus();
      return;
    }
    if (msg.type === "kui-story-painted") {
      document.querySelectorAll("iframe.rust-story, iframe[data-kense-gpui-frame], iframe[data-cover-live-frame]").forEach((ifr) => {
        if (ifr.contentWindow === ev.source) {
          markShellPainted(ifr);
        }
      });
    }
  });
  // Handle fast local iframes that painted before site.js attached its listener + safety reveal fallback
  const pingAll = () => {
    document.querySelectorAll("iframe.rust-story, iframe[data-kense-gpui-frame], iframe[data-cover-live-frame]").forEach((ifr) => {
      try {
        if (ifr.contentWindow?.kuiPreview?.painted) markShellPainted(ifr);
        else ifr.contentWindow?.postMessage({ type: "kui-story-ping" }, "*");
      } catch {}
    });
  };
  pingAll();
  setTimeout(pingAll, 120);
  setTimeout(() => {
    document.querySelectorAll("[data-preview-screen]:not([data-gpui-painted])").forEach((s) => {
      s.setAttribute("data-gpui-painted", "1");
    });
  }, 1200);
}

// =========================================================================
// Docs Stage, Sidebar & Zero-Flash In-Place SPA Router (1:1 port of navigation.rs + docs.rs)
// =========================================================================

let activePreviewAnim = null;
function cancelPreviewAnim() {
  if (activePreviewAnim) {
    try { activePreviewAnim.cancel(); } catch {}
    activePreviewAnim = null;
  }
}

function initDocsStage(container = document) {
  hydrateLazyIframes(container);

  container.querySelectorAll("[data-component-stage]").forEach((stage) => {
    const tabs = [...stage.querySelectorAll("[data-view]")];
    const indicator = stage.querySelector("[data-view-indicator]");
    const panels = [...stage.querySelectorAll("[data-panel]")];
    const slot = stage.querySelector("[data-preview-slot]");
    const modeBtns = [...stage.querySelectorAll("[data-preview-mode]")];
    const previewOpts = stage.querySelector("[data-preview-options]");
    const fsBar = stage.querySelector(".preview-fullscreen-bar");

    function placeIndicator(btn, animate = true) {
      if (!indicator || !btn) return;
      const tabsEl = btn.parentElement;
      if (!tabsEl) return;
      const pr = tabsEl.getBoundingClientRect();
      const br = btn.getBoundingClientRect();
      if (br.width <= 0) return;
      const borderLeft = tabsEl.clientLeft || 0;
      if (!animate) delete indicator.dataset.ready;
      indicator.style.width = `${br.width.toFixed(1)}px`;
      indicator.style.transform = `translate3d(${(br.left - pr.left - borderLeft).toFixed(1)}px, 0, 0)`;
      indicator.style.opacity = "1";
      if (!animate) {
        void indicator.offsetWidth;
        indicator.dataset.ready = "1";
      }
    }

    function setFullscreen(open) {
      cancelPreviewAnim();
      if (open) {
        stage.setAttribute("data-preview-expanded", "");
        stage.setAttribute("role", "dialog");
        stage.setAttribute("aria-modal", "true");
        if (fsBar) fsBar.hidden = false;
        stage.querySelector("[data-preview-close]")?.focus();
      } else {
        stage.removeAttribute("data-preview-expanded");
        stage.removeAttribute("role");
        stage.removeAttribute("aria-modal");
        if (fsBar) fsBar.hidden = true;
        stage.querySelector("[data-preview-expand]")?.focus();
      }
      const ifr = stage.querySelector("iframe");
      if (ifr) {
        requestAnimationFrame(() => {
          try { ifr.contentWindow?.dispatchEvent(new Event("resize")); } catch {}
        });
      }
    }

    tabs.forEach((t) => {
      if (t.dataset.kuiBound) return;
      t.dataset.kuiBound = "1";
      t.addEventListener("click", () => {
        const view = t.dataset.view;
        if (view !== "preview" && stage.hasAttribute("data-preview-expanded")) {
          setFullscreen(false);
        }
        if (previewOpts) previewOpts.hidden = view !== "preview";
        tabs.forEach((b) => { b.setAttribute("aria-selected", b === t ? "true" : "false"); b.tabIndex = b === t ? 0 : -1; });
        panels.forEach((p) => {
          const act = p.dataset.panel === view;
          p.hidden = !act;
          p.classList.toggle("is-active", act);
        });
        placeIndicator(t);
      });
    });

    modeBtns.forEach((b) => {
      if (b.dataset.kuiBound) return;
      b.dataset.kuiBound = "1";
      b.addEventListener("click", () => {
        if (b.disabled || b.getAttribute("aria-disabled") === "true") return;
        const mode = b.dataset.previewMode;
        if (!slot || slot.dataset.previewSize === mode) return;
        const device = slot.querySelector("[data-preview-device]");
        const oldRect = device?.getBoundingClientRect();
        const oldRad = device ? getComputedStyle(device).borderRadius : "";
        cancelPreviewAnim();
        slot.dataset.previewSize = mode;
        modeBtns.forEach((m) => { m.setAttribute("aria-checked", m === b ? "true" : "false"); m.tabIndex = m === b ? 0 : -1; });
        if (device && oldRect && !isReducedMotion() && typeof device.animate === "function") {
          const newRect = device.getBoundingClientRect();
          const newRad = getComputedStyle(device).borderRadius;
          try {
            activePreviewAnim = device.animate(
              {
                width: [`${oldRect.width}px`, `${newRect.width}px`],
                height: [`${oldRect.height}px`, `${newRect.height}px`],
                borderRadius: [oldRad, newRad],
              },
              { duration: 320, easing: "cubic-bezier(.22,1,.36,1)" }
            );
          } catch {}
        }
        const ifr = slot.querySelector("iframe");
        if (ifr) {
          setTimeout(() => {
            try { ifr.contentWindow?.dispatchEvent(new Event("resize")); } catch {}
          }, 60);
        }
      });
    });

    const replayBtn = stage.querySelector("[data-preview-replay]");
    if (replayBtn && !replayBtn.dataset.kuiBound) {
      replayBtn.dataset.kuiBound = "1";
      replayBtn.addEventListener("click", () => {
        const iframe = stage.querySelector("iframe");
        if (!iframe) return;
        try {
          if (iframe.contentWindow?.kuiPreview?.reset) {
            iframe.contentWindow.kuiPreview.reset();
            return;
          }
          iframe.contentWindow?.postMessage({ type: "kui-preview-reset" }, "*");
        } catch {}
      });
    }

    const expBtn = stage.querySelector("[data-preview-expand]");
    if (expBtn && !expBtn.dataset.kuiBound) {
      expBtn.dataset.kuiBound = "1";
      expBtn.addEventListener("click", () => setFullscreen(true));
    }
    const clsBtn = stage.querySelector("[data-preview-close]");
    if (clsBtn && !clsBtn.dataset.kuiBound) {
      clsBtn.dataset.kuiBound = "1";
      clsBtn.addEventListener("click", () => setFullscreen(false));
    }
    if (!stage.dataset.escBound) {
      stage.dataset.escBound = "1";
      document.addEventListener("keydown", (e) => {
        if (e.key === "Escape" && stage.hasAttribute("data-preview-expanded")) {
          setFullscreen(false);
        }
      });
    }

    const syncStageInd = () => placeIndicator(tabs.find((t) => t.getAttribute("aria-selected") === "true") || tabs[0], false);
    syncStageInd();
    requestAnimationFrame(syncStageInd);
    document.fonts?.ready?.then(syncStageInd);
    if (!stage.dataset.resizeBound) {
      stage.dataset.resizeBound = "1";
      window.addEventListener("resize", syncStageInd);
    }
  });

  // View installable source (<details data-item-source>)
  container.querySelectorAll("details[data-item-source]").forEach((det) => {
    if (det.dataset.kuiBound) return;
    det.dataset.kuiBound = "1";
    let loaded = false;
    det.addEventListener("toggle", async () => {
      if (!det.open || loaded) return;
      const id = det.dataset.itemSource;
      const sel = det.querySelector("select");
      const pre = det.querySelector("pre");
      const code = pre?.querySelector("code");
      const st = det.querySelector("p[role=status]");
      if (st) { st.hidden = false; st.textContent = "Loading…"; }
      try {
        const resp = await fetch(`/r/${encodeURIComponent(id)}.json`);
        const item = await resp.json();
        const files = item.files || [];
        if (sel && files.length) {
          sel.innerHTML = "";
          files.forEach((f, idx) => {
            const opt = document.createElement("option");
            opt.value = String(idx);
            opt.textContent = f.path;
            sel.appendChild(opt);
          });
          sel.hidden = false;
          const show = (i) => {
            if (code) code.textContent = files[i]?.content || "";
            if (pre) pre.hidden = false;
          };
          sel.addEventListener("change", () => show(Number(sel.value)));
          show(0);
        }
        if (st) st.hidden = true;
        loaded = true;
      } catch {
        if (st) st.textContent = "Unable to load registry JSON.";
      }
    });
  });

  // Library gallery filter + search
  const libRoot = container.querySelector("[data-library-root]");
  if (libRoot && !libRoot.dataset.kuiBound) {
    libRoot.dataset.kuiBound = "1";
    let activeCat = "all";
    const search = libRoot.querySelector("[data-library-search]");
    const pills = [...libRoot.querySelectorAll("[data-library-filter]")];
    const sections = [...libRoot.querySelectorAll("[data-library-section]")];
    const featured = libRoot.querySelector("[data-library-featured]");
    const empty = libRoot.querySelector("[data-library-empty]");

    function applyFilter() {
      const q = (search?.value || "").trim().toLowerCase();
      if (featured) featured.hidden = activeCat !== "all" || q.length > 0;
      let visibleTotal = 0;
      sections.forEach((sec) => {
        const catOk = activeCat === "all" || sec.dataset.libraryCat === activeCat;
        let vis = 0;
        sec.querySelectorAll("[data-library-card]").forEach((card) => {
          const match = catOk && (!q || (card.dataset.searchTerms || "").includes(q));
          card.hidden = !match;
          if (match) vis++;
        });
        sec.hidden = vis === 0;
        const cnt = sec.querySelector("[data-library-section-count]");
        if (cnt) cnt.textContent = String(vis);
        visibleTotal += vis;
      });
      if (empty) empty.hidden = visibleTotal > 0;
    }
    pills.forEach((p) => p.addEventListener("click", () => {
      activeCat = p.dataset.libraryFilter;
      pills.forEach((x) => x.setAttribute("aria-pressed", x === p ? "true" : "false"));
      applyFilter();
    }));
    search?.addEventListener("input", applyFilter);
  }
}

function initDocsSidebar() {
  const sidebar = document.querySelector("[data-docs-sidebar]");
  if (!sidebar) return;

  const search = sidebar.querySelector("[data-sidebar-search]");
  const navRoot = sidebar.querySelector("[data-nav-root]");
  const navScroll = sidebar.querySelector("[data-nav-scroll]");
  const pill = sidebar.querySelector("[data-nav-pill]");
  const empty = sidebar.querySelector("[data-empty]");

  let pillTimers = [];
  function updatePill(animate = true) {
    const active = sidebar.querySelector('[data-nav-item][aria-current="page"]');
    if (!pill || !navRoot || !active || active.hidden || active.closest("[hidden],[inert]")) {
      if (pill) pill.dataset.hidden = "1";
      return;
    }
    const nr = navRoot.getBoundingClientRect();
    const ar = active.getBoundingClientRect();
    if (ar.width <= 0 || ar.height <= 0) {
      pill.dataset.hidden = "1";
      return;
    }
    const wasHidden = pill.dataset.hidden === "1" || !pill.dataset.ready;
    if (!animate || wasHidden) delete pill.dataset.ready;
    pill.dataset.hidden = "0";
    pill.dataset.guide = "1";
    pill.style.width = `${ar.width.toFixed(1)}px`;
    pill.style.height = `${ar.height.toFixed(1)}px`;
    pill.style.transform = `translate3d(${(ar.left - nr.left).toFixed(1)}px, ${(ar.top - nr.top).toFixed(1)}px, 0)`;
    if (!animate || wasHidden) {
      void pill.offsetWidth;
      pill.dataset.ready = "1";
    }
  }

  function revealActiveRow(animate = true) {
    const active = sidebar.querySelector('[data-nav-item][aria-current="page"]');
    if (!active) return;
    let opened = false;
    for (const sel of ["[data-section]", "[data-group]"]) {
      const shell = active.closest(sel);
      if (shell && shell.dataset.open !== "true") {
        shell.dataset.open = "true";
        shell.querySelector(":scope > button")?.setAttribute("aria-expanded", "true");
        opened = true;
      }
    }
    const scrollToActive = () => {
      if (!navScroll) return;
      const clip = navScroll.getBoundingClientRect();
      const ar = active.getBoundingClientRect();
      if (ar.height <= 0) return;
      const topGuard = clip.top + 64;
      if (ar.top < topGuard) {
        navScroll.scrollTop += ar.top - topGuard;
      } else if (ar.bottom > clip.bottom - 8) {
        navScroll.scrollTop += ar.bottom - clip.bottom + 8;
      }
    };
    scrollToActive();
    updatePill(animate && !opened);
    for (const id of pillTimers) clearTimeout(id);
    pillTimers = [];
    if (opened) {
      for (const ms of [80, 180, 310]) {
        pillTimers.push(setTimeout(() => { scrollToActive(); updatePill(false); }, ms));
      }
    } else if (animate) {
      requestAnimationFrame(() => updatePill(true));
    }
  }
  if (navRoot) {
    navRoot.addEventListener("transitionend", (ev) => {
      if (ev.propertyName === "grid-template-rows") updatePill(false);
    });
  }

  sidebar.querySelectorAll("[data-section-toggle]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const sec = btn.closest("[data-section]");
      const open = sec.dataset.open !== "true";
      sec.dataset.open = open ? "true" : "false";
      btn.setAttribute("aria-expanded", open ? "true" : "false");
      setTimeout(updatePill, 220);
    });
  });

  sidebar.querySelectorAll("[data-group-toggle]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const grp = btn.closest("[data-group]");
      const open = grp.dataset.open !== "true";
      grp.dataset.open = open ? "true" : "false";
      btn.setAttribute("aria-expanded", open ? "true" : "false");
      setTimeout(updatePill, 220);
    });
  });

  if (search) {
    document.addEventListener("keydown", (e) => {
      if (e.key === "/" && !/INPUT|TEXTAREA/.test(document.activeElement?.tagName || "")) {
        e.preventDefault();
        search.focus();
      }
    });
    search.addEventListener("input", () => {
      const q = search.value.trim().toLowerCase();
      let any = false;
      sidebar.querySelectorAll("[data-nav-item]").forEach((row) => {
        const ok = !q || (row.dataset.searchTerms || "").includes(q);
        row.hidden = !ok;
        if (ok) any = true;
      });
      sidebar.querySelectorAll("[data-group]").forEach((grp) => {
        const vis = grp.querySelectorAll("[data-nav-item]:not([hidden])").length;
        grp.hidden = vis === 0;
        const c = grp.querySelector("[data-group-count]");
        if (c) c.textContent = String(vis);
      });
      if (empty) empty.hidden = any;
      updatePill();
    });
  }

  // Zero-Flash In-Place SPA Navigation (1:1 port of upstream navigation.rs):
  // Never removes or reloads the live preview <iframe> or any of its ancestors!
  const stamp = document.querySelector('meta[name="kui-pages"]')?.content;
  const pageLang = document.documentElement.lang?.startsWith("en") ? "en" : "zh";
  let bundlePromise = null;
  let navSeq = 0;

  function getBundle() {
    if (!bundlePromise && stamp) {
      bundlePromise = fetch(`/assets/pages/${stamp}/${pageLang}.json`)
        .then((r) => (r.ok ? r.json() : null))
        .catch(() => null);
    }
    return bundlePromise;
  }

  function parseComponentRoute(pathname) {
    const clean = (pathname || "").replace(/\/+$/, "");
    let lang = "zh";
    let id = null;
    if (clean.startsWith("/en/kui/components/")) {
      lang = "en";
      id = clean.slice("/en/kui/components/".length);
    } else if (clean.startsWith("/kui/components/")) {
      lang = "zh";
      id = clean.slice("/kui/components/".length);
    }
    if (!id || !/^[a-z0-9-]+$/.test(id)) return null;
    return { lang, id };
  }

  function syncAttrs(to, from) {
    for (const name of [...to.getAttributeNames()]) {
      if (!from.hasAttribute(name)) to.removeAttribute(name);
    }
    for (const name of [...from.getAttributeNames()]) {
      const v = from.getAttribute(name);
      if (v !== null && to.getAttribute(name) !== v) to.setAttribute(name, v);
    }
  }

  // Replace siblings around `current` with siblings around `incoming` WITHOUT detaching `current`
  // (WebKit reloads an iframe if ANY ancestor is removed, even temporarily in the same microtask!)
  function swapAround(current, incoming) {
    const host = current.parentNode;
    const src = incoming.parentNode;
    if (!host || !src) return false;
    while (current.previousSibling) host.removeChild(current.previousSibling);
    while (current.nextSibling) host.removeChild(current.nextSibling);
    while (incoming.previousSibling) host.insertBefore(src.firstChild, current);
    while (incoming.nextSibling) host.insertBefore(src.lastChild, current.nextSibling);
    return true;
  }

  function mountInPlace(currentArticle, incomingArticle, id, lang) {
    const frame = currentArticle.querySelector("[data-preview-slot] iframe");
    const nextFrame = incomingArticle.querySelector("[data-preview-slot] iframe");
    if (!frame || !nextFrame) return false;

    const curSrc = frame.getAttribute("src") || frame.dataset.src;
    const nextSrc = nextFrame.getAttribute("src") || nextFrame.dataset.src;
    if (!curSrc || !nextSrc) return false;
    try {
      const u1 = new URL(curSrc, location.href);
      const u2 = new URL(nextSrc, location.href);
      if (u1.pathname !== u2.pathname) return false;
    } catch {
      return false;
    }

    const path = [];
    let a = frame;
    let b = nextFrame;
    while (a && b && a !== currentArticle) {
      if (a.tagName !== b.tagName) return false;
      path.push([a, b]);
      a = a.parentElement;
      b = b.parentElement;
    }
    if (a !== currentArticle || b !== incomingArticle) return false;

    for (let i = 0; i < path.length; i++) {
      const [curNode, incNode] = path[i];
      if (i !== 0) syncAttrs(curNode, incNode);
      if (!swapAround(curNode, incNode)) return false;
    }
    syncAttrs(currentArticle, incomingArticle);

    for (const key of ["aria-label", "class", "data-story", "data-story-key", "data-lang"]) {
      const val = nextFrame.getAttribute(key);
      if (val !== null) frame.setAttribute(key, val);
    }
    frame.style.removeProperty("height");

    const theme = document.documentElement.dataset.theme === "dark" ? "dark" : "light";
    const accent = document.documentElement.dataset.accent || "neutral";
    try {
      if (frame.contentWindow?.kuiPreview?.show) {
        frame.contentWindow.kuiPreview.show(id, lang, { theme, accent });
      } else {
        frame.contentWindow?.postMessage({ type: "kui-story-config", story: id, theme, accent, lang }, "*");
      }
    } catch {}
    return true;
  }

  async function navigateComponent(url, id, push) {
    const seq = ++navSeq;
    try {
      const bundle = await getBundle();
      if (seq !== navSeq) return;
      const raw = bundle?.[id];
      if (!raw) throw new Error("missing bundle fragment");
      const frag = JSON.parse(raw);
      const tpl = document.createElement("template");
      tpl.innerHTML = frag.html;
      const incoming = tpl.content.querySelector("article.doc");
      const current = document.querySelector("article.doc");
      if (!incoming || !current) throw new Error("missing article");

      // Preserve the live preview iframe in-place so zero white flash ever happens!
      const preserved = mountInPlace(current, incoming, id, pageLang);
      if (!preserved) {
        const mainPad = document.querySelector(".docs-main .docs-pad");
        if (!mainPad) throw new Error("missing mainPad");
        mainPad.innerHTML = frag.html;
      }

      if (push) {
        history.pushState({ id }, "", url.href);
        window.scrollTo({ top: 0 });
      }
      document.title = `${frag.title} · KUI`;
      const descMeta = document.querySelector('meta[name="description"]');
      if (descMeta && frag.description) descMeta.setAttribute("content", frag.description);
      const canon = document.querySelector('link[rel="canonical"]');
      if (canon) canon.setAttribute("href", `https://kense-labs.github.io${url.pathname}`);

      sidebar.querySelectorAll('[data-nav-item][aria-current="page"]').forEach((el) => el.removeAttribute("aria-current"));
      const sideLink = sidebar.querySelector(`[data-nav-item][data-doc-id="${id}"]`);
      if (sideLink) sideLink.setAttribute("aria-current", "page");
      revealActiveRow();
      initDocsStage(current.parentElement || document);
      document.dispatchEvent(new Event("kui:navigated"));
    } catch {
      if (seq === navSeq) {
        if (push) location.assign(url.href);
        else location.reload();
      }
    }
  }

  // Preload locale bundle immediately on component pages so sidebar clicks swap in <1ms!
  if (stamp && parseComponentRoute(location.pathname)) {
    getBundle();
  }

  document.addEventListener("click", (e) => {
    if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    const link = e.target?.closest?.("a[href]");
    if (!link || link.hasAttribute("download") || (link.target && link.target !== "_self")) return;
    let url;
    try { url = new URL(link.href, location.href); } catch { return; }
    if (url.origin !== location.origin || url.search || url.hash) return;
    const parsed = parseComponentRoute(url.pathname);
    if (!parsed || parsed.lang !== pageLang) return;
    if (!document.querySelector("article.doc [data-preview-slot] iframe")) return;
    // CRITICAL: preventDefault() SYNCHRONOUSLY before any async work!
    e.preventDefault();
    if (url.pathname.replace(/\/+$/, "") === location.pathname.replace(/\/+$/, "")) return;
    navigateComponent(url, parsed.id, true);
  });

  window.addEventListener("popstate", () => {
    const parsed = parseComponentRoute(location.pathname);
    if (parsed && parsed.lang === pageLang && document.querySelector("article.doc [data-preview-slot] iframe")) {
      navigateComponent(new URL(location.href), parsed.id, false);
    }
  });

  revealActiveRow(false);
  requestAnimationFrame(() => revealActiveRow(false));
  document.fonts?.ready?.then(() => updatePill(false));
  window.addEventListener("resize", () => updatePill(false));
}

// =========================================================================
// Cover Live Flagship Tabs
// =========================================================================

function initCoverLiveTabs() {
  const cover = document.querySelector(".kui-cover-page");
  if (!cover) return;

  const tabsWrap = cover.querySelector("[data-cover-tabs]");
  const tabs = [...cover.querySelectorAll("[data-cover-story]")];
  const frame = cover.querySelector("[data-cover-live-frame]");
  const openLinks = [...cover.querySelectorAll("[data-cover-open-link]")];
  const shell = cover.querySelector("[data-cover-live-shell]");
  const stageTitle = cover.querySelector("[data-cover-stage-title]");
  const stageCopy = cover.querySelector("[data-cover-stage-copy]");

  function syncCoverInd() {
    if (!tabsWrap) return;
    const btn = tabsWrap.querySelector('.live-tab[aria-pressed="true"]') || tabs[0];
    if (!btn) return;
    const br = tabsWrap.getBoundingClientRect();
    const ar = btn.getBoundingClientRect();
    if (br.width > 0 && ar.width > 0) {
      const x = ar.left - br.left - (tabsWrap.clientLeft || 0);
      const y = ar.top - br.top - (tabsWrap.clientTop || 0);
      tabsWrap.style.setProperty("--cover-tab-x", `${x.toFixed(1)}px`);
      tabsWrap.style.setProperty("--cover-tab-y", `${y.toFixed(1)}px`);
      tabsWrap.style.setProperty("--cover-tab-w", `${ar.width.toFixed(1)}px`);
      tabsWrap.style.setProperty("--cover-tab-h", `${ar.height.toFixed(1)}px`);
      tabsWrap.setAttribute("data-indicator-ready", "");
    }
  }

  if (frame) {
    frame.addEventListener("load", () => {
      const st = frame.dataset.story;
      if (st && frame.contentWindow) {
        const theme = document.documentElement.dataset.theme === "dark" ? "dark" : "light";
        const accent = document.documentElement.dataset.accent || "neutral";
        const lang = document.documentElement.lang?.startsWith("en") ? "en" : "zh";
        frame.contentWindow.postMessage({ type: "kui-preview-config", story: st, theme, accent, lang }, "*");
      }
    });
  }

  tabs.forEach((btn) => {
    btn.addEventListener("click", () => {
      tabs.forEach((b) => b.setAttribute("aria-pressed", b === btn ? "true" : "false"));
      if (tabsWrap) tabsWrap.setAttribute("data-indicator-animate", "");
      syncCoverInd();
      if (shell) shell.dataset.activeStory = btn.dataset.coverStory;
      if (frame && btn.dataset.coverSrc) {
        frame.dataset.story = btn.dataset.coverStory;
        frame.dataset.storyKey = btn.dataset.coverStory;
        if (frame.getAttribute("src") && frame.contentWindow) {
          const theme = document.documentElement.dataset.theme === "dark" ? "dark" : "light";
          const accent = document.documentElement.dataset.accent || "neutral";
          const lang = document.documentElement.lang?.startsWith("en") ? "en" : "zh";
          frame.contentWindow.postMessage({ type: "kui-preview-config", story: btn.dataset.coverStory, theme, accent, lang }, "*");
        } else {
          frame.src = btn.dataset.coverSrc;
        }
      }
      openLinks.forEach((a) => { if (btn.dataset.coverHref) a.href = btn.dataset.coverHref; });
      if (stageTitle && btn.dataset.coverTitle) stageTitle.textContent = btn.dataset.coverTitle;
      if (stageCopy && btn.dataset.coverStory) {
        const cmd = `kui add ${btn.dataset.coverStory}`;
        stageCopy.setAttribute("data-copy", cmd);
        const codeEl = stageCopy.querySelector("code");
        if (codeEl) codeEl.textContent = cmd;
      }
    });
  });

  syncCoverInd();
  requestAnimationFrame(syncCoverInd);
  document.fonts?.ready?.then(syncCoverInd);
  if (tabsWrap && "ResizeObserver" in window) {
    new ResizeObserver(syncCoverInd).observe(tabsWrap);
  }
  window.addEventListener("resize", syncCoverInd);
}

// =========================================================================
// Company & KWork Interactive Tabs, Scroll Reveals, Parallax, Copy Springs & 3D Tilt
// =========================================================================

function initCompanyAndKworkControls() {
  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  const pageRoot = document.querySelector(".kense-home, .kwork-page") || document.documentElement;

  // Scroll reveal + stagger + flow activation (exact port of workbench.rs & kwork.rs)
  const reveals = [...document.querySelectorAll(".kense-reveal")];
  if (reveals.length && !reducedMq?.matches && "IntersectionObserver" in window) {
    pageRoot.setAttribute("data-reveal-ready", "");
    const io = new IntersectionObserver((entries) => {
      entries.forEach((e) => {
        if (e.isIntersecting) { e.target.classList.add("is-visible"); io.unobserve(e.target); }
      });
    }, { rootMargin: "0px 0px -40px 0px", threshold: 0.05 });
    reveals.forEach((el) => {
      const parent = el.parentElement;
      if (parent && parent.matches(".kense-bento,.kense-future-grid,.kense-access-routes")) {
        let idx = 0;
        let prev = el.previousElementSibling;
        while (prev) { idx++; prev = prev.previousElementSibling; }
        el.style.setProperty("--reveal-delay", `${(idx % 4) * 65}ms`);
      }
      const r = el.getBoundingClientRect();
      if (r.top < window.innerHeight * 0.96) el.classList.add("is-visible");
      else io.observe(el);
    });
  } else {
    reveals.forEach((el) => el.classList.add("is-visible"));
  }

  // Gate continuous SVG relief & topology animations to viewport intersection
  const flows = [...document.querySelectorAll("[data-kense-flow],[data-kense-bento]")];
  if (flows.length && "IntersectionObserver" in window) {
    const flowIo = new IntersectionObserver((entries) => {
      const allow = !reducedMq?.matches;
      entries.forEach((e) => {
        if (allow && e.isIntersecting) e.target.setAttribute("data-flow-running", "");
        else e.target.removeAttribute("data-flow-running");
      });
    });
    flows.forEach((el) => flowIo.observe(el));
  }

  // Hero optical pointer parallax (`--hero-px`, `--hero-py`)
  const hero = document.querySelector("[data-kense-hero]");
  const optics = hero?.querySelector("[data-kense-optics]");
  if (hero && optics) {
    hero.addEventListener("pointermove", (e) => {
      if (e.pointerType === "touch" || reducedMq?.matches) return;
      const r = hero.getBoundingClientRect();
      if (r.width > 0 && r.height > 0) {
        const px = 20 * ((e.clientX - r.left) / r.width - 0.5);
        const py = 14 * ((e.clientY - r.top) / r.height - 0.5);
        optics.style.setProperty("--hero-px", `${px.toFixed(1)}px`);
        optics.style.setProperty("--hero-py", `${py.toFixed(1)}px`);
      }
    });
    hero.addEventListener("pointerleave", () => {
      optics.style.setProperty("--hero-px", "0px");
      optics.style.setProperty("--hero-py", "0px");
    });
  }

  // Tactile copy-button spring bounce ([data-spring-copy])
  const copySprings = [];
  let copyRaf = 0, copyLast = 0;
  function tickCopySprings(now) {
    copyRaf = 0;
    if (reducedMq?.matches || !copySprings.length) {
      copySprings.forEach((s) => s.el.style.removeProperty("transform"));
      copySprings.length = 0; copyLast = 0; return;
    }
    const dt = copyLast ? Math.max(0.001, Math.min(0.04, (now - copyLast) / 1000)) : 0.016;
    copyLast = now;
    const k = 420, c = 2 * Math.sqrt(k);
    for (let i = copySprings.length - 1; i >= 0; i--) {
      const s = copySprings[i];
      s.v += (-k * s.y - c * s.v) * dt;
      s.y += s.v * dt;
      if (Math.abs(s.y) < 0.08 && Math.abs(s.v) < 1.2) {
        s.el.style.removeProperty("transform");
        copySprings.splice(i, 1);
      } else {
        s.el.style.transform = `translate3d(0,${s.y.toFixed(2)}px,0)`;
      }
    }
    if (copySprings.length) copyRaf = requestAnimationFrame(tickCopySprings);
    else copyLast = 0;
  }
  document.addEventListener("click", (e) => {
    if (reducedMq?.matches) return;
    const btn = e.target?.closest?.("[data-spring-copy]");
    if (!btn) return;
    const ex = copySprings.find((s) => s.el === btn);
    if (ex) ex.v += 185; else copySprings.push({ el: btn, y: 0, v: 185 });
    if (!copyRaf) copyRaf = requestAnimationFrame(tickCopySprings);
  });

  // Kense Workbench Tabs ([data-kense-tabs]) — exact CSS-var indicator + keyboard + hash sync
  document.querySelectorAll("[data-kense-tabs]").forEach((bar) => {
    const tabs = [...bar.querySelectorAll("[data-kense-tab]")];
    const scope = bar.closest("section") || document;
    const panels = [...scope.querySelectorAll("[data-kense-panel]")];
    const order = tabs.map((t) => t.dataset.kenseTab);

    function syncInd() {
      const btn = bar.querySelector(".kense-tab.is-active") || tabs[0];
      if (!btn) return;
      const br = bar.getBoundingClientRect();
      const ar = btn.getBoundingClientRect();
      if (br.width > 0 && ar.width > 0) {
        const x = ar.left - br.left - (bar.clientLeft || 0);
        const y = ar.top - br.top - (bar.clientTop || 0);
        bar.style.setProperty("--tab-x", `${x.toFixed(1)}px`);
        bar.style.setProperty("--tab-y", `${y.toFixed(1)}px`);
        bar.style.setProperty("--tab-w", `${ar.width.toFixed(1)}px`);
        bar.style.setProperty("--tab-h", `${ar.height.toFixed(1)}px`);
        bar.setAttribute("data-indicator-ready", "");
      }
    }

    const scopeFrame = scope.querySelector("[data-kense-gpui-frame]");
    if (scopeFrame) {
      scopeFrame.addEventListener("load", () => {
        const st = scopeFrame.dataset.story;
        if (st && scopeFrame.contentWindow) {
          const theme = document.documentElement.dataset.theme === "dark" ? "dark" : "light";
          const accent = document.documentElement.dataset.accent || "neutral";
          const lang = document.documentElement.lang?.startsWith("en") ? "en" : "zh";
          scopeFrame.contentWindow.postMessage({ type: "kui-preview-config", story: st, theme, accent, lang }, "*");
        }
      });
    }

    function activate(key, focusTab, animate) {
      const btn = tabs.find((t) => t.dataset.kenseTab === key);
      if (!btn) return;
      if (animate) bar.setAttribute("data-indicator-animate", "");
      tabs.forEach((t) => {
        const act = t === btn;
        t.classList.toggle("is-active", act);
        t.setAttribute("aria-selected", act ? "true" : "false");
        t.setAttribute("tabindex", act ? "0" : "-1");
      });
      if (focusTab) btn.focus();
      syncInd();
      panels.forEach((p) => {
        const act = p.dataset.kensePanel === key;
        p.hidden = !act;
        p.classList.toggle("is-active", act);
        if (act) hydrateLazyIframes(p);
      });
      const frame = scopeFrame || scope.querySelector("[data-kense-gpui-frame]");
      if (frame && btn.dataset.gpuiStory) {
        const shell = frame.closest(".kense-gpui-shell");
        if (shell) shell.dataset.activeStory = btn.dataset.gpuiStory;
        const theme = document.documentElement.dataset.theme === "dark" ? "dark" : "light";
        const accent = document.documentElement.dataset.accent || "neutral";
        const lang = document.documentElement.lang?.startsWith("en") ? "en" : "zh";
        frame.dataset.story = btn.dataset.gpuiStory;
        frame.dataset.storyKey = btn.dataset.gpuiStory;
        const base = (frame.dataset.src || frame.getAttribute("src") || "/stories/v/kui-k/").split("?")[0];
        const nextUrl = `${base}?story=${encodeURIComponent(btn.dataset.gpuiStory)}&lang=${lang}`;
        if (frame.getAttribute("src") && frame.contentWindow) {
          frame.contentWindow.postMessage({ type: "kui-preview-config", story: btn.dataset.gpuiStory, theme, accent, lang }, "*");
        } else {
          frame.dataset.src = nextUrl;
          frame.src = nextUrl;
        }
      }
    }

    tabs.forEach((btn) => {
      btn.addEventListener("click", () => activate(btn.dataset.kenseTab, false, true));
      btn.addEventListener("keydown", (e) => {
        if (e.defaultPrevented || e.isComposing) return;
        const cur = order.indexOf(btn.dataset.kenseTab);
        let next = -1;
        if (e.key === "ArrowRight") next = (cur + 1) % order.length;
        else if (e.key === "ArrowLeft") next = (cur + order.length - 1) % order.length;
        else if (e.key === "Home") next = 0;
        else if (e.key === "End") next = order.length - 1;
        if (next >= 0) { e.preventDefault(); activate(order[next], true, true); }
      });
    });

    const syncHash = () => {
      const h = location.hash;
      const map = { "#experience": "gateway", "#experience-gateway": "gateway", "#experience-sandbox": "sandbox", "#experience-interface": "interface", "#experience-klang": "klang" };
      if (map[h]) activate(map[h], false, false);
    };
    window.addEventListener("hashchange", syncHash);
    syncHash();
    syncInd();
    requestAnimationFrame(syncInd);
    document.fonts?.ready?.then(syncInd);
    if ("ResizeObserver" in window) new ResizeObserver(syncInd).observe(bar);
    window.addEventListener("resize", syncInd);
  });

  // KWork Office tabs & Terminal tabs — exact CSS-var indicator + keyboard nav
  document.querySelectorAll("[data-kwork-office-tabs]").forEach((bar) => {
    const tabs = [...bar.querySelectorAll("[data-kwork-office-tab]")];
    const scope = bar.closest("section") || document;
    const panels = [...scope.querySelectorAll("[data-kwork-office-panel]")];
    const order = tabs.map((t) => t.dataset.kworkOfficeTab);

    const syncOfficeInd = () => {
      const b = bar.querySelector(".kwork-office-tab.is-active") || tabs[0];
      if (!b) return;
      const br = bar.getBoundingClientRect(), ar = b.getBoundingClientRect();
      if (br.width > 0 && ar.width > 0) {
        const x = Math.max(0, ar.left - br.left - (bar.clientLeft || 1));
        bar.style.setProperty("--office-x", `${x.toFixed(1)}px`);
        bar.style.setProperty("--office-w", `${ar.width.toFixed(1)}px`);
        bar.setAttribute("data-indicator-ready", "");
      }
    };
    const activateOffice = (k, focusTab, animate) => {
      const b = tabs.find((t) => t.dataset.kworkOfficeTab === k);
      if (!b) return;
      if (animate) bar.setAttribute("data-indicator-animate", "");
      tabs.forEach((t) => {
        const act = t === b;
        t.classList.toggle("is-active", act);
        t.setAttribute("aria-selected", act ? "true" : "false");
        t.setAttribute("tabindex", act ? "0" : "-1");
      });
      if (focusTab) b.focus();
      panels.forEach((p) => {
        const act = p.dataset.kworkOfficePanel === k;
        p.hidden = !act;
        p.classList.toggle("is-active", act);
      });
      syncOfficeInd();
    };
    tabs.forEach((b) => {
      b.addEventListener("click", () => activateOffice(b.dataset.kworkOfficeTab, false, true));
      b.addEventListener("keydown", (e) => {
        if (e.defaultPrevented || e.isComposing) return;
        const cur = order.indexOf(b.dataset.kworkOfficeTab);
        let next = -1;
        if (e.key === "ArrowRight") next = (cur + 1) % order.length;
        else if (e.key === "ArrowLeft") next = (cur + order.length - 1) % order.length;
        else if (e.key === "Home") next = 0;
        else if (e.key === "End") next = order.length - 1;
        if (next >= 0) { e.preventDefault(); activateOffice(order[next], true, true); }
      });
    });
    syncOfficeInd();
    requestAnimationFrame(syncOfficeInd);
    document.fonts?.ready?.then(syncOfficeInd);
    if ("ResizeObserver" in window) new ResizeObserver(syncOfficeInd).observe(bar);
    window.addEventListener("resize", syncOfficeInd);
  });

  document.querySelectorAll("[data-kwork-term-tab]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const term = btn.closest("[data-kwork-terminal]") || document;
      const k = btn.dataset.kworkTermTab;
      term.querySelectorAll("[data-kwork-term-tab]").forEach((b) => b.setAttribute("aria-selected", b === btn ? "true" : "false"));
      term.querySelectorAll("[data-kwork-term-pane]").forEach((p) => { p.hidden = p.dataset.kworkTermPane !== k; });
    });
  });

  // Subtle 3D tilt hover on non-solid cards
  document.querySelectorAll("[data-kense-tilt], [data-kwork-tilt]").forEach((card) => {
    card.addEventListener("pointermove", (e) => {
      const r = card.getBoundingClientRect();
      const px = (e.clientX - r.left) / r.width - 0.5;
      const py = (e.clientY - r.top) / r.height - 0.5;
      card.style.setProperty("--tilt-rx", `${(-py * 3.8).toFixed(2)}deg`);
      card.style.setProperty("--tilt-ry", `${(px * 4.2).toFixed(2)}deg`);
      card.style.setProperty("--spot-x", `${((px + 0.5) * 100).toFixed(1)}%`);
      card.style.setProperty("--spot-y", `${((py + 0.5) * 100).toFixed(1)}%`);
    });
    card.addEventListener("pointerleave", () => {
      card.style.setProperty("--tilt-rx", "0deg");
      card.style.setProperty("--tilt-ry", "0deg");
    });
  });

  // Hydrate any remaining lazy iframes AFTER hash-based tab sync has chosen the right initial story
  hydrateLazyIframes(document);
}

// =========================================================================
// Multi-Page Editorial Product Documentation (`/docs/*`)
// Tabs (incl. nested), Copy-Page dropdown, Cmd+K Global Search, Feedback & TOC
// =========================================================================

function initProductDocs() {
  const root = document.querySelector("[data-kpd-root]");
  if (!root) return;

  // 1. Interactive Underline Tabs (supports nested tabs + optional synced groups)
  const activateTab = (tabRoot, idx, broadcast = true) => {
    const list = tabRoot.querySelector(":scope > .kpd-tab-list");
    if (!list) return;
    const btns = [...list.querySelectorAll(":scope > [data-kpd-tab-idx]")];
    const panels = [...tabRoot.querySelectorAll(":scope > [data-kpd-tab-panel]")];
    if (!btns.length) return;
    const clamped = Math.max(0, Math.min(idx, btns.length - 1));
    btns.forEach((b, i) => {
      const sel = i === clamped;
      b.setAttribute("aria-selected", sel ? "true" : "false");
      b.tabIndex = sel ? 0 : -1;
    });
    panels.forEach((p, i) => { p.hidden = i !== clamped; });
    const grp = tabRoot.dataset.kpdTabGroup;
    if (broadcast && grp) {
      root.querySelectorAll(`[data-kpd-tabs][data-kpd-tab-group="${CSS.escape(grp)}"]`).forEach((other) => {
        if (other !== tabRoot) activateTab(other, clamped, false);
      });
    }
  };

  root.querySelectorAll("[data-kpd-tabs]").forEach((tabRoot) => {
    const list = tabRoot.querySelector(":scope > .kpd-tab-list");
    if (!list) return;
    const btns = [...list.querySelectorAll(":scope > [data-kpd-tab-idx]")];
    btns.forEach((btn, i) => {
      btn.addEventListener("click", () => activateTab(tabRoot, i));
      btn.addEventListener("keydown", (e) => {
        let next = -1;
        if (e.key === "ArrowRight") next = (i + 1) % btns.length;
        else if (e.key === "ArrowLeft") next = (i - 1 + btns.length) % btns.length;
        else if (e.key === "Home") next = 0;
        else if (e.key === "End") next = btns.length - 1;
        if (next >= 0) {
          e.preventDefault();
          activateTab(tabRoot, next);
          btns[next]?.focus();
        }
      });
    });
  });

  // 2. Copy-Page Split Dropdown Menu
  const cpWrap = root.querySelector("[data-kpd-copy-menu]");
  if (cpWrap) {
    const toggle = cpWrap.querySelector("[data-kpd-cp-toggle]");
    const menu = cpWrap.querySelector("[data-kpd-cp-menu]");
    const closeCp = () => {
      if (!menu) return;
      menu.hidden = true;
      toggle?.setAttribute("aria-expanded", "false");
    };
    toggle?.addEventListener("click", (e) => {
      e.stopPropagation();
      if (!menu) return;
      const open = menu.hidden;
      menu.hidden = !open;
      toggle.setAttribute("aria-expanded", open ? "true" : "false");
    });
    menu?.addEventListener("click", () => closeCp());
    document.addEventListener("click", (e) => { if (!cpWrap.contains(e.target)) closeCp(); });
    document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeCp(); });
  }

  // 3. Feedback Widget ("Was this page helpful?")
  const fb = root.querySelector("[data-kpd-feedback]");
  if (fb) {
    const btns = [...fb.querySelectorAll("[data-kpd-fb]")];
    const thanks = fb.querySelector("[data-kpd-fb-thanks]");
    const key = `kpd-fb:${location.pathname}`;
    const applyVote = (v) => {
      btns.forEach((b) => b.classList.toggle("is-selected", b.dataset.kpdFb === v));
      if (thanks) thanks.hidden = false;
    };
    try {
      const saved = sessionStorage.getItem(key);
      if (saved === "yes" || saved === "no") applyVote(saved);
    } catch {}
    btns.forEach((b) => {
      b.addEventListener("click", () => {
        const v = b.dataset.kpdFb;
        try { sessionStorage.setItem(key, v); } catch {}
        applyVote(v);
      });
    });
  }

  // 4. Global Cmd+K / Ctrl+K Full-Text Documentation Search Modal
  const modal = document.querySelector("[data-kpd-search-modal]");
  const openers = [...document.querySelectorAll("[data-kpd-search-open]")];
  if (modal) {
    const input = modal.querySelector("[data-kpd-modal-input]");
    const resBox = modal.querySelector("[data-kpd-modal-results]");
    const lang = modal.dataset.lang === "en" ? "en" : "zh";
    let indexData = null;
    let loading = null;
    let selectedIdx = 0;

    const loadIndex = async () => {
      if (indexData) return indexData;
      if (!loading) {
        loading = fetch(`/assets/docs-search-${lang}.json`)
          .then((r) => (r.ok ? r.json() : []))
          .then((arr) => { indexData = Array.isArray(arr) ? arr : []; return indexData; })
          .catch(() => { indexData = []; return []; });
      }
      return loading;
    };

    const renderResults = (query) => {
      if (!resBox) return;
      const q = (query || "").trim().toLowerCase();
      const items = indexData || [];
      let matched = items;
      if (q) {
        const terms = q.split(/\s+/).filter(Boolean);
        matched = items
          .map((it) => {
            const hay = `${it.p} ${it.pn} ${it.t} ${it.n} ${it.s} ${it.b || ""}`.toLowerCase();
            if (!terms.every((t) => hay.includes(t))) return null;
            let score = 0;
            if (it.t.toLowerCase().includes(q)) score += 10;
            if (it.pn.toLowerCase().includes(q) || it.p === q) score += 8;
            if (it.n.toLowerCase().includes(q)) score += 6;
            if (it.s.toLowerCase().includes(q)) score += 4;
            score += terms.length;
            return { it, score };
          })
          .filter(Boolean)
          .sort((a, b) => b.score - a.score)
          .map((x) => x.it);
      } else {
        matched = items.slice(0, 14);
      }

      resBox.textContent = "";
      if (!matched.length) {
        const empty = document.createElement("div");
        empty.className = "kpd-sm-empty";
        empty.textContent = lang === "en" ? "No matching documentation pages found." : "未找到匹配的文档页面，请换个关键词试试。";
        resBox.appendChild(empty);
        selectedIdx = 0;
        return;
      }

      selectedIdx = 0;
      matched.slice(0, 18).forEach((it, idx) => {
        const a = document.createElement("a");
        a.className = "kpd-sm-item" + (idx === 0 ? " is-selected" : "");
        a.href = it.u;
        a.role = "option";
        const top = document.createElement("div");
        top.className = "kpd-sm-item-top";
        const badge = document.createElement("span");
        badge.className = "kpd-sm-prod";
        badge.textContent = it.pn;
        const title = document.createElement("span");
        title.className = "kpd-sm-title";
        title.textContent = it.t;
        top.append(badge, title);
        const snip = document.createElement("div");
        snip.className = "kpd-sm-snip";
        snip.textContent = it.s;
        a.append(top, snip);
        a.addEventListener("mouseenter", () => {
          selectedIdx = idx;
          resBox.querySelectorAll(".kpd-sm-item").forEach((el, j) => el.classList.toggle("is-selected", j === idx));
        });
        resBox.appendChild(a);
      });
    };

    const openModal = async () => {
      if (!modal.open) modal.showModal();
      if (input) { input.focus(); input.select(); }
      await loadIndex();
      renderResults(input?.value || "");
    };

    openers.forEach((btn) => btn.addEventListener("click", openModal));
    input?.addEventListener("input", () => renderResults(input.value));
    input?.addEventListener("keydown", (e) => {
      const rows = [...(resBox?.querySelectorAll(".kpd-sm-item") || [])];
      if (!rows.length) return;
      if (e.key === "ArrowDown") {
        e.preventDefault();
        selectedIdx = (selectedIdx + 1) % rows.length;
        rows.forEach((el, j) => el.classList.toggle("is-selected", j === selectedIdx));
        rows[selectedIdx]?.scrollIntoView({ block: "nearest" });
      } else if (e.key === "ArrowUp") {
        e.preventDefault();
        selectedIdx = (selectedIdx - 1 + rows.length) % rows.length;
        rows.forEach((el, j) => el.classList.toggle("is-selected", j === selectedIdx));
        rows[selectedIdx]?.scrollIntoView({ block: "nearest" });
      } else if (e.key === "Enter") {
        const target = rows[selectedIdx];
        if (target?.href) {
          e.preventDefault();
          modal.close();
          location.href = target.href;
        }
      }
    });
    modal.addEventListener("click", (e) => { if (e.target === modal) modal.close(); });
    document.addEventListener("keydown", (e) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        if (modal.open) modal.close(); else openModal();
      } else if (e.key === "/" && !e.metaKey && !e.ctrlKey && !e.altKey) {
        const t = e.target;
        if (t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.isContentEditable)) return;
        e.preventDefault();
        openModal();
      }
    });
  }

  // 5. Right Sticky TOC Scroll-Spy (`≡ 在此页面`)
  const headings = [...root.querySelectorAll("[data-kpd-heading]")];
  const tocLinks = [...root.querySelectorAll("[data-kpd-toc-link]")];
  if (!headings.length || !tocLinks.length) return;

  let activeId = "";
  const setActive = (id) => {
    if (!id || id === activeId) return;
    activeId = id;
    tocLinks.forEach((a) => {
      a.classList.toggle("is-active", a.dataset.kpdTocLink === id);
    });
  };

  const syncFromScroll = () => {
    const threshold = 136;
    let current = headings[0].dataset.kpdHeading;
    for (const h of headings) {
      if (h.getBoundingClientRect().top <= threshold) {
        current = h.dataset.kpdHeading;
      } else {
        break;
      }
    }
    setActive(current);
  };

  if ("IntersectionObserver" in window) {
    const io = new IntersectionObserver(() => syncFromScroll(), {
      rootMargin: "-108px 0px -60% 0px",
      threshold: [0, 0.25, 0.5],
    });
    headings.forEach((h) => io.observe(h));
  }
  window.addEventListener("scroll", syncFromScroll, { passive: true });
  window.addEventListener("hashchange", () => {
    const h = location.hash.replace(/^#/, "");
    if (h) setActive(h);
  });
  tocLinks.forEach((a) => {
    a.addEventListener("click", () => {
      if (a.dataset.kpdTocLink) setActive(a.dataset.kpdTocLink);
    });
  });

  const initialHash = location.hash.replace(/^#/, "");
  if (initialHash && headings.some((h) => h.dataset.kpdHeading === initialHash)) {
    setActive(initialHash);
  } else {
    syncFromScroll();
  }
}

// =========================================================================
// Arm Product Intro Animation on Cross-Section Navigation (1:1 port of lib.rs)
// =========================================================================

function armProductIntros() {
  if (document.documentElement.hasAttribute("data-intro-arm-bound")) return;
  document.documentElement.setAttribute("data-intro-arm-bound", "");
  document.addEventListener("click", (event) => {
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    const target = event.target;
    const anchor = target?.closest?.("a[href]");
    if (!anchor) return;
    const tAttr = anchor.getAttribute("target") || "";
    if (tAttr && tAttr !== "_self") return;
    let url;
    try { url = new URL(anchor.href, location.href); } catch { return; }
    if (url.hash) return;
    const dest = url.pathname;
    if (dest === "/klang" || dest.startsWith("/klang/")) {
      try { sessionStorage.setItem("klang:product-intro:armed", "1"); } catch {}
      try {
        const theme = localStorage.getItem("theme");
        if (theme) localStorage.setItem("k-docs-theme", theme);
      } catch {}
      return;
    }
    if (url.origin !== location.origin) return;
    if (dest !== "/kui" && dest !== "/kui/" && dest !== "/en/kui" && dest !== "/en/kui/") return;
    const cur = location.pathname || "";
    if (cur.replace(/\/+$/, "") === dest.replace(/\/+$/, "") || cur.startsWith("/kui/") || cur.startsWith("/en/kui/")) return;
    try { sessionStorage.setItem("kui:product-intro:armed", "1"); } catch {}
  });
}

// =========================================================================
// Main Boot Sequence (1:1 mirrors KUI lib.rs start() + company.rs init())
// =========================================================================

export default function init() {
  initStoryPaintHandshake();
  armProductIntros();
  initShell();
  initCompanyNav();
  initDocsSidebar();
  initDocsStage(document);
  initProductDocs();

  // KUI Cover page (Affect UI–aligned layout, no little-bot, CAD entrance preserved)
  if (document.querySelector(".kui-cover-page")) {
    initCoverLiveTabs();
    initCoverAffectUi();
    initCoverIntro();
  }

  // Kense Company home page (exact boot order of company.rs: intro + controls + guide immediately, ambient after intro)
  if (document.querySelector(".kense-home")) {
    initCompanyAndKworkControls();
    const introPlaying = initCompanyIntro();
    initKenseGuide();
    let booted = false;
    const bootAmbient = () => {
      if (booted) return;
      booted = true;
      initCompanyAmbient();
      setTimeout(() => initSolids(), 48);
    };
    if (introPlaying) {
      document.addEventListener("kense:intro-done", bootAmbient, { once: true });
    } else {
      bootAmbient();
    }
  } else {
    initCompanyAndKworkControls();
  }

  // KWork page
  if (document.querySelector(".kwork-page") || document.querySelector("[data-kwork-aurora]") || document.querySelector("[data-kwork-factory]")) {
    initKworkFx();
  }

  syncAllPreviewIframes();
  document.documentElement.setAttribute("data-client", "ready");
}
