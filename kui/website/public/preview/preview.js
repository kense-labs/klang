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

  const state = {
    sid: Math.random().toString(36).slice(2) + Date.now().toString(36),
    story: params.get("story") || "gallery",
    theme: params.get("theme") ? (params.get("theme") === "dark" ? "dark" : "light") : (storedTheme === "dark" ? "dark" : "light"),
    accent: params.get("accent") || storedAccent || "neutral",
    lang: params.get("lang") === "en" ? "en" : (params.get("lang") === "zh" ? "zh" : "zh"),
    motion: params.get("motion") === "off" ? "off" : "on",
    frame: null,
    liveOk: true,
    staticHost: false,
    transientErrs: 0,
    retryTimer: 0,
    inFlight: false,
    pendingEvents: [],
    pendingReset: false,
    pendingReload: false,
    lastMoveTs: 0,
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
          grad.addColorStop(0.0, `rgba(${r},${g},${b},${(a * 1.0).toFixed(4)})`);
          grad.addColorStop(0.22, `rgba(${r},${g},${b},${(a * 0.848).toFixed(4)})`);
          grad.addColorStop(0.42, `rgba(${r},${g},${b},${(a * 0.549).toFixed(4)})`);
          grad.addColorStop(0.62, `rgba(${r},${g},${b},${(a * 0.271).toFixed(4)})`);
          grad.addColorStop(0.80, `rgba(${r},${g},${b},${(a * 0.088).toFixed(4)})`);
          grad.addColorStop(0.92, `rgba(${r},${g},${b},${(a * 0.016).toFixed(4)})`);
          grad.addColorStop(1.0, `rgba(${r},${g},${b},0)`);
          ctx.fillStyle = grad;
          ctx.beginPath();
          ctx.arc(0, 0, 1, 0, Math.PI * 2);
          ctx.fill();
          ctx.restore();
        }
      } else if (op.k === "sh") {
        ctx.save();
        ctx.shadowColor = op.c;
        ctx.shadowBlur = op.blur || 8;
        ctx.shadowOffsetX = op.ox || 0;
        ctx.shadowOffsetY = op.oy || 2;
        roundedRectPath(ctx, op.x, op.y, op.w, op.h, op.r || [0, 0, 0, 0]);
        ctx.fillStyle = op.c;
        ctx.fill();
        ctx.restore();
      } else if (op.k === "q") {
        const [, , , bgA] = parseRgba(op.bg);
        if (bgA > 0.001) {
          roundedRectPath(ctx, op.x, op.y, op.w, op.h, op.r || [0, 0, 0, 0]);
          if (op.bg2) {
            const ang = op.ga || 0;
            const cx = op.x + op.w * 0.5, cy = op.y + op.h * 0.5;
            const dx = Math.cos(ang) * op.w * 0.5, dy = Math.sin(ang) * op.h * 0.5;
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
          ? '"SF Mono", ui-monospace, "JetBrains Mono", "Fira Code", SFMono-Regular, Menlo, monospace'
          : '-apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", "PingFang SC", "Hiragino Sans GB", "Noto Sans SC", "KUIStorySans", sans-serif';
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

  async function loadStaticFallback() {
    applyThemeAttr();
    const url = `./frames/${encodeURIComponent(state.story)}.${state.theme}.json`;
    try {
      const resp = await fetch(url);
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      state.frame = await resp.json();
      statusEl.classList.add("hidden");
      renderFrame();
    } catch (_) {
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
          story: state.story,
          w,
          h,
          dark: state.theme === "dark",
          zh: state.lang === "zh",
          accent: state.accent,
          motion: state.motion,
          reset,
          events,
        }),
      });
      if (resp.status === 404 || resp.status === 405) {
        state.staticHost = true;
        state.liveOk = false;
        state.animating = false;
        await loadStaticFallback();
        return;
      }
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      const data = await resp.json();
      state.liveOk = true;
      state.transientErrs = 0;
      if (data && data.frame) {
        state.frame = data.frame;
        state.animating = !!data.animating;
        canvas.style.cursor = data.cursor === "pointer" ? "pointer" : "default";
        statusEl.classList.add("hidden");
        renderFrame();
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
      if (!state.staticHost && (state.pendingEvents.length > 0 || state.pendingReload || state.pendingReset)) {
        flushLive();
      } else if (!state.staticHost && state.animating && state.visible && !document.hidden && state.motion !== "off") {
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
    // Coalesce consecutive mousemoves
    if (ev.type === "mousemove" && state.pendingEvents.length > 0) {
      const last = state.pendingEvents[state.pendingEvents.length - 1];
      if (last.type === "mousemove") {
        last.x = ev.x;
        last.y = ev.y;
        flushLive();
        return;
      }
    }
    state.pendingEvents.push(ev);
    flushLive();
  }

  canvas.addEventListener("pointermove", (ev) => {
    const now = performance.now();
    const minInterval = state.dragging ? 16 : 28;
    if (now - state.lastMoveTs < minInterval) return;
    state.lastMoveTs = now;
    const p = toLogicalCoords(ev);
    queueEvent({ type: "mousemove", x: p.x, y: p.y });
  });

  canvas.addEventListener("contextmenu", (ev) => {
    ev.preventDefault();
  });

  canvas.addEventListener("pointerdown", (ev) => {
    canvas.focus({ preventScroll: true });
    state.dragging = true;
    try { canvas.setPointerCapture(ev.pointerId); } catch (_) {}
    const p = toLogicalCoords(ev);
    queueEvent({ type: "mousedown", x: p.x, y: p.y, button: ev.button === 2 ? 3 : 1 });
  });

  canvas.addEventListener("pointerup", (ev) => {
    state.dragging = false;
    try { canvas.releasePointerCapture(ev.pointerId); } catch (_) {}
    const p = toLogicalCoords(ev);
    queueEvent({ type: "mouseup", x: p.x, y: p.y, button: ev.button === 2 ? 3 : 1 });
  });

  canvas.addEventListener("pointercancel", (ev) => {
    if (state.dragging) {
      state.dragging = false;
      const p = toLogicalCoords(ev);
      queueEvent({ type: "mouseup", x: p.x, y: p.y, button: 1 });
    }
  });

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
    queueEvent({ type: "wheel", x: p.x, y: p.y, dx: ev.deltaX, dy: ev.deltaY });
  }, { passive: true });

  canvas.addEventListener("keydown", (ev) => {
    if (ev.metaKey || ev.ctrlKey || ev.altKey) return;
    if (ev.key === " ") {
      queueEvent({ type: "keydown", key: "Space", shift: ev.shiftKey });
      queueEvent({ type: "text", text: " " });
      ev.preventDefault();
    } else if (ev.key.length === 1) {
      queueEvent({ type: "text", text: ev.key });
      ev.preventDefault();
    } else if (
      ev.key === "Backspace" || ev.key === "Delete" || ev.key === "Enter" ||
      ev.key === "Escape" || ev.key === "Tab" || ev.key === "Home" || ev.key === "End" ||
      ev.key.startsWith("Arrow")
    ) {
      queueEvent({ type: "keydown", key: ev.key, shift: ev.shiftKey });
      ev.preventDefault();
    }
  });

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
    painted: false,
  };

  window.addEventListener("message", (ev) => {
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
    document.fonts.ready.then(() => {
      if (state.frame) renderFrame();
    });
  }

  state.pendingReload = true;
  flushLive();
})();
