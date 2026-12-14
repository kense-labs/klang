// Thin WebGL1 Host for Pure-K Generated 3D Solids (`solids.bin` emitted by `website/site/solids_mesh.k`).
// All 11 chamfered-bevel industrial 3D sculpture meshes are built in pure K at site-build time;
// this browser host only fetches `solids.bin`, uploads VBO/IBOs to WebGL1, and runs the PBR shader + fusion eyes.

const SCENE_COUNT = 11;

const fusionState = {
  activeScene: -1,
  phase: "idle",
  diveProgress: 0,
  impactSeq: 0,
  lookX: 0,
  lookY: 0,
  blink: 1,
  projections: Array.from({ length: SCENE_COUNT }, () => ({ ready: false, x: 0, y: 0, width: 64 })),
  wakers: [],
};

export const Fusion = {
  snapshot: () => fusionState,
  updateProjection(idx, proj) { if (idx >= 0 && idx < SCENE_COUNT) fusionState.projections[idx] = proj; },
  getProjection(idx) { return (idx >= 0 && idx < SCENE_COUNT) ? fusionState.projections[idx] : null; },
  setDiving(idx, p) {
    fusionState.activeScene = idx; fusionState.phase = "diving"; fusionState.diveProgress = p;
    for (const w of fusionState.wakers) w();
  },
  setAttached(idx) {
    const changed = fusionState.activeScene !== idx || fusionState.phase !== "attached";
    fusionState.activeScene = idx; fusionState.phase = "attached"; fusionState.diveProgress = 1;
    if (changed) fusionState.impactSeq += 1;
    for (const w of fusionState.wakers) w();
  },
  setIdle() {
    if (fusionState.activeScene === -1 && fusionState.phase === "idle") return;
    fusionState.activeScene = -1; fusionState.phase = "idle"; fusionState.diveProgress = 0;
    for (const w of fusionState.wakers) w();
  },
  setGaze(lx, ly, blink) {
    fusionState.lookX = lx; fusionState.lookY = ly; fusionState.blink = blink;
    if (fusionState.phase === "attached") for (const w of fusionState.wakers) w();
  },
  registerWaker(fn) { fusionState.wakers.push(fn); },
};

const VERT_SRC = `
attribute vec3 a_pos;
attribute vec3 a_norm;
attribute vec3 a_color;
attribute float a_mat;
uniform mat4 u_mvp;
uniform mat4 u_model;
varying vec3 v_norm;
varying vec3 v_world;
varying vec3 v_color;
varying float v_mat;
void main() {
    vec4 wp = u_model * vec4(a_pos, 1.0);
    v_norm = normalize((u_model * vec4(a_norm, 0.0)).xyz);
    v_world = wp.xyz;
    v_color = a_color;
    v_mat = a_mat;
    gl_Position = u_mvp * wp;
}`;

