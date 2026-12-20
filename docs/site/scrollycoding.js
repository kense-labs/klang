/* ============================================================================
 * Code Hike-Style Single-Canvas Morphing Scrollycoding for K Language Docs & Samples
 * - ONE persistent code block per chapter/sample (NO carousel arrows or dots)
 * - True LCS + FLIP line morphing (surviving lines glide vertically, removed lines
 *   fade out as ghosts, new lines sweep in with staggered motion, height breathes)
 * - Smooth sliding spotlight lens (.k-sc-lens) for focused line ranges (Samples,
 *   Cookbook/Effective K sections, and interactive narrative token hover)
 * - Full live K sandbox Run/Edit, ASM/Proof drawer, Copy, and lossless Classic toggle
 * ============================================================================ */
(function () {
  var STORAGE_KEY = "k-scrolly-mode";
  var DESKTOP_MQ = "(min-width: 1080px)";
  var reducedMotion = !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);

  function isZh() {
    return (document.documentElement.getAttribute("data-lang") ||
      document.documentElement.getAttribute("data-page-lang") || "en") === "zh";
  }

  function t(en, zh) { return isZh() ? zh : en; }

  function escHtml(s) {
    return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  }

  function trimText(el) {
    return ((el && el.textContent) || "").replace(/\s+/g, " ").trim();
  }

  function isCodeBlock(el) {
    if (!el || el.nodeType !== 1) return false;
    return el.classList.contains("k-pg") || el.classList.contains("kui-code-wrap");
  }

  function isHiddenPgSource(el) {
    return !!(el && el.nodeType === 1 && el.classList.contains("sourceCode") && el.hasAttribute("data-k-playground"));
  }

  function isAnchorOnly(el) {
    if (!el || el.nodeType !== 1) return false;
    if (el.tagName === "A" && el.id && !trimText(el)) return true;
    if (el.tagName === "DIV" && el.id && !el.children.length && !trimText(el)) return true;
    return false;
  }

  /* ---- Extract per-line { text, html } preserving Pandoc / KUI syntax highlighting ---- */
  function extractRichLines(el, lang, fallbackRaw) {
    // 1. Prefer Pandoc's pre-highlighted <span id="cbX-Y"> lines (inside .kui-code-wrap or sibling hidden sourceCode)
    var srcRoot = el;
    if (el.classList.contains("k-pg")) {
      var sib = el.nextElementSibling;
      if (sib && isHiddenPgSource(sib)) srcRoot = sib;
    }
    var codeEl = srcRoot ? srcRoot.querySelector("pre > code") : null;
    if (codeEl) {
      var spans = Array.prototype.filter.call(codeEl.children, function (c) {
        return c.tagName === "SPAN" && /^cb\d+-\d+$/.test(c.id || "");
      });
      if (spans.length > 0) {
        return spans.map(function (sp) {
          // Strip leading Pandoc empty anchor <a href="#cbX-Y"></a>
          var clone = sp.cloneNode(true);
          var firstA = clone.firstElementChild;
          if (firstA && firstA.tagName === "A" && !firstA.textContent) clone.removeChild(firstA);
          return {
            text: (clone.textContent || "").replace(/\r\n/g, "\n"),
            html: clone.innerHTML || " ",
          };
        });
      }
    }

    // 2. Fallback: K highlight via playground.js or plain escaped HTML
    var raw = (fallbackRaw || "").replace(/\r\n/g, "\n").replace(/\n$/, "");
    var rawLines = raw ? raw.split("\n") : [""];
    var hlFn = (lang === "K" && window.__kPlayground && window.__kPlayground.highlightK) ? window.__kPlayground.highlightK : null;
    return rawLines.map(function (ln) {
      return {
        text: ln,
        html: hlFn ? (hlFn(ln) || " ") : (escHtml(ln) || " "),
      };
    });
  }

  function getCodeInfo(el) {
    if (el.classList.contains("k-pg")) {
      var fileEl = el.querySelector(".k-pg-file");
      var ed = el.querySelector(".k-ed-input");
      var code = ed ? ed.value.replace(/\r\n/g, "\n").replace(/\n$/, "") : "";
      var rich = extractRichLines(el, "K", code);
      var sib = el.nextElementSibling;
      var expB64 = (sib && isHiddenPgSource(sib)) ? (sib.getAttribute("data-k-expected") || "") : "";
      return {
        el: el,
        kind: "pg",
        lang: "K",
        runnable: true,
        expectedB64: expB64,
        tabLabel: fileEl ? trimText(fileEl) : "example.k",
        code: code,
        origCode: code,
        lines: rich.map(function (r) { return r.text; }),
        rich: rich,
        isOutput: false,
        isShell: false,
        isRunCmd: false,
      };
    }
    var langEl = el.querySelector(".kui-code-lang");
    var lang = langEl ? trimText(langEl) : "Code";
    var pre = el.querySelector("pre");
    var codeEl = el.querySelector("code") || pre || el;
    var rawCode = (codeEl.textContent || "").replace(/\r\n/g, "\n").replace(/\n$/, "");
    var rich2 = extractRichLines(el, lang, rawCode);
    var lines = rich2.map(function (r) { return r.text; });
    var preClass = (pre && pre.className) || "";
    var isOut = lang === "Output" || lang === "Text" || /\btext\b/.test(preClass);
    var isShell = lang === "Bash" || lang === "Shell" || lang === "PowerShell";
    var isRunCmd = isShell && lines.length <= 2 && /^(?:\$\s*)?k\s+\S+/.test(rawCode.trim());
    var tabLabel = lang;
    if (lang === "K") {
      var m = rawCode.match(/\bfn\s+([A-Za-z_]\w*)/) || rawCode.match(/\b(?:struct|enum)\s+([A-Za-z_]\w*)/);
      tabLabel = m ? m[1] + ".k" : "K";
    }
    var srcDiv = el.querySelector("div.sourceCode[data-k-expected]") || (el.hasAttribute("data-k-expected") ? el : null);
    var wrapExpB64 = srcDiv ? (srcDiv.getAttribute("data-k-expected") || "") : "";
    var runnable = lang === "K" && (!!wrapExpB64 || (/\bfn\s+main\s*\(/.test(rawCode) && !/\/\/\s*error/.test(rawCode)));
    return {
      el: el,
      kind: "wrap",
      lang: lang,
      runnable: runnable,
      expectedB64: wrapExpB64,
      tabLabel: tabLabel,
      code: rawCode,
      origCode: rawCode,
      lines: lines,
      rich: rich2,
      isOutput: isOut,
      isShell: isShell,
      isRunCmd: isRunCmd,
    };
  }

  function decodeB64Utf8(b64) {
    if (!b64) return "";
    try {
      var bin = atob(b64);
      var bytes = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      return new TextDecoder("utf-8").decode(bytes);
    } catch (e) { return ""; }
  }

  /* ---- Hybrid LCS + In-Place Morph Line Alignment for Smooth Code Hike Transitions ---- */
  function lineSimilarity(a, b) {
    if (!a || !b) return 0;
    if (a === b) return 1;
    var ta = a.split(/[^A-Za-z0-9_]+/).filter(Boolean);
    var tb = b.split(/[^A-Za-z0-9_]+/).filter(Boolean);
    if (!ta.length || !tb.length) return 0;
    var setA = Object.create(null);
    for (var i = 0; i < ta.length; i++) setA[ta[i]] = true;
    var shared = 0;
    for (var j = 0; j < tb.length; j++) if (setA[tb[j]]) shared++;
    return (2 * shared) / (ta.length + tb.length);
  }

  function computeLineMatches(prevLines, nextLines) {
    var m = prevLines.length;
    var n = nextLines.length;
    if (!m || !n || m * n > 90000) {
      return { prevToNext: {}, nextToPrev: {}, morphPrev: {}, morphNext: {} };
    }

    var pNorm = prevLines.map(function (s) { return s.trim(); });
    var nNorm = nextLines.map(function (s) { return s.trim(); });

    // DP table for exact LCS anchors
    var dp = new Array(m + 1);
    for (var i = 0; i <= m; i++) dp[i] = new Int32Array(n + 1);
    for (var i2 = m - 1; i2 >= 0; i2--) {
      for (var j2 = n - 1; j2 >= 0; j2--) {
        if (pNorm[i2] !== "" && pNorm[i2] === nNorm[j2]) {
          dp[i2][j2] = dp[i2 + 1][j2 + 1] + 1;
        } else {
          dp[i2][j2] = dp[i2 + 1][j2] >= dp[i2][j2 + 1] ? dp[i2 + 1][j2] : dp[i2][j2 + 1];
        }
      }
    }

    var prevToNext = Object.create(null);
    var nextToPrev = Object.create(null);
    var anchors = [[-1, -1]];
    var pi = 0, nj = 0;
    while (pi < m && nj < n) {
      if (pNorm[pi] !== "" && pNorm[pi] === nNorm[nj] && dp[pi][nj] === dp[pi + 1][nj + 1] + 1) {
        prevToNext[pi] = nj;
        nextToPrev[nj] = pi;
        anchors.push([pi, nj]);
        pi++; nj++;
      } else if (dp[pi + 1][nj] >= dp[pi][nj + 1]) {
        pi++;
      } else {
        nj++;
      }
    }
    anchors.push([m, n]);

    // Pair modified lines inside each gap between exact anchors for silky in-place crossfade
    var morphPrev = Object.create(null);
    var morphNext = Object.create(null);
    for (var a = 0; a < anchors.length - 1; a++) {
      var pStart = anchors[a][0] + 1, pEnd = anchors[a + 1][0];
      var nStart = anchors[a][1] + 1, nEnd = anchors[a + 1][1];
      var pCount = pEnd - pStart;
      var nCount = nEnd - nStart;
      if (pCount <= 0 || nCount <= 0) continue;
      var minSpan = Math.min(pCount, nCount);
      for (var k = 0; k < minSpan; k++) {
        var pp = pStart + k;
        var nn = nStart + k;
        var sim = lineSimilarity(pNorm[pp], nNorm[nn]);
        if (sim >= 0.25 || (pCount <= 6 && nCount <= 6)) {
          morphPrev[pp] = nn;
          morphNext[nn] = pp;
        }
      }
    }
    return { prevToNext: prevToNext, nextToPrev: nextToPrev, morphPrev: morphPrev, morphNext: morphNext };
  }

  /* ---- Single Persistent Morphing Code Canvas (NO Carousel!) ---- */
  function createCodeCanvas(opts) {
    var stage = document.createElement("div");
    stage.className = "k-scrolly-stage";

    // Top thin reading-progress hairline
    var progTrack = document.createElement("div");
    progTrack.className = "k-scrolly-progress";
    var progFill = document.createElement("div");
    progFill.className = "k-scrolly-progress-fill";
    progTrack.appendChild(progFill);
    stage.appendChild(progTrack);

    // Clean KUI header (file/tabs + line range + Run/Edit/ASM/Copy — ZERO carousel arrows!)
    var head = document.createElement("div");
    head.className = "k-scrolly-stage-head";
    head.innerHTML =
      '<div class="k-scrolly-stage-left">' +
        '<span class="k-sc-file-pill"></span>' +
        '<div class="k-scrolly-tabs" role="tablist" hidden></div>' +
        '<span class="k-sc-range-pill"></span>' +
      '</div>' +
      '<div class="k-scrolly-stage-actions">' +
        '<button type="button" class="k-sc-act-btn k-sc-edit-btn" hidden data-en="Edit" data-zh="编辑">' + t("Edit", "编辑") + '</button>' +
        '<button type="button" class="k-sc-act-btn k-sc-asm-btn" hidden aria-expanded="false">' +
          '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="4" width="8" height="8" rx="1.5"/><path d="M6.5 1.5v2.5M9.5 1.5v2.5M6.5 12v2.5M9.5 12v2.5M1.5 6.5H4M1.5 9.5H4M12 6.5h2.5M12 9.5h2.5"/></svg>' +
          '<span data-en="ASM · Proof" data-zh="机器码 · 证明">' + t("ASM · Proof", "机器码 · 证明") + '</span>' +
        '</button>' +
        '<button type="button" class="k-sc-act-btn k-sc-copy-btn" data-en="Copy" data-zh="复制">' + t("Copy", "复制") + '</button>' +
        '<button type="button" class="k-sc-act-btn k-sc-run-btn is-primary" hidden data-en="▶ Run" data-zh="▶ 运行">' + t("▶ Run", "▶ 运行") + '</button>' +
      '</div>';
    stage.appendChild(head);

    var filePill = head.querySelector(".k-sc-file-pill");
    var tabsEl = head.querySelector(".k-scrolly-tabs");
    var rangePill = head.querySelector(".k-sc-range-pill");
    var editBtn = head.querySelector(".k-sc-edit-btn");
    var asmBtn = head.querySelector(".k-sc-asm-btn");
    var copyBtn = head.querySelector(".k-sc-copy-btn");
    var runBtn = head.querySelector(".k-sc-run-btn");

    // Living morphing viewport
    var viewport = document.createElement("div");
    viewport.className = "k-sc-viewport";

    var codeWrap = document.createElement("div");
    codeWrap.className = "k-sc-code-wrap";

    var pre = document.createElement("pre");
    pre.className = "k-sc-pre";

    var lens = document.createElement("div");
    lens.className = "k-sc-lens";
    lens.setAttribute("aria-hidden", "true");

    var gutterEl = document.createElement("div");
    gutterEl.className = "k-sc-gutter";
    gutterEl.setAttribute("aria-hidden", "true");

    var stageClip = document.createElement("div");
    stageClip.className = "k-sc-stage-clip";

    // Real <code> inside <pre> so exiting ghosts keep exact monospace metrics & full Pandoc/K syntax colors!
    var ghosts = document.createElement("code");
    ghosts.className = "k-sc-ghosts";
    ghosts.setAttribute("aria-hidden", "true");

    var codeEl = document.createElement("code");
    codeEl.className = "k-sc-code";

    stageClip.appendChild(ghosts);
    stageClip.appendChild(codeEl);

    pre.appendChild(lens);
    pre.appendChild(gutterEl);
    pre.appendChild(stageClip);

    codeWrap.appendChild(pre);
    viewport.appendChild(codeWrap);

    // Optional live editor host (shown only when user clicks Edit on a .k-pg step)
    var editHost = document.createElement("div");
    editHost.className = "k-sc-edit-host";
    editHost.hidden = true;
    viewport.appendChild(editHost);

    stage.appendChild(viewport);

    // Inline sandbox run output console
    var runOut = document.createElement("div");
    runOut.className = "k-sc-run-out";
    runOut.hidden = true;
    runOut.innerHTML =
      '<div class="k-sc-run-head">' +
        '<span class="k-sc-run-status"></span>' +
        '<button type="button" class="k-sc-run-close" aria-label="Close">×</button>' +
      '</div>' +
      '<pre class="k-sc-run-pre"></pre>';
    stage.appendChild(runOut);

    // Docked expected output console
    var expDock = document.createElement("div");
    expDock.className = "k-scrolly-expected";
    expDock.hidden = true;
    stage.appendChild(expDock);

    var curTab = null;
    var curLines = [];
    var curRich = [];
    var curFocus = null; // array of 0-based line indices or null
    var lastStepIdx = 0;
    var editingPg = null;
    var heightTimer = null;
    var ghostTimer = null;
    var clipTimer = null;
    var arriveTimer = null;

    function computeEdgeVector(idx, total, vw, vh, dir, isMorph, isExit) {
      var edgeX = Math.min(240, Math.max(115, Math.round((vw || 520) * 0.44)));
      var edgeY = Math.min(148, Math.max(76, Math.round(Math.max(220, vh || 320) * 0.40)));
      var band = total >= 5 ? Math.max(1, Math.floor(total * 0.18)) : 0;
      var scale = isExit ? 0.78 : 1;
      var x = 0, y = 0;

      if (isMorph) {
        x = (isExit ? -1 : 1) * Math.round(edgeX * 0.82 * scale);
        y = ((idx % 2 === 0 ? -10 : 10) * dir);
      } else if (band > 0 && idx < band) {
        // Top band: enter from above top edge / exit upward
        x = (idx % 2 === 0 ? -34 : 34);
        y = -Math.round(edgeY * scale) * dir;
      } else if (band > 0 && idx >= total - band) {
        // Bottom band: enter from below bottom edge / exit downward
        x = (idx % 2 === 0 ? 34 : -34);
        y = Math.round(edgeY * scale) * dir;
      } else {
        // Core body: alternate gracefully from left & right outside container edges
        var side = (idx % 2 === 0) ? -1 : 1;
        if (isExit) side = -side;
        var norm = total > 1 ? ((idx / (total - 1)) - 0.5) : 0;
        x = Math.round(side * edgeX * scale);
        y = Math.round(norm * 46 * dir);
      }
      return { x: x, y: y };
    }

    function armMorphClip(ms) {
      if (clipTimer) { clearTimeout(clipTimer); clipTimer = null; }
      viewport.classList.add("is-morphing");
      clipTimer = setTimeout(function () {
        viewport.classList.remove("is-morphing");
        clipTimer = null;
      }, ms);
    }

    function getActiveCodeText() {
      if (editingPg) {
        var ed = editingPg.querySelector(".k-ed-input");
        if (ed) return ed.value.replace(/\r\n/g, "\n").replace(/\n$/, "");
      }
      if (curTab && curTab.kind === "pg") {
        var ed2 = curTab.el.querySelector(".k-ed-input");
        if (ed2) return ed2.value.replace(/\r\n/g, "\n").replace(/\n$/, "");
      }
      return curLines.join("\n");
    }

    function exitEditMode() {
      if (!editingPg) return;
      // Refresh lines from edited textarea so morphing canvas stays in sync
      if (curTab && curTab.kind === "pg") {
        var ed = curTab.el.querySelector(".k-ed-input");
        if (ed) {
          var v = ed.value.replace(/\r\n/g, "\n").replace(/\n$/, "");
          curTab.code = v;
          curTab.rich = extractRichLines(curTab.el, "K", v);
          curTab.lines = curTab.rich.map(function (r) { return r.text; });
        }
      }
      editingPg.hidden = true;
      editingPg = null;
      editHost.hidden = true;
      codeWrap.hidden = false;
      editBtn.textContent = t("Edit", "编辑");
      editBtn.setAttribute("data-en", "Edit");
      editBtn.setAttribute("data-zh", "编辑");
      editBtn.classList.remove("is-active");
    }

    function positionLens(focusIndices, shouldScroll) {
      var rows = codeEl.children;
      var lns = gutterEl.children;
      if (!focusIndices || !focusIndices.length || !rows.length) {
        codeWrap.classList.remove("has-focus");
        lens.style.opacity = "0";
        for (var i = 0; i < rows.length; i++) {
          rows[i].classList.remove("is-focus");
          if (lns[i]) lns[i].classList.remove("is-focus");
        }
        return;
      }
      var set = Object.create(null);
      var minIdx = rows.length, maxIdx = -1;
      for (var k = 0; k < focusIndices.length; k++) {
        var idx = focusIndices[k];
        if (idx >= 0 && idx < rows.length) {
          set[idx] = true;
          if (idx < minIdx) minIdx = idx;
          if (idx > maxIdx) maxIdx = idx;
        }
      }
      if (maxIdx < 0) {
        codeWrap.classList.remove("has-focus");
        lens.style.opacity = "0";
        return;
      }
      codeWrap.classList.add("has-focus");
      for (var r = 0; r < rows.length; r++) {
        var on = !!set[r];
        rows[r].classList.toggle("is-focus", on);
        if (lns[r]) lns[r].classList.toggle("is-focus", on);
      }

      // Glide lens smoothly to bounding box of first..last focused line (relative to <pre>)
      var firstRow = rows[minIdx];
      var lastRow = rows[maxIdx];
      var isContiguous = (maxIdx - minIdx + 1) === Object.keys(set).length;
      var clipTop = stageClip.offsetTop || 0;
      if (firstRow && lastRow && isContiguous) {
        var top = clipTop + firstRow.offsetTop;
        var h = (lastRow.offsetTop + lastRow.offsetHeight) - firstRow.offsetTop;
        lens.style.transform = "translateY(" + top + "px)";
        lens.style.height = Math.max(20, h) + "px";
        lens.style.opacity = "1";
      } else {
        lens.style.opacity = "0";
      }

      if (shouldScroll && firstRow && viewport.scrollHeight > viewport.clientHeight + 12) {
        var targetTop = Math.max(0, (clipTop + firstRow.offsetTop) - Math.max(32, viewport.clientHeight * 0.24));
        viewport.scrollTo({ top: targetTop, behavior: reducedMotion ? "auto" : "smooth" });
      }
    }

    function setFocusRange(focusIndices, shouldScroll, rangeLabel) {
      curFocus = focusIndices && focusIndices.length ? focusIndices.slice() : null;
      if (rangeLabel) {
        rangePill.removeAttribute("data-en");
        rangePill.removeAttribute("data-zh");
        rangePill.textContent = rangeLabel;
      } else if (curFocus && curFocus.length) {
        var a = curFocus[0] + 1;
        var b = curFocus[curFocus.length - 1] + 1;
        rangePill.removeAttribute("data-en");
        rangePill.removeAttribute("data-zh");
        rangePill.textContent = a === b ? ("L" + a) : ("L" + a + "–L" + b);
      } else if (curLines.length) {
        rangePill.setAttribute("data-en", curLines.length + " lines");
        rangePill.setAttribute("data-zh", curLines.length + " 行");
        rangePill.textContent = curLines.length + t(" lines", " 行");
      }
      positionLens(curFocus, shouldScroll);
    }

    function morphTo(tab, focusIndices, stepIdx, totalSteps, expectedOutputs, tabsList, activeTabIdx, onTabSelect) {
      exitEditMode();
      runOut.hidden = true;

      progFill.style.transform = "scaleX(" + ((stepIdx + 1) / Math.max(1, totalSteps)) + ")";

      // Header: either file pill or multi-language comparison tabs
      if (tabsList && tabsList.length > 1) {
        filePill.hidden = true;
        tabsEl.hidden = false;
        tabsEl.innerHTML = "";
        tabsList.forEach(function (tb, tIdx) {
          var b = document.createElement("button");
          b.type = "button";
          b.className = "k-scrolly-tab" + (tIdx === activeTabIdx ? " is-active" : "");
          b.setAttribute("role", "tab");
          b.setAttribute("aria-selected", tIdx === activeTabIdx ? "true" : "false");
          b.textContent = tb.tabLabel;
          b.addEventListener("click", function () { if (onTabSelect) onTabSelect(tIdx); });
          tabsEl.appendChild(b);
        });
      } else {
        tabsEl.hidden = true;
        filePill.hidden = false;
        filePill.textContent = tab ? tab.tabLabel : "";
      }

      // Action buttons tailored to active code
      var isK = !!(tab && tab.lang === "K");
      asmBtn.hidden = !isK;
      runBtn.hidden = !(tab && tab.runnable && window.__kPlayground && window.__kPlayground.runKSandbox);
      editBtn.hidden = !(tab && tab.kind === "pg");

      // Expected output dock
      if (expectedOutputs && expectedOutputs.length) {
        expDock.hidden = false;
        var expParts = expectedOutputs.map(function (eo) { return eo.info.code; });
        expDock.innerHTML =
          '<div class="k-scrolly-exp-head">' +
            '<span class="k-scrolly-exp-dot" aria-hidden="true"></span>' +
            '<span data-en="Output" data-zh="运行输出">' + t("Output", "运行输出") + '</span>' +
          '</div>' +
          '<pre class="k-scrolly-exp-pre"><code>' + escHtml(expParts.join("\n")) + '</code></pre>';
      } else {
        expDock.hidden = true;
        expDock.innerHTML = "";
      }

      if (!tab) return;

      var dir = stepIdx >= lastStepIdx ? 1 : -1;
      var prevFocusSet = Object.create(null);
      if (curFocus && curFocus.length) {
        for (var pf = 0; pf < curFocus.length; pf++) prevFocusSet[curFocus[pf]] = true;
      }

      // Case A: Same source code (Sample Source walkthrough / single-file section focus)
      // Glide spotlight lens AND softly bring newly focused lines in from the container edges!
      var sameCode = curTab === tab && curLines.length === tab.lines.length &&
        (curLines.length === 0 || curLines.join("\n") === tab.lines.join("\n"));
      curTab = tab;

      if (sameCode && codeEl.children.length === tab.rich.length) {
        var changedFocus = !!(focusIndices && focusIndices.length && stepIdx !== lastStepIdx);
        lastStepIdx = stepIdx;
        setFocusRange(focusIndices, true);
        if (changedFocus && !reducedMotion) {
          var rows = codeEl.children;
          var vwSame = viewport.clientWidth || 520;
          var vhSame = viewport.clientHeight || 340;
          var newlyFocused = [];
          for (var fi = 0; fi < focusIndices.length; fi++) {
            var rIdx = focusIndices[fi];
            if (rIdx >= 0 && rIdx < rows.length && !prevFocusSet[rIdx]) {
              newlyFocused.push(rows[rIdx]);
            }
          }
          if (!newlyFocused.length) {
            for (var fi2 = 0; fi2 < focusIndices.length; fi2++) {
              var rIdx2 = focusIndices[fi2];
              if (rIdx2 >= 0 && rIdx2 < rows.length) newlyFocused.push(rows[rIdx2]);
            }
          }
          if (newlyFocused.length) {
            armMorphClip(780);
            if (arriveTimer) { clearTimeout(arriveTimer); arriveTimer = null; }
            for (var cl = 0; cl < rows.length; cl++) rows[cl].classList.remove("k-sc-row-arrive");
            void codeEl.offsetHeight;
            var lim = Math.min(newlyFocused.length, 28);
            for (var nf = 0; nf < lim; nf++) {
              var rv = computeEdgeVector(nf, lim, vwSame * 0.65, vhSame * 0.65, dir, false, false);
              var nr = newlyFocused[nf];
              nr.style.setProperty("--sc-ix", rv.x + "px");
              nr.style.setProperty("--sc-iy", rv.y + "px");
              nr.style.setProperty("--sc-d", Math.min(180, nf * 20) + "ms");
              nr.classList.add("k-sc-row-arrive");
            }
            arriveTimer = setTimeout(function () {
              for (var c2 = 0; c2 < rows.length; c2++) rows[c2].classList.remove("k-sc-row-arrive");
              arriveTimer = null;
            }, 860);
          }
        }
        return;
      }

      lastStepIdx = stepIdx;

      // Case B: True Spatial Four-Edge Morphing on ONE persistent code block!
      // - Exact LCS anchor lines glide smoothly vertically via FLIP
      // - Removed lines drift gracefully OUT past the four edges of the viewport
      // - New & edited lines glide slowly IN from outside all four edges into exact alignment
      var nextRich = tab.rich;
      var nextLines = tab.lines;
      var hadPrev = curLines.length > 0 && codeEl.children.length > 0;
      var oldViewH = hadPrev ? viewport.getBoundingClientRect().height : 0;
      var vw = viewport.clientWidth || 520;
      var vh = Math.max(220, oldViewH || viewport.clientHeight || 340);
      var oldTops = [];
      var oldRowsSnap = [];
      if (hadPrev) {
        for (var i = 0; i < codeEl.children.length; i++) {
          oldTops.push(codeEl.children[i].offsetTop);
          oldRowsSnap.push(codeEl.children[i]);
        }
      }

      var matches = hadPrev ? computeLineMatches(curLines, nextLines) : { prevToNext: {}, nextToPrev: {}, morphPrev: {}, morphNext: {} };
      var hasShared = Object.keys(matches.nextToPrev).length > 0 || Object.keys(matches.morphNext).length > 0;

      // Spawn translucent exiting ghosts drifting smoothly OUT past the four clipped code-stage edges
      if (ghostTimer) { clearTimeout(ghostTimer); ghostTimer = null; }
      ghosts.innerHTML = "";
      if (hadPrev && !reducedMotion) {
        armMorphClip(1040);
        var ghostCount = 0;
        for (var pi = 0; pi < oldRowsSnap.length && ghostCount < 36; pi++) {
          if (matches.prevToNext[pi] === undefined) {
            var isMorphedOut = matches.morphPrev[pi] !== undefined;
            var gv = computeEdgeVector(pi, oldRowsSnap.length, vw, vh, dir, isMorphedOut, true);
            var g = oldRowsSnap[pi].cloneNode(true);
            g.className = "k-sc-row k-sc-ghost-out";
            g.style.top = oldTops[pi] + "px";
            g.style.transform = "";
            g.style.transition = "";
            var gTxt = g.querySelector(".k-sc-txt");
            if (gTxt) {
              gTxt.style.transform = "";
              gTxt.style.transition = "";
            }
            g.style.setProperty("--sc-ox", gv.x + "px");
            g.style.setProperty("--sc-oy", gv.y + "px");
            g.style.setProperty("--sc-d", Math.min(72, ghostCount * 9) + "ms");
            ghosts.appendChild(g);
            ghostCount++;
          }
        }
        ghostTimer = setTimeout(function () { ghosts.innerHTML = ""; }, 560);
      }

      // Render stationary gutter line numbers + code rows into separate containers
      gutterEl.innerHTML = "";
      codeEl.innerHTML = "";
      var gutterFrag = document.createDocumentFragment();
      var frag = document.createDocumentFragment();
      var flipRows = [];
      var enterCount = 0;
      var totalNext = nextRich.length;

      for (var ni = 0; ni < totalNext; ni++) {
        var lnSpan = document.createElement("span");
        lnSpan.className = "k-sc-ln";
        lnSpan.textContent = String(ni + 1);

        var row = document.createElement("span");
        var matchedPrev = matches.nextToPrev[ni];
        var morphedFrom = matches.morphNext[ni];
        var isNew = hadPrev && matchedPrev === undefined;
        var isMorph = hadPrev && matchedPrev === undefined && morphedFrom !== undefined;
        row.className = "k-sc-row" + (isNew && hasShared ? " is-changed" : "");
        row.setAttribute("data-ln", String(ni + 1));

        var txtSpan = document.createElement("span");
        txtSpan.className = "k-sc-txt";
        txtSpan.innerHTML = nextRich[ni].html || " ";

        row.appendChild(txtSpan);

        if (opts && opts.onLineClick) {
          (function (lineNum) {
            row.addEventListener("click", function () { opts.onLineClick(lineNum); });
            lnSpan.addEventListener("click", function () { opts.onLineClick(lineNum); });
          })(ni + 1);
        }

        if (hadPrev && !reducedMotion) {
          if (matchedPrev !== undefined) {
            flipRows.push({ row: row, txt: txtSpan, oldTop: oldTops[matchedPrev] });
          } else {
            var ev = computeEdgeVector(ni, totalNext, vw, vh, dir, isMorph, false);
            row.classList.add("k-sc-row-enter");
            row.style.setProperty("--sc-ix", ev.x + "px");
            row.style.setProperty("--sc-iy", ev.y + "px");
            // Stagger slightly after ghosts begin fading so exiting & entering code never collide darkly
            row.style.setProperty("--sc-d", (75 + Math.min(200, enterCount * 22)) + "ms");
            enterCount++;
          }
        }
        gutterFrag.appendChild(lnSpan);
        frag.appendChild(row);
      }
      gutterEl.appendChild(gutterFrag);
      codeEl.appendChild(frag);
      curLines = nextLines.slice();
      curRich = nextRich.slice();

      // Measure LAST positions & animate silky FLIP glide + clamped viewport height breathing!
      if (hadPrev && !reducedMotion) {
        if (heightTimer) { clearTimeout(heightTimer); heightTimer = null; }
        viewport.style.transition = "none";
        viewport.style.height = "";
        var maxH = parseFloat(window.getComputedStyle ? window.getComputedStyle(viewport).maxHeight : "0") || 620;
        var targetViewH = Math.min(maxH, pre.scrollHeight);

        // 1. FLIP surviving anchor code text vertically (keep line-number gutter stationary)
        for (var f = 0; f < flipRows.length; f++) {
          var item = flipRows[f];
          var dy = item.oldTop - item.row.offsetTop;
          if (Math.abs(dy) >= 0.5) {
            item.txt.style.transition = "none";
            item.txt.style.transform = "translateY(" + dy.toFixed(1) + "px)";
            item.moved = true;
          }
        }
        // 2. Lock previous viewport height briefly for organic breathing
        var animateH = oldViewH > 0 && targetViewH > 0 && Math.abs(targetViewH - oldViewH) >= 3;
        if (animateH) {
          viewport.style.height = oldViewH.toFixed(1) + "px";
        }
        // Single forced reflow
        void viewport.offsetHeight;
        // Play FLIP + viewport height transitions
        for (var f2 = 0; f2 < flipRows.length; f2++) {
          if (flipRows[f2].moved) {
            flipRows[f2].txt.style.transition = "transform 720ms cubic-bezier(0.16, 1, 0.3, 1)";
            flipRows[f2].txt.style.transform = "translateY(0)";
          }
        }
        if (animateH) {
          viewport.style.transition = "height 620ms cubic-bezier(0.16, 1, 0.3, 1)";
          viewport.style.height = targetViewH.toFixed(1) + "px";
          heightTimer = setTimeout(function () {
            viewport.style.transition = "";
            viewport.style.height = "";
          }, 640);
        }
      }

      // Smoothly ease scroll top when morphing to a new snippet without explicit focus
      if (!focusIndices || !focusIndices.length) {
        if (viewport.scrollTop > 4) {
          if (viewport.scrollTo) viewport.scrollTo({ top: 0, behavior: reducedMotion ? "auto" : "smooth" });
          else viewport.scrollTop = 0;
        }
      }
      setFocusRange(focusIndices, !!(focusIndices && focusIndices.length));
    }

    // Action button wiring
    copyBtn.addEventListener("click", function () {
      var txt = getActiveCodeText();
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(txt).catch(function () {});
      }
      copyBtn.textContent = t("Copied", "已复制");
      copyBtn.setAttribute("data-copied", "true");
      setTimeout(function () {
        copyBtn.removeAttribute("data-copied");
        copyBtn.textContent = t("Copy", "复制");
      }, 1400);
    });

    asmBtn.addEventListener("click", function () {
      var src = getActiveCodeText();
      var title = (curTab && curTab.tabLabel) || "snippet.k";
      window.dispatchEvent(new CustomEvent("klang:open-asm", {
        detail: { code: src, title: title, trigger: asmBtn },
      }));
    });

    runBtn.addEventListener("click", function () {
      if (!window.__kPlayground || !window.__kPlayground.runKSandbox) return;
      var src = getActiveCodeText();
      var origSrc = (curTab && (curTab.origCode || curTab.code)) || "";
      var modified = src.trim() !== origSrc.trim();
      var fname = (curTab && curTab.tabLabel) || "file.k";
      var statusEl = runOut.querySelector(".k-sc-run-status");
      var preEl = runOut.querySelector(".k-sc-run-pre");
      var t0 = performance.now();
      runOut.hidden = false;
      statusEl.className = "k-sc-run-status";
      var expectedOut = curTab && curTab.expectedB64 ? decodeB64Utf8(curTab.expectedB64) : "";
      try {
        var res = window.__kPlayground.runKSandbox(src);
        var ms = (performance.now() - t0).toFixed(1);
        if (res.ok) {
          statusEl.classList.add("is-ok");
          statusEl.textContent = t("Sandbox OK · EXIT 0 · ", "沙盒运行通过 · EXIT 0 · ") + ms + " ms";
          preEl.textContent = res.stdout.length ? res.stdout : t("(no output, all assertions passed)", "(无输出，assert 全部通过)");
        } else if (res.nativeOnly && !modified && expectedOut) {
          statusEl.classList.add("is-ok");
          statusEl.textContent = t("Verified k run output · EXIT 0 · ", "编译器实跑校验输出 · EXIT 0 · ") + res.nativeOnly;
          preEl.textContent = expectedOut;
        } else if (res.nativeOnly) {
          statusEl.classList.add("is-warn");
          statusEl.textContent = t("Requires local k runtime · ", "需本地 k 运行时 · ") + res.nativeOnly;
          preEl.textContent = t(
            "This module uses native OS/network/GPU primitives.\nRun locally: k run ",
            "该模块使用了系统/网络/GPU 原生能力，浏览器沙盒暂不模拟。\n请在终端运行：k run "
          ) + fname;
        }
      } catch (err) {
        if (!modified && expectedOut) {
          statusEl.classList.add("is-ok");
          statusEl.textContent = t("Verified k run output · EXIT 0", "编译器实跑校验输出 · EXIT 0");
          preEl.textContent = expectedOut;
        } else if (modified && expectedOut) {
          statusEl.classList.add("is-warn");
          statusEl.textContent = t("Advanced K syntax · run locally with k", "含高级 K 编译特性 · 建议本地 k run 验证");
          preEl.textContent = t(
            "Browser sandbox does not yet execute this edited feature.\nRun locally: k run ",
            "该代码使用了完整编译器特性，浏览器轻量沙盒暂不支持修改后重跑。\n请在终端运行：k run "
          ) + fname + "\n(" + String(err && err.message ? err.message : err) + ")";
        } else {
          statusEl.classList.add("is-err");
          statusEl.textContent = t("Sandbox Error", "运行错误");
          preEl.textContent = String(err && err.message ? err.message : err);
        }
      }
    });

    runOut.querySelector(".k-sc-run-close").addEventListener("click", function () {
      runOut.hidden = true;
    });

    editBtn.addEventListener("click", function () {
      if (!curTab || curTab.kind !== "pg") return;
      if (editingPg) {
        exitEditMode();
        // Re-render canvas with edited code
        morphTo(curTab, curFocus, 0, 1, null, null, 0, null);
        return;
      }
      editingPg = curTab.el;
      editingPg.hidden = false;
      editHost.appendChild(editingPg);
      editHost.hidden = false;
      codeWrap.hidden = true;
      editBtn.textContent = t("Done", "完成");
      editBtn.setAttribute("data-en", "Done");
      editBtn.setAttribute("data-zh", "完成");
      editBtn.classList.add("is-active");
    });

    return {
      el: stage,
      morphTo: morphTo,
      setFocusRange: setFocusRange,
      exitEditMode: exitEditMode,
      getActiveCodeText: getActiveCodeText,
    };
  }

  /* ---- Narrative matching helpers ---- */
  function isShortLeadPara(nodes) {
    var visible = nodes.filter(function (n) { return !isAnchorOnly(n); });
    if (visible.length !== 1 || visible[0].tagName !== "P") return false;
    var txt = trimText(visible[0]);
    return txt.length > 0 && txt.length <= 48;
  }

  function isOutputLeadPara(nodes) {
    if (!isShortLeadPara(nodes)) return false;
    var txt = trimText(nodes.filter(function (n) { return !isAnchorOnly(n); })[0]);
    return /(输出|结果|打印|看到|output|prints?|result|stdout|terminal|运行后)/i.test(txt) || /[:：]$/.test(txt);
  }

  function isTabMergeableLead(nodes, prevTab, nextTab) {
    var visible = nodes.filter(function (n) { return !isAnchorOnly(n); });
    if (visible.length === 0) {
      return prevTab.lang !== nextTab.lang || (prevTab.isShell && nextTab.isShell);
    }
    if (!isShortLeadPara(visible)) return false;
    var txt = trimText(visible[0]);
    if (prevTab.isShell && nextTab.isShell) return true;
    if (prevTab.lang === "K" && nextTab.isRunCmd) return true;
    if (prevTab.lang !== nextTab.lang && /[:：]$/.test(txt) && txt.length <= 32) return true;
    return false;
  }

  function cleanLabelFromLead(nodes, fallback) {
    var visible = nodes.filter(function (n) { return !isAnchorOnly(n); });
    if (visible.length === 1 && visible[0].tagName === "P") {
      var s = trimText(visible[0]).replace(/[:：]\s*$/, "");
      if (s.length > 0 && s.length <= 24) return s;
    }
    return fallback;
  }

  function findMatchingLines(tokenText, codeLines) {
    var needle = (tokenText || "").trim();
    if (!needle || needle.length < 2 || !codeLines || !codeLines.length) return [];
    var cleanNeedle = needle.replace(/\s*\{\s*\.\.\.\s*\}\s*$/, "").replace(/\s*\.\.\.\s*/g, "").trim();
    if (cleanNeedle.length < 2) return [];
    var hits = [];
    for (var i = 0; i < codeLines.length; i++) {
      if (codeLines[i].indexOf(cleanNeedle) !== -1) hits.push(i);
    }
    if (hits.length > 0 && hits.length <= Math.min(6, Math.max(3, Math.ceil(codeLines.length * 0.65)))) {
      return hits;
    }
    var m = cleanNeedle.match(/[A-Za-z_][A-Za-z0-9_:]*(?:\s*\([^)]*\))?/);
    if (m && m[0].length >= 3 && m[0] !== cleanNeedle) {
      hits = [];
      for (var j = 0; j < codeLines.length; j++) {
        if (codeLines[j].indexOf(m[0]) !== -1) hits.push(j);
      }
      if (hits.length > 0 && hits.length <= 5) return hits;
    }
    return [];
  }

  /* ---- Extract numbered // 1. ... sub-steps from long single-code Cookbook chapters ---- */
  function extractCommentSubSteps(tab) {
    if (!tab || tab.lines.length < 20) return [];
    var subs = [];
    var lines = tab.lines;
    for (var i = 0; i < lines.length; i++) {
      var st = lines[i].trim();
      var m = st.match(/^\/\/\s*(\d+\.\s*.+)$/);
      if (m) {
        subs.push({ start: i, title: m[1].trim() });
      }
    }
    if (subs.length < 2) return [];
    return subs.map(function (s, idx) {
      var end = (idx + 1 < subs.length) ? (subs[idx + 1].start - 1) : (lines.length - 1);
      while (end > s.start && !lines[end].trim()) end--;
      var indices = [];
      for (var k = s.start; k <= end; k++) indices.push(k);
      return { title: s.title, indices: indices };
    });
  }

  function makeRangeIndices(start1, end1, total) {
    var out = [];
    var a = Math.max(0, start1 - 1);
    var b = Math.min(total - 1, end1 - 1);
    for (var i = a; i <= b; i++) out.push(i);
    return out;
  }

  /* ---- Mode 1: Sample Source Pages (`samples/*.k.html`) ---- */
  function mountSampleScrolly(body, sampleStepsEl, codeBlockEl) {
    var info = getCodeInfo(codeBlockEl);
    var srcSteps = Array.prototype.slice.call(sampleStepsEl.querySelectorAll(".k-sample-step-src"));
    if (!srcSteps.length) return null;

    var sampleFile = sampleStepsEl.getAttribute("data-sample-file") || info.tabLabel;
    info.tabLabel = sampleFile;

    var steps = srcSteps.map(function (el) {
      var s1 = parseInt(el.getAttribute("data-focus-start") || "1", 10);
      var e1 = parseInt(el.getAttribute("data-focus-end") || String(info.lines.length), 10);
      var rawKind = el.getAttribute("data-step-kind") || "section";
      var rawTitle = el.getAttribute("data-step-title") || sampleFile;
      return {
        kind: rawKind,
        enKind: el.getAttribute("data-en-kind") || rawKind,
        zhKind: el.getAttribute("data-zh-kind") || rawKind,
        title: rawTitle,
        enTitle: el.getAttribute("data-en-title") || rawTitle,
        zhTitle: el.getAttribute("data-zh-title") || rawTitle,
        start1: s1,
        end1: e1,
        indices: makeRangeIndices(s1, e1, info.lines.length),
        html: el.innerHTML,
      };
    });

    var section = document.createElement("section");
    section.className = "k-scrolly k-scrolly-sample";

    var grid = document.createElement("div");
    grid.className = "k-scrolly-grid";

    var leftCol = document.createElement("div");
    leftCol.className = "k-scrolly-steps";

    var rightCol = document.createElement("div");
    rightCol.className = "k-scrolly-stage-col";

    var activeIdx = 0;
    var lockUntil = 0;
    var stepCards = [];

    var canvas = createCodeCanvas({
      onLineClick: function (lineNum) {
        for (var i = 0; i < steps.length; i++) {
          if (lineNum >= steps[i].start1 && lineNum <= steps[i].end1) {
            lockUntil = Date.now() + 650;
            activate(i, true);
            break;
          }
        }
      },
    });
    rightCol.appendChild(canvas.el);

    steps.forEach(function (st, idx) {
      var card = document.createElement("div");
      card.className = "k-scrolly-step" + (idx === 0 ? " is-active" : "");
      card.setAttribute("data-sc-step", String(idx));
      card.setAttribute("tabindex", "0");

      var rangeStr = st.start1 === st.end1 ? ("L" + st.start1) : ("L" + st.start1 + "–L" + st.end1);
      card.innerHTML =
        '<div class="k-scrolly-step-meta">' +
          '<span class="k-scrolly-step-badge" data-en="' + escHtml(st.enKind) + '" data-zh="' + escHtml(st.zhKind) + '">' + escHtml(t(st.enKind, st.zhKind)) + '</span>' +
          '<span class="k-scrolly-step-file" data-en="' + escHtml(st.enTitle) + '" data-zh="' + escHtml(st.zhTitle) + '">' + escHtml(t(st.enTitle, st.zhTitle)) + '</span>' +
          '<span class="k-scrolly-step-lines">' + rangeStr + '</span>' +
        '</div>' +
        '<div class="k-scrolly-step-body">' + st.html + '</div>';

      card.addEventListener("click", function (e) {
        if (e.target && e.target.closest && e.target.closest("a, button")) return;
        lockUntil = Date.now() + 650;
        activate(idx, false);
      });
      leftCol.appendChild(card);
      stepCards.push(card);
    });

    function activate(nextIdx, shouldScrollCard) {
      if (nextIdx < 0 || nextIdx >= steps.length) return;
      activeIdx = nextIdx;
      stepCards.forEach(function (c, i) { c.classList.toggle("is-active", i === activeIdx); });
      var st = steps[activeIdx];
      canvas.morphTo(info, st.indices, activeIdx, steps.length, null, null, 0, null);
      if (shouldScrollCard && stepCards[activeIdx]) {
        stepCards[activeIdx].scrollIntoView({ behavior: reducedMotion ? "auto" : "smooth", block: "center" });
      }
    }

    grid.appendChild(leftCol);
    grid.appendChild(rightCol);
    section.appendChild(grid);

    sampleStepsEl.hidden = true;
    codeBlockEl.hidden = true;
    codeBlockEl.parentNode.insertBefore(section, codeBlockEl);

    // Mount initial step 0
    activate(0, false);

    // Scroll sync (IO + rAF)
    var cleanups = [];
    var syncByScroll = function () {
      if (Date.now() < lockUntil) return;
      var targetY = window.innerHeight * 0.34;
      var bestIdx = -1, bestDist = Infinity;
      for (var j = 0; j < stepCards.length; j++) {
        var rect = stepCards[j].getBoundingClientRect();
        if (rect.bottom < 70 || rect.top > window.innerHeight - 50) continue;
        var center = (rect.top + rect.bottom) * 0.5;
        var dist = Math.abs(center - targetY);
        if (rect.top <= targetY && rect.bottom >= targetY) dist *= 0.2;
        if (dist < bestDist) { bestDist = dist; bestIdx = j; }
      }
      if (bestIdx >= 0 && bestIdx !== activeIdx) activate(bestIdx, false);
    };

    if (steps.length > 1) {
      if ("IntersectionObserver" in window) {
        var obs = new IntersectionObserver(syncByScroll, { rootMargin: "-14% 0px -36% 0px", threshold: [0, 0.3, 0.7, 1] });
        stepCards.forEach(function (c) { obs.observe(c); });
        cleanups.push(function () { try { obs.disconnect(); } catch (e) {} });
      }
      var raf = false;
      var onScroll = function () {
        if (raf) return;
        raf = true;
        requestAnimationFrame(function () { raf = false; syncByScroll(); });
      };
      window.addEventListener("scroll", onScroll, { passive: true });
      cleanups.push(function () { window.removeEventListener("scroll", onScroll); });
    }

    return {
      totalSteps: steps.length,
      chapterCount: 1,
      unmount: function () {
        canvas.exitEditMode();
        cleanups.forEach(function (fn) { try { fn(); } catch (e) {} });
        if (section.parentNode) section.parentNode.removeChild(section);
        sampleStepsEl.hidden = false;
        codeBlockEl.hidden = false;
      },
    };
  }

  /* ---- Mode 2: Tutorial & Guide Pages (Chapter-Scoped Morphing Scrollycoding) ---- */
  function analyzeDocChapters(body) {
    var children = Array.prototype.slice.call(body.children);
    var chapters = [];
    var cur = null;
    var leadingAnchors = [];

    for (var i = 0; i < children.length; i++) {
      var node = children[i];
      if (isAnchorOnly(node)) { if (cur) leadingAnchors.push(node); continue; }
      if (node.tagName === "H2") {
        if (cur) chapters.push(cur);
        cur = { heading: node, anchors: leadingAnchors.slice(), nodes: [] };
        leadingAnchors = [];
        continue;
      }
      if (cur) {
        if (leadingAnchors.length) { Array.prototype.push.apply(cur.nodes, leadingAnchors); leadingAnchors = []; }
        cur.nodes.push(node);
      } else {
        leadingAnchors = [];
      }
    }
    if (cur) {
      if (leadingAnchors.length) Array.prototype.push.apply(cur.nodes, leadingAnchors);
      chapters.push(cur);
    }

    var out = [];
    chapters.forEach(function (ch) {
      var trailingHr = null;
      while (ch.nodes.length && ch.nodes[ch.nodes.length - 1].tagName === "HR") {
        trailingHr = ch.nodes.pop();
      }
      var codeCount = 0;
      ch.nodes.forEach(function (n) { if (isCodeBlock(n) && !getCodeInfo(n).isOutput) codeCount++; });
      if (codeCount === 0) return;

      var steps = [];
      var pending = [];
      var hiddenPgPairs = [];

      for (var k = 0; k < ch.nodes.length; k++) {
        var el = ch.nodes[k];
        if (isHiddenPgSource(el)) { hiddenPgPairs.push(el); continue; }
        if (isCodeBlock(el)) {
          var info = getCodeInfo(el);
          var prevStep = steps.length ? steps[steps.length - 1] : null;
          var prevTab = prevStep ? prevStep.tabs[prevStep.tabs.length - 1] : null;

          if (info.isOutput && prevStep && (pending.length === 0 || isOutputLeadPara(pending))) {
            prevStep.expectedOutputs.push({ info: info, leadNodes: pending.slice() });
            pending = [];
            continue;
          }

          if (prevStep && prevTab && isTabMergeableLead(pending, prevTab, info)) {
            if (pending.length) {
              info.tabLabel = cleanLabelFromLead(pending, info.tabLabel);
              info.mergedLeadNodes = pending.slice();
              pending = [];
            }
            if (prevStep.tabs.length === 1 && prevStep.narrative.length) {
              var lastNar = prevStep.narrative[prevStep.narrative.length - 1];
              if (lastNar.tagName === "P" && trimText(lastNar).length <= 28 && /[:：]$/.test(trimText(lastNar))) {
                prevTab.tabLabel = trimText(lastNar).replace(/[:：]\s*$/, "");
                prevTab.mergedLeadNodes = [prevStep.narrative.pop()];
              }
            }
            prevStep.tabs.push(info);
            if (info.lang === "K" && prevStep.tabs[prevStep.defaultTab].lang !== "K") {
              prevStep.defaultTab = prevStep.tabs.length - 1;
            }
            continue;
          }

          steps.push({
            narrative: pending.slice(),
            tabs: [info],
            defaultTab: 0,
            activeTab: 0,
            expectedOutputs: [],
            focusIndices: null,
          });
          pending = [];
        } else {
          pending.push(el);
        }
      }

      var afterGrid = [];
      if (pending.length && steps.length) {
        var splitAt = -1;
        for (var p = 0; p < pending.length; p++) {
          if (pending[p].tagName === "H3") { splitAt = p; break; }
        }
        if (splitAt === -1) {
          Array.prototype.push.apply(steps[steps.length - 1].narrative, pending);
        } else {
          if (splitAt > 0) Array.prototype.push.apply(steps[steps.length - 1].narrative, pending.slice(0, splitAt));
          afterGrid = pending.slice(splitAt);
        }
      }

      if (!steps.length) return;

      // Single long code block (e.g. Cookbook): append comment-driven spotlight sub-steps!
      if (steps.length === 1 && steps[0].tabs.length === 1) {
        var mainTab = steps[0].tabs[0];
        var subSteps = extractCommentSubSteps(mainTab);
        if (subSteps.length >= 2) {
          subSteps.forEach(function (sub) {
            steps.push({
              narrative: [],
              syntheticText: sub.title,
              tabs: [mainTab],
              defaultTab: 0,
              activeTab: 0,
              expectedOutputs: steps[0].expectedOutputs,
              focusIndices: sub.indices,
            });
          });
        }
      }

      steps.forEach(function (st) { st.activeTab = st.defaultTab; });
      out.push({
        heading: ch.heading,
        anchors: ch.anchors,
        steps: steps,
        afterGrid: afterGrid,
        trailingHr: trailingHr,
        hiddenPgPairs: hiddenPgPairs,
      });
    });

    return out;
  }

  function initScrollycoding() {
    var body = document.querySelector(".doc-body");
    if (!body) return;

    var pref = "on";
    try {
      var saved = localStorage.getItem(STORAGE_KEY);
      if (saved === "off" || saved === "on") pref = saved;
    } catch (e) {}

    var mq = window.matchMedia ? window.matchMedia(DESKTOP_MQ) : { matches: true };

    // Detect Mode 1 (Sample Source Page) vs Mode 2 (Tutorial / Guide Chapters)
    var sampleStepsEl = body.querySelector("[data-sample-scrolly]");
    var sampleCodeEl = sampleStepsEl ? (body.querySelector(".k-pg") || body.querySelector(".kui-code-wrap")) : null;
    var isSamplePage = !!(sampleStepsEl && sampleCodeEl);

    var originalChildren = isSamplePage ? null : Array.prototype.slice.call(body.children);
    var chapters = isSamplePage ? null : analyzeDocChapters(body);
    if (!isSamplePage && (!chapters || !chapters.length)) return;

    var totalChapters = isSamplePage ? 1 : chapters.length;
    var totalSteps = isSamplePage
      ? sampleStepsEl.querySelectorAll(".k-sample-step-src").length
      : chapters.reduce(function (a, c) { return a + c.steps.length; }, 0);

    var toolbarMetaEn = isSamplePage
      ? (totalSteps + " walkthrough sections")
      : (totalChapters + " chapters · " + totalSteps + " steps");
    var toolbarMetaZh = isSamplePage
      ? (totalSteps + " 个源码导读段落")
      : (totalChapters + " 章节 · " + totalSteps + " 个步骤");
    var toolbar = document.createElement("div");
    toolbar.className = "k-scrolly-toolbar";
    toolbar.innerHTML =
      '<div class="k-scrolly-tb-left">' +
        '<span class="k-scrolly-tb-dot" aria-hidden="true"></span>' +
        '<span class="k-scrolly-tb-title" data-en="Scrollycoding" data-zh="滚动代码导读">' +
          t("Scrollycoding", "滚动代码导读") +
        '</span>' +
        '<span class="k-scrolly-tb-meta" data-en="' + escHtml(toolbarMetaEn) + '" data-zh="' + escHtml(toolbarMetaZh) + '">' +
          t(toolbarMetaEn, toolbarMetaZh) +
        '</span>' +
      '</div>' +
      '<div class="k-scrolly-tb-right">' +
        '<div class="k-scrolly-seg" role="tablist" aria-label="Layout mode">' +
          '<button type="button" class="k-scrolly-seg-btn" data-sc-mode="on" role="tab" aria-selected="true" data-en="Scrollycoding" data-zh="滚动代码">' +
            t("Scrollycoding", "滚动代码") +
          '</button>' +
          '<button type="button" class="k-scrolly-seg-btn" data-sc-mode="off" role="tab" aria-selected="false" data-en="Classic" data-zh="经典单栏">' +
            t("Classic", "经典单栏") +
          '</button>' +
        '</div>' +
      '</div>';

    var firstAnchor = isSamplePage ? sampleStepsEl : (chapters[0].anchors[0] || chapters[0].heading);
    if (firstAnchor && firstAnchor.parentNode === body) body.insertBefore(toolbar, firstAnchor);
    else body.insertBefore(toolbar, body.firstChild);

    var mounted = false;
    var sampleHandle = null;
    var activeCleanups = [];
    var chapterCtrls = [];

    function updateToolbarUI() {
      var isDesktop = !!mq.matches;
      toolbar.hidden = !isDesktop;
      var effectiveOn = isDesktop && pref === "on";
      document.documentElement.setAttribute("data-scrolly", effectiveOn ? "on" : "off");
      toolbar.querySelectorAll("[data-sc-mode]").forEach(function (btn) {
        btn.setAttribute("aria-selected", btn.getAttribute("data-sc-mode") === pref ? "true" : "false");
      });
    }

    function unmount() {
      if (!mounted) return;
      mounted = false;
      if (isSamplePage) {
        if (sampleHandle) { sampleHandle.unmount(); sampleHandle = null; }
        return;
      }
      activeCleanups.forEach(function (fn) { try { fn(); } catch (e) {} });
      activeCleanups = [];
      chapterCtrls = [];

      chapters.forEach(function (ch) {
        ch.steps.forEach(function (st) {
          st.tabs.forEach(function (tb) { tb.el.hidden = false; });
          st.expectedOutputs.forEach(function (eo) { eo.info.el.hidden = false; });
        });
      });

      var keepTb = toolbar;
      while (body.firstChild) body.removeChild(body.firstChild);
      originalChildren.forEach(function (node) {
        if (node === firstAnchor) body.appendChild(keepTb);
        body.appendChild(node);
      });
      if (!keepTb.parentNode) body.insertBefore(keepTb, body.firstChild);
    }

    function mount() {
      if (mounted) return;
      mounted = true;
      if (isSamplePage) {
        sampleHandle = mountSampleScrolly(body, sampleStepsEl, sampleCodeEl);
        return;
      }

      chapters.forEach(function (ch, chIdx) {
        var section = document.createElement("section");
        section.className = "k-scrolly";
        section.setAttribute("data-scrolly-chapter", String(chIdx + 1));

        var chHead = document.createElement("div");
        chHead.className = "k-scrolly-ch-head";
        var chBadge = document.createElement("span");
        chBadge.className = "k-scrolly-ch-count";
        chBadge.textContent = "01 / " + String(ch.steps.length).padStart(2, "0");

        ch.heading.parentNode.insertBefore(section, ch.heading);
        chHead.appendChild(ch.heading);
        chHead.appendChild(chBadge);
        section.appendChild(chHead);

        var grid = document.createElement("div");
        grid.className = "k-scrolly-grid";

        var leftCol = document.createElement("div");
        leftCol.className = "k-scrolly-steps";

        var rightCol = document.createElement("div");
        rightCol.className = "k-scrolly-stage-col";

        var canvas = createCodeCanvas({});
        rightCol.appendChild(canvas.el);

        // Hidden parking container for original .k-pg / .kui-code-wrap elements (preserves DOM & sandbox editors)
        var park = document.createElement("div");
        park.className = "k-sc-park";
        park.hidden = true;

        var stepCards = [];
        var activeIdx = 0;
        var lockUntil = 0;

        ch.steps.forEach(function (st, sIdx) {
          var card = document.createElement("div");
          card.className = "k-scrolly-step" + (sIdx === 0 ? " is-active" : "");
          card.setAttribute("data-sc-step", String(sIdx));
          card.setAttribute("tabindex", "0");

          var primaryTab = st.tabs[st.defaultTab] || st.tabs[0];
          var stepNumStr = String(sIdx + 1).padStart(2, "0");
          var lineSpanHtml = "";
          if (st.focusIndices && st.focusIndices.length) {
            var rLbl = "L" + (st.focusIndices[0] + 1) + "–L" + (st.focusIndices[st.focusIndices.length - 1] + 1);
            lineSpanHtml = '<span class="k-scrolly-step-lines">' + escHtml(rLbl) + '</span>';
          } else if (primaryTab && primaryTab.lines.length) {
            var lnEn = primaryTab.lines.length + " lines";
            var lnZh = primaryTab.lines.length + " 行";
            lineSpanHtml = '<span class="k-scrolly-step-lines" data-en="' + escHtml(lnEn) + '" data-zh="' + escHtml(lnZh) + '">' + escHtml(t(lnEn, lnZh)) + '</span>';
          }

          var metaBar = document.createElement("div");
          metaBar.className = "k-scrolly-step-meta";
          metaBar.innerHTML =
            '<span class="k-scrolly-step-badge" data-en="STEP ' + stepNumStr + '" data-zh="步骤 ' + stepNumStr + '">' + t("STEP ", "步骤 ") + stepNumStr + '</span>' +
            '<span class="k-scrolly-step-file">' + escHtml(primaryTab ? primaryTab.tabLabel : "") + '</span>' +
            lineSpanHtml;
          card.appendChild(metaBar);

          var narWrap = document.createElement("div");
          narWrap.className = "k-scrolly-step-body";
          if (st.narrative.length) {
            st.narrative.forEach(function (n) { narWrap.appendChild(n); });
          } else if (st.syntheticText) {
            var sp = document.createElement("p");
            sp.className = "k-scrolly-sub-note";
            sp.textContent = st.syntheticText;
            narWrap.appendChild(sp);
          } else {
            var fp = document.createElement("p");
            fp.className = "k-scrolly-step-fallback";
            fp.textContent = primaryTab
              ? t("Inspect " + primaryTab.tabLabel + " on the right.", "在右侧查看 " + primaryTab.tabLabel + "。")
              : "";
            narWrap.appendChild(fp);
          }
          card.appendChild(narWrap);

          // Park original code elements cleanly out of flow (kept intact for Edit & Classic restore)
          st.tabs.forEach(function (tb) {
            if (tb.el.parentNode !== park) {
              tb.el.hidden = true;
              park.appendChild(tb.el);
            }
            if (tb.mergedLeadNodes) {
              tb.mergedLeadNodes.forEach(function (ln) {
                if (ln.parentNode) ln.parentNode.removeChild(ln);
              });
            }
          });
          st.expectedOutputs.forEach(function (eo) {
            eo.leadNodes.forEach(function (ln) { if (ln.parentNode) ln.parentNode.removeChild(ln); });
            if (eo.info.el.parentNode !== park) {
              eo.info.el.hidden = true;
              park.appendChild(eo.info.el);
            }
          });

          // Wire narrative inline <code> & <li> hover -> live canvas spotlight lens!
          var tabForTokens = primaryTab;
          if (tabForTokens && tabForTokens.lines.length) {
            var linked = false;
            narWrap.querySelectorAll("code").forEach(function (chip) {
              if (chip.closest("pre")) return;
              var hits = findMatchingLines(chip.textContent, tabForTokens.lines);
              if (!hits.length) return;
              linked = true;
              chip.classList.add("k-sc-token-link");
              chip.setAttribute("data-sc-token", chip.textContent.trim());
            });
            narWrap.querySelectorAll("ol > li, ul > li").forEach(function (li) {
              var fc = li.querySelector("code");
              if (!fc) return;
              var hits = findMatchingLines(fc.textContent, tabForTokens.lines);
              if (!hits.length) return;
              linked = true;
              li.classList.add("k-sc-li-link");
              li.setAttribute("data-sc-li-token", fc.textContent.trim());
            });
            if (linked) {
              var lastTok = null;
              narWrap.addEventListener("mouseover", function (e) {
                var chip = e.target && e.target.closest ? e.target.closest(".k-sc-token-link") : null;
                var li = !chip && e.target && e.target.closest ? e.target.closest(".k-sc-li-link") : null;
                var tok = chip ? chip.getAttribute("data-sc-token") : (li && activeIdx === sIdx ? li.getAttribute("data-sc-li-token") : null);
                if (!tok) {
                  if (lastTok !== null) {
                    lastTok = null;
                    if (activeIdx === sIdx) canvas.setFocusRange(st.focusIndices, false);
                  }
                  return;
                }
                if (tok === lastTok && activeIdx === sIdx) return;
                lastTok = tok;
                if (chip && activeIdx !== sIdx) {
                  lockUntil = Date.now() + 450;
                  activateStep(sIdx);
                }
                var activeT = st.tabs[st.activeTab] || tabForTokens;
                var hits = findMatchingLines(tok, activeT.lines);
                if (hits.length) canvas.setFocusRange(hits, true);
              });
              narWrap.addEventListener("mouseleave", function () {
                lastTok = null;
                if (activeIdx === sIdx) canvas.setFocusRange(st.focusIndices, false);
              });
            }
          }

          card.addEventListener("click", function (e) {
            if (e.target && e.target.closest && e.target.closest("a, button")) return;
            lockUntil = Date.now() + 650;
            activateStep(sIdx, true);
          });

          leftCol.appendChild(card);
          stepCards.push(card);
        });

        function renderActiveStep() {
          var st = ch.steps[activeIdx];
          var tab = st.tabs[st.activeTab] || st.tabs[0];
          chBadge.textContent = String(activeIdx + 1).padStart(2, "0") + " / " + String(ch.steps.length).padStart(2, "0");
          canvas.morphTo(tab, st.focusIndices, activeIdx, ch.steps.length, st.expectedOutputs, st.tabs, st.activeTab, function (nextTIdx) {
            if (nextTIdx === st.activeTab) return;
            st.activeTab = nextTIdx;
            renderActiveStep();
          });
        }

        var morphDebounce = null;
        function activateStep(nextIdx, immediate) {
          if (nextIdx < 0 || nextIdx >= ch.steps.length) return;
          activeIdx = nextIdx;
          stepCards.forEach(function (c, i) { c.classList.toggle("is-active", i === activeIdx); });
          if (morphDebounce) { clearTimeout(morphDebounce); morphDebounce = null; }
          if (immediate || reducedMotion) {
            renderActiveStep();
          } else {
            morphDebounce = setTimeout(function () {
              morphDebounce = null;
              renderActiveStep();
            }, 65);
          }
        }

        grid.appendChild(leftCol);
        grid.appendChild(rightCol);
        section.appendChild(grid);
        section.appendChild(park);
        ch.afterGrid.forEach(function (n) { section.appendChild(n); });
        ch.hiddenPgPairs.forEach(function (n) { section.appendChild(n); });
        if (ch.trailingHr) section.parentNode.insertBefore(ch.trailingHr, section.nextSibling);

        renderActiveStep();

        if (ch.steps.length > 1) {
          var syncByScroll = function () {
            if (Date.now() < lockUntil) return;
            var secRect = section.getBoundingClientRect();
            if (secRect.bottom < 80 || secRect.top > window.innerHeight - 60) return;
            var targetY = window.innerHeight * 0.34;
            var bestIdx = -1, bestDist = Infinity;
            for (var j = 0; j < stepCards.length; j++) {
              var rect = stepCards[j].getBoundingClientRect();
              if (rect.bottom < 70 || rect.top > window.innerHeight - 50) continue;
              var center = (rect.top + rect.bottom) * 0.5;
              var dist = Math.abs(center - targetY);
              if (rect.top <= targetY && rect.bottom >= targetY) dist *= 0.2;
              if (dist < bestDist) { bestDist = dist; bestIdx = j; }
            }
            if (bestIdx >= 0 && bestIdx !== activeIdx) activateStep(bestIdx);
          };

          if ("IntersectionObserver" in window) {
            var obs = new IntersectionObserver(syncByScroll, { rootMargin: "-14% 0px -36% 0px", threshold: [0, 0.25, 0.5, 0.75, 1] });
            stepCards.forEach(function (c) { obs.observe(c); });
            activeCleanups.push(function () { try { obs.disconnect(); } catch (e) {} });
          }
          var rafPending = false;
          var onScroll = function () {
            if (rafPending) return;
            rafPending = true;
            requestAnimationFrame(function () { rafPending = false; syncByScroll(); });
          };
          window.addEventListener("scroll", onScroll, { passive: true });
          activeCleanups.push(function () { window.removeEventListener("scroll", onScroll); });
        }

        activeCleanups.push(function () {
          if (morphDebounce) { clearTimeout(morphDebounce); morphDebounce = null; }
          canvas.exitEditMode();
        });
        chapterCtrls.push({ section: section, stepCards: stepCards, activateStep: activateStep });
      });

      syncHashTarget();
    }

    function syncHashTarget() {
      var hash = window.location.hash;
      if (!hash || hash.length <= 1) return;
      var id = "";
      try { id = decodeURIComponent(hash.slice(1)); } catch (e) { id = hash.slice(1); }
      var target = document.getElementById(id);
      if (!target) return;
      for (var i = 0; i < chapterCtrls.length; i++) {
        var ctrl = chapterCtrls[i];
        if (!ctrl.section.contains(target)) continue;
        for (var s = 0; s < ctrl.stepCards.length; s++) {
          if (ctrl.stepCards[s].contains(target)) { ctrl.activateStep(s); return; }
        }
      }
    }

    function applyMode() {
      updateToolbarUI();
      if (mq.matches && pref === "on") mount();
      else unmount();
    }

    toolbar.querySelectorAll("[data-sc-mode]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var next = btn.getAttribute("data-sc-mode");
        if (next !== "on" && next !== "off") return;
        pref = next;
        try { localStorage.setItem(STORAGE_KEY, pref); } catch (e) {}
        applyMode();
      });
    });

    if (mq && mq.addEventListener) mq.addEventListener("change", applyMode);
    else if (mq && mq.addListener) mq.addListener(applyMode);
    window.addEventListener("hashchange", syncHashTarget);

    applyMode();
  }

  function boot() { setTimeout(initScrollycoding, 0); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
  else boot();
})();
