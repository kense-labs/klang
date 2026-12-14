// Exact 1:1 port of KUI website/client/src/{company/intro.rs, cover/intro.rs, company/nav.rs}

const SVG_NS = "http://www.w3.org/2000/svg";
const clamp01 = (v) => Math.max(0, Math.min(1, v));
const easeOutCubic = (t) => { const u = 1 - clamp01(t); return 1 - u * u * u; };
const easeOutQuart = (t) => { const u = 1 - clamp01(t); return 1 - u * u * u * u; };
const easeInCubic = (t) => { const u = clamp01(t); return u * u * u; };
const easeInOut = (t) => { const u = clamp01(t); return u * u * (3 - 2 * u); };
const easeMove = (t) => {
  const u = clamp01(t);
  if (u < 0.38) { const v = u / 0.38; return 0.42 * v * v; }
  const v = 1 - (u - 0.38) / 0.62;
  return 1 - 0.58 * v * v * v;
};
const lerpU8 = (a, b, t) => Math.max(0, Math.min(255, Math.round(a + (b - a) * t)));
const flag = (el, attr, on) => {
  if (!el) return;
  if (on) el.setAttribute(attr, "");
  else el.removeAttribute(attr);
};

// =========================================================================
// 1. Company Topbar Mega-Popovers, Sliding Column Highlights, Logo Springs & Product Badges
//    Exact port of company/nav.rs
// =========================================================================