const FRAG_SRC = `
precision highp float;
varying vec3 v_norm;
varying vec3 v_world;
varying vec3 v_color;
varying float v_mat;
uniform float u_dark;
void main() {
    if (v_mat > 3.5) {
        float r2 = dot(v_color.xy, v_color.xy);
        float soft = exp(-r2 * 2.8) * smoothstep(1.0, 0.15, sqrt(r2));
        float a = soft * mix(0.24, 0.44, u_dark);
        vec3 col = mix(vec3(0.06, 0.09, 0.15), vec3(0.0, 0.0, 0.0), u_dark);
        gl_FragColor = vec4(col * a, a);
        return;
    }
    vec3 n = normalize(v_norm);
    vec3 v = vec3(0.0, 0.0, 1.0);
    float ndv = clamp(dot(n, v), 0.0, 1.0);
    if (v_mat > 2.5) {
        float diag = exp(-pow((v_world.x * 0.55 - v_world.y * 0.85 - 0.15) / 0.42, 2.0));
        float edge = pow(1.0 - ndv, 2.6);
        float a = clamp(diag * 0.11 + edge * 0.18, 0.0, 0.34);
        gl_FragColor = vec4(vec3(0.95, 0.97, 1.0) * a, a);
        return;
    }
    if (v_mat > 1.5) {
        float sheen = exp(-pow((v_world.x * 0.38 - v_world.y * 0.62 - 0.18) / 0.95, 2.0)) * 0.06;
        vec3 col = v_color * mix(0.97, 1.02, ndv) + vec3(sheen);
        gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
        return;
    }
    vec3 l_key = normalize(vec3(-0.52, 0.74, 0.64));
    vec3 l_fill = normalize(vec3(0.76, -0.18, 0.56));
    float ndl = max(dot(n, l_key), 0.0);
    float fill = max(dot(n, l_fill), 0.0);
    float hemi = clamp(n.y * 0.5 + 0.5, 0.0, 1.0);
    float fres = pow(1.0 - ndv, 3.0);
    float contour = smoothstep(0.02, 0.42, ndv);
    if (v_mat < 0.5) {
        vec3 up_c = mix(vec3(1.0, 1.0, 1.0), vec3(0.84, 0.88, 0.96), u_dark);
        vec3 dn_c = mix(vec3(0.56, 0.60, 0.68), vec3(0.30, 0.34, 0.42), u_dark);
        vec3 env = mix(dn_c, up_c, hemi);
        vec3 r = reflect(-v, n);
        float broad = exp(-pow((r.x + 0.25) / 0.52, 2.0) - pow((r.y - 0.28) / 0.68, 2.0));
        float strip = exp(-pow((r.x - 0.42 + v_world.y * 0.08) / 0.14, 2.0));
        vec3 h = normalize(l_key + v);
        float spec = pow(max(dot(n, h), 0.0), 42.0);
        vec3 col = v_color * (0.46 + 0.44 * env + 0.30 * ndl + 0.10 * fill);
        col += vec3(0.16) * broad + vec3(0.24, 0.26, 0.30) * strip * 0.55 + vec3(0.28) * spec;
        if (u_dark > 0.5) col += vec3(0.16, 0.19, 0.25) * fres;
        else { col *= mix(0.78, 1.0, contour); col += vec3(0.06, 0.08, 0.11) * fres; }
        gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
    } else {
        float grad = mix(0.88, 1.08, smoothstep(-1.35, 1.35, v_world.y));
        float wrap = clamp((dot(n, l_key) + 0.38) / 1.38, 0.0, 1.0);
        vec3 h = normalize(l_key + v);
        float sheen = pow(max(dot(n, h), 0.0), 22.0) * 0.14;
        vec3 col = v_color * grad * (0.58 + 0.36 * wrap + 0.10 * hemi + 0.06 * fill) + vec3(sheen);
        if (u_dark > 0.5) col += vec3(0.12, 0.15, 0.20) * fres;
        else { col *= mix(0.77, 1.0, contour); col += vec3(0.05, 0.06, 0.09) * fres; }
        gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
    }
}`;

class Mat4 {
  constructor(m) { this.m = new Float32Array(m); }
  static identity() { return new Mat4([1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1]); }
  static ortho(l, r, b, t, n, f) {
    return new Mat4([2/(r-l),0,0,0, 0,2/(t-b),0,0, 0,0,-2/(f-n),0, -(r+l)/(r-l),-(t+b)/(t-b),-(f+n)/(f-n),1]);
  }
  static translate(x, y, z) { return new Mat4([1,0,0,0, 0,1,0,0, 0,0,1,0, x,y,z,1]); }
  static scale(s) { return new Mat4([s,0,0,0, 0,s,0,0, 0,0,s,0, 0,0,0,1]); }
  static scaleXYZ(sx, sy, sz) { return new Mat4([sx,0,0,0, 0,sy,0,0, 0,0,sz,0, 0,0,0,1]); }
  static rotX(a) { const s = Math.sin(a), c = Math.cos(a); return new Mat4([1,0,0,0, 0,c,s,0, 0,-s,c,0, 0,0,0,1]); }
  static rotY(a) { const s = Math.sin(a), c = Math.cos(a); return new Mat4([c,0,-s,0, 0,1,0,0, s,0,c,0, 0,0,0,1]); }
  static rotZ(a) { const s = Math.sin(a), c = Math.cos(a); return new Mat4([c,s,0,0, -s,c,0,0, 0,0,1,0, 0,0,0,1]); }
  mul(rhs) {
    const a = this.m, b = rhs.m, out = new Float32Array(16);
    for (let col = 0; col < 4; col++) {
      for (let row = 0; row < 4; row++) {
        out[col * 4 + row] = a[row]*b[col*4] + a[4+row]*b[col*4+1] + a[8+row]*b[col*4+2] + a[12+row]*b[col*4+3];
      }
    }
    return new Mat4(out);
  }
  transformPt(p) {
    const m = this.m;
    return [m[0]*p[0]+m[4]*p[1]+m[8]*p[2]+m[12], m[1]*p[0]+m[5]*p[1]+m[9]*p[2]+m[13], m[2]*p[0]+m[6]*p[1]+m[10]*p[2]+m[14]];
  }
}

