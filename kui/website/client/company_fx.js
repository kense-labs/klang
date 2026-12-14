// Exact 1:1 port of KUI website/client/src/company/{floor,dock,heat_flow,belt,dots,guide}.rs
// + cover/flight.rs

import { Fusion } from "./solids.js";

const TAU = Math.PI * 2;
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const smooth01 = (t) => { const u = clamp(t, 0, 1); return u * u * (3 - 2 * u); };
const quintic = (t) => { const u = clamp(t, 0, 1); return u * u * u * (u * (u * 6 - 15) + 10); };
const easeOutCubic = (t) => { const u = clamp(t, 0, 1); return 1 - Math.pow(1 - u, 3); };
const setFlag = (el, attr, on) => {
  if (!el) return;
  if (el.hasAttribute(attr) !== !!on) el.toggleAttribute(attr, !!on);
};

export function blendPoint(a, b, u) {
  const t = quintic(u);
  return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t };
}

// =========================================================================
// Shared Flight Physics (exact port of cover/flight.rs)
// =========================================================================

export class Flight {
  constructor() {
    this.position = { x: 0, y: 0 };
    this.velocity = { x: 0, y: 0 };
    this.goal = { x: 0, y: 0 };
    this.stretch = 0;
    this.shear = 0;
    this.trip = null;
    this.last = 0;
  }
  place(p) {
    this.position = { x: p.x, y: p.y };
    this.goal = { x: p.x, y: p.y };
  }
  dist(a, b) { return Math.hypot(a.x - b.x, a.y - b.y); }
  aim(to, mode, now) {
    if (mode === "pointer" && this.dist(this.goal, to) > 0.35) {
      const dx = to.x - this.position.x;
      const dy = to.y - this.position.y;
      const dur = (span) => clamp(0.08 + 0.017 * Math.sqrt(Math.abs(span)), 0.12, 0.49);
      const ty = dur(dy);
      const delay = (Math.abs(this.velocity.x) < 40 && Math.abs(this.velocity.y) < 40 && Math.abs(dy) > 46 && Math.abs(dx) > 28) ? ty * 0.86 : 0;
      this.trip = { start: now, from: { ...this.position }, velocity: { ...this.velocity }, delay, tx: dur(dx), ty };
    }
    this.goal = { x: to.x, y: to.y };
  }
  step(now, mode, reduced) {
    const dt = this.last === 0 ? 0.016 : clamp((now - this.last) / 1000, 0, 0.064);
    this.last = now;
    if (reduced || mode === "held" || mode === "menu") {
      this.position = { ...this.goal };
      this.velocity = { x: 0, y: 0 };
      this.trip = null;
    } else if (mode === "scroll" || !this.trip) {
      const decay = Math.exp(-18 * dt);
      const follow = (p, v, g) => {
        const d = p - g;
        const slope = v + 18 * d;
        return [g + (d + slope * dt) * decay, (v - 18 * slope * dt) * decay];
      };
      [this.position.x, this.velocity.x] = follow(this.position.x, this.velocity.x, this.goal.x);
      [this.position.y, this.velocity.y] = follow(this.position.y, this.velocity.y, this.goal.y);
      this.trip = null;
    } else {
      const m = this.trip;
      const t = (now - m.start) / 1000;
      const axis = (from, to, speed, tt, sec) => {
        const u = clamp(tt / sec, 0, 1);
        const rest = 1 - u;
        return [
          from + (to - from) * quintic(u) + speed * sec * u * rest * rest * rest,
          (to - from) * 30 * u * u * rest * rest / sec + speed * rest * rest * (1 - 4 * u),
        ];
      };
      [this.position.x, this.velocity.x] = axis(m.from.x, this.goal.x, m.velocity.x, t - m.delay, m.tx);
      [this.position.y, this.velocity.y] = axis(m.from.y, this.goal.y, m.velocity.y, t, m.ty);
      if (t >= Math.max(m.tx + m.delay, m.ty)) this.trip = null;
    }
    const resting = !this.trip && this.dist(this.position, this.goal) < 0.35 && Math.hypot(this.velocity.x, this.velocity.y) < 5;
    if (resting) {
      this.position = { ...this.goal };
      this.velocity = { x: 0, y: 0 };
    }
    const vx = this.velocity.x, vy = this.velocity.y;
    const speed = Math.hypot(vx, vy);
    const power = Math.min(0.13, speed / 10500);
    const norm = Math.max(1, speed * speed);
    const blend = reduced ? 1 : 1 - Math.exp(-dt * 24);
    this.stretch += (power * (vx * vx - vy * vy) / norm - this.stretch) * blend;
    this.shear += (power * 2 * vx * vy / norm - this.shear) * blend;
    return resting;
  }
}

// =========================================================================
// 1. Hero GradientFloor (`company/floor.rs`) — 流光底幕
// =========================================================================

