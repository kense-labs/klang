// KUI Live Interactive Canvas2D Client for Pure-K KUI Engine (`kui-web-server`).
// Connects live to `POST /api/story` with real mouse, wheel, keyboard, resize, theme, accent & locale
// events — falling back cleanly to pre-exported `./frames/<story>.<theme>.json` on static hosting.

(() => {
  const canvas = document.getElementById("kui-canvas");
  const statusEl = document.getElementById("status");
  const ctx = canvas.getContext("2d");

  const params = new URLSearchParams(window.location.search);
  let storedTheme = "light";
  let storedAccent = "neutral";
  try {
    storedTheme = localStorage.getItem("theme") || (document.documentElement.dataset.theme || "light");
    storedAccent = localStorage.getItem("kui-accent") || "neutral";
  } catch (_) {}

  const themeHost = !!window.frameElement?.matches("iframe.theme-preview");
  let themeTarget = null;
  let themePointer = null;
  let iconIntent = null;
  let accountPreference = null;

  function accountHost() {
    if (state.story !== "user-menu") return {};
    const frame = window.frameElement;
    const host = frame?.ownerDocument.defaultView || window;
    let pref = accountPreference;
    if (!pref || frame) {
      try { pref = host.localStorage.getItem("theme"); } catch {}
    }
    return {
      accountCompact: !!frame?.closest("[data-preview-size=mobile]") || host.matchMedia("(max-width:639px)").matches,
      accountAppearance: ["light", "dark"].includes(pref) ? pref : "system",
    };
  }

  const state = {
    sid: Math.random().toString(36).slice(2) + Date.now().toString(36),
    story: params.get("story") || "gallery",
    theme: params.get("theme") ? (params.get("theme") === "dark" ? "dark" : "light") : (storedTheme === "dark" ? "dark" : "light"),
    accent: params.get("accent") || storedAccent || "neutral",
    lang: params.get("lang") === "en" ? "en" : (params.get("lang") === "zh" ? "zh" : "zh"),
    motion: params.get("motion") || (matchMedia("(prefers-reduced-motion: reduce)").matches ? "off" : "on"),
    frame: null,
    liveOk: true,
    staticHost: false,
    transientErrs: 0,
    retryTimer: 0,
    inFlight: false,
    pendingEvents: [],
    pendingReset: false,
    pendingReload: false,
    paintedNotified: false,
    animating: false,
    animRaf: 0,
    visible: true,
    dragging: false,
    transform: { ox: 0, oy: 0, scale: 1 },
  };

  // Lazy offscreen WebGL Gouraud vertex-color triangle rasterizer (1:1 parity with native Metal path_pipe!)
  let glState = null;
  function getGouraudGL() {
    if (glState !== null) return glState;
    try {
      const c = document.createElement("canvas");
      const gl = c.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: true, preserveDrawingBuffer: true })
        || c.getContext("webgl", { alpha: true, premultipliedAlpha: true, antialias: true, preserveDrawingBuffer: true });
      if (!gl) { glState = false; return false; }
      const vs = gl.createShader(gl.VERTEX_SHADER);
      gl.shaderSource(vs, `
        attribute vec2 a_pos;
        attribute vec4 a_col;
        uniform vec2 u_vp;
        varying vec4 v_col;
        void main() {
          v_col = a_col;
          vec2 ndc = vec2((a_pos.x / u_vp.x) * 2.0 - 1.0, 1.0 - (a_pos.y / u_vp.y) * 2.0);
          gl_Position = vec4(ndc, 0.0, 1.0);
        }
      `);
      gl.compileShader(vs);
      const fs = gl.createShader(gl.FRAGMENT_SHADER);
      gl.shaderSource(fs, `
        precision mediump float;
        varying vec4 v_col;
        void main() {
          gl_FragColor = vec4(v_col.rgb * v_col.a, v_col.a);
        }
      `);
      gl.compileShader(fs);
      const prog = gl.createProgram();
      gl.attachShader(prog, vs);
      gl.attachShader(prog, fs);
      gl.linkProgram(prog);
      if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) { glState = false; return false; }
      const buf = gl.createBuffer();
      glState = {
        canvas: c,
        gl,
        prog,
        buf,
        aPos: gl.getAttribLocation(prog, "a_pos"),
        aCol: gl.getAttribLocation(prog, "a_col"),
        uVp: gl.getUniformLocation(prog, "u_vp"),
      };
      return glState;
    } catch (_) {
      glState = false;
      return false;
    }
  }

  function hasPerVertexGradient(v) {
    for (let j = 0; j + 17 < v.length; j += 18) {
      if (Math.abs(v[j + 2] - v[j + 8]) > 0.004 || Math.abs(v[j + 3] - v[j + 9]) > 0.004 ||
          Math.abs(v[j + 4] - v[j + 10]) > 0.004 || Math.abs(v[j + 5] - v[j + 11]) > 0.004 ||
          Math.abs(v[j + 2] - v[j + 14]) > 0.004 || Math.abs(v[j + 3] - v[j + 15]) > 0.004 ||
          Math.abs(v[j + 4] - v[j + 16]) > 0.004 || Math.abs(v[j + 5] - v[j + 17]) > 0.004) {
        return true;
      }
    }
    return false;
  }

  function drawGouraudTris(v, fw, fh, dpr, scale) {
    const g = getGouraudGL();
    if (!g) return false;
    const pw = Math.max(1, Math.round(fw * scale * dpr));
    const ph = Math.max(1, Math.round(fh * scale * dpr));
    if (g.canvas.width !== pw || g.canvas.height !== ph) {
      g.canvas.width = pw;
      g.canvas.height = ph;
    }
    const { gl } = g;
    gl.viewport(0, 0, pw, ph);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.useProgram(g.prog);
    gl.uniform2f(g.uVp, fw, fh);
    gl.bindBuffer(gl.ARRAY_BUFFER, g.buf);
    const data = new Float32Array(v);
    gl.bufferData(gl.ARRAY_BUFFER, data, gl.STREAM_DRAW);
    gl.enableVertexAttribArray(g.aPos);
    gl.vertexAttribPointer(g.aPos, 2, gl.FLOAT, false, 24, 0);
    gl.enableVertexAttribArray(g.aCol);
    gl.vertexAttribPointer(g.aCol, 4, gl.FLOAT, false, 24, 8);
    gl.drawArrays(gl.TRIANGLES, 0, Math.floor(v.length / 6));
    ctx.drawImage(g.canvas, 0, 0, fw, fh);
    return true;
  }

  function applyThemeAttr() {
    document.documentElement.dataset.theme = state.theme;
    document.documentElement.style.colorScheme = state.theme;
    document.documentElement.style.background = state.theme === "dark" ? "#000000" : "#ffffff";
  }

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

  function notifyPainted(force) {
    if (state.paintedNotified && !force) return;
    state.paintedNotified = true;
    if (window.kuiPreview) window.kuiPreview.painted = true;
    try {
      window.parent.postMessage({ type: "kui-story-painted", story: state.story }, "*");
    } catch (_) {}
  }

  const raster = document.createElement("canvas");
  const pixels = raster.getContext("2d");
  function renderFrame() {
    const frame = state.frame;
    if (!frame) return;
    const dpr = Math.max(1, window.devicePixelRatio || 1);
    const rect = canvas.getBoundingClientRect();
    const rw = Math.max(1, rect.width);
    const rh = Math.max(1, rect.height);
    const cw = Math.max(1, Math.round(rw * dpr));
    const ch = Math.max(1, Math.round(rh * dpr));
    if (canvas.width !== cw || canvas.height !== ch) {
      canvas.width = cw;
      canvas.height = ch;
    }

    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.fillStyle = frame.clear || (state.theme === "dark" ? "#000000" : "#ffffff");
    ctx.fillRect(0, 0, cw, ch);

    const scale = Math.min(rw / frame.w, rh / frame.h, 1.0);
    const ox = (rw - frame.w * scale) * 0.5;
    const oy = (rh - frame.h * scale) * 0.5;
    state.transform = { ox, oy, scale };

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
          if (op.compact) {
            for (let i = 0; i <= 32; i++) {
              const t = i / 32;
              grad.addColorStop(t, `rgba(${r},${g},${b},${a * (1-t*t)**2})`);
            }
          } else {
            grad.addColorStop(0.0, `rgba(${r},${g},${b},${(a * 1.0).toFixed(4)})`);
            grad.addColorStop(0.22, `rgba(${r},${g},${b},${(a * 0.848).toFixed(4)})`);
            grad.addColorStop(0.42, `rgba(${r},${g},${b},${(a * 0.549).toFixed(4)})`);
            grad.addColorStop(0.62, `rgba(${r},${g},${b},${(a * 0.271).toFixed(4)})`);
            grad.addColorStop(0.80, `rgba(${r},${g},${b},${(a * 0.088).toFixed(4)})`);
            grad.addColorStop(0.92, `rgba(${r},${g},${b},${(a * 0.016).toFixed(4)})`);
            grad.addColorStop(1.0, `rgba(${r},${g},${b},0)`);
          }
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
        if (bgA > 0.001 || op.bg2) {
          roundedRectPath(ctx, op.x, op.y, op.w, op.h, op.r || [0, 0, 0, 0]);
          if (op.bg2) {
            const ang = op.ga || 0;
            const cx = op.x + op.w * 0.5, cy = op.y + op.h * 0.5;
            const dx = Math.cos(ang) * op.w * 0.5, dy = Math.sin(ang) * op.h * 0.5;
            const grad = ctx.createLinearGradient(cx - dx, cy - dy, cx + dx, cy + dy);
            grad.addColorStop(0, op.bg);
            if (op.smooth) {
              const start = parseRgba(op.bg), end = parseRgba(op.bg2);
              for (let i = 1; i < 24; i++) {
                const t = i/24, amount = t*t*(3-2*t);
                grad.addColorStop(t, "rgba(" + start.map((a,k) => a+(end[k]-a)*amount).join(",") + ")");
              }
            }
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
      } else if (op.k === "rgba") {
        if (raster.width !== op.cols || raster.height !== op.rows) {
          raster.width = op.cols;
          raster.height = op.rows;
        }
        const src = atob(op.data);
        const image = pixels.createImageData(op.cols, op.rows);
        for (let j = 0; j < src.length; ++j) image.data[j] = src.charCodeAt(j);
        pixels.putImageData(image, 0, 0);
        ctx.save();
        ctx.globalAlpha *= op.alpha;
        ctx.imageSmoothingEnabled = true;
        ctx.drawImage(raster, op.x, op.y, op.w, op.h);
        ctx.restore();
      } else if (op.k === "tr") {
        const v = op.v || [];
        if (v.length >= 18 && hasPerVertexGradient(v) && drawGouraudTris(v, frame.w, frame.h, dpr, scale)) {
          continue;
        }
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
          if (a >= 0.99 && count > 1) {
            ctx.strokeStyle = style;
            ctx.lineWidth = 0.35;
            ctx.lineJoin = "round";
            ctx.stroke();
          }
        }
      } else if (op.k === "t") {
        const fam = op.mo
          ? '"Fira Code", "KUIStorySans", ui-monospace, monospace'
          : '"KUI Preview Latin", "KUIStorySans", "KUIInputSans", "PingFang SC", sans-serif';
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
              while (line.length > 1 && ctx.measureText(line + "…").width > op.mw + 1.0) {
                line = line.slice(0, -1);
              }
              line += "…";
            }
            wrapped.push(line);
          } else {
            // Word-aware Latin + character-aware CJK wrap
            let cur = "";
            let i = 0;
            const chars = Array.from(hl);
            while (i < chars.length) {
              const ch = chars[i];
              // Grab ASCII word token if Latin/digit
              let tok = ch;
              if (/[A-Za-z0-9._:/+-]/.test(ch)) {
                let j = i + 1;
                while (j < chars.length && /[A-Za-z0-9._:/+-]/.test(chars[j])) j++;
                tok = chars.slice(i, j).join("");
                i = j;
              } else {
                i++;
              }
              const cand = cur + tok;
              if (cur && ctx.measureText(cand).width > limit) {
                wrapped.push(cur.trimEnd());
                cur = tok === " " ? "" : tok;
                // If single token exceeds limit, break by char
                while (cur.length > 1 && ctx.measureText(cur).width > limit) {
                  let cut = 1;
                  while (cut < cur.length && ctx.measureText(cur.slice(0, cut + 1)).width <= limit) cut++;
                  wrapped.push(cur.slice(0, cut));
                  cur = cur.slice(cut);
                }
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
    notifyPainted();
  }

  function toLogicalCoords(ev) {
    const rect = canvas.getBoundingClientRect();
    const { ox, oy, scale } = state.transform;
    const lx = (ev.clientX - rect.left - ox) / (scale || 1);
    const ly = (ev.clientY - rect.top - oy) / (scale || 1);
    return { x: Math.round(lx * 10) / 10, y: Math.round(ly * 10) / 10 };
  }

  let mobileIds;
  let staticRequest = 0;
  async function loadStaticFallback() {
    applyThemeAttr();
    const request = ++staticRequest;
    state.pendingEvents.length = 0;
    const id = state.story.replace(/^theme-switch:reveal$/, "theme-switch")
      .replace(/^theme-switch:(rise|eclipse|split)$/, "theme-switch-$1");
    try {
      let mobile = false;
      if (canvas.clientWidth < 532) {
        mobileIds ||= fetch("./frames/mobile.txt").then(r => r.text())
          .then(text => new Set(text.trim().split(/\s+/))).catch(() => new Set());
        mobile = (await mobileIds).has(id);
      }
      const suffix = (mobile ? ".mobile" : "") + (state.lang === "zh" ? ".zh" : "");
      const resp = await fetch(`./frames/${encodeURIComponent(id)}${suffix}.${state.theme}.json`);
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      const frame = await resp.json();
      if (request !== staticRequest || state.pendingReload) return;
      state.frame = frame;
      statusEl.classList.add("hidden");
      renderFrame();
    } catch (_) {
      if (request !== staticRequest) return;
      statusEl.textContent = `KUI · ${state.story} (${state.theme})`;
      statusEl.classList.remove("hidden");
    }
  }

  async function flushLive() {
    if (state.inFlight) return;
    if (state.staticHost) {
      if (state.pendingReload) {
        state.pendingReload = false;
        await loadStaticFallback();
      }
      return;
    }

    state.inFlight = true;
    const requestedStory = state.story;
    const requestedTheme = state.theme;
    const events = state.pendingEvents.splice(0, state.pendingEvents.length);
    const reset = state.pendingReset;
    state.pendingReset = false;
    state.pendingReload = false;

    const rect = canvas.getBoundingClientRect();
    const w = Math.max(320, Math.round(rect.width || 960));
    const h = Math.max(220, Math.round(rect.height || 540));

    try {
      applyThemeAttr();
      const resp = await fetch("/api/story", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          sid: state.sid,
          embedded: window.parent !== window,
          themeHost,
          ...accountHost(),
          intentDark: (iconIntent || state.theme) === "dark",
          story: state.story,
          w,
          h,
          dark: state.theme === "dark",
          systemDark: matchMedia("(prefers-color-scheme: dark)").matches,
          zh: state.lang === "zh",
          accent: state.accent,
          motion: state.motion,
          reset,
          events,
        }),
      });
      if ([404, 405, 501].includes(resp.status)) {
        state.staticHost = true;
        state.liveOk = false;
        state.animating = false;
        await loadStaticFallback();
        return;
      }
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      const data = await resp.json();
      if (requestedStory !== state.story || state.pendingReset || requestedTheme !== state.theme) return;
      if (typeof data.leave === "boolean" && window.parent !== window) {
        window.parent.postMessage({ type: "kui:story-leave", back: data.leave }, location.origin);
      }
      if (data.motionChange) state.motion = data.motionChange;
      themeTarget = data.themeTarget || null;
      if (themeHost && data.themeChange) {
        // Pointer activation was already sent as a reversible document press.
        if (!events.some(e => e.type === "mouseup" && e.themeGesture)) sendTheme("activate", data.themeChange);
      } else if (data.themeChange) {
        if (data.preference) accountPreference = data.preference;
        state.theme = data.themeChange;
        applyThemeAttr();
        if (window.parent !== window) {
          window.parent.postMessage({ type: "kui-theme-change", theme: state.theme, preference: data.preference }, location.origin);
        }
      }
      if (typeof data.clipboard === "string" && events.some(e => ["mouseup", "keydown"].includes(e.type))) {
        let ok = false;
        try {
          await navigator.clipboard.writeText(data.clipboard);
          ok = true;
        } catch {}
        if (requestedStory !== state.story || state.pendingReset) return;
        state.pendingEvents.unshift({ type: "copy-result", ok });
      }
      state.liveOk = true;
      state.transientErrs = 0;
      if (data && data.frame) {
        state.frame = data.frame;
        state.animating = !!data.animating;
        canvas.style.cursor = ["pointer","ns-resize","ew-resize","text"].includes(data.cursor) ? data.cursor : "default";
        statusEl.classList.add("hidden");
        renderFrame();
        syncInput(data.editor);
      }
    } catch (_) {
      state.transientErrs += 1;
      state.animating = false;
      // Preserve live interactivity across transient network/server glitches!
      if (!state.frame) {
        await loadStaticFallback();
      }
      if (state.transientErrs <= 3) {
        clearTimeout(state.retryTimer);
        state.retryTimer = setTimeout(() => {
          state.pendingReload = true;
          flushLive();
        }, 120 * state.transientErrs);
      }
    } finally {
      state.inFlight = false;
      if (state.pendingReload || (!state.staticHost && (state.pendingEvents.length > 0 || state.pendingReset))) {
        flushLive();
      } else if (!state.staticHost && state.animating && state.visible && !document.hidden) {
        cancelAnimationFrame(state.animRaf);
        state.animRaf = requestAnimationFrame(() => {
          if (state.animating && state.visible && !document.hidden) {
            state.pendingReload = true;
            flushLive();
          }
        });
      }
    }
  }

  function queueEvent(ev) {
    if (state.staticHost) return;
    // Coalesce consecutive mousemoves
    if (ev.type === "mousemove" && state.pendingEvents.length > 0) {
      const last = state.pendingEvents[state.pendingEvents.length - 1];
      if (last.type === "mousemove") {
        last.x = ev.x;
        last.y = ev.y;
        last.time = ev.time;
        flushLive();
        return;
      }
    }
    state.pendingEvents.push(ev);
    flushLive();
  }

  // Translate the K trigger from logical canvas units into iframe CSS pixels.
  function sendTheme(phase, theme) {
    if (!themeTarget) return;
    const { x, y, w, h, radius, mode } = themeTarget;
    const { ox, oy, scale } = state.transform;
    const r = canvas.getBoundingClientRect();
    const trigger = { x: r.left + ox + x * scale, y: r.top + oy + y * scale,
      w: w * scale, h: h * scale, radius: radius * scale };
    window.parent.postMessage({ type: "kui-theme-gesture", phase, theme, trigger, mode }, location.origin);
  }

  function hitsTheme(p) {
    const b = themeTarget;
    return b && p.x >= b.x && p.y >= b.y && p.x < b.x + b.w && p.y < b.y + b.h;
  }

  canvas.addEventListener("pointermove", (ev) => {
    // queueEvent coalesces pending motion. Always retain the last point
    // so leaving a hit region cannot strand a tooltip or a drag target.
    const p = toLogicalCoords(ev);
    queueEvent({ type: "mousemove", time: ev.timeStamp, x: p.x, y: p.y });
  });

  canvas.addEventListener("contextmenu", (ev) => {
    ev.preventDefault();
  });

  const fieldStory = () => Boolean(editorBox) || ["agent-permissions", "agent-plan", "agent-memory", "agent-inbox-board", "inbox", "agent-activity", "agent-tasks", "agent-tool-calls", "input", "textarea", "password-field", "search-field", "password-strength"].includes(state.story);
  // Transient browser input for IME and mobile keyboards. The editor's
  // value, selection, undo log and visual layout all stay in KGPUI.
  const mirror = document.createElement("textarea");
  mirror.tabIndex = -1;
  mirror.autocomplete = "off";
  mirror.autocapitalize = "off";
  mirror.spellcheck = false;
  mirror.setAttribute("autocorrect", "off");
  mirror.style.cssText = "position:fixed;left:0;top:0;opacity:0;width:1px;height:1px;padding:0;border:0;pointer-events:none;font-size:16px;resize:none";
  mirror.hidden = true;
  document.body.appendChild(mirror);
  let editorBox = null;
  let composing = false;
  let lastCommit = "";
  function syncInput(editor) {
    editorBox = editor || null;
    mirror.hidden = !editor;
    if (editor) {
      const {ox, oy, scale} = state.transform;
      mirror.style.left = (ox + editor.x * scale) + "px";
      mirror.style.top = (oy + editor.y * scale) + "px";
      mirror.setAttribute("aria-label", editor.label);
    }
    if (state.pendingEvents.length || state.dragging) return;
    if (document.activeElement === canvas && editor?.focused) mirror.focus({preventScroll:true});
    if (document.activeElement === mirror && !editor?.focused) canvas.focus({preventScroll:true});
  }
  mirror.addEventListener("compositionstart", () => { composing = true; lastCommit = ""; });
  mirror.addEventListener("compositionend", ev => {
    composing = false;
    lastCommit = ev.data || "";
    if (lastCommit) queueEvent({type:"text", text:lastCommit});
    mirror.value = "";
  });
  mirror.addEventListener("input", ev => {
    if (composing || ev.isComposing) return;
    const text = mirror.value;
    mirror.value = "";
    if (text && !(lastCommit && text === lastCommit)) queueEvent({type:"text", text});
    lastCommit = "";
  });
  mirror.addEventListener("beforeinput", ev => {
    if (composing || ev.isComposing) return;
    const key = {deleteContentBackward:"Backspace",deleteContentForward:"Delete",insertLineBreak:"Enter",insertParagraph:"Enter"}[ev.inputType];
    if (key) { ev.preventDefault(); queueEvent({type:"keydown",key}); }
  });
  mirror.addEventListener("blur", () => { composing = false; lastCommit = ""; mirror.value = ""; });
  let priorPress = null;
  canvas.addEventListener("pointerdown", (ev) => {
    const pressPoint = toLogicalCoords(ev);
    if (fieldStory() && editorBox && pressPoint.x >= editorBox.x && pressPoint.x <= editorBox.x+editorBox.w &&
        pressPoint.y >= editorBox.y && pressPoint.y <= editorBox.y+editorBox.h) {
      ev.preventDefault();
      mirror.focus({preventScroll:true});
    } else canvas.focus({preventScroll:true});
    state.dragging = true;
    try { canvas.setPointerCapture(ev.pointerId); } catch (_) {}
    const p = toLogicalCoords(ev);
    if (themeHost && ev.isPrimary && ev.button === 0 && hitsTheme(p)) {
      themePointer = ev.pointerId;
      sendTheme("begin");
    }
    const clicks = fieldStory() && priorPress && ev.timeStamp - priorPress.at < 400 &&
      Math.hypot(p.x - priorPress.x, p.y - priorPress.y) <= 4 ? priorPress.clicks % 3 + 1 : 1;
    priorPress = { x: p.x, y: p.y, at: ev.timeStamp, clicks };
    queueEvent({ type: "mousedown", clicks, shift: ev.shiftKey, time: ev.timeStamp, x: p.x, y: p.y, button: ev.button === 2 ? 3 : 1 });
  });

  canvas.addEventListener("pointerup", (ev) => {
    state.dragging = false;
    try { canvas.releasePointerCapture(ev.pointerId); } catch (_) {}
    const p = toLogicalCoords(ev);
    const themeGesture = themePointer === ev.pointerId;
    if (themeGesture) {
      themePointer = null;
      sendTheme(hitsTheme(p) ? "commit" : "cancel");
    }
    queueEvent({ type: "mouseup", themeGesture, time: ev.timeStamp, x: p.x, y: p.y, button: ev.button === 2 ? 3 : 1 });
  });

  function cancelPointer() {
    if (themePointer !== null) {
      themePointer = null;
      sendTheme("cancel");
    }
    if (!state.dragging) return;
    state.dragging = false;
    // Never turn browser gesture cancellation into activation under the finger.
    queueEvent({ type: "mouseup", cancelled: true, x: -1, y: -1, button: 1 });
  }
  canvas.addEventListener("pointercancel", cancelPointer);
  canvas.addEventListener("lostpointercapture", cancelPointer);
  window.addEventListener("blur", () => {
    cancelPointer();
    queueEvent({ type: "keyup", key: "" });
  });

  function pasteField(ev) {
    if (!fieldStory() || state.staticHost) return;
    const text = ev.clipboardData?.getData("text/plain");
    if (text) {
      ev.preventDefault();
      queueEvent({ type: "text", text: text.slice(0, 8192) });
    }
  }
  canvas.addEventListener("paste",pasteField);
  mirror.addEventListener("paste",pasteField);

  canvas.addEventListener("compositionend", (ev) => {
    if (ev.data) {
      queueEvent({ type: "text", text: ev.data });
    }
  });

  if ("IntersectionObserver" in window) {
    const visIo = new IntersectionObserver((entries) => {
      const vis = entries.some((e) => e.isIntersecting);
      state.visible = vis;
      if (vis && state.animating && !document.hidden && !state.staticHost) {
        state.pendingReload = true;
        flushLive();
      }
    });
    visIo.observe(canvas);
  }
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden && state.animating && state.visible && !state.staticHost) {
      state.pendingReload = true;
      flushLive();
    }
  });

  canvas.addEventListener("pointerleave", () => {
    if (!state.dragging) {
      queueEvent({ type: "mouseleave", x: -9999, y: -9999 });
    }
  });

  canvas.addEventListener("wheel", (ev) => {
    const p = toLogicalCoords(ev);
    // K's native input adapter uses positive-up wheel ticks, 32 logical px each.
    const unit = ev.deltaMode === 1 ? 16 : ev.deltaMode === 2 ? canvas.clientHeight : 1;
    const ticks = -unit / (32 * state.transform.scale);
    if (state.story === "workflow-builder" && (ev.ctrlKey || ev.metaKey)) ev.preventDefault();
    queueEvent({ type: "wheel", x: p.x, y: p.y, dx: ev.deltaX * ticks, dy: ev.deltaY * ticks, ctrl: ev.ctrlKey, meta: ev.metaKey });
  }, { passive: false });

  function previewKey(ev) {
    if (ev.target === mirror) {
      lastCommit = "";
      if (composing || ev.isComposing || ev.keyCode === 229) return;
      if ((!ev.ctrlKey && !ev.metaKey || ev.getModifierState("AltGraph")) &&
          (Array.from(ev.key).length === 1 || ev.key === "Dead")) return;
    }
    if (ev.key === "Escape" && window.parent !== window && !ev.isComposing) {
      window.parent.postMessage({ type: "kui:preview-exit" }, location.origin);
    }
    if (state.staticHost || ev.isComposing) return;
    if (ev.repeat && (state.story === "confirm-morph" || state.story === "hold-to-confirm") &&
        (ev.key === " " || ev.key === "Enter")) {
      ev.preventDefault();
      return;
    }
    if (state.story === "glow-keyboard" && !ev.metaKey && !ev.ctrlKey && !ev.altKey) {
      // SDL and the web adapter both send committed characters separately from control keys.
      if (Array.from(ev.key).length === 1) {
        queueEvent({ type: "text", text: ev.key, shift: ev.shiftKey });
        ev.preventDefault();
        return;
      }
      if (ev.key === "Shift" || ev.key === "CapsLock" || /^F([1-9]|1[0-2])$/.test(ev.key)) {
        queueEvent({ type: "keydown", key: ev.code === "ShiftRight" ? "Right Shift" : ev.key, shift: ev.shiftKey });
        ev.preventDefault();
        return;
      }
    }
    if (ev.metaKey || ev.ctrlKey || ev.altKey) {
      const selectAll = (ev.ctrlKey || ev.metaKey) && ev.key.toLowerCase() === "a";
      const shiftColumn = ev.altKey && (
        (state.story === "task-board" && ["ArrowLeft", "ArrowRight"].includes(ev.key)) ||
        ((state.story === "workflow-builder" || state.story === "agent-tool-calls" || state.story === "agent-orchestration" || state.story === "agent-chat") && ev.key.startsWith("Arrow")) ||
        (state.story === "kanban" && (ev.key.startsWith("Arrow") || ["j", "k"].includes(ev.key)))
      );
      const submit = (ev.metaKey || ev.ctrlKey) && ev.key === "Enter";
      const edit = fieldStory() && ((ev.metaKey || ev.ctrlKey) && ["z","y","x","c"].includes(ev.key.toLowerCase()) ||
        ["Backspace","Delete","ArrowLeft","ArrowRight","Home","End"].includes(ev.key));
      if (selectAll || shiftColumn || submit || edit) {
        ev.preventDefault();
        queueEvent({ type: "keydown", key: ev.key, alt: ev.altKey, shift: ev.shiftKey, ctrl: ev.ctrlKey, meta: ev.metaKey });
      }
      return;
    }
    if (ev.key === " ") {
      queueEvent({ type: "keydown", key: "Space", shift: ev.shiftKey });
      queueEvent({ type: "text", text: " " });
      ev.preventDefault();
    } else if (Array.from(ev.key).length === 1) {
      queueEvent({ type: "text", text: ev.key });
      ev.preventDefault();
    } else if (
      ev.key === "Backspace" || ev.key === "Delete" || ev.key === "Enter" ||
      (state.story === "context-menu" && (ev.key === "ContextMenu" || (ev.shiftKey && ev.key === "F10"))) ||
      ev.key === "Escape" || ev.key === "Tab" || ev.key === "Home" || ev.key === "End" ||
      ev.key === "PageUp" || ev.key === "PageDown" ||
      ev.key.startsWith("Arrow")
    ) {
      queueEvent({ type: "keydown", key: ev.key, shift: ev.shiftKey });
      ev.preventDefault();
    }
  }
  canvas.addEventListener("keydown",previewKey);
  mirror.addEventListener("keydown",previewKey);

  canvas.addEventListener("keyup", ev => {
    if (state.story === "glow-keyboard" || ev.key === "Enter" || ev.key === " ") {
      queueEvent({ type: "keyup", key: ev.key });
    }
  });
  canvas.addEventListener("blur", () => queueEvent({ type: "keyup", key: "" }));

  let resizeTimer = null;
  window.addEventListener("resize", () => {
    renderFrame();
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => {
      state.pendingReload = true;
      flushLive();
    }, 60);
  });

  function showStory(story, lang, opts) {
    if (story && story !== state.story) {
      state.story = story;
      state.pendingEvents.length = 0;
      state.dragging = false;
      state.animating = false;
      cancelAnimationFrame(state.animRaf);
      state.paintedNotified = false;
    }
    if (typeof lang === "string") state.lang = lang === "en" ? "en" : "zh";
    if (opts && opts.theme) state.theme = opts.theme === "dark" ? "dark" : "light";
    if (opts && typeof opts.accent === "string") state.accent = opts.accent;
    if (opts && typeof opts.motion === "string") state.motion = opts.motion;
    state.pendingReset = true;
    state.pendingReload = true;
    applyThemeAttr();
    flushLive();
  }

  function resetStory() {
    state.pendingEvents.length = 0;
    state.dragging = false;
    state.pendingReset = true;
    state.pendingReload = true;
    flushLive();
  }

  window.kuiPreview = {
    show: showStory,
    reset: resetStory,
    replay: resetStory,
    painted: false,
  };

  window.addEventListener("message", (ev) => {
    if (ev.source !== window.parent || ev.origin !== location.origin) return;
    const msg = ev.data;
    if (!msg || typeof msg !== "object") return;
    if (msg.type === "kui-story-ping") {
      if (state.paintedNotified) notifyPainted(true);
      return;
    }
    if (msg.type === "kui-preview-config" || msg.type === "kui-story-config") {
      const storyChanged = !!(msg.story && msg.story !== state.story);
      if (storyChanged) {
        state.story = msg.story;
        state.pendingEvents.length = 0;
        state.dragging = false;
        state.animating = false;
        cancelAnimationFrame(state.animRaf);
        state.paintedNotified = false;
        state.pendingReset = true;
      }
      iconIntent = msg.intent || null;
      if (msg.theme) state.theme = msg.theme === "dark" ? "dark" : "light";
      if (typeof msg.accent === "string") state.accent = msg.accent;
      if (typeof msg.lang === "string") state.lang = msg.lang === "en" ? "en" : "zh";
      if (typeof msg.motion === "string") state.motion = msg.motion;
      state.pendingReload = true;
      applyThemeAttr();
      flushLive();
    } else if (msg.type === "kui-preview-reset") {
      resetStory();
    }
  });

  // Re-render once custom fonts load so CJK/English metrics are crisp
  if (document.fonts && document.fonts.ready) {
    const faces = [400, 500, 600, 700].map(weight => `${weight} 14px "KUI Preview Latin"`);
    faces.push('14px "Fira Code"', '14px "KUIStorySans"', '500 14px "KUIStorySans"', '600 14px "KUIStorySans"');
    Promise.allSettled(faces.map(font => document.fonts.load(font))).then(() => {
      if (state.frame) renderFrame();
    });
  }

  state.pendingReload = true;
  flushLive();
})();
