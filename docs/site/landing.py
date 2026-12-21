"""Clean, restrained, 100% pure K Language landing page generator in KUI style."""
import html


def _t(zh, zh_text, en_text):
    return zh_text if zh else en_text


def _reel(zh):
    native_svg = '<path d="M6 8.5 11.5 13 6 17.5M13.5 17.5h6.5"/><rect x="3" y="4" width="20" height="18" rx="3"/>'
    wasi_svg = '<path d="m13 3-8.5 4.8v9.4L13 22l8.5-4.8V7.8L13 3Z"/><path d="M13 12.5 4.5 7.8M13 12.5l8.5-4.7M13 12.5V22"/>'
    jit_svg = '<path d="M14.5 3 6 14h6l-1.5 9L20 11.5h-6L14.5 3Z"/>'
    items = [
        ("native", native_svg, _t(zh, "原生 C/LTO", "native C/LTO")),
        ("wasi", wasi_svg, _t(zh, "WASI 模块", "WASI modules")),
        ("jit", jit_svg, _t(zh, "TinyCC 直跑", "TinyCC JIT")),
    ]
    tickets = []
    for idx, (mode, glyph, label) in enumerate(items):
        slot = 0 if idx == 0 else (1 if idx == 1 else -1)
        tickets.append(
            f'<span class="k-ticket k-ticket--{mode}" data-target-mode="{mode}" data-slot="{slot}">'
            f'<span class="k-ticket-tile"><svg width="24" height="24" viewBox="0 0 26 26" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">{glyph}</svg></span>'
            f'<span>{html.escape(label)}</span></span>'
        )
    return (
        '<span class="k-reel" data-k-reel role="button" tabindex="0" '
        f'aria-label="{_t(zh, "点击切换编译目标", "Click to cycle compile target")}">'
        f'<span class="k-aperture">{"".join(tickets)}</span>'
        '</span>'
    )


def render_guide_bot(root, zh, is_home=True):
    return ""


