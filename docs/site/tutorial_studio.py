"""Full-viewport two-pane K Language interactive tutorial page host for docs/zh/tutorial.html."""

LEGACY_ANCHORS = [
    "1-introduction",
    "2-running-something",
    "3-declarations-and-types",
    "4-where-values-live",
    "nothing-moves-so-references-survive-growth",
    "5-the-array-family",
    "6-functions-and-control-flow",
    "7-structs-and-methods",
    "8-nested-data-stays-inline",
    "9-enums",
    "10-linking-things-without-pointers",
    "11-generics",
    "12-dictionaries",
    "13-closures",
    "14-return-from",
    "15-defer-and-cleanup",
    "16-threads",
    "17-about-the-speed",
    "18-limitations",
    "19-calling-k-from-c",
    "k-语言零基础入门教程",
]


def render_tutorial_gpui_styles():
    return """<style id="kt-gpui-host-style">
html, body {
  height: 100%;
  overflow: hidden;
}
.site-shell {
  height: 100dvh;
  display: flex;
  flex-direction: column;
  overflow: hidden;
}
.docs-frame,
.kense-guide-bot,
.guide-bot {
  display: none !important;
}
.kt-gpui-viewport {
  flex: 1 1 auto;
  min-height: 0;
  width: 100%;
  height: calc(100dvh - var(--topbar-h, 3.5rem));
  background: var(--bg, #ffffff);
  overflow: hidden;
}
html[data-theme="dark"] .kt-gpui-viewport {
  background: #0e0e10;
}
#kt-gpui-frame {
  display: block;
  width: 100%;
  height: 100%;
  border: 0;
  background: transparent;
}
</style>"""


def render_tutorial_gpui_studio(root, gpui_ver="1"):
    frame_src = f"{root}gpui_tutorial/index.html?v={gpui_ver}"
    anchors_html = "".join(f'<span id="{aid}"></span>' for aid in LEGACY_ANCHORS)
    return f"""<main class="kt-gpui-viewport" id="kt-studio" aria-label="K 语言交互式入门教程">
  <div hidden aria-hidden="true">{anchors_html}</div>
  <iframe
    id="kt-gpui-frame"
    src="{frame_src}"
    aria-label="K 语言零基础交互式教程"
    loading="eager"
    allow="clipboard-read; clipboard-write"
  ></iframe>
</main>"""


def render_tutorial_gpui_script():
    return """<script>
(function () {
  var frame = document.getElementById("kt-gpui-frame");
  if (!frame) return;

  var hashToLesson = {
    "1-introduction": 0,
    "2-running-something": 0,
    "3-declarations-and-types": 2,
    "4-where-values-live": 4,
    "nothing-moves-so-references-survive-growth": 4,
    "5-the-array-family": 6,
    "6-functions-and-control-flow": 8,
    "7-structs-and-methods": 5,
    "8-nested-data-stays-inline": 5,
    "9-enums": 9,
    "10-linking-things-without-pointers": 9,
    "11-generics": 11,
    "12-dictionaries": 6,
    "13-closures": 11,
    "14-return-from": 10,
    "15-defer-and-cleanup": 8,
    "16-threads": 12,
    "17-about-the-speed": 13,
    "18-limitations": 15,
    "19-calling-k-from-c": 12
  };

  function parseHex(hex) {
    var clean = (hex || "").trim();
    if (!/^#[0-9a-f]{6}$/i.test(clean)) return 0;
    return (parseInt(clean.slice(1), 16) * 256 + 255) >>> 0;
  }

  function syncTheme() {
    if (!frame.contentWindow) return;
    var root = document.documentElement;
    var dark = root.getAttribute("data-theme") === "dark";
    var accentLight = 0;
    var accentDark = 0;
    var acc = root.getAttribute("data-accent");
    if (acc && acc !== "neutral") {
      var st = getComputedStyle(root);
      var custom = st.getPropertyValue("--custom-accent").trim();
      if (custom) {
        accentLight = parseHex(custom);
        accentDark = accentLight;
      } else {
        var fb = parseHex(st.getPropertyValue("--accent"));
        accentLight = parseHex(st.getPropertyValue("--accent-light")) || fb;
        accentDark = parseHex(st.getPropertyValue("--accent-dark")) || fb;
      }
    }
    frame.contentWindow.postMessage(
      { type: "klang:theme", dark: dark, accentLight: accentLight, accentDark: accentDark },
      location.origin
    );
  }

  function syncHash() {
    var h = (location.hash || "").replace(/^#/, "");
    if (h in hashToLesson && frame.contentWindow) {
      frame.contentWindow.postMessage(
        { type: "klang:select-lesson", index: hashToLesson[h] },
        location.origin
      );
    }
  }

  new MutationObserver(syncTheme).observe(document.documentElement, {
    attributes: true,
    attributeFilter: ["data-theme", "data-accent", "style"]
  });

  window.addEventListener("message", function (ev) {
    if (ev.origin !== location.origin) return;
    if (ev.data && ev.data.type === "klang-tutorial:ready") {
      syncTheme();
      syncHash();
    }
  });
  window.addEventListener("hashchange", syncHash);
})();
</script>"""
