"""Native KUI-styled 'K, Byte by Byte' interactive memory layout guide (EN & ZH)."""
import html
import json


def _t(zh, en_s, zh_s):
    return zh_s if zh else en_s


def _bench_data(zh):
    vs_rust = [
        ("records", 2.02, 2.26, 3.98,
         _t(zh, "Build a log of N variant records and aggregate four times.",
            "构建含 N 条变体记录的日志，并聚合四次。")),
        ("words", 1.74, 1.30, 1.32,
         _t(zh, "Count word frequencies across N-word text.",
            "统计含 N 个单词文本的词频。")),
        ("respond", 1.35, 1.19, 1.00,
         _t(zh, "Build and render N JSON DTO responses with names and line items.",
            "构建并渲染 N 条 JSON 响应，每条均为含名称和明细列表的 DTO。")),
        ("graph", 1.32, 1.16, 1.00,
         _t(zh, "Build CSR adjacency list (V vertices, 8V edges) and run 4 BFS passes.",
            "为 V 个顶点和 8V 条边构建 CSR 邻接表，再从四个起点做 BFS。")),
        ("interp", 1.29, 1.41, 2.04,
         _t(zh, "Build an expression tree of given depth and evaluate eight times.",
            "构建指定深度的表达式树，求值八次。")),
        ("strlist", 1.22, 1.24, 1.04,
         _t(zh, "Split text into N owned words and scan four times.",
            "将文本拆分为 N 个持有所有权的单词，扫描四次。")),
        ("sexp", 1.16, 1.11, 2.43,
         _t(zh, "Parse N S-expressions into a tree and walk four times.",
            "生成 N 条 S 表达式，解析为树并遍历四次。")),
        ("bintrees", 1.16, 1.14, 0.99,
         _t(zh, "Repeatedly build, verify, and discard binary trees.",
            "按给定深度反复构建、校验并丢弃大量二叉树。")),
        ("blur", 1.12, 1.00, 1.00,
         _t(zh, "16 passes of 3x3 blur over a WxW 8-bit image.",
            "对 W×W 8 位图像执行 16 趟 3×3 模糊。")),
        ("lru", 1.09, 0.81, 1.03,
         _t(zh, "Skewed N lookups into an N/8-capacity LRU cache.",
            "容量为 N/8 的 LRU 缓存承受 N 次偏态查询。")),
        ("push", 1.08, 1.08, 1.00,
         _t(zh, "Push N records while retaining pointers to every 64th record.",
            "推入 N 条记录，同时保留指向每第 64 条记录的引用。")),
        ("tree", 1.03, 1.09, 1.00,
         _t(zh, "Build a full binary tree and sum eight times.",
            "构建指定深度的满二叉树，求和八次。")),
        ("particles", 1.03, 1.00, 1.00,
         _t(zh, "200 steps of f32 vector integration over N particles.",
            "对 N 个粒子执行 200 步 f32 向量数学积分。")),
        ("scene", 1.02, 0.82, 1.35,
         _t(zh, "Build a scene graph and recompute 16 frames of world transforms.",
            "构建场景图，执行动画并重算 16 帧的世界变换。")),
        ("sum", 0.98, 1.05, 1.00,
         _t(zh, "Control: build a flat i32 array and scan eight times.",
            "对照组：构建平坦的 i32 数组，然后扫描八次。")),
        ("calc", 0.89, 0.91, 1.00,
         _t(zh, "Generate, parse, and evaluate N small arithmetic expressions.",
            "生成、解析并求值 N 个小型算术表达式。")),
    ]
    bintrees = [
        (_t(zh, "K · local pool per tree", "K · 每棵树独立局部池"), 203.8, True),
        (_t(zh, "Rust · Vec arena + index", "Rust · Vec arena + 索引"), 235.4, False),
        (_t(zh, "C++ · vector arena + index", "C++ · vector arena + 索引"), 406.9, False),
        (_t(zh, "Rust · Box per node", "Rust · 逐节点 Box"), 3102.5, False),
        (_t(zh, "C++ · new / delete", "C++ · new / delete"), 3223.7, False),
    ]
    mechs = [
        {
            "title": _t(zh, "Growth is a pointer bump", "增长只是指针递增"),
            "bench": "push",
            "unit": "ms",
            "desc": _t(zh, "Push 64M records, retaining a reference to every 64th.",
                       "推入 6,400 万条记录，同时保留每第 64 条的引用。"),
            "bars": [
                (_t(zh, "K · typed refs", "K · 类型化引用"), 162.0, True),
                (_t(zh, "Rust · Vec reserved + idx", "Rust · Vec 预留 + 索引"), 174.3, False),
                (_t(zh, "C++ · vector + idx", "C++ · vector + 索引"), 499.1, False),
                (_t(zh, "C++ · deque + ptr", "C++ · deque + 指针"), 1863.5, False),
            ],
        },
        {
            "title": _t(zh, "Freeing is one write", "释放只需一次写入"),
            "bench": "tree",
            "unit": "ms",
            "desc": _t(zh, "Full binary tree depth 24, summed 8 times.",
                       "深度 24 的满二叉树，求和八次。"),
            "bars": [
                (_t(zh, "K · pool, 4 B links", "K · 内存池，4 B 链接"), 658.3, True),
                (_t(zh, "Rust · arena + idx", "Rust · arena + 索引"), 675.8, False),
                (_t(zh, "Rust · Box per node", "Rust · 逐节点 Box"), 2777.8, False),
                (_t(zh, "C++ · unique_ptr", "C++ · unique_ptr"), 2880.6, False),
            ],
        },
        {
            "title": _t(zh, "Records are one contiguous span", "记录是一整块连续内存"),
            "bench": "strlist",
            "unit": "ms",
            "desc": _t(zh, "8M owned words scanned four times.",
                       "800 万个持有所有权的单词，扫描四次。"),
            "bars": [
                (_t(zh, "K · inline strings", "K · 内联字符串"), 265.8, True),
                (_t(zh, "Rust · Vec<String>", "Rust · Vec<String>"), 777.9, False),
                (_t(zh, "C++ · vector<string>", "C++ · vector<string>"), 867.9, False),
            ],
        },
        {
            "title": _t(zh, "Constructed straight in place", "值直接在落脚处构造"),
            "bench": "respond",
            "unit": "ms",
            "desc": _t(zh, "Build and render 1.6M JSON DTO responses.",
                       "构建并渲染 160 万条 JSON 响应。"),
            "bars": [
                (_t(zh, "K · inline DTO", "K · 内联 DTO"), 491.0, True),
                (_t(zh, "Rust · streaming, no DTO", "Rust · 流式无 DTO"), 540.4, False),
                (_t(zh, "C++ · DTO + string", "C++ · DTO + string"), 832.7, False),
                (_t(zh, "Rust · DTO + String", "Rust · DTO + String"), 1338.1, False),
            ],
        },
        {
            "title": _t(zh, "Enums take only what they hold", "枚举只占各自实际内容的大小"),
            "bench": "interp",
            "unit": "ms",
            "desc": _t(zh, "Expression tree depth 24, evaluated 8 times.",
                       "深度 24 的表达式树，求值八次。"),
            "bars": [
                (_t(zh, "K · case dispatch", "K · case 分发"), 67.8, True),
                (_t(zh, "Rust · enum + arena", "Rust · enum + arena"), 87.5, False),
                (_t(zh, "C++ · variant + arena", "C++ · variant + arena"), 96.3, False),
                (_t(zh, "Rust · enum + Box", "Rust · enum + Box"), 454.2, False),
            ],
        },
        {
            "title": _t(zh, "1-, 2-, or 4-byte relative links", "1、2 或 4 字节相对链接"),
            "bench": "sexp",
            "unit": "MB",
            "desc": _t(zh, "Peak RAM parsing 300K S-expressions into a tree.",
                       "将 30 万条 S 表达式解析为树的峰值内存。"),
            "bars": [
                (_t(zh, "K · 4 B links", "K · 4 B 链接"), 376.2, True),
                (_t(zh, "Rust · arena + &str", "Rust · arena + &str"), 913.6, False),
                (_t(zh, "C++ · arena + string_view", "C++ · arena + string_view"), 968.5, False),
                (_t(zh, "C++ · unique_ptr + string", "C++ · unique_ptr + string"), 1895.6, False),
            ],
        },
    ]
    return vs_rust, bintrees, mechs