const SCENE_MAP = {
  runtime: 0, ui: 1, agent: 2,
  "clay-vault": 3, "clay-shield": 4, "clay-release": 5, "clay-rust": 6,
  studio: 7, klang: 8, krun: 9, kfik: 10,
};

const BASE_ANGLES = [
  [-0.28, 0.19, 3.05], [0.27, 0.17, 3.12], [-0.21, 0.14, 3.05],
  [-0.16, 0.14, 2.38], [0.18, 0.15, 2.18], [-0.17, 0.21, 2.32],
  [0.19, 0.15, 2.42], [0.24, 0.17, 3.12], [-0.25, 0.18, 3.08],
  [0.24, 0.17, 3.10], [-0.24, 0.18, 3.08],
];

function parseSolidsBin(gl, buf) {
  const dv = new DataView(buf);
  let off = 0;
  const magic = dv.getUint32(off, true); off += 4;
  if (magic !== 0x4c4f534b) throw new Error("invalid solids.bin magic");
  off += 4; // version
  const numScenes = dv.getUint32(off, true); off += 4;

  function readPart() {
    const vFloats = dv.getUint32(off, true); off += 4;
    const iCount = dv.getUint32(off, true); off += 4;
    const verts = new Float32Array(buf, off, vFloats);
    off += vFloats * 4;
    const idx = new Uint16Array(buf, off, iCount);
    off += iCount * 2;
    if (iCount & 1) off += 2;
    const vbo = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
    gl.bufferData(gl.ARRAY_BUFFER, verts, gl.STATIC_DRAW);
    const ibo = gl.createBuffer();
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, ibo);
    gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, idx, gl.STATIC_DRAW);
    return { vbo, ibo, count: iCount };
  }

  const scenes = [];
  for (let s = 0; s < numScenes; s++) {
    const partCount = dv.getUint32(off, true); off += 4;
    const partIdx = dv.getUint32(off, true); off += 4;
    const ax = dv.getFloat32(off, true); off += 4;
    const ay = dv.getFloat32(off, true); off += 4;
    const az = dv.getFloat32(off, true); off += 4;
    const worldW = dv.getFloat32(off, true); off += 4;
    const eyeW = dv.getFloat32(off, true); off += 4;
    const shadow = readPart();
    const parts = [];
    for (let p = 0; p < partCount; p++) parts.push(readPart());
    const symbols = readPart();
    const eyes = readPart();
    scenes.push({ shadow, parts, host: { partIdx, localAnchor: [ax, ay, az], worldW, eyeW, symbols, eyes } });
  }
  return scenes;
}

function compileShader(gl, ty, src) {
  const sh = gl.createShader(ty);
  gl.shaderSource(sh, src);
  gl.compileShader(sh);
  if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(sh) || "shader");
  return sh;
}

