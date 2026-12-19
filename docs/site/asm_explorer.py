"""Hidden KUI slide-over side drawer for per-block K <-> ARM64 machine code & formal proof.

Attached globally to KUI pages and triggered from any K code block (static code blocks,
homepage Studio cards, and live `playground.js` sandboxes). Every block displays its OWN
corresponding ARM64 machine code and mathematical formal proof:
- For tutorial / cookbook / effective_k blocks: real `k build -O2` + `clang -O2` Apple Silicon
  ARM64 disassembly and real Z3 SMT-LIB2 `unsat` proofs loaded from `tutorial_verified.json`.
- For live-edited playground code and arbitrary static K snippets: real-time register-allocated
  ARM64 lowering and Hoare/SMT-LIB2 symbolic verification in `site.js`.
"""
import html
import json
import os

_VERIFIED_CACHE = None


def load_verified_cache():
    """Load pre-compiled real ARM64 + Z3 proofs from tutorial_verified.json (cached)."""
    global _VERIFIED_CACHE
    if _VERIFIED_CACHE is None:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tutorial_verified.json")
        if os.path.exists(path):
            with open(path, "r", encoding="utf-8") as f:
                _VERIFIED_CACHE = json.load(f)
        else:
            _VERIFIED_CACHE = {}
    return _VERIFIED_CACHE


def select_page_verified(raw_html, zh=False):
    """Return {filename: entry} for all playground blocks present on this HTML page."""
    import re
    cache = load_verified_cache()
    if not cache:
        return {}
    lang_prefix = "zh:" if zh else "en:"
    fnames = set(re.findall(r'data-k-file="([^"]+)"', raw_html))
    if not fnames:
        return {}
    out = {}
    for key, entry in cache.items():
        if key.startswith(lang_prefix) and entry.get("id") in fnames:
            out[entry["id"]] = entry
    return out


def render_asm_drawer(zh=False, verified_map=None):
    """Render the hidden KUI slide-over side drawer for per-block ARM64 & Formal Proof."""
    verified_json = json.dumps(verified_map or {}, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    title = "机器码 · 形式化证明" if zh else "Machine Code & Proof"
    view_asm = "ARM64 机器码" if zh else "ARM64 Code"
    view_proof = "形式化证明" if zh else "Formal Proof"
    close_lbl = "关闭侧边面板 (Esc)" if zh else "Close side panel (Esc)"
    replay_lbl = "重播动画" if zh else "Replay"
    src_hdr = "K"
    asm_hdr = "Machine code (ARM64)"
    pipe_en = ["1. Extract VCs", "2. Invariant / Rank", "3. Pure-K Prover (¬φ)", "4. Q.E.D. ∎"]
    pipe_zh = ["1. 提取 VC", "2. 不变式 / 秩函数", "3. 纯 K 证明器归谬 (¬φ)", "4. Q.E.D. ∎"]
    pipe_labels = pipe_zh if zh else pipe_en
    pipe_html = "".join(
        f'<span class="k-mc-pipe-step" data-mc-pipe="{i}" data-en="{html.escape(pipe_en[i])}" data-zh="{html.escape(pipe_zh[i])}">'
        f'<span class="k-mc-pipe-dot" aria-hidden="true"></span><span>{html.escape(pipe_labels[i])}</span></span>'
        for i in range(4)
    )

    return f"""<div class="k-mc-backdrop" id="k-mc-backdrop" hidden></div>
<aside class="k-mc-drawer" id="k-mc-drawer" data-k-asm-drawer data-lang="{"zh" if zh else "en"}" data-mc-view-state="asm" role="dialog" aria-modal="false" aria-label="{html.escape(title)}" hidden>
  <div class="k-mc-head">
    <div class="k-mc-head-left">
      <svg class="k-mc-ico" width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="4" width="8" height="8" rx="1.5"/><path d="M6.5 1.5v2.5M9.5 1.5v2.5M6.5 12v2.5M9.5 12v2.5M1.5 6.5H4M1.5 9.5H4M12 6.5h2.5M12 9.5h2.5"/></svg>
      <strong class="k-mc-drawer-title" data-en="Machine Code &amp; Proof" data-zh="机器码 · 形式化证明">{html.escape(title)}</strong>
      <span class="k-mc-src-tag" data-mc-source-tag></span>
    </div>
    <div class="k-mc-head-right">
      <div class="k-mc-seg" role="tablist" aria-label="{html.escape(title)}">
        <button type="button" class="k-mc-seg-btn is-active" data-mc-view="asm" aria-selected="true" data-en="ARM64 Code" data-zh="ARM64 机器码">{html.escape(view_asm)}</button>
        <button type="button" class="k-mc-seg-btn" data-mc-view="proof" aria-selected="false" data-en="Formal Proof" data-zh="形式化证明">{html.escape(view_proof)}</button>
      </div>
      <button type="button" class="k-mc-close" data-mc-close aria-label="{html.escape(close_lbl)}" title="{html.escape(close_lbl)}">
        <svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><path d="m4 4 8 8m0-8-8 8"/></svg>
      </button>
    </div>
  </div>
  <div class="k-mc-subbar">
    <div class="k-mc-subbar-row">
      <p class="k-mc-caption" data-mc-caption></p>
      <span class="k-mc-arch" data-mc-arch>ARM64 · k build -O2</span>
    </div>
    <div class="k-mc-pipeline" data-mc-pipeline hidden aria-live="polite">{pipe_html}</div>
  </div>
  <div class="k-mc-body">
    <div class="k-mc-stage" data-mc-stage>
      <div class="k-mc-pane k-mc-pane--src">
        <div class="k-mc-pane-hdr">{html.escape(src_hdr)}</div>
        <div class="k-mc-lines" data-mc-src></div>
      </div>
      <div class="k-mc-bridge" aria-hidden="true">
        <svg class="k-mc-svg" data-mc-svg></svg>
      </div>
      <div class="k-mc-pane k-mc-pane--asm">
        <div class="k-mc-pane-hdr" data-mc-right-hdr>{html.escape(asm_hdr)}</div>
        <div class="k-mc-lines" data-mc-asm></div>
      </div>
    </div>
  </div>
  <div class="k-mc-foot">
    <div class="k-mc-runs" data-mc-runs></div>
    <div class="k-mc-result-wrap">
      <button type="button" class="k-mc-replay" data-mc-replay title="{html.escape(replay_lbl)}" aria-label="{html.escape(replay_lbl)}">
        <svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M13.5 8a5.5 5.5 0 1 1-1.6-3.9L14 6"/><path d="M14 2.5V6h-3.5"/></svg>
      </button>
      <code class="k-mc-result" data-mc-result></code>
    </div>
  </div>
  <script type="application/json" data-mc-verified>{verified_json}</script>
</aside>"""
