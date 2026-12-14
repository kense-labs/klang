// Exact 1:1 WebGL & FX port of KUI website/client/src/kwork/fx.rs + kwork.rs

const TAU = Math.PI * 2;
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

const QUAD_VERT = `
attribute vec2 a_pos;
varying vec2 v_uv;
void main() { v_uv = a_pos * 0.5 + 0.5; gl_Position = vec4(a_pos, 0.0, 1.0); }
`;

const AURORA_FRAG = `
precision mediump float;
varying vec2 v_uv;
uniform vec2 u_res, u_pointer;
uniform float u_time, u_dark;
float hash(vec2 p){p=fract(p*vec2(127.1,311.7));p+=dot(p,p+34.23);return fract(p.x*p.y);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.,1.)),f.x),f.y);}
float fbm(vec2 p){float v=0.0,a=0.52;mat2 rot=mat2(0.84,-0.54,0.54,0.84);for(int i=0;i<4;i++){v+=a*noise(p);p=rot*p*1.92+vec2(5.2,3.7);a*=0.5;}return v;}
void main(){
  float aspect=u_res.x/max(u_res.y,1.0);
  vec2 p=(v_uv-vec2(0.5,0.72))*vec2(aspect*0.68,1.0);
  vec2 ptr=(u_pointer-vec2(0.5,0.64))*vec2(aspect*0.68,1.0);
  float t=u_time*0.18;
  float bend=0.20*p.x*p.x-0.03*(p.x-ptr.x);
  float arcDist=p.y+bend+0.04;
  float crest=exp(-abs(arcDist)*8.5);
  float scatter=exp(-max(arcDist,-0.28)*max(arcDist,-0.28)*7.5);
  vec2 q=vec2(fbm(p*1.9+vec2(t*0.36,-t*0.22)),fbm(p*2.1+vec2(-t*0.24,t*0.28)+3.9));
  float silk=sin((p.x+q.x*0.45)*4.4-t*0.9)*0.5+0.5;
  float mist=pow(silk,2.0)*fbm(p*1.6+q*1.15+vec2(0.0,-t*0.3));
  float ptrGlow=exp(-dot(p-ptr,p-ptr)*2.6)*0.28;
  vec3 baseCol=mix(vec3(0.42,0.45,0.50),vec3(0.68,0.71,0.77),u_dark);
  vec3 rimCol=mix(vec3(0.16,0.18,0.21),vec3(0.97,0.98,1.0),u_dark);
  vec3 col=mix(baseCol,rimCol,clamp(crest*0.68+ptrGlow*0.3,0.0,0.88));
  float energy=crest*0.48+mist*scatter*0.52+ptrGlow*0.28;
  float radialMask=smoothstep(1.28,0.16,length(p*vec2(0.72,1.1)));
  float alpha=clamp(energy*radialMask*mix(0.24,0.62,u_dark),0.0,0.72);
  gl_FragColor=vec4(col*alpha,alpha);
}`;

const KWORK_HEAT_FRAG = `
precision mediump float;
varying vec2 v_uv;
uniform vec2 u_res, u_pointer;
uniform float u_time, u_hover;
float hash(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.,1.)),f.x),f.y);}
float fbm(vec2 p){float v=0.0,a=0.54;mat2 r=mat2(0.82,-0.57,0.57,0.82);for(int i=0;i<4;i++){v+=a*noise(p);p=r*p*1.88+8.17;a*=0.5;}return v;}
vec3 palette(float h){
  vec3 c0=vec3(0.068,0.070,0.076),c1=vec3(0.115,0.120,0.132),c2=vec3(0.185,0.194,0.214),c3=vec3(0.300,0.314,0.345),c4=vec3(0.450,0.470,0.510);
  vec3 col=mix(c0,c1,smoothstep(0.08,0.36,h));col=mix(col,c2,smoothstep(0.32,0.60,h));col=mix(col,c3,smoothstep(0.56,0.82,h));
  return mix(col,c4,smoothstep(0.78,0.98,h));
}
void main(){
  float aspect=u_res.x/max(u_res.y,1.0);
  vec2 p=(v_uv-0.5)*vec2(aspect,1.0);
  float t=u_time*(0.40+u_hover*0.30);
  vec2 w=vec2(fbm(p*0.95+vec2(t*0.44,-t*0.30)),fbm(p*1.15+vec2(-t*0.28,t*0.40)+4.7));
  vec2 fp=p*0.72+w*1.60+vec2(0.10*t,-0.52*t);
  float caustic=abs(sin(fp.x*3.8+w.x*1.8)+sin(fp.y*4.3-w.y*1.5+t*0.4))*0.5;
  float field=pow(clamp(caustic,0.0,1.0),1.55)*0.60+fbm(fp)*0.34;
  vec2 ptr=(u_pointer-0.5)*vec2(aspect,1.0);
  float ptrHeat=exp(-dot(p-ptr,p-ptr)*2.1)*(0.20+u_hover*0.50);
  vec2 q=abs(p)-vec2(aspect*0.5-0.5,0.0);
  float edgeDist=abs(length(max(q,0.0))+min(max(q.x,q.y),0.0)-0.48);
  float rim=exp(-edgeDist*8.5)*(0.20+u_hover*0.26);
  float centerCalm=smoothstep(0.80,0.14,length(p*vec2(0.50,1.0)));
  float heat=clamp(field*(0.46+u_hover*0.32)+ptrHeat+rim-centerCalm*0.20,0.0,1.0);
  vec3 col=palette(heat)+vec3((hash(floor(gl_FragCoord.xy))-0.5)*0.03);
  gl_FragColor=vec4(clamp(col,0.0,1.0),1.0);
}`;