function initHeroFloor() {
  const hero = document.querySelector("[data-kense-hero]");
  const canvas = hero?.querySelector("[data-hero-floor]");
  if (!hero || !canvas) return;
  const TEX_W = 96, TEX_H = 58, PAD_X = 12, PAD_Y = 10;
  const GW = TEX_W + 2 * PAD_X, GH = TEX_H + 2 * PAD_Y;
  const CYCLE_MS = 7800;
  const STOPS = [[1, 0x77 / 255, 0], [1, 0, 0x55 / 255], [0, 0x73 / 255, 1]];

  canvas.width = TEX_W;
  canvas.height = TEX_H;
  const ctx = canvas.getContext("2d");
  if (!ctx) return;

  const colorBuf = new Float32Array(GW * GH * 4);
  const colorTmp = new Float32Array(GW * GH * 4);
  const lightBuf = new Float32Array(GW * GH);
  const lightTmp = new Float32Array(GW * GH);
  const imgData = ctx.createImageData(TEX_W, TEX_H);
  const rgba = imgData.data;

  const INV_SQRT3 = 0.57735026;
  function smoothThreePhase(t, p33, p66) {
    const s = Math.sin(t * TAU), c = Math.cos(t * TAU);
    const interp = (y0, y1, y2) => {
      const a0 = (y0 + y1 + y2) / 3;
      return a0 + (y0 - a0) * c + (y1 - y2) * INV_SQRT3 * s;
    };
    return [interp(0, p33[0], p66[0]), interp(0, p33[1], p66[1]), interp(1, p33[2], p66[2]), interp(1, p33[3], p66[3])];
  }

  function crestY(svgX, crests) {
    if (svgX < 291.3 || svgX > 3155.8) return null;
    const [ya, yb, yc, yd, ye] = crests;
    if (svgX <= 926.8) {
      const u = clamp((svgX - 291.3) / (926.8 - 291.3), 0, 1), inv = 1 - u;
      return inv * inv * inv * yb + 3 * inv * inv * u * (yb + 6) + 3 * inv * u * u * ya + u * u * u * ya;
    }
    if (svgX <= 1230.8) return ya;
    if (svgX <= 1510.8) return ya + (ye - ya) * ((svgX - 1230.8) / (1510.8 - 1230.8));
    if (svgX <= 1898.8) return ye;
    if (svgX <= 2189.3) return ye + (yd - ye) * ((svgX - 1898.8) / (2189.3 - 1898.8));
    if (svgX <= 2493.8) return yd;
    return yd + (yc - yd) * ((svgX - 2493.8) / (3155.8 - 2493.8));
  }

  function sampleGrad(svgY) {
    const g = clamp((svgY - 423.3) / (894.3 - 423.3), 0, 1);
    const [c0, c1, c2] = STOPS;
    if (g <= 0.302885) {
      const u = g / 0.302885;
      return [c0[0] + (c1[0] - c0[0]) * u, c0[1] + (c1[1] - c0[1]) * u, c0[2] + (c1[2] - c0[2]) * u];
    }
    if (g <= 0.673077) {
      const u = (g - 0.302885) / (0.673077 - 0.302885);
      return [c1[0] + (c2[0] - c1[0]) * u, c1[1] + (c2[1] - c1[1]) * u, c1[2] + (c2[2] - c1[2]) * u];
    }
    return c2;
  }

  function blurPlanar(buf, tmp, ch, sx, sy) {
    const rx = clamp(Math.round(sx * 0.90), 1, GW >> 1);
    const ry = clamp(Math.round(sy * 0.90), 1, GH >> 1);
    const invX = 1 / (2 * rx + 1), invY = 1 / (2 * ry + 1);
    const acc = new Float32Array(ch);
    for (let pass = 0; pass < 3; pass++) {
      for (let y = 0; y < GH; y++) {
        const row = y * GW;
        acc.fill(0);
        for (let k = 0; k <= rx; k++) for (let c = 0; c < ch; c++) acc[c] += buf[row * ch + c];
        for (let x = 1; x <= rx; x++) {
          const sx0 = Math.min(x, GW - 1);
          for (let c = 0; c < ch; c++) acc[c] += buf[(row + sx0) * ch + c];
        }
        for (let x = 0; x < GW; x++) {
          for (let c = 0; c < ch; c++) tmp[(row + x) * ch + c] = acc[c] * invX;
          const rem = Math.max(0, x - rx), add = Math.min(GW - 1, x + rx + 1);
          for (let c = 0; c < ch; c++) acc[c] += buf[(row + add) * ch + c] - buf[(row + rem) * ch + c];
        }
      }
      for (let x = 0; x < GW; x++) {
        acc.fill(0);
        for (let k = 0; k <= ry; k++) for (let c = 0; c < ch; c++) acc[c] += tmp[x * ch + c];
        for (let y = 1; y <= ry; y++) {
          const sy0 = Math.min(y, GH - 1);
          for (let c = 0; c < ch; c++) acc[c] += tmp[(sy0 * GW + x) * ch + c];
        }
        for (let y = 0; y < GH; y++) {
          for (let c = 0; c < ch; c++) buf[(y * GW + x) * ch + c] = acc[c] * invY;
          const rem = Math.max(0, y - ry), add = Math.min(GH - 1, y + ry + 1);
          for (let c = 0; c < ch; c++) acc[c] += tmp[(add * GW + x) * ch + c] - tmp[(rem * GW + x) * ch + c];
        }
      }
    }
  }

  let aspect = 0.42;
  let visible = true;
  let startMs = 0;
  let lastPaint = 0;
  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");

  function refreshAspect() {
    const r = canvas.getBoundingClientRect();
    aspect = (r.width > 1 && r.height > 1) ? clamp(r.height / r.width, 0.24, 0.85) : 0.42;
  }

  function render(phase) {
    const contW = 2200, contH = contW * aspect;
    let crests0, dc, dl;
    if (phase < 0) {
      crests0 = [583.4, 389.3, 456.3, 587.8, 318.8];
      dc = [0, 0, 1, 1]; dl = [0, 0, 1, 1];
    } else {
      const sh = (phase + 0.55) % 1;
      const a = sh * TAU;
      crests0 = [
        565.65 + 79.55 * Math.sin(a - 0.52),
        291.70 + 109.60 * Math.sin(a + 2.25),
        361.45 + 109.85 * Math.sin(a - 1.38),
        565.40 + 79.60 * Math.sin(a + 3.10),
        429.30 + 109.50 * Math.sin(a + 1.18),
      ];
      dc = smoothThreePhase(sh, [-120, -20, 1.05, 1.08], [100, 12, 0.98, 0.96]);
      dl = smoothThreePhase(sh, [-100, -10, 1.03, 1.00], [85, 10, 0.98, 0.94]);
    }
    colorBuf.fill(0);
    lightBuf.fill(0);

    const cLeft = -581.3, cTop = contH - 738.3, cOx = cLeft + 3447.1 * 0.5, cOy = cTop + 1514.1 * 0.7;
    const lLeft = -310.5, lTop = contH - 523.5, lOx = lLeft + 2904.96 * 0.5, lOy = lTop + 1275.97 * 0.7;
    const lScale = 3447.1 / 2904.96;

    const topC = new Array(GW), topL = new Array(GW);
    for (let gx = 0; gx < GW; gx++) {
      const u = (gx - PAD_X + 0.5) / TEX_W;
      const cx = u * contW;
      topC[gx] = crestY(cOx + (cx - dc[0] - cOx) / dc[2] - cLeft, crests0);
      topL[gx] = crestY((lOx + (cx - dl[0] - lOx) / dl[2] - lLeft) * lScale, crests0);
    }

    const dy0 = Math.max(1, Math.abs(contH / TEX_H / dc[3]));
    const dy1 = Math.max(1, Math.abs((contH / TEX_H / dl[3]) * lScale));

    for (let gy = 0; gy < GH; gy++) {
      const v = (gy - PAD_Y + 0.5) / TEX_H;
      const cy = v * contH;
      const ly0 = cOy + (cy - dc[1] - cOy) / dc[3] - cTop;
      const ly1 = (lOy + (cy - dl[1] - lOy) / dl[3] - lTop) * lScale;
      const bc0 = clamp((1222.8 - ly0) / dy0 + 0.5, 0, 1);
      const bc1 = clamp((1222.8 - ly1) / dy1 + 0.5, 0, 1);
      const rgb = sampleGrad(ly0);
      const row = gy * GW;
      for (let gx = 0; gx < GW; gx++) {
        if (bc0 > 0 && topC[gx] !== null) {
          const cov = clamp((ly0 - topC[gx]) / dy0 + 0.5, 0, 1) * bc0;
          if (cov > 0) {
            const idx = (row + gx) * 4;
            colorBuf[idx] = rgb[0] * cov;
            colorBuf[idx + 1] = rgb[1] * cov;
            colorBuf[idx + 2] = rgb[2] * cov;
            colorBuf[idx + 3] = cov;
          }
        }
        if (bc1 > 0 && topL[gx] !== null) {
          const cov = clamp((ly1 - topL[gx]) / dy1 + 0.5, 0, 1) * bc1;
          if (cov > 0) lightBuf[row + gx] = 0.80 * cov;
        }
      }
    }

    const pxX = TEX_W / contW, pxY = TEX_H / contH;
    blurPlanar(colorBuf, colorTmp, 4, 145.65 * pxX, 145.65 * pxY);
    blurPlanar(lightBuf, lightTmp, 1, 122.74 * pxX, 122.74 * pxY);

    const bg = document.documentElement.dataset.theme === "dark" ? 0 : 1;
    for (let y = 0; y < TEX_H; y++) {
      for (let x = 0; x < TEX_W; x++) {
        const src = (y + PAD_Y) * GW + (x + PAD_X);
        const ci = src * 4;
        const ca = clamp(colorBuf[ci + 3], 0, 1);
        const la = clamp(lightBuf[src], 0, 1);
        const dst = (y * TEX_W + x) * 4;
        rgba[dst] = Math.round(clamp(bg * (1 - ca) + colorBuf[ci] + la, 0, 1) * 255);
        rgba[dst + 1] = Math.round(clamp(bg * (1 - ca) + colorBuf[ci + 1] + la, 0, 1) * 255);
        rgba[dst + 2] = Math.round(clamp(bg * (1 - ca) + colorBuf[ci + 2] + la, 0, 1) * 255);
        rgba[dst + 3] = 255;
      }
    }
    ctx.putImageData(imgData, 0, 0);
    canvas.hidden = false;
  }

  refreshAspect();
  render(reducedMq?.matches ? -1 : 0);

  function tick(now) {
    if (reducedMq?.matches) { render(-1); return; }
    if (!visible || document.hidden) return;
    if (!startMs) startMs = now;
    if (!lastPaint || now - lastPaint >= 44) {
      lastPaint = now;
      render(((now - startMs) % CYCLE_MS) / CYCLE_MS);
    }
    requestAnimationFrame(tick);
  }
  if ("IntersectionObserver" in window) {
    new IntersectionObserver((es) => {
      visible = es.some((e) => e.isIntersecting);
      if (visible) requestAnimationFrame(tick);
    }).observe(hero);
  }
  window.addEventListener("resize", refreshAspect);
  new MutationObserver(() => render(reducedMq?.matches ? -1 : ((performance.now() - (startMs || 0)) % CYCLE_MS) / CYCLE_MS))
    .observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
  requestAnimationFrame(tick);
}

// =========================================================================
// 2. WebGL Liquid-Meniscus Command Dock (`company/dock.rs`)
// =========================================================================

