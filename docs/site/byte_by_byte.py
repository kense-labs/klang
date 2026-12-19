"""Native KUI-styled 'K, Byte by Byte' editorial guide with live byte animations (EN & ZH)."""
import html


def _t(zh, en_s, zh_s):
    return zh_s if zh else en_s


def _vs(rows):
    """Render a restrained KUI-styled C / C++ / Rust comparison list."""
    items = "".join(
        f'<div><dt>{html.escape(k)}</dt><dd>{v}</dd></div>'
        for k, v in rows
    )
    return f'<dl class="k-bbb-vs">{items}</dl>'


def _mini_chart(caption_html, bars, unit):
    mx = max(v for _, v, _ in bars)
    rows = []
    for label, val, is_k in bars:
        w = val / mx * 76.0
        cls = "is-k" if is_k else "is-other"
        fmt_v = f"{val:,.0f} {unit}" if val >= 100 else f"{val:,.1f} {unit}"
        rows.append(
            f'<div class="k-bbb-brow k-bbb-brow--mini" tabindex="0" '
            f'data-bname="{html.escape(label)}" data-bval="{fmt_v}">'
            f'<span class="k-bbb-blab">{html.escape(label)}</span>'
            f'<span class="k-bbb-btrack">'
            f'<span class="k-bbb-bbar {cls}" style="left:0;width:{w:.2f}%"></span>'
            f'<span class="k-bbb-bval" style="left:calc({w:.2f}% + 6px)">{fmt_v}</span>'
            f'</span></div>'
        )
    return (
        f'<figure class="k-bbb-minichart">'
        f'<figcaption>{caption_html}</figcaption>'
        f'<div class="k-bbb-bplot k-bbb-bplot--mini">{"".join(rows)}</div>'
        f'</figure>'
    )


def _bar_chart(chart_id, title, sub, rows_spec, ticks, note="", table_headers=None, table_rows=None, unit="", wide_label=False):
    mx = max(v for _, v, _, _ in rows_spec)
    # Use nice axis ceiling if ticks specify one
    axis_max = ticks[-1][0] if ticks else mx
    scale = max(mx, axis_max)
    grid_spans = "".join(
        f'<span style="left:{(tv / scale * 86.0):.2f}%"></span>'
        for tv, _ in ticks
    )
    tick_spans = "".join(
        f'<span style="left:{(tv / scale * 86.0):.2f}%">{html.escape(tl)}</span>'
        for tv, tl in ticks
    )
    row_divs = []
    for label, val, is_k, tip in rows_spec:
        w = val / scale * 86.0
        cls = "is-k" if is_k else "is-other"
        val_txt = f"{val:,.0f}{unit}"
        row_divs.append(
            f'<div class="k-bbb-brow{" is-wide" if wide_label else ""}" tabindex="0" '
            f'data-bname="{html.escape(label)}" data-bval="{val_txt}" data-bdesc="{html.escape(tip)}">'
            f'<span class="k-bbb-blab">{html.escape(label)}</span>'
            f'<span class="k-bbb-btrack">'
            f'<span class="k-bbb-bbar {cls}" style="left:0;width:{w:.2f}%"></span>'
            f'<span class="k-bbb-bval" style="left:calc({w:.2f}% + 6px)">{val_txt}</span>'
            f'</span></div>'
        )
    table_html = ""
    if table_headers and table_rows:
        th = "".join(f"<th>{html.escape(h)}</th>" for h in table_headers)
        tb = "".join(
            "<tr>" + "".join(
                f'<td class="{"num" if i > 0 else ""}">{html.escape(str(c))}</td>'
                for i, c in enumerate(r)
            ) + "</tr>"
            for r in table_rows
        )
        sum_txt = "以表格形式查看" if "字节" in "".join(table_headers) or "毫秒" in "".join(table_headers) or "峰值" in "".join(table_headers) else "View as table"
        table_html = (
            f'<details class="k-bbb-details"><summary>{sum_txt}</summary>'
            f'<div class="table-wrap"><table><thead><tr>{th}</tr></thead><tbody>{tb}</tbody></table></div>'
            f'</details>'
        )
    note_p = f'<p class="k-bbb-cnote">{html.escape(note)}</p>' if note else ""
    return (
        f'<figure class="k-bbb-chart" id="{chart_id}" data-bbb-chart>'
        f'<figcaption><div class="k-bbb-chart-title">{html.escape(title)}</div>'
        f'<p class="k-bbb-chart-sub">{html.escape(sub)}</p></figcaption>'
        f'<div class="k-bbb-readout" data-chart-readout hidden></div>'
        f'<div class="k-bbb-bplot{" is-wide" if wide_label else ""}">'
        f'<div class="k-bbb-bgrid" aria-hidden="true">{grid_spans}</div>'
        f'{"".join(row_divs)}</div>'
        f'<div class="k-bbb-baxis{" is-wide" if wide_label else ""}" aria-hidden="true">'
        f'<span></span><span class="k-bbb-bticks">{tick_spans}</span></div>'
        f'{note_p}{table_html}</figure>'
    )