function buildQuad(gl, fragSrc) {
  const sh = (ty, src) => { const s = gl.createShader(ty); gl.shaderSource(s, src); gl.compileShader(s); return s; };
  const prog = gl.createProgram();
  gl.attachShader(prog, sh(gl.VERTEX_SHADER, QUAD_VERT));
  gl.attachShader(prog, sh(gl.FRAGMENT_SHADER, fragSrc));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) return null;
  const buf = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buf);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, -1,1, 1,-1, 1,1]), gl.STATIC_DRAW);
  return { prog, aPos: Math.max(0, gl.getAttribLocation(prog, "a_pos")) };
}

function initKworkAurora() {
  const canvas = document.querySelector("[data-kwork-aurora]");
  if (!canvas) return;
  const hero = canvas.closest("[data-kwork-hero]") || canvas.parentElement;
  const gl = canvas.getContext("webgl", { alpha: true, premultipliedAlpha: true, antialias: false, depth: false });
  if (!gl) return;
  const q = buildQuad(gl, AURORA_FRAG);
  if (!q) return;
  const uRes = gl.getUniformLocation(q.prog, "u_res");
  const uPtr = gl.getUniformLocation(q.prog, "u_pointer");
  const uTime = gl.getUniformLocation(q.prog, "u_time");
  const uDark = gl.getUniformLocation(q.prog, "u_dark");

  let px = 0.5, py = 0.4, gpx = 0.5, gpy = 0.4, vis = true, startMs = 0, lastMs = 0;
  hero?.addEventListener("pointermove", (e) => {
    const r = hero.getBoundingClientRect();
    gpx = clamp((e.clientX - r.left) / Math.max(1, r.width), 0, 1);
    gpy = clamp(1 - (e.clientY - r.top) / Math.max(1, r.height), 0, 1);
  });

  function tick(now) {
    if (!vis || document.hidden) return;
    if (!lastMs || now - lastMs >= 30) {
      lastMs = now;
      if (!startMs) startMs = now;
      px += (gpx - px) * 0.08; py += (gpy - py) * 0.08;
      const r = canvas.getBoundingClientRect();
      const w = Math.max(2, Math.round(r.width * 0.65)), h = Math.max(2, Math.round(r.height * 0.65));
      if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
      gl.viewport(0, 0, w, h);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT);
      gl.useProgram(q.prog);
      gl.enableVertexAttribArray(q.aPos);
      gl.vertexAttribPointer(q.aPos, 2, gl.FLOAT, false, 0, 0);
      gl.uniform2f(uRes, w, h);
      gl.uniform2f(uPtr, px, py);
      gl.uniform1f(uTime, (now - startMs) / 1000);
      gl.uniform1f(uDark, document.documentElement.dataset.theme === "dark" ? 1 : 0);
      gl.drawArrays(gl.TRIANGLES, 0, 6);
      canvas.setAttribute("data-aurora-ready", "1");
    }
    requestAnimationFrame(tick);
  }
  if ("IntersectionObserver" in window && hero) {
    new IntersectionObserver((es) => { vis = es.some((e) => e.isIntersecting); if (vis) requestAnimationFrame(tick); }).observe(hero);
  }
  requestAnimationFrame(tick);
}

