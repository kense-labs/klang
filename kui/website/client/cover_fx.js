// KUI Cover Page Interactions & Pure-K Canvas2D Showcase Thumbnails
// Affect UI–aligned layout interactions (category tabs, horizontal spotlight cards,
// interactive token customizer, polarity preview toggle, and live pure-K canvas thumbnails).

const SCREEN_THUMBS = new Set([
  "mission-control",
  "agent-chat",
  "analytics",
  "settings-models",
  "glow-keyboard",
  "agent-graph",
  "agent-tree",
  "cost-waterfall",
]);

function roundedRectPath(c, x, y, w, h, radii) {
  const r0 = Math.min(radii[0] || 0, w * 0.5, h * 0.5);
  const r1 = Math.min(radii[1] || 0, w * 0.5, h * 0.5);
  const r2 = Math.min(radii[2] || 0, w * 0.5, h * 0.5);
  const r3 = Math.min(radii[3] || 0, w * 0.5, h * 0.5);
  c.beginPath();
  c.moveTo(x + r0, y);
  c.lineTo(x + w - r1, y);
  if (r1 > 0) c.arcTo(x + w, y, x + w, y + r1, r1);
  c.lineTo(x + w, y + h - r2);
  if (r2 > 0) c.arcTo(x + w, y + h, x + w - r2, y + h, r2);
  c.lineTo(x + r3, y + h);
  if (r3 > 0) c.arcTo(x, y + h, x, y + h - r3, r3);
  c.lineTo(x, y + r0);
  if (r0 > 0) c.arcTo(x, y, x + r0, y, r0);
  c.closePath();
}

function parseRgba(str) {
  const m = /rgba?\(([^)]+)\)/.exec(str || "");
  if (!m) return [0, 0, 0, 0];
  return m[1].split(",").map((s) => parseFloat(s.trim()));
}

