/* K, Byte by Byte — Interactive Memory Layout Animation Engine (KUI native) */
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
   * LAB 01: Live Data Stack — Push word0..word4 + 1-Write Scope Rewind
   * ========================================================================= */
  function initDataStack(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var framesEl = root.querySelector("[data-stack-frames]");
    var spAddrEl = root.querySelector("[data-sp-addr]");
    var spHintEl = root.querySelector("[data-sp-hint]");
    var spRail = root.querySelector("[data-sp-rail]");
    var mBytes = root.querySelector("[data-m-bytes]");
    var mAllocs = root.querySelector("[data-m-allocs]");
    var mMoves = root.querySelector("[data-m-moves]");
    var mFrees = root.querySelector("[data-m-frees]");
    var noteEl = root.querySelector("[data-stack-note]");
    var statusEl = root.querySelector("[data-stack-status]");
    var codeLines = root.querySelectorAll("[data-code-line]");
    var btnPlay = root.querySelector("[data-stack-play]");
    var btnStep = root.querySelector("[data-stack-step]");
    var btnExit = root.querySelector("[data-stack-exit]");
    var btnReset = root.querySelector("[data-stack-reset]");

    var WORDS = ["word0", "word1", "word2", "word3", "word4"];
    var count = 0;
    var exited = false;
    var timer = null;

    // View tabs (K vs Heap comparison)
    root.querySelectorAll("[data-stack-view]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var v = btn.getAttribute("data-stack-view");
        root.querySelectorAll("[data-stack-view]").forEach(function (b) {
          b.classList.toggle("is-active", b === btn);
        });
        root.querySelectorAll("[data-stack-pane]").forEach(function (p) {
          p.classList.toggle("is-hidden", p.getAttribute("data-stack-pane") !== v);
        });
      });
    });

    function highlightCode(idx) {
      codeLines.forEach(function (l) {
        l.classList.toggle("is-active", Number(l.getAttribute("data-code-line")) === idx);
      });
    }

    function stopPlay() {
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
      btnPlay.textContent = zh ? "▶ 自动演示" : "▶ Play";
    }

    function render(justAdded, justExited) {
      var bytes = exited ? 0 : count * 9;
      spAddrEl.textContent = hexOff(bytes);
      mBytes.textContent = bytes + " B";
      mAllocs.textContent = "0";
      mMoves.textContent = "0";
      mFrees.textContent = exited ? (zh ? "1 次写入" : "1 write") : "—";
      statusEl.textContent = exited
        ? (zh ? "已释放 45 B（sp 回退至 +0x00）" : "Freed 45 B (sp = +0x00)")
        : count + " / " + WORDS.length + " · " + bytes + " B";

      if (justExited) {
        spRail.classList.remove("is-rewind");
        void spRail.offsetWidth;
        spRail.classList.add("is-rewind");
        highlightCode(3);
        spHintEl.textContent = zh
          ? "1 条指令 sp = saved_sp，全部瞬时释放"
          : "Single write sp = saved_sp — all freed";
        noteEl.textContent = zh
          ? "离开作用域：不运行任何析构函数，也不调用 free()。只需将栈顶指针 sp 写回 +0x00，刚才写入的 45 字节立刻可供后续作用域复用。"
          : "Scope exit: zero destructors, zero free() calls. One single write resets sp back to +0x00, reclaiming all 45 bytes instantly.";
      } else if (count === 0) {
        highlightCode(0);
        spHintEl.textContent = zh ? "下次 push 直接写入此处" : "Next push writes directly here";
        noteEl.textContent = zh
          ? "初始状态：数据栈已预留大段虚拟地址空间（通过保护页按触碰提交），当前物理内存消耗为 0 B。"
          : "Initial state: virtual address space is reserved via guard pages, consuming 0 bytes of physical RAM until touched.";
      } else {
        highlightCode(2);
        var w = WORDS[count - 1];
        var off = (count - 1) * 9;
        spHintEl.textContent = zh
          ? "无容量检查 · 已有元素纹丝不动"
          : "No capacity check · existing bytes never move";
        noteEl.textContent = zh
          ? 'push("' + w + '")：在 ' + hexOff(off) + " 写入 4 B 小端长度 [05 00 00 00] + 5 B 字符，随后 sp 递增 +9 B 至 " + hexOff(bytes) + "。"
          : 'push("' + w + '"): wrote 4 B little-endian len [05 00 00 00] + 5 ASCII bytes at ' + hexOff(off) + ", then bumped sp by +9 B to " + hexOff(bytes) + ".";
      }

      // Render frames (top-down so newest sits right below sp)
      framesEl.innerHTML = "";
      if (count === 0 && !exited) {
        var empty = el("div", "k-bbb-stack-empty", zh ? "点击「+ 单步 push」或「▶ 自动演示」观察字节写入" : "Press '+ Push 1 word' or '▶ Play' to watch bytes land");
        framesEl.appendChild(empty);
        return;
      }

      var showCount = exited ? WORDS.length : count;
      for (var i = showCount - 1; i >= 0; i--) {
        var word = WORDS[i];
        var offset = i * 9;
        var row = el("div", "k-bbb-srow" + (exited ? " is-freed" : "") + (justAdded === i ? " is-enter" : ""));
        var offTag = el("span", "k-bbb-soff", hexOff(offset));
        var cells = el("div", "k-bbb-cells");
        var lenBytes = ["05", "00", "00", "00"];
        for (var b = 0; b < 4; b++) {
          var hc = el("span", "k-bbb-cell is-hdr", lenBytes[b]);
          hc.title = (zh ? "长度前缀字节 " : "Length prefix byte ") + b + " (" + hexOff(offset + b) + ")";
          if (justAdded === i) hc.style.setProperty("--d", (b * 35) + "ms");
          cells.appendChild(hc);
        }
        for (var c = 0; c < word.length; c++) {
          var pc = el("span", "k-bbb-cell is-pay", word[c]);
          pc.title = "'" + word[c] + "' = 0x" + hex2(word.charCodeAt(c)) + " (" + hexOff(offset + 4 + c) + ")";
          if (justAdded === i) pc.style.setProperty("--d", ((4 + c) * 35) + "ms");
          cells.appendChild(pc);
        }
        var meta = el("span", "k-bbb-smeta", exited ? (zh ? "已回收" : "reclaimed") : "9 B");
        row.appendChild(offTag);
        row.appendChild(cells);
        row.appendChild(meta);
        framesEl.appendChild(row);
      }
    }

    function stepOnce() {
      if (exited) {
        exited = false;
        count = 0;
      }
      if (count < WORDS.length) {
        var added = count;
        count++;
        render(added, false);
      } else {
        exited = true;
        render(-1, true);
      }
    }

    btnStep.addEventListener("click", function () {
      stopPlay();
      stepOnce();
    });
    btnExit.addEventListener("click", function () {
      stopPlay();
      if (count === 0) count = WORDS.length;
      exited = true;
      render(-1, true);
    });
    btnReset.addEventListener("click", function () {
      stopPlay();
      count = 0;
      exited = false;
      render(-1, false);
    });
    btnPlay.addEventListener("click", function () {
      if (timer) {
        stopPlay();
        return;
      }
      if (exited || count === WORDS.length) {
        count = 0;
        exited = false;
        render(-1, false);
      }
      btnPlay.textContent = zh ? "⏸ 暂停" : "⏸ Pause";
      stepOnce();
      timer = setInterval(function () {
        if (exited) {
          stopPlay();
          return;
        }
        stepOnce();
      }, reducedMotion ? 900 : 850);
    });

    // Start with 3 words populated so first paint is rich & immediately informative
    count = 3;
    render(-1, false);
  }

  /* =========================================================================
   * LAB 02: 8-Type Array Family Interactive Byte Explorer
   * ========================================================================= */
  function initArrayFamily(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var gridEl = root.querySelector("[data-fam-grid]");
    var sigEl = root.querySelector("[data-fam-sig]");
    var roleEl = root.querySelector("[data-fam-role]");
    var eqEl = root.querySelector("[data-fam-eq]");
    var pinWrap = root.querySelector("[data-fam-pin]");
    var pinText = root.querySelector("[data-fam-pin-text]");
    var stripEl = root.querySelector("[data-fam-strip]");
    var descEl = root.querySelector("[data-fam-desc]");
    var statusEl = root.querySelector("[data-fam-status]");
    var btnPush = root.querySelector("[data-fam-push]");
    var btnPop = root.querySelector("[data-fam-pop]");
    var btnSlice = root.querySelector("[data-fam-slice]");
    var btnReset = root.querySelector("[data-fam-reset]");

    var FAMILIES = [
      {
        id: "fixed",
        sig: "u32[4]",
        short: "T[k]",
        name: zh ? "定长内联数组" : "Fixed inline array",
        eq: "C++: std::array<T,k> · Rust: [T; k]",
        desc: zh
          ? "零长度头开销，k 个元素直接内联嵌入当前结构体或栈帧。长度属于类型系统，编译期即可做越界验证。"
          : "Zero header bytes. All k elements live inline inside the enclosing struct or stack frame; length is part of the type.",
        hdr: null,
        canPush: false,
        canPop: false,
        cap: 4,
        init: [10, 20, 30, 40],
      },
      {
        id: "lenpref",
        sig: "u32[]",
        short: "T[]",
        name: zh ? "4 B 长度前缀数组" : "Length-prefixed array",
        eq: zh ? "无等价物（C++/Rust 需堆指针）" : "No direct C++/Rust equivalent (inline!)",
        desc: zh
          ? "4 字节小端 u32 长度头紧接内联元素，常用于不可变数据或内联字符串 u8[]。整块字节连续无指针。"
          : "A 4-byte little-endian length prefix followed immediately by inline elements. Used for owned strings (u8[]) and records.",
        hdr: "u32",
        canPush: false,
        canPop: false,
        cap: 4,
        init: [10, 20, 30, 40],
      },
      {
        id: "varint",
        sig: "u8[varint]",
        short: "T[varint]",
        name: zh ? "变长整数长度前缀" : "Varint-length array",
        eq: zh ? "紧凑序列化格式原生内置" : "Wire-compact length inline",
        desc: zh
          ? "长度使用 LEB128 编码（长度 < 128 仅占 1 字节！），消除短字符串和短列表的 3 字节长度浪费。"
          : "Length encoded as LEB128 (just 1 byte for lengths < 128), saving 3 bytes on every short string or sub-list.",
        hdr: "varint",
        canPush: false,
        canPop: false,
        cap: 5,
        init: ["a", "l", "i", "c", "e"],
        isBytes: true,
      },
      {
        id: "capk",
        sig: "u32[..6]",
        short: "T[..k]",
        name: zh ? "编译期上限缓冲" : "Fixed-capacity buffer",
        eq: zh ? "C++: inplace_vector · Rust: ArrayVec" : "C++: inplace_vector · Rust: ArrayVec",
        desc: zh
          ? "4 B 当前长度 + 预留的 k 个内联槽位。可在不超过 k 的范围内原地 push/pop，完全不触发堆分配。"
          : "4 B current length + k inline slots. Supports in-place push/pop up to k with zero allocation and fixed stride.",
        hdr: "u32",
        canPush: true,
        canPop: true,
        cap: 6,
        init: [10, 20, 30],
      },
      {
        id: "caprun",
        sig: "u32[..]",
        short: "T[..]",
        name: zh ? "运行期定容缓冲" : "Runtime-sized buffer",
        eq: zh ? "C++: unique_ptr<T[]> · Rust: Box<[T]>" : "C++: unique_ptr<T[]> · Rust: Box<[T]>",
        desc: zh
          ? "创建时按运行期大小在数据栈上一次保留，支持索引访问与末尾 pop，不超出初始容量。"
          : "Sized once at runtime on the data stack with O(1) indexing and exact capacity.",
        hdr: "u32",
        canPush: false,
        canPop: true,
        cap: 5,
        init: [10, 20, 30, 40],
      },
      {
        id: "grow",
        sig: "u32[>..]",
        short: "T[>..]",
        name: zh ? "数据栈可增长数组" : "Growable stack array",
        eq: "C++: std::vector · Rust: Vec<T> (0 reallocs!)",
        desc: zh
          ? "K 的主力动态数组！位于数据栈顶，push 只是 sp 递增。永远不会发生扩容搬迁，因此指向元素的引用永不失效！"
          : "K's workhorse growable array. Lives at the top of a data stack: push simply bumps sp, so references into it NEVER invalidate.",
        hdr: "u32",
        canPush: true,
        canPop: false,
        cap: 8,
        init: [10, 20, 30],
        hot: true,
        pinnedRef: true,
      },
      {
        id: "growshrink",
        sig: "u32[>..<]",
        short: "T[>..<]",
        name: zh ? "双向伸缩栈数组" : "Grow & shrink stack array",
        eq: zh ? "支持栈顶 push + pop" : "Push & pop at stack top",
        desc: zh
          ? "同时允许在栈顶 push 增长与 pop 回退收缩；适用于工作栈、回溯搜索与解析器符号栈。"
          : "Supports both bump-pointer growth and pop-back shrinking at the stack top—ideal for parser stacks and DFS.",
        hdr: "u32",
        canPush: true,
        canPop: true,
        cap: 8,
        init: [10, 20, 30],
      },
      {
        id: "slice",
        sig: "u32[:]",
        short: "T[:]",
        name: zh ? "非拥有切片视图" : "Non-owning slice view",
        eq: "C++: std::span<T> · Rust: &[T]",
        desc: zh
          ? "仅占 12 字节视图头（8 B 指针 + 4 B 长度），可零拷贝借用以上任意 7 种数组或其子区间。"
          : "A 12-byte fat view (8 B pointer + 4 B length) borrowing any of the 7 owning array types—or any sub-range—with zero copies.",
        hdr: "view",
        canPush: false,
        canPop: false,
        cap: 5,
        init: [10, 20, 30, 40, 50],
        isView: true,
      },
    ];

    var active = FAMILIES[5]; // Default to T[>..] (the hero growable array)
    var items = active.init.slice();
    var sliced = false;

    function buildGrid() {
      gridEl.innerHTML = "";
      FAMILIES.forEach(function (f) {
        var b = el("button", "k-bbb-fam-card" + (f === active ? " is-active" : "") + (f.hot ? " is-hot" : ""));
        b.type = "button";
        b.innerHTML = "<code>" + f.short + "</code><strong>" + f.name + "</strong>";
        b.addEventListener("click", function () {
          active = f;
          items = f.init.slice();
          sliced = !!f.isView;
          buildGrid();
          renderStrip(false);
        });
        gridEl.appendChild(b);
      });
    }

    function renderStrip(animateLast) {
      sigEl.textContent = active.sig;
      roleEl.textContent = active.name;
      eqEl.textContent = active.eq;
      descEl.textContent = active.desc;

      btnPush.disabled = !active.canPush || items.length >= active.cap;
      btnPop.disabled = !active.canPop || items.length <= 1;
      btnSlice.classList.toggle("is-active", sliced);

      if (active.pinnedRef) {
        pinWrap.hidden = false;
        pinText.textContent = zh
          ? "已固定引用 first .= &items[0]（地址锁定 +0x04）— 继续 push() 绝不触发扩容搬迁！"
          : "Pinned ref first .= &items[0] (locked at +0x04) — pushing more items NEVER reallocates or invalidates it!";
      } else {
        pinWrap.hidden = true;
      }

      stripEl.innerHTML = "";
      var elemSize = active.isBytes ? 1 : 4;
      var offset = 0;

      // Header bytes
      if (active.hdr === "u32") {
        var hg = el("div", "k-bbb-sgrp");
        var hc = el("div", "k-bbb-cells");
        var lb = [hex2(items.length), "00", "00", "00"];
        lb.forEach(function (v) { hc.appendChild(el("span", "k-bbb-cell is-hdr", v)); });
        hg.appendChild(hc);
        hg.appendChild(el("div", "k-bbb-slab", "len = " + items.length + " (4 B)"));
        stripEl.appendChild(hg);
        offset += 4;
      } else if (active.hdr === "varint") {
        var vg = el("div", "k-bbb-sgrp");
        var vc = el("div", "k-bbb-cells");
        vc.appendChild(el("span", "k-bbb-cell is-hdr", hex2(items.length)));
        vg.appendChild(vc);
        vg.appendChild(el("div", "k-bbb-slab", "varint len = " + items.length + " (1 B)"));
        stripEl.appendChild(vg);
        offset += 1;
      } else if (active.hdr === "view") {
        var vwg = el("div", "k-bbb-sgrp");
        var vwc = el("div", "k-bbb-cells");
        vwc.appendChild(el("span", "k-bbb-cell is-view is-wide", "ptr → +0x04"));
        vwc.appendChild(el("span", "k-bbb-cell is-hdr is-wide", "len = " + (sliced ? 2 : items.length)));
        vwg.appendChild(vwc);
        vwg.appendChild(el("div", "k-bbb-slab", zh ? "视图头 12 B（零拷贝）" : "View header 12 B (0 copy)"));
        stripEl.appendChild(vwg);
      }

      // Payload elements
      items.forEach(function (val, idx) {
        var inSlice = sliced && idx >= 1 && idx <= 2;
        var g = el(
          "div",
          "k-bbb-sgrp" +
            (inSlice ? " is-sliced" : "") +
            (active.pinnedRef && idx === 0 ? " is-pinned" : "") +
            (animateLast && idx === items.length - 1 ? " is-enter" : "")
        );
        var c = el("div", "k-bbb-cells");
        if (active.isBytes) {
          c.appendChild(el("span", "k-bbb-cell is-pay", String(val)));
        } else {
          c.appendChild(el("span", "k-bbb-cell is-pay is-wide", String(val)));
        }
        g.appendChild(c);
        var labelText = "[" + idx + "] " + hexOff(offset);
        if (active.pinnedRef && idx === 0) labelText = "first @ " + hexOff(offset);
        g.appendChild(el("div", "k-bbb-slab", labelText));
        stripEl.appendChild(g);
        offset += elemSize;
      });

      // Slack / virtual reserved slots
      if (active.id === "capk" && items.length < active.cap) {
        for (var k = items.length; k < active.cap; k++) {
          var sg = el("div", "k-bbb-sgrp");
          var sc = el("div", "k-bbb-cells");
          sc.appendChild(el("span", "k-bbb-cell is-pad is-wide", "··"));
          sg.appendChild(sc);
          sg.appendChild(el("div", "k-bbb-slab", zh ? "预留槽" : "slack"));
          stripEl.appendChild(sg);
        }
      } else if (active.id === "grow" || active.id === "growshrink") {
        var spg = el("div", "k-bbb-sgrp is-sp-marker");
        var spc = el("div", "k-bbb-cells");
        spc.appendChild(el("span", "k-bbb-cell is-sp is-wide", "sp →"));
        spg.appendChild(spc);
        spg.appendChild(el("div", "k-bbb-slab", hexOff(offset)));
        stripEl.appendChild(spg);
      }

      var totalBytes = active.isView
        ? 12
        : (active.hdr === "u32" ? 4 : active.hdr === "varint" ? 1 : 0) +
          (active.id === "capk" ? active.cap : items.length) * elemSize;
      statusEl.textContent =
        (zh ? "当前占用 " : "Footprint ") +
        totalBytes +
        " B · " +
        (sliced ? (zh ? "切片视图 [1..3]（0 拷贝）" : "slice [1..3] (0 bytes copied)") : items.length + (zh ? " 个元素" : " elements"));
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

    buildGrid();
    renderStrip(false);
  }

  /* =========================================================================
   * LAB 03: Inline Nested Struct Order — 29 B Interactive Packer
   * ========================================================================= */
  function initOrderPacker(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var fieldsEl = root.querySelector("[data-order-fields]");
    var tapeEl = root.querySelector("[data-order-tape]");
    var totalEl = root.querySelector("[data-order-total]");
    var clFill = root.querySelector("[data-order-cl-fill]");
    var bitbox = root.querySelector("[data-order-bitbox]");
    var statusEl = root.querySelector("[data-order-status]");
    var btnPlay = root.querySelector("[data-order-play]");
    var btnStep = root.querySelector("[data-order-step]");
    var btnAll = root.querySelector("[data-order-all]");
    var btnReset = root.querySelector("[data-order-reset]");

    var SEGMENTS = [
      {
        id: "id",
        field: "Order.id = 1001",
        kind: "hdr",
        color: "blue",
        bytes: ["d2", "0f"],
        explain: zh
          ? "varint(1001)：ZigZag 映射 1001 → 2002 (0x7D2)，按 7 位 LEB128 编码为 2 字节 [d2 0f]（比 i64 省 6 字节）。"
          : "varint(1001): ZigZag maps 1001 → 2002 (0x7D2), LEB128 encodes into 2 bytes [d2 0f] (saving 6 B vs i64).",
      },
      {
        id: "clen",
        field: "customer.len = 5",
        kind: "hdr",
        color: "amber",
        bytes: ["05"],
        explain: zh
          ? "u8[varint] 长度前缀：5 < 128，仅用 1 字节 [05] 表示字符串长度，无指针、无容量字段。"
          : "u8[varint] length prefix: 5 < 128 takes just 1 byte [05], with no pointer or capacity triple.",
      },
      {
        id: "cstr",
        field: 'customer = "alice"',
        kind: "pay",
        color: "teal",
        bytes: ["61", "6c", "69", "63", "65"],
        ascii: ["a", "l", "i", "c", "e"],
        explain: zh
          ? '"alice" 5 个 UTF-8 字节直接紧贴长度头内联排布，读取时零指针跳转。'
          : '"alice" sits directly inline right after its length byte — zero heap allocation or pointer chase.',
      },
      {
        id: "ilen",
        field: "items.len = 2",
        kind: "hdr",
        color: "amber",
        bytes: ["02"],
        explain: zh
          ? "Line[varint] 列表长度前缀：1 字节 [02]，后接 2 条变长内联 Line 记录。"
          : "Line[varint] count prefix: 1 byte [02], followed immediately by 2 inline Line structs.",
      },
      {
        id: "i0sku",
        field: 'items[0].sku = "SKU-441"',
        kind: "pay",
        color: "violet",
        bytes: ["07", "53", "4b", "55", "2d", "34", "34", "31"],
        ascii: ["07", "S", "K", "U", "-", "4", "4", "1"],
        explain: zh
          ? '第 1 条明细 SKU：1 B 长度 [07] + 7 B 字符 "SKU-441" = 8 B 连续字节（Rust String 需 24 B 头 + 堆块）。'
          : 'Line 0 SKU: 1 B len [07] + 7 B "SKU-441" = 8 contiguous bytes (vs Rust 24 B String header + heap buffer).',
      },
      {
        id: "i0qty",
        field: "items[0].qty = 2",
        kind: "hdr",
        color: "blue",
        bytes: ["04"],
        explain: zh
          ? "varint(2)：ZigZag(2) = 4 → 1 字节 [04]。"
          : "varint(2): ZigZag(2) = 4 → 1 byte [04].",
      },
      {
        id: "i0cents",
        field: "items[0].cents = 1995",
        kind: "hdr",
        color: "blue",
        bytes: ["f6", "1f"],
        explain: zh
          ? "varint(1995)：ZigZag(1995) = 3990 (0xF96) → LEB128 2 字节 [f6 1f]。"
          : "varint(1995): ZigZag(1995) = 3990 (0xF96) → LEB128 2 bytes [f6 1f].",
      },
      {
        id: "i1sku",
        field: 'items[1].sku = "SKU-7"',
        kind: "pay",
        color: "rose",
        bytes: ["05", "53", "4b", "55", "2d", "37"],
        ascii: ["05", "S", "K", "U", "-", "7"],
        explain: zh
          ? '第 2 条明细 SKU：1 B 长度 [05] + 5 B 字符 "SKU-7" = 6 B，直接紧接在第 1 条明细后面。'
          : 'Line 1 SKU: 1 B len [05] + 5 B "SKU-7" = 6 B, packed directly after Line 0 with zero alignment gap.',
      },
      {
        id: "i1rest",
        field: "items[1].qty=1, cents=450",
        kind: "hdr",
        color: "blue",
        bytes: ["02", "84", "07"],
        explain: zh
          ? "varint(1) = [02]（1 B）+ varint(450) → ZigZag 900 → [84 07]（2 B）。整份 Order 打包完毕，总计仅 29 字节！"
          : "varint(1) = [02] (1 B) + varint(450) → ZigZag 900 → [84 07] (2 B). Entire Order packed in 29 bytes!",
      },
    ];

    var packedCount = SEGMENTS.length;
    var focusedIdx = 0;
    var timer = null;

    root.querySelectorAll("[data-order-view]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var v = btn.getAttribute("data-order-view");
        root.querySelectorAll("[data-order-view]").forEach(function (b) {
          b.classList.toggle("is-active", b === btn);
        });
        root.querySelectorAll("[data-order-pane]").forEach(function (p) {
          p.classList.toggle("is-hidden", p.getAttribute("data-order-pane") !== v);
        });
      });
    });

    function stopPlay() {
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
      btnPlay.textContent = zh ? "▶ 播放逐字段打包" : "▶ Animate Pack";
    }

    function setFocus(idx) {
      focusedIdx = idx;
      fieldsEl.querySelectorAll("[data-seg-idx]").forEach(function (chip) {
        chip.classList.toggle("is-focused", Number(chip.getAttribute("data-seg-idx")) === idx);
      });
      tapeEl.querySelectorAll("[data-seg-idx]").forEach(function (cell) {
        cell.classList.toggle("is-focused", Number(cell.getAttribute("data-seg-idx")) === idx);
      });
      if (idx >= 0 && idx < SEGMENTS.length) {
        var seg = SEGMENTS[idx];
        var startOff = 0;
        for (var k = 0; k < idx; k++) startOff += SEGMENTS[k].bytes.length;
        bitbox.innerHTML =
          "<strong>" + seg.field + "</strong> " +
          "<code>" + hexOff(startOff) + ".." + hexOff(startOff + seg.bytes.length - 1) + " (" + seg.bytes.length + " B)</code>" +
          "<span>" + seg.explain + "</span>";
      } else {
        bitbox.innerHTML =
          "<span>" +
          (zh ? "悬停或点击任意字段或字节，查看对应的 ZigZag / LEB128 编码细节。" : "Hover or click any field or hex cell to inspect its exact ZigZag / LEB128 encoding.") +
          "</span>";
      }
    }

    function render(justAdded) {
      fieldsEl.innerHTML = "";
      tapeEl.innerHTML = "";
      var totalB = 0;
      var off = 0;

      SEGMENTS.forEach(function (seg, idx) {
        var isPacked = idx < packedCount;
        var chip = el(
          "button",
          "k-bbb-fchip" + (isPacked ? " is-packed" : "") + (idx === focusedIdx ? " is-focused" : ""),
          seg.field + " (" + seg.bytes.length + "B)"
        );
        chip.type = "button";
        chip.setAttribute("data-seg-idx", String(idx));
        chip.setAttribute("data-bbb-col", seg.color);
        chip.addEventListener("mouseenter", function () { setFocus(idx); });
        chip.addEventListener("click", function () {
          if (idx >= packedCount) {
            packedCount = idx + 1;
            render(idx);
          }
          setFocus(idx);
        });
        fieldsEl.appendChild(chip);

        seg.bytes.forEach(function (bHex, bi) {
          var cell = el(
            "button",
            "k-bbb-tcell" +
              (isPacked ? " is-packed" : " is-empty") +
              (idx === focusedIdx ? " is-focused" : "") +
              (justAdded === idx ? " is-enter" : "")
          );
          cell.type = "button";
          cell.setAttribute("data-seg-idx", String(idx));
          cell.setAttribute("data-bbb-col", seg.color);
          if (justAdded === idx) cell.style.setProperty("--d", (bi * 40) + "ms");
          var top = el("span", "k-bbb-tcell-hex", isPacked ? bHex : "··");
          var sub = el(
            "span",
            "k-bbb-tcell-sub",
            isPacked ? (seg.ascii && seg.ascii[bi] ? seg.ascii[bi] : hexOff(off)) : hexOff(off)
          );
          cell.appendChild(top);
          cell.appendChild(sub);
          cell.addEventListener("mouseenter", function () { setFocus(idx); });
          cell.addEventListener("click", function () { setFocus(idx); });
          tapeEl.appendChild(cell);
          off++;
        });
        if (isPacked) totalB += seg.bytes.length;
      });

      totalEl.textContent = totalB + " / 29 B";
      clFill.style.width = ((totalB / 64) * 100).toFixed(1) + "%";
      statusEl.textContent = packedCount + " / " + SEGMENTS.length + " · " + totalB + " B";
      setFocus(justAdded >= 0 ? justAdded : Math.min(focusedIdx, Math.max(0, packedCount - 1)));
    }

    btnStep.addEventListener("click", function () {
      stopPlay();
      if (packedCount >= SEGMENTS.length) packedCount = 0;
      var added = packedCount;
      packedCount++;
      render(added);
    });
    btnAll.addEventListener("click", function () {
      stopPlay();
      packedCount = SEGMENTS.length;
      render(-1);
    });
    btnReset.addEventListener("click", function () {
      stopPlay();
      packedCount = 0;
      focusedIdx = -1;
      render(-1);
    });
    btnPlay.addEventListener("click", function () {
      if (timer) {
        stopPlay();
        return;
      }
      if (packedCount >= SEGMENTS.length) packedCount = 0;
      btnPlay.textContent = zh ? "⏸ 暂停" : "⏸ Pause";
      var first = packedCount;
      packedCount++;
      render(first);
      timer = setInterval(function () {
        if (packedCount >= SEGMENTS.length) {
          stopPlay();
          return;
        }
        var nxt = packedCount;
        packedCount++;
        render(nxt);
      }, reducedMotion ? 800 : 720);
    });

    render(-1);
  }

  /* =========================================================================
   * LAB 04: Compact 12 B Relative Tree Links + Zero-Copy to_bytes()
   * ========================================================================= */
  function initRelativeLinks(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var svg = root.querySelector("[data-links-svg]");
    var poolEl = root.querySelector("[data-links-pool]");
    var infoEl = root.querySelector("[data-links-info]");
    var statusEl = root.querySelector("[data-links-status]");
    var btnWalk = root.querySelector("[data-links-walk]");
    var btnSave = root.querySelector("[data-links-save]");
    var btnReset = root.querySelector("[data-links-reset]");

    var NODES = [
      { idx: 0, key: 42, left: 1, right: 2 },
      { idx: 1, key: 17, left: 3, right: -1 },
      { idx: 2, key: 89, left: -1, right: -1 },
      { idx: 3, key: 5, left: -1, right: -1 },
    ];
    var mode = "k"; // "k" | "ptr"
    var activeNode = 0;
    var walkTimer = null;
    var saving = false;

    root.querySelectorAll("[data-links-mode]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        mode = btn.getAttribute("data-links-mode");
        root.querySelectorAll("[data-links-mode]").forEach(function (b) {
          b.classList.toggle("is-active", b === btn);
        });
        render();
      });
    });

    function stopWalk() {
      if (walkTimer) {
        clearInterval(walkTimer);
        walkTimer = null;
      }
      btnWalk.textContent = zh ? "▶ 动画遍历相对偏移" : "▶ Walk Tree (BFS)";
    }

    function drawArcs() {
      var centers = [90, 270, 450, 630];
      var edges = [
        { from: 0, to: 1, lbl: mode === "k" ? "+12 B" : "0x7f1a…018", hi: activeNode === 0 || activeNode === 1 },
        { from: 0, to: 2, lbl: mode === "k" ? "+24 B" : "0x7f1a…030", hi: activeNode === 0 || activeNode === 2 },
        { from: 1, to: 3, lbl: mode === "k" ? "+24 B" : "0x7f1a…048", hi: activeNode === 1 || activeNode === 3 },
      ];
      var out = [];
      edges.forEach(function (e, i) {
        var x1 = centers[e.from];
        var x2 = centers[e.to];
        var h = i === 1 ? 8 : 26;
        var mx = (x1 + x2) / 2;
        out.push(
          '<path class="k-bbb-arc' + (e.hi ? " is-hi" : "") + '" d="M ' + x1 + " 58 Q " + mx + " " + h + " " + x2 + ' 58" />'
        );
        out.push(
          '<text class="k-bbb-arclab' + (e.hi ? " is-hi" : "") + '" x="' + mx + '" y="' + (h + 10) + '" text-anchor="middle">' + e.lbl + "</text>"
        );
      });
      svg.innerHTML = out.join("");
    }

    function render() {
      var stride = mode === "k" ? 12 : 24;
      poolEl.innerHTML = "";
      NODES.forEach(function (n) {
        var off = n.idx * stride;
        var card = el(
          "button",
          "k-bbb-node" +
            (activeNode === n.idx ? " is-active" : "") +
            (saving ? " is-saving" : "")
        );
        card.type = "button";
        var lVal = n.left >= 0 ? (mode === "k" ? "+" + (n.left - n.idx) * 12 : "0x7f…0" + hex2(n.left * 24)) : "0 (null)";
        var rVal = n.right >= 0 ? (mode === "k" ? "+" + (n.right - n.idx) * 12 : "0x7f…0" + hex2(n.right * 24)) : "0 (null)";

        var fieldsHtml =
          mode === "k"
            ? '<span class="k-bbb-nf is-pay">key=' + n.key + " <i>4B</i></span>" +
              '<span class="k-bbb-nf is-hdr">L:' + lVal + " <i>4B</i></span>" +
              '<span class="k-bbb-nf is-hdr">R:' + rVal + " <i>4B</i></span>"
            : '<span class="k-bbb-nf is-pay">key=' + n.key + " <i>4B</i></span>" +
              '<span class="k-bbb-nf is-pad">pad <i>4B</i></span>' +
              '<span class="k-bbb-nf is-warn">L:' + lVal + " <i>8B</i></span>" +
              '<span class="k-bbb-nf is-warn">R:' + rVal + " <i>8B</i></span>";

        card.innerHTML =
          '<div class="k-bbb-node-top"><strong>Node[' + n.idx + "]</strong><code>" + hexOff(off) + "</code></div>" +
          '<div class="k-bbb-node-fields">' + fieldsHtml + "</div>";
        card.addEventListener("click", function () {
          stopWalk();
          saving = false;
          activeNode = n.idx;
          render();
        });
        poolEl.appendChild(card);
      });

      drawArcs();
      var cur = NODES[activeNode];
      if (saving) {
        infoEl.innerHTML =
          mode === "k"
            ? (zh
                ? "<strong>to_bytes() 零拷贝落盘成功：</strong>48 字节相对偏移树直接 <code>memcpy</code> 写入文件/网络，无需 protobuf/serde，加载时 <code>from_bytes()</code> 逐链接校验边界。"
                : "<strong>to_bytes() succeeded with 1 raw memcpy:</strong> 48 position-independent bytes written straight to disk/wire; <code>from_bytes()</code> validates every offset on load.")
            : (zh
                ? "<strong>原始 8 B 指针无法直接落盘：</strong>地址 <code>0x7f1a…</code> 在下次进程启动即失效，必须经过 serde/protobuf 序列化并重分配。"
                : "<strong>Raw 8 B pointers cannot be saved verbatim:</strong> virtual addresses become meaningless across runs, requiring full serialization/deserialization.");
      } else {
        infoEl.innerHTML =
          mode === "k"
            ? (zh
                ? "<strong>Node[" + cur.idx + "] (key=" + cur.key + ")：</strong>每节点严格 <code>12 B</code>，单条 64 B 缓存行可容纳 <strong>5 个节点</strong>；左/右子节点通过 <code>&amp;node + rel_offset</code> O(1) 直达。"
                : "<strong>Node[" + cur.idx + "] (key=" + cur.key + "):</strong> strictly <code>12 B</code>/node — <strong>5 nodes fit in one 64 B cache line</strong>. Children resolve in one addition: <code>&amp;node + rel_offset</code>.")
            : (zh
                ? "<strong>Node[" + cur.idx + "] (key=" + cur.key + ")：</strong>C++/Rust 裸指针节点占 <code>24 B</code>（含 4 B 对齐填充 + 两条 8 B 指针），同样 4 个节点占 <strong>96 B</strong>，体积直接翻倍。"
                : "<strong>Node[" + cur.idx + "] (key=" + cur.key + "):</strong> 8 B pointers + 4 B alignment padding inflate each node to <code>24 B</code> — <strong>96 B total</strong> (2× larger, half the cache density).");
      }

      statusEl.textContent =
        mode === "k"
          ? (zh ? "4 节点合计 48 B · 5 节点/缓存行 · 0 指针" : "4 nodes = 48 B · 5 nodes/cache line · 0 pointers")
          : (zh ? "4 节点合计 96 B · 2.6 节点/缓存行 · 8 B 裸指针" : "4 nodes = 96 B · 2.6 nodes/cache line · 8 B pointers");
    }

    btnWalk.addEventListener("click", function () {
      if (walkTimer) {
        stopWalk();
        return;
      }
      saving = false;
      var order = [0, 1, 2, 3];
      var step = 0;
      activeNode = order[0];
      render();
      btnWalk.textContent = zh ? "⏸ 停止遍历" : "⏸ Stop";
      walkTimer = setInterval(function () {
        step = (step + 1) % order.length;
        activeNode = order[step];
        render();
      }, reducedMotion ? 900 : 750);
    });
    btnSave.addEventListener("click", function () {
      stopWalk();
      saving = true;
      render();
    });
    btnReset.addEventListener("click", function () {
      stopWalk();
      saving = false;
      activeNode = 0;
      render();
    });

    render();
  }

  /* =========================================================================
   * LAB 05: Variable-Length Enum Shape.. Interactive Builder
   * ========================================================================= */
  function initEnumBuilder(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var fixedEl = root.querySelector("[data-enum-fixed]");
    var varEl = root.querySelector("[data-enum-var]");
    var fixedTotEl = root.querySelector("[data-enum-fixed-tot]");
    var varTotEl = root.querySelector("[data-enum-var-tot]");
    var summaryEl = root.querySelector("[data-enum-summary]");
    var statusEl = root.querySelector("[data-enum-status]");
    var btnDemo = root.querySelector("[data-enum-demo]");
    var btnReset = root.querySelector("[data-enum-reset]");

    var SPEC = {
      Circle: { tag: 0, pay: 8, total: 9 },
      Rect: { tag: 1, pay: 16, total: 17 },
      Dot: { tag: 2, pay: 0, total: 1 },
    };
    var seq = ["Circle", "Rect", "Dot"];
    var MAX_ITEMS = 8;
    var demoTimer = null;

    function stopDemo() {
      if (demoTimer) {
        clearInterval(demoTimer);
        demoTimer = null;
      }
      btnDemo.textContent = zh ? "▶ 自动演示" : "▶ Demo Sequence";
    }

    function render(animateLast) {
      fixedEl.innerHTML = "";
      varEl.innerHTML = "";
      var fixedTotal = 0;
      var varTotal = 0;
      var cppTotal = seq.length * 24;

      seq.forEach(function (kind, idx) {
        var sp = SPEC[kind];
        fixedTotal += 17;
        varTotal += sp.total;

        // Fixed mode group (always 17 cells)
        var fg = el("div", "k-bbb-egrp" + (animateLast && idx === seq.length - 1 ? " is-enter" : ""));
        var fc = el("div", "k-bbb-ecells");
        fc.appendChild(el("span", "k-bbb-ecell is-hdr"));
        for (var p = 0; p < sp.pay; p++) fc.appendChild(el("span", "k-bbb-ecell is-pay"));
        for (var e = 0; e < 16 - sp.pay; e++) fc.appendChild(el("span", "k-bbb-ecell is-pad"));
        fg.appendChild(fc);
        fg.appendChild(el("div", "k-bbb-elab", kind + " · 17 B" + (16 - sp.pay > 0 ? " (" + (16 - sp.pay) + "B pad)" : "")));
        fixedEl.appendChild(fg);

        // Variable mode group (exact bytes only)
        var vg = el("div", "k-bbb-egrp" + (animateLast && idx === seq.length - 1 ? " is-enter" : ""));
        var vc = el("div", "k-bbb-ecells");
        vc.appendChild(el("span", "k-bbb-ecell is-hdr"));
        for (var vp = 0; vp < sp.pay; vp++) vc.appendChild(el("span", "k-bbb-ecell is-pay"));
        vg.appendChild(vc);
        vg.appendChild(el("div", "k-bbb-elab", kind + " · " + sp.total + " B"));
        varEl.appendChild(vg);
      });

      fixedTotEl.textContent = fixedTotal + " B";
      varTotEl.textContent = varTotal + " B";
      var savedVsFixed = fixedTotal - varTotal;
      var pctVsCpp = cppTotal > 0 ? Math.round((1 - varTotal / cppTotal) * 100) : 0;

      summaryEl.innerHTML = zh
        ? "当前 <strong>" + seq.length + "</strong> 个元素：变长 <code>Shape..</code> 仅占 <strong>" + varTotal + " B</strong>，比定长模式省 <strong>" + savedVsFixed + " B</strong>，比 C++ <code>std::variant</code> / Rust <code>enum</code>（<strong>" + cppTotal + " B</strong>）节省 <strong>" + pctVsCpp + "%</strong>。"
        : "With <strong>" + seq.length + "</strong> items: variable <code>Shape..</code> uses <strong>" + varTotal + " B</strong> — saving <strong>" + savedVsFixed + " B</strong> vs fixed mode and <strong>" + pctVsCpp + "%</strong> vs C++ <code>std::variant</code> / Rust <code>enum</code> (<strong>" + cppTotal + " B</strong>).";

      statusEl.textContent = seq.length + " / " + MAX_ITEMS + (zh ? " 项 · 相比 C++/Rust -" : " items · vs C++/Rust -") + pctVsCpp + "%";
    }

    root.querySelectorAll("[data-enum-add]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        stopDemo();
        if (seq.length >= MAX_ITEMS) seq = [];
        seq.push(btn.getAttribute("data-enum-add"));
        render(true);
      });
    });
    btnReset.addEventListener("click", function () {
      stopDemo();
      seq = ["Circle", "Rect", "Dot"];
      render(false);
    });
    btnDemo.addEventListener("click", function () {
      if (demoTimer) {
        stopDemo();
        return;
      }
      var plan = ["Dot", "Circle", "Dot", "Dot", "Rect", "Dot", "Circle"];
      var i = 0;
      seq = [];
      btnDemo.textContent = zh ? "⏸ 暂停" : "⏸ Pause";
      seq.push(plan[i++]);
      render(true);
      demoTimer = setInterval(function () {
        if (i >= plan.length) {
          stopDemo();
          return;
        }
        seq.push(plan[i++]);
        render(true);
      }, reducedMotion ? 800 : 620);
    });

    render(false);
  }

  /* =========================================================================
   * LAB 06: Compile-Time Static Root Check & checkfree BCE Proof
   * ========================================================================= */
  function initSafetyLab(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var stageEl = root.querySelector("[data-safety-stage]");
    var statusEl = root.querySelector("[data-safety-status]");
    var btnPlay = root.querySelector("[data-safety-play]");
    var btnReset = root.querySelector("[data-safety-reset]");

    var SCENARIOS = {
      root: {
        lines: [
          "fn bad_escape() -> &u8[] {",
          '    var local: u8[][>..] = [str("temp")];',
          "    let r = &local[0];",
          "    return r;  // escape attempt",
          "}",
        ],
        steps: [
          {
            line: 1,
            badge: zh ? "① 确定所有权根" : "1. Assign Ownership Root",
            state: "info",
            detail: zh
              ? "编译器为局部变量 local 分配静态根 root(local) = Frame(bad_escape)，生命周期在函数返回时结束。"
              : "Compiler assigns static root(local) = Frame(bad_escape), whose stack frame rewinds at function return.",
          },
          {
            line: 2,
            badge: zh ? "② 传递静态根" : "2. Propagate Root",
            state: "info",
            detail: zh
              ? "无需手写 'a 标注：编译器自动推导 root(r) = root(local) = Frame(bad_escape)。"
              : "No 'a lifetime annotations needed: compiler derives root(r) = root(local) = Frame(bad_escape).",
          },
          {
            line: 3,
            badge: zh ? "③ 编译期拦截悬垂引用" : "3. Reject Dangling Escape",
            state: "err",
            detail: zh
              ? "编译错误：return r 试图将根为 Frame(bad_escape) 的引用返回到更外层作用域。在任何机器码执行前拦截，零运行时开销！"
              : "Compile Error: return r escapes Frame(bad_escape) which rewinds on return. Caught statically with zero runtime cost.",
          },
        ],
      },
      bce: {
        lines: [
          "checkfree fn sum_indexed(xs: const i64[:], idx: const (u32 in xs)[:]) -> i64 {",
          "    var acc: i64 = 0;",
          "    for i in 0..idx.len {",
          "        acc += xs[idx[i]];  // 0 bounds traps!",
          "    }",
          "    return acc;",
          "}",
        ],
        steps: [
          {
            line: 0,
            badge: zh ? "① 索引类型前置约束" : "1. Typed Index Fact",
            state: "info",
            detail: zh
              ? "类型 u32 in xs 在存入 idx 时已一次性校验 0 ≤ v < xs.len；读取时该事实直接进入证明上下文。"
              : "u32 in xs was checked once on insertion, providing the proven invariant 0 ≤ idx[i] < xs.len.",
          },
          {
            line: 2,
            badge: zh ? "② 循环区间不变量" : "2. Loop Range Invariant",
            state: "info",
            detail: zh
              ? "for i in 0..idx.len 静态证明 0 ≤ i < idx.len，消去 idx[i] 的越界检查。"
              : "for i in 0..idx.len proves 0 ≤ i < idx.len statically, eliminating the check on idx[i].",
          },
          {
            line: 3,
            badge: zh ? "③ checkfree 零检查通过" : "3. checkfree Verified (0 Traps)",
            state: "ok",
            detail: zh
              ? "双层间接访问 xs[idx[i]] 均被内置证明器消去越界分支，checkfree 合同通过，后端直接生成紧致汇编循环。"
              : "Both idx[i] and xs[idx[i]] are proved in-bounds; checkfree succeeds and emits a trap-free hot loop.",
          },
        ],
      },
    };

    var tab = "root";
    var stepIdx = 0;

    root.querySelectorAll("[data-safety-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        tab = btn.getAttribute("data-safety-tab");
        stepIdx = 0;
        root.querySelectorAll("[data-safety-tab]").forEach(function (b) {
          b.classList.toggle("is-active", b === btn);
        });
        render();
      });
    });

    function render() {
      var sc = SCENARIOS[tab];
      var cur = sc.steps[stepIdx];
      var codeHtml = sc.lines
        .map(function (ln, idx) {
          var cls = "k-bbb-sline" + (idx === cur.line ? " is-active is-" + cur.state : "");
          return '<div class="' + cls + '"><span class="k-bbb-lno">' + (idx + 1) + "</span><code>" + ln.replace(/&/g, "&amp;").replace(/</g, "&lt;") + "</code></div>";
        })
        .join("");

      var stepsHtml = sc.steps
        .map(function (st, idx) {
          var cls = "k-bbb-sstep" + (idx === stepIdx ? " is-active is-" + st.state : idx < stepIdx ? " is-done" : "");
          return '<button type="button" class="' + cls + '" data-st-i="' + idx + '"><strong>' + st.badge + "</strong><span>" + st.detail + "</span></button>";
        })
        .join("");

      stageEl.innerHTML =
        '<div class="k-bbb-safety-code">' + codeHtml + "</div>" +
        '<div class="k-bbb-safety-steps">' + stepsHtml + "</div>";

      stageEl.querySelectorAll("[data-st-i]").forEach(function (b) {
        b.addEventListener("click", function () {
          stepIdx = Number(b.getAttribute("data-st-i"));
          render();
        });
      });

      statusEl.textContent = (zh ? "步骤 " : "Step ") + (stepIdx + 1) + " / " + sc.steps.length;
    }

    btnPlay.addEventListener("click", function () {
      var sc = SCENARIOS[tab];
      stepIdx = (stepIdx + 1) % sc.steps.length;
      render();
    });
    btnReset.addEventListener("click", function () {
      stepIdx = 0;
      render();
    });

    render();
  }

  /* =========================================================================
   * SECTION 6: Interactive Benchmark Explorer
   * ========================================================================= */
  function initBenchmarks(root) {
    var zh = root.getAttribute("data-lang") === "zh";
    var readout = root.querySelector("[data-bench-readout]");

    root.querySelectorAll("[data-bench-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var t = btn.getAttribute("data-bench-tab");
        root.querySelectorAll("[data-bench-tab]").forEach(function (b) {
          b.classList.toggle("is-active", b === btn);
        });
        root.querySelectorAll("[data-bench-pane]").forEach(function (p) {
          p.classList.toggle("is-hidden", p.getAttribute("data-bench-pane") !== t);
        });
      });
    });

    root.querySelectorAll(".k-bbb-brow[data-bname]").forEach(function (row) {
      function show() {
        if (!readout) return;
        var name = row.getAttribute("data-bname");
        var val = row.getAttribute("data-bval");
        var mem = row.getAttribute("data-bmem");
        var desc = row.getAttribute("data-bdesc");
        readout.innerHTML =
          "<strong><code>" + name + "</code> · " + val + "</strong>" +
          (mem ? ' <span class="k-bbb-pill is-good">' + (zh ? "内存 " : "RAM ") + mem + "</span>" : "") +
          " — " + desc;
      }
      row.addEventListener("mouseenter", show);
      row.addEventListener("focus", show);
      row.addEventListener("click", show);
    });
  }

  function boot() {
    document.querySelectorAll("[data-bbb-stack]").forEach(initDataStack);
    document.querySelectorAll("[data-bbb-family]").forEach(initArrayFamily);
    document.querySelectorAll("[data-bbb-order]").forEach(initOrderPacker);
    document.querySelectorAll("[data-bbb-links]").forEach(initRelativeLinks);
    document.querySelectorAll("[data-bbb-enums]").forEach(initEnumBuilder);
    document.querySelectorAll("[data-bbb-safety]").forEach(initSafetyLab);
    document.querySelectorAll("[data-bbb-bench]").forEach(initBenchmarks);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();