def render_byte_by_byte(zh=False):
    """Build native KUI Markdown + interactive byte-grid figures for EN or ZH."""
    title = _t(zh, "K, Byte by Byte", "图解内存字节布局（K, Byte by Byte）")
    lead = _t(
        zh,
        "A memory-safe systems language with **no heap, no garbage collector, and no lifetime annotations**. "
        "Every growable value lives on one of a small, compile-time-known number of data stacks—so growth is a single pointer bump, "
        "existing bytes never move, and leaving a scope frees everything in one write.",
        "一门内存安全的系统编程语言——**无堆、无垃圾回收、无生命周期标注**。"
        "每个可增长的值都位于少数几个数据栈之一中，数据栈的数量在编译期即可确定。每个栈最多同时容纳一个处于增长中的值，且始终位于栈顶，因此增长只需移动一次指针，绝不会搬迁任何已有数据；离开作用域时，只需一次写入即可释放该作用域构建的全部内容。",
    )

    # 1. Iconic vertical Data Stack interactive figure (preserves original layout + live push/rewind animation)
    hero_vs = _vs([
        ("C++", _t(zh, "<code>vector&lt;string&gt;</code> stores a 24–32 byte string object per element; longer strings allocate separately and each element runs a destructor.",
                   "<code>vector&lt;string&gt;</code> 会为每个元素保存一个 24 到 32 字节的 string 对象；较长的字符串需要单独分配内存，且每个元素都要逐一析构。")),
        ("Rust", _t(zh, "<code>Vec&lt;String&gt;</code> stores a 24-byte header per string plus a separate heap buffer for each word—six allocations and six frees for these five words.",
                    "<code>Vec&lt;String&gt;</code> 会为每个字符串保存一个 24 字节的头部，并分别分配每个字符串的内存，因此这五个词总共要分配和释放六块内存。")),
    ])

    stack_fig = f"""
<figure class="k-bbb-fig" data-bbb-stack data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-fig-bar">
    <span class="k-bbb-fig-label">{_t(zh, 'Live data stack · words (45 B contiguous)', '实时数据栈 · words（45 字节连续排布）')}</span>
    <div class="k-bbb-fig-actions">
      <button type="button" class="k-bbb-ctrl is-primary" data-stack-play>{_t(zh, '▶ Replay', '▶ 演示推入')}</button>
      <button type="button" class="k-bbb-ctrl" data-stack-step>{_t(zh, '+ Push', '+ 单步 push')}</button>
      <button type="button" class="k-bbb-ctrl" data-stack-exit>{_t(zh, '↩ Scope exit', '↩ 退出作用域')}</button>
      <button type="button" class="k-bbb-ctrl" data-stack-compare>{_t(zh, 'Compare heap', '对比堆布局')}</button>
    </div>
  </div>
  <div class="k-bbb-stack-wrap" data-stack-pane="k">
    <div class="k-bbb-stackgrid">
      <div class="k-bbb-sfree" style="grid-row:1"><span>{_t(zh, 'Reserved, untouched', '已保留，未触及')}</span></div>
      <p class="k-bbb-snote" style="grid-row:1">{_t(zh, 'Each data stack reserves address space up front, consuming physical RAM only as values actually grow into it.', '每个数据栈会预先保留一段地址空间，但只有当值实际增长进去时才消耗物理内存。')}</p>
      <div class="k-bbb-sptr" data-sp-rail style="grid-row:2">
        <span class="k-bbb-sptr-bar"></span>
        <code class="k-bbb-sptr-off" data-sp-addr>+0x2D</code>
      </div>
      <p class="k-bbb-snote" style="grid-row:2" data-sp-note><b>{_t(zh, 'Top of stack', '栈顶')}</b>{_t(zh, '. The next push writes here and bumps the pointer up. No capacity check, no relocating existing data.', '。下一次 push 会写在这里并把栈顶上移。无需容量检查，也不会移动已有数据。')}</p>
      <div class="k-bbb-srows" data-stack-rows style="grid-row:3 / span 5"></div>
      <p class="k-bbb-snote k-bbb-bracket" style="grid-row:3 / span 5" data-stack-bracket><span>{_t(zh, '<code>words</code> packs all 5 strings contiguously in 45 bytes with zero pointers. Each string is a 4-byte length prefix followed immediately by its text.', '<code>words</code> 将 5 个字符串连续存放在 45 字节的一整块内存中，没有任何指针。每个字符串由 4 字节长度和文本内容组成。')}</span></p>
      <div class="k-bbb-smark" style="grid-row:8" aria-hidden="true"></div>
      <p class="k-bbb-snote" style="grid-row:8"><b>{_t(zh, 'Scope exit', '作用域结束')}</b>{_t(zh, '. The stack top snaps back to this mark—one single write frees all 45 bytes.', '。栈顶回到这个标记处，只需一次写入即可释放全部 45 字节。')}</p>
      <div class="k-bbb-solder" style="grid-row:9"><span>{_t(zh, 'Outer scope values', '外层作用域的值')}</span></div>
    </div>
  </div>
  <div class="k-bbb-heap-pane is-hidden" data-stack-pane="heap">
    <div class="k-bbb-heap-row">
      <div class="k-bbb-heap-meta"><strong>K · <code>u8[][&gt;..]</code></strong><span>{_t(zh, '45 B · 0 heap allocs · 1 write to free', '45 B · 0 次堆分配 · 1 次写入释放')}</span></div>
      <div class="k-bbb-heap-strip"><span>05|word0</span><span>05|word1</span><span>05|word2</span><span>05|word3</span><span>05|word4</span></div>
    </div>
    <div class="k-bbb-heap-row">
      <div class="k-bbb-heap-meta"><strong>Rust · <code>Vec&lt;String&gt;</code></strong><span>{_t(zh, '169+ B · 6 heap allocs · 6 frees', '169+ B · 6 次堆分配 · 6 次释放')}</span></div>
      <div class="k-bbb-heap-chain">
        <div class="k-bbb-hbox"><b>Vec (24 B)</b><code>ptr | 5 | 8</code></div>
        <span class="k-bbb-harr">→</span>
        <div class="k-bbb-hbox"><b>5 × String (120 B)</b><code>p0|5|5 · p1|5|5 · …</code></div>
        <span class="k-bbb-harr">→</span>
        <div class="k-bbb-hbox"><b>5 heap buffers</b><code>word0 … word4</code></div>
      </div>
    </div>
  </div>
  <figcaption class="k-bbb-figcap">
    <span data-stack-cap>{_t(zh, 'Actual byte layout emitted by the K compiler after five pushes. Shaded cells are 4-byte little-endian lengths; light cells are inline UTF-8 bytes.', '五次 push 后编译器实际排布出的 <code>words</code> 字节布局。深色格为 4 字节小端长度，浅色格为内联文本。')}</span>
    <span class="k-bbb-fig-stat" data-stack-stat>5 / 5 · 45 B · 0 allocs</span>
  </figcaption>
</figure>
"""

    # 2. Native KUI KPI strip (reuses exact .kui-metrics / .kui-metric-card classes!)
    kpi_html = f"""
<div class="kui-metrics k-bbb-metrics">
  <div class="kui-metric-card">
    <div class="kui-metric-val">3.54×</div>
    <div class="kui-metric-label">{_t(zh, 'Faster than idiomatic C++', '快于地道写法 C++')}</div>
    <div class="k-bbb-metric-sub">{_t(zh, '3.51× on MSVC', 'MSVC 构建 3.51×')}</div>
  </div>
  <div class="kui-metric-card">
    <div class="kui-metric-val">1.26×</div>
    <div class="kui-metric-label">{_t(zh, 'Faster than tuned C++', '快于手工调优 C++')}</div>
    <div class="k-bbb-metric-sub">{_t(zh, '1.24× on MSVC', 'MSVC 构建 1.24×')}</div>
  </div>
  <div class="kui-metric-card">
    <div class="kui-metric-val">1.19×</div>
    <div class="kui-metric-label">{_t(zh, 'Faster than fastest safe Rust', '快于最快的 safe Rust')}</div>
    <div class="k-bbb-metric-sub">{_t(zh, '1.13× on MSVC', 'MSVC 构建 1.13×')}</div>
  </div>
  <div class="kui-metric-card">
    <div class="kui-metric-val">1.25×</div>
    <div class="kui-metric-label">{_t(zh, 'Less peak RAM than Rust', '峰值内存低于该 Rust')}</div>
    <div class="k-bbb-metric-sub">{_t(zh, '1.95× less than idiomatic C++', '比地道写法 C++ 少 1.95×')}</div>
  </div>
</div>
<p class="k-bbb-note-line">{_t(zh, 'Geometric means across all 16 large-scale benchmarks (clang / LLVM build). Full breakdown in <a href="../bench/results.html">bench/results.md</a>.', '以上为仓库中 16 项基准测试在大数据规模下的几何平均值（clang / LLVM 构建），完整数据见 <a href="../../bench/results.html">bench/results.md</a>。')}</p>
"""

    # 3. Array Family (8 cards + interactive inline byte-strip preview)
    fam_fig = f"""
<div class="k-bbb-famwrap" data-bbb-family data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-famgrid" data-fam-grid></div>
  <figure class="k-bbb-fig k-bbb-fam-fig">
    <div class="k-bbb-fig-bar">
      <span class="k-bbb-fig-label"><code data-fam-sig>u32[&gt;..]</code> · <span data-fam-role></span></span>
      <div class="k-bbb-fig-actions">
        <button type="button" class="k-bbb-ctrl is-primary" data-fam-push>+ push()</button>
        <button type="button" class="k-bbb-ctrl" data-fam-pop>− pop()</button>
        <button type="button" class="k-bbb-ctrl" data-fam-slice>{_t(zh, 'Slice [1..3]', '切片 [1..3]')}</button>
        <button type="button" class="k-bbb-ctrl" data-fam-reset>↺</button>
      </div>
    </div>
    <div class="k-bbb-fam-canvas">
      <div class="k-bbb-fam-pin" data-fam-pin hidden></div>
      <div class="k-bbb-strip-row" data-fam-strip></div>
    </div>
    <figcaption class="k-bbb-figcap">
      <span data-fam-desc></span>
      <span class="k-bbb-fig-stat" data-fam-stat></span>
    </figcaption>
  </figure>
</div>
"""

    # 4. Nested Data Stays Inline — Order 29 B chart + authentic 29-byte grouped strip (with live pack & cross-highlight)
    order_chart = _bar_chart(
        "order-size",
        _t(zh, "Memory footprint for this Order", "这笔订单在内存中的占用"),
        _t(zh, "Total bytes for the value and all its allocations (excluding allocator headers).",
           "值本身及其所有分配内存的字节总数（不含分配器头部）。"),
        [
            (_t(zh, "K · 0 allocs", "K · 0 次分配"), 29, True,
             _t(zh, "Single inline record, zero allocations.", "单一内联记录，零次分配。")),
            (_t(zh, "Rust · 4 allocs", "Rust · 4 次分配"), 153, False,
             _t(zh, "String + Vec<Item>, each sku is its own heap String.", "String 加 Vec<Item>，每个 sku 各自是一个 String。")),
            (_t(zh, "C++ · 1 alloc", "C++ · 1 次分配"), 160, False,
             _t(zh, "std::string + std::vector<Item>; short strings fit in SSO buffer.", "std::string 加 std::vector<Item>，短字符串恰好落入 SSO 缓冲区。")),
        ],
        [(0, "0"), (50, "50"), (100, "100"), (150, "150"), (200, "200")],
        note=_t(zh, "C++ avoids extra allocations here only because these three strings happen to fit inside its small-string buffer.",
                "C++ 之所以只需一次分配，只是因为这几个字符串恰好放得进它的小字符串缓冲区。"),
        table_headers=[_t(zh, "Language", "语言"), _t(zh, "Bytes", "字节数"), _t(zh, "Allocations", "分配次数")],
        table_rows=[
            ("K", 29, 0),
            ("Rust (String, Vec<Item>)", 153, 4),
            ("C++ (std::string, std::vector<Item>)", 160, 1),
        ],
        unit=" B",
        wide_label=False,
    )

    order_fig = f"""
<figure class="k-bbb-fig" data-bbb-order data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-fig-bar">
    <span class="k-bbb-fig-label">{_t(zh, 'Compiler-printed Order bytes (29 B · 45% of one 64 B cache line)', '编译器直接回读的 Order 字节（29 B · 仅占单条 64 B 缓存行的 45%）')}</span>
    <div class="k-bbb-fig-actions">
      <button type="button" class="k-bbb-ctrl is-primary" data-order-play>{_t(zh, '▶ Pack byte-by-byte', '▶ 逐步打包')}</button>
      <button type="button" class="k-bbb-ctrl" data-order-step>{_t(zh, '+ Field', '+ 下一字段')}</button>
      <button type="button" class="k-bbb-ctrl" data-order-all>{_t(zh, 'Show all', '全部展开')}</button>
    </div>
  </div>
  <div class="k-bbb-order-canvas">
    <div class="k-bbb-order-strip" data-order-strip></div>
    <div class="k-bbb-order-decode" data-order-decode></div>
  </div>
  <figcaption class="k-bbb-figcap">
    <span>{_t(zh, 'Exact 29 bytes read back from the compiler: LEB128 varints with ZigZag encoding (1001 → <code>d2 0f</code>, 1999 → <code>9e 1f</code>, 500 → <code>e8 07</code>); every string and list begins with its length.', '由编译器直接回读出的 29 个字节：数值采用 LEB128 变长整数加 ZigZag 编码（1001 → <code>d2 0f</code>，1999 → <code>9e 1f</code>，500 → <code>e8 07</code>），文本字节直接显示为字符。')}</span>
    <span class="k-bbb-fig-stat" data-order-stat>29 / 29 B</span>
  </figcaption>
</figure>
"""

    # 5. Safety & Exact Integers comparisons
    push_vs = _vs([
        ("C++", _t(zh, "A reference into <code>std::vector</code> dangles on reallocation (UB). Keeping references requires <code>reserve()</code> or <code>std::deque</code>.",
                   "一旦 <code>push_back</code> 触发重分配，指向 <code>vector</code> 内部的引用就会悬垂，属于未定义行为。想安全保留引用，必须提前 <code>reserve()</code> 或改用 <code>deque</code>。")),
        ("Rust", _t(zh, "The borrow checker rejects holding <code>&amp;v[0]</code> across <code>v.push()</code> (E0502), so code stores integer indices instead.",
                    "借用检查器会拒绝在 <code>v.push()</code> 期间持有 <code>&amp;v[0]</code>（错误 E0502），因此代码只能改存索引。")),
    ])
    root_vs = _vs([
        ("C / C++", _t(zh, "Compiles silently; once <code>child</code> leaves scope, <code>root.left</code> becomes a dangling pointer.",
                       "这段代码能够编译通过，而一旦持有 <code>child</code> 的作用域结束，<code>root.left</code> 就会变成悬垂指针。")),
        ("Rust", _t(zh, "Also rejected, but structs holding references require explicit lifetime parameters (<code>struct Node&lt;'a&gt;</code>) propagated through every enclosing type.",
                    "同样会被拒绝，但持有引用的结构体必须写上生命周期参数（例如 <code>struct Node&lt;'a&gt;</code>），而且所有包含它的类型也得跟着标。")),
    ])
    null_vs = _vs([
        ("C / C++", _t(zh, "Any pointer may be null; dereferencing it is undefined behaviour.",
                       "任何指针都可能为空，解引用空指针属于未定义行为，通常会直接崩溃。")),
        ("Rust", _t(zh, "<code>Option&lt;&amp;T&gt;</code> provides the same guarantee via <code>match</code>, <code>if let</code>, or <code>unwrap()</code>.",
                    "<code>Option&lt;&amp;T&gt;</code> 思路相同，需要通过 <code>match</code>、<code>if let</code> 或 <code>unwrap()</code> 解包。")),
    ])
    int_vs = _vs([
        ("C / C++", _t(zh, "Signed overflow is UB; <code>uint8_t</code> 200 + 100 promotes to <code>int</code> 300; mixed signed/unsigned silently converts; <code>-7 % 3</code> is -1.",
                       "有符号溢出是未定义行为，优化器会假定它永远不会发生。<code>uint8_t</code> 的 200 + 100 会被提升为 <code>int</code> 的 300，混算会静默转换，且 <code>-7 % 3</code> 等于 -1。")),
        ("Rust", _t(zh, "Panics in debug and wraps in release; no implicit widening; <code>-7 % 3</code> is -1 (requires <code>rem_euclid</code> for 2).",
                    "溢出在调试构建下 panic、在发布构建下回绕；类型不会自动拓宽，且 <code>-7 % 3</code> 等于 -1，需调用 <code>rem_euclid</code> 才得 2。")),
    ])

    # 6. Compact Links (12 B vs 24 B) + 16M Records Chart + Variable Enum Shape.. (27 B vs 51 B)
    links_fig = f"""
<figure class="k-bbb-fig" data-bbb-links data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-fig-bar">
    <span class="k-bbb-fig-label">{_t(zh, 'Tree node byte layout: 12 B relative offsets vs 24 B raw pointers', '树节点逐字节对比：12 B 相对偏移 vs 24 B 裸指针')}</span>
    <div class="k-bbb-fig-actions">
      <button type="button" class="k-bbb-ctrl is-primary" data-links-pulse>{_t(zh, '▶ Animate offset hop', '▶ 演示偏移寻址')}</button>
      <button type="button" class="k-bbb-ctrl" data-links-save>{_t(zh, 'to_bytes()', '演示 to_bytes()')}</button>
    </div>
  </div>
  <div class="k-bbb-nodes-canvas">
    <div class="k-bbb-nrow">
      <div class="k-bbb-nname">K</div>
      <div class="k-bbb-strip-row" data-links-k>
        <div class="k-bbb-grp" data-lk-part="key"><div class="k-bbb-cells"><span class="k-bbb-cell is-c is-sm"></span><span class="k-bbb-cell is-c is-sm"></span><span class="k-bbb-cell is-c is-sm"></span><span class="k-bbb-cell is-c is-sm"></span></div><div class="k-bbb-lab">key · 4 B</div></div>
        <div class="k-bbb-grp" data-lk-part="left"><div class="k-bbb-cells"><span class="k-bbb-cell is-h is-sm"></span><span class="k-bbb-cell is-h is-sm"></span><span class="k-bbb-cell is-h is-sm"></span><span class="k-bbb-cell is-h is-sm"></span></div><div class="k-bbb-lab">left · 4 B</div></div>
        <div class="k-bbb-grp" data-lk-part="right"><div class="k-bbb-cells"><span class="k-bbb-cell is-h is-sm"></span><span class="k-bbb-cell is-h is-sm"></span><span class="k-bbb-cell is-h is-sm"></span><span class="k-bbb-cell is-h is-sm"></span></div><div class="k-bbb-lab">right · 4 B</div></div>
      </div>
      <div class="k-bbb-ntot">12 B</div>
    </div>
    <div class="k-bbb-nrow">
      <div class="k-bbb-nname">{_t(zh, 'Pointers', '指针')}</div>
      <div class="k-bbb-strip-row" data-links-ptr>
        <div class="k-bbb-grp"><div class="k-bbb-cells"><span class="k-bbb-cell is-c is-sm"></span><span class="k-bbb-cell is-c is-sm"></span><span class="k-bbb-cell is-c is-sm"></span><span class="k-bbb-cell is-c is-sm"></span></div><div class="k-bbb-lab">key · 4 B</div></div>
        <div class="k-bbb-grp"><div class="k-bbb-cells"><span class="k-bbb-cell is-e is-sm"></span><span class="k-bbb-cell is-e is-sm"></span><span class="k-bbb-cell is-e is-sm"></span><span class="k-bbb-cell is-e is-sm"></span></div><div class="k-bbb-lab">{_t(zh, 'pad · 4 B', '填充 · 4 B')}</div></div>
        <div class="k-bbb-grp"><div class="k-bbb-cells"><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span></div><div class="k-bbb-lab">left · 8 B</div></div>
        <div class="k-bbb-grp"><div class="k-bbb-cells"><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span><span class="k-bbb-cell is-q is-sm"></span></div><div class="k-bbb-lab">right · 8 B</div></div>
      </div>
      <div class="k-bbb-ntot">24 B <span>{_t(zh, '+ alloc each', '+ 各自一次分配')}</span></div>
    </div>
    <div class="k-bbb-links-trace" data-links-trace></div>
  </div>
  <figcaption class="k-bbb-figcap">
    <span>{_t(zh, 'Links are 4-byte offsets inside the owning array, with 0 denoting null. No absolute addresses exist anywhere in the tree—saving is a raw byte write, and loading validates every link.', '链接是节点所在数组内部 4 字节的偏移量，0 表示 null。整棵树里没有任何绝对地址，保存只需直接写出字节，加载时逐条校验每一条链接。')}</span>
  </figcaption>
</figure>
"""
    links_vs = _vs([
        ("C++", _t(zh, "<code>unique_ptr&lt;Node&gt;</code> takes 24 bytes per node plus one heap allocation and allocator header per node.",
                   "使用 <code>unique_ptr&lt;Node&gt;</code> 的节点本身占 24 字节，且每个节点还要外加一次堆分配和分配器头部开销。")),
        ("Rust", _t(zh, "<code>Box&lt;Node&gt;</code> is likewise 24 bytes plus an allocation. Index arenas get 4-byte links, but lose type checking and silently alias on slot reuse.",
                    "<code>Box&lt;Node&gt;</code> 同样是 24 字节加一次分配。使用索引 arena 也能做到 4 字节链接，但它们没有类型约束，槽位复用时还会悄无声息地失效。")),
    ])

    records_chart = _bar_chart(
        "records-mem",
        _t(zh, "Log of 16 million variant records", "1600 万条变体记录的日志"),
        _t(zh, "Peak RAM (MB), lower is better. K also runs 2.02× faster than Rust here.",
           "峰值内存（MB），越低越好。K 的运行速度也比 Rust 版本快 2.02×。"),
        [
            (_t(zh, "K · variable enum", "K · 变长枚举"), 149, True,
             _t(zh, "Each record takes only its own variant's bytes, with inline strings.", "每条记录只占自身变体的大小，文本内联存储。")),
            (_t(zh, "Rust · enum + String", "Rust · enum + String"), 593, False,
             _t(zh, "Every slot pays for the largest variant plus separate String heap buffers.", "每个元素都按最大变体计费，且字符串需单独分配。")),
            (_t(zh, "C++ · variant + string", "C++ · variant + string"), 1103, False,
             _t(zh, "std::variant plus std::string per record.", "std::variant 加 std::string。")),
        ],
        [(0, "0"), (500, "500"), (1000, "1,000")],
        table_headers=[_t(zh, "Implementation", "实现方式"), _t(zh, "Peak MB", "峰值 MB")],
        table_rows=[
            (_t(zh, "K, variable enum", "K，变长枚举"), "149.0"),
            (_t(zh, "Rust, enum + String", "Rust，enum + String"), "593.4"),
            (_t(zh, "C++, variant + string", "C++，variant + string"), "1,103.2"),
        ],
        unit=" MB",
        wide_label=True,
    )

    enums_fig = f"""
<figure class="k-bbb-fig" data-bbb-enums data-lang="{'zh' if zh else 'en'}">
  <div class="k-bbb-fig-bar">
    <span class="k-bbb-fig-label">{_t(zh, 'Fixed Shape (51 B) vs Variable Shape.. (27 B) — interactive byte strip', '定长模式 Shape（51 B）vs 变长模式 Shape..（27 B）逐字节对比')}</span>
    <div class="k-bbb-fig-actions">
      <button type="button" class="k-bbb-ctrl" data-enum-add="Circle">+ Circle (9 B)</button>
      <button type="button" class="k-bbb-ctrl" data-enum-add="Rect">+ Rect (17 B)</button>
      <button type="button" class="k-bbb-ctrl" data-enum-add="Dot">+ Dot (1 B)</button>
      <button type="button" class="k-bbb-ctrl is-primary" data-enum-demo>{_t(zh, '▶ Demo', '▶ 演示')}</button>
      <button type="button" class="k-bbb-ctrl" data-enum-reset>↺</button>
    </div>
  </div>
  <div class="k-bbb-enums-canvas">
    <div class="k-bbb-erow">
      <div class="k-bbb-ehead"><b>{_t(zh, 'Fixed mode', '定长模式')}</b> <code>Shape</code><span>{_t(zh, 'Every value pays for the largest variant', '每个值都占用最大变体的大小')}</span><em data-enum-fixed-tot>51 B</em></div>
      <div class="k-bbb-strip-row" data-enum-fixed></div>
    </div>
    <div class="k-bbb-erow">
      <div class="k-bbb-ehead"><b>{_t(zh, 'Variable mode', '变长模式')}</b> <code>Shape..</code><span>{_t(zh, 'Each value takes only its own tag + payload', '每个值只占自身所需大小')}</span><em data-enum-var-tot>27 B</em></div>
      <div class="k-bbb-strip-row" data-enum-var></div>
    </div>
    <div class="k-bbb-ekey">
      <span><i class="k-bbb-cell is-h is-sm"></i>{_t(zh, 'Tag byte (1 B)', '标签字节（1 B）')}</span>
      <span><i class="k-bbb-cell is-c is-sm"></i>{_t(zh, 'Payload', '有效载荷')}</span>
      <span><i class="k-bbb-cell is-e is-sm"></i>{_t(zh, 'Unused padding', '未使用填充')}</span>
      <span class="k-bbb-ekey-save" data-enum-save></span>
    </div>
  </div>
  <figcaption class="k-bbb-figcap">
    <span>{_t(zh, 'Fixed mode supports O(1) random indexing and in-place overwrite. Variable mode packs elements end-to-end for sequential scans while still letting you take direct references to individual payloads.', '定长模式支持随机索引，也能就地覆写成其他变体。变长模式将各值首尾相接紧凑排列，适合顺序遍历，同时允许直接指向其中某个载荷。')}</span>
  </figcaption>
</figure>
"""
    enums_vs = _vs([
        ("C++", _t(zh, "<code>std::variant&lt;Circle, Rect, Dot&gt;</code> is 24 bytes per element—72 bytes for these three.",
                   "<code>std::variant&lt;Circle, Rect, Dot&gt;</code> 每个值占 24 字节，这三个一共 72 字节。")),
        ("Rust", _t(zh, "The equivalent <code>enum</code> is likewise 24 bytes per value: every element pays for the largest variant plus alignment padding.",
                    "对应的 <code>enum</code> 同样是每个值 24 字节。每个元素都要为最大变体加上对齐填充买单。")),
    ])

    # 7. Speed Benchmarks (16 programs vs Safe Rust + bintrees)
    vs_rust = [
        ("records", 2.02, 2.26, 3.98, _t(zh, "Build a log of N variant records and aggregate four times.", "构建含 N 条变体记录的日志，并聚合四次。")),
        ("words", 1.74, 1.30, 1.32, _t(zh, "Count word frequencies in an N-word text.", "统计含 N 个单词文本的词频。")),
        ("respond", 1.35, 1.19, 1.00, _t(zh, "Build and render N JSON DTO responses.", "构建并渲染 N 条 JSON 响应，每条均为含名称和明细列表的 DTO。")),
        ("graph", 1.32, 1.16, 1.00, _t(zh, "Build CSR adjacency list (V vertices, 8V edges) and run 4 BFS passes.", "为 V 个顶点和 8V 条边构建邻接表，再从四个起点做 BFS。")),
        ("interp", 1.29, 1.41, 2.04, _t(zh, "Build an expression tree of given depth and evaluate 8 times.", "构建指定深度的表达式树，求值八次。")),
        ("strlist", 1.22, 1.24, 1.04, _t(zh, "Split text into N owned words and scan four times.", "将文本拆分为 N 个单词，存为列表并扫描四次。")),
        ("sexp", 1.16, 1.11, 2.43, _t(zh, "Parse N S-expressions into a tree and walk four times.", "生成 N 条 S 表达式，解析为树并遍历四次。")),
        ("bintrees", 1.16, 1.14, 0.99, _t(zh, "Repeatedly build, verify, and discard binary trees.", "按给定深度反复构建、校验并丢弃大量二叉树。")),
        ("blur", 1.12, 1.00, 1.00, _t(zh, "16 passes of 3x3 blur over a WxW 8-bit image.", "对 WxW 8 位图像执行 16 趟 3x3 模糊。")),
        ("lru", 1.09, 0.81, 1.03, _t(zh, "N skewed lookups into an N/8-capacity LRU cache.", "容量为 N/8 的 LRU 缓存承受 N 次偏态查询。")),
        ("push", 1.08, 1.08, 1.00, _t(zh, "Push N records while retaining pointers to every 64th.", "推入 N 条记录，同时保留指向每第 64 条记录的指针。")),
        ("tree", 1.03, 1.09, 1.00, _t(zh, "Build a full binary tree and sum eight times.", "构建指定深度的满二叉树，求和八次。")),
        ("particles", 1.03, 1.00, 1.00, _t(zh, "200 steps of f32 vector math over N particles.", "对 N 个粒子执行 200 步 f32 向量数学积分。")),
        ("scene", 1.02, 0.82, 1.35, _t(zh, "Build scene graph and recompute 16 frames of transforms.", "构建场景图，执行动画并重算 16 帧的世界变换。")),
        ("sum", 0.98, 1.05, 1.00, _t(zh, "Control: build a flat i32 array and scan eight times.", "对照组：构建平坦的 i32 数组，然后扫描八次。")),
        ("calc", 0.89, 0.91, 1.00, _t(zh, "Generate, parse, and evaluate N small arithmetic expressions.", "生成、解析并求值 N 个小型算术表达式。")),
    ]
    rust_rows = []
    base_pct = 20.0
    for name, spd, msvc, mem, desc in vs_rust:
        if spd >= 1.0:
            w = (spd - 1.0) / 1.05 * 64.0
            bstyle = f"left:{base_pct:.2f}%;width:{max(1.2, w):.2f}%"
            vstyle = f"left:calc({base_pct + max(1.2, w):.2f}% + 6px)"
            cls = "is-k"
        else:
            w = (1.0 - spd) / 0.25 * 16.0
            bstyle = f"left:{base_pct - w:.2f}%;width:{w:.2f}%"
            vstyle = f"left:calc({base_pct:.2f}% + 6px)"
            cls = "is-other"
        rust_rows.append(
            f'<div class="k-bbb-brow" tabindex="0" data-bname="{name}" data-bval="{spd:.2f}×" '
            f'data-bdesc="{html.escape(desc)} ({_t(zh, "RAM", "内存")} {mem:.2f}×)">'
            f'<span class="k-bbb-blab is-mono">{name}</span>'
            f'<span class="k-bbb-btrack">'
            f'<span class="k-bbb-bbar {cls}" style="{bstyle}"></span>'
            f'<span class="k-bbb-bval" style="{vstyle}">{spd:.2f}×</span>'
            f'</span></div>'
        )
    rust_tbl_rows = "".join(
        f'<tr><td><code>{n}</code></td><td class="num">{c:.2f}×</td><td class="num">{m:.2f}×</td><td class="num">{mem:.2f}×</td><td>{html.escape(d)}</td></tr>'
        for n, c, m, mem, d in vs_rust
    )
    vs_rust_chart = f"""
<figure class="k-bbb-chart" id="vs-rust" data-bbb-chart>
  <figcaption>
    <div class="k-bbb-chart-title">{_t(zh, 'Ahead of fastest safe Rust on 14 of 16 benchmarks', '16 项基准中有 14 项领先最快的 safe Rust')}</div>
    <p class="k-bbb-chart-sub">{_t(zh, 'Speedup relative to the fastest safe Rust version per benchmark (clang build). Four are within 3%.', '相对于每项基准中最快 safe Rust 版本的速度倍率（clang 构建）。其中 4 项差距在 3% 以内，可视为平手。')}</p>
  </figcaption>
  <div class="k-bbb-blegend">
    <span><i class="k-bbb-sw is-k"></i>{_t(zh, 'K faster', 'K 更快')}</span>
    <span><i class="k-bbb-sw is-other"></i>{_t(zh, 'Rust faster', 'Rust 更快')}</span>
  </div>
  <div class="k-bbb-readout" data-chart-readout hidden></div>
  <div class="k-bbb-bplot">
    <div class="k-bbb-bgrid" aria-hidden="true">
      <span style="left:7.2%"></span>
      <span class="is-base" style="left:20%"></span>
      <span style="left:50.5%"></span>
      <span style="left:81%"></span>
    </div>
    {"".join(rust_rows)}
  </div>
  <div class="k-bbb-baxis" aria-hidden="true">
    <span></span>
    <span class="k-bbb-bticks"><span style="left:7.2%">0.8×</span><span style="left:20%">1×</span><span style="left:50.5%">1.5×</span><span style="left:81%">2×</span></span>
  </div>
  <details class="k-bbb-details">
    <summary>{_t(zh, 'View as table', '以表格形式查看')}</summary>
    <div class="table-wrap"><table>
      <thead><tr><th>{_t(zh, 'Benchmark', '基准项目')}</th><th>{_t(zh, 'vs Rust (clang)', '相对 Rust (clang)')}</th><th>{_t(zh, 'vs Rust (MSVC)', '相对 Rust (MSVC)')}</th><th>{_t(zh, 'RAM Ratio', '内存倍数')}</th><th>{_t(zh, 'Workload', '测试内容')}</th></tr></thead>
      <tbody>{rust_tbl_rows}</tbody>
    </table></div>
  </details>
</figure>
"""

    bintrees_chart = _bar_chart(
        "bintrees",
        _t(zh, "Building and discarding binary trees", "二叉树的构建与丢弃"),
        _t(zh, "Depth 19 runtime in ms (lower is better). K frees each tree's local pool in one write; Box and new/delete free node by node.",
           "深度 19 下的耗时（毫秒），越低越好。K 的树住在局部内存池中，只需一次写入即可整体释放；Box 和 new/delete 则须逐节点释放。"),
        [
            (_t(zh, "K · local pool", "K · 每棵树独立池"), 204, True, _t(zh, "One local pool per tree, reset in one write.", "每棵树使用局部内存池，通过重置栈顶一次释放。")),
            (_t(zh, "Rust · Vec arena", "Rust · Vec arena"), 235, False, _t(zh, "Node arena linked by integer indices.", "由整数索引链接的节点 arena。")),
            (_t(zh, "C++ · vector arena", "C++ · vector arena"), 407, False, _t(zh, "Reserved vector arena plus integer indices.", "预留容量的 vector arena 加索引。")),
            (_t(zh, "Rust · Box per node", "Rust · 逐节点 Box"), 3103, False, _t(zh, "One Box allocation per node.", "每个节点一次 Box 分配。")),
            (_t(zh, "C++ · new / delete", "C++ · new/delete"), 3224, False, _t(zh, "One new and one delete per node.", "每个节点一次 new 与一次 delete。")),
        ],
        [(0, "0"), (1000, "1,000"), (2000, "2,000"), (3000, "3,000")],
        note=_t(zh, "Even against fair arena baselines, K is 1.16× faster than Rust and 2.0× faster than C++.",
                "与公平对照组 arena 相比，K 比 Rust 快 1.16×，比 C++ 快 2.0×。"),
        table_headers=[_t(zh, "Implementation", "实现方式"), _t(zh, "ms (clang)", "毫秒 (clang 构建)")],
        table_rows=[
            (_t(zh, "K, local pool per tree", "K，每棵树独立局部池"), "203.8"),
            ("Rust, Vec arena", "235.4"),
            ("C++, vector arena", "406.9"),
            ("Rust, Box", "3,102.5"),
            ("C++, new/delete", "3,223.7"),
        ],
        unit=" ms",
        wide_label=True,
    )

    # 8. Where the Speed Comes From (all 8 mechanisms)
    mechs_html = f"""
<div class="k-bbb-grid2">
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Growth is a pointer bump', '增长只是指针递增')}</h3>
    <p>{_t(zh, 'No malloc, no capacity check, and no copying on growth—references into a growing array remain valid.', '没有 malloc、没有容量检查，也没有增长时的搬迁拷贝，因此指向增长中数组的引用始终有效。')}</p>
    {_mini_chart(f'<code>push</code> · {_t(zh, "64M records, retaining every 64th ref (ms, lower is better).", "推入 6400 万条记录，保留每第 64 条引用（ms，越低越好）。")}', [
        (_t(zh, "K · typed refs", "K · 类型化引用"), 162, True),
        (_t(zh, "Rust · Vec + idx", "Rust · Vec 预留 + 索引"), 174, False),
        (_t(zh, "C++ · vector + idx", "C++ · vector + 索引"), 499, False),
        (_t(zh, "C++ · deque + ptr", "C++ · deque + 指针"), 1864, False),
    ], "ms")}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Freeing is one write', '释放只需一次写入')}</h3>
    <p>{_t(zh, 'No destructors run at scope exit. Regardless of how many nodes were built, one write resets the stack pointer.', '作用域结束时不运行任何析构函数。无论结构里有多少节点，只需把栈顶指针退回原位。')}</p>
    {_mini_chart(f'<code>tree</code> · {_t(zh, "Full binary tree depth 24, summed 8 times (ms).", "深度 24 的满二叉树，求和八次（ms）。")}', [
        (_t(zh, "K · pool, 4 B links", "K · 内存池，4 B 链接"), 658, True),
        (_t(zh, "Rust · arena + idx", "Rust · arena + 索引"), 676, False),
        (_t(zh, "Rust · Box per node", "Rust · 逐节点 Box"), 2778, False),
        ("C++ · unique_ptr", 2881, False),
    ], "ms")}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Records are one contiguous span', '记录是一整块连续内存')}</h3>
    <p>{_t(zh, 'Strings, lists, and sub-records nest inline with zero pointer chasing, streaming sequentially through cache.', '字符串、列表和记录全部内联嵌套，中间没有指针跳转，扫描时直接顺序流过内存。')}</p>
    {_mini_chart(f'<code>strlist</code> · {_t(zh, "8M owned words scanned four times (ms).", "800 万个持有所有权的单词，扫描四次（ms）。")}', [
        (_t(zh, "K · inline strings", "K · 内联字符串"), 266, True),
        ("Rust · Vec<String>", 778, False),
        ("C++ · vector<string>", 868, False),
    ], "ms")}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Values are constructed in place', '值直接在落脚处构造')}</h3>
    <p>{_t(zh, 'No matter how deep the call stack, values construct directly in their final destination—returning a growable array copies nothing.', '无论调用栈有多深，值都直接在最终目标位置构造，因此按值返回一个可增长数组没有任何拷贝开销。')}</p>
    {_mini_chart(f'<code>respond</code> · {_t(zh, "Build and render 1.6M JSON responses (ms).", "构建并渲染 160 万条 JSON 响应（ms）。")}', [
        (_t(zh, "K · inline DTO", "K · 内联 DTO"), 491, True),
        (_t(zh, "Rust · streaming", "Rust · 流式无 DTO"), 540, False),
        ("C++ · DTO + string", 833, False),
        ("Rust · DTO + String", 1338, False),
    ], "ms")}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Enums pay only for what they hold', '枚举只占各自实际内容的大小')}</h3>
    <p>{_t(zh, 'Leaves and internal nodes each occupy only their own bytes, while case functions dispatch via a jump table on the tag byte.', '叶节点和分支节点各自只占自身所需大小，case 函数则根据标签字节通过跳转表分发。')}</p>
    {_mini_chart(f'<code>interp</code> · {_t(zh, "Expression tree depth 24, evaluated 8 times (ms).", "深度 24 的表达式树，求值八次（ms）。")}', [
        (_t(zh, "K · case dispatch", "K · case 函数"), 68, True),
        ("Rust · enum + arena", 88, False),
        ("C++ · variant + arena", 96, False),
        ("Rust · enum + Box", 454, False),
    ], "ms")}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, '1-, 2-, or 4-byte links', '1、2 或 4 字节的链接')}</h3>
    <p>{_t(zh, 'Relative references store typed links as compact offsets instead of 8-byte pointers, packing far more structure into cache.', '相对引用将带类型的链接存成小偏移量而非 8 字节指针，让更多结构能塞进缓存。')}</p>
    {_mini_chart(f'<code>sexp</code> · {_t(zh, "Peak RAM parsing 300K S-expressions into a tree (MB).", "将 30 万条 S 表达式解析为树的峰值内存（MB）。")}', [
        (_t(zh, "K · 4 B links", "K · 4 字节链接"), 376, True),
        ("Rust · arena + &str", 914, False),
        ("C++ · arena + view", 969, False),
        ("C++ · unique_ptr", 1896, False),
    ], "MB")}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Compiler-proved bounds elimination', '由编译器证明消去边界检查')}</h3>
    <p>{_t(zh, 'Every index is bounds-checked unless proved safe. Typed indices like <code>u32 in dist</code> check once on write, and <code>checkfree</code> rejects any remaining check.', '每次索引访问都会做边界检查，除非编译器能证明其安全。像 <code>u32 in dist</code> 这样的索引类型只在存入时校验一次，而 <code>checkfree</code> 会拒绝仍残留边界检查的循环。')}</p>
    {_mini_chart(f'<code>graph</code> · {_t(zh, "BFS over 2M vertices in CSR layout (ms).", "对 200 万个顶点执行 BFS，CSR 布局（ms）。")}', [
        ("K · checkfree", 616, True),
        ("C++ · CSR", 761, False),
        ("Rust · CSR", 811, False),
    ], "ms")}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Direct calls, inline on demand', '直接调用，按需内联')}</h3>
    <p>{_t(zh, 'Function values exist only at compile time, so higher-order code compiles into direct loops. <code>inline fn</code> forces inlining; <code>simd fn</code> dispatches AVX2 / AVX-512 at runtime.', '函数值仅存在于编译期，高阶代码直接编译成平坦循环。<code>inline fn</code> 强制内联，<code>simd fn</code> 自动生成多宽度向量版本并按 CPU 运行时派发。')}</p>
    <pre class="k-bbb-code"><code>let evens = xs.filter() &#123; it % 2 == 0 &#125;;     // {_t(zh, 'single loop writing directly into evens', '单个循环，直接写入 evens')}
inline fn lerp(a: f64, b: f64, t: f64) -&gt; f64 &#123; a + (b - a) * t &#125;
simd fn encode(out: u8[&gt;..]&amp;, src: u8[:]) &#123; ... &#125;</code></pre>
    {_vs([
        ("C / C++", _t(zh, "<code>inline</code> mainly controls linkage; forcing inline needs compiler-specific attributes, and <code>std::function</code> / virtual calls remain indirect.",
                       "<code>inline</code> 主要控制链接属性；强制内联需编译器扩展，且 <code>std::function</code> 与虚函数仍为间接调用。")),
        ("Rust", _t(zh, "<code>#[inline(always)]</code> is closest; generic closures inline similarly, while <code>Box&lt;dyn Fn&gt;</code> stays indirect.",
                    "<code>#[inline(always)]</code> 最为接近；泛型闭包同样内联，但 <code>Box&lt;dyn Fn&gt;</code> 仍是间接调用。")),
    ])}
  </article>
</div>
"""

    # 9. Out of the Box (6 features)
    extras_html = f"""
<div class="k-bbb-grid2">
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Errors that return across frames', '可跨层返回的错误')}</h3>
    <pre class="k-bbb-code"><code>guard ok else &#123; return [], str("bad age: ", line) from load; &#125;</code></pre>
    <p>{_t(zh, 'Return directly from <code>load</code> across any call depth. Checked statically—no stack unwinder, no exceptions, no <code>Result</code> plumbing.', '无论嵌套多少层调用，都能直接从 <code>load</code> 返回。编译器静态校验每处用法，无需栈展开器、异常表或 <code>Result</code> 包装。')}</p>
    {_vs([
        ("C++", _t(zh, "Exceptions require unwind tables and any call may throw.", "异常需要栈展开器与展开表，且任何调用都可能抛出异常。")),
        ("Rust", _t(zh, "Requires propagating <code>Result</code> with <code>?</code> through every intermediate frame.", "需要靠 <code>Result</code> 沿着中间每一层调用用 <code>?</code> 逐级向上传递。")),
    ])}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Share-nothing threads', '互不共享的线程')}</h3>
    <pre class="k-bbb-code"><code>thread_fn worker() &#123;
    let job = qget&lt;Job&gt;();      // {_t(zh, 'blocks on typed Job queue', '在 Job 队列上阻塞等待')}
&#125;</code></pre>
    <p>{_t(zh, 'Each worker runs with its own memory space; typed queues transfer values by memcpy—zero data races, zero locks, zero atomics.', '每个工作线程拥有独立内存空间，值通过带类型的队列以 memcpy 传递，不存在数据竞争、锁与原子操作；受控线程中止也不会拖垮主程序。')}</p>
    {_vs([
        ("C++", _t(zh, "Shared memory relies on mutexes, atomics, and memory ordering.", "线程共享内存，正确性完全依赖于锁、原子操作与内存序。")),
        ("Rust", _t(zh, "<code>Send</code>, <code>Sync</code>, and <code>Mutex</code> check shared-memory safety, but memory is still shared.", "通过 <code>Send</code>、<code>Sync</code> 与 <code>Mutex</code> 检查共享安全性，本质上仍是共享内存。")),
    ])}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Reusable pools for non-nested lifetimes', '用于非嵌套生命周期的内存池')}</h3>
    <pre class="k-bbb-code"><code>reusable var pool: Item[&gt;..] = [];
let s0 = pool.alloc_index(Item &#123; 10, 1.0 &#125;);
pool.free(s0);
let s1 = pool.alloc_index(Item &#123; 11, 2.0 &#125;);</code></pre>
    <p>{_t(zh, 'Caches, graphs, and arbitrary-order deletions live in reusable pools. A stale handle can only read another valid value of the same type—never freed memory.', '缓存、图结构以及按任意顺序删除的对象可存放在可复用内存池中。陈旧句柄最多只读到同一类型的另一个有效值，绝不会读到已释放内存。')}</p>
    {_vs([
        ("C / C++", _t(zh, "A stale pointer into a reused slot is undefined behaviour.", "指向已回收槽位的陈旧指针属于未定义行为。")),
        ("Rust", _t(zh, "<code>slotmap</code> adds generational counters; K leaves generation tags opt-in.", "<code>slotmap</code> crate 通过代数计数器捕获陈旧键；K 将这部分交由你按需决定。")),
    ])}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Saving is just writing bytes', '保存即写入字节')}</h3>
    <pre class="k-bbb-code"><code>var image: u8[&gt;..] = tree.to_bytes();
var loaded, ok = from_bytes&lt;Node[&gt;..]&gt;(image);</code></pre>
    <p>{_t(zh, 'Relative-linked structures have identical meaning at any base address. Saving writes raw bytes; loading validates every tag, length, and link first.', '由相对引用链接起来的结构在任何内存地址下含义都完全一致。保存时直接写出字节，加载时逐一校验标签、长度与链接，损坏文件只会返回 <code>false</code>。')}</p>
    {_vs([
        ("C++ · Rust", _t(zh, "Raw pointers mean nothing on disk, requiring serde/protobuf or unsafe casts.", "指针写到磁盘上毫无意义，数据必须经过 protobuf/serde 序列化或不安全强转。")),
    ])}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Compile-time codegen over fields & variants', '按字段或变体生成代码')}</h3>
    <pre class="k-bbb-code"><code>fn visit_fields&lt;T, F&gt;(value: T&amp;) &#123;
    const for &lt;N, A&gt; in fields&lt;T&gt; &#123; F(N, &amp;value.A); &#125;
&#125;</code></pre>
    <p>{_t(zh, '<code>const for</code> expands at compile time over every struct field or enum variant—serializers and visitors need zero runtime reflection.', '<code>const for</code> 会在编译期为结构体的每个字段或枚举的每个变体展开代码，序列化器与访问器无需任何运行时反射。')}</p>
    {_vs([
        ("Rust", _t(zh, "Requires writing a separate proc-macro derive crate.", "由派生宏实现，需要单独编写过程宏 crate。")),
        ("C++", _t(zh, "Typically relies on macros or hand-written visitors.", "通常依赖宏或手写访问器。")),
    ])}
  </article>
  <article class="k-bbb-panel">
    <h3>{_t(zh, 'Plain C in, plain C out', '纯正的 C 进，纯正的 C 出')}</h3>
    <pre class="k-bbb-code"><code>extern fn hypot(x: f64, y: f64) -&gt; f64;
export "c_add" fn add(a: i32, b: i32) -&gt; i32 &#123; a + b &#125;</code></pre>
    <p>{_t(zh, 'Compiles to clean C and calls C directly; <code>export fn</code> embeds K inside C/C++ libraries, while built-in TinyCC runs programs in-process.', '整个程序编译为干净的 C 并直接调用 C 函数；<code>export fn</code> 让 K 可作为库嵌入 C/C++，内置 TinyCC 支持零构建步骤直跑。')}</p>
    {_vs([
        ("C++", _t(zh, 'Uses <code>extern "C"</code> in both directions.', '双向都使用 <code>extern "C"</code>。')),
        ("Rust", _t(zh, 'Needs <code>unsafe extern</code> to call C and <code>#[no_mangle] extern "C"</code> to export.', '调用 C 需要 <code>unsafe extern</code>，导出需同时标注 <code>no_mangle</code> 与 <code>extern "C"</code>。')),
    ])}
  </article>
</div>
"""

    # 10. Trade-offs ("What it asks of you") — accurate & zero outdated/third-party fluff
    costs_html = f"""
<div class="k-bbb-costs">
  <div class="k-bbb-cost"><h4>{_t(zh, 'You decide where data lives', '由你决定数据住在哪里')}</h4><p>{_t(zh, 'Usually the function that builds a value owns it. When lifetimes do not nest, use a reusable pool.', '通常谁构建值，就由谁拥有它。当生命周期不再呈现嵌套关系时，改用可复用内存池。')}</p></div>
  <div class="k-bbb-cost"><h4>{_t(zh, 'Recursion takes storage as a parameter', '递归需将存储作为参数传入')}</h4><p>{_t(zh, 'A recursive function cannot keep growable data across its own frames, so pass the pool or builder in by reference.', '递归函数无法跨递归调用保留可增长数据，因此需要把内存池或构建器作为参数传进去。')}</p></div>
  <div class="k-bbb-cost"><h4>{_t(zh, 'Variable elements are walked, not indexed', '变长元素需遍历而非索引')}</h4><p>{_t(zh, 'Variable-size record arrays pack elements sequentially; keep a small offset index beside them if random access is needed.', '变长记录数组是顺序存储的，除非你在旁边额外维护一张引用索引。')}</p></div>
  <div class="k-bbb-cost"><h4>{_t(zh, 'No escaping closures or function pointers', '没有可逃逸的闭包或函数指针')}</h4><p>{_t(zh, 'Function values exist only at compile time, polymorphism dispatches on enum tags, and the whole program compiles together.', '函数值只存在于编译期，多态分发依靠枚举标签，整个程序全量编译优化。')}</p></div>
  <div class="k-bbb-cost"><h4>{_t(zh, 'Freed pool slots can go stale', '已释放的池槽位可能变陈旧')}</h4><p>{_t(zh, 'A stale handle reads whatever reuses that slot—a logic bug to guard against, never memory corruption.', '归还某个槽位后若仍继续引用，只会读到后来复用它的新值；这是需要避免的逻辑错误，但绝不会导致内存破坏。')}</p></div>
  <div class="k-bbb-cost"><h4>{_t(zh, 'Zero-dependency formal verification', '原生零依赖形式化验证')}</h4><p>{_t(zh, 'Pair <code>requires</code> / <code>ensures</code> / <code>checkfree</code> with K’s built-in pure-K SMT prover (<code>k verify</code>) to prove safety invariants ahead of time.', '结合 <code>requires</code> / <code>ensures</code> / <code>checkfree</code> 与纯 K 内置证明器（<code>k verify</code>），无需安装外部求解器即可静态验证关键不变量。')}</p></div>
</div>
"""

    if zh:
        return f"""# {title}

{lead}

```klang
var words: u8[][>..] = [];
for i in 5 {{ words.push(str("word", i)); }}
```

{hero_vs}

{stack_fig}

{kpi_html}

## 1. 数组按其大小的行为方式来选择

K 中没有单一的数组类型。除切片外，下面每一种数组都是「元数据紧跟元素」，内联且紧凑排列，没有指向独立内存块的指针；切片则是对其中任意一种的零拷贝视图。点击任意卡片可实时演示其字节排布与 `push` / `slice` 行为。

{fam_fig}

字符串就是 `u8` 数组：`u8[>..]` 用于构建字符串，`u8[]` 存储成品字符串，`u8[..16]` 把短字符串直接嵌进结构体，`u8[:]` 则用于查看他人持有的字节序列。

## 2. 嵌套数据保持内联

包含字符串和列表的记录本身就是一段连续字节。下面这笔订单含有一个客户名和两条明细项，编译器将其排布在 **29 字节**中，零指针、零堆分配。

```klang
struct Item  {{ sku: u8[varint], qty: varint, cents: varint }}
struct Order {{ id: varint, customer: u8[varint], items: Item[varint] }}

book.push(Order {{ id: 1001, customer: "alice",
                  items: [Item {{ sku: "SKU-441", qty: 2, cents: 1999 }},
                          Item {{ sku: "SKU-7", qty: 1, cents: 500 }}] }});
```

{order_chart}

{order_fig}

## 3. 引用始终有效，且由编译器证明

### 增长永不移动已有数据

```klang
var items: Item[>..] = [];
let first .= items.push(Item {{ 1, 0.5 }});       // 指向第 0 个元素的引用
for i: i32 in 2..1000001 {{ items.push(Item {{ i, 0.0 }}); }}
first.weight = 99.5;                            // 依然有效
print(items.len, " items, first is ", items[0]);
```

<pre class="k-bbb-term">1000000 items, first is Item {{ 1, 99.5 }}</pre>

`push` 会返回指向新元素的引用。`vector` 或 `Vec` 在增长时可能会重新分配内存，因此 C++ 和 Rust 无法做出这种保证。

{push_vs}

### 无需标注的安全性

```klang
struct Node {{ v: i64, left: Node? }}

fn main() {{
    var root = Node {{ v: 1, .. }};
    {{
        var child = Node {{ v: 2, .. }};
        root.left .= child;          // child 到下一个右花括号结束
    }}
}}
```

<pre class="k-bbb-term"><span class="k-bbb-tloc">demo.k:7:</span> <span class="k-bbb-terr">error:</span> storing a reference rooted at child, which does not outlive the destination (§9.2)</pre>

没有生命周期语法、没有借用规则，也没有 `unsafe`。编译器会自动推导每个引用的根源所在，一旦引用可能比宿主活得更久就直接拒绝编译；多个引用同时指向同一对象则完全允许。

{root_vs}

### 杜绝空指针解引用

```klang
struct Node {{ key: i32, left: Node? }}

fn main() {{
    var a = Node {{ key: 1, .. }};
    let n = a.left;                   // Node? 可能为空
    if n {{ print(n.key); }}            // 在 if 内部，n 是 Node&
    print(n.key);                     // 在外部，n 尚未经过检查
}}
```

<pre class="k-bbb-term"><span class="k-bbb-tloc">null.k:7:</span> <span class="k-bbb-terr">error:</span> optional value must be narrowed (if/guard/assert) before use</pre>

除非类型明确声明，否则引用永远不为空。`Node?` 在使用前必须先经由 `if`、`guard` 或 `assert` 收窄检查，而在检查分支内部它就是普通引用。

{null_vs}

### 整数行为完全忠于源码

```klang
fn main() {{
    let a: u8 = 200;
    let b: u8 = 100;
    print(a + b);                 // 8 位加法：回绕为 44
    print(-7 % 3);                // % 为欧几里得取模：2
    var big: i32 = 2147483647;
    big += 1;                     // 有符号溢出
    print(big);
}}
```

<div class="k-bbb-termgrid">
  <div><div class="k-bbb-tlabel">发布构建：有符号溢出回绕</div><pre class="k-bbb-term">44
2
-2147483648</pre></div>
  <div><div class="k-bbb-tlabel">使用 --debug 构建：直接中止</div><pre class="k-bbb-term">44
2
klang runtime <span class="k-bbb-terr">error:</span> integer overflow (debug): 2147483647 + 1 at i32 (ints.k:7)</pre></div>
</div>

算术运算按操作数自身的位宽执行，较窄的类型可自动拓宽，不用 `as` 绝不缩窄；混用 `u32` 与 `i32` 会直接报编译错误。`%` 采用欧几里得取模，因此 `x % n` 永远是长度为 `n` 的数组的有效索引，而除以零总是中止运行。

```klang
fn main() {{
    let x: u32 = 1;
    let y: i32 = 2;
    print(x + y);
}}
```

<pre class="k-bbb-term"><span class="k-bbb-tloc">mixed.k:4:</span> <span class="k-bbb-terr">error:</span> operands of + have no common type: u32 and i32 (convert one with `as`)</pre>

{int_vs}

## 4. 按实际所存内容计费的链接与枚举

### 带两个链接的树节点只需 12 字节

```klang
struct Node {{ key: i32, left: Node&<u32>?, right: Node&<u32>? }}
```

{links_fig}

{links_vs}

{records_chart}

### 枚举只占各自实际内容的大小

```klang
enum Shape {{ Circle {{ r: f64 }}, Rect {{ w: f64, h: f64 }}, Dot }}
```

{enums_fig}

{enums_vs}

## 5. 运行速度如何

仓库的基准测试套件（[`bench/results.md`](../../bench/results.html)）包含 16 个程序，每个都分别用 K、C++ 和 Rust 实现并校验输出完全一致。每次计时覆盖完整流程，从生成输入到清理退出。

{vs_rust_chart}

{bintrees_chart}

## 6. 速度从何而来

K 会编译成 C，因此 C 程序员手工也能写出这些布局；区别在于 K 把这些紧凑布局设为默认选择，并由编译器静态校验安全。即便面对已经使用 arena 和平坦偏移的 C++，K 仍保持 1.26× 的领先。

{mechs_html}

## 7. 开箱即得的特性

{extras_html}

## 8. 它对你的要求

{costs_html}

## 9. 延伸阅读

- [10 分钟快速上手](quickstart.html)：安装工具链并运行第一个 K 程序。
- [零基础入门教程](tutorial.html)：通过实例循序渐进掌握数据栈、数组族、引用根与并发。
- [C++ 与 Rust 迁移指南](cpp_rust_guide.html)：将熟悉的系统编程模式一一对应到惯用 K。
- [语言参考手册](reference.html) · [形式化语言规范](k_spec.html) · [35 个实战示例](samples.html)
"""
    else:
        return f"""# {title}

{lead}

```klang
var words: u8[][>..] = [];
for i in 5 {{ words.push(str("word", i)); }}
```

{hero_vs}

{stack_fig}

{kpi_html}

## 1. Arrays Chosen by How Their Size Behaves

K has no single array type. Apart from slices, every array below is "metadata followed immediately by elements"—inline and contiguous, with no pointer to a separate allocation. A slice is a zero-copy view over any of them. Click any card below to inspect its exact byte strip and test `push` / `slice`.

{fam_fig}

Strings are just `u8` arrays: `u8[>..]` builds a string, `u8[]` stores a finished string, `u8[..16]` embeds a short string directly inside a struct, and `u8[:]` views bytes owned elsewhere.

## 2. Nested Data Stays Inline

A record containing strings and lists is itself one contiguous run of bytes. The order below—a customer name and two line items—compiles to **29 bytes** with zero pointers and zero heap allocations.

```klang
struct Item  {{ sku: u8[varint], qty: varint, cents: varint }}
struct Order {{ id: varint, customer: u8[varint], items: Item[varint] }}

book.push(Order {{ id: 1001, customer: "alice",
                  items: [Item {{ sku: "SKU-441", qty: 2, cents: 1999 }},
                          Item {{ sku: "SKU-7", qty: 1, cents: 500 }}] }});
```

{order_chart}

{order_fig}

## 3. References Stay Valid, Proved by the Compiler

### Growth Never Moves Existing Data

```klang
var items: Item[>..] = [];
let first .= items.push(Item {{ 1, 0.5 }});       // reference to element 0
for i: i32 in 2..1000001 {{ items.push(Item {{ i, 0.0 }}); }}
first.weight = 99.5;                            // still valid
print(items.len, " items, first is ", items[0]);
```

<pre class="k-bbb-term">1000000 items, first is Item {{ 1, 99.5 }}</pre>

`push` returns a reference to the new element. Because `std::vector` and `Vec` may reallocate on growth, C++ and Rust cannot offer this guarantee.

{push_vs}

### Safety Without Lifetime Annotations

```klang
struct Node {{ v: i64, left: Node? }}

fn main() {{
    var root = Node {{ v: 1, .. }};
    {{
        var child = Node {{ v: 2, .. }};
        root.left .= child;          // child ends at the closing brace
    }}
}}
```

<pre class="k-bbb-term"><span class="k-bbb-tloc">demo.k:7:</span> <span class="k-bbb-terr">error:</span> storing a reference rooted at child, which does not outlive the destination (§9.2)</pre>

No lifetime syntax, no borrow rules, and no `unsafe`. The compiler tracks every reference back to its owning root and rejects any assignment that could outlive it; aliasing multiple references to the same value is completely allowed.

{root_vs}

### No Null Pointer Dereferences

```klang
struct Node {{ key: i32, left: Node? }}

fn main() {{
    var a = Node {{ key: 1, .. }};
    let n = a.left;                   // Node? may be null
    if n {{ print(n.key); }}            // inside if, n is Node&
    print(n.key);                     // outside, n is unchecked
}}
```

<pre class="k-bbb-term"><span class="k-bbb-tloc">null.k:7:</span> <span class="k-bbb-terr">error:</span> optional value must be narrowed (if/guard/assert) before use</pre>

References are non-null unless declared with `?`. A `Node?` must be narrowed by `if`, `guard`, or `assert` before use—inside the guarded branch it is an ordinary non-null reference.

{null_vs}

### Integers Do What the Source Says

```klang
fn main() {{
    let a: u8 = 200;
    let b: u8 = 100;
    print(a + b);                 // 8-bit add: wraps to 44
    print(-7 % 3);                // Euclidean modulo: 2
    var big: i32 = 2147483647;
    big += 1;                     // signed overflow
    print(big);
}}
```

<div class="k-bbb-termgrid">
  <div><div class="k-bbb-tlabel">Release build: signed overflow wraps</div><pre class="k-bbb-term">44
2
-2147483648</pre></div>
  <div><div class="k-bbb-tlabel">Built with --debug: aborts immediately</div><pre class="k-bbb-term">44
2
klang runtime <span class="k-bbb-terr">error:</span> integer overflow (debug): 2147483647 + 1 at i32 (ints.k:7)</pre></div>
</div>

Arithmetic executes at the operands' own width; narrower types widen automatically without silent narrowing, and mixing `u32` with `i32` is a compile error. `%` is Euclidean modulo so `x % n` is always a valid index into an `n`-element array, and division by zero always aborts.

```klang
fn main() {{
    let x: u32 = 1;
    let y: i32 = 2;
    print(x + y);
}}
```

<pre class="k-bbb-term"><span class="k-bbb-tloc">mixed.k:4:</span> <span class="k-bbb-terr">error:</span> operands of + have no common type: u32 and i32 (convert one with `as`)</pre>

{int_vs}

## 4. Links & Enums That Pay Only for What They Hold

### A Tree Node with Two Links in 12 Bytes

```klang
struct Node {{ key: i32, left: Node&<u32>?, right: Node&<u32>? }}
```

{links_fig}

{links_vs}

{records_chart}

### Enums Take Only Each Variant's Actual Size

```klang
enum Shape {{ Circle {{ r: f64 }}, Rect {{ w: f64, h: f64 }}, Dot }}
```

{enums_fig}

{enums_vs}

## 5. How Fast Is It

The benchmark suite ([`bench/results.md`](../bench/results.html)) contains 16 complete programs written in K, C++, and safe Rust with output-verified parity, timed end-to-end from input generation through cleanup.

{vs_rust_chart}

{bintrees_chart}

## 6. Where the Speed Comes From

K compiles to C, so a C programmer could hand-write these layouts; the difference is that K makes compact contiguous layouts the default and verifies safety statically. Even against arena-tuned C++, K stays 1.26× faster.

{mechs_html}

## 7. Out of the Box

{extras_html}

## 8. What It Asks of You

{costs_html}

## 9. Further Reading

- [Tutorial](tutorial.html): Step-by-step introduction by example.
- [C++ & Rust Migration Guide](K%20for%20C++%20and%20Rust%20Programmers%20Translating%20Common%20Patterns.html): Side-by-side translations of common systems patterns into idiomatic K.
- [Language Reference](reference.html) · [Language Specification](k_spec.html) · [35 Sample Programs](../samples/index.html)
"""