function initCommandDock() {
  const dock = document.querySelector("[data-command-dock]");
  const btn = dock?.querySelector("[data-dock-button]");
  const canvas = dock?.querySelector("[data-dock-shape]");
  if (!dock || !btn || !canvas) return;

  const DETACH_PX = 21, REATTACH_DUR = 0.42;
  const VS = "attribute vec2 p; void main(){gl_Position=vec4(p,0.,1.);}";
  const FS = `
precision highp float;
uniform vec2 resolution;
uniform float dpr, width, lift, grow, jelly, compact;
uniform vec3 ink;
float unionSmooth(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * h * k / 6.0;
}
float surface(vec2 p) {
    float radius = 31.0 - 7.5 * compact;
    float center = 31.0 + (1.0 - grow) * 86.0;
    vec2 q = p - vec2(0.0, center);
    q.x -= jelly * q.y * 1.45;
    q /= vec2(1.0 - jelly, 1.0 + jelly);
    float segment = max(0.0, width * 0.5 - 24.0 - 1.5 * compact - radius);
    float body = length(vec2(max(abs(q.x) - segment, 0.0), q.y)) - radius;
    float edge = 62.0 + lift + 3.0 - p.y;
    return unionSmooth(body, edge, 70.0);
}
void main() {
    vec2 p = vec2(gl_FragCoord.x, resolution.y - gl_FragCoord.y) / dpr;
    p -= vec2(80.0 + width * 0.5, 48.0);
    float field = surface(p);
    float alpha = 1.0 - smoothstep(-0.7 / dpr, 0.7 / dpr, field);
    float normalY = clamp(surface(p + vec2(0.0, 0.5)) - surface(p - vec2(0.0, 0.5)), -1.0, 1.0);
    float rim = exp(-abs(field + 1.0) * 1.3);
    vec3 face = mix(ink, vec3(1.0), rim * max(-normalY, 0.0) * 0.19);
    face *= 1.0 - rim * max(normalY, 0.0) * 0.18;
    float contact = (1.0 - smoothstep(-0.4, 0.8, surface(p - vec2(0.0, 1.0)))) * 0.24;
    float soft = (1.0 - smoothstep(-0.5, 1.8, surface(p - vec2(0.0, 2.0)))) * 0.22;
    float shadow = (contact + soft * (1.0 - contact)) * compact * (1.0 - alpha);
    gl_FragColor = vec4(face * alpha, alpha + shadow);
}`;

  const gl = canvas.getContext("webgl", { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, preserveDrawingBuffer: true });
  let prog = null, attrP = 0, locs = {};
  if (gl) {
    const sh = (ty, src) => { const s = gl.createShader(ty); gl.shaderSource(s, src); gl.compileShader(s); return s; };
    prog = gl.createProgram();
    gl.attachShader(prog, sh(gl.VERTEX_SHADER, VS));
    gl.attachShader(prog, sh(gl.FRAGMENT_SHADER, FS));
    gl.linkProgram(prog);
    if (gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      const buf = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, buf);
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, -1,1, 1,-1, 1,1]), gl.STATIC_DRAW);
      attrP = Math.max(0, gl.getAttribLocation(prog, "p"));
      for (const n of ["resolution","dpr","width","lift","grow","jelly","compact","ink"]) locs[n] = gl.getUniformLocation(prog, n);
    } else prog = null;
  }

  function parseInk() {
    const col = getComputedStyle(canvas).color || "";
    const m = col.match(/[\d.]+/g);
    return (m && m.length >= 3) ? [clamp(+m[0]/255,0,1), clamp(+m[1]/255,0,1), clamp(+m[2]/255,0,1)] : [0.09, 0.09, 0.09];
  }

  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  let birth = 0, detachT = -1, armedTop = window.scrollY < 8, reattachT = -1, armedReattach = false;
  let prevP = null, springPos = 0, springVel = 0, hoverUntil = 0, lastMs = 0, raf = 0;

  function req() { if (!raf) raf = requestAnimationFrame(tick); }

  function tick(now) {
    raf = 0;
    if (document.hidden || window.innerWidth <= 680) { lastMs = 0; return; }
    const dtMs = lastMs === 0 ? 16 : clamp(now - lastMs, 1, 40);
    lastMs = now;
    const red = !!reducedMq?.matches;

    if (red) { springPos = 0; springVel = 0; }
    else {
      let rem = dtMs / 1000;
      while (rem > 0) {
        const step = Math.min(rem, 0.008);
        springVel += (-420 * springPos - 26 * springVel) * step;
        springPos += springVel * step;
        rem -= step;
      }
      if (Math.abs(springPos) < 0.02 && Math.abs(springVel) < 0.2) { springPos = 0; springVel = 0; }
    }

    birth = Math.min(1, birth + dtMs / 880);
    const scrollY = Math.max(0, window.scrollY || 0);
    const grow = (red || scrollY > 0) ? 1 : quintic(birth);
    const p = scrollY + (red ? 0 : Math.min(100, scrollY * 0.18));

    if (p < 8) { armedTop = true; detachT = -1; }
    if (red) { detachT = -1; armedTop = false; }
    else if (armedTop && p >= DETACH_PX) { detachT = 0; armedTop = false; }
    else if (detachT >= 0) detachT = Math.min(1.2, detachT + dtMs / 1000);

    const lt = Math.max(0, detachT), detached = detachT >= 0;
    const g = quintic((p - 8) / (DETACH_PX - 8));
    const snapWave = lt < 1.2 ? 62 * Math.exp(-7 * lt) * Math.sin(19 * lt) : 0;
    const detachLift = detached ? g * (54 * quintic(lt / 0.08) + snapWave) : 0;
    const detachJelly = (detached && lt < 1.2) ? g * 0.1 * Math.exp(-5 * lt) * Math.sin(23 * lt) : 0;
    const attachedFrac = 1 - g;
    const baseLift = p + detachLift - 10 * attachedFrac;

    if (red) { reattachT = -1; armedReattach = false; }
    else {
      if (p > DETACH_PX + 24) { armedReattach = true; reattachT = -1; }
      if (armedReattach && prevP !== null && p < prevP && baseLift <= DETACH_PX) { reattachT = 0; armedReattach = false; }
      else if (reattachT >= 0) reattachT = Math.min(REATTACH_DUR, reattachT + dtMs / 1000);
    }
    prevP = p;

    let suction = 0;
    if (reattachT >= 0 && reattachT < REATTACH_DUR) {
      if (reattachT < 0.09) suction = quintic(reattachT / 0.09);
      else if (reattachT < 0.24) suction = 1 - 1.18 * quintic((reattachT - 0.09) / 0.15);
      else suction = -0.18 * (1 - quintic((reattachT - 0.24) / (REATTACH_DUR - 0.24)));
    }
    const settledLift = baseLift - 20 * suction * attachedFrac;
    const lift = settledLift - springPos;
    const jelly = detachJelly - 0.15 * suction * attachedFrac - clamp(springPos * 0.012, -0.04, 0.12);
    const compact = quintic((settledLift - DETACH_PX) / 48);

    if (lift > window.innerHeight + 100) {
      dock.style.visibility = "hidden";
      dock.inert = true;
      lastMs = 0;
      return;
    }
    dock.style.visibility = "visible";
    dock.inert = false;
    dock.style.setProperty("--dock-content-y", `${(-5 * attachedFrac).toFixed(2)}px`);
    dock.style.transform = `translate(-50%, ${(-lift).toFixed(2)}px)`;

    const btnW = btn.clientWidth;
    const dpr = clamp(window.devicePixelRatio || 1, 1, 2);
    if (gl && prog && btnW > 4) {
      const cssW = btnW + 160, cssH = 112 + clamp(lift, 0, 160) + 8;
      const pw = Math.max(1, Math.round(cssW * dpr)), ph = Math.max(1, Math.round(cssH * dpr));
      if (canvas.width !== pw || canvas.height !== ph) {
        canvas.width = pw; canvas.height = ph;
        canvas.style.width = `${cssW.toFixed(1)}px`;
        canvas.style.height = `${cssH.toFixed(1)}px`;
      }
      const ink = parseInk();
      gl.viewport(0, 0, pw, ph);
      gl.useProgram(prog);
      gl.enableVertexAttribArray(attrP);
      gl.vertexAttribPointer(attrP, 2, gl.FLOAT, false, 0, 0);
      gl.uniform2f(locs.resolution, pw, ph);
      gl.uniform1f(locs.dpr, dpr);
      gl.uniform1f(locs.width, btnW);
      gl.uniform1f(locs.lift, lift);
      gl.uniform1f(locs.grow, grow);
      gl.uniform1f(locs.jelly, jelly);
      gl.uniform1f(locs.compact, compact);
      gl.uniform3f(locs.ink, ink[0], ink[1], ink[2]);
      gl.drawArrays(gl.TRIANGLES, 0, 6);
      dock.style.setProperty("--dock-surface-y", `${((1 - grow) * 86).toFixed(2)}px`);
      dock.style.setProperty("--dock-content", `${quintic((grow - 0.28) / 0.72).toFixed(3)}`);
      btn.setAttribute("data-shader-ready", "1");
      canvas.style.visibility = "visible";
    }
    const keep = (birth < 1 && !red && scrollY === 0) || (detached && lt < 1.2) || (reattachT >= 0 && reattachT < REATTACH_DUR) || springPos !== 0 || springVel !== 0 || now < hoverUntil;
    if (keep) req(); else lastMs = 0;
  }

  window.addEventListener("scroll", req, { passive: true });
  window.addEventListener("resize", req);
  btn.addEventListener("pointerenter", () => { springVel += 95; hoverUntil = performance.now() + 260; req(); });
  btn.addEventListener("pointerleave", () => { springVel -= 65; hoverUntil = performance.now() + 260; req(); });
  btn.addEventListener("click", () => { springVel += 160; req(); });
  new MutationObserver(req).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
  req();
}

// =========================================================================
// 3. WebGL FBM Silk-Caustic Heat-Flow CTA (`company/heat_flow.rs`)
// =========================================================================

function initHeatFlow() {
  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  if (reducedMq?.matches) return;
  const target = document.querySelector("[data-heat-flow]");
  const canvas = target?.querySelector("canvas");
  if (!target || !canvas) return;
  const gl = canvas.getContext("webgl", { alpha: false, antialias: false, depth: false });
  if (!gl) return;

  const VS = "attribute vec2 a_pos; varying vec2 v_uv; void main(){v_uv=a_pos*0.5+0.5;gl_Position=vec4(a_pos,0.0,1.0);}";
  const FS = `
precision mediump float;
varying vec2 v_uv;
uniform vec2 u_res, u_pointer;
uniform float u_time, u_hover;
float hash(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.,1.)),f.x),f.y);}
float fbm(vec2 p){float v=0.0,a=0.54;mat2 r=mat2(0.82,-0.57,0.57,0.82);for(int i=0;i<4;i++){v+=a*noise(p);p=r*p*1.88+8.17;a*=0.5;}return v;}
vec3 palette(float h){
  vec3 c0=vec3(0.075,0.078,0.095),c1=vec3(0.16,0.24,0.44),c2=vec3(0.46,0.20,0.34),c3=vec3(0.86,0.48,0.22),c4=vec3(0.24,0.52,0.92);
  vec3 col=mix(c0,c1,smoothstep(0.08,0.36,h));col=mix(col,c2,smoothstep(0.32,0.58,h));col=mix(col,c3,smoothstep(0.54,0.78,h));
  return mix(col,c4,smoothstep(0.74,0.98,h));
}
void main(){
  float aspect=u_res.x/max(u_res.y,1.0);
  vec2 p=(v_uv-0.5)*vec2(aspect,1.0);
  float t=u_time*(0.42+u_hover*0.28);
  vec2 w=vec2(fbm(p*0.95+vec2(t*0.45,-t*0.32)),fbm(p*1.15+vec2(-t*0.28,t*0.42)+4.7));
  vec2 fp=p*0.72+w*1.65+vec2(0.1*t,-0.55*t);
  float caustic=abs(sin(fp.x*3.8+w.x*1.8)+sin(fp.y*4.4-w.y*1.5+t*0.4))*0.5;
  float field=pow(clamp(caustic,0.0,1.0),1.55)*0.62+fbm(fp)*0.34;
  vec2 ptr=(u_pointer-0.5)*vec2(aspect,1.0);
  float ptrHeat=exp(-dot(p-ptr,p-ptr)*2.2)*(0.22+u_hover*0.48);
  vec2 q=abs(p)-vec2(aspect*0.5-0.5,0.0);
  float edgeDist=abs(length(max(q,0.0))+min(max(q.x,q.y),0.0)-0.48);
  float rim=exp(-edgeDist*8.5)*(0.18+u_hover*0.24);
  float centerCalm=smoothstep(0.78,0.14,length(p*vec2(0.55,1.0)));
  float heat=clamp(field*(0.48+u_hover*0.32)+ptrHeat+rim-centerCalm*0.18,0.0,1.0);
  vec3 col=palette(heat)+vec3((hash(floor(gl_FragCoord.xy))-0.5)*0.035);
  gl_FragColor=vec4(clamp(col,0.0,1.0),1.0);
}`;
  const sh = (ty, src) => { const s = gl.createShader(ty); gl.shaderSource(s, src); gl.compileShader(s); return s; };
  const prog = gl.createProgram();
  gl.attachShader(prog, sh(gl.VERTEX_SHADER, VS));
  gl.attachShader(prog, sh(gl.FRAGMENT_SHADER, FS));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) return;
  const buf = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buf);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, -1,1, 1,-1, 1,1]), gl.STATIC_DRAW);
  const aPos = gl.getAttribLocation(prog, "a_pos");
  const uRes = gl.getUniformLocation(prog, "u_res");
  const uPtr = gl.getUniformLocation(prog, "u_pointer");
  const uTime = gl.getUniformLocation(prog, "u_time");
  const uHov = gl.getUniformLocation(prog, "u_hover");

  let px = 0.5, py = 0.5, gpx = 0.5, gpy = 0.5, hov = 0, ghov = 0, vis = true, startMs = 0, lastMs = 0;
  function syncSize() {
    const dpr = clamp(window.devicePixelRatio || 1, 1, 1.25);
    const w = Math.max(1, Math.round(target.clientWidth * dpr));
    const h = Math.max(1, Math.round(target.clientHeight * dpr));
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
  }
  target.addEventListener("pointerenter", () => { ghov = 1; });
  target.addEventListener("pointerleave", () => { ghov = 0; gpx = 0.5; gpy = 0.5; });
  target.addEventListener("pointermove", (e) => {
    const r = target.getBoundingClientRect();
    gpx = clamp((e.clientX - r.left) / Math.max(1, r.width), 0, 1);
    gpy = clamp((e.clientY - r.top) / Math.max(1, r.height), 0, 1);
  });
  function tick(now) {
    if (!vis || document.hidden) return;
    const minDt = (hov > 0.02 || ghov > 0.02) ? 15 : 32;
    if (!lastMs || now - lastMs >= minDt) {
      lastMs = now;
      if (!startMs) startMs = now;
      px += (gpx - px) * 0.16; py += (gpy - py) * 0.16; hov += (ghov - hov) * 0.12;
      syncSize();
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.useProgram(prog);
      gl.enableVertexAttribArray(aPos);
      gl.vertexAttribPointer(aPos, 2, gl.FLOAT, false, 0, 0);
      gl.uniform2f(uRes, canvas.width, canvas.height);
      gl.uniform2f(uPtr, px, 1 - py);
      gl.uniform1f(uTime, (now - startMs) / 1000);
      gl.uniform1f(uHov, hov);
      gl.drawArrays(gl.TRIANGLES, 0, 6);
      target.setAttribute("data-heat-ready", "1");
    }
    requestAnimationFrame(tick);
  }
  if ("IntersectionObserver" in window) {
    new IntersectionObserver((es) => { vis = es.some((e) => e.isIntersecting); if (vis) requestAnimationFrame(tick); }).observe(target);
  }
  requestAnimationFrame(tick);
}