def render_byte_by_byte(zh=False):
    """Return native Markdown + embedded KUI-styled interactive labs for Pandoc."""
    vs_rust, bintrees, mechs = _bench_data(zh)
    title = _t(zh, "K, Byte by Byte", "图解内存字节布局（K, Byte by Byte）")
    lead = _t(
        zh,
        "A memory-safe systems language with **no heap allocator, no garbage collector, and no lifetime annotations**. "
        "Step through every byte below to see how K lays out data stacks, inline records, relative links, and variable-length enums directly in contiguous memory.",
        "一门**无堆分配器、无垃圾回收、无生命周期标注**的内存安全系统编程语言。"
        "下方每一节都配有交互式逐字节内存动画，直观演示 K 如何将数据栈、数组族、嵌套记录、相对引用与变长枚举直接排布在连续内存中。",
    )

    kpis = [
        ("3.54×",
         _t(zh, "Faster than idiomatic C++", "快于惯用 C++"),
         _t(zh, "Geo-mean across 16 benchmarks", "16 项基准几何平均")),
        ("1.26×",
         _t(zh, "Faster than tuned C++", "快于手工调优 C++"),
         _t(zh, "Even vs C++ arena + flat offsets", "即使对手已使用 arena 与平坦偏移")),
        ("1.19×",
         _t(zh, "Faster than fastest safe Rust", "快于最快 safe Rust"),
         _t(zh, "14 of 16 benchmarks ahead", "16 项基准中 14 项领先")),
        ("1.25×",
         _t(zh, "Lower peak memory", "更低峰值内存占用"),
         _t(zh, "Up to 3.98× smaller on variant logs", "变长记录日志最高节省 3.98×")),
    ]
    kpi_html = '<div class="k-bbb-kpis">\n' + "\n".join(
        f'  <div class="k-bbb-kpi"><div class="k-bbb-kpi-val">{v}</div>'
        f'<div class="k-bbb-kpi-label">{html.escape(l)}</div>'
        f'<div class="k-bbb-kpi-sub">{html.escape(s)}</div></div>'
        for v, l, s in kpis
    ) + "\n</div>"

    # Build static fallback rows for vs-rust table + JSON payload for JS animation
    vs_rows_html = []
    for name, c_spd, m_spd, mem, desc in vs_rust:
        is_k = c_spd >= 1.0
        # Map 0.7x..2.1x on 0..100% scale, baseline 1.0x at 22%
        base_pct = 22.0
        if is_k:
            w = min(74.0, (c_spd - 1.0) / 1.08 * 72.0)
            bar_style = f"left:{base_pct:.2f}%;width:{max(1.5, w):.2f}%"
            val_style = f"left:calc({base_pct + max(1.5, w):.2f}% + 6px)"
            cls = "is-k"
        else:
            w = min(20.0, (1.0 - c_spd) / 0.30 * 20.0)
            bar_style = f"left:{base_pct - w:.2f}%;width:{w:.2f}%"
            val_style = f"left:calc({base_pct:.2f}% + 6px)"
            cls = "is-other"
        vs_rows_html.append(
            f'<div class="k-bbb-brow" tabindex="0" data-bname="{name}" data-bval="{c_spd:.2f}×" '
            f'data-bmem="{mem:.2f}×" data-bdesc="{html.escape(desc)}">'
            f'<span class="k-bbb-blab">{name}</span>'
            f'<span class="k-bbb-btrack">'
            f'<span class="k-bbb-bbar {cls}" style="{bar_style}" data-target-w="{max(1.5, w):.2f}%"></span>'
            f'<span class="k-bbb-bval" style="{val_style}">{c_spd:.2f}×</span>'
            f'</span></div>'
        )
    vs_table_rows = "".join(
        f'<tr><td><code>{n}</code></td><td class="num">{c:.2f}×</td><td class="num">{m:.2f}×</td>'
        f'<td class="num">{mem:.2f}×</td><td>{html.escape(d)}</td></tr>'
        for n, c, m, mem, d in vs_rust
    )

    bt_max = max(v for _, v, _ in bintrees)
    bt_rows_html = []
    for label, ms, is_k in bintrees:
        w = ms / bt_max * 82.0
        cls = "is-k" if is_k else "is-other"
        bt_rows_html.append(
            f'<div class="k-bbb-brow" tabindex="0" data-bname="{html.escape(label)}" '
            f'data-bval="{ms:,.1f} ms" data-bdesc="{html.escape(label)}">'
            f'<span class="k-bbb-blab k-bbb-blab--wide">{html.escape(label)}</span>'
            f'<span class="k-bbb-btrack">'
            f'<span class="k-bbb-bbar {cls}" style="left:0;width:{w:.2f}%" data-target-w="{w:.2f}%"></span>'
            f'<span class="k-bbb-bval" style="left:calc({w:.2f}% + 6px)">{ms:,.0f} ms</span>'
            f'</span></div>'
        )

    mech_cards = []
    for m in mechs:
        mx = max(v for _, v, _ in m["bars"])
        rows = []
        for lbl, val, is_k in m["bars"]:
            w = val / mx * 76.0
            cls = "is-k" if is_k else "is-other"
            rows.append(
                f'<div class="k-bbb-brow k-bbb-brow--mini">'
                f'<span class="k-bbb-blab k-bbb-blab--med">{html.escape(lbl)}</span>'
                f'<span class="k-bbb-btrack">'
                f'<span class="k-bbb-bbar {cls}" style="left:0;width:{w:.2f}%"></span>'
                f'<span class="k-bbb-bval" style="left:calc({w:.2f}% + 6px)">{val:,.0f} {m["unit"]}</span>'
                f'</span></div>'
            )
        mech_cards.append(
            f'<div class="k-bbb-mcard">'
            f'<div class="k-bbb-mcard-head"><strong>{html.escape(m["title"])}</strong><code>{m["bench"]}</code></div>'
            f'<p class="k-bbb-mcard-desc">{html.escape(m["desc"])}</p>'
            f'<div class="k-bbb-bplot k-bbb-bplot--mini">{"".join(rows)}</div>'
            f'</div>'
        )

    # Interactive Stage 1: Live Data Stack
    s1_html = f"""
<div class="k-bbb-card" data-bbb-stack data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-bar">
    <div class="k-bbb-bar-left">
      <span class="k-bbb-badge">{_t(zh, 'LAB 01 · DATA STACK', '交互实验 01 · 数据栈')}</span>
      <span class="k-bbb-bar-title">{_t(zh, 'Bump-Pointer Growth & 1-Write Scope Rewind', '指针递增增长与作用域一次写入释放')}</span>
    </div>
    <div class="k-bbb-controls">
      <div class="k-bbb-seg" role="tablist" aria-label="{_t(zh, 'Memory model view', '内存模型切换')}">
        <button type="button" class="k-bbb-seg-btn is-active" data-stack-view="k">{_t(zh, 'K Data Stack', 'K 数据栈')}</button>
        <button type="button" class="k-bbb-seg-btn" data-stack-view="heap">{_t(zh, 'Rust / C++ Heap', 'Rust / C++ 堆对比')}</button>
      </div>
    </div>
  </div>

  <div class="k-bbb-stack-body">
    <div class="k-bbb-stack-visual" data-stack-pane="k">
      <div class="k-bbb-stack-stage">
        <div class="k-bbb-stack-col">
          <div class="k-bbb-vmem">
            <span>{_t(zh, 'Virtual address space reserved · untouched (0 B RAM)', '已预留虚拟地址空间 · 未触及（0 字节物理内存）')}</span>
          </div>
          <div class="k-bbb-sp-rail" data-sp-rail>
            <span class="k-bbb-sp-tag">sp = <b data-sp-addr>+0x00</b></span>
            <span class="k-bbb-sp-line"></span>
            <span class="k-bbb-sp-hint" data-sp-hint>{_t(zh, 'Next push writes here', '下次 push 直接写入此处')}</span>
          </div>
          <div class="k-bbb-stack-frames" data-stack-frames></div>
          <div class="k-bbb-mark-rail">
            <span class="k-bbb-mark-tag">saved_sp = +0x00</span>
            <span class="k-bbb-mark-line"></span>
            <span class="k-bbb-mark-hint">{_t(zh, 'Scope entry mark', '作用域入口标记')}</span>
          </div>
          <div class="k-bbb-older">{_t(zh, 'Older stack frames (untouched)', '外层作用域数据（纹丝不动）')}</div>
        </div>

        <div class="k-bbb-stack-inspector">
          <div class="k-bbb-code-mini">
            <div class="k-bbb-code-line" data-code-line="0"><span class="k-mc-kw">var</span> words: <span class="k-mc-ty">u8</span>[][&gt;..] = [];</div>
            <div class="k-bbb-code-line" data-code-line="1"><span class="k-mc-kw">for</span> i <span class="k-mc-kw">in</span> <span class="k-mc-num">5</span> &#123;</div>
            <div class="k-bbb-code-line" data-code-line="2">&nbsp;&nbsp;&nbsp;&nbsp;words.push(str(<span class="k-mc-str">"word"</span>, i));</div>
            <div class="k-bbb-code-line" data-code-line="3">&#125; <span class="k-mc-cm">// {_t(zh, 'scope exit -> sp = saved_sp', '离开作用域 -> sp = saved_sp')}</span></div>
          </div>

          <div class="k-bbb-metrics">
            <div class="k-bbb-metric"><span>{_t(zh, 'Physical RAM', '已提交物理字节')}</span><strong data-m-bytes>0 B</strong></div>
            <div class="k-bbb-metric"><span>{_t(zh, 'Heap Allocs', '堆分配次数')}</span><strong class="is-good" data-m-allocs>0</strong></div>
            <div class="k-bbb-metric"><span>{_t(zh, 'Data Copies', '搬迁拷贝次数')}</span><strong class="is-good" data-m-moves>0</strong></div>
            <div class="k-bbb-metric"><span>{_t(zh, 'Free Cost', '释放写入次数')}</span><strong data-m-frees>—</strong></div>
          </div>

          <div class="k-bbb-narration" data-stack-note></div>

          <div class="k-bbb-legend">
            <span><i class="k-bbb-dot is-hdr"></i>{_t(zh, '4 B length (LE u32)', '4 字节小端长度头')}</span>
            <span><i class="k-bbb-dot is-pay"></i>{_t(zh, 'Inline UTF-8 bytes', '内联 UTF-8 字符字节')}</span>
            <span><i class="k-bbb-dot is-sp"></i>{_t(zh, 'Active stack pointer', '当前栈顶指针 sp')}</span>
          </div>
        </div>
      </div>
    </div>

    <div class="k-bbb-stack-visual is-hidden" data-stack-pane="heap">
      <div class="k-bbb-heap-compare">
        <div class="k-bbb-heap-side">
          <div class="k-bbb-heap-head"><strong>K · <code>u8[][&gt;..]</code></strong><span class="k-bbb-pill is-good">{_t(zh, '45 B · 0 heap allocs · 1 write free', '45 B · 0 次堆分配 · 1 次写入释放')}</span></div>
          <div class="k-bbb-heap-contiguous">
            <span>[5|"word0"]</span><span>[5|"word1"]</span><span>[5|"word2"]</span><span>[5|"word3"]</span><span>[5|"word4"]</span>
          </div>
          <p class="k-bbb-heap-cap">{_t(zh, 'All 5 length prefixes and character buffers sit back-to-back in a single cache line. Zero pointers, zero destructors.', '全部 5 个长度头与字符字节首尾紧挨着落在同一条缓存行里，零指针跳转、零析构循环。')}</p>
        </div>
        <div class="k-bbb-heap-side">
          <div class="k-bbb-heap-head"><strong>Rust · <code>Vec&lt;String&gt;</code> / C++ · <code>vector&lt;string&gt;</code></strong><span class="k-bbb-pill is-warn">{_t(zh, '169+ B · 6 heap allocs · 6 frees', '169+ B · 6 次堆分配 · 6 次释放')}</span></div>
          <div class="k-bbb-heap-grid">
            <div class="k-bbb-heap-box">
              <div class="k-bbb-heap-box-t">{_t(zh, 'Stack: Vec header (24 B)', '栈上：Vec 头部 (24 B)')}</div>
              <code>ptr | len=5 | cap=8</code>
            </div>
            <div class="k-bbb-heap-arrow">→</div>
            <div class="k-bbb-heap-box">
              <div class="k-bbb-heap-box-t">{_t(zh, 'Heap #1: 5× String headers (120 B)', '堆块 #1：5 个 String 头 (120 B)')}</div>
              <div class="k-bbb-heap-sub"><span>ptr0|5|5</span><span>ptr1|5|5</span><span>ptr2|5|5</span><span>ptr3|5|5</span><span>ptr4|5|5</span></div>
            </div>
            <div class="k-bbb-heap-arrow">→</div>
            <div class="k-bbb-heap-box">
              <div class="k-bbb-heap-box-t">{_t(zh, 'Heap #2..#6: 5 scattered buffers', '堆块 #2..#6：5 处分散堆分配')}</div>
              <div class="k-bbb-heap-sub"><code>0x6010:"word0"</code><code>0x6050:"word1"</code><code>0x6090:"word2"</code><code>0x60d0:"word3"</code><code>0x6110:"word4"</code></div>
            </div>
          </div>
          <p class="k-bbb-heap-cap">{_t(zh, 'Each String carries a 24-byte triple (ptr, len, cap) plus its own heap allocation (or 24–32 B C++ SSO object). Freeing walks every element.', 'Rust 中每个 String 需 24 B 元数据并各自堆分配，共 6 次 malloc/free；C++ vector<string> 每个元素占 24–32 B 且逐一析构。')}</p>
        </div>
      </div>
    </div>
  </div>

  <div class="k-bbb-foot">
    <div class="k-bbb-btn-group">
      <button type="button" class="k-bbb-btn is-primary" data-stack-play>{_t(zh, '▶ Play', '▶ 自动演示')}</button>
      <button type="button" class="k-bbb-btn" data-stack-step>{_t(zh, '+ Push 1 word', '+ 单步 push')}</button>
      <button type="button" class="k-bbb-btn" data-stack-exit>{_t(zh, '↩ Exit Scope (1 write)', '↩ 离开作用域（1 次写入）')}</button>
      <button type="button" class="k-bbb-btn" data-stack-reset>{_t(zh, '↺ Reset', '↺ 重置')}</button>
    </div>
    <span class="k-bbb-status" data-stack-status>0 / 5</span>
  </div>
</div>
"""

    # Interactive Stage 2: 8-Type Array Family Explorer
    s2_html = f"""
<div class="k-bbb-card" data-bbb-family data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-bar">
    <div class="k-bbb-bar-left">
      <span class="k-bbb-badge">{_t(zh, 'LAB 02 · ARRAY FAMILY', '交互实验 02 · 数组家族')}</span>
      <span class="k-bbb-bar-title">{_t(zh, '8 Explicit Memory Representations — Click Any Type to Inspect', '8 种显式内存排布——点击切换并实时模拟 push / slice')}</span>
    </div>
  </div>
  <div class="k-bbb-fam-grid" data-fam-grid></div>
  <div class="k-bbb-fam-stage">
    <div class="k-bbb-fam-meta">
      <div>
        <code class="k-bbb-fam-sig" data-fam-sig>u32[&gt;..]</code>
        <span class="k-bbb-fam-role" data-fam-role></span>
      </div>
      <div class="k-bbb-fam-eq" data-fam-eq></div>
    </div>
    <div class="k-bbb-fam-pin" data-fam-pin hidden>
      <span class="k-bbb-pin-dot"></span>
      <span data-fam-pin-text></span>
    </div>
    <div class="k-bbb-strip-scroll">
      <div class="k-bbb-strip" data-fam-strip></div>
    </div>
    <p class="k-bbb-fam-desc" data-fam-desc></p>
  </div>
  <div class="k-bbb-foot">
    <div class="k-bbb-btn-group">
      <button type="button" class="k-bbb-btn is-primary" data-fam-push>{_t(zh, '+ push(next)', '+ 推入元素 push()')}</button>
      <button type="button" class="k-bbb-btn" data-fam-pop>{_t(zh, '− pop()', '− 弹出元素 pop()')}</button>
      <button type="button" class="k-bbb-btn" data-fam-slice>{_t(zh, '✂ toggle slice [1..3]', '✂ 演示零拷贝切片 [1..3]')}</button>
      <button type="button" class="k-bbb-btn" data-fam-reset>{_t(zh, '↺ Reset', '↺ 重置')}</button>
    </div>
    <span class="k-bbb-status" data-fam-status></span>
  </div>
</div>
"""

    # Interactive Stage 3: Nested Struct Order 29 B vs Rust 153 B vs C++ 160 B
    s3_html = f"""
<div class="k-bbb-card" data-bbb-order data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-bar">
    <div class="k-bbb-bar-left">
      <span class="k-bbb-badge">{_t(zh, 'LAB 03 · INLINE RECORD', '交互实验 03 · 零指针内联记录')}</span>
      <span class="k-bbb-bar-title">{_t(zh, 'Packing Order Byte-by-Byte: 29 B Contiguous vs 153 B Heap', '逐字节打包 Order：29 字节连续内存 vs 153 字节分散堆块')}</span>
    </div>
    <div class="k-bbb-controls">
      <div class="k-bbb-seg" role="tablist">
        <button type="button" class="k-bbb-seg-btn is-active" data-order-view="pack">{_t(zh, 'Byte Packer', '逐字节打包')}</button>
        <button type="button" class="k-bbb-seg-btn" data-order-view="topo">{_t(zh, 'Cache & Heap Map', '缓存行与堆碎片对比')}</button>
      </div>
    </div>
  </div>

  <div class="k-bbb-order-body" data-order-pane="pack">
    <div class="k-bbb-order-fields" data-order-fields></div>
    <div class="k-bbb-order-tape-wrap">
      <div class="k-bbb-order-tape-head">
        <span>{_t(zh, 'Actual K compiler byte output (offsets +0x00 .. +0x1C)', 'K 编译器实际输出的 29 字节连续内存（偏移 +0x00 .. +0x1C）')}</span>
        <strong data-order-total>29 / 29 B</strong>
      </div>
      <div class="k-bbb-order-tape" data-order-tape></div>
      <div class="k-bbb-cacheline">
        <div class="k-bbb-cacheline-fill" data-order-cl-fill style="width:45.3%"></div>
        <span>{_t(zh, '29 B = 45.3% of a single 64 B L1 cache line (0 pointer chases)', '29 B 仅占单条 64 字节 L1 缓存行的 45.3%（0 次指针追踪）')}</span>
      </div>
    </div>
    <div class="k-bbb-bitbox" data-order-bitbox></div>
  </div>

  <div class="k-bbb-order-body is-hidden" data-order-pane="topo">
    <div class="k-bbb-topo-grid">
      <div class="k-bbb-topo-row">
        <div class="k-bbb-topo-head"><strong>K · <code>Order</code></strong><span class="k-bbb-pill is-good">29 B · {_t(zh, '1 contiguous span · 0 allocs', '1 块连续内存 · 0 次堆分配')}</span></div>
        <div class="k-bbb-topo-bar"><span class="k-bbb-topo-fill is-k" style="width:18.1%">29 B</span></div>
        <p class="k-bbb-heap-cap">{_t(zh, 'Strings and item array live directly inside the record. Passing or saving Order is literally copying 29 contiguous bytes.', '字符串与子数组全部内联嵌套，传递或持久化 Order 只需直接拷贝连续 29 字节。')}</p>
      </div>
      <div class="k-bbb-topo-row">
        <div class="k-bbb-topo-head"><strong>Rust · <code>Order &#123; String, Vec&lt;Line&gt; &#125;</code></strong><span class="k-bbb-pill is-warn">153 B · {_t(zh, '4 heap allocs · 4 pointers', '4 次堆分配 · 4 条指针跳转')}</span></div>
        <div class="k-bbb-topo-bar"><span class="k-bbb-topo-fill is-other" style="width:95.6%">153 B</span></div>
        <div class="k-bbb-topo-blocks">
          <span>Order 56 B</span><i>→</i><span>"alice" 5 B</span><i>+</i><span>Vec buf 80 B</span><i>→</i><span>"SKU-441" 7 B</span><i>+</i><span>"SKU-7" 5 B</span>
        </div>
      </div>
      <div class="k-bbb-topo-row">
        <div class="k-bbb-topo-head"><strong>C++ · <code>Order &#123; string, vector&lt;Line&gt; &#125;</code></strong><span class="k-bbb-pill is-warn">160 B · {_t(zh, 'SSO + vector heap buf', 'SSO 冗余槽 + vector 堆缓冲')}</span></div>
        <div class="k-bbb-topo-bar"><span class="k-bbb-topo-fill is-other" style="width:100%">160 B</span></div>
        <p class="k-bbb-heap-cap">{_t(zh, 'Every std::string reserves 24–32 B even for a 5-byte SKU, plus 8-byte alignment padding on i64 fields.', '即使只有 5 字节的 SKU，每个 std::string 也要预留 24–32 B 对象头，叠加 8 字节对齐填充。')}</p>
      </div>
    </div>
  </div>

  <div class="k-bbb-foot">
    <div class="k-bbb-btn-group">
      <button type="button" class="k-bbb-btn is-primary" data-order-play>{_t(zh, '▶ Animate Pack', '▶ 播放逐字段打包')}</button>
      <button type="button" class="k-bbb-btn" data-order-step>{_t(zh, '+ Next Field', '+ 下一字段')}</button>
      <button type="button" class="k-bbb-btn" data-order-all>{_t(zh, 'Show All 29 B', '展开全部 29 B')}</button>
      <button type="button" class="k-bbb-btn" data-order-reset>{_t(zh, '↺ Reset', '↺ 清空重演')}</button>
    </div>
    <span class="k-bbb-status" data-order-status>9 / 9</span>
  </div>
</div>
"""

    # Interactive Stage 4A: 12 B Compact Relative Links
    s4a_html = f"""
<div class="k-bbb-card" data-bbb-links data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-bar">
    <div class="k-bbb-bar-left">
      <span class="k-bbb-badge">{_t(zh, 'LAB 04 · RELATIVE LINKS', '交互实验 04 · 紧凑相对链接')}</span>
      <span class="k-bbb-bar-title">{_t(zh, '12 B Pool Nodes vs 24 B Raw Pointer Nodes + Zero-Copy to_bytes()', '12 字节相对偏移树节点 vs 24 字节指针节点，直接 memcpy 落盘')}</span>
    </div>
    <div class="k-bbb-controls">
      <div class="k-bbb-seg" role="tablist">
        <button type="button" class="k-bbb-seg-btn is-active" data-links-mode="k">K · 12 B/node</button>
        <button type="button" class="k-bbb-seg-btn" data-links-mode="ptr">C++ / Rust · 24 B/node</button>
      </div>
    </div>
  </div>

  <div class="k-bbb-links-body">
    <svg class="k-bbb-links-arcs" data-links-svg viewBox="0 0 720 64" preserveAspectRatio="none" aria-hidden="true"></svg>
    <div class="k-bbb-links-pool" data-links-pool></div>
    <div class="k-bbb-links-info" data-links-info></div>
  </div>

  <div class="k-bbb-foot">
    <div class="k-bbb-btn-group">
      <button type="button" class="k-bbb-btn is-primary" data-links-walk>{_t(zh, '▶ Walk Tree (BFS)', '▶ 动画遍历相对偏移')}</button>
      <button type="button" class="k-bbb-btn" data-links-save>{_t(zh, '💾 Simulate to_bytes()', '💾 演示 to_bytes() 零拷贝保存')}</button>
      <button type="button" class="k-bbb-btn" data-links-reset>{_t(zh, '↺ Reset', '↺ 重置')}</button>
    </div>
    <span class="k-bbb-status" data-links-status>48 B total · 0 pointers</span>
  </div>
</div>
"""

    # Interactive Stage 4B: Variable-Length Enum Shape.. Builder
    s4b_html = f"""
<div class="k-bbb-card" data-bbb-enums data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-bar">
    <div class="k-bbb-bar-left">
      <span class="k-bbb-badge">{_t(zh, 'LAB 05 · VARIABLE ENUMS', '交互实验 05 · 变长枚举排布')}</span>
      <span class="k-bbb-bar-title">{_t(zh, 'Shape (Fixed 17 B) vs Shape.. (Exact Payload) vs C++/Rust (24 B)', '定长 Shape (17 B/项) vs 变长 Shape.. (按需占位) vs C++/Rust (24 B/项)')}</span>
    </div>
  </div>

  <div class="k-bbb-enum-body">
    <div class="k-bbb-enum-row">
      <div class="k-bbb-enum-head">
        <div><strong>{_t(zh, 'Fixed Mode', '定长模式')}</strong> <code>Shape</code> <span>{_t(zh, 'Every slot pays for the largest variant (17 B)', '每个槽位按最大变体 Rect 补齐（17 B）')}</span></div>
        <em data-enum-fixed-tot>51 B</em>
      </div>
      <div class="k-bbb-enum-track" data-enum-fixed></div>
    </div>

    <div class="k-bbb-enum-row">
      <div class="k-bbb-enum-head">
        <div><strong>{_t(zh, 'Variable Mode', '变长模式')}</strong> <code>Shape..</code> <span>{_t(zh, 'Tag (1 B) + exact payload bytes only', '仅占 1 B 标签 + 实际载荷字节，零填充浪费')}</span></div>
        <em class="is-good" data-enum-var-tot>27 B</em>
      </div>
      <div class="k-bbb-enum-track" data-enum-var></div>
    </div>

    <div class="k-bbb-enum-summary" data-enum-summary></div>

    <div class="k-bbb-legend">
      <span><i class="k-bbb-dot is-hdr"></i>{_t(zh, '1 B tag', '1 B 变体标签')}</span>
      <span><i class="k-bbb-dot is-pay"></i>{_t(zh, 'Payload bytes', '有效载荷字节')}</span>
      <span><i class="k-bbb-dot is-pad"></i>{_t(zh, 'Wasted padding', '浪费的对齐/定长填充')}</span>
    </div>
  </div>

  <div class="k-bbb-foot">
    <div class="k-bbb-btn-group">
      <button type="button" class="k-bbb-btn is-primary" data-enum-add="Circle">+ Circle (9 B)</button>
      <button type="button" class="k-bbb-btn" data-enum-add="Rect">+ Rect (17 B)</button>
      <button type="button" class="k-bbb-btn" data-enum-add="Dot">+ Dot (1 B)</button>
      <button type="button" class="k-bbb-btn" data-enum-demo>{_t(zh, '▶ Demo Sequence', '▶ 自动演示')}</button>
      <button type="button" class="k-bbb-btn" data-enum-reset>{_t(zh, '↺ Reset', '↺ 重置')}</button>
    </div>
    <span class="k-bbb-status" data-enum-status></span>
  </div>
</div>
"""

    # Interactive Stage 5: Compile-Time Safety Trace
    s5_html = f"""
<div class="k-bbb-card" data-bbb-safety data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-bar">
    <div class="k-bbb-bar-left">
      <span class="k-bbb-badge">{_t(zh, 'LAB 06 · STATIC SAFETY', '交互实验 06 · 静态根与零检查证明')}</span>
      <span class="k-bbb-bar-title">{_t(zh, 'How K Proves Memory & Bounds Safety Without Lifetime Syntax', '无生命周期标注如何拦截悬垂引用，并由编译器证明消去越界检查')}</span>
    </div>
    <div class="k-bbb-controls">
      <div class="k-bbb-seg" role="tablist">
        <button type="button" class="k-bbb-seg-btn is-active" data-safety-tab="root">{_t(zh, 'Static Root Check', '静态根悬垂拦截')}</button>
        <button type="button" class="k-bbb-seg-btn" data-safety-tab="bce">{_t(zh, 'checkfree Proof', 'checkfree 零越界证明')}</button>
      </div>
    </div>
  </div>
  <div class="k-bbb-safety-stage" data-safety-stage></div>
  <div class="k-bbb-foot">
    <div class="k-bbb-btn-group">
      <button type="button" class="k-bbb-btn is-primary" data-safety-play>{_t(zh, '▶ Step Compiler Analysis', '▶ 逐步演示编译器推导')}</button>
      <button type="button" class="k-bbb-btn" data-safety-reset>{_t(zh, '↺ Reset', '↺ 重置')}</button>
    </div>
    <span class="k-bbb-status" data-safety-status></span>
  </div>
</div>
"""

    # Section 6: Benchmarks
    s6_html = f"""
<div class="k-bbb-card" data-bbb-bench data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-bar">
    <div class="k-bbb-bar-left">
      <span class="k-bbb-badge">{_t(zh, 'BENCHMARKS · 16 PROGRAMS', '实测基准 · 16 项完整程序')}</span>
      <span class="k-bbb-bar-title">{_t(zh, 'End-to-End Runtime & Peak RAM vs C++ and Safe Rust', '与 C++ 及最快 Safe Rust 的端到端运行耗时与内存实测')}</span>
    </div>
    <div class="k-bbb-controls">
      <div class="k-bbb-seg" role="tablist">
        <button type="button" class="k-bbb-seg-btn is-active" data-bench-tab="rust">{_t(zh, 'vs Safe Rust (16)', '16 项 vs Safe Rust')}</button>
        <button type="button" class="k-bbb-seg-btn" data-bench-tab="bintrees">{_t(zh, 'Binary Trees', '二叉树释放对比')}</button>
        <button type="button" class="k-bbb-seg-btn" data-bench-tab="mechs">{_t(zh, '6 Speed Mechanisms', '6 大速度机制')}</button>
      </div>
    </div>
  </div>

  <div class="k-bbb-bench-pane" data-bench-pane="rust">
    <div class="k-bbb-bench-readout" data-bench-readout>{_t(zh, 'Hover or focus any benchmark bar to inspect exact speedup, RAM savings, and workload description.', '悬停或点击任意柱状条，查看对应基准的精确提速倍率、内存优势与负载说明。')}</div>
    <div class="k-bbb-blegend">
      <span><i class="k-bbb-dot is-k"></i>{_t(zh, 'K faster (> 1.0×)', 'K 更快（> 1.0×）')}</span>
      <span><i class="k-bbb-dot is-other"></i>{_t(zh, 'Rust faster (< 1.0×)', 'Rust 更快（< 1.0×）')}</span>
      <span class="k-bbb-blegend-note">{_t(zh, 'Baseline 1.0× = fastest safe Rust (clang build)', '基准线 1.0× = 最快 safe Rust（clang 构建）')}</span>
    </div>
    <div class="k-bbb-bplot k-bbb-bplot--rust">
      <div class="k-bbb-bgrid" aria-hidden="true">
        <span class="is-base" style="left:22%"></span>
        <span style="left:55.3%"></span>
        <span style="left:88.6%"></span>
      </div>
      {"".join(vs_rows_html)}
    </div>
    <div class="k-bbb-baxis" aria-hidden="true">
      <span></span>
      <span class="k-bbb-bticks"><span style="left:22%">1.0×</span><span style="left:55.3%">1.5×</span><span style="left:88.6%">2.0×</span></span>
    </div>
    <details class="k-bbb-details">
      <summary>{_t(zh, 'View full 16-benchmark table', '以表格形式查看 16 项基准完整数据')}</summary>
      <div class="k-bbb-table-wrap">
        <table>
          <thead><tr>
            <th>{_t(zh, 'Benchmark', '基准项目')}</th>
            <th>{_t(zh, 'vs Rust (clang)', '相对 Rust (clang)')}</th>
            <th>{_t(zh, 'vs Rust (MSVC)', '相对 Rust (MSVC)')}</th>
            <th>{_t(zh, 'RAM Ratio', '内存优势')}</th>
            <th>{_t(zh, 'Workload', '测试内容')}</th>
          </tr></thead>
          <tbody>{vs_table_rows}</tbody>
        </table>
      </div>
    </details>
  </div>

  <div class="k-bbb-bench-pane is-hidden" data-bench-pane="bintrees">
    <p class="k-bbb-bench-lead">{_t(zh, 'Depth-19 binary trees (ms, lower is better). Each K tree lives in a local pool freed by a single pointer reset; Box and new/delete must visit every node.', '深度 19 二叉树构建与释放耗时（毫秒，越低越好）。K 的每棵树住在局部内存池中，退出时只需一次栈顶写回即可整棵释放；Box 与 new/delete 必须逐节点释放。')}</p>
    <div class="k-bbb-bplot">
      {"".join(bt_rows_html)}
    </div>
  </div>

  <div class="k-bbb-bench-pane is-hidden" data-bench-pane="mechs">
    <div class="k-bbb-mgrid">
      {"".join(mech_cards)}
    </div>
  </div>
</div>
"""

    # Trade-offs cards (accurate, clean, zero third-party/unofficial fluff)
    tradeoffs = [
        (_t(zh, "You choose where data lives", "由你决定数据住在哪里"),
         _t(zh, "Values live in the scope that constructs them. When lifetimes do not nest (graphs, caches, object tables), place them in a reusable pool (`reusable var pool`).",
            "通常谁构建值，就由谁拥有它；当对象生命周期不呈严格嵌套关系（如图、缓存、对象表）时，改用可复用内存池 `reusable var pool`。")),
        (_t(zh, "Pass storage into recursion", "递归将存储作为参数传入"),
         _t(zh, "A recursive function cannot keep a growable value alive across its own frames, so pass the owning array or pool in by reference (`&`).",
            "递归函数无法跨递归层保留正在增长的栈顶值，因此把目标数组或内存池按可变引用（`&`）传入即可原地写入。")),
        (_t(zh, "Variable elements iterate sequentially", "变长元素按顺序遍历"),
         _t(zh, "Variable-length arrays (`Shape..[>..]`, `u8[][>..]`) pack elements back-to-back without stride padding, so iterate sequentially or keep a compact offset index alongside.",
            "变长数组将不同大小的变体首尾紧挨着存储，天然面向缓存友好的顺序扫描；若需随机访问，在旁边维护一张 4 字节偏移索引表即可。")),
        (_t(zh, "Compile-time functions & whole-program compilation", "编译期函数与全程序优化"),
         _t(zh, "Function values exist only at compile time—every higher-order call compiles to a direct loop, and polymorphism dispatches through compact enum tags.",
            "函数值仅存在于编译期，高阶回调直接展开为无间接调用的平坦循环；运行时多态通过紧凑枚举标签与跳转表完成。")),
        (_t(zh, "Reusable pools & typed handles", "可复用池与类型化句柄"),
         _t(zh, "Freeing a pool slot places it on an internal free list. A stale slot index can only ever read another valid value of the exact same type—never uninitialized or freed memory.",
            "归还内存池槽位后，陈旧句柄最多读到同一类型的另一个有效值，绝不会发生释放后使用（UAF）或类型混淆；需要时可叠加代数计数。")),
        (_t(zh, "Native zero-dependency verification", "原生零依赖数学形式化验证"),
         _t(zh, "Combined with `requires` / `ensures` / `checkfree` and K's built-in pure-K SMT prover (`k verify`), layout invariants and bounds safety are proved ahead of time with zero external solver installs.",
            "结合 `requires` / `ensures` / `checkfree` 与纯 K 自研内置证明器（`k verify`），无需安装任何外部软件即可静态证明边界安全与核心不变量。")),
    ]
    tradeoffs_html = '<div class="k-bbb-tradeoffs">\n' + "\n".join(
        f'  <div class="k-bbb-tradeoff"><h4>{html.escape(h)}</h4><p>{d}</p></div>'
        for h, d in tradeoffs
    ) + "\n</div>"

    # Compose native Markdown document with real H2 headings for Pandoc --toc
    if zh:
        return f"""# {title}

{lead}

{kpi_html}

## 1. 数据栈：增长即指针递增，释放只需一次写入

在 K 语言中，每个可增长的值都位于少数几个**数据栈（Data Stack）**之一中，数据栈的数量在编译期即可确定。每个数据栈同一时刻最多只有一个处于增长中的值，且始终位于栈顶——因此追加元素只需把栈顶指针 `sp` 向前推进，无需容量检查，也不会搬迁任何已有数据；离开作用域时，只需一次指针回退写入即可释放整个作用域构建的全部结构。

{s1_html}

## 2. 八种数组族：按需选择精确的内存排布

大多数语言把动态序列折叠成单一的堆分配向量，而 K 把“长度是否固定、是否可增长、是否内联、是否只借用视图”直接写进类型语法。点击下方任意一种数组形态，观察它的精确字节排布与 `push` / `slice` 行为。

{s2_html}

## 3. 嵌套记录：零指针内联打包（29 B vs 153 B）

结构体中的变长字符串、子数组与子记录全部**直接内联**在同一块连续内存中，不插入指针，也不做额外堆分配。以实际订单 `Order` 为例：K 编译器将其打包为紧密的 **29 字节**，不到单条 64 字节 L1 缓存行的一半；而等价的 Rust 与 C++ 结构体分别占用 **153 字节（4 次堆分配）** 与 **160 字节**。

```klang
struct Line  {{ sku: u8[varint], qty: varint, cents: varint }}
struct Order {{ id: varint, customer: u8[varint], items: Line[varint] }}
```

{s3_html}

## 4. 紧凑相对链接与变长枚举

树、图和抽象语法树不需要 8 字节裸指针，也不需要为每个小变体浪费对齐填充。K 用 **1、2 或 4 字节相对偏移**替代裸指针，并允许变长枚举 `Shape..` 按每个变体的真实载荷大小首尾紧凑排布。

### 4.1 相对偏移树节点（12 B vs 24 B）与零拷贝落盘

每个 `Node` 仅占 **12 字节**（`key 4 B + left 4 B + right 4 B`），其中 `0` 表示空链接。因为偏移量相对于所在内存池无关基址，整棵树调用 `to_bytes()` 持久化就是一次原始字节拷贝，加载时由 `from_bytes()` 逐条校验标签、长度与偏移边界。

{s4a_html}

### 4.2 变长枚举 `Shape..`：每个变体只付自己的字节

在普通定长模式 `Shape` 中，数组每个槽位都按最大变体 `Rect`（17 B）对齐；开启变长模式 `Shape..` 后，`Circle` 仅占 9 B、`Rect` 占 17 B、`Dot` 仅占 1 B——三个元素合计 **27 B**（对比定长 51 B、C++/Rust `variant`/`enum` 72 B）。

```klang
enum Shape {{ Circle {{ r: f64 }}, Rect {{ w: f64, h: f64 }}, Dot }}
```

{s4b_html}

## 5. 编译期内存安全：静态根分析与 `checkfree` 证明

K 既没有垃圾回收，也不要求开发者手写生命周期参数 `'a`。编译器通过全程序静态根（Static Root）跟踪每一个引用所属的栈帧，在编译期拦截任何可能悬垂的引用；同时借助索引类型（`u32 in arr`）与 `checkfree` 静态证明，将热循环内的越界检查直接消去为零开销。

{s5_html}

## 6. 实测性能与内存基准

仓库基准套件（[`bench/results.md`](bench/results.html)）包含 16 个完整程序，均分别用 K、C++ 与 Rust 实现并校验输出完全一致，计时覆盖从输入构造到清理退出的完整流程。

{s6_html}

## 7. 设计权衡与适用心智模型

把内存布局设为默认透明、可控，也意味着语言会明确要求你遵循几条清晰规则——每条规则都对应确定的性能与安全回报：

{tradeoffs_html}

## 8. 延伸阅读

- [10 分钟快速上手](quickstart.html)：安装 K 工具链，编译并运行第一个程序。
- [零基础入门教程](tutorial.html)：结合内置交互式 Playground 与侧边机器码/形式化证明面板循序渐进掌握 K。
- [C++ 与 Rust 迁移指南](cpp_rust_guide.html)：将熟悉的 `Vec`、`String`、`Box`、RAII 与借用模式一一对应到惯用 K。
- [完整基准报告](bench/results.html)：查看 16 项程序的硬件环境、编译器参数与全部原始数据。
"""
    else:
        return f"""# {title}

{lead}

{kpi_html}

## 1. Data Stacks: Bump-Pointer Growth & 1-Write Scope Rewind

Every growable value in K lives on one of a small, compile-time-known number of **data stacks**. At most one value grows on a stack at a time, and it always sits at the top—so pushing simply advances `sp` with zero capacity checks and zero relocation of existing bytes. Leaving a scope frees everything constructed inside it in a single pointer write.

{s1_html}

## 2. The 8-Type Array Family: Explicit Memory Representations

Rather than collapsing every dynamic sequence onto one heap-allocated vector, K expresses fixed size, growth, varint length encoding, and non-owning views directly in the type. Select any array form below to inspect its exact bytes and simulate `push` / `slice` live.

{s2_html}

## 3. Inline Nested Records: 29 B Contiguous vs 153 B Heap

Variable-length strings, sub-arrays, and nested structs live **directly inline** inside their parent record—with no interior pointers and no per-field heap allocations. For a real `Order` record, K packs the entire value into **29 contiguous bytes** (less than half of one 64-byte L1 cache line), compared to **153 bytes across 4 heap allocations** in Rust and **160 bytes** in C++.

```klang
struct Line  {{ sku: u8[varint], qty: varint, cents: varint }}
struct Order {{ id: varint, customer: u8[varint], items: Line[varint] }}
```

{s3_html}

## 4. Compact Relative Links & Variable-Length Enums

Trees, graphs, and ASTs do not need 8-byte raw pointers or wasted alignment padding on small enum variants. K replaces pointers with **1-, 2-, or 4-byte relative offsets** and lets variable-length enums (`Shape..`) pack each variant to its exact tag + payload size.

### 4.1 Relative-Offset Tree Nodes (12 B vs 24 B) & Zero-Copy Persistence

Each `Node` occupies exactly **12 bytes** (`key 4 B + left 4 B + right 4 B`), with `0` denoting null. Because relative offsets are position-independent, `to_bytes()` persists the entire structure as raw bytes, and `from_bytes()` validates every tag, length, and link on load.

{s4a_html}

### 4.2 Variable-Length Enum `Shape..`: Pay Only for Each Variant's Payload

In fixed mode (`Shape`), every element reserves space for the largest variant (`Rect`, 17 B). In variable-length mode (`Shape..`), `Circle` takes 9 B, `Rect` takes 17 B, and `Dot` takes just 1 B—**27 B total** vs 51 B fixed and 72 B for C++ `std::variant` / Rust `enum`.

```klang
enum Shape {{ Circle {{ r: f64 }}, Rect {{ w: f64, h: f64 }}, Dot }}
```

{s4b_html}

## 5. Compile-Time Safety: Static Roots & `checkfree` Proofs

K achieves memory safety with neither garbage collection nor lifetime annotations. Whole-program static root analysis tracks which stack frame owns every reference and rejects dangling escapes at compile time; typed indices (`u32 in arr`) and `checkfree` prove bounds safety statically so hot loops compile with zero bounds traps.

{s5_html}

## 6. Real-World Speed & Memory Benchmarks

The repository benchmark suite ([`bench/results.md`](../bench/results.html)) measures 16 complete programs implemented in K, C++, and safe Rust with output-verified parity, timed end-to-end from input generation through cleanup.

{s6_html}

## 7. Trade-Offs & Mental Model

Making memory layout transparent and contiguous by default comes with a small set of clear rules—each trading away hidden runtime machinery for deterministic speed and safety:

{tradeoffs_html}

## 8. Further Reading

- [Tutorial](tutorial.html): Step-by-step introduction with live runnable K examples and the ARM64 Machine Code & Formal Proof drawer.
- [C++ & Rust Migration Guide](K%20for%20C++%20and%20Rust%20Programmers%20Translating%20Common%20Patterns.html): Side-by-side translations of `Vec`, `String`, `Box`, RAII, and borrow patterns into idiomatic K.
- [Language Reference](reference.html): Complete rules for array forms, relative references, and contracts.
- [Full Benchmark Results](../bench/results.html): Hardware specs, compiler flags, and raw timings for all 16 programs.
"""
