/* ============================================================================
 * Code Hike-Style Scrollycoding Layout for K Language Tutorials & Guides
 * - Zero dependencies, restrained KUI editorial styling, light/dark & accent-aware
 * - Preserves live runnable .k-pg sandboxes, ASM/Proof drawer, Copy, and #anchors
 * - Automatically degrades cleanly to inline single-column on <1080px or Classic mode
 * ============================================================================ */
(function () {
  var STORAGE_KEY = "k-scrolly-mode";
  var DESKTOP_MQ = "(min-width: 1080px)";
  var reducedMotion = !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);

  function isZh() {
    return (document.documentElement.getAttribute("data-lang") ||
      document.documentElement.getAttribute("data-page-lang") || "en") === "zh";
  }

  function t(en, zh) {
    return isZh() ? zh : en;
  }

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

  function getCodeInfo(el) {
    if (el.classList.contains("k-pg")) {
      var fileEl = el.querySelector(".k-pg-file");
      var ed = el.querySelector(".k-ed-input");
      var code = ed ? ed.value.replace(/\r\n/g, "\n") : "";
      return {
        el: el,
        kind: "pg",
        lang: "K",
        tabLabel: fileEl ? trimText(fileEl) : "example.k",
        code: code,
        lines: code ? code.split("\n") : [],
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
    var lines = rawCode ? rawCode.split("\n") : [];
    var preClass = (pre && pre.className) || "";
    var isOut = lang === "Output" || lang === "Text" || /\btext\b/.test(preClass);
    var isShell = lang === "Bash" || lang === "Shell" || lang === "PowerShell";
    var isRunCmd = isShell && lines.length <= 2 && /^(?:\$\s*)?k\s+\S+/.test(rawCode.trim());
    var tabLabel = lang;
    if (lang === "K") {
      var m = rawCode.match(/\bfn\s+([A-Za-z_]\w*)/) || rawCode.match(/\b(?:struct|enum)\s+([A-Za-z_]\w*)/);
      tabLabel = m ? m[1] + ".k" : "K";
    }
    return {
      el: el,
      kind: "wrap",
      lang: lang,
      tabLabel: tabLabel,
      code: rawCode,
      lines: lines,
      isOutput: isOut,
      isShell: isShell,
      isRunCmd: isRunCmd,
    };
  }

  function isShortLeadPara(nodes) {
    var visible = nodes.filter(function (n) { return !isAnchorOnly(n); });
    if (visible.length !== 1) return false;
    var el = visible[0];
    if (el.tagName !== "P") return false;
    var txt = trimText(el);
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
      // Consecutive code blocks (e.g. C++ / Rust / K comparisons)
      return prevTab.lang !== nextTab.lang || (prevTab.isShell && nextTab.isShell);
    }
    if (!isShortLeadPara(visible)) return false;
    var txt = trimText(visible[0]);
    // e.g. "**Windows (PowerShell)：**" or "接着在终端里进入这个文件夹，输入："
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

  function deriveStepTitle(step, stepIdx) {
    for (var i = step.narrative.length - 1; i >= 0; i--) {
      var n = step.narrative[i];
      if (n.tagName === "H3" || n.tagName === "H4") {
        return trimText(n);
      }
    }
    var primary = step.tabs[step.defaultTab] || step.tabs[0];
    if (primary) {
      if (primary.kind === "pg") return primary.tabLabel;
      if (primary.lang === "K" && primary.tabLabel !== "K") return primary.tabLabel;
      return primary.tabLabel;
    }
    return (isZh() ? "步骤 " : "Step ") + (stepIdx + 1);
  }

  /* ---- Enhance static .kui-code-wrap with line numbers & spotlight-able rows ---- */
  function prepareStaticLines(wrapEl) {
    if (wrapEl.getAttribute("data-sc-lines") === "1") return;
    var codeEl = wrapEl.querySelector("pre > code");
    if (!codeEl) return;

    // Pandoc emits direct child <span id="cbX-Y"> per line inside code.sourceCode
    var directSpans = Array.prototype.filter.call(codeEl.children, function (c) {
      return c.tagName === "SPAN" && /^cb\d+-\d+$/.test(c.id || "");
    });

    if (directSpans.length > 0) {
      wrapEl.setAttribute("data-sc-lines", "1");
      wrapEl.classList.add("k-sc-has-lines");
      directSpans.forEach(function (sp, idx) {
        sp.classList.add("k-sc-line");
        sp.setAttribute("data-ln", String(idx + 1));
      });
      return;
    }

    // Fallback for non-Pandoc <pre><code> blocks: split by newline safely
    var raw = (codeEl.textContent || "").replace(/\r\n/g, "\n").replace(/\n$/, "");
    var lines = raw.split("\n");
    if (!lines.length) return;
    wrapEl.setAttribute("data-sc-lines", "1");
    wrapEl.classList.add("k-sc-has-lines");
    codeEl.innerHTML = lines.map(function (ln, idx) {
      return '<span class="k-sc-line" data-ln="' + (idx + 1) + '">' + escHtml(ln || " ") + "</span>";
    }).join("\n");
  }

  /* ---- Compute simple line diff between two code strings ---- */
  function computeNewLineIndices(prevLines, currLines) {
    if (!prevLines || !prevLines.length || !currLines || !currLines.length) return null;
    var prevSet = Object.create(null);
    var prevNorm = [];
    for (var i = 0; i < prevLines.length; i++) {
      var k = prevLines[i].trim();
      if (k) { prevSet[k] = (prevSet[k] || 0) + 1; prevNorm.push(k); }
    }
    var shared = 0;
    var nonEmptyCurr = 0;
    var newIdx = [];
    for (var j = 0; j < currLines.length; j++) {
      var c = currLines[j].trim();
      if (!c) continue;
      nonEmptyCurr++;
      if (prevSet[c] > 0) {
        shared++;
        prevSet[c]--;
      } else {
        newIdx.push(j);
      }
    }
    // Only apply diff-focus if snippets actually share meaningful context (>= 20% overlap and at least 1 changed line)
    if (nonEmptyCurr < 2 || shared === 0 || newIdx.length === 0 || newIdx.length === nonEmptyCurr) return null;
    if (shared / Math.max(prevNorm.length, nonEmptyCurr) < 0.18) return null;
    return newIdx;
  }

  /* ---- Apply / clear spotlight lines on either .kui-code-wrap or .k-pg ---- */
  function clearSpotlight(tab) {
    if (!tab || !tab.el) return;
    if (tab.kind === "wrap") {
      tab.el.classList.remove("k-sc-spot-active");
      tab.el.querySelectorAll(".k-sc-line.is-spotlight").forEach(function (el) {
        el.classList.remove("is-spotlight");
      });
    } else if (tab.kind === "pg") {
      var ov = tab.el.querySelector(".k-sc-pg-overlay");
      if (ov) ov.innerHTML = "";
      tab.el.classList.remove("k-sc-spot-active");
    }
  }

  function applySpotlight(tab, lineIndices, kindClass) {
    if (!tab || !tab.el || !lineIndices || !lineIndices.length) {
      clearSpotlight(tab);
      return;
    }
    var cls = kindClass || "is-spotlight";
    if (tab.kind === "wrap") {
      prepareStaticLines(tab.el);
      var rows = tab.el.querySelectorAll(".k-sc-line");
      if (!rows.length) return;
      var set = Object.create(null);
      lineIndices.forEach(function (idx) { set[idx] = true; });
      rows.forEach(function (row, i) {
        row.classList.remove("is-spotlight", "is-diff-new");
        if (set[i]) row.classList.add(cls);
      });
      tab.el.classList.toggle("k-sc-spot-active", cls === "is-spotlight");
      tab.el.classList.toggle("k-sc-diff-active", cls === "is-diff-new");
      if (cls === "is-spotlight") {
        var firstRow = rows[lineIndices[0]];
        if (firstRow && firstRow.scrollIntoView) {
          var pre = tab.el.querySelector("pre");
          if (pre && pre.scrollHeight > pre.clientHeight + 8) {
            var targetTop = Math.max(0, firstRow.offsetTop - pre.clientHeight * 0.35);
            pre.scrollTo({ top: targetTop, behavior: reducedMotion ? "auto" : "smooth" });
          }
        }
      }
    } else if (tab.kind === "pg") {
      var stage = tab.el.querySelector(".k-ed-stage");
      var ed = tab.el.querySelector(".k-ed-input");
      if (!stage || !ed) return;
      var ov = stage.querySelector(".k-sc-pg-overlay");
      if (!ov) {
        ov = document.createElement("div");
        ov.className = "k-sc-pg-overlay";
        ov.setAttribute("aria-hidden", "true");
        stage.insertBefore(ov, stage.firstChild);
      }
      var LINE_H = 22;
      var PAD_TOP = 14;
      var scrollTop = ed.scrollTop || 0;
      var html = [];
      for (var i = 0; i < lineIndices.length; i++) {
        var top = PAD_TOP + lineIndices[i] * LINE_H - scrollTop;
        html.push('<div class="k-sc-pg-band ' + cls + '" style="top:' + top + 'px;height:' + LINE_H + 'px"></div>');
      }
      ov.innerHTML = html.join("");
      tab.el.classList.toggle("k-sc-spot-active", cls === "is-spotlight");
      if (cls === "is-spotlight" && ed.scrollHeight > ed.clientHeight + 8) {
        var tTop = Math.max(0, PAD_TOP + lineIndices[0] * LINE_H - ed.clientHeight * 0.35);
        ed.scrollTo({ top: tTop, behavior: reducedMotion ? "auto" : "smooth" });
        // Re-sync overlay after scroll
        var syncBands = function () {
          var st = ed.scrollTop || 0;
          var bands = ov.querySelectorAll(".k-sc-pg-band");
          for (var b = 0; b < bands.length && b < lineIndices.length; b++) {
            bands[b].style.top = (PAD_TOP + lineIndices[b] * LINE_H - st) + "px";
          }
        };
        setTimeout(syncBands, 60);
        setTimeout(syncBands, 220);
      }
    }
  }

  function clearDiff(tab) {
    if (!tab || !tab.el) return;
    if (tab.kind === "wrap") {
      tab.el.classList.remove("k-sc-diff-active");
      tab.el.querySelectorAll(".k-sc-line.is-diff-new").forEach(function (el) {
        el.classList.remove("is-diff-new");
      });
    } else if (tab.kind === "pg") {
      var ov = tab.el.querySelector(".k-sc-pg-overlay");
      if (ov) {
        ov.querySelectorAll(".is-diff-new").forEach(function (n) { n.remove(); });
      }
    }
  }

  /* ---- Find matching code lines for an inline <code> snippet in narrative ---- */
  function findMatchingLines(tokenText, codeLines) {
    var needle = (tokenText || "").trim();
    if (!needle || needle.length < 2 || !codeLines || !codeLines.length) return [];
    // Ignore plain filenames or prose markers unless they appear verbatim
    var cleanNeedle = needle.replace(/\s*\{\s*\.\.\.\s*\}\s*$/, "").replace(/\s*\.\.\.\s*/g, "").trim();
    if (cleanNeedle.length < 2) return [];
    var hits = [];
    for (var i = 0; i < codeLines.length; i++) {
      if (codeLines[i].indexOf(cleanNeedle) !== -1) hits.push(i);
    }
    if (hits.length > 0 && hits.length <= Math.min(6, Math.max(3, Math.ceil(codeLines.length * 0.65)))) {
      return hits;
    }
    // Try identifier match (e.g. `fn main()` -> `fn main`, `coins += 20` -> `coins +=`)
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

  /* ---- Build all chapter scrollycoding models from .doc-body ---- */
  function analyzeDocument(body) {
    var children = Array.prototype.slice.call(body.children);
    var chapters = [];
    var cur = null;

    // Collect chapters split on H2 (keeping preceding anchor-only elements with their H2)
    var leadingAnchors = [];
    for (var i = 0; i < children.length; i++) {
      var node = children[i];
      if (isAnchorOnly(node)) {
        if (cur) leadingAnchors.push(node);
        continue;
      }
      if (node.tagName === "H2") {
        if (cur) chapters.push(cur);
        cur = {
          heading: node,
          anchors: leadingAnchors.slice(),
          nodes: [],
        };
        leadingAnchors = [];
        continue;
      }
      if (cur) {
        if (leadingAnchors.length) {
          Array.prototype.push.apply(cur.nodes, leadingAnchors);
          leadingAnchors = [];
        }
        cur.nodes.push(node);
      } else {
        leadingAnchors = [];
      }
    }
    if (cur) {
      if (leadingAnchors.length) Array.prototype.push.apply(cur.nodes, leadingAnchors);
      chapters.push(cur);
    }

    // For each chapter, group nodes into Scrollycoding steps
    var scrollyChapters = [];
    chapters.forEach(function (ch) {
      // Strip trailing <hr> from chapter nodes (keep it outside the scrolly wrapper)
      var trailingHr = null;
      while (ch.nodes.length && ch.nodes[ch.nodes.length - 1].tagName === "HR") {
        trailingHr = ch.nodes.pop();
      }

      var codeCount = 0;
      ch.nodes.forEach(function (n) {
        if (isCodeBlock(n) && !getCodeInfo(n).isOutput) codeCount++;
      });
      if (codeCount === 0) return; // Leave code-less chapters untouched

      var steps = [];
      var pending = [];
      var hiddenPgPairs = [];

      for (var k = 0; k < ch.nodes.length; k++) {
        var el = ch.nodes[k];
        if (isHiddenPgSource(el)) {
          hiddenPgPairs.push(el);
          continue;
        }
        if (isCodeBlock(el)) {
          var info = getCodeInfo(el);
          var prevStep = steps.length ? steps[steps.length - 1] : null;
          var prevTab = prevStep ? prevStep.tabs[prevStep.tabs.length - 1] : null;

          // Case 1: Expected output block right after a step
          if (info.isOutput && prevStep && (pending.length === 0 || isOutputLeadPara(pending))) {
            prevStep.expectedOutputs.push({
              info: info,
              leadNodes: pending.slice(),
            });
            pending = [];
            continue;
          }

          // Case 2: Multi-tab code group (C++/Rust/K, macOS/Windows, or K + 1-line k run cmd)
          if (prevStep && prevTab && isTabMergeableLead(pending, prevTab, info)) {
            if (pending.length) {
              info.tabLabel = cleanLabelFromLead(pending, info.tabLabel);
              info.mergedLeadNodes = pending.slice();
              pending = [];
            }
            // If previous tab was macOS/Linux and had a bold label at end of its narrative, refine its tabLabel
            if (prevStep.tabs.length === 1 && prevStep.narrative.length) {
              var lastNar = prevStep.narrative[prevStep.narrative.length - 1];
              if (lastNar.tagName === "P" && trimText(lastNar).length <= 28 && /[:：]$/.test(trimText(lastNar))) {
                prevTab.tabLabel = trimText(lastNar).replace(/[:：]\s*$/, "");
                prevTab.mergedLeadNodes = [prevStep.narrative.pop()];
              }
            }
            prevStep.tabs.push(info);
            // Prefer K tab as default if merging C++/Rust/K
            if (info.lang === "K" && prevStep.tabs[prevStep.defaultTab].lang !== "K") {
              prevStep.defaultTab = prevStep.tabs.length - 1;
            }
            continue;
          }

          // Case 3: New step
          steps.push({
            narrative: pending.slice(),
            tabs: [info],
            defaultTab: 0,
            activeTab: 0,
            expectedOutputs: [],
          });
          pending = [];
        } else {
          pending.push(el);
        }
      }

      // Handle trailing narrative after the last code block in this chapter
      var afterGrid = [];
      if (pending.length && steps.length) {
        // Split at first H3 that has no following code block so summary tables sit full-width below
        var splitAt = -1;
        for (var p = 0; p < pending.length; p++) {
          if (pending[p].tagName === "H3") {
            splitAt = p;
            break;
          }
        }
        if (splitAt === -1) {
          Array.prototype.push.apply(steps[steps.length - 1].narrative, pending);
        } else {
          if (splitAt > 0) {
            Array.prototype.push.apply(steps[steps.length - 1].narrative, pending.slice(0, splitAt));
          }
          afterGrid = pending.slice(splitAt);
        }
      }

      if (!steps.length) return;
      steps.forEach(function (st, idx) {
        st.activeTab = st.defaultTab;
        st.title = deriveStepTitle(st, idx);
      });

      scrollyChapters.push({
        heading: ch.heading,
        anchors: ch.anchors,
        steps: steps,
        afterGrid: afterGrid,
        trailingHr: trailingHr,
        hiddenPgPairs: hiddenPgPairs,
      });
    });

    return scrollyChapters;
  }

  /* ---- Record original DOM positions for zero-loss Classic Mode restore ---- */
  function snapshotOriginalOrder(body) {
    return Array.prototype.slice.call(body.children);
  }

  /* ---- Mount Scrollycoding UI ---- */
  function initScrollycoding() {
    var body = document.querySelector(".doc-body");
    if (!body) return;

    var originalChildren = snapshotOriginalOrder(body);
    var chapters = analyzeDocument(body);
    if (!chapters.length) return;

    var totalSteps = 0;
    chapters.forEach(function (c) { totalSteps += c.steps.length; });

    var pref = "on";
    try {
      var saved = localStorage.getItem(STORAGE_KEY);
      if (saved === "off" || saved === "on") pref = saved;
    } catch (e) {}

    var mq = window.matchMedia ? window.matchMedia(DESKTOP_MQ) : { matches: true };
    var mounted = false;
    var activeObservers = [];
    var activeCleanups = [];
    var chapterControllers = [];

    // Create top Scrollycoding mode bar (inserted cleanly right before first H2 or top of .doc-body)
    var toolbar = document.createElement("div");
    toolbar.className = "k-scrolly-toolbar";
    toolbar.innerHTML =
      '<div class="k-scrolly-tb-left">' +
        '<span class="k-scrolly-tb-dot" aria-hidden="true"></span>' +
        '<span class="k-scrolly-tb-title" data-en="Interactive Scrollycoding" data-zh="滚动代码导读">' +
          t("Interactive Scrollycoding", "滚动代码导读") +
        '</span>' +
        '<span class="k-scrolly-tb-meta">' +
          chapters.length + t(" chapters · ", " 章节 · ") + totalSteps + t(" code steps", " 个代码步骤") +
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

    var firstAnchor = chapters[0].anchors[0] || chapters[0].heading;
    if (firstAnchor && firstAnchor.parentNode === body) {
      body.insertBefore(toolbar, firstAnchor);
    } else {
      body.insertBefore(toolbar, body.firstChild);
    }

    function updateToolbarUI() {
      var isDesktop = !!mq.matches;
      toolbar.hidden = !isDesktop;
      var effectiveOn = isDesktop && pref === "on";
      document.documentElement.setAttribute("data-scrolly", effectiveOn ? "on" : "off");
      toolbar.querySelectorAll("[data-sc-mode]").forEach(function (btn) {
        var on = btn.getAttribute("data-sc-mode") === pref;
        btn.setAttribute("aria-selected", on ? "true" : "false");
      });
    }

    function unmountScrolly() {
      if (!mounted) return;
      activeObservers.forEach(function (ob) { try { ob.disconnect(); } catch (e) {} });
      activeObservers = [];
      activeCleanups.forEach(function (fn) { try { fn(); } catch (e) {} });
      activeCleanups = [];
      chapterControllers = [];

      // Restore all tabs/expectedOutputs back to clean non-hidden state
      chapters.forEach(function (ch) {
        ch.steps.forEach(function (st) {
          st.tabs.forEach(function (tab) {
            tab.el.hidden = false;
            tab.el.classList.remove("k-sc-panel-enter", "k-sc-spot-active", "k-sc-diff-active");
            clearSpotlight(tab);
            clearDiff(tab);
          });
          st.expectedOutputs.forEach(function (eo) {
            eo.info.el.hidden = false;
          });
        });
      });

      // Remove scrolly wrappers & restore exact original DOM order inside .doc-body
      var keepToolbar = toolbar;
      while (body.firstChild) body.removeChild(body.firstChild);
      originalChildren.forEach(function (node) {
        if (node === firstAnchor) body.appendChild(keepToolbar);
        body.appendChild(node);
      });
      if (!keepToolbar.parentNode) body.insertBefore(keepToolbar, body.firstChild);
      mounted = false;
    }

    function mountScrolly() {
      if (mounted) return;
      mounted = true;

      chapters.forEach(function (ch, chIdx) {
        var section = document.createElement("section");
        section.className = "k-scrolly";
        section.setAttribute("data-scrolly-chapter", String(chIdx + 1));

        // Chapter header strip with live step counter
        var chHead = document.createElement("div");
        chHead.className = "k-scrolly-ch-head";
        var chBadge = document.createElement("span");
        chBadge.className = "k-scrolly-ch-count";
        chBadge.textContent = "01 / " + String(ch.steps.length).padStart(2, "0");

        // Insert section right where ch.heading sits
        ch.heading.parentNode.insertBefore(section, ch.heading);
        chHead.appendChild(ch.heading);
        chHead.appendChild(chBadge);
        section.appendChild(chHead);

        // 2-column Scrollycoding grid
        var grid = document.createElement("div");
        grid.className = "k-scrolly-grid";

        var leftCol = document.createElement("div");
        leftCol.className = "k-scrolly-steps";

        var rightCol = document.createElement("div");
        rightCol.className = "k-scrolly-stage-col";

        var stage = document.createElement("div");
        stage.className = "k-scrolly-stage";

        // Progress bar at very top of sticky stage
        var progressTrack = document.createElement("div");
        progressTrack.className = "k-scrolly-progress";
        var progressFill = document.createElement("div");
        progressFill.className = "k-scrolly-progress-fill";
        progressTrack.appendChild(progressFill);
        stage.appendChild(progressTrack);

        // Sticky stage top chrome bar
        var stageHead = document.createElement("div");
        stageHead.className = "k-scrolly-stage-head";
        stageHead.innerHTML =
          '<div class="k-scrolly-stage-left">' +
            '<span class="k-scrolly-stage-num">01/' + String(ch.steps.length).padStart(2, "0") + '</span>' +
            '<span class="k-scrolly-stage-title"></span>' +
            '<div class="k-scrolly-tabs" role="tablist" hidden></div>' +
          '</div>' +
          '<div class="k-scrolly-stage-nav">' +
            '<button type="button" class="k-scrolly-nav-btn" data-sc-prev aria-label="' + t("Previous step", "上一步") + '" title="' + t("Previous step", "上一步") + '">‹</button>' +
            '<button type="button" class="k-scrolly-nav-btn" data-sc-next aria-label="' + t("Next step", "下一步") + '" title="' + t("Next step", "下一步") + '">›</button>' +
          '</div>';
        stage.appendChild(stageHead);

        var stageNumEl = stageHead.querySelector(".k-scrolly-stage-num");
        var stageTitleEl = stageHead.querySelector(".k-scrolly-stage-title");
        var stageTabsEl = stageHead.querySelector(".k-scrolly-tabs");
        var prevBtn = stageHead.querySelector("[data-sc-prev]");
        var nextBtn = stageHead.querySelector("[data-sc-next]");

        // Viewport holding the real .k-pg / .kui-code-wrap code panels
        var stageBody = document.createElement("div");
        stageBody.className = "k-scrolly-stage-body";
        stage.appendChild(stageBody);

        // Expected output dock inside sticky stage
        var expDock = document.createElement("div");
        expDock.className = "k-scrolly-expected";
        expDock.hidden = true;
        stage.appendChild(expDock);

        // Stage footer with clickable step dots & spotlight hint
        var stageFoot = document.createElement("div");
        stageFoot.className = "k-scrolly-stage-foot";
        var dotsWrap = document.createElement("div");
        dotsWrap.className = "k-scrolly-dots";
        var hintEl = document.createElement("span");
        hintEl.className = "k-scrolly-hint";
        hintEl.setAttribute("data-en", "Hover highlighted code terms on the left to spotlight lines");
        hintEl.setAttribute("data-zh", "悬停左侧带下划线的代码词可高亮对应行");
        hintEl.textContent = t("Hover highlighted code terms on the left to spotlight lines", "悬停左侧带下划线的代码词可高亮对应行");
        stageFoot.appendChild(dotsWrap);
        stageFoot.appendChild(hintEl);
        stage.appendChild(stageFoot);

        rightCol.appendChild(stage);
        grid.appendChild(leftCol);
        grid.appendChild(rightCol);
        section.appendChild(grid);

        // Keep trailing full-width prose/tables (e.g. summary H3) cleanly below the split grid
        ch.afterGrid.forEach(function (n) { section.appendChild(n); });
        // Keep hidden playground source nodes inside section so DOM queries remain intact
        ch.hiddenPgPairs.forEach(function (n) { section.appendChild(n); });
        if (ch.trailingHr) section.parentNode.insertBefore(ch.trailingHr, section.nextSibling);

        var stepCards = [];
        var dotBtns = [];
        var activeIdx = 0;
        var lockUntil = 0;

        // Build left step cards & mount right code panels
        ch.steps.forEach(function (st, sIdx) {
          var card = document.createElement("div");
          card.className = "k-scrolly-step" + (sIdx === 0 ? " is-active" : "");
          card.setAttribute("data-sc-step", String(sIdx));
          card.setAttribute("tabindex", "0");

          var primaryTab = st.tabs[st.defaultTab] || st.tabs[0];
          var lineCount = primaryTab ? primaryTab.lines.length : 0;
          var metaBar = document.createElement("div");
          metaBar.className = "k-scrolly-step-meta";
          metaBar.innerHTML =
            '<span class="k-scrolly-step-badge">' +
              t("STEP ", "步骤 ") + String(sIdx + 1).padStart(2, "0") +
            '</span>' +
            '<span class="k-scrolly-step-file">' + escHtml(primaryTab ? primaryTab.tabLabel : "") + '</span>' +
            (lineCount ? '<span class="k-scrolly-step-lines">' + lineCount + t(" lines", " 行") + '</span>' : '');
          card.appendChild(metaBar);

          var narWrap = document.createElement("div");
          narWrap.className = "k-scrolly-step-body";
          if (st.narrative.length) {
            st.narrative.forEach(function (n) { narWrap.appendChild(n); });
          } else {
            var p = document.createElement("p");
            p.className = "k-scrolly-step-fallback";
            p.textContent = primaryTab
              ? t("Inspect and run " + primaryTab.tabLabel + " on the right.", "在右侧查看并运行 " + primaryTab.tabLabel + "。")
              : "";
            narWrap.appendChild(p);
          }
          card.appendChild(narWrap);

          // Move real code panels into right stageBody (hidden until active)
          st.tabs.forEach(function (tab, tIdx) {
            if (tab.kind === "wrap") prepareStaticLines(tab.el);
            tab.el.hidden = !(sIdx === 0 && tIdx === st.activeTab);
            stageBody.appendChild(tab.el);
            // Remove tiny merged lead paragraphs cleanly while preserving DOM ref for restore
            if (tab.mergedLeadNodes) {
              tab.mergedLeadNodes.forEach(function (ln) {
                if (ln.parentNode) ln.parentNode.removeChild(ln);
              });
            }
          });

          // Move expected output lead nodes out of flow
          st.expectedOutputs.forEach(function (eo) {
            eo.leadNodes.forEach(function (ln) {
              if (ln.parentNode) ln.parentNode.removeChild(ln);
            });
            if (eo.info.el.parentNode) eo.info.el.parentNode.removeChild(eo.info.el);
          });

          // Wire interactive narrative <code> / <li> -> code line spotlight
          wireSpotlightTriggers(narWrap, st, sIdx);

          card.addEventListener("click", function (e) {
            if (e.target && e.target.closest && e.target.closest("a, button")) return;
            lockUntil = Date.now() + 650;
            activateStep(sIdx, false);
          });
          card.addEventListener("keydown", function (e) {
            if (e.key === "ArrowDown" || e.key === "j") {
              e.preventDefault();
              if (sIdx + 1 < ch.steps.length) {
                lockUntil = Date.now() + 700;
                activateStep(sIdx + 1, true);
              }
            } else if (e.key === "ArrowUp" || e.key === "k") {
              e.preventDefault();
              if (sIdx > 0) {
                lockUntil = Date.now() + 700;
                activateStep(sIdx - 1, true);
              }
            }
          });

          leftCol.appendChild(card);
          stepCards.push(card);

          // Stage footer dot button
          var dot = document.createElement("button");
          dot.type = "button";
          dot.className = "k-scrolly-dot" + (sIdx === 0 ? " is-active" : "");
          dot.setAttribute("aria-label", t("Step ", "步骤 ") + (sIdx + 1) + ": " + st.title);
          dot.title = st.title;
          dot.addEventListener("click", function () {
            lockUntil = Date.now() + 700;
            activateStep(sIdx, true);
          });
          dotsWrap.appendChild(dot);
          dotBtns.push(dot);
        });

        function getLiveLines(tab) {
          if (!tab) return [];
          if (tab.kind === "pg") {
            var ed = tab.el.querySelector(".k-ed-input");
            if (ed) return ed.value.replace(/\r\n/g, "\n").split("\n");
          }
          return tab.lines || [];
        }

        function wireSpotlightTriggers(narWrap, st, sIdx) {
          var tab = st.tabs[st.defaultTab] || st.tabs[0];
          if (!tab || !tab.lines.length) return;
          var anyLinked = false;

          // Mark matching inline <code> chips and <li> items (idempotent across remounts)
          narWrap.querySelectorAll("code").forEach(function (codeChip) {
            if (codeChip.closest("pre")) return;
            var hits = findMatchingLines(codeChip.textContent, tab.lines);
            if (!hits.length) return;
            anyLinked = true;
            codeChip.classList.add("k-sc-token-link");
            codeChip.setAttribute("data-sc-token", codeChip.textContent.trim());
            codeChip.setAttribute("title", t("Hover to spotlight line ", "悬停高亮第 ") + hits.map(function (h) { return h + 1; }).join(", ") + t("", " 行"));
          });

          narWrap.querySelectorAll("ol > li, ul > li").forEach(function (li) {
            var firstCode = li.querySelector("code");
            if (!firstCode) return;
            var hits = findMatchingLines(firstCode.textContent, tab.lines);
            if (!hits.length) return;
            anyLinked = true;
            li.classList.add("k-sc-li-link");
            li.setAttribute("data-sc-li-token", firstCode.textContent.trim());
          });

          // Single delegated hover listener on narWrap (recreated cleanly on remount)
          if (anyLinked) {
            var lastToken = null;
            narWrap.addEventListener("mouseover", function (e) {
              var chip = e.target && e.target.closest ? e.target.closest(".k-sc-token-link") : null;
              var li = !chip && e.target && e.target.closest ? e.target.closest(".k-sc-li-link") : null;
              var tok = chip ? chip.getAttribute("data-sc-token") : (li && activeIdx === sIdx ? li.getAttribute("data-sc-li-token") : null);
              if (!tok) {
                if (lastToken !== null) {
                  lastToken = null;
                  clearSpotlight(st.tabs[st.activeTab] || tab);
                }
                return;
              }
              if (tok === lastToken && activeIdx === sIdx) return;
              lastToken = tok;
              if (chip && activeIdx !== sIdx) {
                lockUntil = Date.now() + 450;
                activateStep(sIdx, false);
              }
              var activeT = st.tabs[st.activeTab] || tab;
              var curHits = findMatchingLines(tok, getLiveLines(activeT));
              if (curHits.length) applySpotlight(activeT, curHits, "is-spotlight");
            });
            narWrap.addEventListener("mouseleave", function () {
              lastToken = null;
              clearSpotlight(st.tabs[st.activeTab] || tab);
            });
          }

          st.hasSpotlightLinks = anyLinked;
        }

        function renderStageChrome(st, idx, prevCodeLines) {
          var total = ch.steps.length;
          var numStr = String(idx + 1).padStart(2, "0") + " / " + String(total).padStart(2, "0");
          chBadge.textContent = numStr;
          stageNumEl.textContent = numStr;
          progressFill.style.transform = "scaleX(" + ((idx + 1) / Math.max(1, total)) + ")";
          prevBtn.disabled = idx <= 0;
          nextBtn.disabled = idx >= total - 1;

          // Multi-tab bar when step has >1 code tabs (e.g. C++ / Rust / K or Bash / PowerShell)
          if (st.tabs.length > 1) {
            stageTabsEl.hidden = false;
            stageTitleEl.hidden = true;
            stageTabsEl.innerHTML = "";
            st.tabs.forEach(function (tb, tIdx) {
              var b = document.createElement("button");
              b.type = "button";
              b.className = "k-scrolly-tab" + (tIdx === st.activeTab ? " is-active" : "");
              b.setAttribute("role", "tab");
              b.setAttribute("aria-selected", tIdx === st.activeTab ? "true" : "false");
              b.textContent = tb.tabLabel;
              b.addEventListener("click", function () {
                switchTab(st, tIdx);
              });
              stageTabsEl.appendChild(b);
            });
          } else {
            stageTabsEl.hidden = true;
            stageTitleEl.hidden = false;
            stageTitleEl.textContent = st.title;
          }

          // Show active code panel with crisp transition + optional step-to-step diff spotlight
          ch.steps.forEach(function (otherSt, oIdx) {
            otherSt.tabs.forEach(function (tb, tIdx) {
              var show = (oIdx === idx && tIdx === st.activeTab);
              tb.el.hidden = !show;
              if (!show) {
                tb.el.classList.remove("k-sc-panel-enter");
                clearSpotlight(tb);
                clearDiff(tb);
              }
            });
          });

          var curTab = st.tabs[st.activeTab] || st.tabs[0];
          if (curTab) {
            curTab.el.classList.remove("k-sc-panel-enter");
            if (!reducedMotion) {
              void curTab.el.offsetWidth;
              curTab.el.classList.add("k-sc-panel-enter");
            }
            // Diff highlight against previous step when both share context
            clearDiff(curTab);
            if (prevCodeLines) {
              var diffIdx = computeNewLineIndices(prevCodeLines, curTab.lines);
              if (diffIdx && diffIdx.length) {
                applySpotlight(curTab, diffIdx, "is-diff-new");
              }
            }
          }

          // Render docked Expected Output console if this step has trailing output
          if (st.expectedOutputs.length) {
            expDock.hidden = false;
            var parts = [];
            st.expectedOutputs.forEach(function (eo) {
              parts.push(eo.info.code);
            });
            expDock.innerHTML =
              '<div class="k-scrolly-exp-head">' +
                '<span class="k-scrolly-exp-dot" aria-hidden="true"></span>' +
                '<span data-en="Expected Output" data-zh="运行输出">' + t("Expected Output", "运行输出") + '</span>' +
              '</div>' +
              '<pre class="k-scrolly-exp-pre"><code>' + escHtml(parts.join("\n")) + '</code></pre>';
          } else {
            expDock.hidden = true;
            expDock.innerHTML = "";
          }

          hintEl.hidden = !st.hasSpotlightLinks;
        }

        function switchTab(st, tIdx) {
          if (tIdx === st.activeTab) return;
          st.activeTab = tIdx;
          renderStageChrome(st, activeIdx, null);
        }

        function activateStep(nextIdx, shouldScrollCard) {
          if (nextIdx < 0 || nextIdx >= ch.steps.length) return;
          var prevSt = ch.steps[activeIdx];
          var prevTab = prevSt && prevSt.tabs[prevSt.activeTab];
          var prevLines = (nextIdx !== activeIdx && prevTab) ? prevTab.lines : null;

          activeIdx = nextIdx;
          stepCards.forEach(function (c, i) { c.classList.toggle("is-active", i === activeIdx); });
          dotBtns.forEach(function (d, i) { d.classList.toggle("is-active", i === activeIdx); });
          renderStageChrome(ch.steps[activeIdx], activeIdx, prevLines);

          if (shouldScrollCard && stepCards[activeIdx]) {
            stepCards[activeIdx].scrollIntoView({
              behavior: reducedMotion ? "auto" : "smooth",
              block: "center",
            });
          }
        }

        prevBtn.addEventListener("click", function () {
          if (activeIdx > 0) {
            lockUntil = Date.now() + 700;
            activateStep(activeIdx - 1, true);
          }
        });
        nextBtn.addEventListener("click", function () {
          if (activeIdx + 1 < ch.steps.length) {
            lockUntil = Date.now() + 700;
            activateStep(activeIdx + 1, true);
          }
        });

        // Initial chrome render for step 0
        renderStageChrome(ch.steps[0], 0, null);

        // Scroll-driven step activation (Code Hike Scrollycoding core: IO + rAF scroll sync)
        if (ch.steps.length > 1) {
          var syncByScroll = function () {
            if (Date.now() < lockUntil) return;
            var secRect = section.getBoundingClientRect();
            if (secRect.bottom < 80 || secRect.top > window.innerHeight - 60) return;
            var targetY = window.innerHeight * 0.34;
            var bestIdx = -1;
            var bestDist = Infinity;
            for (var j = 0; j < stepCards.length; j++) {
              var rect = stepCards[j].getBoundingClientRect();
              if (rect.bottom < 70 || rect.top > window.innerHeight - 50) continue;
              var center = (rect.top + rect.bottom) * 0.5;
              var dist = Math.abs(center - targetY);
              if (rect.top <= targetY && rect.bottom >= targetY) dist *= 0.2;
              if (dist < bestDist) {
                bestDist = dist;
                bestIdx = j;
              }
            }
            if (bestIdx >= 0 && bestIdx !== activeIdx) {
              activateStep(bestIdx, false);
            }
          };

          if ("IntersectionObserver" in window) {
            var observer = new IntersectionObserver(syncByScroll, {
              rootMargin: "-14% 0px -36% 0px",
              threshold: [0, 0.25, 0.5, 0.75, 1],
            });
            stepCards.forEach(function (card) { observer.observe(card); });
            activeObservers.push(observer);
          }

          var rafPending = false;
          var onScroll = function () {
            if (rafPending) return;
            rafPending = true;
            requestAnimationFrame(function () {
              rafPending = false;
              syncByScroll();
            });
          };
          window.addEventListener("scroll", onScroll, { passive: true });
          activeCleanups.push(function () { window.removeEventListener("scroll", onScroll); });
        }

        chapterControllers.push({
          section: section,
          stepCards: stepCards,
          activateStep: activateStep,
        });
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
      for (var i = 0; i < chapterControllers.length; i++) {
        var ctrl = chapterControllers[i];
        if (!ctrl.section.contains(target)) continue;
        for (var s = 0; s < ctrl.stepCards.length; s++) {
          if (ctrl.stepCards[s].contains(target)) {
            ctrl.activateStep(s, false);
            return;
          }
        }
      }
    }

    function applyMode() {
      updateToolbarUI();
      var shouldMount = !!mq.matches && pref === "on";
      if (shouldMount) mountScrolly();
      else unmountScrolly();
    }

    // Wire toolbar toggle buttons
    toolbar.querySelectorAll("[data-sc-mode]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var next = btn.getAttribute("data-sc-mode");
        if (next !== "on" && next !== "off") return;
        pref = next;
        try { localStorage.setItem(STORAGE_KEY, pref); } catch (e) {}
        applyMode();
      });
    });

    if (mq && mq.addEventListener) {
      mq.addEventListener("change", applyMode);
    } else if (mq && mq.addListener) {
      mq.addListener(applyMode);
    }
    window.addEventListener("hashchange", syncHashTarget);

    applyMode();
  }

  function boot() {
    // Run after site.js and playground.js DOMContentLoaded listeners complete
    setTimeout(initScrollycoding, 0);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();