def render_landing(root, zh):
    unix_cmd = "curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | sh"
    win_cmd = "irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex"
    wasi_cmd = "k build --target wasm32-wasip1 hello.k -o build/hello.wasm"

    docs_href = f"{root}docs/zh/index.html" if zh else f"{root}docs/index.html"
    start_href = f"{root}docs/zh/quickstart.html" if zh else f"{root}docs/tutorial.html"
    tut_href = f"{root}docs/zh/tutorial.html" if zh else f"{root}docs/tutorial.html"
    cookbook_href = f"{root}docs/zh/cookbook.html" if zh else f"{root}docs/cookbook.html"
    effective_href = f"{root}docs/zh/effective_k.html" if zh else f"{root}docs/effective_k.html"
    fv_href = f"{root}docs/zh/formal_verification.html" if zh else f"{root}docs/formal_verification.html"
    ref_href = f"{root}docs/zh/reference.html" if zh else f"{root}docs/reference.html"
    stdlib_href = f"{root}docs/zh/stdlib.html" if zh else f"{root}docs/stdlib.html"
    bench_href = f"{root}docs/zh/bench/summary.html" if zh else f"{root}bench/summary.html"
    samples_href = f"{root}docs/zh/samples.html" if zh else f"{root}samples/index.html"

    gateway_cards = [
        (_t(zh, "原生数学形式化验证", "Native Formal Verification"), fv_href,
         _t(zh, "零外部依赖纯 K 定理证明器（k verify）：契约、无溢出 nowrap、循环/递归归纳、ghost 与无竞态 par for。", "Zero-dependency pure-K prover (k verify): contracts, nowrap, inductive loops/recursion, ghost, and race-free par for.")),
        (_t(zh, "生产实战手册", "Production Cookbook"), cookbook_href,
         _t(zh, "全部通过编译器实跑校验的 HTTP/TLS 1.3、SQL 连接池、PKCS#8 PKI 与 CLI 配方。", "Compiler-verified recipes for HTTP/TLS 1.3, SQL pools, PKCS#8 PKI, tracing, and CLIs.")),
        (_t(zh, "惯用 K 最佳实践", "Effective K"), effective_href,
         _t(zh, "调用方缓冲区、UFCS 链式构建器、错误处理矩阵与 checkfree/abortfree 安全工程规范。", "Idiomatic K engineering guide for buffers, UFCS builders, error handling, and checkfree/abortfree.")),
        (_t(zh, "153 标准库与 35 示例", "153 Stdlib & 35 Samples"), stdlib_href,
         _t(zh, "零外部依赖纯 K 标准库全量索引，以及可直接 k run 的 35 个完整程序。", "All 153 zero-dependency pure-K stdlib modules plus 35 runnable sample programs.")),
    ]
    gateway_html = "".join(
        f'<a class="k-gateway-card" href="{href}">'
        f'<strong>{html.escape(title)} <span aria-hidden="true">→</span></strong>'
        f'<p>{html.escape(desc)}</p></a>'
        for title, href, desc in gateway_cards
    )

    return f"""<div class="k-landing-page k-landing-clean">
  <section class="k-cover k-cover--clean" aria-labelledby="k-cover-title">
    <div class="k-hero-copy">
      <h1 id="k-cover-title">
        <span class="k-title-prefix">{_t(zh, "内存安全的系统速度，编译至", "Zero-GC systems speed for")}</span>
        {_reel(zh)}
      </h1>
      <p class="k-lead" id="k-cover-lead">{_t(zh, "100% 纯 K 自举、零 C++、无 GC 停顿的内存安全系统编程语言。内置零外部依赖纯 K 数学形式化证明器（k verify），编译期静态证明生命周期、无越界、无溢出与无竞态并行，自带 153 个纯 K 标准库模块。", "A 100% pure-K self-hosted, zero-C++, zero-GC memory-safe systems language with a built-in zero-dependency mathematical theorem prover (k verify), compile-time lifetime/bounds/overflow/race-free proofs, and 153 pure-K stdlib modules.")}</p>

      <div class="k-cta-row">
        <a class="k-cover-btn k-cover-btn--primary" href="{start_href}">{_t(zh, "快速开始", "Get Started")} <span aria-hidden="true">→</span></a>
        <a class="k-cover-btn k-cover-btn--secondary" href="{docs_href}">{_t(zh, "浏览全部文档", "Documentation")}</a>
      </div>
    </div>

    <div class="k-agent-row">
      <div class="k-cmd-dock" role="region" aria-label="{_t(zh, "快速安装与编译命令", "Quick install and build commands")}">
        <div class="k-cmd-tabs" role="tablist">
          <button type="button" class="k-cmd-tab" aria-selected="true" data-cmd-target="native" data-cmd="{html.escape(unix_cmd)}">macOS / Linux</button>
          <button type="button" class="k-cmd-tab" aria-selected="false" data-cmd-target="native" data-cmd="{html.escape(win_cmd)}">Windows</button>
          <button type="button" class="k-cmd-tab" aria-selected="false" data-cmd-target="native" data-cmd="k verify --json app.k &amp;&amp; k claims --json app.k">k verify</button>
          <button type="button" class="k-cmd-tab" aria-selected="false" data-cmd-target="wasi" data-cmd="{html.escape(wasi_cmd)}">WASI .wasm</button>
          <button type="button" class="k-cmd-tab" aria-selected="false" data-cmd-target="jit" data-cmd="k check hello.k &amp;&amp; k run hello.k">TinyCC JIT</button>
        </div>
        <div class="k-cmd-bar">
          <span class="k-cmd-prompt" aria-hidden="true">$</span>
          <code class="k-cmd-code" id="k-hero-cmd">{html.escape(unix_cmd)}</code>
          <button type="button" class="k-cmd-copy" id="k-hero-cmd-copy" data-en="Copy" data-zh="复制">{_t(zh, "复制", "Copy")}</button>
        </div>
      </div>
    </div>
  </section>

  <!-- Core Primitives -->
  <section class="k-section k-bounds" id="k-specimens" aria-labelledby="k-specimens-heading">
    <div class="k-section-head">
      <div>
        <h2 id="k-specimens-heading">{_t(zh, "四项核心机制", "Four core primitives")}</h2>
        <p class="k-section-note">{_t(zh, "无 GC 停顿、无繁琐生命周期标注，内置零依赖数学形式化证明器与静态无竞态并行，一套源码覆盖原生二进制、WASI 与即时运行。", "No GC pauses, no lifetime annotations — built-in zero-dependency formal verification and race-free parallelism across native binaries, WASI, and instant JIT.")}</p>
      </div>
      <a class="k-more-link" href="{docs_href}">{_t(zh, "文档总览", "All documentation")} <span aria-hidden="true">→</span></a>
    </div>

    <div class="k-clean-pillars">
      <article class="k-pillar-card">
        <div class="k-pillar-head">
          <span class="k-pillar-icon" aria-hidden="true">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3 3 8l9 5 9-5-9-5Z"/><path d="m3 12.5 9 5 9-5"/><path d="m3 17 9 5 9-5"/></svg>
          </span>
          <h3><a href="{tut_href}">{_t(zh, "地址稳定数据栈", "Address-stable data stacks")} <span aria-hidden="true">→</span></a></h3>
        </div>
        <p>{_t(zh, "变长容器与可变模式枚举直接按真实载荷紧凑排列在数据栈上，作用域退出时单指令 O(1) 回收，配合 defer / errdefer / using 实现确定性清理。", "Growable slices and inline enums live on address-stable data stacks that rewind in O(1) at scope exit with deterministic defer / errdefer / using cleanup.")}</p>
      </article>
      <article class="k-pillar-card">
        <div class="k-pillar-head">
          <span class="k-pillar-icon" aria-hidden="true">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2.5 4.5 5.8v5.7c0 5.1 3.2 9.4 7.5 10.5 4.3-1.1 7.5-5.4 7.5-10.5V5.8L12 2.5Z"/><path d="m9 12.2 2 2 4.2-4.4"/></svg>
          </span>
          <h3><a href="{fv_href}">{_t(zh, "零依赖原生数学证明（k verify）", "Zero-dependency formal prover (k verify)")} <span aria-hidden="true">→</span></a></h3>
        </div>
        <p>{_t(zh, "内置纯 K 数学定理证明器，执行三阶段自闭环检测（Vacuous / Weak-Spec / SMT-Verified），支持循环与良基递归归纳、struct invariant、无负载 enum 状态机、--freeze 防削弱锁与 C11 --emit-bmc。", "Built-in pure-K theorem prover with 3-phase fail-closed verification (Vacuous / Weak-Spec / SMT-Verified), inductive loops & recursion, struct invariants, enum state machines, --freeze locks, and C11 --emit-bmc.")}</p>
      </article>
      <article class="k-pillar-card">
        <div class="k-pillar-head">
          <span class="k-pillar-icon" aria-hidden="true">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="6" width="12" height="12" rx="2.5"/><path d="M9.5 2.5v3.5M14.5 2.5v3.5M9.5 18v3.5M14.5 18v3.5M2.5 9.5H6M2.5 14.5H6M18 9.5h3.5M18 14.5h3.5"/><path d="M9.5 10h5M9.5 14h5"/></svg>
          </span>
          <h3><a href="{fv_href}">{_t(zh, "安全契约阶梯与无竞态 par for", "Safety ladder & race-free par for")} <span aria-hidden="true">→</span></a></h3>
        </div>
        <p>{_t(zh, "逐级声明 checkfree / abortfree / total / nowrap 与文件级 default nowrap;，零运行时开销 ghost 证明块，以及静态证明无数据竞争的 par for（自动生成 OpenMP / Clang / GCC 并行向量化指令）。", "Climb checkfree / abortfree / total / nowrap and module-wide default nowrap;, zero-cost ghost proof blocks, and statically proven race-free par for emitting OpenMP / Clang / GCC pragmas.")}</p>
      </article>
      <article class="k-pillar-card">
        <div class="k-pillar-head">
          <span class="k-pillar-icon" aria-hidden="true">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="m12 2.8-8.2 4.6v9.2L12 21.2l8.2-4.6V7.4L12 2.8Z"/><path d="M12 12 3.8 7.4M12 12l8.2-4.6M12 12v9.2"/></svg>
          </span>
          <h3><a href="{stdlib_href}">{_t(zh, "153 个零依赖纯 K 标准库", "153 pure-K stdlib modules")} <span aria-hidden="true">→</span></a></h3>
        </div>
        <p>{_t(zh, "开箱内置 HTTP/1.1/H2、RFC 8446 TLS 1.3、现代密码学与 PKI、SQL 连接池、结构化 async/task_scope 与 W3C 追踪，全量通过四端 100.00% 覆盖率门禁与 24 条 Z3 + TLA+ 元证明。", "Batteries-included HTTP/1.1/H2, RFC 8446 TLS 1.3, modern crypto & PKI, SQL pools, structured async/task_scope, and tracing — backed by a 100% 4-OS coverage gate and 28 Z3 + TLA+ meta-proofs.")}</p>
      </article>
    </div>
  </section>

  <!-- Live Typing Syntax & Capabilities Showcase -->
  <section class="k-section k-bounds" id="k-type-showcase" aria-labelledby="k-type-heading">
    <div class="k-section-head">
      <div>
        <h2 id="k-type-heading">{_t(zh, "边敲边看：K 语言语法与最新原生能力", "Type & see: K syntax & latest native capabilities")}</h2>
        <p class="k-section-note">{_t(zh, "点击下方主题章节，通过逐字打字动效与实时语法高亮，直观感受 K 的数学形式化证明、无溢出契约、无竞态并行与现代系统语法。", "Select any chapter to watch live syntax-highlighted typing paired with real compiler & prover verification output.")}</p>
      </div>
      <a class="k-more-link" href="{fv_href}">{_t(zh, "阅读形式化验证指南", "Formal Verification Guide")} <span aria-hidden="true">→</span></a>
    </div>

    <div class="k-type-toolbar">
      <div class="k-pill-tabs k-type-tabs" role="tablist" aria-label="{_t(zh, "K 语言能力章节", "K capability chapters")}">
        <button type="button" class="k-pill-tab k-type-tab" data-type-chapter="verify" aria-pressed="true">{_t(zh, "1. k verify 归纳证明", "1. k verify Proofs")}</button>
        <button type="button" class="k-pill-tab k-type-tab" data-type-chapter="nowrap" aria-pressed="false">{_t(zh, "2. nowrap 与良基递归", "2. nowrap & Recursion")}</button>
        <button type="button" class="k-pill-tab k-type-tab" data-type-chapter="parfor" aria-pressed="false">{_t(zh, "3. 无竞态 par for", "3. Race-Free par for")}</button>
        <button type="button" class="k-pill-tab k-type-tab" data-type-chapter="statemachine" aria-pressed="false">{_t(zh, "4. 不变量与状态机", "4. Invariants & Enums")}</button>
        <button type="button" class="k-pill-tab k-type-tab" data-type-chapter="modern" aria-pressed="false">{_t(zh, "5. 现代系统语法", "5. Modern Systems")}</button>
      </div>
      <div class="k-type-controls">
        <button type="button" class="k-mini-btn" id="k-type-replay">{_t(zh, "重播打字", "Replay")}</button>
        <button type="button" class="k-mini-btn" id="k-type-skip">{_t(zh, "显示全文", "Show Full")}</button>
        <button type="button" class="k-mini-btn" id="k-type-auto" aria-pressed="true">{_t(zh, "自动轮播", "Auto")}</button>
      </div>
    </div>

    <div class="k-type-stage">
      <div class="k-code-card k-type-editor">
        <div class="k-code-card-bar">
          <div class="k-type-file-wrap">
            <span class="k-type-dots" aria-hidden="true"><i></i><i></i><i></i></span>
            <span id="k-type-filename">binary_search.k</span>
          </div>
          <span class="k-code-tag" id="k-type-lang-tag">K · typing...</span>
        </div>
        <div class="k-type-code-shell">
          <div class="k-type-gutter" id="k-type-gutter" aria-hidden="true">1</div>
          <pre class="k-live-pre k-type-pre"><code id="k-type-code"></code><span class="k-type-caret" id="k-type-caret" aria-hidden="true"></span></pre>
        </div>
      </div>

      <div class="k-type-side">
        <div class="k-diag-console k-type-term">
          <div class="k-code-card-bar">
            <span id="k-type-cmd">$ k verify --json binary_search.k</span>
            <span class="k-diag-pill k-diag-pill--ok" id="k-type-verdict">{_t(zh, "等待输入…", "Typing…")}</span>
          </div>
          <div class="k-diag-body k-type-term-body" id="k-type-term-out"></div>
        </div>
        <div class="k-type-meta-card">
          <p class="k-type-desc" id="k-type-desc"></p>
          <div class="k-type-chips" id="k-type-chips"></div>
        </div>
      </div>
    </div>
  </section>

  <!-- Live Compiler & Stdlib Workbench -->
  <section class="k-section k-bounds" id="k-live-studio" aria-labelledby="k-studio-heading">
    <div class="k-section-head">
      <div>
        <h2 id="k-studio-heading">{_t(zh, "交互推演数据栈、编译检查与标准库", "Interactive compiler & stdlib workbench")}</h2>
        <p class="k-section-note">{_t(zh, "单步观察数据栈 O(1) 回退、引用逃逸拦截、checkfree 汇编消除与纯 K 生产标准库。", "Step through O(1) stack rewind, escape diagnostics, checkfree codegen, and pure-K production stdlib modules.")}</p>
      </div>
      <a class="k-more-link" href="{cookbook_href}">{_t(zh, "打开生产实战手册", "Open Cookbook")} <span aria-hidden="true">→</span></a>
    </div>

    <div class="k-live-toolbar">
      <div class="k-pill-tabs" data-k-pill-bar="studio" role="tablist" aria-label="{_t(zh, "编译器交互视图", "Interactive compiler views")}">
        <span class="k-pill-indicator" aria-hidden="true"></span>
        <button type="button" class="k-pill-tab" data-studio-tab="stack" aria-pressed="true">{_t(zh, "数据栈回退", "Data Stack")}</button>
        <button type="button" class="k-pill-tab" data-studio-tab="verify" aria-pressed="false">{_t(zh, "k verify 证明", "k verify")}</button>
        <button type="button" class="k-pill-tab" data-studio-tab="lifetime" aria-pressed="false">{_t(zh, "生命周期检查", "Lifetimes")}</button>
        <button type="button" class="k-pill-tab" data-studio-tab="bce" aria-pressed="false">{_t(zh, "checkfree", "checkfree")}</button>
        <button type="button" class="k-pill-tab" data-studio-tab="stdlib" aria-pressed="false">{_t(zh, "纯 K 标准库", "Pure-K Stdlib")}</button>
      </div>
    </div>

    <div class="k-live-shell" id="k-studio-shell">
      <div class="k-studio-pane" data-studio-pane="stack">
        <div class="k-pane-head">
          <div class="k-step-pills" id="k-stack-steps">
            <button type="button" class="k-step-pill" data-stack-step="0" aria-pressed="true">{_t(zh, "1. 根帧", "1. Root")}</button>
            <button type="button" class="k-step-pill" data-stack-step="1" aria-pressed="false">{_t(zh, "2. 进入作用域", "2. Enter Scope")}</button>
            <button type="button" class="k-step-pill" data-stack-step="2" aria-pressed="false">{_t(zh, "3. 原位增长", "3. Grow Slice")}</button>
            <button type="button" class="k-step-pill" data-stack-step="3" aria-pressed="false">{_t(zh, "4. O(1) 回退", "4. O(1) Rewind")}</button>
          </div>
          <div class="k-pane-actions">
            <button type="button" class="k-mini-btn" id="k-stack-grow">+ 16 KB</button>
            <button type="button" class="k-mini-btn" id="k-stack-auto" aria-pressed="false">{_t(zh, "自动", "Auto")}</button>
            <button type="button" class="k-mini-btn k-mini-btn--solid" id="k-stack-next">{_t(zh, "下一步 →", "Step →")}</button>
          </div>
        </div>
        <div class="k-studio-split">
          <div class="k-code-card">
            <div class="k-code-card-bar"><span>request_batch.k</span><span class="k-code-tag" id="k-stack-line-tag">line 2 · frame #0</span></div>
            <div class="k-sim-lines" id="k-stack-code">
              <div class="k-sim-line" data-line="0"><i>1</i><span><b class="kw">fn</b> <b>serve_batch</b>(packets: <b class="kw">const</b> <em class="ty">Packet</em>[:]) -&gt; <em class="ty">Summary</em> {{</span></div>
              <div class="k-sim-line is-active" data-line="0"><i>2</i><span>    <b class="kw">var</b> out = <em class="ty">Summary</em> {{ .. }};</span></div>
              <div class="k-sim-line" data-line="1"><i>3</i><span>    <b class="kw">for</b> pkt <b class="kw">in</b> packets {{</span></div>
              <div class="k-sim-line" data-line="1"><i>4</i><span>        <b class="kw">var</b> tokens: <em class="ty">Token</em>[&gt;..] = parse_batch(pkt);</span></div>
              <div class="k-sim-line" data-line="2"><i>5</i><span>        expand_macros(tokens, pkt);</span></div>
              <div class="k-sim-line" data-line="2"><i>6</i><span>        out.bytes += tokens.len;</span></div>
              <div class="k-sim-line" data-line="3"><i>7</i><span>    }} <em class="cm">// SP rewinds in O(1), 0 free()</em></span></div>
              <div class="k-sim-line" data-line="0"><i>8</i><span>    <b class="kw">return</b> out;</span></div>
              <div class="k-sim-line" data-line="0"><i>9</i><span>}}</span></div>
            </div>
          </div>

          <div class="k-mem-stage">
            <div class="k-mem-track-card">
              <div class="k-mem-head">
                <strong>{_t(zh, "地址稳定数据栈", "Address-Stable Data Stack")}</strong>
                <span class="k-sp-badge" id="k-sp-readout">SP = 0x02000 · 8 KB</span>
              </div>
              <div class="k-stack-bar" id="k-stack-bar">
                <div class="k-stack-seg k-stack-seg--root" style="width:20%"><span>#0 out · 8K</span></div>
                <div class="k-stack-seg k-stack-seg--scope" id="k-seg-scope" style="width:0%"><span>#1 tokens · 24K</span></div>
                <div class="k-stack-seg k-stack-seg--grow" id="k-seg-grow" style="width:0%"><span id="k-seg-grow-lbl">+16K grow</span></div>
                <div class="k-sp-cursor" id="k-sp-cursor" style="left:20.5%"><i>SP</i></div>
              </div>
              <div class="k-mem-stats">
                <div><span>{_t(zh, "堆分配", "Heap allocs")}</span><strong>0 / 0</strong></div>
                <div><span>{_t(zh, "GC 停顿", "GC pauses")}</span><strong>0.00 ms</strong></div>
                <div><span>{_t(zh, "回收开销", "Rewind cost")}</span><strong id="k-rewind-cost">{_t(zh, "1 条指令", "1 insn")}</strong></div>
              </div>
            </div>

            <div class="k-mem-track-card k-mem-track-card--muted">
              <div class="k-mem-head">
                <span>{_t(zh, "对比：传统堆分配 / GC", "Contrast: Heap / GC")}</span>
                <span class="k-heap-badge" id="k-heap-status">{_t(zh, "142 次离散分配", "142 scattered allocs")}</span>
              </div>
              <div class="k-heap-grid" id="k-heap-grid" aria-hidden="true">
                <i class="on"></i><i></i><i class="on"></i><i class="frag"></i><i class="on"></i><i></i><i class="on"></i><i class="on"></i><i class="frag"></i><i></i><i class="on"></i><i class="frag"></i><i class="on"></i><i></i><i class="on"></i><i class="frag"></i><i class="on"></i><i class="on"></i>
              </div>
              <p class="k-mem-caption" id="k-stack-narr">{_t(zh, "点击「下一步 →」观察数据栈的原位增长与单指令回退。", "Click Step to inspect in-place growth and single-instruction rewind.")}</p>
            </div>
          </div>
        </div>
      </div>

      <div class="k-studio-pane" data-studio-pane="verify" hidden>
        <div class="k-pane-head">
          <div class="k-step-pills">
            <button type="button" class="k-step-pill" data-vf-case="bsearch" aria-pressed="true">{_t(zh, "二分查找 + ghost", "Binary Search + ghost")}</button>
            <button type="button" class="k-step-pill" data-vf-case="recursion" aria-pressed="false">{_t(zh, "良基归纳递归", "Inductive Recursion")}</button>
            <button type="button" class="k-step-pill" data-vf-case="nowrap_par" aria-pressed="false">{_t(zh, "nowrap + par for", "nowrap + par for")}</button>
          </div>
          <span class="k-diag-pill k-diag-pill--ok" id="k-vf-badge">{_t(zh, "SMT-Verified · 0 外部依赖", "SMT-Verified · 0 External Deps")}</span>
        </div>
        <div class="k-studio-split">
          <div class="k-code-card">
            <div class="k-code-card-bar"><span id="k-vf-file">binary_search.k</span><span class="k-code-tag">builtin pure-K prover</span></div>
            <pre class="k-live-pre" id="k-vf-code"></pre>
          </div>
          <div class="k-diag-stage">
            <div class="k-diag-console">
              <div class="k-code-card-bar"><span id="k-vf-cmd">$ k verify --json binary_search.k</span><span class="k-code-tag" id="k-vf-status-tag">EXIT 0</span></div>
              <div class="k-diag-body" id="k-vf-output"></div>
            </div>
            <div class="k-root-graph" id="k-vf-note"></div>
          </div>
        </div>
      </div>

      <div class="k-studio-pane" data-studio-pane="lifetime" hidden>
        <div class="k-pane-head">
          <div class="k-step-pills">
            <button type="button" class="k-step-pill" data-lt-case="safe" aria-pressed="true">{_t(zh, "合法值提交", "Safe Commit")}</button>
            <button type="button" class="k-step-pill" data-lt-case="escape" aria-pressed="false">{_t(zh, "拦截引用逃逸 (E0312)", "Escape Rejection (E0312)")}</button>
            <button type="button" class="k-step-pill" data-lt-case="async" aria-pressed="false">{_t(zh, "异步挂起帧", "Async Frame")}</button>
          </div>
          <span class="k-diag-pill k-diag-pill--ok" id="k-lt-badge">{_t(zh, "k check · 通过", "k check · PASS")}</span>
        </div>
        <div class="k-studio-split">
          <div class="k-code-card">
            <div class="k-code-card-bar"><span id="k-lt-file">lifetime_commit.k</span><span class="k-code-tag">semantic-checker</span></div>
            <pre class="k-live-pre" id="k-lt-code"></pre>
          </div>
          <div class="k-diag-stage">
            <div class="k-diag-console">
              <div class="k-code-card-bar"><span>$ k check --explain-roots</span><span class="k-code-tag" id="k-lt-status-tag">EXIT 0</span></div>
              <div class="k-diag-body" id="k-lt-output"></div>
            </div>
            <div class="k-root-graph" id="k-lt-graph"></div>
          </div>
        </div>
      </div>

      <div class="k-studio-pane" data-studio-pane="bce" hidden>
        <div class="k-pane-head">
          <div class="k-step-pills">
            <button type="button" class="k-step-pill" data-bce-mode="on" aria-pressed="true">{_t(zh, "开启 checkfree", "checkfree ON")}</button>
            <button type="button" class="k-step-pill" data-bce-mode="off" aria-pressed="false">{_t(zh, "常规越界检查", "Runtime Traps")}</button>
          </div>
          <span class="k-diag-pill k-diag-pill--ok" id="k-bce-badge">{_t(zh, "0 条越界分支", "0 bounds traps")}</span>
        </div>
        <div class="k-studio-split">
          <div class="k-code-card">
            <div class="k-code-card-bar"><span>graph_csr_bfs.k</span><span class="k-code-tag">bench/graph-csr</span></div>
            <pre class="k-live-pre" id="k-bce-kcode"></pre>
          </div>
          <div class="k-code-card">
            <div class="k-code-card-bar"><span id="k-bce-target-title">Inner Loop (Clang -O3 --lto)</span><span class="k-code-tag" id="k-bce-insn-tag">4 insns / edge</span></div>
            <pre class="k-live-pre k-asm-pre" id="k-bce-asm"></pre>
          </div>
        </div>
      </div>

      <div class="k-studio-pane" data-studio-pane="stdlib" hidden>
        <div class="k-pane-head">
          <div class="k-step-pills">
            <span class="k-cordis-lock-pill">{_t(zh, "153 个零外部依赖纯 K 模块", "153 zero-dependency pure-K modules")}</span>
            <span class="k-cordis-gen-pill">{_t(zh, "100% 覆盖率门禁 + Z3 / TLA+", "100% coverage gate + Z3 / TLA+")}</span>
          </div>
          <div class="k-pane-actions">
            <button type="button" class="k-mini-btn k-mini-btn--solid" id="k-cordis-swap">{_t(zh, "热切换 TCP 流提供方 v1 → v2", "Hot-swap TCP stream provider v1 → v2")}</button>
            <button type="button" class="k-mini-btn" id="k-cordis-fault">{_t(zh, "模拟坏版本自动回滚", "Simulate Bad Digest Rollback")}</button>
          </div>
        </div>
        <div class="k-cordis-grid">
          <div class="k-cordis-nodes" id="k-cordis-nodes">
            <button type="button" class="k-cordis-node is-selected" data-node="tcp">
              <span class="k-node-dot is-live"></span>
              <div><strong>TCP stream</strong><small id="k-tcp-generation">provider · gen #1 · pinned</small></div>
              <span class="k-node-tag">NET</span>
            </button>
            <button type="button" class="k-cordis-node" data-node="policy">
              <span class="k-node-dot is-live"></span>
              <div><strong>TCP queue policy</strong><small>bounded reader capacity</small></div>
              <span class="k-node-tag">POLICY</span>
            </button>
            <button type="button" class="k-cordis-node" data-node="diagnostics">
              <span class="k-node-dot is-live"></span>
              <div><strong>LSP diagnostics</strong><small>versioned provider</small></div>
              <span class="k-node-tag">LSP</span>
            </button>
          </div>
          <div class="k-cordis-inspector">
            <div class="k-code-card-bar"><span id="k-cordis-title">Service Contract · TCP stream</span><span class="k-code-tag" id="k-cordis-abi">ABI v1 · Verified</span></div>
            <div class="k-cordis-detail" id="k-cordis-detail"></div>
            <div class="k-cordis-log" id="k-cordis-log"></div>
          </div>
        </div>
      </div>
    </div>
  </section>

  <!-- Benchmarks & Entry Links -->
  <section class="k-section k-bounds" id="k-benchmarks" aria-labelledby="k-bench-heading">
    <div class="k-section-head">
      <div>
        <h2 id="k-bench-heading">{_t(zh, "对比极致优化 Rust 实测", "Benchmarks vs Extreme Rust")}</h2>
        <p class="k-section-note">{_t(zh, "同机配对实测对比开启全量极致编译选项的 Rust（opt-level=3, fat LTO, panic=abort, target-cpu=native）。", "Paired head-to-head against maximum-optimization Rust (opt-level=3, fat LTO, panic=abort, target-cpu=native).")}</p>
      </div>
      <a class="k-more-link" href="{bench_href}">{_t(zh, "完整基准报告", "Full benchmark report")} <span aria-hidden="true">→</span></a>
    </div>

    <div class="k-metric-bento">
      <div class="k-metric-tile">
        <strong class="k-metric-big">1.24<span>×</span></strong>
        <p>{_t(zh, "综合快于极致优化 Rust", "Faster than Extreme Rust")}</p>
      </div>
      <div class="k-metric-tile">
        <strong class="k-metric-big">2.61<span>×</span></strong>
        <p>{_t(zh, "最高峰值内存更低（20/20 全胜）", "Lower peak RSS (20/20 wins)")}</p>
      </div>
      <div class="k-metric-tile">
        <strong class="k-metric-big">100<span>%</span></strong>
        <p>{_t(zh, "四端覆盖率门禁 · 28 Z3 + TLA+ 元证明", "4-OS coverage gate · 28 Z3 + TLA+ proofs")}</p>
      </div>
      <div class="k-metric-tile">
        <strong class="k-metric-big">153</strong>
        <p>{_t(zh, "零外部依赖纯 K 标准库模块", "Zero-dep pure-K stdlib modules")}</p>
      </div>
    </div>

    <div class="k-bench-explorer">
      <div class="k-bench-bar-head">
        <div class="k-pill-tabs" data-k-pill-bar="bench">
          <span class="k-pill-indicator" aria-hidden="true"></span>
          <button type="button" class="k-pill-tab" data-bench-metric="speed" aria-pressed="true">{_t(zh, "速度倍率", "Speedup")}</button>
          <button type="button" class="k-pill-tab" data-bench-metric="mem" aria-pressed="false">{_t(zh, "内存优势", "Peak RAM")}</button>
        </div>
        <span class="k-bench-legend"><i></i>{_t(zh, "1.0x 为极致优化 Rust 基线", "1.0x = Extreme Rust (-O3 fat LTO)")}</span>
      </div>
      <div class="k-bench-rows" id="k-bench-rows"></div>
    </div>

    <div class="k-gateway-grid">
      {gateway_html}
    </div>
  </section>
</div>"""


