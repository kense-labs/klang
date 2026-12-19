/* K, Byte by Byte — Restrained KUI-Native Byte-Grid Animation Engine */
(function () {
  "use strict";

  var reducedMotion =
    window.matchMedia &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  function hex2(n) {
    return n.toString(16).padStart(2, "0");
  }
  function hexOff(n) {
    return "+0x" + n.toString(16).toUpperCase().padStart(2, "0");
  }
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  /* =========================================================================
   * 1. Iconic Vertical Data Stack Figure (Live Push + 1-Write Scope Rewind)
   * ========================================================================= */
  function initDataStack(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var rowsWrap = root.querySelector("[data-stack-rows]");
    var spAddr = root.querySelector("[data-sp-addr]");
    var spRail = root.querySelector("[data-sp-rail]");
    var spNote = root.querySelector("[data-sp-note]");
    var statEl = root.querySelector("[data-stack-stat]");
    var btnPlay = root.querySelector("[data-stack-play]");
    var btnStep = root.querySelector("[data-stack-step]");
    var btnExit = root.querySelector("[data-stack-exit]");
    var btnCompare = root.querySelector("[data-stack-compare]");
    var kPane = root.querySelector('[data-stack-pane="k"]');
    var heapPane = root.querySelector('[data-stack-pane="heap"]');
    if (!rowsWrap || !spAddr || !spRail || !spNote || !statEl || !btnPlay || !btnStep || !btnExit || !btnCompare || !kPane || !heapPane) return;

    var WORDS = ["word0", "word1", "word2", "word3", "word4"];
    var count = 5;
    var exited = false;
    var comparing = false;
    var timer = null;

    function stopPlay() {
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
      btnPlay.textContent = zh ? "▶ 演示推入" : "▶ Replay";
    }

    function render(justAdded, justExited) {
      var bytes = exited ? 0 : count * 9;
      spAddr.textContent = hexOff(bytes);
      statEl.textContent = exited
        ? (zh ? "已回收 45 B · 1 次写入" : "Reclaimed 45 B · 1 write")
        : count + " / 5 · " + bytes + " B · 0 allocs";

      if (justExited) {
        spRail.classList.remove("is-rewind");
        void spRail.offsetWidth;
        spRail.classList.add("is-rewind");
        spNote.innerHTML = zh
          ? "<b>作用域结束</b>。栈顶指针一次写回 <code>+0x00</code>，瞬时释放全部 45 字节，无析构循环。"
          : "<b>Scope exit</b>. One single write resets stack top to <code>+0x00</code>, freeing all 45 B with zero destructors.";
      } else {
        spRail.classList.remove("is-rewind");
        spNote.innerHTML = zh
          ? "<b>栈顶</b>。下一次 push 写入 <code>" + hexOff(bytes) + "</code> 并把栈顶上移，无需容量检查，也不会移动已有数据。"
          : "<b>Top of stack</b>. Next push writes at <code>" + hexOff(bytes) + "</code> and bumps the pointer—no capacity check, no moving data.";
      }

      rowsWrap.innerHTML = "";
      for (var i = WORDS.length - 1; i >= 0; i--) {
        var visible = i < count;
        var row = el(
          "div",
          "k-bbb-srow-item" +
            (!visible ? " is-placeholder" : "") +
            (exited ? " is-freed" : "") +
            (justAdded === i ? " is-enter" : "")
        );
        var cells = el("div", "k-bbb-cells");
        var word = WORDS[i];
        var off = i * 9;
        var hdr = ["05", "00", "00", "00"];
        for (var b = 0; b < 4; b++) {
          var hc = el("span", "k-bbb-cell is-h", visible ? hdr[b] : "··");
          if (visible) hc.title = "0x" + hdr[b] + " (" + hexOff(off + b) + ")";
          if (justAdded === i) hc.style.setProperty("--d", (b * 28) + "ms");
          cells.appendChild(hc);
        }
        for (var c = 0; c < word.length; c++) {
          var pc = el("span", "k-bbb-cell is-ch", visible ? word[c] : "·");
          if (visible) pc.title = "'" + word[c] + "' = 0x" + hex2(word.charCodeAt(c)) + " (" + hexOff(off + 4 + c) + ")";
          if (justAdded === i) pc.style.setProperty("--d", ((4 + c) * 28) + "ms");
          cells.appendChild(pc);
        }
        row.appendChild(cells);
        rowsWrap.appendChild(row);
      }
    }

    function stepOnce() {
      if (comparing) {
        comparing = false;
        kPane.classList.remove("is-hidden");
        heapPane.classList.add("is-hidden");
        btnCompare.classList.remove("is-active");
      }
      if (exited || count >= WORDS.length) {
        exited = false;
        count = 0;
      }
      var added = count;
      count++;
      render(added, false);
    }

    btnStep.addEventListener("click", function () {
      stopPlay();
      stepOnce();
    });

    btnExit.addEventListener("click", function () {
      stopPlay();
      if (comparing) {
        comparing = false;
        kPane.classList.remove("is-hidden");
        heapPane.classList.add("is-hidden");
        btnCompare.classList.remove("is-active");
      }
      if (count === 0) count = WORDS.length;
      exited = true;
      render(-1, true);
    });

    btnCompare.addEventListener("click", function () {
      stopPlay();
      comparing = !comparing;
      kPane.classList.toggle("is-hidden", comparing);
      heapPane.classList.toggle("is-hidden", !comparing);
      btnCompare.classList.toggle("is-active", comparing);
    });

    btnPlay.addEventListener("click", function () {
      if (timer) {
        stopPlay();
        return;
      }
      if (comparing) {
        comparing = false;
        kPane.classList.remove("is-hidden");
        heapPane.classList.add("is-hidden");
        btnCompare.classList.remove("is-active");
      }
      count = 0;
      exited = false;
      render(-1, false);
      btnPlay.textContent = zh ? "⏸ 暂停" : "⏸ Pause";
      var phase = 0;
      timer = setInterval(function () {
        if (phase < WORDS.length) {
          var idx = phase;
          count = phase + 1;
          render(idx, false);
          phase++;
        } else if (phase === WORDS.length) {
          exited = true;
          render(-1, true);
          phase++;
        } else {
          stopPlay();
        }
      }, reducedMotion ? 850 : 620);
    });

    render(-1, false);
  }

  /* =========================================================================
   * 2. Array Family (8 Cards + Live Inline Byte Strip)
   * ========================================================================= */
  function initArrayFamily(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var gridEl = root.querySelector("[data-fam-grid]");
    var sigEl = root.querySelector("[data-fam-sig]");
    var roleEl = root.querySelector("[data-fam-role]");
    var pinEl = root.querySelector("[data-fam-pin]");
    var stripEl = root.querySelector("[data-fam-strip]");
    var descEl = root.querySelector("[data-fam-desc]");
    var statEl = root.querySelector("[data-fam-stat]");
    var btnPush = root.querySelector("[data-fam-push]");
    var btnPop = root.querySelector("[data-fam-pop]");
    var btnSlice = root.querySelector("[data-fam-slice]");
    var btnReset = root.querySelector("[data-fam-reset]");
    if (!gridEl || !sigEl || !roleEl || !pinEl || !stripEl || !descEl || !statEl || !btnPush || !btnPop || !btnSlice || !btnReset) return;

    var FAMS = [
      {
        id: "fixed", spell: "T[k]", sig: "u32[4]",
        name: zh ? "定长数组" : "Fixed array",
        blurb: zh ? "编译期确定大小。完全没有元数据。" : "Compile-time size. Zero metadata.",
        eq: "C T[k] · std::array · Rust [T; N]",
        hdr: null, canPush: false, canPop: false, cap: 4, init: [10, 20, 30, 40],
      },
      {
        id: "frozen", spell: "T[]", sig: "u32[]",
        name: zh ? "冻结数组" : "Frozen array",
        blurb: zh ? "构建时确定大小，之后长度永不改变。" : "Sized at construction, immutable length.",
        eq: zh ? "Rust Box<[T]>，但内联存储" : "Rust Box<[T]>, stored inline",
        hdr: "u32", canPush: false, canPop: false, cap: 4, init: [10, 20, 30, 40],
      },
      {
        id: "varint", spell: "T[varint]", sig: "u8[varint]",
        name: zh ? "紧凑冻结数组" : "Compact frozen array",
        blurb: zh ? "与前者相同，但长度只占 1 或 2 字节。" : "Same, with a 1- or 2-byte LEB128 length.",
        eq: zh ? "无标准等价物" : "No standard equivalent",
        hdr: "varint", canPush: false, canPop: false, cap: 5, init: ["a", "l", "i", "c", "e"], isBytes: true,
      },
      {
        id: "capk", spell: "T[..k]", sig: "u32[..6]",
        name: zh ? "有限容量数组" : "Bounded inline array",
        blurb: zh ? "在 k 个槽位内增减，内联保存在宿主中。" : "Grows/shrinks inline up to k slots.",
        eq: "Boost static_vector · Rust ArrayVec",
        hdr: "u32", canPush: true, canPop: true, cap: 6, init: [10, 20, 30],
      },
      {
        id: "caprun", spell: "T[..]", sig: "u32[..]",
        name: zh ? "构建期定容数组" : "Runtime-bounded array",
        blurb: zh ? "在创建该值时确定最大容量。" : "Maximum capacity fixed at creation.",
        eq: zh ? "无标准等价物" : "No standard equivalent",
        hdr: "u32", canPush: true, canPop: true, cap: 5, init: [10, 20, 30, 40],
      },
      {
        id: "grow", spell: "T[>..]", sig: "u32[>..]",
        name: zh ? "只增不减数组" : "Grow-only stack array",
        blurb: zh ? "主力数组类型。增长时指向其中的引用依然有效。" : "The workhorse. References into it stay valid across push.",
        eq: zh ? "std::vector · Rust Vec，但不会重分配" : "std::vector · Rust Vec, never reallocates",
        hdr: "u32", canPush: true, canPop: false, cap: 8, init: [10, 20, 30], hot: true, pinned: true,
      },
      {
        id: "growshrink", spell: "T[>..<]", sig: "u32[>..<]",
        name: zh ? "可增可减数组" : "Grow & shrink array",
        blurb: zh ? "用于栈、队列和堆等结构。" : "For stacks, queues, and binary heaps.",
        eq: zh ? "std::vector · 用作栈的 Rust Vec" : "std::vector · Vec used as a stack",
        hdr: "u32", canPush: true, canPop: true, cap: 8, init: [10, 20, 30],
      },
      {
        id: "slice", spell: "T[:]", sig: "u32[:]",
        name: zh ? "切片" : "Slice view",
        blurb: zh ? "对上述任一类型的视图，不会产生任何拷贝。" : "Zero-copy view over any array above.",
        eq: "std::span · Rust &[T]",
        hdr: "view", canPush: false, canPop: false, cap: 5, init: [10, 20, 30, 40, 50], isView: true,
      },
    ];

    var active = FAMS[5];
    var items = active.init.slice();
    var sliced = false;

    function renderGrid() {
      gridEl.innerHTML = "";
      FAMS.forEach(function (f) {
        var card = el("button", "k-bbb-fam" + (f.hot ? " is-hot" : "") + (f === active ? " is-active" : ""));
        card.type = "button";
        card.innerHTML =
          '<code class="k-bbb-spell">' + f.spell + "</code>" +
          "<b>" + f.name + "</b>" +
          "<span>" + f.blurb + "</span>" +
          '<span class="k-bbb-eq">' + f.eq + "</span>";
        card.addEventListener("click", function () {
          active = f;
          items = f.init.slice();
          sliced = !!f.isView;
          renderGrid();
          renderStrip(false);
        });
        gridEl.appendChild(card);
      });
    }

    function renderStrip(animateLast) {
      sigEl.textContent = active.sig;
      roleEl.textContent = active.name;
      descEl.textContent = active.blurb + " (" + active.eq + ")";
      btnPush.disabled = !active.canPush || items.length >= active.cap;
      btnPop.disabled = !active.canPop || items.length <= 1;
      btnSlice.classList.toggle("is-active", sliced);

      if (active.pinned) {
        pinEl.hidden = false;
        pinEl.innerHTML = zh
          ? "<code>first .= &amp;items[0]</code> 固定在 <code>+0x04</code> —— 继续点击 <b>+ push()</b> 观察尾部增长时已有元素地址完全不动。"
          : "<code>first .= &amp;items[0]</code> stays pinned at <code>+0x04</code> — press <b>+ push()</b> to watch elements append without moving it.";
      } else {
        pinEl.hidden = true;
      }

      stripEl.innerHTML = "";
      var elemB = active.isBytes ? 1 : 4;
      var off = 0;

      if (active.hdr === "u32") {
        var g = el("div", "k-bbb-grp");
        var cs = el("div", "k-bbb-cells");
        [hex2(items.length), "00", "00", "00"].forEach(function (h) { cs.appendChild(el("span", "k-bbb-cell is-h", h)); });
        g.appendChild(cs);
        g.appendChild(el("div", "k-bbb-lab", "len " + items.length + " · 4 B"));
        stripEl.appendChild(g);
        off += 4;
      } else if (active.hdr === "varint") {
        var vg = el("div", "k-bbb-grp");
        var vcs = el("div", "k-bbb-cells");
        vcs.appendChild(el("span", "k-bbb-cell is-h", hex2(items.length)));
        vg.appendChild(vcs);
        vg.appendChild(el("div", "k-bbb-lab", "len " + items.length + " · 1 B"));
        stripEl.appendChild(vg);
        off += 1;
      } else if (active.hdr === "view") {
        var vwg = el("div", "k-bbb-grp");
        var vwcs = el("div", "k-bbb-cells");
        vwcs.appendChild(el("span", "k-bbb-cell is-h is-wide", "ptr → +0x04"));
        vwcs.appendChild(el("span", "k-bbb-cell is-h is-wide", "len " + (sliced ? 2 : items.length)));
        vwg.appendChild(vwcs);
        vwg.appendChild(el("div", "k-bbb-lab", "12 B view"));
        stripEl.appendChild(vwg);
      }

      items.forEach(function (val, idx) {
        var inSlice = sliced && idx >= 1 && idx <= 2;
        var g = el(
          "div",
          "k-bbb-grp" +
            (active.pinned && idx === 0 ? " is-pinned" : "") +
            (inSlice ? " is-sliced" : "") +
            (animateLast && idx === items.length - 1 ? " is-enter" : "")
        );
        var cs = el("div", "k-bbb-cells");
        cs.appendChild(el("span", "k-bbb-cell is-ch" + (active.isBytes ? "" : " is-wide"), String(val)));
        g.appendChild(cs);
        g.appendChild(el("div", "k-bbb-lab", (active.pinned && idx === 0 ? "first " : "[" + idx + "] ") + hexOff(off)));
        stripEl.appendChild(g);
        off += elemB;
      });

      if ((active.id === "capk" || active.id === "caprun") && items.length < active.cap) {
        for (var s = items.length; s < active.cap; s++) {
          var sg = el("div", "k-bbb-grp");
          var scs = el("div", "k-bbb-cells");
          scs.appendChild(el("span", "k-bbb-cell is-e is-wide", "··"));
          sg.appendChild(scs);
          sg.appendChild(el("div", "k-bbb-lab", zh ? "预留" : "slack"));
          stripEl.appendChild(sg);
        }
      } else if (active.id === "grow" || active.id === "growshrink") {
        var spg = el("div", "k-bbb-grp");
        var spcs = el("div", "k-bbb-cells");
        spcs.appendChild(el("span", "k-bbb-cell is-sp is-wide", "sp →"));
        spg.appendChild(spcs);
        spg.appendChild(el("div", "k-bbb-lab", hexOff(off)));
        stripEl.appendChild(spg);
      }

      var total = active.isView
        ? 12
        : (active.hdr === "u32" ? 4 : active.hdr === "varint" ? 1 : 0) +
          (active.id === "capk" || active.id === "caprun" ? active.cap : items.length) * elemB;
      statEl.textContent = total + " B" + (sliced ? (zh ? " · 零拷贝切片 [1..3]" : " · 0-copy slice [1..3]") : "");
    }

    btnPush.addEventListener("click", function () {
      if (!active.canPush || items.length >= active.cap) return;
      items.push((items.length + 1) * 10);
      renderStrip(true);
    });
    btnPop.addEventListener("click", function () {
      if (!active.canPop || items.length <= 1) return;
      items.pop();
      renderStrip(false);
    });
    btnSlice.addEventListener("click", function () {
      sliced = !sliced;
      renderStrip(false);
    });
    btnReset.addEventListener("click", function () {
      items = active.init.slice();
      sliced = !!active.isView;
      renderStrip(false);
    });

    renderGrid();
    renderStrip(false);
  }

  /* =========================================================================
   * 3. Order 29 B Exact Compiler Byte Strip (with grouped brackets + pack anim)
   * ========================================================================= */
  function initOrderStrip(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var stripEl = root.querySelector("[data-order-strip]");
    var decodeEl = root.querySelector("[data-order-decode]");
    var statEl = root.querySelector("[data-order-stat]");
    var btnPlay = root.querySelector("[data-order-play]");
    var btnStep = root.querySelector("[data-order-step]");
    var btnAll = root.querySelector("[data-order-all]");
    if (!stripEl || !decodeEl || !statEl || !btnPlay || !btnStep || !btnAll) return;

    // Exact compiler bytes: d2 0f 05 61 6c 69 63 65 02 07 53 4b 55 2d 34 34 31 04 9e 1f 05 53 4b 55 2d 37 02 e8 07
    var GROUPS = [
      {
        label: "id 1001", parent: null,
        cells: [["d2", "h"], ["0f", "h"]],
        note: zh ? "Order.id = 1001 → ZigZag(1001)=2002 → LEB128 [d2 0f]（2 B）" : "Order.id = 1001 → ZigZag 2002 → LEB128 [d2 0f] (2 B)",
      },
      {
        label: "customer", parent: null,
        cells: [["05", "h"], ["a", "ch"], ["l", "ch"], ["i", "ch"], ["c", "ch"], ["e", "ch"]],
        note: zh ? 'Order.customer = "alice" → 1 B 长度 [05] + 5 B 内联字符（6 B，零指针）' : 'Order.customer = "alice" → 1 B len [05] + 5 inline bytes (6 B, 0 ptrs)',
      },
      {
        label: zh ? "2 项" : "2 items", parent: null,
        cells: [["02", "h"]],
        note: zh ? "Order.items.len = 2 → varint 长度头 [02]（1 B）" : "Order.items.len = 2 → varint count [02] (1 B)",
      },
      {
        label: "sku", parent: zh ? "第 1 项" : "Item 1",
        cells: [["07", "h"], ["S", "ch"], ["K", "ch"], ["U", "ch"], ["-", "ch"], ["4", "ch"], ["4", "ch"], ["1", "ch"]],
        note: zh ? 'items[0].sku = "SKU-441" → 1 B 长度 [07] + 7 B 内联字符（8 B）' : 'items[0].sku = "SKU-441" → 1 B len [07] + 7 inline bytes (8 B)',
      },
      {
        label: "qty 2", parent: zh ? "第 1 项" : "Item 1",
        cells: [["04", "h"]],
        note: zh ? "items[0].qty = 2 → ZigZag(2)=4 → [04]（1 B）" : "items[0].qty = 2 → ZigZag 4 → [04] (1 B)",
      },
      {
        label: "cents 1999", parent: zh ? "第 1 项" : "Item 1",
        cells: [["9e", "h"], ["1f", "h"]],
        note: zh ? "items[0].cents = 1999 → ZigZag(1999)=3998 → LEB128 [9e 1f]（2 B）" : "items[0].cents = 1999 → ZigZag 3998 → LEB128 [9e 1f] (2 B)",
      },
      {
        label: "sku", parent: zh ? "第 2 项" : "Item 2",
        cells: [["05", "h"], ["S", "ch"], ["K", "ch"], ["U", "ch"], ["-", "ch"], ["7", "ch"]],
        note: zh ? 'items[1].sku = "SKU-7" → 1 B 长度 [05] + 5 B 内联字符（6 B）' : 'items[1].sku = "SKU-7" → 1 B len [05] + 5 inline bytes (6 B)',
      },
      {
        label: "qty 1", parent: zh ? "第 2 项" : "Item 2",
        cells: [["02", "h"]],
        note: zh ? "items[1].qty = 1 → ZigZag(1)=2 → [02]（1 B）" : "items[1].qty = 1 → ZigZag 2 → [02] (1 B)",
      },
      {
        label: "cents 500", parent: zh ? "第 2 项" : "Item 2",
        cells: [["e8", "h"], ["07", "h"]],
        note: zh ? "items[1].cents = 500 → ZigZag(500)=1000 → LEB128 [e8 07]（2 B，总计 29 B）" : "items[1].cents = 500 → ZigZag 1000 → LEB128 [e8 07] (2 B, 29 B total)",
      },
    ];

    var packed = GROUPS.length;
    var activeIdx = 0;
    var timer = null;

    function stopPlay() {
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
      btnPlay.textContent = zh ? "▶ 逐步打包" : "▶ Pack byte-by-byte";
    }

    function setFocus(idx) {
      activeIdx = idx;
      stripEl.querySelectorAll("[data-g-idx]").forEach(function (g) {
        g.classList.toggle("is-active", Number(g.getAttribute("data-g-idx")) === idx);
      });
      if (idx >= 0 && idx < GROUPS.length) {
        var off = 0;
        for (var k = 0; k < idx; k++) off += GROUPS[k].cells.length;
        var g = GROUPS[idx];
        decodeEl.innerHTML =
          "<code>" + hexOff(off) + ".." + hexOff(off + g.cells.length - 1) + "</code> " + g.note;
      }
    }

    function makeGroupNode(g, idx, isPacked, justAdded) {
      var node = el(
        "button",
        "k-bbb-grp k-bbb-ogrp" +
          (isPacked ? " is-packed" : " is-dim") +
          (idx === activeIdx ? " is-active" : "") +
          (justAdded === idx ? " is-enter" : "")
      );
      node.type = "button";
      node.setAttribute("data-g-idx", String(idx));
      var cs = el("div", "k-bbb-cells");
      g.cells.forEach(function (pair, ci) {
        var c = el("span", "k-bbb-cell is-" + pair[1], isPacked ? pair[0] : "·");
        if (justAdded === idx) c.style.setProperty("--d", (ci * 30) + "ms");
        cs.appendChild(c);
      });
      node.appendChild(cs);
      node.appendChild(el("div", "k-bbb-lab", g.label));
      node.addEventListener("mouseenter", function () { setFocus(idx); });
      node.addEventListener("click", function () {
        if (idx >= packed) {
          packed = idx + 1;
          render(idx);
        }
        setFocus(idx);
      });
      return node;
    }

    function render(justAdded) {
      stripEl.innerHTML = "";
      var totalB = 0;
      var i = 0;
      while (i < GROUPS.length) {
        var parent = GROUPS[i].parent;
        if (!parent) {
          var isP = i < packed;
          if (isP) totalB += GROUPS[i].cells.length;
          stripEl.appendChild(makeGroupNode(GROUPS[i], i, isP, justAdded));
          i++;
        } else {
          var igrp = el("div", "k-bbb-igrp");
          var inner = el("div", "k-bbb-strip-row");
          while (i < GROUPS.length && GROUPS[i].parent === parent) {
            var isP2 = i < packed;
            if (isP2) totalB += GROUPS[i].cells.length;
            inner.appendChild(makeGroupNode(GROUPS[i], i, isP2, justAdded));
            i++;
          }
          igrp.appendChild(inner);
          igrp.appendChild(el("div", "k-bbb-lab k-bbb-ilab", parent));
          stripEl.appendChild(igrp);
        }
      }
      statEl.textContent = totalB + " / 29 B";
      setFocus(justAdded >= 0 ? justAdded : Math.min(activeIdx, Math.max(0, packed - 1)));
    }

    btnStep.addEventListener("click", function () {
      stopPlay();
      if (packed >= GROUPS.length) packed = 0;
      var nxt = packed;
      packed++;
      render(nxt);
    });
    btnAll.addEventListener("click", function () {
      stopPlay();
      packed = GROUPS.length;
      render(-1);
    });
    btnPlay.addEventListener("click", function () {
      if (timer) {
        stopPlay();
        return;
      }
      packed = 0;
      btnPlay.textContent = zh ? "⏸ 暂停" : "⏸ Pause";
      packed = 1;
      render(0);
      timer = setInterval(function () {
        if (packed >= GROUPS.length) {
          stopPlay();
          return;
        }
        var nxt = packed;
        packed++;
        render(nxt);
      }, reducedMotion ? 800 : 540);
    });

    render(-1);
  }

  /* =========================================================================
   * 4. Compact 12 B Relative Tree Links Micro-Animation
   * ========================================================================= */
  function initRelativeLinks(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var traceEl = root.querySelector("[data-links-trace]");
    var kRow = root.querySelector("[data-links-k]");
    var btnPulse = root.querySelector("[data-links-pulse]");
    var btnSave = root.querySelector("[data-links-save]");
    var parts = root.querySelectorAll("[data-lk-part]");
    if (!traceEl || !kRow || !btnPulse || !btnSave) return;
    var timer = null;
    var partMsgs = {
      key: zh ? "① 读取 4 B <code>key</code>（偏移 +0..+3），无需跳过对齐空洞。" : "1. Read 4 B <code>key</code> at +0..+3 with zero padding gap.",
      left: zh ? "② 读取 4 B 相对偏移 <code>left = +12</code> → 一步跳到相邻 <code>Node[1]</code>（同一缓存行命中！）。" : "2. Read 4 B relative offset <code>left = +12</code> → lands on <code>Node[1]</code> in the same cache line.",
      right: zh ? "③ 读取 4 B 相对偏移 <code>right = +24</code> → 直达 <code>Node[2]</code>；无 8 B 指针解引用与堆碎片。" : "3. Read 4 B relative offset <code>right = +24</code> → lands on <code>Node[2]</code> with no heap chasing.",
    };

    function focusPart(key) {
      parts.forEach(function (p) { p.classList.toggle("is-pulse", p.getAttribute("data-lk-part") === key); });
      if (partMsgs[key]) traceEl.innerHTML = partMsgs[key];
    }

    parts.forEach(function (p) {
      p.addEventListener("click", function () {
        if (timer) { clearInterval(timer); timer = null; }
        kRow.classList.remove("is-saving");
        focusPart(p.getAttribute("data-lk-part"));
      });
    });

    function setIdle() {
      parts.forEach(function (p) { p.classList.remove("is-pulse"); });
      kRow.classList.remove("is-saving");
      traceEl.innerHTML = zh
        ? "每节点严格 <code>12 B</code>（单条 64 B 缓存行可放 5 个节点）；左/右子链接通过 <code>base + offset</code> 一步寻址，<code>0</code> 表示 null。"
        : "Strictly <code>12 B</code>/node (5 nodes per 64 B cache line). Children resolve via <code>base + offset</code>; <code>0</code> denotes null.";
    }

    btnPulse.addEventListener("click", function () {
      if (timer) { clearInterval(timer); timer = null; }
      kRow.classList.remove("is-saving");
      var seq = [
        { part: "key", msg: zh ? "① 读取 4 B <code>key</code>（偏移 +0..+3），无需跳过对齐空洞。" : "1. Read 4 B <code>key</code> at +0..+3 with zero padding gap." },
        { part: "left", msg: zh ? "② 读取 4 B 相对偏移 <code>left = +12</code> → 一步跳到相邻 <code>Node[1]</code>（同一缓存行命中！）。" : "2. Read 4 B relative offset <code>left = +12</code> → lands on <code>Node[1]</code> in the same cache line." },
        { part: "right", msg: zh ? "③ 读取 4 B 相对偏移 <code>right = +24</code> → 直达 <code>Node[2]</code>；无 8 B 指针解引用与堆碎片。" : "3. Read 4 B relative offset <code>right = +24</code> → lands on <code>Node[2]</code> with no heap chasing." },
      ];
      var i = 0;
      function tick() {
        parts.forEach(function (p) { p.classList.toggle("is-pulse", p.getAttribute("data-lk-part") === seq[i].part); });
        traceEl.innerHTML = seq[i].msg;
        i++;
        if (i >= seq.length) {
          clearInterval(timer);
          timer = null;
        }
      }
      tick();
      timer = setInterval(tick, reducedMotion ? 950 : 820);
    });

    btnSave.addEventListener("click", function () {
      if (timer) { clearInterval(timer); timer = null; }
      parts.forEach(function (p) { p.classList.remove("is-pulse"); });
      kRow.classList.remove("is-saving");
      void kRow.offsetWidth;
      kRow.classList.add("is-saving");
      traceEl.innerHTML = zh
        ? "<b>to_bytes() 零拷贝保存：</b>整棵树不含绝对地址，直接 <code>memcpy</code> 写出原始字节即可；<code>from_bytes()</code> 加载时逐条校验每条相对偏移。"
        : "<b>to_bytes() zero-copy save:</b> zero absolute pointers—write raw bytes verbatim; <code>from_bytes()</code> validates every offset on load.";
    });

    setIdle();
  }

  /* =========================================================================
   * 5. Variable-Length Enum Shape.. Interactive Strip
   * ========================================================================= */
  function initEnumStrip(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var fixedEl = root.querySelector("[data-enum-fixed]");
    var varEl = root.querySelector("[data-enum-var]");
    var fixedTot = root.querySelector("[data-enum-fixed-tot]");
    var varTot = root.querySelector("[data-enum-var-tot]");
    var saveEl = root.querySelector("[data-enum-save]");
    var btnDemo = root.querySelector("[data-enum-demo]");
    var btnReset = root.querySelector("[data-enum-reset]");
    if (!fixedEl || !varEl || !fixedTot || !varTot || !saveEl || !btnDemo || !btnReset) return;

    var SPEC = { Circle: { pay: 8, tot: 9 }, Rect: { pay: 16, tot: 17 }, Dot: { pay: 0, tot: 1 } };
    var seq = ["Circle", "Rect", "Dot"];
    var timer = null;

    function stopDemo() {
      if (timer) { clearInterval(timer); timer = null; }
      btnDemo.textContent = zh ? "▶ 演示" : "▶ Demo";
    }

    function render(animLast) {
      fixedEl.innerHTML = "";
      varEl.innerHTML = "";
      var fTot = 0, vTot = 0;

      seq.forEach(function (k, idx) {
        var sp = SPEC[k];
        fTot += 17;
        vTot += sp.tot;

        var fg = el("div", "k-bbb-grp" + (animLast && idx === seq.length - 1 ? " is-enter" : ""));
        var fc = el("div", "k-bbb-cells");
        fc.appendChild(el("span", "k-bbb-cell is-h is-sm"));
        for (var p = 0; p < sp.pay; p++) fc.appendChild(el("span", "k-bbb-cell is-c is-sm"));
        for (var e = 0; e < 16 - sp.pay; e++) fc.appendChild(el("span", "k-bbb-cell is-e is-sm"));
        fg.appendChild(fc);
        fg.appendChild(el("div", "k-bbb-lab", k + " · 17"));
        fixedEl.appendChild(fg);

        var vg = el("div", "k-bbb-grp" + (animLast && idx === seq.length - 1 ? " is-enter" : ""));
        var vc = el("div", "k-bbb-cells");
        vc.appendChild(el("span", "k-bbb-cell is-h is-sm"));
        for (var vp = 0; vp < sp.pay; vp++) vc.appendChild(el("span", "k-bbb-cell is-c is-sm"));
        vg.appendChild(vc);
        vg.appendChild(el("div", "k-bbb-lab", k + " · " + sp.tot));
        varEl.appendChild(vg);
      });

      fixedTot.textContent = fTot + " B";
      varTot.textContent = vTot + " B";
      var cppTot = seq.length * 24;
      var pct = Math.round((1 - vTot / cppTot) * 100);
      saveEl.textContent = zh
        ? "相比 C++/Rust（" + cppTot + " B）节省 " + pct + "%"
        : "−" + pct + "% vs C++/Rust (" + cppTot + " B)";
    }

    root.querySelectorAll("[data-enum-add]").forEach(function (b) {
      b.addEventListener("click", function () {
        stopDemo();
        if (seq.length >= 6) seq = [];
        seq.push(b.getAttribute("data-enum-add"));
        render(true);
      });
    });
    btnReset.addEventListener("click", function () {
      stopDemo();
      seq = ["Circle", "Rect", "Dot"];
      render(false);
    });
    btnDemo.addEventListener("click", function () {
      if (timer) { stopDemo(); return; }
      var plan = ["Dot", "Circle", "Dot", "Rect", "Dot", "Circle"];
      var i = 0;
      seq = [];
      btnDemo.textContent = zh ? "⏸ 暂停" : "⏸ Pause";
      seq.push(plan[i++]);
      render(true);
      timer = setInterval(function () {
        if (i >= plan.length) { stopDemo(); return; }
        seq.push(plan[i++]);
        render(true);
      }, reducedMotion ? 750 : 520);
    });

    render(false);
  }

  /* =========================================================================
   * 6. Interactive Chart Hover / Focus Readout
   * ========================================================================= */
  function initCharts() {
    document.querySelectorAll("[data-bbb-chart]").forEach(function (fig) {
      var readout = fig.querySelector("[data-chart-readout]");
      if (!readout) return;
      fig.querySelectorAll(".k-bbb-brow[data-bname]").forEach(function (row) {
        function show() {
          var desc = row.getAttribute("data-bdesc");
          readout.hidden = false;
          readout.innerHTML =
            "<strong>" + row.getAttribute("data-bname") + " · " + row.getAttribute("data-bval") + "</strong>" +
            (desc ? " — " + desc : "");
        }
        row.addEventListener("mouseenter", show);
        row.addEventListener("focus", show);
        row.addEventListener("click", show);
      });
    });
  }

  function safeRun(fn, arg) {
    try {
      fn(arg);
    } catch (err) {
      if (window.console && console.error) console.error("[k-bbb]", err);
    }
  }

  function boot() {
    document.querySelectorAll("[data-bbb-stack]").forEach(function (n) { safeRun(initDataStack, n); });
    document.querySelectorAll("[data-bbb-family]").forEach(function (n) { safeRun(initArrayFamily, n); });
    document.querySelectorAll("[data-bbb-order]").forEach(function (n) { safeRun(initOrderStrip, n); });
    document.querySelectorAll("[data-bbb-links]").forEach(function (n) { safeRun(initRelativeLinks, n); });
    document.querySelectorAll("[data-bbb-enums]").forEach(function (n) { safeRun(initEnumStrip, n); });
    safeRun(initCharts);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();