export function initCompanyNav() {
  const cluster = document.querySelector("[data-kense-nav-cluster]");
  const veil = document.querySelector("[data-kense-nav-veil]");
  const popover = document.querySelector("[data-kense-popover]");
  if (!cluster && !popover) return;
  if (cluster && cluster.hasAttribute("data-nav-bound")) return;
  if (cluster) cluster.setAttribute("data-nav-bound", "");

  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  let openMenu = null;
  let menuCloseTimer = 0;
  let islandTimer = 0;
  let activeBadge = null;
  let popoverHovered = false;
  let popCloseTimer = 0;
  const springs = [];
  let springRaf = 0;
  let lastMs = 0;

  function clearMenuTimer() { if (menuCloseTimer) { clearTimeout(menuCloseTimer); menuCloseTimer = 0; } }
  function clearPopTimer() { if (popCloseTimer) { clearTimeout(popCloseTimer); popCloseTimer = 0; } }

  function clearColHighlights(scope) {
    if (!scope) return;
    scope.querySelectorAll("[data-mega-col]").forEach((col) => {
      flag(col, "data-has-highlight", false);
      const hl = col.querySelector(".kense-mega-highlight");
      if (hl) hl.style.opacity = "0";
    });
  }

  function updateColHighlight(entry) {
    const col = entry.closest("[data-mega-col]");
    if (!col) return;
    const panel = col.closest(".kense-mega-panel");
    if (panel) {
      panel.querySelectorAll("[data-mega-col]").forEach((other) => {
        if (other !== col) {
          flag(other, "data-has-highlight", false);
          const ohl = other.querySelector(".kense-mega-highlight");
          if (ohl) ohl.style.opacity = "0";
        }
      });
    }
    const hl = col.querySelector(".kense-mega-highlight");
    if (!hl) return;
    const wasActive = col.hasAttribute("data-has-highlight");
    const cr = col.getBoundingClientRect();
    const er = entry.getBoundingClientRect();
    const x = er.left - cr.left;
    const y = er.top - cr.top;
    if (!wasActive) hl.style.transition = "opacity 0.14s ease";
    flag(col, "data-has-highlight", true);
    hl.style.width = `${er.width.toFixed(1)}px`;
    hl.style.height = `${er.height.toFixed(1)}px`;
    hl.style.transform = `translate3d(${x.toFixed(1)}px,${y.toFixed(1)}px,0)`;
    if (!wasActive) {
      void hl.offsetWidth;
      hl.style.removeProperty("transition");
    }
    hl.style.opacity = "1";
  }

  function pulseIsland() {
    if (reducedMq?.matches || !cluster) return;
    if (islandTimer) { clearTimeout(islandTimer); islandTimer = 0; }
    flag(cluster, "data-island-press", true);
    islandTimer = setTimeout(() => { flag(cluster, "data-island-press", false); islandTimer = 0; }, 150);
  }

  function closePopover() {
    clearPopTimer();
    popoverHovered = false;
    if (activeBadge) { flag(activeBadge, "data-badge-active", false); activeBadge = null; }
    if (popover) {
      flag(popover, "data-open", false);
      flag(popover, "inert", true);
      popover.setAttribute("aria-hidden", "true");
    }
  }

  function positionPopover(badge) {
    if (!popover) return;
    const vw = window.innerWidth || 1280;
    const vh = window.innerHeight || 800;
    const br = badge.getBoundingClientRect();
    const pw = Math.min(vw - 24, Math.max(320, popover.offsetWidth || 320));
    const ph = Math.max(188, popover.offsetHeight || 188);
    const centerX = br.left + br.width * 0.5;
    const x = Math.max(12, Math.min(Math.max(12, vw - pw - 12), centerX - pw * 0.5));
    const arrowX = Math.max(20, Math.min(pw - 20, centerX - x));
    const belowY = br.bottom + 10;
    const above = belowY + ph > vh - 14 && br.top - ph - 10 > 58;
    const y = above ? Math.max(60, br.top - ph - 10) : Math.min(Math.max(60, vh - ph - 12), belowY);
    flag(popover, "data-above", above);
    popover.style.setProperty("--pop-x", `${x.toFixed(1)}px`);
    popover.style.setProperty("--pop-y", `${y.toFixed(1)}px`);
    popover.style.setProperty("--pop-arrow-x", `${arrowX.toFixed(1)}px`);
    popover.style.setProperty("--pop-origin-x", `${Math.max(10, Math.min(90, (arrowX / pw) * 100)).toFixed(1)}%`);
    popover.style.setProperty("--pop-origin-y", above ? "100%" : "0%");
  }

  function openPopover(badge) {
    clearPopTimer();
    if (openMenu || !popover) return;
    const kind = badge.getAttribute("data-product-badge");
    if (!kind) return;
    if (activeBadge && activeBadge !== badge) flag(activeBadge, "data-badge-active", false);
    flag(badge, "data-badge-active", true);
    activeBadge = badge;
    let matched = false;
    popover.querySelectorAll("[data-popover-card]").forEach((card) => {
      const m = card.getAttribute("data-popover-card") === kind;
      card.hidden = !m;
      if (m) matched = true;
    });
    if (!matched) return;
    positionPopover(badge);
    flag(popover, "inert", false);
    popover.setAttribute("aria-hidden", "false");
    flag(popover, "data-open", true);
  }

  function setMenu(key) {
    clearMenuTimer();
    if (openMenu === key) return;
    if (key) { closePopover(); pulseIsland(); }
    openMenu = key;
    if (cluster) {
      flag(cluster, "data-menu-active", !!key);
      cluster.querySelectorAll("[data-kense-menu-toggle]").forEach((btn) => {
        btn.setAttribute("aria-expanded", btn.getAttribute("data-kense-menu-toggle") === key ? "true" : "false");
      });
      cluster.querySelectorAll("[data-kense-mega]").forEach((panel) => {
        const active = panel.getAttribute("data-kense-mega") === key;
        flag(panel, "data-open", active);
        flag(panel, "inert", !active);
        panel.setAttribute("aria-hidden", active ? "false" : "true");
        if (!active) clearColHighlights(panel);
      });
    }
    if (veil) flag(veil, "data-open", !!key);
    flag(document.documentElement, "data-mega-open", !!key);
    document.dispatchEvent(new Event("kense:menu-change"));
  }

  function tickSprings(now) {
    springRaf = 0;
    if (reducedMq?.matches || !springs.length) {
      for (const s of springs) s.el.style.removeProperty("transform");
      springs.length = 0;
      lastMs = 0;
      return;
    }
    const dt = lastMs === 0 ? 0.016 : Math.max(0.001, Math.min(0.04, (now - lastMs) / 1000));
    lastMs = now;
    const k = 720, c = 34;
    for (let i = springs.length - 1; i >= 0; i--) {
      const s = springs[i];
      const acc = -k * (s.scale - 1) - c * s.vel;
      s.vel += acc * dt;
      s.scale = Math.max(0.76, Math.min(1.18, s.scale + s.vel * dt));
      if (Math.abs(s.scale - 1) < 0.002 && Math.abs(s.vel) < 0.02) {
        s.el.style.removeProperty("transform");
        springs.splice(i, 1);
      } else {
        s.el.style.transform = `scale(${s.scale.toFixed(4)})`;
      }
    }
    if (springs.length) springRaf = requestAnimationFrame(tickSprings);
    else lastMs = 0;
  }

  function kickLogo(logo) {
    if (reducedMq?.matches) return;
    const ex = springs.find((s) => s.el === logo);
    if (ex) ex.vel = -4.2;
    else springs.push({ el: logo, scale: 0.94, vel: -4.2 });
    if (!springRaf) springRaf = requestAnimationFrame(tickSprings);
  }

  if (cluster) {
    cluster.addEventListener("pointerover", (ev) => {
      if (ev.pointerType === "touch") return;
      clearMenuTimer();
      const target = ev.target;
      const btn = target?.closest?.("[data-kense-menu-toggle]");
      if (btn) {
        clearColHighlights(cluster);
        if ((window.innerWidth || 1280) >= 760) setMenu(btn.getAttribute("data-kense-menu-toggle"));
        return;
      }
      if (target?.closest?.(".company-nav-link")) { setMenu(null); return; }
      const entry = target?.closest?.("[data-mega-entry]");
      if (entry) {
        updateColHighlight(entry);
        const logo = entry.querySelector("[data-mega-logo]");
        if (logo) kickLogo(logo);
      } else {
        clearColHighlights(cluster);
      }
    });
    cluster.addEventListener("pointerleave", (ev) => {
      if (ev.pointerType === "touch") return;
      clearColHighlights(cluster);
      if (!openMenu) return;
      clearMenuTimer();
      menuCloseTimer = setTimeout(() => { setMenu(null); menuCloseTimer = 0; }, 175);
    });
    cluster.addEventListener("click", (ev) => {
      const btn = ev.target?.closest?.("[data-kense-menu-toggle]");
      if (btn) {
        ev.preventDefault();
        const key = btn.getAttribute("data-kense-menu-toggle");
        setMenu(openMenu === key ? null : key);
        return;
      }
      if (ev.target?.closest?.(".kense-mega-panel a")) setMenu(null);
    });
    cluster.addEventListener("focusin", (ev) => {
      const entry = ev.target?.closest?.("[data-mega-entry]");
      if (entry) updateColHighlight(entry);
      else clearColHighlights(cluster);
    });
  }

  veil?.addEventListener("click", () => setMenu(null));

  if (popover) {
    document.addEventListener("pointerover", (ev) => {
      if (ev.pointerType === "touch" || (window.innerWidth || 1280) < 760) return;
      const target = ev.target;
      if (popover.contains(target)) { popoverHovered = true; clearPopTimer(); return; }
      popoverHovered = false;
      const badge = target?.closest?.("[data-product-badge]");
      if (badge) { openPopover(badge); }
      else if (activeBadge && !popCloseTimer) {
        popCloseTimer = setTimeout(() => { popCloseTimer = 0; if (!popoverHovered) closePopover(); }, 180);
      }
    });
    popover.addEventListener("pointerleave", () => {
      popoverHovered = false;
      clearPopTimer();
      popCloseTimer = setTimeout(() => { popCloseTimer = 0; closePopover(); }, 160);
    });
    document.addEventListener("focusin", (ev) => {
      const target = ev.target;
      if (popover.contains(target)) { clearPopTimer(); return; }
      if (target?.matches?.(":focus-visible")) {
        const badge = target.closest?.("[data-product-badge]");
        if (badge) { openPopover(badge); return; }
      }
      closePopover();
    });
  }

  document.addEventListener("keydown", (ev) => {
    if (ev.key !== "Escape") return;
    if (openMenu) {
      ev.preventDefault();
      const prev = openMenu;
      setMenu(null);
      cluster?.querySelector(`[data-kense-menu-toggle="${prev}"]`)?.focus();
    } else if (activeBadge) {
      closePopover();
    }
  });
  window.addEventListener("scroll", () => { if (activeBadge) closePopover(); }, { passive: true });
  document.addEventListener("pointerdown", (ev) => {
    const t = ev.target;
    if (openMenu && (!cluster || !cluster.contains(t))) setMenu(null);
    if (activeBadge && (!popover || !popover.contains(t)) && !t?.closest?.("[data-product-badge]")) closePopover();
  });
}