function paintKuiFrame(canvas, frame, isDark) {
  if (!canvas || !frame) return;
  const ctx = canvas.getContext("2d");
  if (!ctx) return;

  const dpr = Math.min(2, Math.max(1, window.devicePixelRatio || 1));
  const rect = canvas.getBoundingClientRect();
  const rw = Math.max(1, rect.width || 440);
  const rh = Math.max(1, rect.height || 275);
  const cw = Math.max(1, Math.round(rw * dpr));
  const ch = Math.max(1, Math.round(rh * dpr));
  if (canvas.width !== cw || canvas.height !== ch) {
    canvas.width = cw;
    canvas.height = ch;
  }

  ctx.save();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = frame.clear || (isDark ? "#050506" : "#ffffff");
  ctx.fillRect(0, 0, cw, ch);

  const fw = frame.w || 720;
  const fh = frame.h || 450;
  const scale = Math.min(rw / fw, rh / fh);
  const ox = (rw - fw * scale) * 0.5;
  const oy = (rh - fh * scale) * 0.5;

  ctx.scale(dpr, dpr);
  ctx.translate(ox, oy);
  ctx.scale(scale, scale);

  const ops = frame.ops || [];
  for (let i = 0; i < ops.length; i++) {
    const op = ops[i];
    if (op.k === "cp") {
      ctx.save();
      if (op.r && (op.r[0] > 0.1 || op.r[1] > 0.1 || op.r[2] > 0.1 || op.r[3] > 0.1)) {
        roundedRectPath(ctx, op.x, op.y, op.w, op.h, op.r);
      } else {
        ctx.beginPath();
        ctx.rect(op.x, op.y, op.w, op.h);
      }
      ctx.clip();
    } else if (op.k === "cx") {
      ctx.restore();
    } else if (op.k === "rg") {
      const [r, g, b, a] = parseRgba(op.c);
      if (a > 0.001 && op.rx > 0.5 && op.ry > 0.5) {
        ctx.save();
        ctx.translate(op.cx, op.cy);
        ctx.scale(op.rx, op.ry);
        const grad = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
        grad.addColorStop(0.0, `rgba(${r},${g},${b},${a.toFixed(4)})`);
        grad.addColorStop(0.45, `rgba(${r},${g},${b},${(a * 0.52).toFixed(4)})`);
        grad.addColorStop(0.8, `rgba(${r},${g},${b},${(a * 0.1).toFixed(4)})`);
        grad.addColorStop(1.0, `rgba(${r},${g},${b},0)`);
        ctx.fillStyle = grad;
        ctx.beginPath();
        ctx.arc(0, 0, 1, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }
    } else if (op.k === "sh") {
      ctx.save();
      // Canvas shadow distances are device pixels and ignore the current transform.
      const unit = dpr * scale;
      const shift = cw + Math.ceil((op.w + (op.blur || 0) * 4) * unit);
      ctx.shadowColor = op.c;
      ctx.shadowBlur = (op.blur ?? 8) * unit;
      ctx.shadowOffsetX = shift + (op.ox ?? 0) * unit;
      ctx.shadowOffsetY = (op.oy ?? 2) * unit;
      ctx.translate(-shift / unit, 0);
      roundedRectPath(ctx, op.x, op.y, op.w, op.h, op.r || [0, 0, 0, 0]);
      ctx.fillStyle = "#000";
      ctx.fill();
      ctx.restore();
    } else if (op.k === "q") {
      const [, , , bgA] = parseRgba(op.bg);
      if (bgA > 0.001) {
        roundedRectPath(ctx, op.x, op.y, op.w, op.h, op.r || [0, 0, 0, 0]);
        if (op.bg2) {
          const ang = op.ga || 0;
          const cx = op.x + op.w * 0.5;
          const cy = op.y + op.h * 0.5;
          const dx = Math.cos(ang) * op.w * 0.5;
          const dy = Math.sin(ang) * op.h * 0.5;
          const grad = ctx.createLinearGradient(cx - dx, cy - dy, cx + dx, cy + dy);
          grad.addColorStop(0, op.bg);
          grad.addColorStop(1, op.bg2);
          ctx.fillStyle = grad;
        } else {
          ctx.fillStyle = op.bg;
        }
        ctx.fill();
      }
      const bw = op.bw || [0, 0, 0, 0];
      const [bt, br, bb, bl] = bw;
      const maxBw = Math.max(bt, br, bb, bl);
      const [, , , bcA] = parseRgba(op.bc);
      if (maxBw > 0.01 && bcA > 0.001) {
        if (bt === br && br === bb && bb === bl) {
          roundedRectPath(ctx, op.x + bt * 0.5, op.y + bt * 0.5, Math.max(0, op.w - bt), Math.max(0, op.h - bt), op.r || [0, 0, 0, 0]);
          ctx.strokeStyle = op.bc;
          ctx.lineWidth = bt;
          ctx.stroke();
        } else {
          ctx.strokeStyle = op.bc;
          if (bt > 0.01) { ctx.beginPath(); ctx.lineWidth = bt; ctx.moveTo(op.x, op.y + bt * 0.5); ctx.lineTo(op.x + op.w, op.y + bt * 0.5); ctx.stroke(); }
          if (bb > 0.01) { ctx.beginPath(); ctx.lineWidth = bb; ctx.moveTo(op.x, op.y + op.h - bb * 0.5); ctx.lineTo(op.x + op.w, op.y + op.h - bb * 0.5); ctx.stroke(); }
          if (bl > 0.01) { ctx.beginPath(); ctx.lineWidth = bl; ctx.moveTo(op.x + bl * 0.5, op.y); ctx.lineTo(op.x + bl * 0.5, op.y + op.h); ctx.stroke(); }
          if (br > 0.01) { ctx.beginPath(); ctx.lineWidth = br; ctx.moveTo(op.x + op.w - br * 0.5, op.y); ctx.lineTo(op.x + op.w - br * 0.5, op.y + op.h); ctx.stroke(); }
        }
      }
    } else if (op.k === "tr") {
      const v = op.v || [];
      let j = 0;
      while (j + 17 < v.length) {
        const r = Math.round(((v[j + 2] + v[j + 8] + v[j + 14]) / 3) * 255);
        const g = Math.round(((v[j + 3] + v[j + 9] + v[j + 15]) / 3) * 255);
        const b = Math.round(((v[j + 4] + v[j + 10] + v[j + 16]) / 3) * 255);
        const a = Math.round(((v[j + 5] + v[j + 11] + v[j + 17]) / 3) * 1000) / 1000;
        const style = `rgba(${r},${g},${b},${a})`;
        ctx.beginPath();
        let count = 0;
        while (j + 17 < v.length) {
          const nr = Math.round(((v[j + 2] + v[j + 8] + v[j + 14]) / 3) * 255);
          const ng = Math.round(((v[j + 3] + v[j + 9] + v[j + 15]) / 3) * 255);
          const nb = Math.round(((v[j + 4] + v[j + 10] + v[j + 16]) / 3) * 255);
          const na = Math.round(((v[j + 5] + v[j + 11] + v[j + 17]) / 3) * 1000) / 1000;
          if (count > 0 && (nr !== r || ng !== g || nb !== b || na !== a)) break;
          ctx.moveTo(v[j], v[j + 1]);
          ctx.lineTo(v[j + 6], v[j + 7]);
          ctx.lineTo(v[j + 12], v[j + 13]);
          ctx.closePath();
          j += 18;
          count++;
        }
        ctx.fillStyle = style;
        ctx.fill();
      }
    } else if (op.k === "t") {
      const fam = op.mo
        ? '"Fira Code Variable", ui-monospace, Menlo, Consolas, monospace'
        : '"Geist Variable", -apple-system, BlinkMacSystemFont, "PingFang SC", "Noto Sans SC", sans-serif';
      ctx.font = `${op.wt || 400} ${op.sz || 14}px ${fam}`;
      ctx.textBaseline = "middle";
      ctx.fillStyle = op.c;
      const lh = op.lh || (op.sz || 14) * 1.4;
      const rawText = op.s || "";
      const hardLines = rawText.split("\n");
      const wrapped = [];
      const singleLine = op.nw === 1;
      const limit = (!singleLine && op.mw > 0 && op.mw < 900000) ? op.mw + 2.0 : 0;

      for (const hl of hardLines) {
        if (singleLine || !limit || ctx.measureText(hl).width <= limit) {
          let line = hl;
          if (op.tr === 1 && op.mw > 0 && op.mw < 900000 && ctx.measureText(line).width > op.mw + 2.0) {
            while (line.length > 1 && ctx.measureText(line + "…").width > op.mw + 1.0) line = line.slice(0, -1);
            line += "…";
          }
          wrapped.push(line);
        } else {
          let cur = "";
          let idx = 0;
          const chars = Array.from(hl);
          while (idx < chars.length) {
            let tok = chars[idx];
            if (/[A-Za-z0-9._:/+-]/.test(tok)) {
              let j = idx + 1;
              while (j < chars.length && /[A-Za-z0-9._:/+-]/.test(chars[j])) j++;
              tok = chars.slice(idx, j).join("");
              idx = j;
            } else {
              idx++;
            }
            const cand = cur + tok;
            if (cur && ctx.measureText(cand).width > limit) {
              wrapped.push(cur.trimEnd());
              cur = tok === " " ? "" : tok;
            } else {
              cur = cand;
            }
          }
          if (cur) wrapped.push(cur);
        }
      }
      for (let li = 0; li < wrapped.length; li++) {
        const line = wrapped[li];
        let tx = op.x;
        if (op.mw > 0 && op.mw < 900000 && op.al) {
          const m = ctx.measureText(line).width;
          if (op.al === 1) tx = op.x + (op.mw - m) * 0.5;
          else if (op.al === 2) tx = op.x + (op.mw - m);
        }
        ctx.fillText(line, tx, op.y + (li + 0.5) * lh);
      }
    }
  }
  ctx.restore();
}

export function initCoverAffectUi() {
  const root = document.querySelector(".kui-cover-page");
  if (!root || root.hasAttribute("data-af-bound")) return;
  root.setAttribute("data-af-bound", "");

  // 1. Live Pure-K Canvas2D Showcase Thumbnails (polite sequential fetch queue + static fallback)
  const frameCache = new Map();
  let staticOnly = false;
  let queueChain = Promise.resolve();

  function getEnv() {
    const dark = document.documentElement.dataset.theme === "dark";
    const accent = document.documentElement.dataset.accent || "neutral";
    const zh = !(document.documentElement.lang || "").startsWith("en");
    return { dark, theme: dark ? "dark" : "light", accent, zh };
  }

  async function loadFrame(story, env) {
    const key = `${story}|${env.theme}|${env.accent}|${env.zh ? "zh" : "en"}`;
    if (frameCache.has(key)) return frameCache.get(key);

    const w = SCREEN_THUMBS.has(story) ? 1120 : 720;
    const h = SCREEN_THUMBS.has(story) ? 700 : 450;

    if (!staticOnly) {
      try {
        const resp = await fetch("/api/story", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            sid: `thumb-${story}`,
            story,
            w,
            h,
            dark: env.dark,
            zh: env.zh,
            accent: env.accent,
            motion: "off",
            reset: true,
            events: [],
          }),
        });
        if (resp.status === 404 || resp.status === 405) {
          staticOnly = true;
        } else if (resp.ok) {
          const data = await resp.json();
          const frame = data?.frame || (Array.isArray(data?.ops) ? data : null);
          if (frame && Array.isArray(frame.ops)) {
            frameCache.set(key, frame);
            return frame;
          }
        }
      } catch (_) {
        staticOnly = true;
      }
    }

    try {
      const resp = await fetch(`/stories/v/kui-k/frames/${encodeURIComponent(story)}${env.zh ? ".zh" : ""}.${env.theme}.json`);
      if (resp.ok) {
        const data = await resp.json();
        frameCache.set(key, data);
        return data;
      }
    } catch (_) {}
    return null;
  }

  function hydrateVisibleThumbs(scope = root) {
    const env = getEnv();
    const canvases = [...scope.querySelectorAll("canvas[data-kui-thumb]")].filter((c) => !c.closest("[hidden]"));
    canvases.forEach((canvas) => {
      const story = canvas.dataset.kuiThumb;
      if (!story) return;
      queueChain = queueChain.then(async () => {
        if (!canvas.isConnected || canvas.closest("[hidden]")) return;
        const frame = await loadFrame(story, env);
        if (frame && canvas.isConnected && !canvas.closest("[hidden]")) {
          paintKuiFrame(canvas, frame, env.dark);
          canvas.setAttribute("data-thumb-painted", "1");
        }
      });
    });
  }

  // 2. Category Sidebar Tabs (Section 2)
  const lib = root.querySelector("[data-af-library]");
  if (lib) {
    const btns = [...lib.querySelectorAll("[data-af-cat-btn]")];
    const panels = [...lib.querySelectorAll("[data-af-cat-panel]")];
    const activateCat = (key) => {
      btns.forEach((b) => {
        const active = b.dataset.afCatBtn === key;
        b.classList.toggle("is-active", active);
        b.setAttribute("aria-selected", active ? "true" : "false");
      });
      panels.forEach((p) => {
        const active = p.dataset.afCatPanel === key;
        p.hidden = !active;
        if (active) hydrateVisibleThumbs(p);
      });
    };
    btns.forEach((btn) => {
      btn.addEventListener("click", () => activateCat(btn.dataset.afCatBtn));
    });
  }

  // 3. Horizontal Spotlight Accordion Cards (Section 3)
  const rcardsWrap = root.querySelector("[data-af-rcards]");
  if (rcardsWrap) {
    const cards = [...rcardsWrap.querySelectorAll("[data-af-rcard]")];
    const activateCard = (target) => {
      cards.forEach((c) => {
        const active = c === target;
        c.classList.toggle("is-active", active);
        c.setAttribute("aria-expanded", active ? "true" : "false");
      });
    };
    cards.forEach((card) => {
      card.addEventListener("click", () => activateCard(card));
      card.addEventListener("keydown", (e) => {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          activateCard(card);
        }
      });
    });
  }

  // 4. Live Interactive Token Customizer (Section 6 Card 4)
  const tokDemo = root.querySelector("[data-af-token-demo]");
  if (tokDemo) {
    const swatches = [...tokDemo.querySelectorAll("[data-af-swatch]")];
    const hexLbl = tokDemo.querySelector("[data-af-hex-label]");
    const range = tokDemo.querySelector("[data-af-radius]");
    const radLbl = tokDemo.querySelector("[data-af-radius-label]");

    swatches.forEach((sw) => {
      sw.addEventListener("click", () => {
        const color = sw.dataset.afSwatch || "#245bc4";
        tokDemo.style.setProperty("--demo-accent", color);
        if (hexLbl) hexLbl.textContent = color.toUpperCase();
        swatches.forEach((s) => s.classList.toggle("is-active", s === sw));
      });
    });
    range?.addEventListener("input", () => {
      const px = `${range.value}px`;
      tokDemo.style.setProperty("--demo-radius", px);
      if (radLbl) radLbl.textContent = px;
    });
  }

  // 5. Inverted Contrast Polarity Toggle (Section 6 Card 5)
  const polCard = root.querySelector("[data-af-polarity-card]");
  const polBtn = polCard?.querySelector("[data-af-polarity-toggle]");
  if (polCard && polBtn) {
    polBtn.addEventListener("click", () => {
      const flipped = polCard.getAttribute("data-polarity-flipped") === "true";
      const next = !flipped;
      polCard.setAttribute("data-polarity-flipped", next ? "true" : "false");
      polBtn.setAttribute("aria-pressed", next ? "true" : "false");
    });
  }

  // Initial thumbnail paint + reactive theme/accent/resize repaint
  hydrateVisibleThumbs(root);
  window.addEventListener("kui:theme-change", () => hydrateVisibleThumbs(root));
  window.addEventListener("kui:accent-change", () => hydrateVisibleThumbs(root));
  let resizeTimer = 0;
  window.addEventListener("resize", () => {
    if (resizeTimer) clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => hydrateVisibleThumbs(root), 150);
  });
}

// Legacy no-op export kept solely for module safety (little-bot removed from KUI)
export function initCoverMotion() {}
