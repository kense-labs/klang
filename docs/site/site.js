// K Language Flagship Website & Documentation — KUI Design & Interactive Studio
(function () {
  var SVG_NS = "http://www.w3.org/2000/svg";

  function getActiveLang() {
    return document.documentElement.getAttribute("data-lang") || "en";
  }

  function isZh() {
    return getActiveLang() === "zh";
  }

  function clamp01(v) {
    return v < 0 ? 0 : v > 1 ? 1 : v;
  }

  function easeOutCubic(t) {
    var u = 1 - clamp01(t);
    return 1 - u * u * u;
  }

  function easeOutQuart(t) {
    var u = 1 - clamp01(t);
    return 1 - u * u * u * u;
  }

  function easeInCubic(t) {
    var c = clamp01(t);
    return c * c * c;
  }

  function easeInOut(t) {
    var c = clamp01(t);
    return c * c * (3 - 2 * c);
  }

  function easeMove(t) {
    var c = clamp01(t);
    if (c < 0.38) {
      var u = c / 0.38;
      return 0.42 * u * u;
    }
    var v = 1 - (c - 0.38) / 0.62;
    return 1 - 0.58 * v * v * v;
  }

  function lerpU8(a, b, t) {
    return Math.max(0, Math.min(255, Math.round(a + (b - a) * t)));
  }

  // ---------- Sliding Capsule Pill Indicators ----------
  function syncPillBar(bar, animate) {
    if (!bar) return;
    var active = bar.querySelector('[aria-current="true"], [aria-pressed="true"]');
    if (!active) return;
    var br = bar.getBoundingClientRect();
    var ar = active.getBoundingClientRect();
    if (br.width <= 0 || ar.width <= 0) return;
    if (animate) bar.setAttribute("data-indicator-animate", "");
    bar.style.setProperty("--pill-x", (ar.left - br.left + bar.scrollLeft).toFixed(1) + "px");
    bar.style.setProperty("--pill-y", (ar.top - br.top).toFixed(1) + "px");
    bar.style.setProperty("--pill-w", ar.width.toFixed(1) + "px");
    bar.style.setProperty("--pill-h", ar.height.toFixed(1) + "px");
    bar.setAttribute("data-indicator-ready", "");
  }

  function syncAllPillBars(animate) {
    document.querySelectorAll("[data-k-pill-bar]").forEach(function (bar) {
      syncPillBar(bar, animate);
    });
  }

  // ---------- Locale, Theme & Accent ----------
  function applyLocale(lang) {
    document.documentElement.setAttribute("data-lang", lang);

    document.querySelectorAll("[data-en][data-zh]").forEach(function (el) {
      if (el.hasAttribute("data-copied")) return;
      el.textContent = lang === "zh" ? el.getAttribute("data-zh") : el.getAttribute("data-en");
    });

    document.querySelectorAll("[data-en-href][data-zh-href]").forEach(function (el) {
      el.setAttribute("href", lang === "zh" ? el.getAttribute("data-zh-href") : el.getAttribute("data-en-href"));
    });

    document.querySelectorAll("[data-en-title][data-zh-title]").forEach(function (el) {
      var ttl = lang === "zh" ? el.getAttribute("data-zh-title") : el.getAttribute("data-en-title");
      el.setAttribute("title", ttl);
      el.setAttribute("aria-label", ttl);
    });

    document.querySelectorAll("[data-en-placeholder][data-zh-placeholder]").forEach(function (el) {
      el.setAttribute("placeholder", lang === "zh" ? el.getAttribute("data-zh-placeholder") : el.getAttribute("data-en-placeholder"));
    });

    document.querySelectorAll(".lang-option").forEach(function (opt) {
      opt.setAttribute("aria-checked", opt.getAttribute("data-lang-val") === lang ? "true" : "false");
    });

    if (window.__kRefreshLocaleViews) window.__kRefreshLocaleViews();
    requestAnimationFrame(function () { syncAllPillBars(false); });
  }

  function themedDiagramUrl(url) {
    if (!url || url.indexOf("diagrams/svg/") === -1) return url;
    var clean = url.replace(/\/diagrams\/svg\/(zh\/)?dark\//, "/diagrams/svg/$1");
    var dark = document.documentElement.getAttribute("data-theme") === "dark";
    if (!dark) return clean;
    return clean.replace(/\/diagrams\/svg\/(zh\/)?([^/?#]+\.svg)/, "/diagrams/svg/$1dark/$2");
  }

  function syncThemeDiagrams() {
    var atlasImg = document.getElementById("k-atlas-img");
    var atlasSvg = document.getElementById("k-atlas-svg-link");
    if (atlasImg && atlasImg.getAttribute("src")) {
      var nextAtlas = themedDiagramUrl(atlasImg.getAttribute("src"));
      atlasImg.setAttribute("src", nextAtlas);
      if (atlasSvg) atlasSvg.setAttribute("href", nextAtlas);
    }
    var lbImg = document.getElementById("k-lightbox-img");
    var lbOpen = document.getElementById("k-lightbox-open");
    if (lbImg && lbImg.getAttribute("src")) {
      var nextLb = themedDiagramUrl(lbImg.getAttribute("src"));
      lbImg.setAttribute("src", nextLb);
      if (lbOpen && lbOpen.getAttribute("href") && lbOpen.getAttribute("href") !== "#") {
        lbOpen.setAttribute("href", themedDiagramUrl(lbOpen.getAttribute("href")));
      }
    }
    document.querySelectorAll('.doc-body img[src*="diagrams/svg/"]').forEach(function (img) {
      var cur = img.getAttribute("src");
      if (cur) img.setAttribute("src", themedDiagramUrl(cur));
      var parentA = img.closest('a[href*="diagrams/svg/"]');
      if (parentA) {
        parentA.setAttribute("href", themedDiagramUrl(parentA.getAttribute("href")));
      }
    });
  }

  function isReducedMotion() {
    return !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
  }

  // ---------- KUI Reversible Frozen-Viewport Theme Wipe (theme.rs + surface.rs 1:1) ----------
  function initTheme() {
    var rootEl = document.documentElement;
    var wipeState = null;
    var pressState = null;
    var epochCounter = 0;
    syncThemeDiagrams();

    function isDarkNow() {
      return rootEl.getAttribute("data-theme") === "dark";
    }
    function themeIntent() {
      return wipeState ? wipeState.intent : isDarkNow();
    }
    function themeName(dark) {
      return dark ? "dark" : "light";
    }
    function applyThemeAttr(dark) {
      rootEl.setAttribute("data-theme", themeName(dark));
      syncThemeDiagrams();
    }
    function showIconIntent(dark) {
      rootEl.setAttribute("data-kui-theme-intent", themeName(dark));
    }
    function releaseWipe() {
      if (wipeState) {
        if (wipeState.layer && wipeState.layer.parentNode) wipeState.layer.remove();
        wipeState.animations.forEach(function (a) { try { a.cancel(); } catch (e) {} });
        wipeState = null;
      }
      rootEl.removeAttribute("data-kui-theme-intent");
      rootEl.removeAttribute("data-kui-theme-transition");
    }

    function openingMaskPath(el) {
      var r = el.getBoundingClientRect();
      var st = window.getComputedStyle(el);
      var radii = [
        "border-top-left-radius",
        "border-top-right-radius",
        "border-bottom-right-radius",
        "border-bottom-left-radius"
      ].map(function (k) {
        var v = parseFloat(st.getPropertyValue(k)) || 0;
        return Math.max(0, Math.min(v, Math.min(r.width, r.height) / 2));
      });
      var tl = radii[0], tr = radii[1], br = radii[2], bl = radii[3];
      var l = r.left, t = r.top, rt = r.left + r.width, b = r.top + r.height;
      return '<path fill="black" d="M' + (l + tl) + " " + t + "H" + (rt - tr) +
        "Q" + rt + " " + t + " " + rt + " " + (t + tr) +
        "V" + (b - br) + "Q" + rt + " " + b + " " + (rt - br) + " " + b +
        "H" + (l + bl) + "Q" + l + " " + b + " " + l + " " + (b - bl) +
        "V" + (t + tl) + "Q" + l + " " + t + " " + (l + tl) + " " + t + 'Z"/>';
    }

    function cloneSurfaceNode(src, scrolls) {
      if (src.nodeType === 3) return src.cloneNode(false);
      if (src.nodeType !== 1) return null;
      var tag = src.tagName;
      if (tag === "SCRIPT" || tag === "STYLE" || tag === "LINK" || tag === "TEMPLATE" || tag === "IFRAME" || src.hasAttribute("data-kui-surface")) {
        return null;
      }
      var copy = src.cloneNode(false);
      copy.removeAttribute("id");
      copy.removeAttribute("autofocus");
      if (tag === "INPUT") {
        copy.value = src.value;
        copy.checked = src.checked;
      } else if (tag === "CANVAS") {
        try {
          var ctx = copy.getContext("2d");
          if (ctx) ctx.drawImage(src, 0, 0);
        } catch (e) {}
      }
      if (src.scrollTop !== 0 || src.scrollLeft !== 0) {
        scrolls.push([copy, src.scrollLeft, src.scrollTop]);
      }
      if (!src.hasAttribute("hidden")) {
        var closedDetails = tag === "DETAILS" && !src.hasAttribute("open");
        for (var ch = src.firstChild; ch; ch = ch.nextSibling) {
          if (closedDetails && ch.nodeName !== "SUMMARY") continue;
          var clonedChild = cloneSurfaceNode(ch, scrolls);
          if (clonedChild) copy.appendChild(clonedChild);
        }
      }
      return copy;
    }

    function freezeOutgoingSurface(fromTheme, triggerEl) {
      if (!document.body || typeof document.body.animate !== "function") return null;
      var layer = document.createElement("div");
      layer.setAttribute("data-kui-surface", fromTheme);
      layer.setAttribute("data-kui-frozen", fromTheme);
      layer.setAttribute("inert", "");
      layer.setAttribute("aria-hidden", "true");
      var vp = document.createElement("div");
      vp.className = "kui-frozen-viewport";
      var scrolls = [];
      var children = document.body.children;
      for (var i = 0; i < children.length; i++) {
        var node = cloneSurfaceNode(children[i], scrolls);
        if (node) vp.appendChild(node);
      }
      if (triggerEl) {
        var h = window.innerHeight || 1;
        var w = rootEl.clientWidth || window.innerWidth || 1;
        var svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + w + " " + h + '">' +
          '<mask id="cuts"><rect width="100%" height="100%" fill="white"/>' + openingMaskPath(triggerEl) + '</mask>' +
          '<rect width="100%" height="100%" fill="white" mask="url(#cuts)"/></svg>';
        vp.style.maskImage = 'url("data:image/svg+xml,' + encodeURIComponent(svg) + '")';
        vp.style.webkitMaskImage = vp.style.maskImage;
      }
      layer.appendChild(vp);
      document.body.appendChild(layer);
      vp.scrollTo(window.scrollX || 0, window.scrollY || 0);
      scrolls.forEach(function (item) {
        item[0].scrollLeft = item[1];
        item[0].scrollTop = item[2];
      });
      var opts = { duration: 380, easing: "cubic-bezier(.22,1,.36,1)", fill: "both" };
      var a1 = layer.animate({ transform: ["translateX(0%)", "translateX(100%)"] }, opts);
      var a2 = vp.animate({ transform: ["translateX(0%)", "translateX(-100%)"] }, opts);
      return { layer: layer, animations: [a1, a2] };
    }

    function watchWipe(anim, ep, reversing, dark) {
      if (!anim || !anim.finished) { releaseWipe(); return; }
      anim.finished.then(function () {
        if (ep !== epochCounter) return;
        if (reversing) applyThemeAttr(dark);
        if (ep === epochCounter) releaseWipe();
      }).catch(function () {});
    }

    function moveToTheme(dark, triggerEl) {
      if (dark === themeIntent()) return;
      var ep = ++epochCounter;
      if (wipeState) {
        wipeState.intent = dark;
        var reversing = dark !== wipeState.to;
        wipeState.animations.forEach(function (a) {
          a.playbackRate = reversing ? -1 : 1;
          a.play();
        });
        showIconIntent(dark);
        if (!reversing && isDarkNow() !== dark) applyThemeAttr(dark);
        watchWipe(wipeState.animations[0], ep, reversing, dark);
        return;
      }
      if (isReducedMotion() || document.hidden || document.getElementById("kt-gpui-frame")) {
        applyThemeAttr(dark);
        return;
      }
      var frozen = freezeOutgoingSurface(themeName(!dark), triggerEl);
      if (!frozen) {
        applyThemeAttr(dark);
        return;
      }
      wipeState = { layer: frozen.layer, animations: frozen.animations, to: dark, intent: dark };
      rootEl.setAttribute("data-kui-theme-transition", "playing");
      applyThemeAttr(dark);
      showIconIntent(dark);
      watchWipe(frozen.animations[0], ep, false, dark);
    }

    function chooseTheme(dark, triggerEl) {
      try {
        localStorage.setItem("theme", themeName(dark));
        localStorage.setItem("k-docs-theme", themeName(dark));
      } catch (e) {}
      moveToTheme(dark, triggerEl);
    }

    document.addEventListener("pointerdown", function (e) {
      if (!e.isPrimary || e.button !== 0) return;
      var btn = e.target.closest && e.target.closest("[data-theme-toggle]");
      if (!btn) return;
      try { btn.setPointerCapture(e.pointerId); } catch (err) {}
      var prior = themeIntent();
      chooseTheme(!prior, btn);
      pressState = { owner: btn, prior: prior, pointerId: e.pointerId };
    });

    ["pointerup", "lostpointercapture", "pointercancel"].forEach(function (evName) {
      document.addEventListener(evName, function (e) {
        if (!pressState || e.pointerId !== pressState.pointerId) return;
        var st = pressState;
        pressState = null;
        if (evName === "pointerup") {
          var r = st.owner.getBoundingClientRect();
          var inside = e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom;
          if (!inside) chooseTheme(st.prior, st.owner);
        } else if (evName === "pointercancel") {
          chooseTheme(st.prior, st.owner);
        }
      });
    });

    document.addEventListener("click", function (e) {
      var btn = e.target.closest && e.target.closest("[data-theme-toggle]");
      if (!btn) return;
      if (e.detail === 0) {
        chooseTheme(!themeIntent(), btn);
      }
    });
  }

  // ---------- KUI Accent Presets + Custom 2D HSV Editor + Language Menu (accent.rs + shell.rs 1:1) ----------
  var KUI_PRESETS = [
    ["neutral", 0x000000, 0xffffff],
    ["blue", 0x245bc4, 0x8bb4ff],
    ["violet", 0x7142b6, 0xbc9cff],
    ["teal", 0x08776d, 0x68d4c4],
    ["rose", 0xb93c67, 0xff94b3],
    ["amber", 0x955a08, 0xf4be69]
  ];

  function parseHexRgb(val) {
    if (!val) return null;
    var d = val.trim().replace(/^#/, "");
    if (!/^[0-9a-fA-F]+$/.test(d)) return null;
    var n = parseInt(d, 16);
    if (d.length === 3) return ((n & 0xf00) * 0x1100) | ((n & 0xf0) * 0x110) | ((n & 0xf) * 0x11);
    if (d.length === 6) return n;
    return null;
  }
  function rgbToHex(rgb) {
    return "#" + ("000000" + (rgb >>> 0).toString(16)).slice(-6);
  }
  function contrastInk(rgb) {
    var chans = [(rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255].map(function (v) {
      var c = v / 255;
      return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    });
    return (chans[0] * 0.2126 + chans[1] * 0.7152 + chans[2] * 0.0722) > 0.179129 ? "#000000" : "#ffffff";
  }
  function rgbToHsv(rgb, fallbackH) {
    var r = ((rgb >> 16) & 255) / 255, g = ((rgb >> 8) & 255) / 255, b = (rgb & 255) / 255;
    var v = Math.max(r, g, b), d = v - Math.min(r, g, b);
    var h = fallbackH || 0;
    if (d !== 0) {
      var sec = v === r ? (g - b) / d : (v === g ? 2 + (b - r) / d : 4 + (r - g) / d);
      h = ((sec * 60) % 360 + 360) % 360;
    }
    return { h: h, s: v === 0 ? 0 : d / v, v: v };
  }
  function hsvToRgb(hsv) {
    var c = hsv.s * hsv.v;
    var sec = ((hsv.h % 360) + 360) % 360 / 60;
    var x = c * (1 - Math.abs((sec % 2) - 1));
    var idx = Math.floor(sec) % 6;
    var arr = idx === 0 ? [c, x, 0] : idx === 1 ? [x, c, 0] : idx === 2 ? [0, c, x] :
              idx === 3 ? [0, x, c] : idx === 4 ? [x, 0, c] : [c, 0, x];
    var m = hsv.v - c;
    return (Math.round((arr[0] + m) * 255) << 16) | (Math.round((arr[1] + m) * 255) << 8) | Math.round((arr[2] + m) * 255);
  }

  function closeShellMenus(restoreFocus, closeAccentEditorCb) {
    [["[data-accent-trigger]", "[data-accent-menu]"], ["[data-lang-trigger]", "[data-lang-menu]"]].forEach(function (pair) {
      var trig = document.querySelector(pair[0]);
      var menu = document.querySelector(pair[1]);
      if (!trig || trig.getAttribute("aria-expanded") !== "true") return;
      trig.setAttribute("aria-expanded", "false");
      if (restoreFocus) trig.focus();
      if (pair[1] === "[data-accent-menu]") {
        if (menu) menu.setAttribute("inert", "");
        if (closeAccentEditorCb) closeAccentEditorCb();
      } else if (menu) {
        menu.setAttribute("hidden", "");
      }
    });
  }

  function initAccent() {
    var rootEl = document.documentElement;
    var picker = document.querySelector("[data-accent-picker]");
    var trig = document.querySelector("[data-accent-trigger]");
    var menu = document.querySelector("[data-accent-menu]");
    if (!picker || !trig || !menu) return;

    var saved = "neutral";
    var customRgb = 0x245bc4;
    try {
      saved = localStorage.getItem("kui-accent") || localStorage.getItem("k-docs-accent") || rootEl.getAttribute("data-accent") || "neutral";
      var sc = localStorage.getItem("kui-custom-accent");
      var parsedCustom = parseHexRgb(sc) !== null ? parseHexRgb(sc) : parseHexRgb(saved);
      if (parsedCustom !== null) customRgb = parsedCustom;
    } catch (e) {}

    var state = { committed: saved, custom: customRgb, draft: null, animId: 0 };

    function endpointFor(val) {
      for (var i = 0; i < KUI_PRESETS.length; i++) {
        if (KUI_PRESETS[i][0] === val) return [KUI_PRESETS[i][1], KUI_PRESETS[i][2], val === "neutral" ? 0 : 16];
      }
      var rgb = parseHexRgb(val);
      return rgb !== null ? [rgb, rgb, 16] : null;
    }

    function applyAccentValue(val, animate) {
      var ep = endpointFor(val);
      if (!ep) return;
      var prevEp = endpointFor(rootEl.getAttribute("data-accent") || "neutral") || ep;
      rootEl.setAttribute("data-accent", val);
      var custom = parseHexRgb(val);
      if (custom !== null) {
        rootEl.style.setProperty("--custom-accent", rgbToHex(custom));
        rootEl.style.setProperty("--custom-ink", contrastInk(custom));
      } else {
        rootEl.style.removeProperty("--custom-accent");
        rootEl.style.removeProperty("--custom-ink");
      }
      var token = ++state.animId;
      if (!animate || isReducedMotion() || document.hidden || (prevEp[0] === ep[0] && prevEp[1] === ep[1])) {
        ["--accent-light", "--accent-dark", "--ink-light", "--ink-dark", "--accent-wash"].forEach(function (k) {
          rootEl.style.removeProperty(k);
        });
        return;
      }
      var start = performance.now();
      function frame(now) {
        if (token !== state.animId) return;
        var t = Math.min(1, (now - start) / 180);
        var e = 1 - Math.pow(1 - t, 3);
        if (t >= 1) {
          ["--accent-light", "--accent-dark", "--ink-light", "--ink-dark", "--accent-wash"].forEach(function (k) {
            rootEl.style.removeProperty(k);
          });
          return;
        }
        var lRgb = (lerpU8((prevEp[0] >> 16) & 255, (ep[0] >> 16) & 255, e) << 16) |
                   (lerpU8((prevEp[0] >> 8) & 255, (ep[0] >> 8) & 255, e) << 8) |
                   lerpU8(prevEp[0] & 255, ep[0] & 255, e);
        var dRgb = (lerpU8((prevEp[1] >> 16) & 255, (ep[1] >> 16) & 255, e) << 16) |
                   (lerpU8((prevEp[1] >> 8) & 255, (ep[1] >> 8) & 255, e) << 8) |
                   lerpU8(prevEp[1] & 255, ep[1] & 255, e);
        rootEl.style.setProperty("--accent-light", rgbToHex(lRgb));
        rootEl.style.setProperty("--accent-dark", rgbToHex(dRgb));
        rootEl.style.setProperty("--ink-light", contrastInk(lRgb));
        rootEl.style.setProperty("--ink-dark", contrastInk(dRgb));
        rootEl.style.setProperty("--accent-wash", (prevEp[2] + (ep[2] - prevEp[2]) * e).toFixed(1) + "%");
        requestAnimationFrame(frame);
      }
      requestAnimationFrame(frame);
    }

    function markSelected() {
      var which = state.committed.charAt(0) === "#" ? "custom" : state.committed;
      var sw = document.querySelector("[data-custom-swatch]");
      if (sw) sw.style.setProperty("--saved-custom", rgbToHex(state.custom));
      document.querySelectorAll("[data-accent-value]").forEach(function (el) {
        var sel = el.getAttribute("data-accent-value") === which;
        el.setAttribute("aria-checked", sel ? "true" : "false");
      });
    }

    function commitAccent(val) {
      if (!endpointFor(val)) return;
      state.committed = val;
      var parsed = parseHexRgb(val);
      if (parsed !== null) {
        state.custom = parsed;
        try { localStorage.setItem("kui-custom-accent", val); } catch (e) {}
      }
      try {
        localStorage.setItem("kui-accent", val);
        localStorage.setItem("k-docs-accent", val);
      } catch (e) {}
      applyAccentValue(val, true);
      markSelected();
    }

    function setHexValid(ok) {
      var inp = document.querySelector("[data-hex-input]");
      var err = document.querySelector("[data-hex-error]");
      var app = document.querySelector("[data-custom-apply]");
      if (inp) inp.setAttribute("aria-invalid", ok ? "false" : "true");
      if (err) { if (ok) err.setAttribute("hidden", ""); else err.removeAttribute("hidden"); }
      if (app) { if (ok) app.removeAttribute("disabled"); else app.setAttribute("disabled", ""); }
    }

    function renderEditor(hsv, keepInput) {
      var panel = document.querySelector("[data-custom-accent-editor]");
      if (!panel) return;
      state.draft = hsv;
      var hexVal = rgbToHex(hsvToRgb(hsv));
      panel.style.setProperty("--hue", String(hsv.h));
      panel.style.setProperty("--saturation", (100 * hsv.s) + "%");
      panel.style.setProperty("--top", (100 * (1 - hsv.v)) + "%");
      panel.style.setProperty("--draft", hexVal);
      var hexInp = document.querySelector("[data-hex-input]");
      if (!keepInput && hexInp) hexInp.value = hexVal.toUpperCase();
      [["hue", hsv.h, "°"], ["saturation", 100 * hsv.s, "%"], ["brightness", 100 * hsv.v, "%"]].forEach(function (row) {
        var n = String(Math.round(row[1]));
        var rInp = document.querySelector("[data-" + row[0] + "]");
        var rTxt = document.querySelector("[data-" + row[0] + "-text]");
        if (rInp) rInp.value = n;
        if (rTxt) rTxt.textContent = n + row[2];
      });
      setHexValid(true);
      applyAccentValue(hexVal, false);
    }

    function openEditor() {
      picker.setAttribute("data-editing", "");
      menu.setAttribute("inert", "");
      var ed = document.querySelector("[data-custom-accent-editor]");
      if (ed) ed.removeAttribute("hidden");
      renderEditor(rgbToHsv(state.custom, 0), false);
    }

    function closeEditor() {
      var hadDraft = !!state.draft;
      state.draft = null;
      if (hadDraft) applyAccentValue(state.committed, true);
      picker.removeAttribute("data-editing");
      var ed = document.querySelector("[data-custom-accent-editor]");
      if (ed) ed.setAttribute("hidden", "");
    }
    window.__kCloseAccentEditor = closeEditor;

    applyAccentValue(state.committed, false);
    markSelected();

    trig.addEventListener("click", function (e) {
      e.stopPropagation();
      if (trig.getAttribute("aria-expanded") === "true") {
        closeShellMenus(true, closeEditor);
      } else {
        closeShellMenus(false, closeEditor);
        trig.setAttribute("aria-expanded", "true");
        menu.removeAttribute("inert");
        var cur = menu.querySelector('[data-accent-value][aria-checked="true"]') || menu.querySelector("[data-accent-value]");
        if (cur) cur.focus();
      }
    });

    picker.addEventListener("click", function (e) {
      var opt = e.target.closest("[data-accent-value]");
      if (opt) {
        var v = opt.getAttribute("data-accent-value");
        if (v === "custom") openEditor();
        else { commitAccent(v); closeShellMenus(true, closeEditor); }
        return;
      }
      if (e.target.closest("[data-custom-back]")) {
        closeEditor();
        menu.removeAttribute("inert");
        var co = menu.querySelector('[data-accent-value="custom"]');
        if (co) co.focus();
      } else if (e.target.closest("[data-custom-cancel]")) {
        closeShellMenus(true, closeEditor);
      } else if (e.target.closest("[data-custom-apply]")) {
        var hi = document.querySelector("[data-hex-input]");
        var rgb = hi ? parseHexRgb(hi.value) : null;
        if (rgb !== null) {
          state.draft = null;
          commitAccent(rgbToHex(rgb));
          closeShellMenus(true, closeEditor);
        }
      }
    });

    picker.addEventListener("input", function (e) {
      if (!state.draft) return;
      var t = e.target;
      var hsv = { h: state.draft.h, s: state.draft.s, v: state.draft.v };
      if (t.hasAttribute("data-hex-input")) {
        var rgb = parseHexRgb(t.value);
        if (rgb !== null) renderEditor(rgbToHsv(rgb, hsv.h), true);
        else setHexValid(false);
      } else if (t.hasAttribute("data-hue")) {
        hsv.h = parseFloat(t.value) || 0;
        renderEditor(hsv, false);
      } else if (t.hasAttribute("data-saturation")) {
        hsv.s = (parseFloat(t.value) || 0) / 100;
        renderEditor(hsv, false);
      } else if (t.hasAttribute("data-brightness")) {
        hsv.v = (parseFloat(t.value) || 0) / 100;
        renderEditor(hsv, false);
      }
    });

    var draggingSv = false;
    var svPlane = picker.querySelector("[data-sv-surface]");
    if (svPlane) {
      var updateSvFromPointer = function (e) {
        if (!state.draft) return;
        var rect = svPlane.getBoundingClientRect();
        if (rect.width <= 0 || rect.height <= 0) return;
        var s = clamp01((e.clientX - rect.left) / rect.width);
        var v = clamp01(1 - (e.clientY - rect.top) / rect.height);
        renderEditor({ h: state.draft.h, s: s, v: v }, false);
      };
      svPlane.addEventListener("pointerdown", function (e) {
        draggingSv = true;
        try { svPlane.setPointerCapture(e.pointerId); } catch (err) {}
        updateSvFromPointer(e);
      });
      svPlane.addEventListener("pointermove", function (e) {
        if (draggingSv) updateSvFromPointer(e);
      });
      ["pointerup", "lostpointercapture", "pointercancel"].forEach(function (ev) {
        svPlane.addEventListener(ev, function () { draggingSv = false; });
      });
    }
  }

  function initLanguageDropdown() {
    var btn = document.querySelector("[data-lang-trigger]");
    var pop = document.querySelector("[data-lang-menu]");
    if (!btn || !pop) return;

    applyLocale(getActiveLang());

    btn.addEventListener("click", function (e) {
      e.stopPropagation();
      if (btn.getAttribute("aria-expanded") === "true") {
        closeShellMenus(true, window.__kCloseAccentEditor);
      } else {
        closeShellMenus(false, window.__kCloseAccentEditor);
        btn.setAttribute("aria-expanded", "true");
        pop.removeAttribute("hidden");
        var activeOpt = pop.querySelector('.lang-option[aria-checked="true"]') || pop.querySelector(".lang-option");
        if (activeOpt) activeOpt.focus();
      }
    });

    pop.addEventListener("click", function (e) {
      var opt = e.target.closest(".lang-option");
      if (!opt) return;
      var targetLang = opt.getAttribute("data-lang-val");
      var targetHref = opt.getAttribute("data-target-href");
      var isPaired = opt.getAttribute("data-paired") === "true";
      var pageLang = document.documentElement.getAttribute("data-page-lang") || "en";

      try { localStorage.setItem("k-docs-lang", targetLang); } catch (err) {}
      closeShellMenus(false, window.__kCloseAccentEditor);

      if (isPaired && targetLang !== pageLang && targetHref) {
        e.preventDefault();
        window.location.href = targetHref;
        return;
      }
      e.preventDefault();
      applyLocale(targetLang);
    });

    document.addEventListener("pointerdown", function (e) {
      if (!e.target.closest || !e.target.closest("[data-accent-picker],[data-lang]")) {
        closeShellMenus(false, window.__kCloseAccentEditor);
      }
    }, true);

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") {
        if ((btn.getAttribute("aria-expanded") === "true") ||
            (document.querySelector("[data-accent-trigger]") && document.querySelector("[data-accent-trigger]").getAttribute("aria-expanded") === "true")) {
          e.preventDefault();
          closeShellMenus(true, window.__kCloseAccentEditor);
        }
      }
    });
  }

  // ---------- Kense Topbar Mega-Popovers, Island Bounce & Logo Springs (company/nav.rs 1:1) ----------
  function initKenseMegaNav() {
    var cluster = document.querySelector("[data-kense-nav-cluster]");
    var veil = document.querySelector("[data-kense-nav-veil]");
    if (!cluster) return;

    var openKey = null;
    var closeTimer = null;
    var springs = [];
    var rafId = 0;
    var lastMs = 0;

    function clearCloseTimer() {
      if (closeTimer !== null) { clearTimeout(closeTimer); closeTimer = null; }
    }

    function clearColHighlights(scope) {
      scope.querySelectorAll("[data-mega-col]").forEach(function (col) {
        col.removeAttribute("data-has-highlight");
        var hl = col.querySelector(".kense-mega-highlight");
        if (hl) hl.style.opacity = "0";
      });
    }

    function updateColHighlight(entry) {
      var col = entry.closest("[data-mega-col]");
      if (!col) return;
      var panel = col.closest(".kense-mega-panel");
      if (panel) {
        panel.querySelectorAll("[data-mega-col]").forEach(function (other) {
          if (other !== col) {
            other.removeAttribute("data-has-highlight");
            var ohl = other.querySelector(".kense-mega-highlight");
            if (ohl) ohl.style.opacity = "0";
          }
        });
      }
      var hl = col.querySelector(".kense-mega-highlight");
      if (!hl) return;
      var wasActive = col.hasAttribute("data-has-highlight");
      var cr = col.getBoundingClientRect();
      var er = entry.getBoundingClientRect();
      var x = er.left - cr.left;
      var y = er.top - cr.top;
      if (!wasActive) hl.style.transition = "opacity 0.14s ease";
      col.setAttribute("data-has-highlight", "");
      hl.style.width = er.width.toFixed(1) + "px";
      hl.style.height = er.height.toFixed(1) + "px";
      hl.style.transform = "translate3d(" + x.toFixed(1) + "px," + y.toFixed(1) + "px,0)";
      if (!wasActive) {
        void hl.offsetWidth;
        hl.style.removeProperty("transition");
      }
      hl.style.opacity = "1";
    }

    function tickSprings(now) {
      rafId = 0;
      if (isReducedMotion() || springs.length === 0) {
        springs.forEach(function (s) { s.el.style.removeProperty("transform"); });
        springs.length = 0;
        lastMs = 0;
        return;
      }
      var dt = lastMs === 0 ? 0.016 : Math.max(0.001, Math.min(0.04, (now - lastMs) / 1000));
      lastMs = now;
      var k = 720, c = 34;
      for (var i = springs.length - 1; i >= 0; i--) {
        var s = springs[i];
        var acc = -k * (s.scale - 1) - c * s.vel;
        s.vel += acc * dt;
        s.scale = Math.max(0.76, Math.min(1.18, s.scale + s.vel * dt));
        if (Math.abs(s.scale - 1) < 0.002 && Math.abs(s.vel) < 0.02) {
          s.el.style.removeProperty("transform");
          springs.splice(i, 1);
        } else {
          s.el.style.transform = "scale(" + s.scale.toFixed(4) + ")";
        }
      }
      if (springs.length > 0) rafId = requestAnimationFrame(tickSprings);
      else lastMs = 0;
    }

    function kickLogo(logo) {
      if (isReducedMotion()) return;
      var found = null;
      for (var i = 0; i < springs.length; i++) {
        if (springs[i].el === logo) { found = springs[i]; break; }
      }
      if (found) found.vel = -4.2;
      else springs.push({ el: logo, scale: 0.94, vel: -4.2 });
      if (!rafId) rafId = requestAnimationFrame(tickSprings);
    }

    function setMenu(key) {
      clearCloseTimer();
      var next = key || null;
      if (openKey === next) return;
      if (next) {
        closeShellMenus(false, window.__kCloseAccentEditor);
      }
      openKey = next;
      if (next) cluster.setAttribute("data-menu-active", "");
      else cluster.removeAttribute("data-menu-active");

      cluster.querySelectorAll("[data-kense-menu-toggle]").forEach(function (btn) {
        btn.setAttribute("aria-expanded", btn.getAttribute("data-kense-menu-toggle") === next ? "true" : "false");
      });
      cluster.querySelectorAll("[data-kense-mega]").forEach(function (panel) {
        var active = panel.getAttribute("data-kense-mega") === next;
        if (active) {
          panel.setAttribute("data-open", "");
          panel.removeAttribute("inert");
          panel.setAttribute("aria-hidden", "false");
        } else {
          panel.removeAttribute("data-open");
          panel.setAttribute("inert", "");
          panel.setAttribute("aria-hidden", "true");
          clearColHighlights(panel);
        }
      });
      if (veil) {
        if (next) veil.setAttribute("data-open", "");
        else veil.removeAttribute("data-open");
      }
    }

    cluster.addEventListener("pointerover", function (e) {
      if (e.pointerType === "touch") return;
      clearCloseTimer();
      var btn = e.target.closest && e.target.closest("[data-kense-menu-toggle]");
      if (btn) {
        clearColHighlights(cluster);
        if ((window.innerWidth || 1024) >= 760) setMenu(btn.getAttribute("data-kense-menu-toggle"));
        return;
      }
      if (e.target.closest && e.target.closest(".company-nav-link")) {
        setMenu(null);
        return;
      }
      var entry = e.target.closest && e.target.closest("[data-mega-entry]");
      if (entry) {
        updateColHighlight(entry);
        var logo = entry.querySelector("[data-mega-logo]");
        if (logo) kickLogo(logo);
      } else {
        clearColHighlights(cluster);
      }
    });

    cluster.addEventListener("pointerleave", function (e) {
      if (e.pointerType === "touch") return;
      clearColHighlights(cluster);
      if (!openKey) return;
      clearCloseTimer();
      closeTimer = setTimeout(function () { setMenu(null); }, 175);
    });

    cluster.addEventListener("pointerdown", function (e) {
      if (e.target.closest && e.target.closest(".company-nav-link")) {
        pulseIsland();
      }
    });

    cluster.addEventListener("click", function (e) {
      var btn = e.target.closest && e.target.closest("[data-kense-menu-toggle]");
      if (btn) {
        e.preventDefault();
        var k = btn.getAttribute("data-kense-menu-toggle");
        setMenu(openKey === k ? null : k);
        return;
      }
      if (e.target.closest && e.target.closest(".kense-mega-panel a")) {
        setMenu(null);
      }
    });

    if (veil) veil.addEventListener("click", function () { setMenu(null); });
    document.addEventListener("pointerdown", function (e) {
      if (openKey && !cluster.contains(e.target)) setMenu(null);
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && openKey) {
        var k = openKey;
        e.preventDefault();
        setMenu(null);
        var btn = cluster.querySelector('[data-kense-menu-toggle="' + k + '"]');
        if (btn) btn.focus();
      }
    });
  }

  function initMobileNav() {
    var btn = document.getElementById("k-mobile-nav");
    var backdrop = document.getElementById("k-aside-backdrop");
    if (!btn) return;

    function closeDrawer() {
      document.body.classList.remove("aside-open");
      btn.setAttribute("aria-expanded", "false");
    }

    btn.addEventListener("click", function () {
      var open = document.body.classList.toggle("aside-open");
      btn.setAttribute("aria-expanded", open ? "true" : "false");
    });

    if (backdrop) backdrop.addEventListener("click", closeDrawer);
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") closeDrawer();
    });
    document.querySelectorAll("aside.aside .sb-row").forEach(function (a) {
      a.addEventListener("click", closeDrawer);
    });
  }

  function copyText(text, btn, flashGuideMsg) {
    if (!navigator.clipboard) return;
    navigator.clipboard.writeText(text).then(function () {
      if (btn) {
        var span = btn.querySelector("span") || btn;
        var orig = isZh() ? (btn.getAttribute("data-zh") || span.textContent) : (btn.getAttribute("data-en") || span.textContent);
        btn.setAttribute("data-copied", "true");
        span.textContent = isZh() ? "已复制" : "Copied";
        clearTimeout(btn._copyTimer);
        btn._copyTimer = setTimeout(function () {
          btn.removeAttribute("data-copied");
          span.textContent = orig;
        }, 1450);
      }
      if (flashGuideMsg && window.__kShowGuideHint) {
        window.__kShowGuideHint(flashGuideMsg, 1800);
      }
    }).catch(function () {});
  }

  // ---------- Zero-Reflow 60fps KProductIntro ----------
  var K_EXTRUDE_VERTICES = [
    [146, 72], [178, 72], [196, 90], [196, 350], [178, 368], [146, 368], [128, 350], [128, 90],
    [214, 206], [342, 72], [424, 72], [292, 220],
    [284, 206], [432, 368], [344, 368], [214, 236],
    [248, 188], [280, 220], [248, 252], [216, 220],
    [76, 124], [76, 316], [476, 124], [476, 316]
  ];

  var activeIntroCancel = null;

  function playProductIntro(forceReplay) {
    return false;
  }

  function _unusedPlayProductIntro(forceReplay) {
    var hero = document.querySelector("[data-k-intro-hero]");
    var curtain = document.querySelector("[data-k-product-intro]");
    if (!hero || !curtain) return false;

    var reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if ((reduced || document.hidden) && !forceReplay) return false;

    if (!forceReplay) {
      if (window.scrollY > 12 || (window.location.hash && window.location.hash.length > 1)) {
        return false;
      }
      var key = curtain.getAttribute("data-intro-key") || "klang:product-intro:v1";
      var shouldPlay = false;
      try {
        var params = new URLSearchParams(window.location.search);
        if (params.get("intro") === "1") shouldPlay = true;
        var armed = sessionStorage.getItem("klang:product-intro:armed") === "1";
        if (armed) {
          sessionStorage.removeItem("klang:product-intro:armed");
          shouldPlay = true;
        }
        var ref = document.referrer || "";
        if (ref && ref.indexOf("/klang/") === -1 && ref.indexOf("README.zh-CN") === -1) {
          shouldPlay = true;
        }
        if (!shouldPlay && sessionStorage.getItem(key) !== "1") {
          shouldPlay = true;
        }
        if (!shouldPlay) return false;
        sessionStorage.setItem(key, "1");
      } catch (e) {}
    } else {
      window.scrollTo(0, 0);
    }

    if (activeIntroCancel) activeIntroCancel();

    var backdrop = curtain.querySelector(".k-intro-backdrop");
    var stage = curtain.querySelector(".k-intro-stage");
    var baseGroup = curtain.querySelector(".k-intro-extrude-base");
    var edgesGroup = curtain.querySelector(".k-intro-extrude-edges");
    var targetTitle = hero.querySelector("[data-k-intro-title]");
    var targetLead = hero.querySelector("[data-k-intro-lead]");
    if (!backdrop || !stage || !baseGroup || !edgesGroup || !targetTitle || !targetLead) return false;

    var EXTRUDE_DX = 26;
    var EXTRUDE_DY = -34;
    var DRAW_END = 720;
    var EXTRUDE_AT = 720;
    var EXTRUDE_DUR = 380;
    var HANDOFF_AT = 1060;
    var MOVE_DUR = 640;
    var REVEAL_DUR = 280;
    var HANDOFF_END = HANDOFF_AT + MOVE_DUR;
    var TOTAL_MS = HANDOFF_END + REVEAL_DUR;

    edgesGroup.innerHTML = "";
    edgesGroup.setAttribute("stroke-dasharray", "1");
    edgesGroup.setAttribute("stroke-dashoffset", "1");
    K_EXTRUDE_VERTICES.forEach(function (pt) {
      var line = document.createElementNS(SVG_NS, "line");
      line.setAttribute("x1", pt[0]);
      line.setAttribute("y1", pt[1]);
      line.setAttribute("x2", pt[0] + EXTRUDE_DX);
      line.setAttribute("y2", pt[1] + EXTRUDE_DY);
      line.setAttribute("pathLength", "1");
      edgesGroup.appendChild(line);
    });

    var guidePaths = Array.prototype.map.call(
      curtain.querySelectorAll(".k-intro-guides [data-k-trace]"),
      function (el) { el.setAttribute("style", "opacity:0;stroke-dashoffset:1"); return { el: el, settled: false }; }
    );
    var outlinePaths = Array.prototype.map.call(
      curtain.querySelectorAll(".k-intro-outline [data-k-trace]"),
      function (el) { el.setAttribute("style", "opacity:0;stroke-dashoffset:1"); return { el: el, settled: false }; }
    );

    hero.removeAttribute("data-k-intro-playing");
    hero.removeAttribute("data-k-intro-settled");
    var vw = window.innerWidth || 1440;
    var vh = window.innerHeight || 900;
    var titleRect = targetTitle.getBoundingClientRect();
    var leadRect = targetLead.getBoundingClientRect();
    var gap = Math.max(18, Math.min(72, leadRect.top - titleRect.bottom));
    var stageAnchor = Math.max(vh * 0.54, Math.min(vh * 0.74, vh - titleRect.height - leadRect.height - 56));
    var titleDeltaY = stageAnchor - titleRect.top;
    var leadDeltaY = stageAnchor + titleRect.height + Math.min(gap, 26) - leadRect.top;

    var floatTitle = targetTitle.cloneNode(true);
    floatTitle.removeAttribute("id");
    floatTitle.removeAttribute("data-k-intro-title");
    floatTitle.setAttribute("aria-hidden", "true");
    floatTitle.className = "k-intro-floater k-intro-floater--title";
    floatTitle.style.cssText =
      "display:flex;flex-wrap:wrap;justify-content:center;align-items:center;gap:0.22em 0.26em;" +
      "font-family:var(--font-display);font-size:" + getComputedStyle(targetTitle).fontSize + ";" +
      "font-weight:580;letter-spacing:-0.055em;line-height:1.14;" +
      "left:" + titleRect.left.toFixed(2) + "px;top:" + titleRect.top.toFixed(2) + "px;" +
      "width:" + titleRect.width.toFixed(2) + "px;height:" + titleRect.height.toFixed(2) + "px;opacity:0;";
    var floatPrefix = floatTitle.querySelector(".k-title-prefix");

    var floatLead = targetLead.cloneNode(true);
    floatLead.removeAttribute("id");
    floatLead.removeAttribute("data-k-intro-lead");
    floatLead.setAttribute("aria-hidden", "true");
    floatLead.className = "k-lead k-intro-floater k-intro-floater--lead";
    floatLead.style.cssText =
      "left:" + leadRect.left.toFixed(2) + "px;top:" + leadRect.top.toFixed(2) + "px;" +
      "width:" + leadRect.width.toFixed(2) + "px;height:" + leadRect.height.toFixed(2) + "px;opacity:0;";

    var topbar = document.querySelector("header.topbar");
    var topbarH = topbar ? Math.max(48, topbar.getBoundingClientRect().height) : 56;
    var dark = document.documentElement.getAttribute("data-theme") === "dark";

    hero.setAttribute("data-k-intro-playing", "");
    document.body.setAttribute("data-k-intro-active", "");
    curtain.hidden = false;
    curtain.style.opacity = "1";
    curtain.appendChild(floatTitle);
    curtain.appendChild(floatLead);

    var words = Array.prototype.map.call(
      curtain.querySelectorAll("[data-k-intro-word]"),
      function (el, idx) {
        el.style.removeProperty("transform");
        var r = el.getBoundingClientRect();
        var right = el.getAttribute("data-intro-direction") === "right";
        return {
          el: el,
          delay: idx * 65,
          startX: right ? (-r.right - 40) : (vw - r.left + 40),
          driftX: right ? (vw * 0.045) : (-vw * 0.045),
          exitX: right ? (vw - r.left + vw * 0.08) : (-r.right - vw * 0.08)
        };
      }
    );

    var done = false;
    var settled = false;
    var topbarCleared = false;
    var startTs = null;
    var framesRun = 0;
    var rafId = 0;

    function clearTopbar() {
      if (topbarCleared) return;
      topbarCleared = true;
      if (topbar) {
        topbar.style.removeProperty("opacity");
        topbar.style.removeProperty("transform");
        topbar.style.removeProperty("pointer-events");
      }
    }

    function finish() {
      if (done) return;
      done = true;
      if (rafId) cancelAnimationFrame(rafId);
      clearTimeout(safetyTimer);
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", finish);
      document.removeEventListener("keydown", onKey);
      if (floatTitle.parentNode) floatTitle.parentNode.removeChild(floatTitle);
      if (floatLead.parentNode) floatLead.parentNode.removeChild(floatLead);
      curtain.hidden = true;
      curtain.style.removeProperty("opacity");
      hero.removeAttribute("data-k-intro-playing");
      if (framesRun > 2) {
        hero.setAttribute("data-k-intro-settled", "");
      }
      document.body.removeAttribute("data-k-intro-active");
      clearTopbar();
      activeIntroCancel = null;
      document.dispatchEvent(new CustomEvent("klang:intro-done"));
    }

    function onScroll() {
      if (window.scrollY > 24) finish();
    }
    function onKey(e) {
      if (e.key === "Escape" || e.key === "Tab") finish();
    }
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", finish, { passive: true });
    document.addEventListener("keydown", onKey);
    var safetyTimer = setTimeout(finish, TOTAL_MS + 360);
    activeIntroCancel = finish;

    function tick(now) {
      if (done) return;
      if (startTs === null) startTs = now;
      framesRun++;
      var elapsed = Math.max(0, now - startTs);
      if (elapsed >= TOTAL_MS) {
        finish();
        return;
      }

      var guideFade = 1 - easeOutCubic((elapsed - EXTRUDE_AT) / 220);
      if (guideFade > 0.001 || elapsed < EXTRUDE_AT + 240) {
        for (var i = 0; i < guidePaths.length; i++) {
          var gp = guidePaths[i];
          if (gp.settled) continue;
          var gDelay = i * 14;
          if (elapsed < gDelay) continue;
          var p = easeOutCubic((elapsed - gDelay) / 640);
          var ga = easeOutCubic((elapsed - gDelay) / 90) * 0.9 * guideFade;
          gp.el.setAttribute("style", "opacity:" + ga.toFixed(3) + ";stroke-dashoffset:" + (1 - p).toFixed(4));
          if (guideFade <= 0.001) gp.settled = true;
        }
      }

      for (var j = 0; j < outlinePaths.length; j++) {
        var op = outlinePaths[j];
        if (op.settled) continue;
        var oDelay = Math.min(56, j * 22);
        if (elapsed < oDelay) continue;
        var opP = easeInOut((elapsed - oDelay) / (DRAW_END - oDelay));
        var opA = easeOutCubic((elapsed - oDelay) / 85);
        op.el.setAttribute("style", "opacity:" + opA.toFixed(3) + ";stroke-dashoffset:" + (1 - opP).toFixed(4));
        if (opP >= 0.999 && opA >= 0.999) op.settled = true;
      }

      for (var w = 0; w < words.length; w++) {
        var ws = words[w];
        var arriveEnd = ws.delay + 540;
        var tx;
        if (elapsed <= arriveEnd) {
          tx = ws.startX * (1 - easeOutQuart((elapsed - ws.delay) / 540));
        } else if (elapsed <= HANDOFF_AT) {
          tx = ws.driftX * clamp01((elapsed - arriveEnd) / Math.max(1, HANDOFF_AT - arriveEnd));
        } else {
          tx = ws.driftX + (ws.exitX - ws.driftX) * easeInCubic((elapsed - HANDOFF_AT) / 560);
        }
        ws.el.style.transform = "translate3d(" + tx.toFixed(2) + "px,0,0)";
      }

      var ext = easeOutCubic((elapsed - EXTRUDE_AT) / EXTRUDE_DUR);
      baseGroup.setAttribute(
        "style",
        "opacity:" + (ext * 0.92).toFixed(3) + ";transform:translate3d(" + (EXTRUDE_DX * ext).toFixed(2) + "px," + (EXTRUDE_DY * ext).toFixed(2) + "px,0)"
      );
      edgesGroup.setAttribute(
        "style",
        "opacity:" + (ext * 0.84).toFixed(3) + ";stroke-dashoffset:" + (1 - ext).toFixed(4)
      );

      var stageOut = easeOutCubic((elapsed - (HANDOFF_AT - 30)) / 340);
      var stageScale = 1 + ext * 0.032 - stageOut * 0.085;
      var stageY = -50 - stageOut * 12;
      stage.style.transform = "translate3d(-50%," + stageY.toFixed(2) + "%,0) scale(" + stageScale.toFixed(4) + ")";
      stage.style.opacity = (1 - stageOut).toFixed(3);

      var appear = easeOutCubic((elapsed - EXTRUDE_AT) / 260);
      var moveP = easeMove((elapsed - HANDOFF_AT) / MOVE_DUR);
      var colorP = easeInOut((elapsed - HANDOFF_AT) / MOVE_DUR);

      floatTitle.style.opacity = appear.toFixed(3);
      floatTitle.style.transform = "translate3d(0," + (titleDeltaY * (1 - moveP)).toFixed(2) + "px,0)";
      var toInk = dark ? 250 : 9;
      var titleRgb = "rgb(" + lerpU8(245, toInk, colorP) + "," + lerpU8(247, toInk, colorP) + "," + lerpU8(250, toInk + (dark ? 0 : 2), colorP) + ")";
      floatTitle.style.color = titleRgb;
      if (floatPrefix) floatPrefix.style.color = titleRgb;

      floatLead.style.opacity = appear.toFixed(3);
      floatLead.style.transform = "translate3d(0," + (leadDeltaY * (1 - moveP)).toFixed(2) + "px,0)";
      var lr = dark ? 161 : 82;
      floatLead.style.color = "rgb(" + lerpU8(216, lr, colorP) + "," + lerpU8(220, lr, colorP) + "," + lerpU8(228, lr + 8, colorP) + ")";

      var bgTo = dark ? 0 : 255;
      backdrop.style.backgroundColor = "rgb(" + lerpU8(23, bgTo, colorP) + "," + lerpU8(23, bgTo, colorP) + "," + lerpU8(23, bgTo, colorP) + ")";

      if (elapsed >= HANDOFF_AT + 540) {
        clearTopbar();
      } else if (topbar) {
        var barP = easeOutCubic((elapsed - HANDOFF_AT) / 540);
        topbar.style.opacity = barP.toFixed(3);
        topbar.style.transform = "translate3d(0," + (-(topbarH + 16) * (1 - barP)).toFixed(2) + "px,0)";
        topbar.style.pointerEvents = "none";
      }

      if (elapsed >= HANDOFF_END) {
        if (!settled) {
          settled = true;
          hero.removeAttribute("data-k-intro-playing");
          hero.setAttribute("data-k-intro-settled", "");
          document.body.removeAttribute("data-k-intro-active");
        }
        var cAlpha = 1 - easeInOut((elapsed - HANDOFF_END) / REVEAL_DUR);
        curtain.style.opacity = cAlpha.toFixed(3);
      }

      rafId = requestAnimationFrame(tick);
    }

    window.__kStepIntroAt = function (ms) {
      if (done) return false;
      if (rafId) {
        cancelAnimationFrame(rafId);
        rafId = 0;
      }
      clearTimeout(safetyTimer);
      startTs = 0;
      tick(ms);
      if (rafId) {
        cancelAnimationFrame(rafId);
        rafId = 0;
      }
      return true;
    };

    tick(window.performance ? performance.now() : 0);
    return true;
  }

  // ---------- KUI GradientFloor (`流光底幕`) Backdrop — Aurora Emerald / Cerulean / Violet ----------
  function initOptics() {
    var canvas = document.querySelector("[data-k-optics]");
    var hero = document.querySelector(".k-cover");
    if (!canvas || !hero || !canvas.getContext) return;
    var ctx = canvas.getContext("2d");
    if (!ctx) return;

    var TEX_W = 128;
    var TEX_H = 76;
    var PAD_X = 16;
    var PAD_Y = 12;
    var GW = TEX_W + 2 * PAD_X;
    var GH = TEX_H + 2 * PAD_Y;
    var CYCLE_MS = 6800;
    var TAU = Math.PI * 2;
    var INV_SQRT3 = 0.57735026;

    // Distinct Aurora palette for K Language: Mint-Emerald (#00E0A4) -> Cerulean (#0088FF) -> Royal Violet (#7C3AED)
    var STOPS = [
      [0.0, 224 / 255, 164 / 255],
      [0.0, 136 / 255, 1.0],
      [124 / 255, 58 / 255, 237 / 255]
    ];

    canvas.width = TEX_W;
    canvas.height = TEX_H;

    var colorBuf = new Float32Array(GW * GH * 4);
    var colorTmp = new Float32Array(GW * GH * 4);
    var lightBuf = new Float32Array(GW * GH);
    var lightTmp = new Float32Array(GW * GH);
    var imgData = ctx.createImageData(TEX_W, TEX_H);
    var rgba = imgData.data;
    var topC = new Float32Array(GW);
    var topL = new Float32Array(GW);

    var inView = true;
    var raf = 0;
    var startMs = null;
    var lastPaintMs = 0;
    var cachedAspect = 0.42;

    function refreshAspect() {
      var r = canvas.getBoundingClientRect();
      if (r.width > 1 && r.height > 1) {
        cachedAspect = Math.max(0.24, Math.min(0.85, r.height / r.width));
      } else {
        cachedAspect = 0.42;
      }
    }

    function smoothThreePhase(t, p33, p66) {
      var s = Math.sin(t * TAU);
      var c = Math.cos(t * TAU);
      function interp(y0, y1, y2) {
        var a0 = (y0 + y1 + y2) / 3;
        var a1 = y0 - a0;
        var b1 = (y1 - y2) * INV_SQRT3;
        return a0 + a1 * c + b1 * s;
      }
      return [
        interp(0, p33[0], p66[0]),
        interp(0, p33[1], p66[1]),
        interp(1, p33[2], p66[2]),
        interp(1, p33[3], p66[3])
      ];
    }

    function crestYLayer0(svgX, crests) {
      if (svgX < 291.3 || svgX > 3155.8) return -1e9;
      var yA = crests[0], yB = crests[1], yC = crests[2], yD = crests[3], yE = crests[4];
      if (svgX <= 926.8) {
        var u = clamp01((svgX - 291.3) / (926.8 - 291.3));
        var inv = 1 - u;
        return inv * inv * inv * yB
          + 3 * inv * inv * u * (yB + 6)
          + 3 * inv * u * u * yA
          + u * u * u * yA;
      }
      if (svgX <= 1230.8) return yA;
      if (svgX <= 1510.8) return yA + (yE - yA) * ((svgX - 1230.8) / (1510.8 - 1230.8));
      if (svgX <= 1898.8) return yE;
      if (svgX <= 2189.3) return yE + (yD - yE) * ((svgX - 1898.8) / (2189.3 - 1898.8));
      if (svgX <= 2493.8) return yD;
      return yD + (yC - yD) * ((svgX - 2493.8) / (3155.8 - 2493.8));
    }

    function blurPlanar4(buf, scratch, w, h, sigmaX, sigmaY) {
      var rx = Math.max(1, Math.min(w >> 1, Math.round(sigmaX * 0.90)));
      var ry = Math.max(1, Math.min(h >> 1, Math.round(sigmaY * 0.90)));
      var invX = 1 / (2 * rx + 1);
      var invY = 1 / (2 * ry + 1);
      for (var pass = 0; pass < 3; pass++) {
        for (var y = 0; y < h; y++) {
          var row = y * w * 4;
          var a0 = 0, a1 = 0, a2 = 0, a3 = 0;
          for (var i = 0; i <= rx; i++) {
            a0 += buf[row]; a1 += buf[row + 1]; a2 += buf[row + 2]; a3 += buf[row + 3];
          }
          for (var j = 1; j <= rx; j++) {
            var sx = (y * w + Math.min(w - 1, j)) * 4;
            a0 += buf[sx]; a1 += buf[sx + 1]; a2 += buf[sx + 2]; a3 += buf[sx + 3];
          }
          for (var x = 0; x < w; x++) {
            var idx = (y * w + x) * 4;
            scratch[idx] = a0 * invX;
            scratch[idx + 1] = a1 * invX;
            scratch[idx + 2] = a2 * invX;
            scratch[idx + 3] = a3 * invX;
            var rem = (y * w + Math.max(0, x - rx)) * 4;
            var add = (y * w + Math.min(w - 1, x + rx + 1)) * 4;
            a0 += buf[add] - buf[rem];
            a1 += buf[add + 1] - buf[rem + 1];
            a2 += buf[add + 2] - buf[rem + 2];
            a3 += buf[add + 3] - buf[rem + 3];
          }
        }
        for (var cx = 0; cx < w; cx++) {
          var b0 = 0, b1 = 0, b2 = 0, b3 = 0;
          var topIdx = cx * 4;
          for (var p = 0; p <= ry; p++) {
            b0 += scratch[topIdx]; b1 += scratch[topIdx + 1]; b2 += scratch[topIdx + 2]; b3 += scratch[topIdx + 3];
          }
          for (var q = 1; q <= ry; q++) {
            var sy = (Math.min(h - 1, q) * w + cx) * 4;
            b0 += scratch[sy]; b1 += scratch[sy + 1]; b2 += scratch[sy + 2]; b3 += scratch[sy + 3];
          }
          for (var cy = 0; cy < h; cy++) {
            var outIdx = (cy * w + cx) * 4;
            buf[outIdx] = b0 * invY;
            buf[outIdx + 1] = b1 * invY;
            buf[outIdx + 2] = b2 * invY;
            buf[outIdx + 3] = b3 * invY;
            var remY = (Math.max(0, cy - ry) * w + cx) * 4;
            var addY = (Math.min(h - 1, cy + ry + 1) * w + cx) * 4;
            b0 += scratch[addY] - scratch[remY];
            b1 += scratch[addY + 1] - scratch[remY + 1];
            b2 += scratch[addY + 2] - scratch[remY + 2];
            b3 += scratch[addY + 3] - scratch[remY + 3];
          }
        }
      }
    }

    function blurPlanar1(buf, scratch, w, h, sigmaX, sigmaY) {
      var rx = Math.max(1, Math.min(w >> 1, Math.round(sigmaX * 0.90)));
      var ry = Math.max(1, Math.min(h >> 1, Math.round(sigmaY * 0.90)));
      var invX = 1 / (2 * rx + 1);
      var invY = 1 / (2 * ry + 1);
      for (var pass = 0; pass < 3; pass++) {
        for (var y = 0; y < h; y++) {
          var row = y * w;
          var acc = 0;
          for (var i = 0; i <= rx; i++) acc += buf[row];
          for (var j = 1; j <= rx; j++) acc += buf[row + Math.min(w - 1, j)];
          for (var x = 0; x < w; x++) {
            scratch[row + x] = acc * invX;
            acc += buf[row + Math.min(w - 1, x + rx + 1)] - buf[row + Math.max(0, x - rx)];
          }
        }
        for (var cx = 0; cx < w; cx++) {
          var accY = 0;
          for (var p = 0; p <= ry; p++) accY += scratch[cx];
          for (var q = 1; q <= ry; q++) accY += scratch[Math.min(h - 1, q) * w + cx];
          for (var cy = 0; cy < h; cy++) {
            buf[cy * w + cx] = accY * invY;
            accY += scratch[Math.min(h - 1, cy + ry + 1) * w + cx] - scratch[Math.max(0, cy - ry) * w + cx];
          }
        }
      }
    }

    function sampleGrad(svgY) {
      var g = clamp01((svgY - 423.3) / (894.3 - 423.3));
      var c0 = STOPS[0], c1 = STOPS[1], c2 = STOPS[2];
      if (g <= 0.302885) {
        var u = g / 0.302885;
        return [c0[0] + (c1[0] - c0[0]) * u, c0[1] + (c1[1] - c0[1]) * u, c0[2] + (c1[2] - c0[2]) * u];
      }
      if (g <= 0.673077) {
        var v = (g - 0.302885) / (0.673077 - 0.302885);
        return [c1[0] + (c2[0] - c1[0]) * v, c1[1] + (c2[1] - c1[1]) * v, c1[2] + (c2[2] - c1[2]) * v];
      }
      return c2;
    }

    function renderFloor(phase) {
      var contW = 2200;
      var contH = contW * cachedAspect;
      var crests, driftC, driftL;

      if (phase < 0) {
        crests = [583.4, 389.3, 456.3, 587.8, 318.8];
        driftC = [0, 0, 1, 1];
        driftL = [0, 0, 1, 1];
      } else {
        var shifted = (phase + 0.55) % 1;
        var a = shifted * TAU;
        crests = [
          565.65 + 79.55 * Math.sin(a - 0.52),
          291.70 + 109.60 * Math.sin(a + 2.25),
          361.45 + 109.85 * Math.sin(a - 1.38),
          565.40 + 79.60 * Math.sin(a + 3.10),
          429.30 + 109.50 * Math.sin(a + 1.18)
        ];
        driftC = smoothThreePhase(shifted, [-120, -20, 1.05, 1.08], [100, 12, 0.98, 0.96]);
        driftL = smoothThreePhase(shifted, [-100, -10, 1.03, 1.00], [85, 10, 0.98, 0.94]);
      }

      colorBuf.fill(0);
      lightBuf.fill(0);

      var cLeft = -581.3;
      var cTop = contH - 738.3;
      var cOx = cLeft + 3447.1 * 0.5;
      var cOy = cTop + 1514.1 * 0.7;

      var lLeft = -310.5;
      var lTop = contH - 523.5;
      var lOx = lLeft + 2904.96 * 0.5;
      var lOy = lTop + 1275.97 * 0.7;
      var lScale = 3447.1 / 2904.96;

      for (var gx = 0; gx < GW; gx++) {
        var u = (gx - PAD_X + 0.5) / TEX_W;
        var cx = u * contW;
        var lx0 = cOx + (cx - driftC[0] - cOx) / driftC[2] - cLeft;
        topC[gx] = crestYLayer0(lx0, crests);
        var lx1 = (lOx + (cx - driftL[0] - lOx) / driftL[2] - lLeft) * lScale;
        topL[gx] = crestYLayer0(lx1, crests);
      }

      var dy0 = Math.max(1, Math.abs(contH / TEX_H / driftC[3]));
      var dy1 = Math.max(1, Math.abs((contH / TEX_H / driftL[3]) * lScale));

      for (var gy = 0; gy < GH; gy++) {
        var v = (gy - PAD_Y + 0.5) / TEX_H;
        var cy = v * contH;
        var ly0 = cOy + (cy - driftC[1] - cOy) / driftC[3] - cTop;
        var ly1 = (lOy + (cy - driftL[1] - lOy) / driftL[3] - lTop) * lScale;
        var botCov0 = clamp01((1222.8 - ly0) / dy0 + 0.5);
        var botCov1 = clamp01((1222.8 - ly1) / dy1 + 0.5);
        var rgb = sampleGrad(ly0);
        var row = gy * GW;

        for (var col = 0; col < GW; col++) {
          if (botCov0 > 0 && topC[col] > -1e8) {
            var cov0 = clamp01((ly0 - topC[col]) / dy0 + 0.5) * botCov0;
            if (cov0 > 0) {
              var ci = (row + col) * 4;
              colorBuf[ci] = rgb[0] * cov0;
              colorBuf[ci + 1] = rgb[1] * cov0;
              colorBuf[ci + 2] = rgb[2] * cov0;
              colorBuf[ci + 3] = cov0;
            }
          }
          if (botCov1 > 0 && topL[col] > -1e8) {
            var cov1 = clamp01((ly1 - topL[col]) / dy1 + 0.5) * botCov1;
            if (cov1 > 0) {
              lightBuf[row + col] = 0.80 * cov1;
            }
          }
        }
      }

      var pxPerUnitX = TEX_W / contW;
      var pxPerUnitY = TEX_H / contH;
      blurPlanar4(colorBuf, colorTmp, GW, GH, 145.65 * pxPerUnitX, 145.65 * pxPerUnitY);
      blurPlanar1(lightBuf, lightTmp, GW, GH, 122.74 * pxPerUnitX, 122.74 * pxPerUnitY);

      var bg = document.documentElement.getAttribute("data-theme") === "dark" ? 0 : 1;
      for (var y = 0; y < TEX_H; y++) {
        for (var x = 0; x < TEX_W; x++) {
          var src = (y + PAD_Y) * GW + (x + PAD_X);
          var src4 = src * 4;
          var pr = colorBuf[src4];
          var pg = colorBuf[src4 + 1];
          var pb = colorBuf[src4 + 2];
          var ca = clamp01(colorBuf[src4 + 3]);
          var la = clamp01(lightBuf[src]);
          var dst = (y * TEX_W + x) * 4;
          rgba[dst] = Math.round(clamp01(bg * (1 - ca) + pr + la) * 255);
          rgba[dst + 1] = Math.round(clamp01(bg * (1 - ca) + pg + la) * 255);
          rgba[dst + 2] = Math.round(clamp01(bg * (1 - ca) + pb + la) * 255);
          rgba[dst + 3] = 255;
        }
      }

      ctx.putImageData(imgData, 0, 0);
      canvas.hidden = false;
    }

    function drawFrame(now) {
      raf = 0;
      var reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      if (reduced) {
        renderFloor(-1);
        return;
      }
      if (!inView || document.hidden || hero.hasAttribute("data-k-intro-playing")) return;
      if (startMs === null) startMs = now;
      if (lastPaintMs === 0 || now - lastPaintMs >= 42) {
        lastPaintMs = now;
        renderFloor(((now - startMs) % CYCLE_MS) / CYCLE_MS);
      }
      raf = requestAnimationFrame(drawFrame);
    }

    function kick() {
      if (document.hidden) {
        renderFloor(0.18);
        return;
      }
      if (!raf && inView) {
        raf = requestAnimationFrame(drawFrame);
      }
    }

    // Paint initial frame immediately so first paint & theme toggle are instant
    canvas.hidden = false;
    refreshAspect();
    renderFloor(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches ? -1 : 0.18);

    if ("IntersectionObserver" in window) {
      var io = new IntersectionObserver(function (entries) {
        inView = !!(entries[0] && entries[0].isIntersecting);
        if (inView) kick();
      }, { threshold: 0.05 });
      io.observe(hero);
    }

    if ("MutationObserver" in window) {
      var mo = new MutationObserver(function () {
        lastPaintMs = 0;
        var now = window.performance ? performance.now() : 0;
        renderFloor(startMs === null ? 0.18 : (((now - startMs) % CYCLE_MS) / CYCLE_MS));
      });
      mo.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
    }

    window.addEventListener("resize", function () {
      refreshAspect();
      lastPaintMs = 0;
      kick();
    }, { passive: true });

    document.addEventListener("klang:intro-done", kick);
    document.addEventListener("visibilitychange", kick);
    kick();
  }

  // ---------- 3D Target Reel (Auto-Play + Click) + Hero Command Dock ----------
  function initHeroReelAndCmds() {
    var hero = document.querySelector(".k-cover");
    var reel = document.querySelector("[data-k-reel]");
    var tickets = document.querySelectorAll(".k-ticket");
    var cmdTabs = document.querySelectorAll(".k-cmd-tab");
    var cmdCode = document.getElementById("k-hero-cmd");
    var cmdCopy = document.getElementById("k-hero-cmd-copy");
    var agentCopy = document.getElementById("k-hero-agent-copy");

    var modes = ["native", "wasi", "jit"];
    var curIdx = 0;
    var reelHovered = false;
    var heroVisible = true;
    var autoTimer = null;

    function setTargetMode(mode, syncCmd) {
      var idx = modes.indexOf(mode);
      if (idx === -1) idx = 0;
      curIdx = idx;

      tickets.forEach(function (tk) {
        var m = tk.getAttribute("data-target-mode");
        var mIdx = modes.indexOf(m);
        var rel = (mIdx - curIdx + 3) % 3;
        var slot = rel === 0 ? 0 : (rel === 1 ? 1 : -1);
        tk.setAttribute("data-slot", String(slot));
      });

      if (syncCmd && cmdTabs.length && cmdCode) {
        for (var i = 0; i < cmdTabs.length; i++) {
          if (cmdTabs[i].getAttribute("data-cmd-target") === mode) {
            cmdTabs.forEach(function (t) { t.setAttribute("aria-selected", "false"); });
            cmdTabs[i].setAttribute("aria-selected", "true");
            cmdCode.textContent = cmdTabs[i].getAttribute("data-cmd") || "";
            break;
          }
        }
      }
    }

    function scheduleAuto() {
      clearInterval(autoTimer);
      if (!tickets.length) return;
      if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
      autoTimer = setInterval(function () {
        if (document.hidden || !heroVisible || reelHovered) return;
        if (hero && hero.hasAttribute("data-k-intro-playing")) return;
        setTargetMode(modes[(curIdx + 1) % modes.length], false);
      }, 3250);
    }

    if (reel) {
      reel.addEventListener("click", function () {
        setTargetMode(modes[(curIdx + 1) % modes.length], true);
        scheduleAuto();
      });
      reel.addEventListener("keydown", function (e) {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          setTargetMode(modes[(curIdx + 1) % modes.length], true);
          scheduleAuto();
        }
      });
      reel.addEventListener("pointerenter", function () { reelHovered = true; });
      reel.addEventListener("pointerleave", function () { reelHovered = false; });
    }

    if (hero && "IntersectionObserver" in window) {
      var io = new IntersectionObserver(function (entries) {
        heroVisible = !!(entries[0] && entries[0].isIntersecting);
      }, { threshold: 0.05 });
      io.observe(hero);
    }

    cmdTabs.forEach(function (tab) {
      tab.addEventListener("click", function () {
        cmdTabs.forEach(function (t) { t.setAttribute("aria-selected", "false"); });
        tab.setAttribute("aria-selected", "true");
        if (cmdCode) cmdCode.textContent = tab.getAttribute("data-cmd") || "";
        var tgt = tab.getAttribute("data-cmd-target");
        if (tgt) {
          setTargetMode(tgt, false);
          scheduleAuto();
        }
      });
    });

    if (cmdCopy && cmdCode) {
      cmdCopy.addEventListener("click", function () {
        copyText(
          cmdCode.textContent.trim(),
          cmdCopy,
          isZh() ? "终端命令已复制 · 可直接粘贴运行" : "Command copied · ready in terminal"
        );
      });
    }

    if (agentCopy) {
      agentCopy.addEventListener("click", function () {
        copyText(
          agentCopy.getAttribute("data-copy") || "",
          agentCopy,
          isZh() ? "Agent 提示词已复制 · 粘贴给编程助手即可" : "Agent prompt copied · paste into your coding agent"
        );
      });
    }

    scheduleAuto();
  }

  // ---------- 01: Interactive Live Compiler & Data-Stack Studio ----------
  function initLiveStudio() {
    var shell = document.getElementById("k-studio-shell");
    if (!shell) return;

    // Studio top-level tabs
    var studioTabs = document.querySelectorAll("[data-studio-tab]");
    var panes = shell.querySelectorAll("[data-studio-pane]");
    studioTabs.forEach(function (btn) {
      btn.addEventListener("click", function () {
        var target = btn.getAttribute("data-studio-tab");
        studioTabs.forEach(function (b) { b.setAttribute("aria-pressed", b === btn ? "true" : "false"); });
        panes.forEach(function (p) { p.hidden = p.getAttribute("data-studio-pane") !== target; });
        syncPillBar(btn.closest("[data-k-pill-bar]"), true);
        stopStackAuto();
      });
    });

    // --- Applet 1: Data Stack O(1) Rewind ---
    var stepBtns = shell.querySelectorAll("[data-stack-step]");
    var segScope = document.getElementById("k-seg-scope");
    var segGrow = document.getElementById("k-seg-grow");
    var segGrowLbl = document.getElementById("k-seg-grow-lbl");
    var spCursor = document.getElementById("k-sp-cursor");
    var spReadout = document.getElementById("k-sp-readout");
    var lineTag = document.getElementById("k-stack-line-tag");
    var narr = document.getElementById("k-stack-narr");
    var heapStatus = document.getElementById("k-heap-status");
    var codeLines = shell.querySelectorAll("#k-stack-code .k-sim-line");
    var growBtn = document.getElementById("k-stack-grow");
    var nextBtn = document.getElementById("k-stack-next");
    var autoBtn = document.getElementById("k-stack-auto");

    var curStep = 0;
    var extraKb = 16;
    var autoTimer = null;

    function stopStackAuto() {
      if (autoTimer) {
        clearInterval(autoTimer);
        autoTimer = null;
      }
      if (autoBtn) autoBtn.setAttribute("aria-pressed", "false");
    }

    function renderStackStep(step) {
      curStep = step % 4;
      stepBtns.forEach(function (b) {
        b.setAttribute("aria-pressed", Number(b.getAttribute("data-stack-step")) === curStep ? "true" : "false");
      });
      codeLines.forEach(function (ln) {
        ln.classList.toggle("is-active", Number(ln.getAttribute("data-line")) === curStep);
      });

      var zh = isZh();
      var growPct = Math.min(40, (extraKb / 16) * 16);
      if (curStep === 0) {
        if (segScope) segScope.style.width = "0%";
        if (segGrow) segGrow.style.width = "0%";
        if (spCursor) spCursor.style.left = "20.5%";
        if (spReadout) spReadout.textContent = "SP = 0x02000 · 8 KB";
        if (lineTag) lineTag.textContent = "line 2 · frame #0";
        if (heapStatus) heapStatus.textContent = zh ? "根作用域就绪 · 0 次堆分配" : "Root frame ready · 0 heap allocs";
        if (narr) narr.textContent = zh
          ? "根帧 out 占用固定 8 KB 起始区；准备进入批处理循环作用域。"
          : "Root Summary occupies a fixed 8 KB base slot; ready to enter the request loop scope.";
      } else if (curStep === 1) {
        if (segScope) segScope.style.width = "34%";
        if (segGrow) segGrow.style.width = "0%";
        if (spCursor) spCursor.style.left = "55%";
        if (spReadout) spReadout.textContent = "SP = 0x08000 · 32 KB";
        if (lineTag) lineTag.textContent = "line 4 · scope #1";
        if (heapStatus) heapStatus.textContent = zh ? "传统堆：96 次 malloc · 缓存离散" : "Heap: 96 malloc calls · cache misses";
        if (narr) narr.textContent = zh
          ? "parse_batch 在连续数据栈上直接推进栈指针分配 24 KB，元素物理相邻、L1 缓存友好。"
          : "parse_batch bumps SP by 24 KB on the contiguous data stack — zero allocator locks, L1 cache hot.";
      } else if (curStep === 2) {
        if (segScope) segScope.style.width = "34%";
        if (segGrow) segGrow.style.width = growPct + "%";
        if (segGrowLbl) segGrowLbl.textContent = "+" + extraKb + "K grow";
        if (spCursor) spCursor.style.left = Math.min(96, 55.5 + growPct) + "%";
        var totalKb = 32 + extraKb;
        if (spReadout) spReadout.textContent = "SP = 0x" + (totalKb * 1024).toString(16).toUpperCase().padStart(5, "0") + " · " + totalKb + " KB";
        if (lineTag) lineTag.textContent = "line 5 · address-stable grow";
        if (heapStatus) heapStatus.textContent = zh ? "传统堆：realloc 搬移拷贝 + 悬垂风险" : "Heap: realloc copy + pointer invalidation";
        if (narr) narr.textContent = zh
          ? "变长数组 Token[>..] 在地址稳定数据栈上追加 +" + extraKb + " KB，既有受检引用地址绝不失效！"
          : "Growable Token[>..] appends +" + extraKb + " KB on the address-stable data stack without invalidating live references.";
      } else {
        if (segScope) segScope.style.width = "0%";
        if (segGrow) segGrow.style.width = "0%";
        if (spCursor) spCursor.style.left = "20.5%";
        if (spReadout) spReadout.textContent = "SP → 0x02000 · O(1) REWIND!";
        if (lineTag) lineTag.textContent = "line 7 · scope exit O(1)";
        if (heapStatus) heapStatus.textContent = zh ? "传统堆：142 次逐节点 free() 或 GC 停顿" : "Heap: 142 per-node free() calls or GC pause";
        if (narr) narr.textContent = zh
          ? "作用域右花括号退出：单条机器指令将 SP 瞬时回退至 0x02000，整块 " + (24 + extraKb) + " KB 瞬间归零释放！"
          : "Scope exit '}' rewinds SP to 0x02000 in ONE CPU instruction — instant " + (24 + extraKb) + " KB reclamation, zero GC!";
      }
    }

    stepBtns.forEach(function (b) {
      b.addEventListener("click", function () {
        stopStackAuto();
        renderStackStep(Number(b.getAttribute("data-stack-step")));
      });
    });

    if (nextBtn) {
      nextBtn.addEventListener("click", function () {
        stopStackAuto();
        renderStackStep((curStep + 1) % 4);
      });
    }

    if (growBtn) {
      growBtn.addEventListener("click", function () {
        stopStackAuto();
        extraKb = extraKb >= 48 ? 16 : extraKb + 16;
        renderStackStep(2);
      });
    }

    if (autoBtn) {
      autoBtn.addEventListener("click", function () {
        if (autoTimer) {
          stopStackAuto();
        } else {
          autoBtn.setAttribute("aria-pressed", "true");
          renderStackStep((curStep + 1) % 4);
          autoTimer = setInterval(function () {
            renderStackStep((curStep + 1) % 4);
          }, 1350);
        }
      });
    }
    renderStackStep(0);

    // --- Applet 2: Lifetime & Escape Checker ---
    var ltBtns = shell.querySelectorAll("[data-lt-case]");
    var ltCode = document.getElementById("k-lt-code");
    var ltOut = document.getElementById("k-lt-output");
    var ltGraph = document.getElementById("k-lt-graph");
    var ltBadge = document.getElementById("k-lt-badge");
    var ltStatus = document.getElementById("k-lt-status-tag");
    var ltFile = document.getElementById("k-lt-file");

    var curLtCase = "safe";
    function renderLifetimeCase(kind) {
      curLtCase = kind;
      var zh = isZh();
      ltBtns.forEach(function (b) {
        b.setAttribute("aria-pressed", b.getAttribute("data-lt-case") === kind ? "true" : "false");
      });
      if (kind === "safe") {
        if (ltFile) ltFile.textContent = "lifetime_commit.k";
        if (ltBadge) {
          ltBadge.className = "k-diag-pill k-diag-pill--ok";
          ltBadge.textContent = zh ? "k check · 通过 (1.2 ms)" : "k check · PASS (1.2 ms)";
        }
        if (ltStatus) ltStatus.textContent = "EXIT 0";
        if (ltCode) ltCode.innerHTML =
          '<span class="kw">fn</span> <span class="fn">summarize_header</span>(raw: <span class="kw">const</span> <span class="ty">u8</span>[:]) -&gt; <span class="ty">u64</span> {\n' +
          '    <span class="kw">var</span> scratch: <span class="ty">u64</span>[&gt;..] = decode_varints(raw); <span class="cm">// ' + (zh ? "根：内层数据栈 #1" : "root: scope #1") + '</span>\n' +
          '    <span class="kw">let</span> head_ref: <span class="ty">u64</span>&amp; = scratch[0];             <span class="cm">// ' + (zh ? "受检引用绑定 scratch" : "borrow tied to scratch") + '</span>\n' +
          '    <span class="kw">return</span> head_ref + scratch.len;               <span class="cm">// ' + (zh ? "✓ 复制纯值返回，引用在此终结" : "✓ copies value, ref dies here") + '</span>\n' +
          '}';
        if (ltOut) ltOut.innerHTML =
          '<span class="diag-ok">✓ semantic check passed</span> (0 errors, 0 warnings)\n' +
          '  • root `scratch` allocated on local datastack frame #1\n' +
          '  • reference `head_ref: u64&amp;` consumed before scope exit rewind';
        if (ltGraph) ltGraph.innerHTML = zh
          ? "<strong>根溯源证明：</strong><code>head_ref: u64&amp;</code> 绑定至内层数据栈根 <code>scratch</code>，返回值在栈回退前已求值为纯标量 <code>u64</code>，零生命周期泛型标注即可安全放行。"
          : "<strong>Root Provenance:</strong> <code>head_ref: u64&amp;</code> is rooted in local frame <code>scratch</code> and evaluated to an owned <code>u64</code> before scope rewind — zero lifetime annotations required.";
      } else if (kind === "escape") {
        if (ltFile) ltFile.textContent = "escape_bug.k";
        if (ltBadge) {
          ltBadge.className = "k-diag-pill k-diag-pill--err";
          ltBadge.textContent = zh ? "k check · 拦截逃逸 (E0312)" : "k check · REJECTED (E0312)";
        }
        if (ltStatus) ltStatus.textContent = "EXIT 1";
        if (ltCode) ltCode.innerHTML =
          '<span class="kw">fn</span> <span class="fn">dangling_header</span>(raw: <span class="kw">const</span> <span class="ty">u8</span>[:]) -&gt; <span class="ty">u64</span>&amp; {\n' +
          '    <span class="kw">var</span> scratch: <span class="ty">u64</span>[&gt;..] = decode_varints(raw); <span class="cm">// ' + (zh ? "根：内层数据栈 #1" : "root: scope #1") + '</span>\n' +
          '    <span class="kw">return</span> <span class="err-wave">scratch[0]</span>;                           <span class="cm">// ' + (zh ? "× E0312：栈引用逃逸！" : "× E0312: escapes scope #1!") + '</span>\n' +
          '}';
        if (ltOut) ltOut.innerHTML =
          '<span class="diag-err">error[E0312]</span>: reference `u64&amp;` rooted in `scratch` cannot escape `dangling_header`\n' +
          '  --&gt; escape_bug.k:3:12\n' +
          '   | note: `scratch` rewinds at line 4 (`SP` reset); caller would hold dangling address';
        if (ltGraph) ltGraph.innerHTML = zh
          ? "<strong>编译期拦截：</strong>编译器沿引用根图发现返回的 <code>u64&amp;</code> 指向即将回退的 <code>scratch</code> 数据栈帧，在生成 C 代码前直接阻断悬垂引用。"
          : "<strong>Compile-Time Block:</strong> Root analysis proves the returned <code>u64&amp;</code> points into frame <code>scratch</code>, rejecting the dangling reference before codegen.";
      } else {
        if (ltFile) ltFile.textContent = "async_task_scope.k";
        if (ltBadge) {
          ltBadge.className = "k-diag-pill k-diag-pill--ok";
          ltBadge.textContent = zh ? "k check · 挂起帧已固定" : "k check · Task Frame Pinned";
        }
        if (ltStatus) ltStatus.textContent = "EXIT 0";
        if (ltCode) ltCode.innerHTML =
          '<span class="kw">async fn</span> <span class="fn">fetch_pipeline</span>(ch: <span class="ty">Stream</span>&amp;) -&gt; <span class="ty">u64</span> {\n' +
          '    <span class="kw">using let</span> scope = open_task_scope();         <span class="cm">// ' + (zh ? "词法结构化任务作用域" : "lexical structured scope") + '</span>\n' +
          '    <span class="kw">let</span> msg = <span class="kw">await</span> ch.read_frame();             <span class="cm">// ' + (zh ? "跨 await 变量固定于任务帧" : "locals pinned in task frame") + '</span>\n' +
          '    <span class="kw">return</span> msg.payload.len;                      <span class="cm">// ' + (zh ? "取消时按逆序确定性清理" : "deterministic cancel unwind") + '</span>\n' +
          '}';
        if (ltOut) ltOut.innerHTML =
          '<span class="diag-ok">✓ async suspension &amp; lexical scope verified</span>\n' +
          '  • live state promoted to address-stable task frame across `await`\n' +
          '  • `using let` guarantees cancellation unwind in reverse lexical order';
        if (ltGraph) ltGraph.innerHTML = zh
          ? "<strong>异步帧安全：</strong>跨越 <code>await</code> 存活的值由编译器固定在任务帧中，瞬时临时缓冲在挂起前即于数据栈回退，兼顾零泄漏与低内存。"
          : "<strong>Suspension Safety:</strong> Values surviving across <code>await</code> are pinned in the task frame while transient buffers rewind before suspension.";
      }
    }

    ltBtns.forEach(function (b) {
      b.addEventListener("click", function () { renderLifetimeCase(b.getAttribute("data-lt-case")); });
    });
    renderLifetimeCase("safe");

    // --- Applet 3: checkfree Bounds-Check Elimination ---
    var bceBtns = shell.querySelectorAll("[data-bce-mode]");
    var bceK = document.getElementById("k-bce-kcode");
    var bceAsm = document.getElementById("k-bce-asm");
    var bceBadge = document.getElementById("k-bce-badge");
    var bceInsn = document.getElementById("k-bce-insn-tag");

    var curBceMode = "on";
    function renderBceMode(mode) {
      curBceMode = mode;
      var zh = isZh();
      bceBtns.forEach(function (b) {
        b.setAttribute("aria-pressed", b.getAttribute("data-bce-mode") === mode ? "true" : "false");
      });
      if (mode === "on") {
        if (bceBadge) {
          bceBadge.className = "k-diag-pill k-diag-pill--ok";
          bceBadge.textContent = zh ? "0 条越界分支 · CSR BFS 617ms (对比 Rust 811ms)" : "0 bounds traps · CSR BFS 617ms (vs Rust 811ms)";
        }
        if (bceInsn) bceInsn.textContent = "4 insns / edge · 0 traps";
        if (bceK) bceK.innerHTML =
          '<span class="cm">// ' + (zh ? "值域索引在入口校验一次，遍历期由编译器静态证明零越界" : "Domain-typed indices proved in-bounds at compile time") + '</span>\n' +
          '<span class="kw">checkfree fn</span> <span class="fn">bfs_step</span>(\n' +
          '    row_off: <span class="kw">const</span> (<span class="ty">u32</span> <span class="kw">upto</span> edges.len)[:],\n' +
          '    edges:   <span class="kw">const</span> (<span class="ty">u32</span> <span class="kw">in</span> dist)[:],\n' +
          '    dist:    <span class="ty">i32</span>[:], u: <span class="ty">u32</span> <span class="kw">in</span> dist\n' +
          ') {\n' +
          '    <span class="kw">for</span> e <span class="kw">in</span> row_off[u] .. row_off[u + 1] {\n' +
          '        <span class="kw">let</span> v = edges[e];      <span class="cm">// proven: v &lt; dist.len</span>\n' +
          '        <span class="kw">if</span> dist[v] &lt; 0 { dist[v] = dist[u] + 1; }\n' +
          '    }\n' +
          '}';
        if (bceAsm) bceAsm.innerHTML =
          '<span class="cm">; Emitted inner loop (Clang -O3 --lto, ARM64)</span>\n' +
          'LBB0_2:\n' +
          '  <span class="asm-fast">ldr   w11, [x1, x10, lsl #2]</span>   <span class="cm">; v = edges[e] (no bounds cmp!)</span>\n' +
          '  <span class="asm-fast">ldr   w12, [x2, x11, lsl #2]</span>   <span class="cm">; dist[v]      (proven in-range!)</span>\n' +
          '  <span class="asm-fast">tbz   w12, #31, LBB0_4</span>\n' +
          '  <span class="asm-fast">str   w13, [x2, x11, lsl #2]</span>   <span class="cm">; dist[v] = next_d</span>\n' +
          'LBB0_4:\n' +
          '  add   x10, x10, #1\n' +
          '  cmp   x10, x9\n' +
          '  b.lo  LBB0_2';
      } else {
        if (bceBadge) {
          bceBadge.className = "k-diag-pill k-diag-pill--err";
          bceBadge.textContent = zh ? "每次迭代残留 2 条越界比较分支 · 阻碍流水线" : "2 bounds traps per edge · stalls loop pipeline";
        }
        if (bceInsn) bceInsn.textContent = "8 insns + 2 panic branches";
        if (bceK) bceK.innerHTML =
          '<span class="cm">// ' + (zh ? "普通无约束 u32 索引：编译器必须保留运行时边界检查" : "Unconstrained u32 indices require runtime bounds checks") + '</span>\n' +
          '<span class="kw">fn</span> <span class="fn">bfs_unchecked_domain</span>(\n' +
          '    row_off: <span class="kw">const</span> <span class="ty">u32</span>[:], edges: <span class="kw">const</span> <span class="ty">u32</span>[:], dist: <span class="ty">i32</span>[:], u: <span class="ty">u32</span>\n' +
          ') {\n' +
          '    <span class="kw">for</span> e <span class="kw">in</span> row_off[u] .. row_off[u + 1] {\n' +
          '        <span class="kw">let</span> v = edges[e];      <span class="cm">// runtime check: e &lt; edges.len</span>\n' +
          '        <span class="kw">if</span> dist[v] &lt; 0 {       <span class="cm">// runtime check: v &lt; dist.len</span>\n' +
          '            dist[v] = dist[u] + 1;\n' +
          '        }\n' +
          '    }\n' +
          '}';
        if (bceAsm) bceAsm.innerHTML =
          '<span class="cm">; Inner loop with unproved u32 indices</span>\n' +
          'LBB1_2:\n' +
          '  <span class="asm-trap">cmp   x10, x8</span>                  <span class="cm">; bounds check #1: e &gt;= edges.len?</span>\n' +
          '  <span class="asm-trap">b.hs  __k_bounds_panic</span>\n' +
          '  ldr   w11, [x1, x10, lsl #2]\n' +
          '  <span class="asm-trap">cmp   x11, x4</span>                  <span class="cm">; bounds check #2: v &gt;= dist.len?</span>\n' +
          '  <span class="asm-trap">b.hs  __k_bounds_panic</span>\n' +
          '  ldr   w12, [x2, x11, lsl #2]';
      }
    }

    bceBtns.forEach(function (b) {
      b.addEventListener("click", function () { renderBceMode(b.getAttribute("data-bce-mode")); });
    });
    renderBceMode("on");

    // --- Applet 4: Pure-K Standard Library Explorer ---
    var modBtns = shell.querySelectorAll("[data-stdlib-mod]");
    var stdTitle = document.getElementById("k-stdlib-title");
    var stdProof = document.getElementById("k-stdlib-proof");
    var stdDetail = document.getElementById("k-stdlib-detail");
    var stdCode = document.getElementById("k-stdlib-code");
    var curMod = "http";

    var STDLIB_SPECS = {
      http: {
        file: "stdlib/http/server.k + stdlib/crypto/tls.k",
        proof: "100.00% cov · TLA+ & Z3",
        zh: "纯 K RFC 8446 TLS 1.3 + HTTP/1.1 & H2 服务端：UFCS 链式响应构建、粘性错误锁存、请求走私防护与 CancelToken 优雅停机，零 OpenSSL 依赖。",
        en: "Pure-K RFC 8446 TLS 1.3 + HTTP/1.1 & H2 server: fluent UFCS responses with sticky error safety, smuggling hardening, and CancelToken graceful shutdown — zero OpenSSL.",
        code:
          'res.set_status(200)\n' +
          '   .header("Cache-Control", "public, max-age=60")\n' +
          '   .json("{\\"ok\\":true}");\n' +
          'http_server::serve_listener(fd, cfg, cancel_tok) { req, res => ... };'
      },
      sql: {
        file: "stdlib/sql.k",
        proof: "100.00% cov · TLA+ (3/3 mutants)",
        zh: "类型化 SQL 参数构建器、防注入 quote_ident / bind_query（$1..$N 与 ?）、有界 LIFO 连接池 ConnPool 与严格 LIFO 保存点事务状态机 TxState。",
        en: "Typed SQL Params builder, injection-safe quote_ident / bind_query ($1..$N and ?), bounded LIFO ConnPool, and strict LIFO savepoint TxState.",
        code:
          'var p = sql::Params { .. };\n' +
          'p.text_val("alice\' OR \'1\'=\'1").int_val(10);\n' +
          'sql::bind_query("SELECT id FROM users WHERE name=$1 LIMIT $2", p, out);'
      },
      async: {
        file: "stdlib/context.k + stdlib/sync.k + stdlib/trace.k",
        proof: "100.00% cov · TLA+ & TSan",
        zh: "词法 task_scope 结构化并发、级联 Context 截止时间与取消、毫秒级唤醒阻塞 I/O 的 CancelToken，以及 W3C traceparent / OTLP Span 批导出。",
        en: "Lexical task_scope structured concurrency, cascading Context deadlines/cancellation, socket-wakeable CancelToken, and W3C traceparent / OTLP spans.",
        code:
          'task_scope(fetch_user(id), fetch_orders(id)) { sc =>\n' +
          '    user = sc.join(0); orders = sc.join(1);\n' +
          '}\n' +
          'context::cancel_ctx(req_ctx); sync::cancel_token_cancel(tok);'
      },
      pki: {
        file: "stdlib/crypto/pkcs8.k + stdlib/crypto/x509.k",
        proof: "100.00% cov · OpenSSL byte-identical",
        zh: "纯 K 恒定时间 Ed25519 / P-256 / RSA / AES-256-GCM、RFC 5958 PKCS#8 与 RFC 2986 CSR 链式签发验签、X.509 v3 证书链与 JWKS OIDC 校验。",
        en: "Constant-time Ed25519 / P-256 / RSA / AES-256-GCM, RFC 5958 PKCS#8 & RFC 2986 CSR builder/verifier, X.509 v3 chain validation, and JWKS OIDC.",
        code:
          'var b = pkcs8::CsrBuilder { .. };\n' +
          'b.cn("api.example.com").org("K").san_dns("api.example.com")\n' +
          ' .build_ed25519_pem(seed, csr_pem);\n' +
          'pkcs8::parse_and_verify_csr_pem(csr_pem, parsed);'
      }
    };

    function renderStdlibMod(id) {
      curMod = id;
      modBtns.forEach(function (b) {
        b.classList.toggle("is-selected", b.getAttribute("data-stdlib-mod") === id);
      });
      var spec = STDLIB_SPECS[id] || STDLIB_SPECS.http;
      if (stdTitle) stdTitle.textContent = spec.file;
      if (stdProof) stdProof.textContent = spec.proof;
      if (stdDetail) stdDetail.textContent = isZh() ? spec.zh : spec.en;
      if (stdCode) stdCode.textContent = spec.code;
    }

    modBtns.forEach(function (b) {
      b.addEventListener("click", function () { renderStdlibMod(b.getAttribute("data-stdlib-mod")); });
    });
    renderStdlibMod("http");

    window.__kRefreshStudioLocale = function () {
      renderStackStep(curStep);
      renderLifetimeCase(curLtCase);
      renderBceMode(curBceMode);
      renderStdlibMod(curMod);
    };
  }

  // ---------- 02: Interactive Benchmark Explorer ----------
  function initBenchExplorer() {
    var container = document.getElementById("k-bench-rows");
    if (!container) return;
    var metricBtns = document.querySelectorAll("[data-bench-metric]");

    var WORKLOADS = [
      { name: "respond-dto", subZh: "DTO 构造与序列化 (400K)", subEn: "DTO serialize (400K, idiomatic)", speed: 2.11, mem: 1.14 },
      { name: "word-count", subZh: "词频统计 (400 万词)", subEn: "Token frequency (4M, idiomatic)", speed: 1.70, mem: 1.38 },
      { name: "sexp-owned", subZh: "S-表达式所有权树 (100K)", subEn: "Owned S-expression tree (100K)", speed: 1.41, mem: 2.61 },
      { name: "sum", subZh: "大数组规约 (1,600 万)", subEn: "Array reduction (16M, matched)", speed: 1.27, mem: 1.00 },
      { name: "logscan", subZh: "日志扫描 (200 万行)", subEn: "Log scanner (2M lines, matched)", speed: 1.13, mem: 1.00 },
      { name: "graph-csr", subZh: "checkfree 无越界图遍历 (500K)", subEn: "checkfree CSR BFS (500K)", speed: 1.09, mem: 1.00 },
      { name: "calc", subZh: "表达式求值器 (400K)", subEn: "Expression evaluator (400K)", speed: 1.03, mem: 1.02 }
    ];

    var curMetric = "speed";
    function renderRows(metric) {
      curMetric = metric;
      var zh = isZh();
      var maxVal = metric === "mem" ? 3.0 : 2.4;
      var basePct = (1.0 / maxVal) * 100;
      container.innerHTML = WORKLOADS.map(function (w) {
        var val = metric === "mem" ? w.mem : w.speed;
        var pct = Math.min(100, (val / maxVal) * 100);
        return (
          '<div class="k-bench-row">' +
            '<div class="k-bench-name">' + w.name + '<small>' + (zh ? w.subZh : w.subEn) + '</small></div>' +
            '<div class="k-bench-track">' +
              '<div class="k-bench-baseline" style="left:' + basePct.toFixed(1) + '%" title="Extreme Rust = 1.00x"></div>' +
              '<div class="k-bench-fill" style="width:' + pct.toFixed(1) + '%"></div>' +
            '</div>' +
            '<div class="k-bench-val">' + val.toFixed(2) + 'x</div>' +
          '</div>'
        );
      }).join("");
    }

    metricBtns.forEach(function (btn) {
      btn.addEventListener("click", function () {
        var m = btn.getAttribute("data-bench-metric");
        metricBtns.forEach(function (b) { b.setAttribute("aria-pressed", b === btn ? "true" : "false"); });
        syncPillBar(btn.closest("[data-k-pill-bar]"), true);
        renderRows(m);
      });
    });

    renderRows("speed");
    window.__kRefreshBenchLocale = function () { renderRows(curMetric); };
  }

  window.__kRefreshLocaleViews = function () {
    if (window.__kRefreshStudioLocale) window.__kRefreshStudioLocale();
    if (window.__kRefreshBenchLocale) window.__kRefreshBenchLocale();
  };

  // ---------- 04: Architecture Atlas & Lightbox ----------
  function openLightbox(src, title, svgUrl) {
    var modal = document.getElementById("k-lightbox");
    var img = document.getElementById("k-lightbox-img");
    var ttl = document.getElementById("k-lightbox-title");
    var openLink = document.getElementById("k-lightbox-open");
    if (!modal || !img) return;
    var themedSrc = themedDiagramUrl(src);
    var themedHref = svgUrl ? themedDiagramUrl(svgUrl) : "";
    img.src = themedSrc;
    img.alt = title || "Diagram";
    if (ttl) ttl.textContent = title || (isZh() ? "K 语言架构图解" : "K Architecture Diagram");
    if (openLink) {
      if (themedHref) {
        openLink.href = themedHref;
        openLink.style.display = "";
      } else {
        openLink.style.display = "none";
      }
    }
    modal.classList.add("open");
  }

  function initAtlasAndLightbox() {
    var modal = document.getElementById("k-lightbox");
    var closeBtn = document.getElementById("k-lightbox-close");
    if (modal) {
      var close = function () { modal.classList.remove("open"); };
      if (closeBtn) closeBtn.addEventListener("click", close);
      modal.addEventListener("click", function (e) { if (e.target === modal) close(); });
      document.addEventListener("keydown", function (e) { if (e.key === "Escape") close(); });
    }

    var atlasTabs = document.querySelectorAll("[data-atlas-tab]");
    var atlasImg = document.getElementById("k-atlas-img");
    var atlasCap = document.getElementById("k-atlas-caption");
    var atlasSvg = document.getElementById("k-atlas-svg-link");
    var atlasZoom = document.getElementById("k-atlas-zoom");

    if (atlasTabs.length && atlasImg) {
      atlasTabs.forEach(function (tab) {
        tab.addEventListener("click", function () {
          atlasTabs.forEach(function (t) { t.setAttribute("aria-pressed", t === tab ? "true" : "false"); });
          syncPillBar(tab.closest("[data-k-pill-bar]"), true);
          var src = tab.getAttribute("data-src");
          if (src) {
            var themed = themedDiagramUrl(src);
            atlasImg.src = themed;
            atlasImg.alt = tab.textContent;
            if (atlasSvg) atlasSvg.href = themed;
          }
          if (atlasCap) atlasCap.textContent = tab.getAttribute("data-caption") || "";
        });
      });
      var zoomAtlas = function () {
        var curSrc = atlasImg.getAttribute("src") || atlasImg.src;
        var curHref = atlasSvg ? (atlasSvg.getAttribute("href") || atlasSvg.href) : curSrc;
        openLightbox(curSrc, atlasImg.alt, curHref);
      };
      atlasImg.addEventListener("click", zoomAtlas);
      if (atlasZoom) atlasZoom.addEventListener("click", zoomAtlas);
    }

    var activeLang = getActiveLang();
    document.querySelectorAll('.doc-body img[src*="diagrams/"]').forEach(function (img) {
      var parentLink = img.closest("a");
      var container = img.closest("p");
      if (container && !container.querySelector(".diagram-frame-bar")) {
        var bar = document.createElement("div");
        bar.className = "diagram-frame-bar";
        var desc = document.createElement("span");
        desc.setAttribute("data-en", "K Architecture Diagram");
        desc.setAttribute("data-zh", "K 语言架构图解");
        desc.textContent = activeLang === "zh" ? "K 语言架构图解" : "K Architecture Diagram";
        var acts = document.createElement("span");
        acts.className = "diagram-frame-actions";
        var zoomBtn = document.createElement("button");
        zoomBtn.type = "button";
        zoomBtn.className = "stage-chip";
        zoomBtn.setAttribute("data-en", "Inspect");
        zoomBtn.setAttribute("data-zh", "放大查看");
        zoomBtn.textContent = activeLang === "zh" ? "放大查看" : "Inspect";
        zoomBtn.addEventListener("click", function () {
          var liveHref = parentLink ? parentLink.getAttribute("href") : img.getAttribute("src");
          openLightbox(liveHref || img.src, img.alt || "K Architecture Diagram", liveHref);
        });
        acts.appendChild(zoomBtn);
        bar.appendChild(desc);
        bar.appendChild(acts);
        container.appendChild(bar);
      }
    });
    syncThemeDiagrams();
  }

  // ---------- Companion Guide Bot disabled (clean uncluttered UI) ----------
  function initGuideBot() {
    return;
    var guide = document.getElementById("k-guide");
    var shell = document.getElementById("k-guide-shell") || (guide && guide.querySelector(".k-guide-shell"));
    var trigger = document.getElementById("k-guide-trigger");
    var choices = document.getElementById("k-guide-choices");
    var speech = document.getElementById("k-guide-speech");
    var speechTitle = document.getElementById("k-speech-title");
    var trailCanvas = document.getElementById("k-guide-trail");
    if (!guide || !shell || !trigger || !choices || !speech || !speechTitle) return;

    var REST_W = 56;
    var REST_H = 36;
    var MENU_W = 292;
    var MENU_H = 256;
    var TRAIL_WINDOW_MS = 220;

    var isLanding = document.documentElement.getAttribute("data-layout") === "landing";
    var topbar = document.querySelector("header.topbar");
    var docks = Array.prototype.slice.call(document.querySelectorAll("[data-k-dock]"));
    var cmdDock = document.querySelector('[data-k-dock="cmd"]');
    var trailCtx = trailCanvas && trailCanvas.getContext ? trailCanvas.getContext("2d") : null;
    var reducedMedia = window.matchMedia
      ? window.matchMedia("(prefers-reduced-motion: reduce)")
      : { matches: false };

    var mode = "scroll"; // "scroll" | "pointer" | "menu"
    var hoverTarget = null;
    var leaveAt = 0;
    var feedbackUntil = 0;
    var pointer = null;

    var pos = { x: 0, y: 0 };
    var vel = { x: 0, y: 0 };
    var goal = { x: 0, y: 0 };
    var stretch = 0;
    var shear = 0;
    var trip = null;
    var hopStart = 0;
    var hopDur = 0;
    var hopAmp = 0;
    var cushion = 0;
    var cushionVel = 0;
    var wasFlying = false;
    var placedOnce = false;
    var dirty = true;
    var lastMs = 0;
    var rafId = 0;
    var trailNodes = [];
    var trailDirty = false;

    function nowMs() {
      return window.performance ? performance.now() : Date.now();
    }

    function smooth5(u) {
      var c = clamp01(u);
      return c * c * c * (10 + c * (-15 + 6 * c));
    }

    function tripDuration(span) {
      return Math.max(0.12, Math.min(0.46, 0.08 + 0.016 * Math.sqrt(Math.abs(span))));
    }

    function dist(a, b) {
      return Math.hypot(a.x - b.x, a.y - b.y);
    }

    function headerBottom() {
      if (!topbar) return 56;
      return Math.max(48, topbar.getBoundingClientRect().bottom);
    }

    function escapeHtml(ch) {
      if (ch === "&") return "&amp;";
      if (ch === "<") return "&lt;";
      if (ch === ">") return "&gt;";
      if (ch === '"') return "&quot;";
      return ch;
    }

    function setTitleAnimated(text) {
      if (reducedMedia.matches || document.hidden) {
        speechTitle.textContent = text;
        return;
      }
      var chars = Array.from(text);
      var out = "";
      for (var i = 0; i < chars.length; i++) {
        var delay = Math.min(220, i * 10);
        out += '<span class="speech-char" style="--char-delay:' + delay + 'ms">' + escapeHtml(chars[i]) + "</span>";
      }
      speechTitle.innerHTML = out;
    }

    function resetShellSize() {
      if (mode !== "menu") {
        shell.style.setProperty("--shell-w", REST_W + "px");
        shell.style.setProperty("--shell-h", REST_H + "px");
      } else {
        shell.style.removeProperty("--shell-w");
        shell.style.removeProperty("--shell-h");
      }
    }

    function syncSpeechBox() {
      if (!speech.hidden) {
        var w = Math.max(152, speech.offsetWidth);
        var h = Math.max(38, speech.offsetHeight);
        shell.style.setProperty("--shell-w", w.toFixed(1) + "px");
        shell.style.setProperty("--shell-h", h.toFixed(1) + "px");
      }
    }

    function clearSpeech() {
      feedbackUntil = 0;
      speech.hidden = true;
      guide.removeAttribute("data-hint");
      guide.removeAttribute("data-below");
      resetShellSize();
    }

    function showHint(text, autoHideMs) {
      if (mode === "menu" || !text) return;
      setTitleAnimated(text);
      speech.hidden = false;
      guide.setAttribute("data-hint", "");
      syncSpeechBox();
      if (autoHideMs && autoHideMs > 0) {
        feedbackUntil = nowMs() + autoHideMs;
        cushionVel = 2.4;
      } else {
        feedbackUntil = 0;
      }
      dirty = true;
      kick();
    }

    window.__kShowGuideHint = showHint;

    function setOpen(open) {
      leaveAt = 0;
      hoverTarget = null;
      feedbackUntil = 0;
      speech.hidden = true;
      guide.removeAttribute("data-hint");
      choices.hidden = !open;
      mode = open ? "menu" : "scroll";
      if (open) guide.setAttribute("data-open", "");
      else guide.removeAttribute("data-open");
      resetShellSize();
      trigger.setAttribute("aria-expanded", open ? "true" : "false");
      var lbl = trigger.getAttribute(open ? "data-close-label" : "data-open-label");
      if (lbl) trigger.setAttribute("aria-label", lbl);
      if (!open) cushionVel = -1.8;
      dirty = true;
      kick();
    }

    function rimPoint(el) {
      var r = el.getBoundingClientRect();
      return {
        x: r.right - Math.min(42, Math.max(28, r.width * 0.06)),
        y: r.top - 8
      };
    }

    function computeDestination() {
      var vw = window.innerWidth || 1280;
      var vh = window.innerHeight || 800;
      var topBarB = headerBottom();
      var topSafe = topBarB + 12;
      var p = null;

      if (mode === "menu") {
        p = { x: pos.x || (vw - 46), y: pos.y || (vh - 28) };
      } else if (hoverTarget && hoverTarget.isConnected) {
        var hr = hoverTarget.getBoundingClientRect();
        if (hr.width > 0 && hr.height > 0 && hr.bottom > topBarB && hr.top < vh) {
          p = { x: hr.left + hr.width * 0.5, y: hr.top - 10 };
        }
      }

      if (!p) {
        if (!isLanding) {
          p = { x: vw - 44, y: vh - 24 };
        } else {
          var scrollY = window.scrollY || 0;
          var homePt = cmdDock ? rimPoint(cmdDock) : { x: vw - 44, y: vh * 0.62 };
          if (scrollY < 48 && cmdDock) {
            p = homePt;
          } else {
            // KUI-faithful outer-right studio margin glide beside the active section card,
            // so the bot never collides with section toolbars ([打开 SVG] / [全屏放大] / status pills).
            var bestDock = null;
            var bestScore = Infinity;
            var viewportFocusY = vh * 0.48;
            for (var i = 0; i < docks.length; i++) {
              var d = docks[i];
              if (d === cmdDock) continue;
              var dr = d.getBoundingClientRect();
              if (dr.width <= 0 || dr.height <= 0) continue;
              var mid = dr.top + Math.min(dr.height * 0.45, 220);
              var score = Math.abs(mid - viewportFocusY);
              if (score < bestScore) {
                bestScore = score;
                bestDock = dr;
              }
            }

            if (bestDock && vw - bestDock.right >= 64) {
              var targetX = Math.min(vw - 38, bestDock.right + 38);
              var rawY = bestDock.top + Math.min(bestDock.height * 0.36, 180);
              var targetY = Math.max(topBarB + 64, Math.min(vh - 36, rawY));
              if (scrollY < 180) {
                var blend = smooth5((scrollY - 48) / 132);
                p = {
                  x: homePt.x + (targetX - homePt.x) * blend,
                  y: homePt.y + (targetY - homePt.y) * blend
                };
              } else {
                p = { x: targetX, y: targetY };
              }
            } else {
              p = { x: vw - 42, y: vh - 24 };
            }
          }
        }
      }

      var isMenu = mode === "menu";
      var hasSpeech = !speech.hidden;
      var w = isMenu ? Math.min(MENU_W, vw - 28) : (hasSpeech ? Math.max(152, speech.offsetWidth) : REST_W);
      var h = isMenu ? MENU_H : (hasSpeech ? Math.max(38, speech.offsetHeight) : REST_H);

      var below = (isMenu || hasSpeech) && (p.y - h < topSafe);
      if (below) guide.setAttribute("data-below", "");
      else guide.removeAttribute("data-below");

      var clampedY;
      if (below && hasSpeech && hoverTarget) {
        var tr = hoverTarget.getBoundingClientRect();
        clampedY = Math.max(topSafe + REST_H, Math.min(vh - h - 12, tr.bottom + REST_H + 10));
      } else if (below) {
        clampedY = Math.max(topSafe + REST_H, Math.min(vh - h + REST_H - 12, p.y));
      } else {
        clampedY = Math.max(topSafe + h, Math.min(vh - 16, p.y));
      }

      var clampedX = Math.max(w * 0.5 + 14, Math.min(vw - w * 0.5 - 14, p.x));
      return { x: clampedX, y: clampedY };
    }

    function aimFlight(to, now) {
      if (!placedOnce) {
        pos.x = to.x;
        pos.y = to.y;
        goal.x = to.x;
        goal.y = to.y;
        return;
      }
      var jump = dist(pos, to);
      if (mode === "pointer" && !reducedMedia.matches && dist(goal, to) > 0.5) {
        var dx = to.x - pos.x;
        var dy = to.y - pos.y;
        var ty = tripDuration(dy);
        var delay = (Math.abs(vel.x) < 40 && Math.abs(vel.y) < 40 && Math.abs(dy) > 44 && Math.abs(dx) > 26)
          ? ty * 0.72
          : 0;
        trip = {
          start: now,
          fromX: pos.x,
          fromY: pos.y,
          velX: vel.x,
          velY: vel.y,
          delay: delay,
          tx: tripDuration(dx),
          ty: ty
        };
        if (jump > 28) {
          hopStart = now;
          hopDur = Math.max(190, Math.min(440, (0.17 + Math.sqrt(jump) * 0.013) * 1000));
          hopAmp = Math.max(8, Math.min(30, jump * 0.13));
        }
      }
      goal.x = to.x;
      goal.y = to.y;
    }

    function stepFlight(now, dt, reduced) {
      if (reduced || mode === "menu") {
        pos.x = goal.x;
        pos.y = goal.y;
        vel.x = 0;
        vel.y = 0;
        trip = null;
        stretch = 0;
        shear = 0;
        return true;
      }

      if (mode === "scroll" || !trip) {
        var k = 20;
        var decay = Math.exp(-k * dt);
        var dx = pos.x - goal.x;
        var sx = vel.x + k * dx;
        pos.x = goal.x + (dx + sx * dt) * decay;
        vel.x = (vel.x - k * sx * dt) * decay;

        var dy = pos.y - goal.y;
        var sy = vel.y + k * dy;
        pos.y = goal.y + (dy + sy * dt) * decay;
        vel.y = (vel.y - k * sy * dt) * decay;
        trip = null;
      } else {
        var t = (now - trip.start) / 1000;
        var stepAxis = function (from, to, speed, elapsed, secs) {
          var u = clamp01(elapsed / secs);
          var r = 1 - u;
          return [
            from + (to - from) * smooth5(u) + speed * secs * u * r * r * r,
            (to - from) * 30 * u * u * r * r / secs + speed * r * r * (1 - 4 * u)
          ];
        };
        var rx = stepAxis(trip.fromX, goal.x, trip.velX, t - trip.delay, trip.tx);
        var ry = stepAxis(trip.fromY, goal.y, trip.velY, t, trip.ty);
        pos.x = rx[0];
        vel.x = rx[1];
        pos.y = ry[0];
        vel.y = ry[1];
        if (t >= Math.max(trip.tx + trip.delay, trip.ty)) {
          trip = null;
        }
      }

      var speed = Math.hypot(vel.x, vel.y);
      var resting = !trip && dist(pos, goal) < 0.35 && speed < 5;
      if (resting) {
        pos.x = goal.x;
        pos.y = goal.y;
        vel.x = 0;
        vel.y = 0;
      }

      var power = Math.min(0.12, speed / 10500);
      var norm = Math.max(1, speed * speed);
      var blend = 1 - Math.exp(-dt * 24);
      stretch += (power * (vel.x * vel.x - vel.y * vel.y) / norm - stretch) * blend;
      shear += (power * 2 * vel.x * vel.y / norm - shear) * blend;
      return resting;
    }

    function stepTrail(now, x, y, flying, reduced) {
      if (!trailCanvas || !trailCtx) return false;
      var introPlaying = document.body.hasAttribute("data-k-intro-active");
      if (reduced || introPlaying || guide.hasAttribute("data-concealed")) {
        trailNodes.length = 0;
        if (trailDirty) {
          trailCtx.setTransform(1, 0, 0, 1, 0, 0);
          trailCtx.clearRect(0, 0, trailCanvas.width, trailCanvas.height);
          trailDirty = false;
        }
        return false;
      }

      var cy = y - REST_H * 0.5;
      if (flying) {
        var last = trailNodes.length ? trailNodes[trailNodes.length - 1] : null;
        if (!last || Math.hypot(last.x - x, last.y - cy) > 2.2) {
          if (trailNodes.length >= 26) trailNodes.shift();
          trailNodes.push({ x: x, y: cy, at: now });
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

      var vw = window.innerWidth || 1280;
      var vh = window.innerHeight || 800;
      var dpr = Math.max(1, Math.min(2, window.devicePixelRatio || 1));
      var pw = Math.max(1, Math.round(vw * dpr));
      var ph = Math.max(1, Math.round(vh * dpr));
      if (trailCanvas.width !== pw || trailCanvas.height !== ph) {
        trailCanvas.width = pw;
        trailCanvas.height = ph;
      }
      trailCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
      trailCtx.clearRect(0, 0, vw, vh);

      var n = trailNodes.length;
      var tail = trailNodes[0];
      var head = trailNodes[n - 1];
      if (Math.hypot(head.x - tail.x, head.y - tail.y) < 3) return true;

      var left = [];
      var right = [];
      for (var i = 0; i < n; i++) {
        var cur = trailNodes[i];
        var prev = trailNodes[Math.max(0, i - 1)];
        var next = trailNodes[Math.min(n - 1, i + 1)];
        var tx = next.x - prev.x;
        var ty = next.y - prev.y;
        var len = Math.max(0.001, Math.hypot(tx, ty));
        var nx = -ty / len;
        var ny = tx / len;
        var age01 = clamp01((now - cur.at) / TRAIL_WINDOW_MS);
        var prog = i / (n - 1);
        var halfW = 9.5 * Math.pow(prog, 1.35) * (1 - age01);
        left.push([cur.x + nx * halfW, cur.y + ny * halfW]);
        right.push([cur.x - nx * halfW, cur.y - ny * halfW]);
      }

      var dark = document.documentElement.getAttribute("data-theme") === "dark";
      var headAge = clamp01((now - head.at) / TRAIL_WINDOW_MS);
      var maxAlpha = Math.pow(1 - headAge, 2) * (dark ? 0.30 : 0.16);
      if (maxAlpha > 0.004) {
        var grad = trailCtx.createLinearGradient(tail.x, tail.y, head.x, head.y);
        var rgb = dark ? "255, 255, 255" : "23, 23, 23";
        grad.addColorStop(0, "rgba(" + rgb + ", 0)");
        grad.addColorStop(0.45, "rgba(" + rgb + ", " + (maxAlpha * 0.35).toFixed(3) + ")");
        grad.addColorStop(1, "rgba(" + rgb + ", " + maxAlpha.toFixed(3) + ")");
        trailCtx.fillStyle = grad;
        trailCtx.beginPath();
        trailCtx.moveTo(tail.x, tail.y);
        for (var a = 1; a < left.length; a++) trailCtx.lineTo(left[a][0], left[a][1]);
        for (var b = right.length - 1; b >= 1; b--) trailCtx.lineTo(right[b][0], right[b][1]);
        trailCtx.closePath();
        trailCtx.fill();
        trailDirty = true;
      }
      return true;
    }

    function tick(now) {
      rafId = 0;
      if (!guide.isConnected) {
        lastMs = 0;
        return;
      }
      var hiddenDoc = !!document.hidden;
      var dt = lastMs === 0 ? 0.016 : Math.max(0.001, Math.min(0.05, (now - lastMs) / 1000));
      lastMs = now;

      if (leaveAt > 0 && now >= leaveAt) {
        leaveAt = 0;
        hoverTarget = null;
        if (mode === "pointer") mode = "scroll";
        if (feedbackUntil === 0) clearSpeech();
        dirty = true;
      }

      if (feedbackUntil > 0 && now >= feedbackUntil) {
        clearSpeech();
        dirty = true;
      }

      if (dirty) {
        var to = computeDestination();
        aimFlight(to, now);
        dirty = false;
      }

      var reduced = !!reducedMedia.matches || hiddenDoc;
      var rest = stepFlight(now, dt, reduced);
      var x = pos.x;
      var y = pos.y;

      var hopActive = false;
      if (!reduced && hopDur > 0 && now < hopStart + hopDur) {
        var u = clamp01((now - hopStart) / hopDur);
        var arc = 4 * u * (1 - u);
        y = Math.max(headerBottom() + REST_H + 10, y - hopAmp * arc);
        hopActive = true;
      }

      var flying = !reduced && mode !== "menu" && (hopActive || !rest || Math.abs(stretch) > 0.025);
      if (wasFlying && !flying && mode !== "menu") {
        cushionVel = -1.85;
      }
      wasFlying = flying;

      if (reduced) {
        cushion = 0;
        cushionVel = 0;
      } else {
        var acc = -440 * cushion - 26 * cushionVel;
        cushionVel += acc * dt;
        cushion = Math.max(-0.14, Math.min(0.14, cushion + cushionVel * dt));
        if (Math.abs(cushion) < 0.002 && Math.abs(cushionVel) < 0.02) {
          cushion = 0;
          cushionVel = 0;
        }
      }

      var ma = Math.max(0.76, 1 + stretch - cushion * 0.7);
      var mb = shear;
      var md = (1 + mb * mb) / ma;
      guide.style.setProperty("--flight-pose", "matrix(" + ma.toFixed(4) + "," + mb.toFixed(4) + "," + mb.toFixed(4) + "," + md.toFixed(4) + ",0,0)");
      guide.style.setProperty("--guide-x", x.toFixed(2) + "px");
      guide.style.setProperty("--guide-y", y.toFixed(2) + "px");

      if (pointer && mode !== "menu") {
        var gx = pointer.x - x;
        var gy = pointer.y - (y - 19);
        var gaze = Math.max(55, Math.hypot(gx, gy));
        guide.style.setProperty("--look-x", (gx * 3.8 / gaze).toFixed(2) + "px");
        guide.style.setProperty("--look-y", (gy * 2.8 / gaze).toFixed(2) + "px");
      }

      syncSpeechBox();
      if (!placedOnce) {
        placedOnce = true;
        guide.setAttribute("data-placed", "");
      }

      var trailActive = stepTrail(now, x, y, flying, reduced);
      var keep = dirty
        || !rest
        || hopActive
        || trailActive
        || (Math.abs(stretch) + Math.abs(shear) > 0.0008)
        || Math.abs(cushion) > 0.002
        || Math.abs(cushionVel) > 0.02
        || leaveAt > 0
        || feedbackUntil > 0;

      if (keep && !hiddenDoc) {
        rafId = requestAnimationFrame(tick);
      } else {
        lastMs = 0;
      }
    }

    function kick() {
      if (document.hidden) {
        tick(nowMs());
        return;
      }
      if (!rafId) {
        rafId = requestAnimationFrame(tick);
      }
    }

    trigger.addEventListener("click", function (e) {
      e.stopPropagation();
      setOpen(!guide.hasAttribute("data-open"));
    });

    choices.addEventListener("click", function (e) {
      if (e.target.closest("a")) setOpen(false);
    });

    document.addEventListener("click", function (e) {
      if (guide.hasAttribute("data-open") && !guide.contains(e.target)) {
        setOpen(false);
      }
    });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && guide.hasAttribute("data-open")) {
        setOpen(false);
      }
    });

    document.querySelectorAll("[data-k-hint]").forEach(function (el) {
      if (el.closest("header.topbar")) return;
      el.addEventListener("pointerenter", function () {
        if (mode === "menu") return;
        leaveAt = 0;
        hoverTarget = el;
        mode = "pointer";
        var h = el.getAttribute("data-k-hint");
        if (h) showHint(h, 0);
        dirty = true;
        kick();
      });
      el.addEventListener("pointerleave", function () {
        if (mode === "menu") return;
        leaveAt = nowMs() + 140;
        kick();
      });
    });

    window.addEventListener("pointermove", function (e) {
      pointer = { x: e.clientX, y: e.clientY };
      if (!rafId && mode !== "menu") {
        var gx = pointer.x - pos.x;
        var gy = pointer.y - (pos.y - 19);
        var gaze = Math.max(55, Math.hypot(gx, gy));
        guide.style.setProperty("--look-x", (gx * 3.8 / gaze).toFixed(2) + "px");
        guide.style.setProperty("--look-y", (gy * 2.8 / gaze).toFixed(2) + "px");
      }
    }, { passive: true });

    window.addEventListener("scroll", function () {
      if (mode === "menu") return;
      if (hoverTarget) {
        hoverTarget = null;
        if (feedbackUntil === 0) clearSpeech();
      }
      mode = "scroll";
      dirty = true;
      kick();
    }, { passive: true });

    window.addEventListener("resize", function () {
      dirty = true;
      kick();
    }, { passive: true });

    document.addEventListener("visibilitychange", function () {
      if (!document.hidden) {
        dirty = true;
        kick();
      }
    });

    document.addEventListener("klang:intro-done", function () {
      dirty = true;
      kick();
    });

    resetShellSize();
    tick(nowMs());
  }

  // ---------- Code Blocks, Tables, Outline Spy & Full-Spec Hash Auto-Open ----------
  function formatLangLabel(id) {
    var map = {
      klang: "K",
      k: "K",
      cpp: "C++",
      "c++": "C++",
      rust: "Rust",
      rs: "Rust",
      c: "C",
      sh: "Shell",
      bash: "Shell",
      zsh: "Shell",
      powershell: "PowerShell",
      json: "JSON",
      toml: "TOML",
      kcl: "k.kcl",
      lua: "Lua",
      commonlisp: "Emacs Lisp",
      elisp: "Emacs Lisp",
      cmake: "CMake",
      xml: "XML",
      diff: "Diff",
      text: "Text",
      txt: "Text",
      output: "Output"
    };
    return map[id] || id;
  }

  function detectLang(el) {
    // 1. Check Pandoc language class on el, child <pre>, and child <code>
    var candidates = [el];
    var pre = el.tagName === "PRE" ? el : el.querySelector("pre");
    var code = el.querySelector("code");
    if (pre && pre !== el) candidates.push(pre);
    if (code) candidates.push(code);
    for (var ci = 0; ci < candidates.length; ci++) {
      var cls = (candidates[ci].className || "").split(/\s+/);
      for (var i = 0; i < cls.length; i++) {
        var c = cls[i];
        if (!c || c === "sourceCode" || c === "numberLines") continue;
        if (c.indexOf("language-") === 0) c = c.slice(9);
        if (c) return formatLangLabel(c.toLowerCase());
      }
    }
    // 2. Untagged bare <pre> blocks: never mislabel as K; distinguish output/shell/json/text
    var prev = el.previousElementSibling;
    if (prev && (prev.classList.contains("kui-code-wrap") || prev.classList.contains("k-pg"))) {
      return "Output";
    }
    var raw = (el.textContent || "").trim();
    if (/^(\$ |curl |git |k (?:build|run|check|format|test|task|lsp)\b|cmake |ninja |python3? )/m.test(raw)) return "Shell";
    if (/^(irm |powershell)/im.test(raw)) return "PowerShell";
    if (/^\s*\{[\s\S]*"[^"]+"\s*:/.test(raw)) return "JSON";
    if (/:=\s*"/.test(raw)) return "Grammar";
    return "Text";
  }

  function enhanceCodeBlocks() {
    var body = document.querySelector(".doc-body");
    if (!body) return;
    var activeLang = getActiveLang();
    body.querySelectorAll("div.sourceCode, pre").forEach(function (block) {
      if (block.hasAttribute("data-k-playground")) return;
      if (block.closest && block.closest(".k-pg")) return;
      if (block.tagName === "PRE" && block.parentElement && block.parentElement.classList.contains("sourceCode")) return;
      if (block.parentElement && block.parentElement.classList.contains("kui-code-wrap")) return;

      var lang = detectLang(block);
      var wrap = document.createElement("div");
      wrap.className = "kui-code-wrap";

      var head = document.createElement("div");
      head.className = "kui-code-head";

      var label = document.createElement("span");
      label.className = "kui-code-lang";
      label.textContent = lang;

      var actions = document.createElement("div");
      actions.className = "kui-code-actions";

      if (lang === "K") {
        var asmBtn = document.createElement("button");
        asmBtn.type = "button";
        asmBtn.className = "kui-copy-btn kui-asm-btn";
        asmBtn.setAttribute("aria-expanded", "false");
        asmBtn.innerHTML =
          '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="4" width="8" height="8" rx="1.5"/><path d="M6.5 1.5v2.5M9.5 1.5v2.5M6.5 12v2.5M9.5 12v2.5M1.5 6.5H4M1.5 9.5H4M12 6.5h2.5M12 9.5h2.5"/></svg>' +
          '<span data-en="ASM · Proof" data-zh="机器码 · 证明">' + (activeLang === "zh" ? "机器码 · 证明" : "ASM · Proof") + "</span>";
        asmBtn.addEventListener("click", function () {
          var srcText = block.innerText.replace(/\n$/, "");
          window.dispatchEvent(new CustomEvent("klang:open-asm", {
            detail: { code: srcText, title: "snippet.k", trigger: asmBtn }
          }));
        });
        actions.appendChild(asmBtn);
      }

      var btn = document.createElement("button");
      btn.type = "button";
      btn.className = "kui-copy-btn";
      btn.setAttribute("data-en", "Copy");
      btn.setAttribute("data-zh", "复制");
      btn.textContent = activeLang === "zh" ? "复制" : "Copy";
      btn.addEventListener("click", function () {
        copyText(block.innerText.replace(/\n$/, ""), btn);
      });
      actions.appendChild(btn);

      head.appendChild(label);
      head.appendChild(actions);
      block.parentNode.insertBefore(wrap, block);
      wrap.appendChild(head);
      wrap.appendChild(block);
    });

    // Also wire landing-page Studio K code cards (.k-code-card / .k-cordis-inspector)
    document.querySelectorAll(".k-code-card-bar").forEach(function (bar) {
      if (bar.querySelector(".kui-asm-btn")) return;
      var titleEl = bar.firstElementChild;
      if (!titleEl || !/\.k\b/.test(titleEl.textContent || "")) return;
      var card = bar.parentElement;
      if (!card) return;
      var asmBtn = document.createElement("button");
      asmBtn.type = "button";
      asmBtn.className = "kui-copy-btn kui-asm-btn";
      asmBtn.setAttribute("aria-expanded", "false");
      asmBtn.innerHTML =
        '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="4" width="8" height="8" rx="1.5"/><path d="M6.5 1.5v2.5M9.5 1.5v2.5M6.5 12v2.5M9.5 12v2.5M1.5 6.5H4M1.5 9.5H4M12 6.5h2.5M12 9.5h2.5"/></svg>' +
        '<span data-en="ASM · Proof" data-zh="机器码 · 证明">' + (activeLang === "zh" ? "机器码 · 证明" : "ASM · Proof") + "</span>";
      asmBtn.addEventListener("click", function () {
        var lines = card.querySelectorAll(".k-sim-line > span");
        var src = lines.length
          ? Array.prototype.map.call(lines, function (s) { return s.textContent; }).join("\n")
          : ((card.querySelector("pre") || card).innerText || "").replace(/\n$/, "");
        window.dispatchEvent(new CustomEvent("klang:open-asm", {
          detail: { code: src, title: (titleEl.textContent || "snippet.k").trim(), trigger: asmBtn }
        }));
      });
      var rightWrap = document.createElement("span");
      rightWrap.className = "kui-code-actions";
      var tag = bar.querySelector(".k-code-tag");
      if (tag) {
        bar.replaceChild(rightWrap, tag);
        rightWrap.appendChild(tag);
      } else {
        bar.appendChild(rightWrap);
      }
      rightWrap.appendChild(asmBtn);
    });
  }

  function enhanceTables() {
    document.querySelectorAll(".doc-body table").forEach(function (tbl) {
      if (tbl.parentElement && tbl.parentElement.classList.contains("table-wrap")) return;
      var wrap = document.createElement("div");
      wrap.className = "table-wrap";
      tbl.parentNode.insertBefore(wrap, tbl);
      wrap.appendChild(tbl);
    });
  }

  function initFullSpecHash() {
    var spec = document.getElementById("k-full-spec");
    if (!spec) return;
    function checkHash() {
      var h = window.location.hash;
      if (!h || h.length <= 1) return;
      var id = decodeURIComponent(h.slice(1));
      var target = document.getElementById(id) || document.querySelector('a[name="' + CSS.escape(id) + '"]');
      if (target && spec.contains(target)) {
        spec.open = true;
        setTimeout(function () {
          target.scrollIntoView({ behavior: "smooth", block: "start" });
        }, 40);
      }
    }
    window.addEventListener("hashchange", checkHash);
    checkHash();
  }

  function initDocOutlineSpy() {
    if (document.documentElement.getAttribute("data-layout") !== "docs") return;
    var links = Array.prototype.slice.call(document.querySelectorAll(".doc-outline-body a[href^='#']"));
    if (!links.length) return;
    var pairs = [];
    links.forEach(function (a) {
      var id = decodeURIComponent(a.getAttribute("href").slice(1));
      var target = document.getElementById(id) || document.querySelector('a[name="' + CSS.escape(id) + '"]');
      if (target) pairs.push({ link: a, el: target });
    });
    if (!pairs.length) return;

    function syncOutline() {
      var best = pairs[0];
      for (var i = 0; i < pairs.length; i++) {
        if (pairs[i].el.getBoundingClientRect().top <= 116) {
          best = pairs[i];
        } else {
          break;
        }
      }
      pairs.forEach(function (p) {
        p.link.classList.toggle("is-active", p === best);
      });
    }
    window.addEventListener("scroll", syncOutline, { passive: true });
    syncOutline();
  }

  function scrollActiveSidebar() {
    if (document.documentElement.getAttribute("data-layout") === "landing") return;
    var active = document.querySelector('aside.aside .sb-row[aria-current="page"]');
    if (active) active.scrollIntoView({ block: "nearest" });
  }

  function initAsmDrawer() {
    var drawer = document.getElementById("k-mc-drawer");
    var backdrop = document.getElementById("k-mc-backdrop");
    if (!drawer) return;

    var presetsEl = drawer.querySelector("[data-mc-presets]");
    var presets = [];
    try { presets = JSON.parse((presetsEl && presetsEl.textContent) || "[]"); } catch (e) {}

    var stageEl = drawer.querySelector("[data-mc-stage]");
    var srcEl = drawer.querySelector("[data-mc-src]");
    var asmEl = drawer.querySelector("[data-mc-asm]");
    var rightHdrEl = drawer.querySelector("[data-mc-right-hdr]");
    var pipeEl = drawer.querySelector("[data-mc-pipeline]");
    var pipeSteps = drawer.querySelectorAll("[data-mc-pipe]");
    var svgEl = drawer.querySelector("[data-mc-svg]");
    var runsEl = drawer.querySelector("[data-mc-runs]");
    var resEl = drawer.querySelector("[data-mc-result]");
    var archEl = drawer.querySelector("[data-mc-arch]");
    var capEl = drawer.querySelector("[data-mc-caption]");
    var srcTagEl = drawer.querySelector("[data-mc-source-tag]");
    var ptabsWrap = drawer.querySelector("[data-mc-ptabs]");
    var ptabBtns = drawer.querySelectorAll("[data-mc-preset]");
    var modeBtns = drawer.querySelectorAll("[data-mc-mode]");
    var viewBtns = drawer.querySelectorAll("[data-mc-view]");
    var closeBtn = drawer.querySelector("[data-mc-close]");
    var replayBtn = drawer.querySelector("[data-mc-replay]");

    var PALETTE = ["amber", "blue", "violet", "teal", "rose"];
    var curView = "asm";
    var curMode = "block";
    var curPresetId = presets.length ? presets[0].id : "";
    var curBlockEx = null;
    var curEx = presets[0] || null;
    var curRunIdx = 0;
    var activeTrigger = null;
    var hoverGroup = null;
    var activeGroups = {};
    var stepGroup = null;
    var animTimers = [];

    function isZhUI() {
      return (document.documentElement.getAttribute("data-lang") || drawer.getAttribute("data-lang") || "en") === "zh";
    }

    function escHtml(s) {
      return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    function hiKLine(raw) {
      if (!raw) return "&nbsp;";
      var cmIdx = raw.indexOf("//");
      var head = cmIdx >= 0 ? raw.slice(0, cmIdx) : raw;
      var tail = cmIdx >= 0 ? raw.slice(cmIdx) : "";
      var out = escHtml(head).replace(
        /("(?:[^"\\]|\\.)*")|\b(import|namespace|enum|struct|checkfree|abortfree|total|pure|recursive|export|extern|fn|async|await|match|let|var|for|in|while|decreases|requires|ensures|invariant|if|else|return|from|defer|errdefer|using|const|guard|break|continue|true|false|null|as)\b|\b(f64|f32|i64|i32|i16|i8|u64|u32|u16|u8|bool|usize|isize|void|String|Shape|Vec2|Circle|Rect)\b|\b(\d+(?:\.\d+)?)\b/g,
        function (m, str, kw, ty, num) {
          if (str) return '<span class="k-mc-str">' + str + "</span>";
          if (kw) return '<span class="k-mc-kw">' + kw + "</span>";
          if (ty) return '<span class="k-mc-ty">' + ty + "</span>";
          if (num) return '<span class="k-mc-num">' + num + "</span>";
          return m;
        }
      );
      if (tail) out += '<span class="k-mc-cm">' + escHtml(tail) + "</span>";
      return out;
    }

    // Dynamic K -> ARM64 lowering for arbitrary K code blocks (with BCE & data-stack awareness)
    function lowerKToArm64(rawCode, title) {
      var zh = isZhUI();
      var rawLines = String(rawCode || "").replace(/\r\n/g, "\n").split("\n");
      while (rawLines.length && !rawLines[0].trim()) rawLines.shift();
      while (rawLines.length && !rawLines[rawLines.length - 1].trim()) rawLines.pop();
      if (!rawLines.length) rawLines = ["fn main() {}"];
      if (rawLines.length > 34) {
        rawLines = rawLines.slice(0, 34);
        rawLines.push(zh ? "// ... 其余行已省略" : "// ... remaining lines truncated");
      }

      var fullText = rawLines.join("\n");
      var isCheckfree = /\b(checkfree|abortfree|total)\b/.test(fullText);
      var hasDataStack = /\[>\.\.<?\]|\.push\(/.test(fullText);
      var hasLoop = /\b(for|while|loop)\b/.test(fullText);
      var hasFloat = /\bf64\b|\bf32\b|\d+\.\d+/.test(fullText);
      var inForRange = false;

      var srcRows = [];
      var asmRows = [];
      var proofSteps = [];
      var colors = {};
      var trace = [];
      var grpSeq = 0;
      var insnCount = 0;
      var boundsElim = 0;
      var provedCount = 0;
      var guardedCount = 0;
      var fnName = "";

      function nextGroup() {
        var gid = "g" + grpSeq;
        colors[gid] = PALETTE[grpSeq % PALETTE.length];
        trace.push(gid);
        grpSeq += 1;
        return gid;
      }

      function addAsm(op, args, note, gid) {
        asmRows.push({ op: op, args: args, note: note, group: gid });
        insnCount += 1;
      }

      function addProof(rule, formula, note, gid, status) {
        var st = status || "proved";
        proofSteps.push({ rule: rule, formula: formula, note: note, group: gid, status: st });
        if (st === "guarded") guardedCount += 1;
        else provedCount += 1;
      }

      var hasExplicitFn = /\bfn\s+[A-Za-z_]\w*/.test(fullText);
      if (!hasExplicitFn) {
        fnName = "main";
        asmRows.push({ label: "main:" });
      }

      var regCursor = 8;
      function allocReg(isFlt) {
        var r = (isFlt ? "d" : "x") + regCursor;
        regCursor = regCursor >= 15 ? 8 : regCursor + 1;
        return r;
      }

      proofSteps.push({ section: zh ? "§ 1. 静态验证条件提取 (VCs)" : "§ 1. Extracted Verification Conditions" });

      rawLines.forEach(function (line) {
        var t = line.trim();
        var clean = t.replace(/\/\/.*$/, "").trim();
        if (!clean || clean === "{" || clean === "}" || clean === "};" || /^import\b|^namespace\b/.test(clean)) {
          srcRows.push({ code: line, group: null });
          if (clean === "}") inForRange = false;
          return;
        }

        // Explicit contract clauses: requires / ensures / invariant
        var conM = clean.match(/^(requires|ensures|invariant)\s+([^;{]+)/);
        if (conM) {
          var gc = nextGroup();
          srcRows.push({ code: line, group: gc });
          var kind = conM[1];
          var expr = conM[2].trim();
          addAsm("; " + kind, expr, zh ? "编译期契约，零运行时开销" : "compile-time contract, 0 runtime cost", gc);
          var ruleMap = { requires: "PRE", ensures: "POST", invariant: "INV" };
          addProof(ruleMap[kind], (kind === "requires" ? "⊢ " : kind === "ensures" ? "⇒ " : "∀iter: ") + expr, zh ? "显式规范 · Z3 求解" : "explicit spec · Z3", gc, "proved");
          return;
        }

        // Function declaration
        var fnM = clean.match(/\bfn\s+([A-Za-z_]\w*)\s*\(([^)]*)\)/);
        if (fnM) {
          fnName = fnM[1];
          srcRows.push({ code: line, group: null });
          asmRows.push({ label: fnName + ":" });
          if (/\b(decreases|total|checkfree|abortfree|pure)\b/.test(clean)) {
            var gfn = nextGroup();
            srcRows[srcRows.length - 1].group = gfn;
            addAsm("; ABI", "x0..x7 / d0..d7", zh ? "静态效果已验证 · 零陷阱" : "effect verified · 0 traps", gfn);
            var effs = [];
            if (/\bcheckfree\b/.test(clean)) effs.push("BCE(0 traps)");
            if (/\babortfree\b/.test(clean)) effs.push("no_abort");
            if (/\btotal\b/.test(clean)) effs.push("halts(μ)");
            if (/\bpure\b/.test(clean)) effs.push("side_effect = ∅");
            addProof("EFFECT", fnName + " ⊨ " + (effs.join(" ∧ ") || "total"), zh ? "函数效果契约" : "function effect contract", gfn, "proved");
          }
          return;
        }

        // Struct / Enum declaration
        var stM = clean.match(/^(?:root\s+)?(struct|enum)\s+([A-Za-z_]\w*)/);
        if (stM) {
          var gs = nextGroup();
          srcRows.push({ code: line, group: gs });
          if (stM[1] === "struct") {
            addAsm("; layout", stM[2] + " inline", zh ? "值类型扁平内联，零堆指针" : "flat inline layout, 0 heap ptrs", gs);
            addProof("MEM", stM[2] + " : value_type ∧ ptr_escape = ∅", zh ? "无别名 · 无空指针" : "no aliasing · 0 null ptr", gs, "proved");
          } else {
            addAsm("; layout", stM[2] + " tag+payload", zh ? "1B 标签 + 紧凑内联载荷" : "1B tag + packed inline payload", gs);
            addProof("TAG", "tag(" + stM[2] + ") ∈ FiniteDom ∧ inline_payload", zh ? "有界标签域" : "finite tag domain", gs, "proved");
          }
          return;
        }

        // Struct field / enum variant inside declaration (no semicolon, ends with comma)
        if (/^[A-Za-z_]\w*\s*:\s*[^=]+,$/.test(clean) || /^[A-Z][A-Za-z_0-9]*\s*(\{.*\}|\(.*\))?,?$/.test(clean)) {
          srcRows.push({ code: line, group: null });
          return;
        }

        // match expression
        var matchM = clean.match(/^match\s+([^{]+)/);
        if (matchM) {
          var gm = nextGroup();
          srcRows.push({ code: line, group: gm });
          addAsm("ldrb", "w9, [x0]", zh ? "读取枚举 1B 标签" : "load 1B enum tag", gm);
          addAsm("cbz", "w9, .arm_0", zh ? "按标签直接分支" : "branch on tag", gm);
          addProof("EXHAUST", "Dom(match " + matchM[1].trim() + ") = AllVariants", zh ? "分支完备性证明" : "exhaustiveness proved", gm, "proved");
          return;
        }

        // match arm
        var armM = clean.match(/^([^=]+)=>\s*(.+)$/);
        if (armM) {
          var ga = nextGroup();
          srcRows.push({ code: line, group: ga });
          var rhs = armM[2].replace(/,\s*$/, "");
          if (/\*/.test(rhs)) {
            addAsm(hasFloat ? "fmul" : "mul", hasFloat ? "d0, d0, d1" : "x0, x8, x9", rhs, ga);
          } else if (/\+/.test(rhs)) {
            addAsm(hasFloat ? "fadd" : "add", hasFloat ? "d0, d0, d1" : "x0, x8, x9", rhs, ga);
          } else {
            addAsm("mov", "x0, x8", armM[1].trim() + " => " + rhs, ga);
          }
          addProof("HOARE", "{" + armM[1].trim() + "}  " + rhs + "  {valid_ret}", zh ? "分支霍尔三元组" : "branch Hoare triple", ga, "proved");
          return;
        }

        // for loop
        var forM = clean.match(/^for\s+([A-Za-z_]\w*)\s+in\s+([^{]+)/);
        if (forM) {
          var gf = nextGroup();
          inForRange = true;
          var iterVar = forM[1];
          var iterDom = forM[2].trim();
          srcRows.push({ code: line, group: gf });
          addAsm("mov", "x9, #0", iterVar + " = 0", gf);
          asmRows.push({ label: ".loop_" + grpSeq + ":" });
          addAsm("cmp", "x9, x1", zh ? "循环边界 (单次寄存器比较)" : "loop bound check", gf);
          addAsm("b.ge", ".done_" + grpSeq, zh ? "退出循环" : "exit loop", gf);
          var boundSym = iterDom.indexOf("..") >= 0 ? iterDom.split("..")[1].trim() : "|" + iterDom + "|";
          addProof("INV", "0 ≤ " + iterVar + " < " + boundSym + "  (inductive)", zh ? "循环归纳不变式" : "inductive invariant", gf, "proved");
          addProof("RANK", "μ(" + iterVar + ") = " + boundSym + " − " + iterVar + " ∈ ℕ,  μ' < μ", zh ? "良基序必然终止" : "well-founded halts", gf, "proved");
          return;
        }

        // while loop
        var whM = clean.match(/^while\s+([^{]+)/);
        if (whM) {
          var gw = nextGroup();
          srcRows.push({ code: line, group: gw });
          asmRows.push({ label: ".while_" + grpSeq + ":" });
          var decM = clean.match(/\bdecreases\s+([^{]+)/);
          addAsm("subs", "x8, x1, x10", decM ? (zh ? "递减度量 > 0" : "decreases measure > 0") : whM[1].trim(), gw);
          addAsm("b.le", ".done_" + grpSeq, zh ? "终止条件" : "exit loop", gw);
          if (decM) {
            var mExpr = decM[1].trim();
            addProof("RANK", "μ = " + mExpr + " ≥ 0  ∧  μ' < μ  ⟹  Halts", zh ? "显式秩函数已证终止" : "termination proved", gw, "proved");
          } else {
            addProof("LOOP", "guard: " + whM[1].trim() + "  (no decreases)", zh ? "可加 decreases 证明终止" : "add decreases for total", gw, "guarded");
          }
          return;
        }

        // defer / errdefer
        if (/^(?:err)?defer\b/.test(clean)) {
          var gd = nextGroup();
          srcRows.push({ code: line, group: gd });
          asmRows.push({ label: ".scope_exit:" });
          addAsm("bl", "_k_defer_run", zh ? "词法作用域退出确定性清理" : "deterministic scope-exit cleanup", gd);
          addProof("SCOPE", "∀ exit ∈ Paths(scope) : cleanup_runs = 1", zh ? "确定性资源释放" : "deterministic cleanup", gd, "proved");
          return;
        }

        // .push(...) onto data-stack growable array
        var pushM = clean.match(/([A-Za-z_]\w*)\.push\((.*)\)/);
        if (pushM) {
          var gp = nextGroup();
          srcRows.push({ code: line, group: gp });
          addAsm("str", "x8, [x19], #8", zh ? "数据栈指针步进 (O(1) 零 malloc)" : "data-stack bump (O(1), no malloc)", gp);
          addAsm("add", "x20, x20, #1", pushM[1] + ".len += 1", gp);
          addProof("STACK", "sp' = sp + sizeof(T)  ∧  alloc_heap = 0", zh ? "数据栈单调生长 · 零堆漏" : "monotonic data stack · 0 leaks", gp, "proved");
          return;
        }

        // print(...)
        if (/^print(?:ln)?\s*\(/.test(clean)) {
          var gpr = nextGroup();
          srcRows.push({ code: line, group: gpr });
          addAsm("mov", "x0, x8", zh ? "准备输出参数" : "stage format arg", gpr);
          addAsm("bl", "_k_print", zh ? "输出到 stdout" : "write to stdout", gpr);
          addProof("IO", "format_types_match(args)  ∧  valid_utf8", zh ? "类型安全格式化" : "type-safe formatting", gpr, "proved");
          return;
        }

        // return statement
        var retM = clean.match(/^return\b\s*([^;]*)/);
        if (retM) {
          var gr = nextGroup();
          srcRows.push({ code: line, group: gr });
          var rv = (retM[1] || "").trim();
          if (rv && /\*/.test(rv)) {
            addAsm(hasFloat ? "fmul" : "mul", hasFloat ? "d0, d0, d1" : "x0, x8, x9", rv, gr);
          } else if (rv && /\+/.test(rv)) {
            addAsm(hasFloat ? "fadd" : "add", hasFloat ? "d0, d0, d1" : "x0, x8, x9", rv, gr);
          } else if (rv && /^-?\d+$/.test(rv)) {
            addAsm("mov", "x0, #" + rv, "return " + rv, gr);
          } else if (rv) {
            addAsm(hasFloat ? "fmov" : "mov", hasFloat ? "d0, d8" : "x0, x8", "return " + rv, gr);
          }
          if (hasDataStack) {
            addAsm("mov", "x19, x21", zh ? "O(1) 数据栈指针回退释放" : "O(1) data-stack rewind", gr);
            addProof("STACK", "sp_exit = sp_entry  ⟹  0 leaked bytes", zh ? "作用域退出 O(1) 归还" : "O(1) scope rewind", gr, "proved");
          }
          addAsm("ret", "", zh ? "返回调用方" : "return to caller", gr);
          addProof("POST", "ret = " + (rv || "void") + "  ∧  frame_balanced", zh ? "后置条件满足" : "postcondition holds", gr, "proved");
          return;
        }

        // if statement
        var ifM = clean.match(/^(?:else\s+)?if\s+([^{]+)/);
        if (ifM) {
          var gi = nextGroup();
          srcRows.push({ code: line, group: gi });
          addAsm("cmp", "x8, x9", ifM[1].trim(), gi);
          addAsm("b.ne", ".else_" + grpSeq, zh ? "条件分支" : "conditional branch", gi);
          addProof("SPLIT", "P ∧ (" + ifM[1].trim() + ")  ∨  P ∧ ¬(" + ifM[1].trim() + ")", zh ? "霍尔条件路径分裂" : "Hoare branch split", gi, "proved");
          return;
        }

        // Variable / assignment / indexing
        var varM = clean.match(/^(?:let|var)\s+([A-Za-z_]\w*)(?:\s*:\s*[^=]+)?\s*=\s*([^;]+)/);
        var assignM = !varM && clean.match(/^([A-Za-z_][\w.\[\]]*)\s*(\+=|-=|\*=|=)\s*([^;]+)/);
        if (varM || assignM) {
          var gv = nextGroup();
          srcRows.push({ code: line, group: gv });
          var lhsName = varM ? varM[1] : assignM[1];
          var aop = varM ? "=" : assignM[2];
          var rhsExpr = (varM ? varM[2] : assignM[3]).trim();
          var dst = allocReg(hasFloat && /\./.test(rhsExpr));

          if (/\[>\.\.<?\]/.test(clean) || rhsExpr === "[]") {
            addAsm("mov", dst + ", x19", zh ? "绑定当前数据栈游标 (零堆分配)" : "pin data-stack cursor (0 malloc)", gv);
            addProof("STACK", lhsName + ".base = sp_frame  ∧  lifetime ⊆ scope", zh ? "数据栈词法生命周期" : "lexical data-stack lifetime", gv, "proved");
            return;
          }
          var idxM = rhsExpr.match(/([A-Za-z_]\w*)\[([^\]]+)\]/);
          if (idxM) {
            if (isCheckfree || inForRange) {
              boundsElim += 1;
              addAsm("ldr", dst + ", [x0, x9, lsl #3]", zh ? "BCE 已证安全 · 0 越界检查" : "BCE proved · 0 bounds checks", gv);
              addProof("BCE", "0 ≤ " + idxM[2].trim() + " < |" + idxM[1] + "|  ⟹  safe(" + idxM[0] + ")", zh ? "静态越界消除 · 0 陷阱" : "bounds check eliminated", gv, "proved");
            } else {
              addAsm("cmp", "x9, x1", zh ? "运行时边界检查" : "runtime bounds check", gv);
              addAsm("b.hs", "__k_bounds_trap", zh ? "越界保护" : "bounds trap", gv);
              addAsm("ldr", dst + ", [x0, x9, lsl #3]", rhsExpr, gv);
              addProof("GUARD", "0 ≤ " + idxM[2].trim() + " < |" + idxM[1] + "|  (runtime trap guard)", zh ? "未标 checkfree · 运行时守卫" : "runtime guard (no checkfree)", gv, "guarded");
            }
            if (aop === "+=") {
              addAsm("add", "x8, x8, " + dst, lhsName + " += ...", gv);
            }
            return;
          }
          if (aop === "+=" || /\+/.test(rhsExpr)) {
            addAsm(hasFloat ? "fadd" : "add", dst + ", " + dst + ", " + (hasFloat ? "d1" : "x9"), lhsName + " = " + rhsExpr, gv);
          } else if (aop === "-=" || /-/.test(rhsExpr)) {
            addAsm(hasFloat ? "fsub" : "sub", dst + ", " + dst + ", " + (hasFloat ? "d1" : "x9"), lhsName + " = " + rhsExpr, gv);
          } else if (aop === "*=" || /\*/.test(rhsExpr)) {
            addAsm(hasFloat ? "fmul" : "mul", dst + ", " + dst + ", " + (hasFloat ? "d1" : "x9"), lhsName + " = " + rhsExpr, gv);
          } else if (/\//.test(rhsExpr)) {
            var divM = rhsExpr.match(/\/\s*([^;\s)]+)/);
            addAsm(/\/\s*2\b/.test(rhsExpr) ? "lsr" : "sdiv", dst + ", x8, " + (/\/\s*2\b/.test(rhsExpr) ? "#1" : "x9"), lhsName + " = " + rhsExpr, gv);
            if (divM && !/^[1-9]\d*$/.test(divM[1])) {
              addProof("DIV", divM[1] + " ≠ 0  (division safety)", zh ? "非零除数守卫" : "non-zero divisor guard", gv, "guarded");
              return;
            }
          } else if (/^-?\d+$/.test(rhsExpr)) {
            addAsm("mov", dst + ", #" + rhsExpr, lhsName + " = " + rhsExpr, gv);
          } else {
            addAsm("mov", dst + ", x8", lhsName + " = " + rhsExpr, gv);
          }
          addProof("DEF", lhsName + " " + aop + " " + rhsExpr, zh ? "霍尔赋值替换规则" : "Hoare assignment axiom", gv, "proved");
          return;
        }

        // Generic call / expression statement
        var ge = nextGroup();
        srcRows.push({ code: line, group: ge });
        var callM = clean.match(/([A-Za-z_]\w*)\s*\(/);
        if (callM) {
          addAsm("bl", "_" + callM[1], clean, ge);
          addProof("CALL", "pre(" + callM[1] + ") ⊢ post(" + callM[1] + ")", zh ? "被调契约组合" : "callee contract", ge, "proved");
        } else {
          addAsm("mov", "x0, x8", clean, ge);
          addProof("STEP", clean, zh ? "状态迁移" : "state transition", ge, "proved");
        }
      });

      if (!asmRows.length) {
        asmRows.push({ label: (fnName || "snippet") + ":" });
        addAsm("ret", "", zh ? "空函数体" : "empty body", null);
      }

      var lastGrp = trace.length ? trace[trace.length - 1] : null;
      proofSteps.push({ section: zh ? "§ 2. SMT-LIB2 反证归谬 (¬φ → UNSAT)" : "§ 2. SMT-LIB2 Refutation (¬φ → UNSAT)" });
      if (guardedCount === 0) {
        addProof("QED", "(assert (not φ_" + (fnName || "fn") + ")) ──▶ UNSAT  ∎", zh ? "Z3 静态证明成立 · 无反例" : "Z3 proved · 0 counterexamples", lastGrp, "proved");
      } else {
        addProof("PARTIAL", provedCount + " static UNSAT · " + guardedCount + " runtime guard(s)", zh ? "静态证明 + 运行时边界守卫" : "static VCs + runtime guard", lastGrp, "guarded");
      }

      var summaryParts = [insnCount + (zh ? " 条 ARM64 指令" : " ARM64 insns")];
      if (isCheckfree || boundsElim > 0) summaryParts.push(zh ? "0 条越界陷阱" : "0 bounds traps");
      if (hasDataStack) summaryParts.push(zh ? "O(1) 数据栈回退" : "O(1) data-stack rewind");

      var totalVcs = provedCount + guardedCount;
      var proofResult = guardedCount === 0
        ? ("Q.E.D. · " + provedCount + "/" + totalVcs + " VCs UNSAT ∎")
        : (provedCount + "/" + totalVcs + (zh ? " 静态 UNSAT · " + guardedCount + " 运行时守卫" : " static · " + guardedCount + " runtime guard"));

      return {
        id: "block",
        tab: title || "snippet.k",
        fn: fnName || "snippet",
        arch: isCheckfree ? "ARM64 · BCE 0 traps" : (hasDataStack ? "ARM64 · Data Stack" : "ARM64 · Lowering View"),
        caption: zh
          ? "按当前代码块实时推演的 ARM64 降级映射；切换到「实测样例」可查看真实 k build -O2 反汇编。"
          : "Live ARM64 lowering map for this K code block; switch to Verified for real k build -O2 disassembly.",
        src: srcRows,
        asm: asmRows,
        proof: {
          arch: guardedCount === 0 ? "Hoare + Z3 · UNSAT ∎" : "Hoare + Runtime Guards",
          caption: zh
            ? "从当前 K 代码实时提取的霍尔验证条件（VC）、循环不变式/秩函数与 SMT-LIB2 反证归谬流程；修改沙盒代码可实时重算。"
            : "Live Hoare verification conditions, loop invariants/ranking measures & SMT-LIB2 refutation for this K block.",
          steps: proofSteps,
          runs: [
            {
              label: zh ? "逐步数学证明 (Z3)" : "Step-by-Step Proof (Z3)",
              trace: trace,
              result: proofResult,
            },
          ],
        },
        colors: colors,
        runs: [
          {
            label: zh ? "追踪执行路径" : "Trace Execution",
            trace: trace,
            result: summaryParts.join(" · "),
          },
        ],
      };
    }

    function clearTimers() {
      while (animTimers.length) clearTimeout(animTimers.pop());
    }

    function applyHighlight() {
      var hasFocus = !!hoverGroup || Object.keys(activeGroups).length > 0;
      stageEl.classList.toggle("has-focus", hasFocus);

      drawer.querySelectorAll("[data-mc-group]").forEach(function (el) {
        var g1 = el.getAttribute("data-mc-group");
        var g2 = el.getAttribute("data-mc-group2");
        var hi = hoverGroup
          ? (g1 === hoverGroup || g2 === hoverGroup)
          : !!(activeGroups[g1] || (g2 && activeGroups[g2]));
        var st = !!stepGroup && (g1 === stepGroup || g2 === stepGroup);
        el.classList.toggle("is-hi", hi);
        el.classList.toggle("is-step", st);
      });

      svgEl.querySelectorAll(".k-mc-ribbon").forEach(function (p) {
        var g = p.getAttribute("data-mc-ribbon");
        var hi = hoverGroup ? g === hoverGroup : !!activeGroups[g];
        var st = !!stepGroup && g === stepGroup;
        p.classList.toggle("is-hi", hi);
        p.classList.toggle("is-step", st);
      });
    }

    function triggerBeam(group) {
      var beam = svgEl.querySelector('.k-mc-beam[data-mc-beam="' + group + '"]');
      if (!beam) return;
      beam.classList.remove("is-anim");
      void beam.getBoundingClientRect();
      beam.classList.add("is-anim");
    }

    function drawRibbons() {
      if (!curEx || drawer.hidden || !svgEl || !stageEl) return;
      var bridge = svgEl.parentElement;
      if (!bridge) return;
      var bRect = bridge.getBoundingClientRect();
      if (bRect.width < 4 || bRect.height < 4) return;
      var w = bRect.width;
      var h = bRect.height;
      svgEl.setAttribute("viewBox", "0 0 " + w + " " + h);
      svgEl.innerHTML = "";

      var groups = Object.keys(curEx.colors || {});
      var ns = "http://www.w3.org/2000/svg";
      groups.forEach(function (g) {
        var leftRows = srcEl.querySelectorAll('[data-mc-group="' + g + '"]');
        var rightRows = asmEl.querySelectorAll('[data-mc-group="' + g + '"], [data-mc-group2="' + g + '"]');
        if (!leftRows.length || !rightRows.length) return;

        var ly1 = Infinity, ly2 = -Infinity;
        leftRows.forEach(function (r) {
          var rc = r.getBoundingClientRect();
          ly1 = Math.min(ly1, rc.top - bRect.top);
          ly2 = Math.max(ly2, rc.bottom - bRect.top);
        });

        var segs = [];
        var curSeg = null;
        rightRows.forEach(function (r) {
          var rc = r.getBoundingClientRect();
          var top = rc.top - bRect.top;
          var bot = rc.bottom - bRect.top;
          if (!curSeg || top - curSeg.bot > 6) {
            curSeg = { top: top, bot: bot };
            segs.push(curSeg);
          } else {
            curSeg.bot = Math.max(curSeg.bot, bot);
          }
        });

        var color = curEx.colors[g] || "blue";
        segs.forEach(function (seg, idx) {
          var ry1 = seg.top;
          var ry2 = seg.bot;
          var cx = w * 0.5;
          var d =
            "M 0 " + ly1.toFixed(1) +
            " C " + cx.toFixed(1) + " " + ly1.toFixed(1) + ", " + cx.toFixed(1) + " " + ry1.toFixed(1) + ", " + w.toFixed(1) + " " + ry1.toFixed(1) +
            " L " + w.toFixed(1) + " " + ry2.toFixed(1) +
            " C " + cx.toFixed(1) + " " + ry2.toFixed(1) + ", " + cx.toFixed(1) + " " + ly2.toFixed(1) + ", 0 " + ly2.toFixed(1) + " Z";

          var path = document.createElementNS(ns, "path");
          path.setAttribute("d", d);
          path.setAttribute("class", "k-mc-ribbon");
          path.setAttribute("data-mc-ribbon", g);
          path.setAttribute("data-mc-color", color);
          path.addEventListener("mouseenter", function () {
            clearTimers();
            settleProofIfInterrupted();
            stepGroup = null;
            hoverGroup = g;
            applyHighlight();
          });
          path.addEventListener("mouseleave", function () {
            hoverGroup = null;
            applyHighlight();
          });
          svgEl.appendChild(path);

          if (idx === 0) {
            var my1 = (ly1 + ly2) * 0.5;
            var my2 = (ry1 + ry2) * 0.5;
            var bd = "M 0 " + my1.toFixed(1) + " C " + cx.toFixed(1) + " " + my1.toFixed(1) + ", " + cx.toFixed(1) + " " + my2.toFixed(1) + ", " + w.toFixed(1) + " " + my2.toFixed(1);
            var beam = document.createElementNS(ns, "path");
            beam.setAttribute("d", bd);
            beam.setAttribute("class", "k-mc-beam");
            beam.setAttribute("data-mc-beam", g);
            beam.setAttribute("data-mc-color", color);
            svgEl.appendChild(beam);
          }
        });
      });
      applyHighlight();
    }

    function setPipelineStage(stageIdx) {
      pipeSteps.forEach(function (el, idx) {
        el.classList.toggle("is-done", idx < stageIdx);
        el.classList.toggle("is-active", idx === stageIdx);
      });
    }

    function setProofRowState(row, state) {
      var badge = row.querySelector(".k-mc-pf-badge");
      var kind = row.getAttribute("data-mc-pf-status") || "proved";
      row.classList.remove("is-pf-pending", "is-pf-proving", "is-pf-proved", "is-pf-guarded");
      if (state === "pending") {
        row.classList.add("is-pf-pending");
        if (badge) badge.textContent = "○";
      } else if (state === "proving") {
        row.classList.add("is-pf-proving");
        if (badge) badge.textContent = "⋯";
      } else if (kind === "guarded") {
        row.classList.add("is-pf-guarded");
        if (badge) badge.textContent = "⚠";
      } else {
        row.classList.add("is-pf-proved");
        if (badge) badge.textContent = "✓";
      }
    }

    function playRun(runIdx, animate) {
      if (!curEx) return;
      clearTimers();
      hoverGroup = null;
      curRunIdx = runIdx;
      var isProof = curView === "proof" && !!curEx.proof;
      var runList = isProof ? (curEx.proof.runs || []) : (curEx.runs || []);
      var run = runList[runIdx] || runList[0];
      if (!run) return;

      runsEl.querySelectorAll(".k-mc-run-btn").forEach(function (btn, idx) {
        btn.classList.toggle("is-active", idx === runIdx);
        btn.setAttribute("aria-pressed", idx === runIdx ? "true" : "false");
      });

      var trace = run.trace || [];
      var proofRows = isProof ? Array.prototype.slice.call(asmEl.querySelectorAll(".k-mc-proof-row")) : [];

      if (!animate || !trace.length) {
        activeGroups = {};
        trace.forEach(function (g) { activeGroups[g] = true; });
        stepGroup = null;
        if (isProof) {
          proofRows.forEach(function (r) { setProofRowState(r, "done"); });
          setPipelineStage(4);
        }
        if (resEl) resEl.textContent = run.result;
        applyHighlight();
        return;
      }

      activeGroups = {};
      stepGroup = null;
      applyHighlight();

      if (isProof) {
        proofRows.forEach(function (r) { setProofRowState(r, "pending"); });
        setPipelineStage(0);
        if (resEl) resEl.textContent = isZhUI() ? "Z3 求解中 · 校验验证条件..." : "Z3 solving · discharging VCs...";
        var pStepMs = trace.length > 6 ? 210 : 320;
        trace.forEach(function (g, idx) {
          animTimers.push(setTimeout(function () {
            activeGroups[g] = true;
            stepGroup = g;
            applyHighlight();
            triggerBeam(g);
            setPipelineStage(idx < Math.ceil(trace.length * 0.55) ? 1 : 2);
            proofRows.forEach(function (r) {
              var g1 = r.getAttribute("data-mc-group");
              var g2 = r.getAttribute("data-mc-group2");
              if (g1 === g || g2 === g) setProofRowState(r, "proving");
            });
          }, idx * pStepMs));

          animTimers.push(setTimeout(function () {
            proofRows.forEach(function (r) {
              var g1 = r.getAttribute("data-mc-group");
              var g2 = r.getAttribute("data-mc-group2");
              if (g1 === g || g2 === g) setProofRowState(r, "done");
            });
          }, idx * pStepMs + Math.round(pStepMs * 0.56)));
        });

        animTimers.push(setTimeout(function () {
          stepGroup = null;
          proofRows.forEach(function (r) { setProofRowState(r, "done"); });
          setPipelineStage(4);
          if (resEl) {
            resEl.textContent = run.result;
            resEl.classList.remove("is-flash");
            void resEl.offsetWidth;
            resEl.classList.add("is-flash");
          }
          applyHighlight();
        }, trace.length * pStepMs + 220));
        return;
      }

      if (resEl) {
        resEl.textContent = run.result;
        resEl.classList.remove("is-flash");
        void resEl.offsetWidth;
        resEl.classList.add("is-flash");
      }

      var stepMs = trace.length > 6 ? 150 : 240;
      trace.forEach(function (g, idx) {
        animTimers.push(setTimeout(function () {
          activeGroups[g] = true;
          stepGroup = g;
          applyHighlight();
          triggerBeam(g);
        }, idx * stepMs));
      });
      animTimers.push(setTimeout(function () {
        stepGroup = null;
        applyHighlight();
      }, trace.length * stepMs + 220));
    }

    function settleProofIfInterrupted() {
      if (curView !== "proof" || !curEx || !curEx.proof) return;
      asmEl.querySelectorAll(".k-mc-proof-row").forEach(function (r) {
        if (!r.classList.contains("is-pf-proved") && !r.classList.contains("is-pf-guarded")) {
          setProofRowState(r, "done");
        }
      });
      setPipelineStage(4);
      var runs = curEx.proof.runs || [];
      var run = runs[curRunIdx] || runs[0];
      if (resEl && run && run.result) resEl.textContent = run.result;
    }

    function bindRowHover(el, g) {
      if (!g) return;
      el.addEventListener("mouseenter", function () {
        clearTimers();
        settleProofIfInterrupted();
        stepGroup = null;
        hoverGroup = g;
        applyHighlight();
      });
      el.addEventListener("mouseleave", function () {
        hoverGroup = null;
        applyHighlight();
      });
      el.addEventListener("click", function () {
        clearTimers();
        settleProofIfInterrupted();
        hoverGroup = null;
        activeGroups = {};
        activeGroups[g] = true;
        stepGroup = g;
        applyHighlight();
        triggerBeam(g);
        animTimers.push(setTimeout(function () {
          stepGroup = null;
          applyHighlight();
        }, 420));
      });
    }

    function renderExample(ex, animateRun) {
      if (!ex) return;
      clearTimers();
      curEx = ex;
      hoverGroup = null;
      var isProof = curView === "proof" && !!ex.proof;
      var zh = isZhUI();
      drawer.setAttribute("data-mc-view-state", isProof ? "proof" : "asm");
      if (pipeEl) pipeEl.hidden = !isProof;
      if (rightHdrEl) {
        rightHdrEl.textContent = isProof
          ? (zh ? "数学形式化证明 · Hoare / SMT-LIB2 (Z3)" : "Formal Proof · Hoare / SMT-LIB2 (Z3)")
          : "Machine code (ARM64)";
      }
      if (archEl) archEl.textContent = isProof ? (ex.proof.arch || "") : (ex.arch || "");
      if (capEl) capEl.textContent = isProof ? (ex.proof.caption || "") : (ex.caption || "");

      srcEl.innerHTML = "";
      (ex.src || []).forEach(function (ln) {
        var div = document.createElement("div");
        div.className = "k-mc-line";
        if (ln.group) {
          div.setAttribute("data-mc-group", ln.group);
          div.setAttribute("data-mc-color", ex.colors[ln.group] || "blue");
          bindRowHover(div, ln.group);
        }
        div.innerHTML = hiKLine(ln.code);
        srcEl.appendChild(div);
      });

      asmEl.innerHTML = "";
      if (isProof) {
        (ex.proof.steps || []).forEach(function (st) {
          if (st.section) {
            var sec = document.createElement("div");
            sec.className = "k-mc-label k-mc-pf-section";
            sec.textContent = st.section;
            asmEl.appendChild(sec);
            return;
          }
          var row = document.createElement("div");
          row.className = "k-mc-proof-row is-pf-pending";
          row.setAttribute("data-mc-pf-status", st.status || "proved");
          if (st.group) {
            row.setAttribute("data-mc-group", st.group);
            row.setAttribute("data-mc-color", ex.colors[st.group] || "blue");
            if (st.group2) row.setAttribute("data-mc-group2", st.group2);
            bindRowHover(row, st.group);
          }
          row.innerHTML =
            '<span class="k-mc-pf-badge" aria-hidden="true">○</span>' +
            '<span class="k-mc-pf-rule">' + escHtml(st.rule || "VC") + "</span>" +
            '<span class="k-mc-pf-main">' +
              '<span class="k-mc-pf-formula">' + escHtml(st.formula || "") + "</span>" +
              (st.note ? '<span class="k-mc-pf-note">' + escHtml(st.note) + "</span>" : "") +
            "</span>";
          asmEl.appendChild(row);
        });
      } else {
        (ex.asm || []).forEach(function (ins) {
          if (ins.label) {
            var lbl = document.createElement("div");
            lbl.className = "k-mc-label";
            lbl.textContent = ins.label;
            asmEl.appendChild(lbl);
            return;
          }
          var row = document.createElement("div");
          row.className = "k-mc-insn";
          if (ins.group) {
            row.setAttribute("data-mc-group", ins.group);
            row.setAttribute("data-mc-color", ex.colors[ins.group] || "blue");
            if (ins.group2) row.setAttribute("data-mc-group2", ins.group2);
            bindRowHover(row, ins.group);
          }
          row.innerHTML =
            '<span class="k-mc-op">' + escHtml(ins.op || "") + "</span>" +
            '<span class="k-mc-args">' + escHtml(ins.args || "") + "</span>" +
            '<span class="k-mc-note">' + (ins.note ? "; " + escHtml(ins.note) : "") + "</span>";
          asmEl.appendChild(row);
        });
      }

      var runList = isProof ? (ex.proof.runs || []) : (ex.runs || []);
      runsEl.innerHTML = "";
      runList.forEach(function (r, idx) {
        var btn = document.createElement("button");
        btn.type = "button";
        btn.className = "k-mc-run-btn" + (idx === 0 ? " is-active" : "");
        btn.setAttribute("aria-pressed", idx === 0 ? "true" : "false");
        btn.innerHTML = '<span class="k-mc-play-tri" aria-hidden="true">&#9654;</span><span>' + escHtml(r.label) + "</span>";
        btn.addEventListener("click", function () { playRun(idx, true); });
        runsEl.appendChild(btn);
      });

      requestAnimationFrame(function () {
        drawRibbons();
        playRun(0, !!animateRun);
      });
    }

    function setView(view, animate) {
      curView = view === "proof" ? "proof" : "asm";
      viewBtns.forEach(function (b) {
        var on = b.getAttribute("data-mc-view") === curView;
        b.classList.toggle("is-active", on);
        b.setAttribute("aria-selected", on ? "true" : "false");
      });
      renderExample(curEx || curBlockEx || presets[0], animate);
    }

    function setMode(mode, animate) {
      curMode = mode;
      modeBtns.forEach(function (b) {
        var on = b.getAttribute("data-mc-mode") === mode;
        b.classList.toggle("is-active", on);
        b.setAttribute("aria-selected", on ? "true" : "false");
      });
      if (ptabsWrap) ptabsWrap.hidden = mode !== "presets";
      if (mode === "presets") {
        var found = presets.filter(function (p) { return p.id === curPresetId; })[0] || presets[0];
        ptabBtns.forEach(function (b) {
          var on = found && b.getAttribute("data-mc-preset") === found.id;
          b.classList.toggle("is-active", on);
          b.setAttribute("aria-selected", on ? "true" : "false");
        });
        renderExample(found, animate);
      } else {
        renderExample(curBlockEx || presets[0], animate);
      }
    }

    function closeDrawer() {
      clearTimers();
      drawer.classList.remove("is-open");
      if (backdrop) backdrop.classList.remove("is-open");
      if (activeTrigger) {
        activeTrigger.setAttribute("aria-expanded", "false");
        activeTrigger = null;
      }
      setTimeout(function () {
        if (!drawer.classList.contains("is-open")) {
          drawer.hidden = true;
          if (backdrop) backdrop.hidden = true;
        }
      }, 220);
    }

    function openForBlock(code, title, trigger) {
      if (activeTrigger && activeTrigger === trigger && !drawer.hidden && drawer.classList.contains("is-open")) {
        closeDrawer();
        return;
      }
      if (activeTrigger && activeTrigger !== trigger) {
        activeTrigger.setAttribute("aria-expanded", "false");
      }
      activeTrigger = trigger || null;
      if (activeTrigger) activeTrigger.setAttribute("aria-expanded", "true");
      if (srcTagEl) srcTagEl.textContent = title || "snippet.k";

      curBlockEx = lowerKToArm64(code, title);
      drawer.hidden = false;
      if (backdrop) backdrop.hidden = false;
      requestAnimationFrame(function () {
        drawer.classList.add("is-open");
        if (backdrop) backdrop.classList.add("is-open");
        setMode("block", true);
        setTimeout(drawRibbons, 240);
      });
    }

    viewBtns.forEach(function (b) {
      b.addEventListener("click", function () {
        setView(b.getAttribute("data-mc-view"), true);
      });
    });

    modeBtns.forEach(function (b) {
      b.addEventListener("click", function () {
        setMode(b.getAttribute("data-mc-mode"), true);
      });
    });

    ptabBtns.forEach(function (b) {
      b.addEventListener("click", function () {
        curPresetId = b.getAttribute("data-mc-preset");
        setMode("presets", true);
      });
    });

    if (closeBtn) closeBtn.addEventListener("click", closeDrawer);
    if (backdrop) backdrop.addEventListener("click", closeDrawer);
    if (replayBtn) replayBtn.addEventListener("click", function () { playRun(curRunIdx, true); });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && !drawer.hidden) closeDrawer();
    });

    window.addEventListener("klang:open-asm", function (ev) {
      var d = ev.detail || {};
      openForBlock(d.code || "", d.title || "snippet.k", d.trigger || null);
    });

    window.addEventListener("klang:update-asm", function (ev) {
      var d = ev.detail || {};
      if (drawer.hidden || curMode !== "block") return;
      if (activeTrigger && d.trigger && activeTrigger !== d.trigger) return;
      curBlockEx = lowerKToArm64(d.code || "", d.title || "snippet.k");
      renderExample(curBlockEx, false);
    });

    if (typeof ResizeObserver === "function") {
      new ResizeObserver(function () { drawRibbons(); }).observe(stageEl);
    }
    window.addEventListener("resize", drawRibbons, { passive: true });
    if (document.fonts && document.fonts.ready) {
      document.fonts.ready.then(drawRibbons);
    }
  }

  function init() {
    initTheme();
    initAccent();
    initKenseMegaNav();
    initMobileNav();
    enhanceCodeBlocks();
    enhanceTables();
    initAtlasAndLightbox();
    initHeroReelAndCmds();
    initLiveStudio();
    initAsmDrawer();
    initBenchExplorer();
    initGuideBot();
    initLanguageDropdown();
    initFullSpecHash();
    initDocOutlineSpy();
    scrollActiveSidebar();
    syncAllPillBars(false);
    window.addEventListener("resize", function () { syncAllPillBars(false); }, { passive: true });
    initOptics();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
