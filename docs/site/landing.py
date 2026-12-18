"""Clean, restrained landing page generator for the K programming language site."""
import html


def _t(zh, zh_text, en_text):
    return zh_text if zh else en_text


def _product_intro():
    return ""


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

    docs_href = "https://kense-labs.github.io/docs/klang/" if zh else "https://kense-labs.github.io/en/docs/klang/"
    tut_href = f"{root}docs/zh/tutorial.html" if zh else f"{root}docs/tutorial.html"
    ref_href = f"{root}docs/zh/reference.html" if zh else f"{root}docs/reference.html"
    bench_href = f"{root}docs/zh/bench/summary.html" if zh else f"{root}bench/summary.html"
    samples_href = f"{root}docs/zh/samples.html" if zh else f"{root}samples/index.html"
    wasm_href = f"{root}docs/zh/design/wasm.html" if zh else f"{root}docs/design/wasm.html"

    gateway_cards = [
        (_t(zh, "K 语言官方文档", "Official K Docs"), docs_href,
         _t(zh, "与 Kense 官网同步的完整文档、快速入门、架构与命令参考。", "Unified Kense documentation covering quickstart, architecture, and CLI.")),
        (_t(zh, "交互式教程", "Language Tutorial"), tut_href,
         _t(zh, "循序渐进掌握数据栈、数组族、受检引用与并发模型。", "Step-by-step guide to data stacks, arrays, checked references, and concurrency.")),
        (_t(zh, "语言参考手册", "Language Reference"), ref_href,
         _t(zh, "查阅值域索引类型、生命周期规则、checkfree 契约与 C ABI。", "Specification for domain indices, lifetime roots, checkfree, and C ABI.")),
        (_t(zh, "35 个可运行示例", "35 Runnable Samples"), samples_href,
         _t(zh, "可直接通过 k run 或 k build 编译执行的真实系统与算法例程。", "Real systems, algorithm, and concurrency programs ready for k run.")),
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
      <p class="k-lead" id="k-cover-lead">{_t(zh, "100% 自举、零 C++ 的内存安全系统编程语言。编译期验证引用生命周期并消除越界检查，数据栈作用域退出时 O(1) 瞬时回收。", "A 100% self-hosted, zero-C++ memory-safe systems language with compile-time lifetime proofs, bounds-check elimination, and O(1) scope-exit data stacks.")}</p>

      <div class="k-cta-row">
        <a class="k-cover-btn k-cover-btn--primary" href="{docs_href}">{_t(zh, "阅读文档", "Read Docs")} <span aria-hidden="true">→</span></a>
        <a class="k-cover-btn k-cover-btn--secondary" href="{tut_href}">{_t(zh, "快速教程", "Tutorial")}</a>
      </div>
    </div>

    <div class="k-agent-row">
      <div class="k-cmd-dock" role="region" aria-label="{_t(zh, "快速安装与编译命令", "Quick install and build commands")}">
        <div class="k-cmd-tabs" role="tablist">
          <button type="button" class="k-cmd-tab" aria-selected="true" data-cmd-target="native" data-cmd="{html.escape(unix_cmd)}">macOS / Linux</button>
          <button type="button" class="k-cmd-tab" aria-selected="false" data-cmd-target="native" data-cmd="{html.escape(win_cmd)}">Windows</button>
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
        <h2 id="k-specimens-heading">{_t(zh, "三项核心机制", "Three core primitives")}</h2>
        <p class="k-section-note">{_t(zh, "无垃圾回收停顿，无繁琐生命周期标注，一套源码覆盖原生桌面与 WebAssembly。", "No GC pauses, no lifetime gymnastics — one source base targeting native binaries and WebAssembly.")}</p>
      </div>
      <a class="k-more-link" href="{docs_href}">{_t(zh, "查看官方文档", "Read official docs")} <span aria-hidden="true">→</span></a>
    </div>

    <div class="k-clean-pillars">
      <article class="k-pillar-card">
        <h3><a href="{docs_href}">{_t(zh, "地址稳定数据栈", "Address-stable data stacks")} <span aria-hidden="true">→</span></a></h3>
        <p>{_t(zh, "变长容器与可变模式枚举直接按真实载荷紧凑排列在数据栈上，作用域退出时单指令 O(1) 回收，配合 defer / errdefer 确定性清理。", "Growable slices and inline enums live on address-stable data stacks that rewind in O(1) at scope exit with deterministic defer / errdefer cleanup.")}</p>
      </article>
      <article class="k-pillar-card">
        <h3><a href="{ref_href}">{_t(zh, "值域索引与 checkfree", "Domain indices & checkfree")} <span aria-hidden="true">→</span></a></h3>
        <p>{_t(zh, "通过 u32 in arr 与 u32 upto end 表达索引不变量；若热循环残留任何运行时越界分支，checkfree 在编译期直接报错。", "Express index invariants via u32 in arr and u32 upto end; checkfree rejects compilation if any bounds check remains in a hot loop.")}</p>
      </article>
      <article class="k-pillar-card">
        <h3><a href="{wasm_href}">{_t(zh, "原生、WASI 与 C 互操作", "Native, WASI & C ABI")} <span aria-hidden="true">→</span></a></h3>
        <p>{_t(zh, "单可执行文件 k 集成纯 K 原生后端、C/LTO、TinyCC JIT 与 wasm32-wasip1，通过 extern / export fn 零胶水直连 C 库。", "One k binary bundles pure-K native codegen, C/LTO, TinyCC JIT, and wasm32-wasip1 with direct extern / export C ABI bindings.")}</p>
      </article>
    </div>
  </section>

  <!-- Live Compiler & Data Stack Workbench -->
  <section class="k-section k-bounds" id="k-live-studio" aria-labelledby="k-studio-heading">
    <div class="k-section-head">
      <div>
        <h2 id="k-studio-heading">{_t(zh, "交互推演数据栈与编译检查", "Interactive compiler workbench")}</h2>
        <p class="k-section-note">{_t(zh, "单步观察数据栈 O(1) 回退、引用逃逸拦截、checkfree 汇编消除与 Cordis 热切换。", "Step through O(1) stack rewind, escape diagnostics, checkfree codegen, and Cordis hot-swap.")}</p>
      </div>
      <a class="k-more-link" href="{tut_href}">{_t(zh, "打开完整教程", "Open tutorial")} <span aria-hidden="true">→</span></a>
    </div>

    <div class="k-live-toolbar">
      <div class="k-pill-tabs" data-k-pill-bar="studio" role="tablist" aria-label="{_t(zh, "编译器交互视图", "Interactive compiler views")}">
        <span class="k-pill-indicator" aria-hidden="true"></span>
        <button type="button" class="k-pill-tab" data-studio-tab="stack" aria-pressed="true">{_t(zh, "数据栈回退", "Data Stack")}</button>
        <button type="button" class="k-pill-tab" data-studio-tab="lifetime" aria-pressed="false">{_t(zh, "生命周期检查", "Lifetimes")}</button>
        <button type="button" class="k-pill-tab" data-studio-tab="bce" aria-pressed="false">{_t(zh, "checkfree", "checkfree")}</button>
        <button type="button" class="k-pill-tab" data-studio-tab="cordis" aria-pressed="false">{_t(zh, "Cordis 热切换", "Cordis")}</button>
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
            <button type="button" class="k-mini-btn" id="k-stack-grow">{_t(zh, "+ 16 KB", "+ 16 KB")}</button>
            <button type="button" class="k-mini-btn" id="k-stack-auto" aria-pressed="false">{_t(zh, "自动", "Auto")}</button>
            <button type="button" class="k-mini-btn k-mini-btn--solid" id="k-stack-next">{_t(zh, "下一步 →", "Step →")}</button>
          </div>
        </div>
        <div class="k-studio-split">
          <div class="k-code-card">
            <div class="k-code-card-bar"><span>request_batch.k</span><span class="k-code-tag" id="k-stack-line-tag">line 2 · frame #0</span></div>
            <div class="k-sim-lines" id="k-stack-code">
              <div class="k-sim-line" data-line="0"><i>1</i><span><b class="kw">fn</b> <b>serve_batch</b>(packets: <b class="kw">const</b> <em class="ty">Packet</em>[:]) -&gt; <em class="ty">Summary</em> {{</span></div>
              <div class="k-sim-line is-active" data-line="0"><i>2</i><span>    <b class="kw">var</b> out = <em class="ty">Summary</em> {{ count: 0, bytes: 0 }};</span></div>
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

      <div class="k-studio-pane" data-studio-pane="cordis" hidden>
        <div class="k-pane-head">
          <div class="k-step-pills">
            <span class="k-cordis-lock-pill">cordis.lock · sha256:9f4c…82a1</span>
            <span class="k-cordis-gen-pill" id="k-cordis-gen-badge">{_t(zh, "代际 gen #1", "gen #1")}</span>
          </div>
          <div class="k-pane-actions">
            <button type="button" class="k-mini-btn k-mini-btn--solid" id="k-cordis-swap">{_t(zh, "热切换 v1 → v2", "Hot-Swap v1 → v2")}</button>
            <button type="button" class="k-mini-btn" id="k-cordis-fault">{_t(zh, "模拟回滚", "Simulate Rollback")}</button>
          </div>
        </div>
        <div class="k-cordis-grid">
          <div class="k-cordis-nodes" id="k-cordis-nodes">
            <button type="button" class="k-cordis-node is-selected" data-node="onnx">
              <span class="k-node-dot is-live"></span>
              <div><strong>onnx-runtime-cpu</strong><small id="k-onnx-ver">provider · gen #1 · pinned</small></div>
              <span class="k-node-tag">AI</span>
            </button>
            <button type="button" class="k-cordis-node" data-node="tcp">
              <span class="k-node-dot is-live"></span>
              <div><strong>bounded-tcp-gateway</strong><small>ingress · max 4,096 streams</small></div>
              <span class="k-node-tag">NET</span>
            </button>
            <button type="button" class="k-cordis-node" data-node="ts">
              <span class="k-node-dot is-live"></span>
              <div><strong>k-cordis-ts (QuickJS)</strong><small>guest ESM · top-level await</small></div>
              <span class="k-node-tag">ESM</span>
            </button>
            <button type="button" class="k-cordis-node" data-node="wasi">
              <span class="k-node-dot is-live"></span>
              <div><strong>wasm32-wasip1-host</strong><small>sandbox · preopened caps</small></div>
              <span class="k-node-tag">WASI</span>
            </button>
          </div>
          <div class="k-cordis-inspector">
            <div class="k-code-card-bar"><span id="k-cordis-title">Service Contract · onnx-runtime-cpu</span><span class="k-code-tag" id="k-cordis-abi">ABI v1 · Verified</span></div>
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
        <h2 id="k-bench-heading">{_t(zh, "性能与内存实测", "Benchmarks")}</h2>
        <p class="k-section-note">{_t(zh, "16 项大型负载几何平均对比安全 Rust 与现代 C++。", "16-workload geometric mean against Safe Rust and modern C++.")}</p>
      </div>
      <a class="k-more-link" href="{bench_href}">{_t(zh, "完整基准报告", "Full benchmark report")} <span aria-hidden="true">→</span></a>
    </div>

    <div class="k-metric-bento">
      <div class="k-metric-tile">
        <strong class="k-metric-big">1.19<span>x</span></strong>
        <p>{_t(zh, "快于安全 Rust 基线", "Faster than Safe Rust")}</p>
      </div>
      <div class="k-metric-tile">
        <strong class="k-metric-big">3.54<span>x</span></strong>
        <p>{_t(zh, "快于惯用 C++", "Faster than idiomatic C++")}</p>
      </div>
      <div class="k-metric-tile">
        <strong class="k-metric-big">1.25<span>x</span></strong>
        <p>{_t(zh, "峰值内存低于安全 Rust", "Lower peak RAM vs Rust")}</p>
      </div>
      <div class="k-metric-tile">
        <strong class="k-metric-big">0<span>ms</span></strong>
        <p>{_t(zh, "运行时 GC 停顿", "Runtime GC pauses")}</p>
      </div>
    </div>

    <div class="k-bench-explorer">
      <div class="k-bench-bar-head">
        <div class="k-pill-tabs" data-k-pill-bar="bench">
          <span class="k-pill-indicator" aria-hidden="true"></span>
          <button type="button" class="k-pill-tab" data-bench-metric="speed" aria-pressed="true">{_t(zh, "速度倍率", "Speedup")}</button>
          <button type="button" class="k-pill-tab" data-bench-metric="mem" aria-pressed="false">{_t(zh, "内存优势", "Peak RAM")}</button>
        </div>
        <span class="k-bench-legend"><i></i>{_t(zh, "1.0x 为安全 Rust 基线", "1.0x = Safe Rust baseline")}</span>
      </div>
      <div class="k-bench-rows" id="k-bench-rows"></div>
    </div>

    <div class="k-gateway-grid">
      {gateway_html}
    </div>
  </section>
</div>"""


def render_spec_open(zh):
    return '<section class="k-spec-section k-bounds" hidden aria-hidden="true">'


def render_spec_close():
    return "</section>"


def render_landing_footer(root, zh, source_rel):
    kense_home = "https://kense-labs.github.io/" if zh else "https://kense-labs.github.io/en/"
    kui_home = "https://kense-labs.github.io/kui/" if zh else "https://kense-labs.github.io/en/kui/"
    docs_home = "https://kense-labs.github.io/docs/klang/" if zh else "https://kense-labs.github.io/en/docs/klang/"
    tut = f"{root}docs/zh/tutorial.html" if zh else f"{root}docs/tutorial.html"
    cookbook = f"{root}docs/zh/cookbook.html" if zh else f"{root}docs/cookbook.html"
    effective = f"{root}docs/zh/effective_k.html" if zh else f"{root}docs/effective_k.html"
    ref = f"{root}docs/zh/reference.html" if zh else f"{root}docs/reference.html"
    bench = f"{root}docs/zh/bench/summary.html" if zh else f"{root}bench/summary.html"
    samples = f"{root}docs/zh/samples.html" if zh else f"{root}samples/index.html"
    return f"""<footer class="k-company-footer k-bounds">
  <div class="k-footer-card">
    <div class="k-footer-grid">
      <div class="k-footer-brand">
        <a class="k-footer-lockup" href="{root}{"README.zh-CN.html" if zh else "index.html"}">
          <svg width="20" height="20" viewBox="0 0 64 64" fill="none" aria-hidden="true">
            <path fill="var(--klang-stem, #18181B)" d="M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v40a3 3 0 0 1-3 3h-5a3 3 0 0 1-3-3Z"/>
            <path fill="var(--klang-cap, #52525B)" d="M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v8H11Z"/>
            <path fill="var(--klang-wing-top, #3F3F46)" d="M23 29.5 40.5 9H52.5L33.5 31.5H23Z"/>
            <path fill="var(--klang-wing-bot, #09090B)" d="M32.5 29.5 53.5 55H40.5L23 34V29.5Z"/>
            <path fill="var(--klang-fold, #000000)" d="m32.5 29.5 6.8 8.2-9.5 1.8L23 34Z"/>
            <path fill="var(--klang-spark, #FFFFFF)" d="m27.5 27.2 4.8 4.8-4.8 4.8-4.8-4.8Z"/>
          </svg>
          <span>{_t(zh, "K 编程语言", "K Language")}</span>
        </a>
        <p>{_t(zh, "100% 自举、零 C++ 的内存安全系统编程语言。", "100% self-hosted, zero-C++ memory-safe systems language.")}</p>
      </div>
      <div class="k-footer-col">
        <h3>{_t(zh, "文档与学习", "Docs & Learn")}</h3>
        <ul>
          <li><a href="{docs_home}">{_t(zh, "K 语言官方文档", "Official K Docs")}</a></li>
          <li><a href="{tut}">{_t(zh, "语言教程", "Tutorial")}</a></li>
          <li><a href="{cookbook}">{_t(zh, "生产实战手册", "Production Cookbook")}</a></li>
          <li><a href="{effective}">{_t(zh, "惯用 K 最佳实践", "Effective K")}</a></li>
          <li><a href="{ref}">{_t(zh, "语言参考手册", "Language Reference")}</a></li>
        </ul>
      </div>
      <div class="k-footer-col">
        <h3>{_t(zh, "实践与基准", "Samples & Data")}</h3>
        <ul>
          <li><a href="{samples}">{_t(zh, "35 个实战示例", "35 Code Samples")}</a></li>
          <li><a href="{bench}">{_t(zh, "16 项性能基准", "Benchmark Suite")}</a></li>
          <li><a href="https://github.com/kense-labs/klang">GitHub · kense-labs/klang</a></li>
        </ul>
      </div>
      <div class="k-footer-col">
        <h3>{_t(zh, "Kense 生态", "Kense Ecosystem")}</h3>
        <ul>
          <li><a href="{kense_home}">{_t(zh, "Kense 官网", "Kense Home")}</a></li>
          <li><a href="https://github.com/kense-labs/kstudio">{_t(zh, "KStudio 桌面 IDE", "KStudio Desktop IDE")}</a></li>
          <li><a href="{kui_home}">{_t(zh, "KUI 组件库", "KUI Components")}</a></li>
          <li><a href="https://kense-labs.github.io/docs/">{_t(zh, "全部产品文档", "All Product Docs")}</a></li>
        </ul>
      </div>
    </div>
    <div class="k-footer-legal">
      <span>© Kense · MIT License</span>
      <a href="{docs_home}">{_t(zh, "K 语言官方文档", "Official K Docs")}</a>
    </div>
  </div>
</footer>"""