// =========================================================================
// 4. Spring-Driven Rotating Hero Product Belt (`company/belt.rs`)
//    1:1 port including 3D perspective flip-card tooltip & `kense:belt-change`
// =========================================================================

function initHeroBelt() {
  const region = document.querySelector("[data-hero-belt-region]");
  const anchor = region?.querySelector("[data-hero-solution-word]");
  const hintRoot = document.querySelector("[data-hero-hint]") || document.getElementById("kense-hero-hint");
  if (!region || !anchor || !hintRoot) return;

  // Move `#kense-hero-hint` to `document.body` so hero `overflow: clip` never clips the 3D flip card.
  if (document.body && hintRoot.parentElement !== document.body) {
    document.body.appendChild(hintRoot);
  }

  const items = [...region.querySelectorAll("[data-belt-item]")].map((el) => ({
    el,
    domain: el.getAttribute("data-belt-item") || "",
    href: el.getAttribute("data-belt-href") || "#",
    external: el.getAttribute("data-belt-ext") === "1",
    prod: el.getAttribute("data-belt-prod") || "",
    phrase: (el.querySelector(".kense-belt-phrase")?.textContent || el.textContent || "").trim(),
    hint: el.getAttribute("data-belt-hint") || "",
    w: el.offsetWidth > 12 ? el.offsetWidth : 220,
  }));
  if (!items.length) return;

  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  setFlag(region, "data-belt-ready", true);

  let pos = 0, vel = 0, goal = 0, stepY = 56, activeIdx = 0;
  let visible = true, hovered = false, focused = false, hintHovered = false, scrubbing = false;
  let autoTimer = 0, snapTimer = 0, closeTimer = 0;
  let flip = null; // { outgoing, incoming, startMs }
  let lastMs = 0, raf = 0;

  const clearTimer = (id) => { if (id) clearTimeout(id); return 0; };

  function measure() {
    const fs = parseFloat(getComputedStyle(anchor).fontSize) || 36;
    stepY = Math.max(40, fs * 1.66);
    for (const it of items) {
      const w = it.el.offsetWidth;
      if (w > 12) it.w = w;
    }
  }

  function clearFlip() {
    if (!flip) return;
    flip.outgoing.remove();
    flip.incoming.style.removeProperty("opacity");
    flip.incoming.style.removeProperty("transform");
    flip = null;
  }

  function positionHint() {
    if (!hintRoot.hasAttribute("data-open")) return;
    const vw = window.innerWidth || 1280;
    const r = anchor.getBoundingClientRect();
    const hw = Math.min(vw - 32, Math.max(280, hintRoot.offsetWidth || 280));
    const hh = Math.max(118, hintRoot.offsetHeight || 118);
    const x = clamp(r.left + (r.width - hw) * 0.5, 16, Math.max(16, vw - hw - 16));
    const y = (r.top - hh - 14 >= 64) ? r.top - hh - 14 : r.bottom + 14;
    hintRoot.style.left = `${x.toFixed(1)}px`;
    hintRoot.style.top = `${y.toFixed(1)}px`;
  }

  function openHint() {
    closeTimer = clearTimer(closeTimer);
    setFlag(hintRoot, "data-open", true);
    hintRoot.setAttribute("aria-hidden", "false");
    positionHint();
    document.dispatchEvent(new Event("kense:belt-change"));
  }

  function closeHint() {
    closeTimer = clearTimer(closeTimer);
    if (!hintRoot.hasAttribute("data-open")) return;
    clearFlip();
    setFlag(hintRoot, "data-open", false);
    hintRoot.setAttribute("aria-hidden", "true");
    document.dispatchEvent(new Event("kense:belt-change"));
  }

  function syncHintDomain(domain, animate3d) {
    clearFlip();
    const cards = [...hintRoot.querySelectorAll("[data-hint-card]")];
    let prevVisible = null;
    let nextCard = null;
    for (const card of cards) {
      const isMatch = card.getAttribute("data-hint-card") === domain;
      if (!card.hidden && !isMatch) prevVisible = card;
      card.hidden = !isMatch;
      if (isMatch) nextCard = card;
    }
    if (animate3d && !reducedMq?.matches && hintRoot.hasAttribute("data-open") && prevVisible && nextCard) {
      const outgoing = prevVisible.cloneNode(true);
      outgoing.hidden = false;
      outgoing.setAttribute("aria-hidden", "true");
      outgoing.style.position = "absolute";
      outgoing.style.left = "0";
      outgoing.style.top = "0";
      outgoing.style.pointerEvents = "none";
      outgoing.style.zIndex = "0";
      nextCard.style.position = "relative";
      nextCard.style.zIndex = "1";
      hintRoot.insertBefore(outgoing, nextCard);
      flip = { outgoing, incoming: nextCard, startMs: performance.now() };
    }
    positionHint();
  }

  function applyVisuals() {
    const n = items.length;
    if (!n) return;
    const base = Math.floor(pos);
    const frac = pos - base;
    const t = smooth01(frac);
    const i0 = ((base % n) + n) % n;
    const i1 = (i0 + 1) % n;
    const w = items[i0].w + (items[i1].w - items[i0].w) * t;
    if (w > 12) anchor.style.width = `${w.toFixed(1)}px`;

    const half = n * 0.5;
    items.forEach((it, idx) => {
      const raw = ((idx - pos) % n + n) % n;
      const rel = raw >= half ? raw - n : raw;
      const fade = smooth01(Math.min(1, Math.abs(rel)));
      const op = Math.abs(rel) > 1.08 ? 0 : Math.max(0, 1 - 0.89 * fade);
      setFlag(it.el, "data-active", Math.abs(rel) < 0.5);
      it.el.style.transform = `translate3d(-50%, -50%, 0) translate3d(0, ${(rel * stepY).toFixed(2)}px, 0)`;
      it.el.style.opacity = op.toFixed(3);
    });

    const nearest = ((Math.round(pos) % n) + n) % n;
    if (nearest !== activeIdx) {
      activeIdx = nearest;
      const it = items[nearest];
      anchor.setAttribute("data-domain", it.domain);
      anchor.setAttribute("href", it.href);
      anchor.setAttribute("aria-label", `${it.phrase} · ${it.prod}`);
      anchor.setAttribute("data-kense-hint", it.hint);
      if (it.external) { anchor.setAttribute("target", "_blank"); anchor.setAttribute("rel", "noreferrer"); }
      else { anchor.removeAttribute("target"); anchor.removeAttribute("rel"); }
      syncHintDomain(it.domain, true);
      document.dispatchEvent(new Event("kense:belt-change"));
    } else if (hintRoot.hasAttribute("data-open")) {
      positionHint();
    }
  }

  function req() { if (!raf) raf = requestAnimationFrame(tick); }

  function tick(now) {
    raf = 0;
    if (document.hidden) { lastMs = 0; return; }
    const dt = lastMs === 0 ? 0.016 : clamp((now - lastMs) / 1000, 0.001, 0.032);
    lastMs = now;

    let keep = false;
    if (reducedMq?.matches) {
      pos = Math.round(goal);
      vel = 0;
    } else {
      const omega = 15.0;
      const err = pos - goal;
      const expTerm = Math.exp(-omega * dt);
      const k = vel + omega * err;
      pos = goal + (err + k * dt) * expTerm;
      vel = (vel - omega * k * dt) * expTerm;
      if (!scrubbing && Math.abs(pos - goal) < 0.0006 && Math.abs(vel) < 0.008) {
        pos = goal; vel = 0;
      } else {
        keep = true;
      }
    }

    applyVisuals();

    if (flip) {
      const elapsed = Math.max(0, now - flip.startMs);
      const pOut = clamp(elapsed / 420, 0, 1);
      const pIn = clamp((elapsed - 35) / 460, 0, 1);
      const eo = smooth01(pOut);
      const ei = easeOutCubic(pIn);
      flip.outgoing.style.opacity = Math.max(0, 1 - eo * 1.15).toFixed(3);
      flip.outgoing.style.transform = `translate3d(0, ${(-18 * eo).toFixed(1)}px, ${(-96 * eo).toFixed(1)}px) rotateX(${(6 * eo).toFixed(2)}deg)`;
      flip.incoming.style.opacity = ei.toFixed(3);
      flip.incoming.style.transform = `translate3d(0, ${(26 * (1 - ei)).toFixed(1)}px, ${(56 * (1 - ei)).toFixed(1)}px) rotateX(${(-5 * (1 - ei)).toFixed(2)}deg)`;
      if (pOut >= 1 && pIn >= 1) clearFlip();
      else keep = true;
    }

    if (keep) req();
    else lastMs = 0;
  }

  function scheduleAuto() {
    autoTimer = clearTimer(autoTimer);
    if (!visible || hovered || focused || hintHovered || scrubbing || document.hidden || reducedMq?.matches) return;
    autoTimer = setTimeout(() => {
      autoTimer = 0;
      if (!visible || hovered || focused || hintHovered || scrubbing || document.hidden) return;
      goal = Math.round(pos) + 1;
      req();
      scheduleAuto();
    }, 2950);
  }

  function scheduleClose() {
    closeTimer = clearTimer(closeTimer);
    closeTimer = setTimeout(() => {
      closeTimer = 0;
      if (!hovered && !focused && !hintHovered) closeHint();
      scheduleAuto();
    }, 140);
  }

  measure();
  applyVisuals();
  syncHintDomain(items[0].domain, false);
  scheduleAuto();

  if ("ResizeObserver" in window) {
    new ResizeObserver(() => { measure(); applyVisuals(); }).observe(region);
  }
  if ("IntersectionObserver" in window) {
    new IntersectionObserver((entries) => {
      visible = entries.some((e) => e.isIntersecting);
      scheduleAuto();
    }).observe(region);
  }
  document.fonts?.ready?.then(() => { measure(); applyVisuals(); });

  anchor.addEventListener("pointerenter", (e) => {
    if (e.pointerType === "touch") return;
    hovered = true;
    autoTimer = clearTimer(autoTimer);
    openHint();
    req();
  });
  anchor.addEventListener("pointerleave", () => { hovered = false; scheduleClose(); });
  anchor.addEventListener("focus", () => {
    focused = true;
    autoTimer = clearTimer(autoTimer);
    openHint();
  });
  anchor.addEventListener("blur", () => { focused = false; scheduleClose(); });

  hintRoot.addEventListener("pointerenter", () => {
    hintHovered = true;
    closeTimer = clearTimer(closeTimer);
    autoTimer = clearTimer(autoTimer);
  });
  hintRoot.addEventListener("pointerleave", () => { hintHovered = false; scheduleClose(); });

  region.addEventListener("wheel", (e) => {
    if (e.ctrlKey) return;
    const raw = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    const scale = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? 400 : 1;
    const delta = raw * scale;
    if (Math.abs(delta) < 0.5) return;
    e.preventDefault();
    autoTimer = clearTimer(autoTimer);
    snapTimer = clearTimer(snapTimer);
    if (reducedMq?.matches) {
      goal = Math.round(pos) + Math.sign(delta);
      pos = goal;
      applyVisuals();
      return;
    }
    scrubbing = true;
    const step = clamp(delta / 170, -0.68, 0.68);
    goal = clamp(goal + step, pos - 1.6, pos + 1.6);
    req();
    snapTimer = setTimeout(() => {
      snapTimer = 0;
      scrubbing = false;
      goal = Math.round(goal);
      req();
      scheduleAuto();
    }, 115);
  }, { passive: false });

  document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeHint(); });
  window.addEventListener("scroll", () => closeHint(), { passive: true });
  window.addEventListener("resize", () => { measure(); applyVisuals(); positionHint(); });
  document.addEventListener("visibilitychange", scheduleAuto);
}