export async function initSolids() {
  const nodes = [...document.querySelectorAll("[data-kense-solid]")];
  if (!nodes.length) return;

  const glCanvas = document.createElement("canvas");
  glCanvas.width = 1140;
  glCanvas.height = 855;
  const gl = glCanvas.getContext("webgl", { alpha: true, antialias: true, depth: true, premultipliedAlpha: true })
    || glCanvas.getContext("experimental-webgl");
  if (!gl) return;

  let binBuf;
  try {
    const resp = await fetch(new URL("./solids.bin", import.meta.url));
    if (!resp.ok) return;
    binBuf = await resp.arrayBuffer();
  } catch { return; }

  const scenes = parseSolidsBin(gl, binBuf);
  const prog = gl.createProgram();
  gl.attachShader(prog, compileShader(gl, gl.VERTEX_SHADER, VERT_SRC));
  gl.attachShader(prog, compileShader(gl, gl.FRAGMENT_SHADER, FRAG_SRC));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) return;

  const aPos = gl.getAttribLocation(prog, "a_pos");
  const aNorm = gl.getAttribLocation(prog, "a_norm");
  const aColor = gl.getAttribLocation(prog, "a_color");
  const aMat = gl.getAttribLocation(prog, "a_mat");
  const uMvp = gl.getUniformLocation(prog, "u_mvp");
  const uModel = gl.getUniformLocation(prog, "u_model");
  const uDark = gl.getUniformLocation(prog, "u_dark");

  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  const dpr = Math.min(2, Math.max(1, window.devicePixelRatio || 1));

  const slots = [];
  nodes.forEach((host, i) => {
    const canvas = host.querySelector("canvas");
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx) return;
    const kindStr = host.getAttribute("data-kense-solid") || "";
    const kindIdx = kindStr in SCENE_MAP ? SCENE_MAP[kindStr] : 6;
    if (kindIdx >= scenes.length) return;
    const card = kindStr.startsWith("clay-") ? host.closest(".kense-bento-card") : null;
    const r = host.getBoundingClientRect();
    if (r.width > 40 && r.height > 40) {
      canvas.width = Math.round(r.width * dpr);
      canvas.height = Math.round(r.height * dpr);
    }
    const red = !!reducedMq?.matches;
    slots.push({
      host, card, canvas, ctx, kindIdx,
      visible: true, hovered: false, hoverAmt: 0,
      entered: red,
      appear: red ? 1 : 0.0,
      yaw: 0, pitch: 0, targetYaw: 0, targetPitch: 0,
      spin: 0, spinVel: 0,
      fusionCover: 0, fusionEye: 0, fusionPulse: 0, fusionPulseVel: 0, seenImpactSeq: 0,
      time: i * 0.9, lastPtr: null, dirty: true,
    });
  });
  if (!slots.length) return;

  function bindPart(part) {
    gl.bindBuffer(gl.ARRAY_BUFFER, part.vbo);
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, part.ibo);
    gl.enableVertexAttribArray(aPos); gl.vertexAttribPointer(aPos, 3, gl.FLOAT, false, 40, 0);
    gl.enableVertexAttribArray(aNorm); gl.vertexAttribPointer(aNorm, 3, gl.FLOAT, false, 40, 12);
    gl.enableVertexAttribArray(aColor); gl.vertexAttribPointer(aColor, 3, gl.FLOAT, false, 40, 24);
    gl.enableVertexAttribArray(aMat); gl.vertexAttribPointer(aMat, 1, gl.FLOAT, false, 40, 36);
  }

  function renderSlot(slot, dark) {
    const w = Math.max(480, Math.min(1710, Math.round((slot.canvas.width * 3) / 2)));
    const h = Math.max(330, Math.min(1290, Math.round((slot.canvas.height * 3) / 2)));
    if (glCanvas.width !== w || glCanvas.height !== h) { glCanvas.width = w; glCanvas.height = h; }

    gl.viewport(0, 0, w, h);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.useProgram(prog);
    gl.uniform1f(uDark, dark ? 1.0 : 0.0);

    const [baseYaw, basePitch, halfW] = BASE_ANGLES[slot.kindIdx];
    const aspect = Math.max(0.5, w / h);
    const halfH = halfW / aspect;
    const proj = Mat4.ortho(-halfW, halfW, -halfH, halfH, -6.5, 6.5);
    gl.uniformMatrix4fv(uMvp, false, proj.m);

    const ex = Math.pow(Math.max(0, Math.min(1, 1 - slot.appear)), 3);
    const rootM = Mat4.rotX(basePitch + slot.pitch + ex * 0.16)
      .mul(Mat4.rotY(baseYaw + slot.yaw + ex * 0.32))
      .mul(Mat4.scale(1 - ex * 0.08));

    const t = slot.time, hov = slot.hoverAmt, k = slot.kindIdx, scene = scenes[k];
    const models = scene.parts.map((_, i) => {
      let local = Mat4.identity();
      if (k === 0 && i === 1) local = Mat4.translate(-((0.38 - hov * 0.34 - Math.abs(Math.sin(t * 1.4)) * 0.06) + ex * 0.55), 0, 0);
      else if (k === 0 && i === 2) local = Mat4.translate(0, Math.sin(t * 1.8) * 0.06 + hov * 0.08, 0).mul(Mat4.rotZ(hov * 0.08));
      else if (k === 1 && i === 1) local = Mat4.translate(1.52 + ex * 0.35, -0.14 + Math.sin(t * 1.6) * 0.05 + hov * 0.09, 0.56 + hov * 0.08).mul(Mat4.rotZ(-0.08));
      else if (k === 1 && i === 2) local = Mat4.translate(1.68, 1.08 + Math.sin(t * 2.0 + 0.8) * 0.06 + hov * 0.10, 0.36).mul(Mat4.rotY(slot.spin * 0.6));
      else if (k === 2 && i >= 1 && i <= 3) local = Mat4.translate(0, [0.22, 0.34, 0.25][i - 1] * hov + Math.sin(t * 1.5 + i * 0.8) * 0.025 - ex * 0.35, 0);
      else if (k === 2 && i === 4) local = Mat4.translate(0, Math.sin(t * 1.7) * 0.05, 0);
      else if (k === 3 && i === 1) local = Mat4.translate((Math.sin(t * 1.3) * 0.5 + 0.5) * 0.22 + hov * 0.16 - ex * 0.35, 0, 0);
      else if (k === 3 && i === 2) local = Mat4.translate((Math.sin(t * 1.3) * 0.5 + 0.5) * 0.14 + hov * 0.14 + ex * 0.30, Math.cos(t * 1.6) * 0.03, 0);
      else if (k === 4 && i === 1) local = Mat4.translate(0, (1 - hov) * (Math.max(0, Math.sin(t * 1.2)) * 0.12) + ex * 0.32, 0);
      else if (k === 5 && i === 1) local = Mat4.translate(0, 0.09 * hov + Math.sin(t * 1.5) * 0.025, 0.04 * hov);
      else if (k === 5 && i === 2) local = Mat4.translate(Math.sin(t * 1.15) * 0.52 + hov * 0.24, 0, 0);
      else if (k === 6 && i === 2) local = Mat4.translate(0.18, -0.06 + Math.sin(t * 1.7) * 0.04, 0.42 + hov * 0.06).mul(Mat4.rotZ((Math.sin(t * 0.75) * 0.12 + slot.spin * 0.35) * (1 - hov * 0.72)));
      else if (k === 7 && i === 1) local = Mat4.translate(-ex * 0.30, Math.sin(t * 1.5) * 0.045 + hov * 0.07, hov * 0.05);
      else if (k === 7 && i === 2) local = Mat4.translate(ex * 0.30, Math.cos(t * 1.6 + 1.1) * 0.045 + hov * 0.07, hov * 0.05);
      else if (k === 8 && i === 1) local = Mat4.translate(-ex * 0.36 + hov * 0.08, Math.sin(t * 1.55) * 0.045 + hov * 0.08, hov * 0.07);
      else if (k === 8 && i === 2) local = Mat4.translate(ex * 0.28, Math.cos(t * 1.75 + 0.8) * 0.055 + hov * 0.07, hov * 0.05).mul(Mat4.rotZ(hov * 0.07));
      else if (k === 9 && i === 1) local = Mat4.translate(ex * 0.36 - hov * 0.08, Math.sin(t * 1.6) * 0.045 + hov * 0.08, hov * 0.07);
      else if (k === 9 && i === 2) local = Mat4.translate(-ex * 0.28, Math.cos(t * 1.7 + 0.9) * 0.055 + hov * 0.07, hov * 0.05).mul(Mat4.rotZ(-hov * 0.07));
      else if (k === 10 && i === 1) local = Mat4.translate(-ex * 0.36 + hov * 0.08, Math.sin(t * 1.5 + 0.4) * 0.045 + hov * 0.08, hov * 0.07);
      else if (k === 10 && i === 2) local = Mat4.translate(ex * 0.28, Math.cos(t * 1.8 + 0.6) * 0.055 + hov * 0.07, hov * 0.05).mul(Mat4.rotZ(hov * 0.07));
      return rootM.mul(local);
    });

    const hostIdx = scene.host.partIdx;
    const anchor = scene.host.localAnchor;
    if (Math.abs(slot.fusionPulse) > 0.001 && hostIdx < models.length) {
      const pScale = 1.0 + slot.fusionPulse * 0.12;
      const [ax, ay, az] = anchor;
      const pivotPop = Mat4.translate(ax, ay, az).mul(Mat4.scale(pScale)).mul(Mat4.translate(-ax, -ay, -az));
      models[hostIdx] = models[hostIdx].mul(pivotPop);
    }

    if (hostIdx < models.length) {
      const wp = models[hostIdx].transformPt(anchor);
      const ndc = proj.transformPt(wp);
      const r = slot.canvas.getBoundingClientRect();
      if (r.width > 20 && r.height > 20) {
        const sw = (scene.host.worldW / halfW) * 0.5 * r.width;
        Fusion.updateProjection(k, {
          ready: true,
          x: r.left + (ndc[0] * 0.5 + 0.5) * r.width,
          y: r.top + (0.5 - ndc[1] * 0.5) * r.height,
          width: Math.max(28, Math.min(140, sw)),
        });
      }
    }

    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.disable(gl.DEPTH_TEST); gl.depthMask(false); gl.disable(gl.CULL_FACE);
    gl.uniformMatrix4fv(uModel, false, Mat4.identity().m);
    bindPart(scene.shadow); gl.drawElements(gl.TRIANGLES, scene.shadow.count, gl.UNSIGNED_SHORT, 0);

    gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(true);
    gl.enable(gl.CULL_FACE); gl.cullFace(gl.BACK);
    for (let i = 0; i < scene.parts.length; i++) {
      gl.uniformMatrix4fv(uModel, false, models[i].m);
      bindPart(scene.parts[i]); gl.drawElements(gl.TRIANGLES, scene.parts[i].count, gl.UNSIGNED_SHORT, 0);
    }

    if (hostIdx < models.length) {
      const baseM = models[hostIdx];
      const [ax, ay, az] = anchor;
      const cov = Math.max(0, Math.min(1, slot.fusionCover));
      const covS = cov * cov * (3 - 2 * cov);
      if (covS < 0.992) {
        gl.uniformMatrix4fv(uModel, false, baseM.mul(Mat4.translate(ax, ay, az - 0.03 * covS)).mul(Mat4.scale(Math.max(0.01, 1 - 0.92 * covS))).m);
        bindPart(scene.host.symbols); gl.drawElements(gl.TRIANGLES, scene.host.symbols.count, gl.UNSIGNED_SHORT, 0);
      }
      const eyeA = Math.max(0, Math.min(1, slot.fusionEye));
      if (eyeA > 0.01) {
        const fsnap = Fusion.snapshot(), eyeS = eyeA * eyeA * (3 - 2 * eyeA), ew = scene.host.eyeW;
        const gx = fsnap.lookX * ew * 0.22 * eyeS, gy = -fsnap.lookY * ew * 0.14 * eyeS;
        const sx = Math.max(0.02, eyeS * (1 + slot.fusionPulse * 0.15));
        const sy = Math.max(0.02, eyeS * fsnap.blink * (1 - slot.fusionPulse * 0.12));
        gl.uniformMatrix4fv(uModel, false, baseM.mul(Mat4.translate(ax + gx, ay + gy, az + 0.014)).mul(Mat4.scaleXYZ(sx, sy, Math.max(0.02, eyeS))).m);
        bindPart(scene.host.eyes); gl.drawElements(gl.TRIANGLES, scene.host.eyes.count, gl.UNSIGNED_SHORT, 0);
      }
    }

    slot.ctx.imageSmoothingEnabled = true;
    slot.ctx.clearRect(0, 0, slot.canvas.width, slot.canvas.height);
    slot.ctx.drawImage(glCanvas, 0, 0, slot.canvas.width, slot.canvas.height);
  }

  let rafId = 0, lastMs = 0, lastDark = document.documentElement.dataset.theme === "dark";
  const requestTick = () => { if (!rafId) rafId = requestAnimationFrame(tick); };

  function tick(now) {
    rafId = 0;
    if (document.hidden) { lastMs = 0; return; }
    const dt = lastMs === 0 ? 0.016 : Math.min(0.05, Math.max(0.001, (now - lastMs) / 1000));
    lastMs = now;
    const reduced = !!reducedMq?.matches;
    const dark = document.documentElement.dataset.theme === "dark";
    const themeChanged = dark !== lastDark;
    lastDark = dark;
    const fsnap = Fusion.snapshot();
    let keep = false;

    for (const slot of slots) {
      if (themeChanged) slot.dirty = true;
      if (!slot.visible && slot.entered) continue;
      if (slot.visible && !slot.entered) {
        slot.entered = true;
        slot.host.parentElement?.setAttribute("data-solid-entrance", "entering");
      }
      const isFused = fsnap.activeScene === slot.kindIdx && fsnap.phase === "attached";
      const isDiving = fsnap.activeScene === slot.kindIdx && fsnap.phase === "diving";
      const targetCover = isFused ? 1 : isDiving ? Math.max(0.25, Math.min(1, fsnap.diveProgress * 1.15)) : 0;
      const targetEye = isFused ? 1 : 0;
      if (isFused && fsnap.impactSeq !== slot.seenImpactSeq) {
        slot.seenImpactSeq = fsnap.impactSeq;
        if (!reduced) slot.fusionPulseVel = 3.2;
      }
      if (reduced) {
        slot.appear = 1; slot.yaw = 0; slot.pitch = 0; slot.hoverAmt = isFused ? 1 : 0;
        slot.spinVel = 0;
        if (Math.abs(slot.fusionCover - targetCover) > 0.001 || Math.abs(slot.fusionEye - targetEye) > 0.001) {
          slot.fusionCover = targetCover; slot.fusionEye = targetEye; slot.dirty = true;
        }
        slot.fusionPulse = 0; slot.fusionPulseVel = 0;
      } else {
        if (slot.entered && slot.appear < 1) { slot.appear = Math.min(1, slot.appear + dt * 1.45); slot.dirty = true; }
        slot.time += dt;
        const hGoal = (slot.hovered || isFused) ? 1 : 0;
        const dh = (hGoal - slot.hoverAmt) * (1 - Math.exp(-9 * dt));
        if (Math.abs(dh) > 0.0005) { slot.hoverAmt += dh; slot.dirty = true; } else slot.hoverAmt = hGoal;
        const covRate = targetCover > slot.fusionCover ? 14 : 9.5;
        const dcov = (targetCover - slot.fusionCover) * (1 - Math.exp(-covRate * dt));
        if (Math.abs(dcov) > 0.001) { slot.fusionCover += dcov; slot.dirty = true; } else slot.fusionCover = targetCover;
        const eyeRate = targetEye > slot.fusionEye ? 16 : 14;
        const deye = (targetEye - slot.fusionEye) * (1 - Math.exp(-eyeRate * dt));
        if (Math.abs(deye) > 0.001) { slot.fusionEye += deye; slot.dirty = true; } else slot.fusionEye = targetEye;
        slot.fusionPulseVel += (-460 * slot.fusionPulse - 24 * slot.fusionPulseVel) * dt;
        slot.fusionPulse = Math.max(-0.18, Math.min(0.22, slot.fusionPulse + slot.fusionPulseVel * dt));
        if (Math.abs(slot.fusionPulse) < 0.001 && Math.abs(slot.fusionPulseVel) < 0.015) {
          slot.fusionPulse = 0; slot.fusionPulseVel = 0;
        } else {
          slot.dirty = true;
        }
        const blend = 1 - Math.exp(-10 * dt);
        slot.yaw += (slot.targetYaw - slot.yaw) * blend;
        slot.pitch += (slot.targetPitch - slot.pitch) * blend;
        if (Math.abs(slot.spinVel) > 0.001) { slot.spin += slot.spinVel * dt; slot.spinVel *= Math.exp(-4.5 * dt); slot.dirty = true; }
        else slot.spinVel = 0;
      }
      const anim = !reduced && slot.visible;
      if (slot.dirty || anim) {
        renderSlot(slot, dark);
        slot.host.setAttribute("data-solid-ready", "1");
        slot.dirty = false;
      }
      if (anim || slot.appear < 1) keep = true;
    }
    if (keep) requestTick(); else lastMs = 0;
  }

  Fusion.registerWaker(() => { for (const s of slots) if (s.visible) s.dirty = true; requestTick(); });
  window.addEventListener("scroll", () => { for (const s of slots) if (s.visible) s.dirty = true; requestTick(); }, { passive: true });
  document.addEventListener("pointermove", (pe) => {
    if (pe.pointerType === "touch" || reducedMq?.matches) return;
    const px = pe.clientX, py = pe.clientY, now = pe.timeStamp;
    let woke = false;
    for (const slot of slots) {
      const target = slot.card || slot.host, r = target.getBoundingClientRect();
      if (px >= r.left && px <= r.right && py >= r.top && py <= r.bottom) {
        slot.hovered = true;
        const nx = Math.max(-1, Math.min(1, ((px - r.left) / Math.max(1, r.width)) * 2 - 1));
        const ny = Math.max(-1, Math.min(1, ((py - r.top) / Math.max(1, r.height)) * 2 - 1));
        slot.targetYaw = nx * 0.24; slot.targetPitch = ny * 0.16;
        if (slot.lastPtr) {
          const dtS = Math.max(0.008, Math.min(0.16, (now - slot.lastPtr[2]) / 1000));
          const vx = (px - slot.lastPtr[0]) / dtS, vy = (py - slot.lastPtr[1]) / dtS;
          if (Math.hypot(vx, vy) > 420) slot.spinVel = Math.max(-3.2, Math.min(3.2, slot.spinVel + vx * 0.0018));
        }
        slot.lastPtr = [px, py, now];
        if (slot.card) { slot.card.style.setProperty("--tilt-rx", `${(-ny * 3.8).toFixed(2)}deg`); slot.card.style.setProperty("--tilt-ry", `${(nx * 4.2).toFixed(2)}deg`); }
        slot.dirty = true; woke = true;
      } else if (slot.hovered || slot.targetYaw !== 0 || slot.targetPitch !== 0) {
        slot.hovered = false; slot.targetYaw = 0; slot.targetPitch = 0; slot.lastPtr = null;
        if (slot.card) { slot.card.style.setProperty("--tilt-rx", "0deg"); slot.card.style.setProperty("--tilt-ry", "0deg"); }
        slot.dirty = true; woke = true;
      }
    }
    if (woke) requestTick();
  });
  if ("IntersectionObserver" in window) {
    const io = new IntersectionObserver((es) => {
      let any = false;
      for (const e of es) for (const s of slots) if (s.host === e.target) { s.visible = e.isIntersecting; if (s.visible) { s.dirty = true; any = true; } }
      if (any) requestTick();
    }, { rootMargin: "120px" });
    for (const s of slots) io.observe(s.host);
  }
  if ("ResizeObserver" in window) {
    let roRaf = 0;
    const ro = new ResizeObserver(() => {
      if (roRaf) return;
      roRaf = requestAnimationFrame(() => {
        roRaf = 0;
        const d = Math.min(2, Math.max(1, window.devicePixelRatio || 1));
        for (const s of slots) {
          const r = s.host.getBoundingClientRect();
          if (r.width > 40 && r.height > 40) {
            const nw = Math.round(r.width * d), nh = Math.round(r.height * d);
            if (s.canvas.width !== nw || s.canvas.height !== nh) { s.canvas.width = nw; s.canvas.height = nh; s.dirty = true; }
          }
        }
        requestTick();
      });
    });
    for (const s of slots) ro.observe(s.host);
  }
  new MutationObserver(() => { for (const s of slots) s.dirty = true; requestTick(); })
    .observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
  requestTick();
}