def render_spec_open(zh):
    title = _t(
        zh,
        "展开完整子系统规范、从源码构建与命令行参考手册",
        "Expand Complete Subsystem Specification, Source Build & CLI Reference",
    )
    sub = _t(
        zh,
        "包含前端、语义分析、C/LTO 后端、WASI、目标运行时、LSP、Cordis 与安装构建全量说明",
        "Includes front end, semantic checker, C/LTO backend, WASI, runtime, LSP, Cordis, and build instructions",
    )
    return (
        '<section class="k-spec-section k-bounds" aria-label="Full technical specification">'
        '<details class="k-full-spec" id="k-full-spec" data-k-dock="spec">'
        '<summary class="k-full-spec-summary">'
        '<div class="k-full-spec-copy">'
        '<span class="k-serial">05 / COMPLETE TECHNICAL SPECIFICATION &amp; MANUAL</span>'
        f'<strong>{html.escape(title)}</strong>'
        f'<span>{html.escape(sub)}</span>'
        '</div>'
        '<span class="k-full-spec-btn">'
        f'<span data-en="Expand" data-zh="展开全文">{_t(zh, "展开全文", "Expand")}</span>'
        '<svg class="k-full-spec-chevron" width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M4 6l4 4 4-4"/></svg>'
        '</span>'
        '</summary>'
        '<div class="k-full-spec-body">'
    )