// =========================================================================
// 5. Reactive Dot-Matrix Cursor Field (`company/dots.rs`)
// =========================================================================

function initDotFields() {
  document.querySelectorAll("[data-kense-dots]").forEach((canvas) => {
    const ctx = canvas.getContext("2d");
    const section = canvas.parentElement;
    if (!ctx || !section) return;
    canvas.style.opacity = "1";
    let ptr = null, spx = 0, spy = 0, str = 0, inView = true, lastMs = 0, raf = 0;

    function paint() {
      const r = canvas.getBoundingClientRect();
      const w = Math.max(320, r.width), h = Math.max(240, r.height);
      const dpr = clamp(window.devicePixelRatio || 1, 1, 2);
      const pw = Math.round(w * dpr), ph = Math.round(h * dpr);
      if (canvas.width !== pw || canvas.height !== ph) { canvas.width = pw; canvas.height = ph; }
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);

      const dark = document.documentElement.dataset.theme === "dark";
      ctx.fillStyle = dark ? "rgba(255,255,255,0.085)" : "rgba(18,19,22,0.075)";
      const sp = 20, cols = Math.ceil(w / sp), rows = Math.ceil(h / sp);
      const cx = w * 0.5, cy = h * 0.42;

      ctx.beginPath();
      for (let rr = 0; rr <= rows; rr++) {
        const y = rr * sp + 10;
        for (let cc = 0; cc <= cols; cc++) {
          const x = cc * sp + 10;
          const ring = Math.abs(Math.hypot((x - cx) / 150, (y - cy) / 110) - 1);
          const rad = ring < 0.14 ? 1.45 : 1.0;
          let px = x, py = y;
          if (str > 0.01) {
            const dx = x - spx, dy = y - spy, d2 = dx * dx + dy * dy;
            if (d2 < 25600 && d2 > 1) {
              const d = Math.sqrt(d2);
              const push = Math.pow(1 - d / 160, 2) * 4.5 * str;
              px += (dx / d) * push; py += (dy / d) * push;
            }
          }
          ctx.moveTo(px + rad, py);
          ctx.arc(px, py, rad, 0, TAU);
        }
      }
      ctx.fill();

      if (str > 0.02) {
        ctx.fillStyle = dark ? "rgba(255,255,255,0.34)" : "rgba(18,19,22,0.28)";
        ctx.beginPath();
        const c0 = Math.max(0, Math.floor((spx - 165) / sp)), c1 = Math.min(cols, Math.ceil((spx + 165) / sp));
        const r0 = Math.max(0, Math.floor((spy - 165) / sp)), r1 = Math.min(rows, Math.ceil((spy + 165) / sp));
        for (let rr = r0; rr <= r1; rr++) {
          const y = rr * sp + 10;
          for (let cc = c0; cc <= c1; cc++) {
            const x = cc * sp + 10;
            const dx = x - spx, dy = y - spy, d = Math.hypot(dx, dy);
            if (d < 160) {
              const wf = Math.pow(1 - d / 160, 2) * str;
              const push = wf * 4.5;
              const px = d > 1 ? x + (dx / d) * push : x;
              const py = d > 1 ? y + (dy / d) * push : y;
              const rad = 1.1 + wf * 1.35;
              ctx.moveTo(px + rad, py);
              ctx.arc(px, py, rad, 0, TAU);
            }
          }
        }
        ctx.fill();
      }
    }

    function req() { if (!raf) raf = requestAnimationFrame(tick); }
    function tick(now) {
      raf = 0;
      const dt = lastMs ? clamp((now - lastMs) / 1000, 0.001, 0.05) : 0.016;
      lastMs = now;
      const goal = (inView && ptr) ? 1 : 0;
      const blend = 1 - Math.exp(-12 * dt);
      str += (goal - str) * blend;
      if (ptr) { spx += (ptr[0] - spx) * blend; spy += (ptr[1] - spy) * blend; }
      paint();
      if (inView && (Math.abs(str - goal) > 0.005 || (ptr && Math.hypot(ptr[0] - spx, ptr[1] - spy) > 0.4))) req();
      else lastMs = 0;
    }

    section.addEventListener("pointermove", (e) => {
      const r = canvas.getBoundingClientRect();
      ptr = [e.clientX - r.left, e.clientY - r.top];
      if (str < 0.01) { spx = ptr[0]; spy = ptr[1]; }
      req();
    });
    section.addEventListener("pointerleave", () => { ptr = null; req(); });
    window.addEventListener("resize", paint);
    new MutationObserver(paint).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
    paint();
  });
}

// =========================================================================
// 6. Unified `#kense-guide` Companion (`company/guide.rs`, 1:1 faithful port)
//    In-place morphing shell, `--look-x`/`--look-y` eyes, parabolic hops,
//    damped cushion spring, tapered comet trail, 3D solid fusion (0..10),
//    staggered speech, copy celebration, & strict topbar/mega non-collision.
// =========================================================================

const SOLID_KIND_TO_IDX = {
  runtime: 0,
  ui: 1,
  agent: 2,
  "clay-vault": 3,
  "clay-shield": 4,
  "clay-release": 5,
  "clay-rust": 6,
  studio: 7,
  klang: 8,
  krun: 9,
  kfik: 10,
};
const IDX_TO_SOLID_KIND = [
  "runtime",
  "ui",
  "agent",
  "clay-vault",
  "clay-shield",
  "clay-release",
  "clay-rust",
  "studio",
  "klang",
  "krun",
  "kfik",
];

function escapeHtmlChar(ch) {
  if (ch === "&") return "&amp;";
  if (ch === "<") return "&lt;";
  if (ch === ">") return "&gt;";
  if (ch === '"') return "&quot;";
  return ch;
}