function initKworkHeatButtons() {
  document.querySelectorAll("[data-kwork-heat]").forEach((target) => {
    const canvas = target.querySelector("canvas");
    if (!canvas) return;
    const gl = canvas.getContext("webgl", { alpha: false, antialias: false, depth: false });
    if (!gl) return;
    const q = buildQuad(gl, KWORK_HEAT_FRAG);
    if (!q) return;
    const uRes = gl.getUniformLocation(q.prog, "u_res");
    const uPtr = gl.getUniformLocation(q.prog, "u_pointer");
    const uTime = gl.getUniformLocation(q.prog, "u_time");
    const uHov = gl.getUniformLocation(q.prog, "u_hover");

    let px = 0.5, py = 0.5, gpx = 0.5, gpy = 0.5, hov = 0, ghov = 0, vis = true, startMs = 0, lastMs = 0;
    target.addEventListener("pointerenter", () => { ghov = 1; });
    target.addEventListener("pointerleave", () => { ghov = 0; gpx = 0.5; gpy = 0.5; });
    target.addEventListener("pointermove", (e) => {
      const r = target.getBoundingClientRect();
      gpx = clamp((e.clientX - r.left) / Math.max(1, r.width), 0, 1);
      gpy = clamp((e.clientY - r.top) / Math.max(1, r.height), 0, 1);
    });
    function tick(now) {
      if (!vis || document.hidden) return;
      if (!lastMs || now - lastMs >= 28) {
        lastMs = now;
        if (!startMs) startMs = now;
        px += (gpx - px) * 0.16; py += (gpy - py) * 0.16; hov += (ghov - hov) * 0.12;
        const w = Math.max(1, Math.round(target.clientWidth)), h = Math.max(1, Math.round(target.clientHeight));
        if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
        gl.viewport(0, 0, w, h);
        gl.useProgram(q.prog);
        gl.enableVertexAttribArray(q.aPos);
        gl.vertexAttribPointer(q.aPos, 2, gl.FLOAT, false, 0, 0);
        gl.uniform2f(uRes, w, h);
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
  });
}

function initKworkDotField() {
  document.querySelectorAll("[data-kwork-dots]").forEach((canvas) => {
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    canvas.style.opacity = "0.75";
    function paint() {
      const r = canvas.getBoundingClientRect();
      const w = Math.max(320, r.width), h = Math.max(200, r.height);
      const dpr = clamp(window.devicePixelRatio || 1, 1, 2);
      canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
      const dark = document.documentElement.dataset.theme === "dark";
      ctx.fillStyle = dark ? "rgba(255,255,255,0.08)" : "rgba(18,19,22,0.075)";
      ctx.beginPath();
      for (let y = 10; y < h; y += 22) {
        for (let x = 10; x < w; x += 22) {
          ctx.moveTo(x + 1.1, y);
          ctx.arc(x, y, 1.1, 0, TAU);
        }
      }
      ctx.fill();
    }
    paint();
    window.addEventListener("resize", paint);
    new MutationObserver(paint).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
  });
}

function initKworkFactoryAndSpotlights() {
  // Spotlight groups
  document.querySelectorAll("[data-kwork-spotlight-group]").forEach((group) => {
    group.addEventListener("pointermove", (e) => {
      group.querySelectorAll("[data-kwork-spot]").forEach((card) => {
        const r = card.getBoundingClientRect();
        card.style.setProperty("--spot-x", `${(e.clientX - r.left).toFixed(1)}px`);
        card.style.setProperty("--spot-y", `${(e.clientY - r.top).toFixed(1)}px`);
      });
    });
  });

  // Factory pipeline auto-advance + animated fill bar
  document.querySelectorAll("[data-kwork-factory]").forEach((root) => {
    const btns = [...root.querySelectorAll("[data-kwork-stage-btn]")];
    const panels = [...root.querySelectorAll("[data-kwork-stage-panel]")];
    if (!btns.length) return;
    let idx = 0, paused = false;

    function select(i) {
      idx = i % btns.length;
      const st = btns[idx].dataset.kworkStageBtn;
      root.dataset.activeStage = st;
      btns.forEach((b, k) => {
        b.setAttribute("aria-selected", k === idx ? "true" : "false");
        const fill = b.querySelector("[data-kwork-stage-fill]");
        if (fill) fill.style.transform = k < idx ? "scaleX(1)" : k === idx ? "scaleX(0.55)" : "scaleX(0)";
      });
      panels.forEach((p) => { p.hidden = p.dataset.kworkStagePanel !== st; });
    }
    btns.forEach((b, k) => b.addEventListener("click", () => { paused = true; select(k); }));
    select(0);
    setInterval(() => { if (!paused && !document.hidden) select(idx + 1); }, 3800);
  });
}

export function initKworkFx() {
  initKworkAurora();
  initKworkHeatButtons();
  initKworkDotField();
  initKworkFactoryAndSpotlights();
}