def render_spec_close():
    return "</section>"


def render_landing_footer(root, zh, source_rel):
    quick = f"{root}docs/zh/quickstart.html" if zh else f"{root}docs/tutorial.html#2-running-something"
    tut = f"{root}docs/zh/tutorial.html" if zh else f"{root}docs/tutorial.html"
    cookbook = f"{root}docs/zh/cookbook.html" if zh else f"{root}docs/cookbook.html"
    effective = f"{root}docs/zh/effective_k.html" if zh else f"{root}docs/effective_k.html"
    fv = f"{root}docs/zh/formal_verification.html" if zh else f"{root}docs/formal_verification.html"
    ref = f"{root}docs/zh/reference.html" if zh else f"{root}docs/reference.html"
    spec = f"{root}docs/zh/k_spec.html" if zh else f"{root}docs/k_spec.html"
    stdlib = f"{root}docs/zh/stdlib.html" if zh else f"{root}docs/stdlib.html"
    samples = f"{root}docs/zh/samples.html" if zh else f"{root}samples/index.html"
    cli = f"{root}docs/zh/command_line.html" if zh else f"{root}docs/command_line.html"
    pkgs = f"{root}docs/zh/packages.html" if zh else f"{root}docs/packages.html"
    editors = f"{root}docs/zh/editors.html" if zh else f"{root}docs/editors.html"
    bench = f"{root}docs/zh/bench/summary.html" if zh else f"{root}bench/summary.html"
    changelog = f"{root}CHANGELOG.html"
    return f"""<footer class="k-company-footer k-bounds">
  <div class="k-footer-card">
    <div class="k-footer-grid">
      <div class="k-footer-brand">
        <a class="k-footer-lockup" href="{root}{"README.zh-CN.html" if zh else "index.html"}">
          <svg width="22" height="22" viewBox="0 0 100 100" fill="none" aria-hidden="true">
            <defs>
              <clipPath id="kense-bars-footer">
                <path d="M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z"/>
                <path d="M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z"/>
                <path d="M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z"/>
              </clipPath>
            </defs>
            <path fill="currentColor" d="M33.8 14.6V46.7L47.0 35.8L52.2 41.3L38.0 54.0H57.4L85.8 86.4H57.3L34.0 61.2V72.5L17.6 86.8H14.2V34.0Z"/>
            <g fill="currentColor">
              <path d="M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z"/>
              <path d="M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z"/>
              <path d="M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z"/>
            </g>
            <path clip-path="url(#kense-bars-footer)" fill="#4D60FD" d="M36 11H86V14.2C83.2 14.2 81.8 14.8 79.8 14.5C77.5 14.1 76.2 13.0 74.0 15.2C71.8 17.4 69.2 17.0 66.8 15.7C64.2 14.4 62.2 16.2 60.0 20.1C57.6 24.0 54.4 16.4 50.8 17.2C47.5 17.9 45.2 21.2 41.8 21.1C39.2 21.0 37.2 18.2 36 16.5Z"/>
          </svg>
          <span>{_t(zh, "K 编程语言", "K Language")}</span>
        </a>
        <p>{_t(zh, "100% 纯 K 自举、零 C++、无 GC 的内存安全系统编程语言。", "100% pure-K self-hosted, zero-C++, zero-GC memory-safe systems language.")}</p>
      </div>
      <div class="k-footer-col">
        <h3>{_t(zh, "学习路径", "Learn")}</h3>
        <ul>
          <li><a href="{quick}">{_t(zh, "10 分钟快速上手", "Quick Start")}</a></li>
          <li><a href="{tut}">{_t(zh, "零基础入门教程", "Tutorial")}</a></li>
          <li><a href="{cookbook}">{_t(zh, "生产实战手册", "Production Cookbook")}</a></li>
          <li><a href="{effective}">{_t(zh, "惯用 K 最佳实践", "Effective K")}</a></li>
          <li><a href="{fv}">{_t(zh, "原生数学形式化验证", "Formal Verification")}</a></li>
        </ul>
      </div>
      <div class="k-footer-col">
        <h3>{_t(zh, "语言与标准库", "Reference & Stdlib")}</h3>
        <ul>
          <li><a href="{ref}">{_t(zh, "语言参考手册", "Language Reference")}</a></li>
          <li><a href="{spec}">{_t(zh, "形式化语言规范", "Language Specification")}</a></li>
          <li><a href="{stdlib}">{_t(zh, "标准库（153 模块）", "Standard Library (153)")}</a></li>
          <li><a href="{samples}">{_t(zh, "35 个实战示例", "35 Code Samples")}</a></li>
        </ul>
      </div>
      <div class="k-footer-col">
        <h3>{_t(zh, "工具链与 KStudio", "Toolchain & KStudio")}</h3>
        <ul>
          <li><a href="{cli}">{_t(zh, "命令行工具 (k)", "Command Line (k)")}</a></li>
          <li><a href="{pkgs}">{_t(zh, "包管理与 k.kcl 项目", "Packages & k.kcl")}</a></li>
          <li><a href="{editors}">{_t(zh, "KStudio IDE 与编辑器", "KStudio IDE & Editors")}</a></li>
          <li><a href="{bench}">{_t(zh, "性能基准报告", "Benchmark Suite")}</a></li>
        </ul>
      </div>
    </div>
    <div class="k-footer-legal">
      <span>© K Programming Language · MIT License</span>
      <a href="{changelog}">{_t(zh, "版本变更日志", "Changelog")}</a>
    </div>
  </div>
</footer>"""