export function initKenseGuide() {
  const root = document.querySelector(".kense-home") || document;
  const guide = root.querySelector("#kense-guide");
  if (!guide || guide.hasAttribute("data-guide-bound")) return;

  const shell = guide.querySelector(".kense-guide-shell");
  const trigger = guide.querySelector(".kense-guide-trigger");
  const choices = guide.querySelector(".kense-guide-choices");
  const speech = guide.querySelector(".kense-guide-speech");
  const titleEl = guide.querySelector(".kense-speech-title");
  const bodyEl = guide.querySelector(".kense-speech-body");
  const copyEl = guide.querySelector(".kense-guide-copy");
  const homeDock = root.querySelector("[data-kense-guide-home]");
  if (!shell || !trigger || !choices || !speech || !titleEl || !bodyEl || !copyEl || !homeDock) return;

  guide.setAttribute("data-guide-bound", "");

  const trailCanvas = root.querySelector("[data-guide-trail]");
  const trailCtx = trailCanvas?.getContext("2d") || null;
  const familyBerths = [...root.querySelectorAll("[data-family-berth]")];
  const gpuiSlot = root.querySelector(".kense-exp-stage, [data-kwork-live-stage]");
  const header = document.querySelector("header.topbar");

  const anchors = [];
  for (const sel of [
    "#kense-family-title",
    "#kense-exp-title",
    "#kense-cap-title",
    "#kense-arch-title",
    "#kense-future-title",
    "#kense-start-title",
  ]) {
    const el = root.querySelector(sel);
    if (el) anchors.push(el);
  }
  root.querySelectorAll("[data-guide-anchor] h2").forEach((el) => anchors.push(el));

  const REST_W = 56.0;
  const REST_H = 36.0;
  const MENU_W = 296.0;
  const MENU_H_FALLBACK = 264.0;
  const TRAIL_WINDOW_MS = 220.0;
  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");

  const flight = new Flight();
  let mode = "pointer"; // "pointer" | "scroll" | "held" | "menu"
  let target = null;
  let pointer = null;
  let press = null;
  let dragged = false;
  let leaveAt = null;
  let feedbackUntil = null;
  let hopStart = 0;
  let hopDur = 0;
  let hopAmp = 0;
  let cushion = 0;
  let cushionVel = 0;
  let wasFlying = false;
  let fusedScene = -1;
  let diveFrom = { x: 0, y: 0 };
  let diveStart = 0;
  let diveAttached = false;
  let trailNodes = [];
  let trailDirty = false;
  let lastMs = 0;
  let lastSpeechW = 0;
  let lastSpeechH = 0;
  let measuredMenuH = MENU_H_FALLBACK;
  let dirty = true;
  let raf = 0;

  const isReduced = () => !!reducedMq?.matches;
  const nowMs = () => performance.now();
  const isCompactHidden = () => (window.innerWidth || 1280) <= 900;

  function measureMenuH() {
    if (!choices.hidden) {
      const ch = choices.scrollHeight || choices.offsetHeight || 0;
      if (ch > 40) measuredMenuH = Math.ceil(44.0 + ch);
    }
    return measuredMenuH;
  }

  function resetShellSize() {
    lastSpeechW = 0;
    lastSpeechH = 0;
    if (mode !== "menu") {
      shell.style.removeProperty("--menu-h");
      shell.style.setProperty("--shell-w", `${REST_W}px`);
      shell.style.setProperty("--shell-h", `${REST_H}px`);
    } else {
      shell.style.removeProperty("--shell-w");
      shell.style.removeProperty("--shell-h");
      shell.style.setProperty("--menu-h", `${measureMenuH()}px`);
    }
  }

  function syncSpeechBox() {
    if (!speech.hidden) {
      const w = Math.max(148.0, Math.ceil(speech.offsetWidth || 0));
      const h = Math.max(40.0, Math.ceil(speech.offsetHeight || 0));
      if (w !== lastSpeechW || h !== lastSpeechH) {
        lastSpeechW = w;
        lastSpeechH = h;
        shell.style.setProperty("--shell-w", `${w}px`);
        shell.style.setProperty("--shell-h", `${h}px`);
        dirty = true;
      }
    }
  }

  function clearSpeech() {
    feedbackUntil = null;
    speech.hidden = true;
    bodyEl.hidden = true;
    copyEl.hidden = true;
    copyEl.removeAttribute("data-copy");
    copyEl.removeAttribute("data-copied");
    setFlag(guide, "data-hint", false);
    setFlag(guide, "data-below", false);
    resetShellSize();
  }

  function setTitleAnimated(text) {
    if (isReduced()) {
      titleEl.textContent = text;
      return;
    }
    const tokens = text.match(/[A-Za-z0-9._/:+-]+|./gu) || [];
    let html = "";
    let idx = 0;
    for (const tok of tokens) {
      if (tok.length > 1 && /^[A-Za-z0-9._/:+-]+$/.test(tok)) {
        html += `<span class="kense-speech-word">`;
        for (const ch of tok) {
          const delay = Math.min(idx * 10, 240);
          html += `<span class="kense-speech-char" style="--char-delay:${delay}ms">${escapeHtmlChar(ch)}</span>`;
          idx++;
        }
        html += `</span>`;
      } else {
        const delay = Math.min(idx * 10, 240);
        html += `<span class="kense-speech-char" style="--char-delay:${delay}ms">${escapeHtmlChar(tok)}</span>`;
        idx++;
      }
    }
    titleEl.innerHTML = html;
  }

  function speak() {
    if (!target) return;
    // Product badges & Hero belt pill already open their own dedicated floating cards.
    if (
      target.hasAttribute("data-product-badge") ||
      target.hasAttribute("data-hero-solution-word") ||
      target.hasAttribute("data-kense-solid")
    ) {
      return;
    }
    const hint = target.getAttribute("data-kense-hint");
    if (!hint) return;
    setTitleAnimated(hint);
    const body = target.getAttribute("data-kense-body") || "";
    bodyEl.hidden = !body;
    bodyEl.textContent = body;

    const payload = target.getAttribute("data-copy");
    if (payload !== null && payload !== "") {
      copyEl.setAttribute("data-copy", payload);
      const kind = target.getAttribute("data-kind");
      if (kind) copyEl.setAttribute("data-kind", kind);
      const label = target.getAttribute("aria-label");
      if (label) copyEl.setAttribute("aria-label", label);
      copyEl.hidden = false;
    } else {
      copyEl.hidden = true;
    }
    speech.hidden = false;
    setFlag(guide, "data-hint", true);
    syncSpeechBox();
    dirty = true;
  }

  function speakFeedback(attr) {
    if (mode === "menu") return;
    exitFusion();
    const msg = guide.getAttribute(attr);
    if (!msg) return;
    setTitleAnimated(msg);
    bodyEl.hidden = true;
    copyEl.hidden = true;
    speech.hidden = false;
    setFlag(guide, "data-hint", true);
    syncSpeechBox();
    feedbackUntil = nowMs() + 2100.0;
    cushionVel = 2.6;
    dirty = true;
  }

  function sceneAnchor(sceneIdx) {
    const proj = Fusion.getProjection(sceneIdx);
    if (proj?.ready) return { x: proj.x, y: proj.y, width: proj.width };
    const kind = IDX_TO_SOLID_KIND[sceneIdx];
    if (!kind) return null;
    const el = document.querySelector(`[data-kense-solid="${kind}"]`);
    if (!el) return null;
    const r = el.getBoundingClientRect();
    if (r.width <= 20 || r.height <= 20) return null;
    return { x: r.left + r.width * 0.5, y: r.top + r.height * 0.5, width: 52.0 };
  }

  function enterFusion(sceneIdx) {
    if (fusedScene === sceneIdx) {
      leaveAt = null;
      return;
    }
    const now = nowMs();
    if (fusedScene >= 0 && diveAttached) {
      const prev = sceneAnchor(fusedScene);
      if (prev) flight.place({ x: prev.x, y: prev.y + REST_H * 0.5 });
    }
    clearSpeech();
    target = null;
    leaveAt = null;
    mode = "pointer";
    fusedScene = sceneIdx;
    diveFrom = { ...flight.position };
    diveStart = now;
    if (isReduced()) {
      diveAttached = true;
      setFlag(guide, "data-flying", false);
      setFlag(guide, "data-fused", true);
      Fusion.setAttached(sceneIdx);
    } else {
      diveAttached = false;
      setFlag(guide, "data-fused", false);
      Fusion.setDiving(sceneIdx, 0.0);
    }
    dirty = false;
  }

  function exitFusion() {
    if (fusedScene < 0) return;
    const prev = fusedScene;
    fusedScene = -1;
    const a = sceneAnchor(prev);
    if (a) flight.place({ x: a.x, y: a.y + REST_H * 0.5 });
    diveAttached = false;
    setFlag(guide, "data-fused", false);
    cushionVel = 2.4;
    Fusion.setIdle();
    dirty = true;
  }

  function act(nextTarget) {
    exitFusion();
    leaveAt = null;
    mode = "pointer";
    if (target !== nextTarget) {
      if (feedbackUntil === null) clearSpeech();
      target = nextTarget;
    }
    dirty = true;
  }

  function menu(open, releaseMode = "held") {
    exitFusion();
    leaveAt = null;
    target = null;
    feedbackUntil = null;
    speech.hidden = true;
    copyEl.hidden = true;
    setFlag(guide, "data-hint", false);
    if (!open) setFlag(guide, "data-below", false);
    choices.hidden = !open;
    mode = open ? "menu" : releaseMode;
    setFlag(guide, "data-open", open);
    resetShellSize();
    trigger.setAttribute("aria-expanded", open ? "true" : "false");
    const label = trigger.getAttribute(open ? "data-close-label" : "data-open-label");
    if (label) trigger.setAttribute("aria-label", label);
    if (!open) cushionVel = -1.8;
    dirty = true;
  }

  function headerBottom() {
    return header ? Math.max(0, header.getBoundingClientRect().bottom) : 56.0;
  }

  function perch(el) {
    const r = el.getBoundingClientRect();
    if (el === homeDock) {
      return { x: r.left + r.width * 0.5, y: r.bottom - 6.0 };
    }
    // When `#kense-hero-hint` 3D flip-card is open above the Hero belt pill, perch cleanly above its top border!
    if (el.hasAttribute("data-hero-solution-word")) {
      const hintCard = document.querySelector("[data-hero-hint][data-open]");
      if (hintCard) {
        const hr = hintCard.getBoundingClientRect();
        return { x: hr.right - 28.0, y: hr.top - 15.0 };
      }
    }
    // If `#kense-product-popover` opened ABOVE this badge near bottom of viewport, perch cleanly above the popover!
    if (el.hasAttribute("data-product-badge")) {
      const pop = document.querySelector("[data-kense-popover][data-open][data-above]");
      if (pop) {
        const pr = pop.getBoundingClientRect();
        return { x: r.left + r.width * 0.5, y: pr.top - 16.0 };
      }
    }
    if (el.hasAttribute("data-kense-solid") || r.height > 160.0) {
      return { x: r.left + r.width * 0.84, y: r.top - 10.0 };
    }
    return { x: r.left + r.width * 0.5, y: r.top - 15.0 };
  }

  function scrollPerch(vw, vh) {
    const home = perch(homeDock);
    const scroll = window.scrollY || 0;
    if (scroll <= 96.0) return home;

    // 1. Live GPUI Workbench corner berth (cleanly above top-right corner, never over iframe)
    if (gpuiSlot) {
      const gr = gpuiSlot.getBoundingClientRect();
      if (gr.top < vh * 0.62 && gr.bottom > vh * 0.36) {
        return { x: clamp(gr.right - 44.0, 48.0, vw - 48.0), y: gr.top - 14.0 };
      }
    }

    // 2. Active `#products` 3D solid outer upper-corner berth (never occluding 3D artwork)
    for (const item of familyBerths) {
      const ir = item.getBoundingClientRect();
      if (ir.top < vh * 0.58 && ir.bottom > vh * 0.32) {
        const solid = item.querySelector("[data-kense-solid]");
        if (solid) {
          const sr = solid.getBoundingClientRect();
          const onRight = sr.left + sr.width * 0.5 > vw * 0.5;
          const bx = onRight ? sr.right - 22.0 : sr.left + 22.0;
          return { x: clamp(bx, 48.0, vw - 48.0), y: sr.top - 10.0 };
        }
      }
    }

    if (!anchors.length) return home;
    const band = vh * 0.32;
    let chosen = anchors[0], best = Infinity;
    for (const a of anchors) {
      const d = Math.abs(a.getBoundingClientRect().top - band);
      if (d < best) { best = d; chosen = a; }
    }
    const r = chosen.getBoundingClientRect();
    const marginX = clamp(vw * 0.5 + 436.0, 48.0, vw - 56.0);
    return { x: marginX, y: r.top + r.height * 0.5 + 14.0 };
  }

  function destination() {
    const vw = window.innerWidth || 1280;
    const vh = window.innerHeight || 800;
    const top = headerBottom() + 14.0;
    const home = perch(homeDock);
    const red = isReduced();

    const p =
      mode === "menu" || mode === "held"
        ? flight.position
        : target
          ? perch(target)
          : red || vw <= 900.0
            ? home
            : scrollPerch(vw, vh);

    const isMenu = mode === "menu";
    const isSpeech = !speech.hidden;
    const width = isMenu ? Math.min(vw - 32.0, MENU_W) : isSpeech ? Math.max(148.0, lastSpeechW || speech.offsetWidth || 0) : REST_W;
    const height = isMenu ? measureMenuH() : isSpeech ? Math.max(40.0, lastSpeechH || speech.offsetHeight || 0) : REST_H;

    const below = (isMenu || isSpeech) && p.y - height < top;
    setFlag(guide, "data-below", below);

    let y;
    if (below && isSpeech) {
      const baseY = target ? target.getBoundingClientRect().bottom + 10.0 : p.y;
      y = Math.max(top, Math.min(vh - height - 10.0, baseY));
    } else if (below) {
      y = Math.max(top + REST_H, Math.min(vh - height + REST_H - 10.0, p.y));
    } else {
      y = Math.max(top + height, Math.min(vh - 18.0, p.y));
    }
    return {
      x: Math.max(width * 0.5 + 12.0, Math.min(vw - width * 0.5 - 12.0, p.x)),
      y,
    };
  }

  function stepTrail(now, x, y, flying, red) {
    if (!trailCanvas || !trailCtx) return false;
    if (red || guide.hasAttribute("data-concealed")) {
      trailNodes.length = 0;
      if (trailDirty) {
        trailCtx.setTransform(1, 0, 0, 1, 0, 0);
        trailCtx.clearRect(0, 0, trailCanvas.width, trailCanvas.height);
        trailDirty = false;
      }
      return false;
    }

    const cy = y - REST_H * 0.5;
    if (flying) {
      const last = trailNodes[trailNodes.length - 1];
      if (!last || Math.hypot(last.x - x, last.y - cy) > 2.2) {
        if (trailNodes.length >= 28) trailNodes.shift();
        trailNodes.push({ x, y: cy, at: now });
      }
    }

    while (trailNodes.length && now - trailNodes[0].at > TRAIL_WINDOW_MS) {
      trailNodes.shift();
    }

    if (trailNodes.length < 2) {
      if (trailDirty) {
        trailCtx.setTransform(1, 0, 0, 1, 0, 0);
        trailCtx.clearRect(0, 0, trailCanvas.width, trailCanvas.height);
        trailDirty = false;
      }
      return trailNodes.length > 0;
    }

    const vw = window.innerWidth || 1280;
    const vh = window.innerHeight || 800;
    const dpr = clamp(window.devicePixelRatio || 1, 1, 2);
    const pw = Math.max(1, Math.round(vw * dpr));
    const ph = Math.max(1, Math.round(vh * dpr));
    if (trailCanvas.width !== pw || trailCanvas.height !== ph) {
      trailCanvas.width = pw;
      trailCanvas.height = ph;
    }
    trailCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
    trailCtx.clearRect(0, 0, vw, vh);

    const dark = document.documentElement.getAttribute("data-theme") === "dark";
    const n = trailNodes.length;
    const tail = trailNodes[0];
    const head = trailNodes[n - 1];
    if (Math.hypot(head.x - tail.x, head.y - tail.y) < 3.0) {
      return trailNodes.length > 0;
    }

    const left = [];
    const right = [];
    for (let i = 0; i < n; i++) {
      const cur = trailNodes[i];
      const prev = trailNodes[Math.max(0, i - 1)];
      const next = trailNodes[Math.min(n - 1, i + 1)];
      const tx = next.x - prev.x;
      const ty = next.y - prev.y;
      const len = Math.max(0.001, Math.hypot(tx, ty));
      const nx = -ty / len;
      const ny = tx / len;
      const age01 = clamp((now - cur.at) / TRAIL_WINDOW_MS, 0, 1);
      const prog = i / (n - 1);
      const halfW = 10.5 * Math.pow(prog, 1.35) * (1.0 - age01);
      left.push([cur.x + nx * halfW, cur.y + ny * halfW]);
      right.push([cur.x - nx * halfW, cur.y - ny * halfW]);
    }

    const headAge = clamp((now - head.at) / TRAIL_WINDOW_MS, 0, 1);
    const maxAlpha = Math.pow(1.0 - headAge, 2) * (dark ? 0.34 : 0.18);
    if (maxAlpha > 0.005) {
      const rgb = dark ? "255, 255, 255" : "23, 23, 23";
      const grad = trailCtx.createLinearGradient(tail.x, tail.y, head.x, head.y);
      grad.addColorStop(0.0, `rgba(${rgb}, 0)`);
      grad.addColorStop(0.45, `rgba(${rgb}, ${(maxAlpha * 0.35).toFixed(3)})`);
      grad.addColorStop(1.0, `rgba(${rgb}, ${maxAlpha.toFixed(3)})`);
      trailCtx.fillStyle = grad;

      trailCtx.beginPath();
      trailCtx.moveTo(tail.x, tail.y);
      for (let i = 1; i < n; i++) trailCtx.lineTo(left[i][0], left[i][1]);
      for (let i = n - 1; i >= 1; i--) trailCtx.lineTo(right[i][0], right[i][1]);
      trailCtx.closePath();
      trailCtx.fill();
      trailDirty = true;
    }
    return true;
  }

  function req() { if (!raf) raf = requestAnimationFrame(tick); }

  function tick(now) {
    raf = 0;
    if (document.hidden || !guide.isConnected || isCompactHidden()) {
      lastMs = 0;
      return;
    }
    const dt = lastMs === 0 ? 0.016 : clamp((now - lastMs) / 1000.0, 0.001, 0.05);
    lastMs = now;

    if (leaveAt !== null && now >= leaveAt) {
      act(null);
    }
    if (feedbackUntil !== null && now >= feedbackUntil) {
      clearSpeech();
      if (target) speak();
    }

    const red = isReduced();

    // Active 3D Fusion: dive into the hovered 3D model, vanish 2D shell on impact, and drive 3D KUI eyes!
    if (fusedScene >= 0) {
      const a = sceneAnchor(fusedScene);
      if (a) {
        const ax = a.x, ay = a.y, aw = a.width;
        const dx = pointer ? pointer.x - ax : 0;
        const dy = pointer ? pointer.y - ay : 0;
        const dist = Math.max(70.0, Math.hypot(dx, dy));
        let blink = 1.0;
        if (!red) {
          const phase = (now % 5400.0) / 5400.0;
          if (phase >= 0.44 && phase <= 0.48) {
            const t = clamp(Math.abs(phase - 0.46) / 0.02, 0, 1);
            blink = 0.14 + 0.86 * smooth01(t);
          }
        }
        Fusion.setGaze(dx / dist, dy / dist, blink);

        if (!diveAttached) {
          const u = clamp((now - diveStart) / 215.0, 0, 1);
          const ease = smooth01(u);
          const endScale = clamp(aw / REST_W, 0.48, 0.86);
          const scale = 1.0 + (endScale - 1.0) * ease;
          const startCx = diveFrom.x;
          const startCy = diveFrom.y - REST_H * 0.5;
          const cx = startCx + (ax - startCx) * ease;
          const arc = 4.0 * u * (1.0 - u) * 20.0;
          const cy = startCy + (ay - startCy) * ease - arc;
          const gy = cy + REST_H * 0.5 * scale;

          const vx = ax - startCx;
          const vy = ay - startCy;
          const vlen = Math.max(1.0, Math.hypot(vx, vy));
          const env = 4.0 * u * (1.0 - u);
          const stretch = 0.16 * env * ((Math.abs(vx) - Math.abs(vy)) / vlen);
          const shear = 0.12 * env * (vx * vy) / (vlen * vlen);
          const sx = scale * Math.max(0.76, 1.0 + stretch);
          const sy = scale * Math.max(0.76, 1.0 - stretch * 0.85);
          const b = scale * shear;

          guide.style.setProperty("--flight-pose", `matrix(${sx.toFixed(5)},${b.toFixed(5)},${b.toFixed(5)},${sy.toFixed(5)},0,0)`);
          guide.style.setProperty("--guide-x", `${cx.toFixed(2)}px`);
          guide.style.setProperty("--guide-y", `${gy.toFixed(2)}px`);
          setFlag(guide, "data-flying", true);
          setFlag(guide, "data-awake", !red);
          setFlag(guide, "data-placed", true);
          stepTrail(now, cx, cy + REST_H * 0.5, true, red);

          if (u >= 1.0) {
            diveAttached = true;
            flight.place({ x: ax, y: ay + REST_H * 0.5 });
            setFlag(guide, "data-flying", false);
            setFlag(guide, "data-fused", true);
            Fusion.setAttached(fusedScene);
          } else {
            Fusion.setDiving(fusedScene, u);
          }
          req();
          return;
        }

        const restPt = { x: ax, y: ay + REST_H * 0.5 };
        flight.place(restPt);
        guide.style.setProperty("--guide-x", `${restPt.x.toFixed(2)}px`);
        guide.style.setProperty("--guide-y", `${restPt.y.toFixed(2)}px`);
        const trailActive = stepTrail(now, restPt.x, restPt.y, false, red);
        if (!red || trailActive) req();
        else lastMs = 0;
        return;
      }
    }

    if (dirty) {
      const goal = destination();
      const jump = flight.dist(flight.position, goal);
      if (mode === "pointer" && !red && jump > 32.0) {
        hopStart = now;
        hopDur = clamp(0.18 + Math.sqrt(jump) * 0.014, 0.20, 0.46) * 1000.0;
        hopAmp = clamp(jump * 0.14, 8.0, 34.0);
      }
      flight.aim(goal, mode, now);
      dirty = false;
    }

    const rest = flight.step(now, mode, red);
    const x = flight.position.x;
    let y = flight.position.y;

    let hopActive = false;
    if (!red && hopDur > 0 && now < hopStart + hopDur) {
      const u = clamp((now - hopStart) / hopDur, 0, 1);
      const arc = 4.0 * u * (1.0 - u);
      y = Math.max(headerBottom() + REST_H + 10.0, y - hopAmp * arc);
      hopActive = true;
    }

    const flying =
      !red &&
      mode !== "menu" &&
      (hopActive ||
        (!rest && Math.hypot(flight.goal.x - x, flight.goal.y - y) > 2.0) ||
        Math.hypot(flight.stretch, flight.shear) > 0.028);
    setFlag(guide, "data-flying", flying);
    if (wasFlying && !flying && mode !== "menu") {
      cushionVel = -1.9;
    }
    wasFlying = flying;

    if (red) {
      cushion = 0;
      cushionVel = 0;
    } else {
      const acc = -440.0 * cushion - 26.0 * cushionVel;
      cushionVel += acc * dt;
      cushion = clamp(cushion + cushionVel * dt, -0.14, 0.14);
      if (Math.abs(cushion) < 0.002 && Math.abs(cushionVel) < 0.02) {
        cushion = 0;
        cushionVel = 0;
      }
    }

    const a = Math.max(0.75, 1.0 + flight.stretch - cushion * 0.7);
    const b = flight.shear;
    const d = (1.0 + b * b) / a;
    guide.style.setProperty("--flight-pose", `matrix(${a.toFixed(5)},${b.toFixed(5)},${b.toFixed(5)},${d.toFixed(5)},0,0)`);
    guide.style.setProperty("--guide-x", `${x.toFixed(2)}px`);
    guide.style.setProperty("--guide-y", `${y.toFixed(2)}px`);

    const dx = pointer ? pointer.x - x : 0;
    const dy = pointer ? pointer.y - y + 19.0 : 0;
    const gaze = Math.max(55.0, Math.hypot(dx, dy));
    guide.style.setProperty("--look-x", `${((dx * 4.0) / gaze).toFixed(2)}px`);
    guide.style.setProperty("--look-y", `${((dy * 3.0) / gaze).toFixed(2)}px`);

    if (rest && mode === "pointer" && target && speech.hidden) {
      speak();
    }

    setFlag(guide, "data-awake", !red);
    setFlag(guide, "data-placed", true);

    const trailActive = stepTrail(now, x, y, flying, red);

    const keep =
      dirty ||
      !rest ||
      hopActive ||
      trailActive ||
      Math.abs(flight.stretch) + Math.abs(flight.shear) > 0.0006 ||
      Math.abs(cushion) > 0.002 ||
      Math.abs(cushionVel) > 0.02 ||
      leaveAt !== null ||
      feedbackUntil !== null;
    if (keep) req();
    else lastMs = 0;
  }

  function fusionZone(el) {
    if (!el || el.closest?.("header.topbar,.kense-mega-panel")) return -1;
    const card = el.closest?.(".kense-bento-card");
    if (card) {
      const solid = card.querySelector("[data-kense-solid]");
      const kind = solid?.getAttribute("data-kense-solid");
      if (kind && kind in SOLID_KIND_TO_IDX) return SOLID_KIND_TO_IDX[kind];
    }
    const solid = el.closest?.("[data-kense-solid]");
    const kind = solid?.getAttribute("data-kense-solid");
    if (kind && kind in SOLID_KIND_TO_IDX) return SOLID_KIND_TO_IDX[kind];
    return -1;
  }

  function hintEl(el) {
    if (!el || el.closest?.("header.topbar,.kense-mega-panel")) return null;
    return el.closest?.(".kense-home [data-kense-hint],.kense-home [data-product-badge]") || null;
  }

  function yieldForExternalSurface() {
    if (mode === "menu" || press) return;
    pointer = null;
    exitFusion();
    if (target || !speech.hidden || leaveAt !== null) {
      act(null);
      if ((window.scrollY || 0) > 96.0) mode = "scroll";
    }
    req();
  }

  // Initial exact placement at home berth
  resetShellSize();
  const initial = destination();
  flight.place(initial);
  guide.style.setProperty("--guide-x", `${initial.x.toFixed(2)}px`);
  guide.style.setProperty("--guide-y", `${initial.y.toFixed(2)}px`);
  setFlag(guide, "data-awake", !isReduced());
  setFlag(guide, "data-placed", true);

  for (const evName of ["pointerover", "pointermove"]) {
    document.addEventListener(evName, (e) => {
      if (e.pointerType === "touch") return;
      const el = e.target;
      if (!(el instanceof Element)) return;
      if (mode === "menu") return;
      if (el.tagName === "IFRAME" || el.closest?.("iframe")) {
        yieldForExternalSurface();
        return;
      }
      const p = { x: e.clientX, y: e.clientY };
      pointer = p;
      if (press) {
        dragged = dragged || Math.hypot(p.x - press.x, p.y - press.y) > 8.0;
      } else if (!guide.hasAttribute("data-fused") && guide.contains(el)) {
        leaveAt = null;
        if (!target) mode = "held";
      } else {
        const sceneIdx = fusionZone(el);
        if (sceneIdx >= 0) {
          enterFusion(sceneIdx);
        } else {
          if (fusedScene >= 0) exitFusion();
          const h = hintEl(el);
          if (h) {
            act(h);
          } else if (target) {
            if (leaveAt === null) leaveAt = nowMs() + 520.0;
          } else {
            act(null);
          }
        }
      }
      req();
    });
  }

  for (const ifr of root.querySelectorAll("iframe")) {
    ifr.addEventListener("pointerenter", yieldForExternalSurface);
  }

  document.addEventListener("pointerout", (e) => {
    if (e.relatedTarget === null) yieldForExternalSurface();
  });

  document.documentElement.addEventListener("mouseleave", yieldForExternalSurface);

  document.addEventListener("pointerdown", (e) => {
    const el = e.target;
    if (!(el instanceof Element)) return;
    if (trigger.contains(el) && e.button === 0) {
      press = { x: e.clientX, y: e.clientY };
      dragged = false;
      leaveAt = null;
      setFlag(guide, "data-pressed", true);
    } else if (mode === "menu" && !guide.contains(el)) {
      menu(false, "pointer");
      act(hintEl(el));
    }
    req();
  });

  const releasePress = () => {
    press = null;
    setFlag(guide, "data-pressed", false);
    req();
  };
  document.addEventListener("pointerup", releasePress);
  document.addEventListener("pointercancel", releasePress);
  window.addEventListener("blur", () => {
    releasePress();
    yieldForExternalSurface();
  });

  trigger.addEventListener("click", (e) => {
    if (dragged && e.detail !== 0) {
      dragged = false;
      return;
    }
    menu(mode !== "menu", "held");
    req();
  });

  choices.addEventListener("click", (e) => {
    const el = e.target;
    if (el instanceof Element && el.closest("a")) {
      menu(false, "scroll");
      req();
    }
  });

  guide.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      menu(false, "pointer");
      trigger.focus();
      req();
    } else if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      menu(true);
      const links = [...choices.querySelectorAll("a")];
      if (links.length) {
        const cur = links.indexOf(document.activeElement);
        let next;
        if (cur < 0) next = e.key === "ArrowUp" ? links.length - 1 : 0;
        else next = e.key === "ArrowUp" ? (cur - 1 + links.length) % links.length : (cur + 1) % links.length;
        links[next]?.focus();
      }
      req();
    }
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && mode === "menu" && !guide.contains(e.target)) {
      menu(false, "pointer");
      req();
    }
  });

  document.addEventListener("focusin", (e) => {
    const el = e.target;
    if (!(el instanceof Element)) return;
    if (guide.contains(el)) {
      leaveAt = null;
    } else {
      if (mode === "menu") menu(false, "pointer");
      if (el.matches?.(":focus-visible")) {
        pointer = null;
        act(hintEl(el));
      }
    }
    req();
  });

  window.addEventListener("scroll", () => {
    if (mode === "menu") return;
    const under = pointer ? document.elementFromPoint(pointer.x, pointer.y) : null;
    const onBubble = !guide.hasAttribute("data-fused") && !!under && guide.contains(under);
    const sceneIdx = under ? fusionZone(under) : -1;
    if (sceneIdx >= 0) {
      enterFusion(sceneIdx);
    } else if (onBubble && target) {
      leaveAt = null;
      dirty = true;
    } else {
      const h = under ? hintEl(under) : null;
      if (h) {
        act(h);
      } else {
        act(null);
        mode = "scroll";
      }
    }
    req();
  }, { passive: true });

  for (const [evName, attr] of [
    ["kense:copied-cmd", "data-copy-cmd-msg"],
    ["kense:copied-text", "data-copy-cmd-msg"],
    ["kense:copied-prompt", "data-copy-prompt-msg"],
  ]) {
    document.addEventListener(evName, () => {
      speakFeedback(attr);
      req();
    });
  }

  document.addEventListener("kense:menu-change", () => {
    const megaOpen = document.documentElement.hasAttribute("data-mega-open");
    if (megaOpen) {
      exitFusion();
      if (mode === "menu") menu(false, "pointer");
    }
    setFlag(guide, "data-concealed", megaOpen);
    req();
  });

  document.addEventListener("kense:belt-change", () => {
    dirty = true;
    req();
  });

  const markDirty = () => {
    syncSpeechBox();
    dirty = true;
    req();
  };
  window.addEventListener("resize", markDirty);
  document.addEventListener("visibilitychange", markDirty);
  reducedMq?.addEventListener?.("change", markDirty);
  document.fonts?.addEventListener?.("loadingdone", markDirty);
  document.fonts?.ready?.then(markDirty);

  if ("ResizeObserver" in window) {
    let roRaf = 0;
    const ro = new ResizeObserver(() => {
      if (roRaf) return;
      roRaf = requestAnimationFrame(() => {
        roRaf = 0;
        markDirty();
      });
    });
    if (root instanceof Element) ro.observe(root);
    ro.observe(speech);
  }

  req();
}

export function initCompanyAmbient() {
  initHeroFloor();
  initCommandDock();
  initHeatFlow();
  initHeroBelt();
  initDotFields();
}

export function initCompanyFx() {
  initKenseGuide();
  initCompanyAmbient();
}