// =========================================================================
// 2. Company Blueprint Intro Drafting & 3D Isometric Extrusion
//    Exact port of company/intro.rs
// =========================================================================

const KENSE_EXTRUDE_VERTS = [
  [124,72],[144,52],[184,52],[204,72],[204,368],[184,388],[144,388],[124,368],
  [224,206],[344,86],[372.3,86],[398,111.7],[398,140],[302,236],
  [224,214],[298,214],[400,316],[400,344.3],[374.3,370],[346,370],[224,248],
];

export function initCompanyIntro() {
  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  if (reducedMq?.matches) return false;
  if ((window.scrollY || 0) > 8 || window.location.hash) return false;
  const root = document.querySelector(".kense-home");
  if (!root) return false;
  const hero = root.querySelector("[data-kense-hero]");
  const curtain = hero?.querySelector("[data-kense-intro]");
  if (!hero || !curtain) return false;

  const key = curtain.getAttribute("data-intro-key") || "kense:home-intro:v1";
  try {
    if (sessionStorage.getItem(key) === "1") return false;
    sessionStorage.setItem(key, "1");
  } catch {}

  const backdrop = curtain.querySelector(".kense-intro-backdrop");
  const stage = curtain.querySelector(".kense-intro-stage");
  const baseGroup = curtain.querySelector(".kense-intro-extrude-base");
  const edgesGroup = curtain.querySelector(".kense-intro-extrude-edges");
  const targetTitle = hero.querySelector("[data-intro-title]");
  const targetSub = hero.querySelector("[data-intro-name]");
  if (!backdrop || !stage || !baseGroup || !edgesGroup || !targetTitle || !targetSub) return false;

  const DURATION_MS = 2080, EDX = 24, EDY = -32;
  edgesGroup.setAttribute("stroke-dasharray", "1");
  edgesGroup.setAttribute("stroke-dashoffset", "1");
  for (const [vx, vy] of KENSE_EXTRUDE_VERTS) {
    const line = document.createElementNS(SVG_NS, "line");
    line.setAttribute("x1", vx.toFixed(2));
    line.setAttribute("y1", vy.toFixed(2));
    line.setAttribute("x2", (vx + EDX).toFixed(2));
    line.setAttribute("y2", (vy + EDY).toFixed(2));
    line.setAttribute("pathLength", "1");
    edgesGroup.appendChild(line);
  }

  const guidePaths = [...curtain.querySelectorAll(".kense-intro-guides [data-intro-trace]")].map((el) => ({ el, settled: false }));
  const outlinePaths = [...curtain.querySelectorAll(".kense-intro-outline [data-intro-trace]")].map((el) => ({ el, settled: false }));
  const words = [...curtain.querySelectorAll("[data-intro-word]")].map((el) => [el, el.getAttribute("data-intro-direction") === "right" ? -1 : 1]);

  const prefixTxt = targetTitle.querySelector(".kense-solution-prefix")?.textContent || "";
  const beltTxt = (targetTitle.querySelector(".kense-belt-anchor")?.textContent || "").trim();
  const suffixTxt = targetTitle.querySelector(".kense-solution-suffix")?.textContent || "";
  const cleanTitle = (!prefixTxt && !suffixTxt) ? (targetTitle.textContent || "") : `${prefixTxt} ${beltTxt} ${suffixTxt}`;

  const floatTitle = document.createElement("div");
  floatTitle.className = "kense-intro-floating-title";
  floatTitle.textContent = cleanTitle;
  floatTitle.style.left = "0px"; floatTitle.style.top = "0px";
  curtain.appendChild(floatTitle);

  const floatSub = document.createElement("div");
  floatSub.className = "kense-intro-floating-title kense-intro-floating-sub";
  floatSub.textContent = targetSub.textContent || "";
  floatSub.style.left = "0px"; floatSub.style.top = "0px";
  curtain.appendChild(floatSub);

  flag(hero, "data-kense-intro-playing", true);
  flag(document.body, "data-kense-intro-active", true);
  curtain.hidden = false;

  const vw = window.innerWidth || 1280, vh = window.innerHeight || 800;
  const stageBottom = vh * 0.44 + (stage.offsetHeight || 280) * 0.46;
  const measure = (fl, tg, startY) => {
    const r = tg.getBoundingClientRect();
    const fw = Math.max(fl.offsetWidth || 0, r.width);
    const fh = Math.max(fl.offsetHeight || 0, r.height);
    fl.style.width = `${fw.toFixed(1)}px`;
    return { startX: (vw - fw) * 0.5, startY, endX: r.left + (r.width - fw) * 0.5, endY: r.top + (r.height - fh) * 0.5 };
  };
  const titleTrack = measure(floatTitle, targetTitle, stageBottom + 8);
  const subTrack = measure(floatSub, targetSub, stageBottom + 66);

  let start = null, done = false;
  function finish() {
    if (done) return;
    done = true;
    floatTitle.remove();
    floatSub.remove();
    curtain.hidden = true;
    flag(hero, "data-kense-intro-playing", false);
    flag(document.body, "data-kense-intro-active", false);
    document.dispatchEvent(new Event("kense:intro-done"));
  }
  function applyFloater(fl, tr, handoff, appear) {
    const h = easeInOut(handoff);
    const x = tr.startX + (tr.endX - tr.startX) * h;
    const y = tr.startY + (tr.endY - tr.startY) * h + (1 - appear) * 14;
    fl.style.transform = `translate3d(${x.toFixed(2)}px,${y.toFixed(2)}px,0)`;
    fl.style.opacity = (appear * (1 - clamp01((handoff - 0.86) / 0.14))).toFixed(3);
    fl.style.color = handoff < 0.55 ? "#ffffff" : "var(--ink)";
  }
  function tick(now) {
    if (done) return;
    if (start === null) start = now;
    const elapsed = Math.max(0, now - start);
    if (elapsed >= DURATION_MS) { finish(); return; }

    for (let i = 0; i < guidePaths.length; i++) {
      const it = guidePaths[i];
      if (it.settled) continue;
      const delay = i * 32;
      if (elapsed < delay) continue;
      const p = easeOutCubic((elapsed - delay) / 460);
      it.el.setAttribute("style", `opacity:${(p * 0.85).toFixed(3)};stroke-dashoffset:${(1 - p).toFixed(4)}`);
      if (p >= 0.999) it.settled = true;
    }
    for (let i = 0; i < outlinePaths.length; i++) {
      const it = outlinePaths[i];
      if (it.settled) continue;
      const delay = 150 + i * 80;
      if (elapsed < delay) continue;
      const p = easeOutCubic((elapsed - delay) / 540);
      it.el.setAttribute("style", `opacity:${p.toFixed(3)};stroke-dashoffset:${(1 - p).toFixed(4)}`);
      if (p >= 0.999) it.settled = true;
    }

    const wordU = clamp01(elapsed / 1760);
    const curtainFade = 1 - easeInOut((elapsed - 1360) / 640);
    for (const [w, dir] of words) {
      w.style.transform = `translate3d(${((0.42 - wordU * 0.84) * 64 * dir).toFixed(2)}vw,0,0)`;
      w.style.opacity = curtainFade.toFixed(3);
    }

    const ext = easeOutCubic((elapsed - 580) / 680);
    baseGroup.setAttribute("style", `opacity:${(ext * 0.9).toFixed(3)};transform:translate3d(${(EDX * ext).toFixed(2)}px,${(EDY * ext).toFixed(2)}px,0)`);
    edgesGroup.setAttribute("style", `opacity:${(ext * 0.78).toFixed(3)};stroke-dashoffset:${(1 - ext).toFixed(4)}`);

    const titleAppear = easeOutCubic((elapsed - 540) / 420);
    const subAppear = easeOutCubic((elapsed - 650) / 420);
    const handoff = clamp01((elapsed - 1280) / 700);
    applyFloater(floatTitle, titleTrack, handoff, titleAppear);
    applyFloater(floatSub, subTrack, handoff, subAppear);

    const stageScale = 1 + ext * 0.035 - easeInOut(handoff) * 0.12;
    const stageY = -50 - easeInOut(handoff) * 14;
    stage.style.transform = `translate3d(-50%, ${stageY.toFixed(2)}%, 0) scale(${stageScale.toFixed(4)})`;
    stage.style.opacity = curtainFade.toFixed(3);
    backdrop.style.opacity = curtainFade.toFixed(3);

    requestAnimationFrame(tick);
  }

  window.addEventListener("scroll", () => { if ((window.scrollY || 0) > 24) finish(); }, { passive: true });
  window.addEventListener("resize", finish);
  document.addEventListener("keydown", (e) => { if (e.key === "Escape" || e.key === "Tab") finish(); });
  reducedMq?.addEventListener?.("change", () => { if (reducedMq.matches) finish(); });
  setTimeout(finish, DURATION_MS + 320);
  requestAnimationFrame(tick);
  return true;
}

// =========================================================================
// 3. KUI Cover Product Intro Animation
//    Exact port of cover/intro.rs
// =========================================================================

const KUI_EXTRUDE_VERTS = [
  [152,76],[280,76],[305.46,86.54],[316,112],[316,240],[305.46,265.46],[280,276],[152,276],[126.54,265.46],[116,240],[116,112],[126.54,86.54],
  [240,164],[368,164],[393.46,174.54],[404,200],[404,328],[393.46,353.46],[368,364],[240,364],[214.54,353.46],[204,328],[204,200],[214.54,174.54],
  [243.03,203.03],[276.97,236.97],
];

export function initCoverIntro() {
  const reducedMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  if (reducedMq?.matches) return false;
  if ((window.scrollY || 0) > 8 || window.location.hash) return false;
  const root = document.querySelector(".kui-cover-page");
  if (!root) return false;
  const hero = root.querySelector("[data-kui-intro-hero]");
  const curtain = root.querySelector("[data-kui-product-intro]");
  if (!hero || !curtain) return false;

  const key = curtain.getAttribute("data-intro-key") || "kui:product-intro:v1";
  try {
    const armed = sessionStorage.getItem("kui:product-intro:armed") === "1";
    if (armed) {
      sessionStorage.removeItem("kui:product-intro:armed");
      sessionStorage.setItem(key, "1");
    } else if (sessionStorage.getItem(key) === "1") {
      return false;
    } else {
      sessionStorage.setItem(key, "1");
    }
  } catch {}

  const backdrop = curtain.querySelector(".kui-intro-backdrop");
  const stage = curtain.querySelector(".kui-intro-stage");
  const baseGroup = curtain.querySelector(".kui-intro-extrude-base");
  const edgesGroup = curtain.querySelector(".kui-intro-extrude-edges");
  const targetTitle = hero.querySelector("[data-kui-intro-title]");
  const targetLead = hero.querySelector("[data-kui-intro-lead]");
  if (!backdrop || !stage || !baseGroup || !edgesGroup || !targetTitle || !targetLead) return false;

  const DRAW_END = 720, EXT_AT = 720, EXT_DUR = 380, HANDOFF_AT = 1060, MOVE_DUR = 640, REVEAL_DUR = 280;
  const HANDOFF_END = HANDOFF_AT + MOVE_DUR, TOTAL = HANDOFF_END + REVEAL_DUR;
  const EDX = 26, EDY = -34;

  edgesGroup.setAttribute("stroke-dasharray", "1");
  edgesGroup.setAttribute("stroke-dashoffset", "1");
  for (const [vx, vy] of KUI_EXTRUDE_VERTS) {
    const line = document.createElementNS(SVG_NS, "line");
    line.setAttribute("x1", vx.toFixed(2));
    line.setAttribute("y1", vy.toFixed(2));
    line.setAttribute("x2", (vx + EDX).toFixed(2));
    line.setAttribute("y2", (vy + EDY).toFixed(2));
    line.setAttribute("pathLength", "1");
    edgesGroup.appendChild(line);
  }

  const guidePaths = [...curtain.querySelectorAll(".kui-intro-guides [data-kui-trace]")].map((el) => ({ el, settled: false }));
  const outlinePaths = [...curtain.querySelectorAll(".kui-intro-outline [data-kui-trace]")].map((el) => ({ el, settled: false }));

  const vw = window.innerWidth || 1280, vh = window.innerHeight || 800;
  const tr = targetTitle.getBoundingClientRect();
  const lr = targetLead.getBoundingClientRect();
  const gap = Math.max(18, Math.min(96, lr.top - tr.bottom));
  const stageAnchor = Math.max(vh * 0.54, Math.min(vh * 0.75, vh - tr.height - lr.height - 56));
  const titleDeltaY = stageAnchor - tr.top;
  const leadDeltaY = stageAnchor + tr.height + Math.min(28, gap) - lr.top;

  const floatTitle = targetTitle.cloneNode(true);
  floatTitle.removeAttribute("id"); floatTitle.removeAttribute("data-kui-intro-title");
  floatTitle.setAttribute("aria-hidden", "true");
  floatTitle.className = "kui-intro-floater kui-intro-floater--title";
  floatTitle.querySelectorAll("label").forEach((l) => l.removeAttribute("for"));
  Object.assign(floatTitle.style, { left: `${tr.left.toFixed(2)}px`, top: `${tr.top.toFixed(2)}px`, width: `${tr.width.toFixed(2)}px`, height: `${tr.height.toFixed(2)}px` });
  const floatTitlePrefix = floatTitle.querySelector(".title-prefix");

  const floatLead = targetLead.cloneNode(true);
  floatLead.removeAttribute("data-kui-intro-lead");
  floatLead.setAttribute("aria-hidden", "true");
  floatLead.className = "lead kui-intro-floater kui-intro-floater--lead";
  Object.assign(floatLead.style, { left: `${lr.left.toFixed(2)}px`, top: `${lr.top.toFixed(2)}px`, width: `${lr.width.toFixed(2)}px`, height: `${lr.height.toFixed(2)}px` });

  const topbar = document.querySelector("header.topbar");
  const topbarH = topbar ? Math.max(48, topbar.getBoundingClientRect().height) : 56;
  const guideBot = root.querySelector(".guide");
  const dark = document.documentElement.dataset.theme === "dark";

  flag(hero, "data-kui-intro-playing", true);
  flag(document.body, "data-kui-intro-active", true);
  curtain.hidden = false;
  curtain.appendChild(floatTitle);
  curtain.appendChild(floatLead);

  const words = [...curtain.querySelectorAll("[data-kui-intro-word]")].map((el, i) => {
    el.style.removeProperty("transform");
    const r = el.getBoundingClientRect();
    const right = el.getAttribute("data-intro-direction") === "right";
    return {
      el, delay: i * 65,
      startX: right ? -r.right - 40 : vw - r.left + 40,
      driftX: right ? vw * 0.045 : -vw * 0.045,
      exitX: right ? vw - r.left + vw * 0.08 : -r.right - vw * 0.08,
    };
  });

  let start = null, settled = false, done = false, barCleared = false;
  function clearBar() {
    if (barCleared) return;
    barCleared = true;
    if (topbar) { topbar.style.removeProperty("opacity"); topbar.style.removeProperty("transform"); topbar.style.removeProperty("pointer-events"); }
    if (guideBot) guideBot.style.removeProperty("opacity");
  }
  function finish() {
    if (done) return;
    done = true;
    floatTitle.remove(); floatLead.remove();
    curtain.hidden = true; curtain.style.removeProperty("opacity");
    flag(hero, "data-kui-intro-playing", false);
    flag(hero, "data-kui-intro-settled", true);
    flag(document.body, "data-kui-intro-active", false);
    clearBar();
    document.dispatchEvent(new Event("kui:intro-done"));
  }
  function tick(now) {
    if (done) return;
    if (start === null) start = now;
    const elapsed = Math.max(0, now - start);
    if (elapsed >= TOTAL) { finish(); return; }

    const guideFade = 1 - easeOutCubic((elapsed - EXT_AT) / 220);
    if (guideFade > 0.001 || elapsed < EXT_AT + 240) {
      for (let i = 0; i < guidePaths.length; i++) {
        const it = guidePaths[i];
        if (it.settled) continue;
        const delay = i * 14;
        if (elapsed < delay) continue;
        const p = easeOutCubic((elapsed - delay) / 640);
        const a = easeOutCubic((elapsed - delay) / 90) * 0.9 * guideFade;
        it.el.setAttribute("style", `opacity:${a.toFixed(3)};stroke-dashoffset:${(1 - p).toFixed(4)}`);
        if (guideFade <= 0.001) it.settled = true;
      }
    }
    for (let i = 0; i < outlinePaths.length; i++) {
      const it = outlinePaths[i];
      if (it.settled) continue;
      const delay = Math.min(56, i * 26);
      if (elapsed < delay) continue;
      const p = easeInOut((elapsed - delay) / (DRAW_END - delay));
      const a = easeOutCubic((elapsed - delay) / 85);
      it.el.setAttribute("style", `opacity:${a.toFixed(3)};stroke-dashoffset:${(1 - p).toFixed(4)}`);
      if (p >= 0.999 && a >= 0.999) it.settled = true;
    }
    for (const w of words) {
      const arriveEnd = w.delay + 540;
      let tx;
      if (elapsed <= arriveEnd) tx = w.startX * (1 - easeOutQuart((elapsed - w.delay) / 540));
      else if (elapsed <= HANDOFF_AT) tx = w.driftX * clamp01((elapsed - arriveEnd) / Math.max(1, HANDOFF_AT - arriveEnd));
      else tx = w.driftX + (w.exitX - w.driftX) * easeInCubic((elapsed - HANDOFF_AT) / 560);
      w.el.style.transform = `translate3d(${tx.toFixed(2)}px,0,0)`;
    }

    const ext = easeOutCubic((elapsed - EXT_AT) / EXT_DUR);
    baseGroup.setAttribute("style", `opacity:${(ext * 0.92).toFixed(3)};transform:translate3d(${(EDX * ext).toFixed(2)}px,${(EDY * ext).toFixed(2)}px,0)`);
    edgesGroup.setAttribute("style", `opacity:${(ext * 0.82).toFixed(3)};stroke-dashoffset:${(1 - ext).toFixed(4)}`);

    const stageOut = easeOutCubic((elapsed - (HANDOFF_AT - 30)) / 340);
    stage.style.transform = `translate3d(-50%, ${(-50 - stageOut * 12).toFixed(2)}%, 0) scale(${(1 + ext * 0.032 - stageOut * 0.085).toFixed(4)})`;
    stage.style.opacity = (1 - stageOut).toFixed(3);

    const appear = easeOutCubic((elapsed - EXT_AT) / 260);
    const moveP = easeMove((elapsed - HANDOFF_AT) / MOVE_DUR);
    const colorP = easeInOut((elapsed - HANDOFF_AT) / MOVE_DUR);
    floatTitle.style.opacity = appear.toFixed(3);
    floatTitle.style.transform = `translate3d(0,${(titleDeltaY * (1 - moveP)).toFixed(2)}px,0)`;
    const titleRgb = dark
      ? `rgb(${lerpU8(245, 255, colorP)},${lerpU8(247, 255, colorP)},${lerpU8(250, 255, colorP)})`
      : `rgb(${lerpU8(245, 0, colorP)},${lerpU8(247, 0, colorP)},${lerpU8(250, 0, colorP)})`;
    floatTitle.style.color = titleRgb;
    if (floatTitlePrefix) floatTitlePrefix.style.color = titleRgb;

    floatLead.style.opacity = appear.toFixed(3);
    floatLead.style.transform = `translate3d(0,${(leadDeltaY * (1 - moveP)).toFixed(2)}px,0)`;
    floatLead.style.color = dark
      ? `rgb(${lerpU8(216, 163, colorP)},${lerpU8(220, 163, colorP)},${lerpU8(228, 163, colorP)})`
      : `rgb(${lerpU8(216, 82, colorP)},${lerpU8(220, 82, colorP)},${lerpU8(228, 82, colorP)})`;

    backdrop.style.backgroundColor = dark
      ? `rgb(${lerpU8(23, 0, colorP)},${lerpU8(23, 0, colorP)},${lerpU8(23, 0, colorP)})`
      : `rgb(${lerpU8(23, 255, colorP)},${lerpU8(23, 255, colorP)},${lerpU8(23, 255, colorP)})`;

    if (elapsed >= HANDOFF_AT + 540) clearBar();
    else {
      const bp = easeOutCubic((elapsed - HANDOFF_AT) / 540);
      if (topbar) { topbar.style.opacity = bp.toFixed(3); topbar.style.transform = `translate3d(0,${(-(topbarH + 16) * (1 - bp)).toFixed(2)}px,0)`; topbar.style.pointerEvents = "none"; }
      if (guideBot) guideBot.style.opacity = bp.toFixed(3);
    }

    if (elapsed >= HANDOFF_END) {
      if (!settled) {
        settled = true;
        flag(hero, "data-kui-intro-playing", false);
        flag(hero, "data-kui-intro-settled", true);
        flag(document.body, "data-kui-intro-active", false);
        document.dispatchEvent(new Event("kui:intro-done"));
      }
      curtain.style.opacity = (1 - easeInOut((elapsed - HANDOFF_END) / REVEAL_DUR)).toFixed(3);
    }
    requestAnimationFrame(tick);
  }

  window.addEventListener("scroll", () => { if ((window.scrollY || 0) > 24) finish(); }, { passive: true });
  window.addEventListener("resize", finish);
  document.addEventListener("keydown", (e) => { if (e.key === "Escape" || e.key === "Tab") finish(); });
  reducedMq?.addEventListener?.("change", () => { if (reducedMq.matches) finish(); });
  setTimeout(finish, TOTAL + 320);
  tick(performance.now());
  requestAnimationFrame(tick);
  return true;
}
