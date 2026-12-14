// The bilingual KUI landing page aligned with Affect UI's clean, spacious architecture.
// 100% pure K generator — no cover little-bot, keeping top navigation bar unchanged.

namespace kui_site;

import std;
import kui_catalog.catalog;
import .util;
import .controls;

struct ShowcaseCard {
    id: const u8[:],
    title_zh: const u8[:],
    title_en: const u8[:],
    desc_zh: const u8[:],
    desc_en: const u8[:],
}

fn cover_icon(name: const u8[:], size: i64) -> u8[>..] {
    var paths: const u8[:] = "<path d=\"M5 12h14M13 5l7 7-7 7\"/>";
    if name == "copy" {
        paths = "<rect x=\"9\" y=\"9\" width=\"11\" height=\"11\" rx=\"2\"/><path d=\"M5 15V5a2 2 0 0 1 2-2h10\"/>";
    } else if name == "check" {
        paths = "<path d=\"M5 12.5 9.5 17 19 7.5\"/>";
    } else if name == "terminal" {
        paths = "<path d=\"M4 17 10 11 4 5M12 19h8\"/>";
    } else if name == "sparkles" {
        paths = "<path d=\"M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9L12 3z\"/><path d=\"M19 16l.8 2.2L22 19l-2.2.8L19 22l-.8-2.2L16 19l2.2-.8L19 16z\"/>";
    } else if name == "grid" {
        paths = "<rect x=\"3\" y=\"3\" width=\"7\" height=\"7\" rx=\"1.5\"/><rect x=\"14\" y=\"3\" width=\"7\" height=\"7\" rx=\"1.5\"/><rect x=\"3\" y=\"14\" width=\"7\" height=\"7\" rx=\"1.5\"/><rect x=\"14\" y=\"14\" width=\"7\" height=\"7\" rx=\"1.5\"/>";
    } else if name == "screen" {
        paths = "<rect x=\"3\" y=\"4\" width=\"18\" height=\"14\" rx=\"2\"/><path d=\"M8 21h8M12 18v3\"/>";
    } else if name == "chart" {
        paths = "<path d=\"M4 19h16\"/><rect x=\"6\" y=\"11\" width=\"3\" height=\"8\" rx=\"1\"/><rect x=\"11\" y=\"7\" width=\"3\" height=\"12\" rx=\"1\"/><rect x=\"16\" y=\"4\" width=\"3\" height=\"15\" rx=\"1\"/>";
    } else if name == "motion" {
        paths = "<path d=\"M12 3v4M12 17v4M4.9 4.9l2.8 2.8M16.3 16.3l2.8 2.8M3 12h4M17 12h4M4.9 19.1l2.8-2.8M16.3 7.7l2.8-2.8\"/>";
    } else if name == "plus" {
        paths = "<path d=\"M12 5v14M5 12h14\"/>";
    } else if name == "chevron" {
        paths = "<path d=\"m6 9 6 6 6-6\"/>";
    } else if name == "radar" {
        paths = "<circle cx=\"12\" cy=\"12\" r=\"9\"/><circle cx=\"12\" cy=\"12\" r=\"4\"/><path d=\"M12 3v4\"/>";
    } else if name == "nodes" {
        paths = "<circle cx=\"6\" cy=\"6\" r=\"2.5\"/><circle cx=\"18\" cy=\"7\" r=\"2.5\"/><circle cx=\"12\" cy=\"18\" r=\"2.5\"/><path d=\"M8.2 7.2l7.4.5M7.3 8.2l3.6 7.5M16.7 9.1l-3.6 6.6\"/>";
    } else if name == "shield" {
        paths = "<path d=\"M12 3l7 3v5c0 4.6-2.9 8.6-7 10-4.1-1.4-7-5.4-7-10V6l7-3z\"/><path d=\"M9 12l2 2 4-4\"/>";
    } else if name == "keyboard" {
        paths = "<rect x=\"2.5\" y=\"6\" width=\"19\" height=\"12\" rx=\"2.5\"/><path d=\"M6.5 10h.01M10 10h.01M13.5 10h.01M17.5 10h.01M7.5 14h9\"/>";
    } else if name == "tree" {
        paths = "<circle cx=\"6\" cy=\"6\" r=\"2\"/><circle cx=\"18\" cy=\"12\" r=\"2\"/><circle cx=\"18\" cy=\"18\" r=\"2\"/><path d=\"M6 8v10h10M6 12h10\"/>";
    } else if name == "layers" {
        paths = "<path d=\"M12 3l9 4.5-9 4.5-9-4.5L12 3z\"/><path d=\"M3 12l9 4.5 9-4.5\"/><path d=\"M3 16.5l9 4.5 9-4.5\"/>";
    } else if name == "sliders" {
        paths = "<path d=\"M4 7h16M4 17h16\"/><circle cx=\"9\" cy=\"7\" r=\"2\"/><circle cx=\"15\" cy=\"17\" r=\"2\"/>";
    } else if name == "code" {
        paths = "<path d=\"m8 8-4 4 4 4M16 8l4 4-4 4M14 5l-4 14\"/>";
    } else if name == "box" {
        paths = "<path d=\"m12 21-8-4.5v-9L12 3l8 4.5v9L12 21z\"/><path d=\"M12 12 4 7.5M12 12l8-4.5M12 12v9\"/>";
    } else if name == "folder" {
        paths = "<path d=\"M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z\"/>";
    }
    str(
        "<span class=\"icon icon-", name, "\" aria-hidden=\"true\"><svg width=\"", size, "\" height=\"", size,
        "\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\">",
        paths, "</svg></span>"
    )
}

fn copy_mark(name: const u8[:], size: i64) -> u8[>..] {
    str("<span class=\"copy-mark\">", cover_icon(name, size), cover_icon("check", size), "</span>")
}

fn product_intro() -> const u8[:] {
    "<div class=\"kui-product-intro\" data-kui-product-intro data-intro-key=\"kui:product-intro:v1\" hidden aria-hidden=\"true\">\n  <div class=\"kui-intro-backdrop\"></div>\n  <div class=\"kui-intro-word kui-intro-word--top\" data-kui-intro-word data-intro-direction=\"right\">KUI</div>\n  <div class=\"kui-intro-word kui-intro-word--bottom\" data-kui-intro-word data-intro-direction=\"left\">KLANG</div>\n  <div class=\"kui-intro-stage\">\n    <svg class=\"kui-intro-draft\" viewBox=\"-120 -120 760 680\" preserveAspectRatio=\"xMidYMid meet\" fill=\"none\" aria-hidden=\"true\">\n      <g class=\"kui-intro-guides\"><path d=\"M-40 76H560\" data-kui-trace pathLength=\"1\"/><path d=\"M-40 220H560\" data-kui-trace pathLength=\"1\"/><path d=\"M-40 364H560\" data-kui-trace pathLength=\"1\"/><path d=\"M116 -40V480\" data-kui-trace pathLength=\"1\"/><path d=\"M260 -40V480\" data-kui-trace pathLength=\"1\"/><path d=\"M404 -40V480\" data-kui-trace pathLength=\"1\"/><path d=\"M64 24L456 416\" data-kui-trace pathLength=\"1\"/><circle cx=\"260\" cy=\"220\" r=\"198\" data-kui-trace pathLength=\"1\"/><circle cx=\"152\" cy=\"112\" r=\"36\" data-kui-trace pathLength=\"1\"/><circle cx=\"368\" cy=\"328\" r=\"36\" data-kui-trace pathLength=\"1\"/></g>\n      <g class=\"kui-intro-extrude-base\"><path d=\"M152 76H280A36 36 0 0 1 316 112V240A36 36 0 0 1 280 276H152A36 36 0 0 1 116 240V112A36 36 0 0 1 152 76Z\"/><path d=\"M240 164H368A36 36 0 0 1 404 200V328A36 36 0 0 1 368 364H240A36 36 0 0 1 204 328V200A36 36 0 0 1 240 164Z\"/><circle cx=\"260\" cy=\"220\" r=\"24\"/></g>\n      <g class=\"kui-intro-extrude-edges\"></g>\n      <g class=\"kui-intro-outline\"><path d=\"M152 76H280A36 36 0 0 1 316 112V240A36 36 0 0 1 280 276H152A36 36 0 0 1 116 240V112A36 36 0 0 1 152 76Z\" data-kui-trace pathLength=\"1\"/><path d=\"M240 164H368A36 36 0 0 1 404 200V328A36 36 0 0 1 368 364H240A36 36 0 0 1 204 328V200A36 36 0 0 1 240 164Z\" data-kui-trace pathLength=\"1\"/><circle cx=\"260\" cy=\"220\" r=\"24\" data-kui-trace pathLength=\"1\"/></g>\n    </svg>\n  </div>\n</div>"
}

fn render_showcase_card(c: ShowcaseCard, en: bool, base: const u8[:]) -> u8[>..] {
    let title = if en { c.title_en } else { c.title_zh };
    let desc = if en { c.desc_en } else { c.desc_zh };
    let cmd = str("kui add ", c.id);
    let copy_lbl = str(tr(en, "Copy command", "复制安装命令"), " · ", cmd);
    let copy_btn = ctrl_button(
        str("class=\"af-card-copy\" data-copy=\"", esc(cmd), "\" data-kind=\"command\" aria-label=\"", esc(copy_lbl), "\" title=\"", esc(cmd), "\""),
        copy_mark("copy", 14)
    );
    str(
        "<article class=\"af-card\">",
        "<div class=\"af-card-stage\"><canvas class=\"af-thumb-canvas\" data-kui-thumb=\"", c.id, "\" width=\"640\" height=\"392\" aria-hidden=\"true\"></canvas></div>",
        "<div class=\"af-card-meta\">",
        "<div class=\"af-card-copytext\"><a class=\"af-card-title\" href=\"", base, "/kui/components/", c.id, "/\">", esc(title), "</a><p class=\"af-card-desc\">", esc(desc), "</p></div>",
        copy_btn,
        "</div></article>"
    )
}

fn render_library_sections(en: bool, base: const u8[:], tabs_out: u8[>..]&, panels_out: u8[>..]&) {
    let cat_keys: (const u8[:])[5] = ["agents", "core", "screens", "charts", "motion"];
    let cat_icons: (const u8[:])[5] = ["sparkles", "grid", "screen", "chart", "motion"];
    let cat_zh: (const u8[:])[5] = ["智能体与 AI", "核心组件", "完整大屏", "图表与区块", "插画与动效"];
    let cat_en: (const u8[:])[5] = ["Agents & AI", "Components", "Screens", "Charts & Blocks", "Motion & Scenes"];
    let cat_counts: i64[5] = [120, 163, 48, 40, 25];

    for i in 0..5 {
        let active = if i == 0 { "true" } else { "false" };
        let cls = if i == 0 { "af-cat-btn is-active" } else { "af-cat-btn" };
        tabs_out.append(str(
            "<button type=\"button\" class=\"", cls, "\" role=\"tab\" id=\"af-tab-", cat_keys[i],
            "\" aria-controls=\"af-panel-", cat_keys[i], "\" aria-selected=\"", active,
            "\" data-af-cat-btn=\"", cat_keys[i], "\">",
            cover_icon(cat_icons[i], 15),
            "<span class=\"af-cat-name\">", if en { cat_en[i] } else { cat_zh[i] }, "</span>",
            "<span class=\"af-cat-count\">", cat_counts[i], "</span>",
            "</button>"
        ));
    }

    let agents_cards: ShowcaseCard[4] = [
        ShowcaseCard {
            id: "approval-card",
            title_zh: "审批卡片", title_en: "Approval Card",
            desc_zh: "风险分级提示与一键批准 / 拒绝确认流", desc_en: "Risk-tiered action preview with approve and deny controls",
        },
        ShowcaseCard {
            id: "ai-answer",
            title_zh: "AI 回答流", title_en: "AI Answer",
            desc_zh: "结构化正文输出、引用角标与来源展开", desc_en: "Structured streamed answer with inline citations and sources",
        },
        ShowcaseCard {
            id: "chat-composer",
            title_zh: "智能体输入框", title_en: "Chat Composer",
            desc_zh: "模型切换、附件挂载与工具上下文控制", desc_en: "Prompt input with model picker, files, and tool permissions",
        },
        ShowcaseCard {
            id: "reasoning-block",
            title_zh: "思考过程摘要", title_en: "Reasoning Block",
            desc_zh: "实时步骤追踪与完成后自动折叠摘要", desc_en: "Live step-by-step progress summary beside streamed replies",
        },
    ];

    let core_cards: ShowcaseCard[4] = [
        ShowcaseCard {
            id: "command-menu",
            title_zh: "命令面板", title_en: "Command Menu",
            desc_zh: "全局快捷键检索、分组动作与键盘导航", desc_en: "Global keyboard search with grouped actions and shortcuts",
        },
        ShowcaseCard {
            id: "date-picker",
            title_zh: "日期选择器", title_en: "Date Picker",
            desc_zh: "键盘选日、跨月切换与一键清空状态", desc_en: "Keyboard-navigable calendar picker with month switching",
        },
        ShowcaseCard {
            id: "data-table",
            title_zh: "数据表格", title_en: "Data Table",
            desc_zh: "列排序、行多选与高密度状态徽章视图", desc_en: "Sortable columns, row selection, and dense operational rows",
        },
        ShowcaseCard {
            id: "button",
            title_zh: "按钮系统", title_en: "Button",
            desc_zh: "主次强调层级、加载态与弹簧按压反馈", desc_en: "Primary, secondary, and ghost hierarchy with spring press",
        },
    ];

    let screen_cards: ShowcaseCard[4] = [
        ShowcaseCard {
            id: "mission-control",
            title_zh: "任务指挥台", title_en: "Mission Control",
            desc_zh: "多智能体编队态势、活动曲线与待办队列", desc_en: "Multi-agent fleet overview, telemetry curve, and review queue",
        },
        ShowcaseCard {
            id: "agent-graph",
            title_zh: "智能体拓扑", title_en: "Agent Graph",
            desc_zh: "多智能体编排连线、工具节点与运行状态流", desc_en: "Interactive multi-agent routing graph with live tool links",
        },
        ShowcaseCard {
            id: "analytics",
            title_zh: "数据分析台", title_en: "Analytics",
            desc_zh: "关键指标卡片、趋势图表与分群洞察", desc_en: "KPI cards, trend curves, and breakdown tables ready to wire",
        },
        ShowcaseCard {
            id: "settings-models",
            title_zh: "模型配置中心", title_en: "Model Settings",
            desc_zh: "模型接入管理、默认策略与配额开关", desc_en: "Provider selection, default model routing, and quota controls",
        },
    ];

    let chart_cards: ShowcaseCard[4] = [
        ShowcaseCard {
            id: "cost-waterfall",
            title_zh: "成本瀑布流", title_en: "Cost Waterfall",
            desc_zh: "按步骤与模型拆解 Token 消耗与调用成本", desc_en: "Step-by-step token spend and latency breakdown per run",
        },
        ShowcaseCard {
            id: "kpi-chart",
            title_zh: "KPI 指标图", title_en: "KPI Chart",
            desc_zh: "核心指标增长曲线与多周期对比切换", desc_en: "Metric headline paired with interactive period comparison",
        },
        ShowcaseCard {
            id: "metering-chart",
            title_zh: "配额计量图", title_en: "Metering Chart",
            desc_zh: "实时分段用量刻度与软硬阈值指示", desc_en: "Segmented usage bars with threshold indicators and totals",
        },
        ShowcaseCard {
            id: "kpi-board",
            title_zh: "指标总览区块", title_en: "KPI Board",
            desc_zh: "开箱即用的多列指标卡片与环比趋势区块", desc_en: "Ready-to-drop multi-column metric summary section block",
        },
    ];

    let motion_cards: ShowcaseCard[4] = [
        ShowcaseCard {
            id: "glow-keyboard",
            title_zh: "流光键盘", title_en: "Glow Keyboard",
            desc_zh: "交互式键帽微光响应与 AI 指令输入栏", desc_en: "Interactive illuminated keycaps paired with an AI command bar",
        },
        ShowcaseCard {
            id: "icon-morph",
            title_zh: "图标形变", title_en: "Icon Morph",
            desc_zh: "路径连续插值与中途可逆弹簧过渡动效", desc_en: "Continuous path interpolation with interruptible spring reversal",
        },
        ShowcaseCard {
            id: "glass-folder",
            title_zh: "磨砂文件夹", title_en: "Glass Folder",
            desc_zh: "多层景深开合与细腻材质高光表现", desc_en: "Layered depth open/close scene with translucent material highlights",
        },
        ShowcaseCard {
            id: "integration-flow",
            title_zh: "集成拓扑流", title_en: "Integration Flow",
            desc_zh: "多服务节点连接脉冲与状态同步插画", desc_en: "Animated connector pulse topology linking tools and workflows",
        },
    ];

    // Emit all 5 tab panels
    panels_out.append("<div class=\"af-card-grid\" role=\"tabpanel\" id=\"af-panel-agents\" aria-labelledby=\"af-tab-agents\" data-af-cat-panel=\"agents\">");
    for idx in 0..4 { panels_out.append(render_showcase_card(agents_cards[idx], en, base)); }
    panels_out.append("</div>");

    panels_out.append("<div class=\"af-card-grid\" role=\"tabpanel\" id=\"af-panel-core\" aria-labelledby=\"af-tab-core\" data-af-cat-panel=\"core\" hidden>");
    for idx in 0..4 { panels_out.append(render_showcase_card(core_cards[idx], en, base)); }
    panels_out.append("</div>");

    panels_out.append("<div class=\"af-card-grid\" role=\"tabpanel\" id=\"af-panel-screens\" aria-labelledby=\"af-tab-screens\" data-af-cat-panel=\"screens\" hidden>");
    for idx in 0..4 { panels_out.append(render_showcase_card(screen_cards[idx], en, base)); }
    panels_out.append("</div>");

    panels_out.append("<div class=\"af-card-grid\" role=\"tabpanel\" id=\"af-panel-charts\" aria-labelledby=\"af-tab-charts\" data-af-cat-panel=\"charts\" hidden>");
    for idx in 0..4 { panels_out.append(render_showcase_card(chart_cards[idx], en, base)); }
    panels_out.append("</div>");

    panels_out.append("<div class=\"af-card-grid\" role=\"tabpanel\" id=\"af-panel-motion\" aria-labelledby=\"af-tab-motion\" data-af-cat-panel=\"motion\" hidden>");
    for idx in 0..4 { panels_out.append(render_showcase_card(motion_cards[idx], en, base)); }
    panels_out.append("</div>");
}

fn render_spotlight_cards(en: bool) -> u8[>..] {
    let plus = cover_icon("plus", 16);
    let t0 = tr(en, "One pure K source across GPU & Web", "一套纯 K 源码，原生运行于桌面 GPU 与浏览器");
    let d0 = tr(en, "Built directly on official KGPUI v1.0.0. The exact same component tree, spring physics, and theme tokens render natively on Metal, Vulkan, D3D12, and browser Canvas2D.", "直接构建于官方 KGPUI v1.0.0 之上。同一套组件树、布局引擎、弹簧动效与主题令牌，无缝直出 Metal / Vulkan / D3D12 与浏览器 Canvas2D。");
    let tag0 = tr(en, "KGPUI v1.0.0", "KGPUI v1.0.0");

    let t1 = tr(en, "Source you own with one CLI command", "一条命令拉入源码，完全归你所有");
    let d1 = tr(en, "Run kui add to copy crisp pure K files straight into your workspace. Zero opaque runtime black boxes, zero lock-in — read, edit, and evolve every control.", "执行 kui add 直接将纯 K 组件源码与依赖复制到工程目录。没有黑盒运行时绑定，每一行渲染与交互逻辑都可读、可改、可长期演进。");
    let tag1 = tr(en, "kui add CLI", "源码安装 CLI");

    let t2 = tr(en, "Formally verified interactive foundation", "经形式化验证的生产级交互基座");
    let d2 = tr(en, "84 TLA+ specifications and 19 Z3 proofs verify focus rings, deferred overlays, keyboard traps, and reversible animations before a single pixel reaches your users.", "84 份 TLA+ 规约与 19 项 Z3 证明覆盖焦点环、延迟弹层、键盘导航与可逆动画状态机，让复杂业务界面在高频操作下始终稳定可靠。");
    let tag2 = tr(en, "84 TLA+ · 19 Z3", "84 TLA+ · 19 Z3");

    var out: u8[>..] = [];

    // Card 0 — expanded by default
    out.append(str(
        "<article class=\"af-rcard is-active\" data-af-rcard=\"0\" tabindex=\"0\" role=\"button\" aria-expanded=\"true\">",
        "<div class=\"af-rcard-art af-rcard-art--gpu\" aria-hidden=\"true\">",
        "<div class=\"af-art-frame\"><div class=\"af-art-chip\">Metal · Vulkan · D3D12 · Web</div>",
        "<div class=\"af-art-bars\"><span></span><span></span><span></span><span></span><span></span></div>",
        "<div class=\"af-art-grid\"><i></i><i></i><i></i><i></i><i></i><i></i></div></div></div>",
        "<div class=\"af-rcard-expanded\"><span class=\"af-rcard-kicker\">", tag0, "</span><h3>", esc(t0), "</h3><p>", esc(d0), "</p></div>",
        "<div class=\"af-rcard-collapsed\" aria-hidden=\"true\"><span class=\"af-rcard-plus\">", plus, "</span><span class=\"af-rcard-vlabel\">", tag0, "</span></div>",
        "</article>"
    ));

    // Card 1
    out.append(str(
        "<article class=\"af-rcard\" data-af-rcard=\"1\" tabindex=\"0\" role=\"button\" aria-expanded=\"false\">",
        "<div class=\"af-rcard-art af-rcard-art--cli\" aria-hidden=\"true\">",
        "<div class=\"af-art-terminal\"><div class=\"af-art-dots\"><i></i><i></i><i></i></div>",
        "<code>$ kui init<br>$ kui add approval-card mission-control<br><span class=\"af-art-ok\">✓ wrote ui/approval_card.k (0 external deps)</span></code></div></div>",
        "<div class=\"af-rcard-expanded\"><span class=\"af-rcard-kicker\">", tag1, "</span><h3>", esc(t1), "</h3><p>", esc(d1), "</p></div>",
        "<div class=\"af-rcard-collapsed\" aria-hidden=\"true\"><span class=\"af-rcard-plus\">", plus, "</span><span class=\"af-rcard-vlabel\">", tag1, "</span></div>",
        "</article>"
    ));

    // Card 2
    out.append(str(
        "<article class=\"af-rcard\" data-af-rcard=\"2\" tabindex=\"0\" role=\"button\" aria-expanded=\"false\">",
        "<div class=\"af-rcard-art af-rcard-art--verify\" aria-hidden=\"true\">",
        "<div class=\"af-art-proof\"><div class=\"af-proof-row\"><span>FocusRing.tla</span><b>QED</b></div>",
        "<div class=\"af-proof-row\"><span>OverlayStack.tla</span><b>QED</b></div>",
        "<div class=\"af-proof-row\"><span>SpringReversal.z3</span><b>SAT 0</b></div></div></div>",
        "<div class=\"af-rcard-expanded\"><span class=\"af-rcard-kicker\">", tag2, "</span><h3>", esc(t2), "</h3><p>", esc(d2), "</p></div>",
        "<div class=\"af-rcard-collapsed\" aria-hidden=\"true\"><span class=\"af-rcard-plus\">", plus, "</span><span class=\"af-rcard-vlabel\">", tag2, "</span></div>",
        "</article>"
    ));

    out
}

fn render_bento_agent_card(en: bool) -> u8[>..] {
    let prompt_txt = tr(en, "Add agent approvals and weekly usage meter to the dashboard", "给控制台加上任务审批和本周智能体用量条");
    let card_title = tr(en, "Your agent finds and adds the right piece", "你的智能体直接检索并装入合适组件");
    let card_desc = tr(en, "Ask in plain words — it searches llms.txt, reads the spec, and installs clean K source.", "用自然语言提出需求，Agent 自动读取 llms.txt 与规格文档并完成安装。");
    let dash_crumb = tr(en, "Workspace / Dashboard", "工作台 / 控制台");
    let meter_lbl = tr(en, "Agent time this week", "本周智能体运行时间");
    let work_lbl = tr(en, "Working", "执行");
    let tool_lbl = tr(en, "Tools", "工具");

    var segs: u8[>..] = [];
    for i in 0..24 {
        let kind = if i < 11 { "a" } else if i < 19 { "b" } else { "c" };
        segs.append(str("<i class=\"seg-", kind, "\"></i>"));
    }

    str(
        "<article class=\"af-bento-card af-bento-card--wide\">",
        "<div class=\"af-bento-visual af-vis-agent\" aria-hidden=\"true\">",
        "<div class=\"af-mini-chat\"><div class=\"af-mini-bubble\">", esc(prompt_txt), "</div>",
        "<div class=\"af-mini-reply\"><span class=\"af-mini-dot\"></span><code>kui add approval-card metering-chart</code></div></div>",
        "<div class=\"af-mini-dash\"><div class=\"af-mini-dash-bar\">", esc(dash_crumb), "</div>",
        "<div class=\"af-mini-dash-body\"><div class=\"af-mini-dash-skel\"><span></span><span></span><span></span></div>",
        "<div class=\"af-mini-meter\"><div class=\"af-mini-meter-head\">", esc(meter_lbl), "</div>",
        "<div class=\"af-mini-meter-num\">34h 00m <em>", esc(work_lbl), " · ", esc(tool_lbl), "</em></div>",
        "<div class=\"af-mini-meter-bars\">", segs, "</div></div></div></div></div>",
        "<div class=\"af-bento-foot\"><h3>", esc(card_title), "</h3><p>", esc(card_desc), "</p></div>",
        "</article>"
    )
}

fn render_bento_orbit_card(en: bool) -> u8[>..] {
    let title = tr(en, "Connect in one line, any AI client", "一行索引接入任意 AI 编码客户端");
    let desc = tr(en, "KWork, KStudio, Claude Code, Cursor, and Codex — zero keys needed.", "支持 KWork、KStudio、Claude Code、Cursor 与 Codex，无需配置密钥。");
    str(
        "<article class=\"af-bento-card af-bento-card--orbit\">",
        "<div class=\"af-bento-visual af-vis-orbit\" aria-hidden=\"true\">",
        "<div class=\"af-orbit-ring af-orbit-ring--1\"></div>",
        "<div class=\"af-orbit-ring af-orbit-ring--2\"></div>",
        "<div class=\"af-orbit-ring af-orbit-ring--3\"></div>",
        "<div class=\"af-orbit-core\">KUI</div>",
        "<span class=\"af-orbit-node af-orbit-n1\">KWork</span>",
        "<span class=\"af-orbit-node af-orbit-n2\">Claude</span>",
        "<span class=\"af-orbit-node af-orbit-n3\">Cursor</span>",
        "<span class=\"af-orbit-node af-orbit-n4\">Codex</span>",
        "<span class=\"af-orbit-node af-orbit-n5\">KStudio</span>",
        "</div>",
        "<div class=\"af-bento-foot\"><h3>", esc(title), "</h3><p>", esc(desc), "</p></div>",
        "</article>"
    )
}

fn render_bento_cli_card(en: bool) -> u8[>..] {
    let title = tr(en, "One command, pure K files", "一条命令，纯 K 源码落盘");
    let desc = tr(en, "Install with the kui CLI or copy directly. Plain K modules, zero hidden dependencies.", "用 kui CLI 安装或直接复制源码。清晰的单文件模块，无外部黑盒依赖。");
    let copy_btn = ctrl_button(
        str("class=\"af-cli-copy\" data-copy=\"kui add button switch tabs\" data-kind=\"command\" aria-label=\"", tr(en, "Copy CLI command", "复制 CLI 命令"), "\""),
        copy_mark("copy", 13)
    );
    str(
        "<article class=\"af-bento-card\">",
        "<div class=\"af-bento-visual af-vis-cli\">",
        "<div class=\"af-cli-tree\" aria-hidden=\"true\">",
        "<div class=\"af-tree-row\">", cover_icon("folder", 13), "<span>ui/</span></div>",
        "<div class=\"af-tree-row is-indent\">", cover_icon("code", 13), "<span>button.k</span></div>",
        "<div class=\"af-tree-row is-indent\">", cover_icon("code", 13), "<span>switch.k</span></div>",
        "<div class=\"af-tree-row is-indent\">", cover_icon("code", 13), "<span>tabs.k</span></div>",
        "</div>",
        "<div class=\"af-cli-term\"><div class=\"af-cli-term-head\"><span>Terminal</span>", copy_btn, "</div>",
        "<code>kui add button switch tabs</code></div>",
        "</div>",
        "<div class=\"af-bento-foot\"><h3>", esc(title), "</h3><p>", esc(desc), "</p></div>",
        "</article>"
    )
}

fn render_bento_token_card(en: bool) -> u8[>..] {
    let title = tr(en, "Yours to change", "语义令牌，随处可定制");
    let desc = tr(en, "Pure KGPUI theme variables. Change a radius or accent color once, keep the rest.", "基于 KGPUI 语义变量。调整主色或圆角即刻全局联动，无需重写样式。");
    let save_lbl = tr(en, "Save", "保存");
    let cancel_lbl = tr(en, "Cancel", "取消");
    let primary_lbl = tr(en, "Primary", "主色");
    let radius_lbl = tr(en, "Radius", "圆角");

    str(
        "<article class=\"af-bento-card\" data-af-token-demo style=\"--demo-accent:#245bc4;--demo-radius:8px\">",
        "<div class=\"af-bento-visual af-vis-tokens\">",
        "<div class=\"af-tok-preview\">",
        "<span class=\"af-tok-tag\">Button · <b data-af-hex-label>#245BC4</b></span>",
        "<div class=\"af-tok-btns\"><button type=\"button\" class=\"af-tok-save\">", esc(save_lbl), "</button><button type=\"button\" class=\"af-tok-cancel\">", esc(cancel_lbl), "</button></div>",
        "</div>",
        "<div class=\"af-tok-controls\">",
        "<div class=\"af-tok-row\"><span class=\"af-tok-lbl\">", esc(primary_lbl), "</span><div class=\"af-tok-swatches\">",
        "<button type=\"button\" class=\"af-tok-dot is-active\" data-af-swatch=\"#245bc4\" style=\"background:#245bc4\" aria-label=\"Blue\"></button>",
        "<button type=\"button\" class=\"af-tok-dot\" data-af-swatch=\"#7142b6\" style=\"background:#7142b6\" aria-label=\"Violet\"></button>",
        "<button type=\"button\" class=\"af-tok-dot\" data-af-swatch=\"#08776d\" style=\"background:#08776d\" aria-label=\"Teal\"></button>",
        "<button type=\"button\" class=\"af-tok-dot\" data-af-swatch=\"#b93c67\" style=\"background:#b93c67\" aria-label=\"Rose\"></button>",
        "<button type=\"button\" class=\"af-tok-dot\" data-af-swatch=\"#d97706\" style=\"background:#d97706\" aria-label=\"Amber\"></button>",
        "</div></div>",
        "<div class=\"af-tok-row\"><label class=\"af-tok-lbl\" for=\"af-demo-radius\">", esc(radius_lbl), "</label>",
        "<input id=\"af-demo-radius\" class=\"af-tok-range\" type=\"range\" min=\"0\" max=\"18\" value=\"8\" data-af-radius aria-label=\"", esc(radius_lbl), "\">",
        "<span class=\"af-tok-val\" data-af-radius-label>8px</span></div>",
        "</div></div>",
        "<div class=\"af-bento-foot\"><h3>", esc(title), "</h3><p>", esc(desc), "</p></div>",
        "</article>"
    )
}

fn render_bento_theme_card(en: bool) -> u8[>..] {
    let title = tr(en, "Light and dark, built in", "深浅双主题与减弱动效内置");
    let desc = tr(en, "Every piece follows your system polarity, accent tokens, and reduced-motion preference.", "全部组件默认适配深浅双主题、高对比度与系统减弱动效偏好。");
    let toggle_lbl = tr(en, "Flip card contrast preview", "切换卡片深浅预览");
    let glyphs: (const u8[:])[15] = [
        "sparkles", "grid", "screen", "chart", "motion",
        "radar", "nodes", "shield", "keyboard", "tree",
        "layers", "sliders", "terminal", "code", "box",
    ];
    var tiles: u8[>..] = [];
    for i in 0..15 {
        let center_cls = if i == 7 { "af-theme-tile is-center" } else { "af-theme-tile" };
        tiles.append(str("<span class=\"", center_cls, "\">", cover_icon(glyphs[i], 16), "</span>"));
    }
    str(
        "<article class=\"af-bento-card af-bento-card--invert\" data-af-polarity-card>",
        "<button type=\"button\" class=\"af-polarity-switch\" data-af-polarity-toggle aria-pressed=\"false\" aria-label=\"", esc(toggle_lbl), "\"><span></span></button>",
        "<div class=\"af-bento-visual af-vis-theme\" aria-hidden=\"true\"><div class=\"af-theme-grid\">", tiles, "</div></div>",
        "<div class=\"af-bento-foot\"><h3>", esc(title), "</h3><p>", esc(desc), "</p></div>",
        "</article>"
    )
}

fn render_faq_items(en: bool, count: i64) -> u8[>..] {
    let q0 = tr(en, "What is KUI?", "KUI 是什么？");
    let a0 = if en {
        str("A pure K UI library of ", count, " components, complete screens, charts, and motion scenes built on official KGPUI v1.0.0. Copy any piece into your project and own the source.")
    } else {
        str("一套基于官方 KGPUI v1.0.0 的纯 K 组件库，包含 ", count, " 个组件、完整应用大屏、图表与动态插画。你可以直接引入模块，或用 CLI 将单个组件源码装入工程并完全拥有它。")
    };

    let q1 = tr(en, "Do I need React, Tailwind, or another UI framework?", "需要依赖 React、Tailwind 或其他 UI 框架吗？");
    let a1 = tr(en, "No. KUI is written 100% in K on top of official KGPUI v1.0.0. The same source renders natively on macOS Metal, Windows D3D12, Linux Vulkan, and browser Canvas2D.", "不需要。KUI 100% 使用 K 语言编写并直接运行于官方 KGPUI v1.0.0 之上，同一份源码即可在 macOS Metal、Windows D3D12、Linux Vulkan 与浏览器 Canvas2D 中原生渲染。");

    let q2 = tr(en, "How do I install a component?", "如何将组件安装到我的项目？");
    let a2 = tr(en, "Run kui init once in your K workspace, then run kui add <name> (for example kui add approval-card). You can also import kui/registry directly as a K module.", "在 K 工程目录执行一次 kui init，随后运行 kui add <组件名>（例如 kui add approval-card）即可复制源码；也可以直接通过 import kui from \"./kui/registry\" 引用完整组件库。");

    let q3 = tr(en, "Does it work with KWork, Claude Code, Cursor, or Codex?", "能配合 KWork、Claude Code、Cursor 或 Codex 使用吗？");
    let a3 = tr(en, "Yes. Point your coding agent to /llms.txt or any /md/<component>.md spec. Agents can search all components, inspect props, and run kui add cleanly without keys.", "可以。直接让编程智能体读取 /llms.txt 或任意组件的 /md/<id>.md 规格文件，即可自动选型、查看 API 并通过 kui add 安装源码，无需额外密钥。");

    let q4 = tr(en, "Does it support light and dark mode and custom accents?", "支持深浅双主题与自定义主色吗？");
    let a4 = tr(en, "Every component uses semantic KGPUI theme tokens for light and dark surfaces, six built-in accent presets plus custom hex colors, and respects reduced-motion settings.", "所有组件统一使用 KGPUI 语义主题令牌，内置浅色与深色两套表面体系、六种预设主色与自定义 HEX 调色，并自动遵循系统减弱动效偏好。");

    let q5 = tr(en, "Is everything free to use in commercial projects?", "全部组件都免费开源吗？可以用于商业项目吗？");
    let a5 = tr(en, "Yes. All 396 KUI components, complete screens, blocks, and the pure-K CLI are released under the MIT license with zero paywalls or seat limits.", "是的。全部 396 个组件、完整大屏、业务区块与纯 K CLI 均以 MIT 协议开源，无付费墙、无席位限制，可直接用于个人或商业项目。");

    let qs: (const u8[:])[6] = [q0, q1, q2, q3, q4, q5];
    let ans: (const u8[:])[6] = [a0, a1, a2, a3, a4, a5];
    let chev = cover_icon("chevron", 16);

    var out: u8[>..] = [];
    for i in 0..6 {
        let open_attr = if i == 0 { " open" } else { "" };
        out.append(str(
            "<details class=\"af-faq-item\"", open_attr, ">",
            "<summary><span>", esc(qs[i]), "</span>", chev, "</summary>",
            "<div class=\"af-faq-body\"><p>", esc(ans[i]), "</p></div>",
            "</details>"
        ));
    }
    out
}

fn cover_page(site_root: const u8[:], en: bool, revision: const u8[:]) -> u8[>..] {
    let base = if en { "/en" } else { "" };
    let locale = if en { "en" } else { "zh" };
    let count = kui_catalog::item_count() - 1;
    let arrow = cover_icon("arrowRight", 14);

    let hero_pill_text = if en {
        str(count, " pure-K components, screens & blocks")
    } else {
        str(count, " 个纯 K 组件、大屏与区块")
    };
    let description = tr(
        en,
        "Pure K + KGPUI components for agents, native desktop, and web.",
        "面向智能体、原生桌面与 Web 的纯 K + KGPUI 组件库。"
    );

    // Quiet monochrome platform strip
    let strip_vals: (const u8[:])[6] = [
        "macOS Metal", "Windows D3D12", "Linux Vulkan", "Web Canvas", "KGPUI v1.0.0", "kui CLI",
    ];
    var strip_items: u8[>..] = [];
    for i in 0..6 {
        strip_items.append(str("<li>", strip_vals[i], "</li>"));
    }

    // Category-tabbed live component showcase
    var cat_tabs: u8[>..] = [];
    var cat_panels: u8[>..] = [];
    render_library_sections(en, base, cat_tabs, cat_panels);

    // Complete Screens left rail (6 live interactive pure-K stories)
    let rev_esc = esc(revision);
    let live_url = str("/stories/v/", rev_esc, "/?story=mission-control&amp;lang=", locale);
    let tab_ids: (const u8[:])[6] = ["mission-control", "agent-graph", "approval-card", "cost-waterfall", "glow-keyboard", "agent-tree"];
    let tab_icons: (const u8[:])[6] = ["radar", "nodes", "shield", "chart", "keyboard", "tree"];
    let tab_zh: (const u8[:])[6] = ["任务指挥台", "智能体拓扑", "审批卡片", "成本瀑布流", "流光键盘", "智能体树"];
    let tab_en: (const u8[:])[6] = ["Mission Control", "Agent Graph", "Approval Card", "Cost Waterfall", "Glow Keyboard", "Agent Tree"];
    var showcase_tabs: u8[>..] = [];
    for idx in 0..6 {
        let sid = tab_ids[idx];
        let active = if idx == 0 { "true" } else { "false" };
        let href = str(base, "/kui/components/", sid, "/");
        let story_src = str("/stories/v/", rev_esc, "/?story=", sid, "&amp;lang=", locale);
        let label = if en { tab_en[idx] } else { tab_zh[idx] };
        showcase_tabs.append(str(
            "<button type=\"button\" class=\"live-tab af-screen-tab\" data-cover-story=\"", sid,
            "\" data-cover-title=\"", esc(label),
            "\" data-cover-href=\"", href,
            "\" data-cover-src=\"", story_src,
            "\" aria-pressed=\"", active, "\">",
            cover_icon(tab_icons[idx], 15), "<span>", esc(label), "</span></button>"
        ));
    }

    let stage_copy_btn = ctrl_button(
        str(
            "class=\"af-stage-cli\" data-cover-stage-copy data-copy=\"kui add mission-control\" data-kind=\"command\" aria-label=\"",
            tr(en, "Copy CLI command", "复制安装命令"), "\""
        ),
        str("<code>kui add mission-control</code>", copy_mark("copy", 13))
    );

    let view_all_text = if en { str("Browse all ", count, " components") } else { str("浏览全部 ", count, " 个组件") };
    let banner_copy = if en {
        str("MIT open source. All ", count, " pure-K components, screens, and blocks — free forever.")
    } else {
        str("MIT 协议完全开源，全部 ", count, " 个纯 K 组件、大屏与区块免费使用、持续更新。")
    };

    var html = read_text(kui_catalog::path_join(site_root, "cover/page.html"));
    replace_in_place(html, "{product_intro}", product_intro());
    replace_in_place(html, "{base}", base);
    replace_in_place(html, "{live_locale}", locale);
    replace_in_place(html, "{arrow}", arrow);
    replace_in_place(html, "{hero_badge}", tr(en, "MIT", "MIT 开源"));
    replace_in_place(html, "{hero_pill_text}", hero_pill_text);
    replace_in_place(html, "{hero_h1}", tr(en, "UI for AI &amp; native apps", "为 AI 与原生构建的界面"));
    replace_in_place(html, "{description}", description);
    replace_in_place(html, "{explore}", tr(en, "Browse library", "浏览组件库"));
    replace_in_place(html, "{get_started}", tr(en, "Get started", "快速开始"));
    replace_in_place(html, "{strip_label}", tr(en, "One pure K source across", "同一份纯 K 源码，原生运行于"));
    replace_in_place(html, "{strip_items}", strip_items);

    replace_in_place(html, "{lib_heading}", tr(en, "Agents first,<br>the rest of your app too", "智能体优先，<br>亦覆盖完整应用"));
    replace_in_place(html, "{lib_copy}", tr(en, "Approvals, reasoning streams, and tool calls alongside buttons, tables, and full screens. Every piece is pure K source with light and dark built in.", "从审批卡片、思考过程、工具调用到按钮、表格与完整大屏。每个组件都是独立纯 K 源码，开箱支持深浅双主题。"));
    replace_in_place(html, "{lib_tabs_aria}", tr(en, "Component categories", "组件分类"));
    replace_in_place(html, "{cat_tabs}", cat_tabs);
    replace_in_place(html, "{cat_panels}", cat_panels);
    replace_in_place(html, "{view_all}", view_all_text);

    replace_in_place(html, "{spotlight_sr}", tr(en, "Architecture highlights", "架构特性"));
    replace_in_place(html, "{spotlight_cards}", render_spotlight_cards(en));

    replace_in_place(html, "{live_heading}", tr(en, "Complete screens,<br>not just parts", "完整应用页面，<br>不止零散控件"));
    replace_in_place(html, "{live_note}", tr(en, "Full layouts you can drop straight into your app. Every screen below runs live on our pure K engine — click around to test.", "可直接接入应用的完整工作流界面。以下画面均由纯 K 引擎实时驱动，点击左侧列表即可交互体验。"));
    replace_in_place(html, "{live_tabs_aria}", tr(en, "Complete screens", "完整应用页面"));
    replace_in_place(html, "{showcase_tabs}", showcase_tabs);
    replace_in_place(html, "{initial_screen_title}", if en { tab_en[0] } else { tab_zh[0] });
    replace_in_place(html, "{stage_copy_btn}", stage_copy_btn);
    replace_in_place(html, "{live_open}", tr(en, "Inspect", "查看源码"));
    replace_in_place(html, "{live_url}", live_url);

    replace_in_place(html, "{banner_heading}", tr(en, "Every screen, ready to ship", "每个页面，开箱即用"));
    replace_in_place(html, "{banner_copy}", banner_copy);
    replace_in_place(html, "{banner_primary}", tr(en, "Explore all components", "浏览全部组件"));
    replace_in_place(html, "{banner_secondary}", tr(en, "Read the docs", "阅读文档"));

    replace_in_place(html, "{own_heading}", tr(en, "Built for agents,<br>code you own", "为智能体打造，<br>源码归你所有"));
    replace_in_place(html, "{own_copy}", tr(en, "Connect once and your coding agent finds and adds the right piece. Each lands as a clean K file — yours to change, light and dark built in.", "一次接入即可让编程智能体检索文档并安装合适组件。每个组件以清晰的纯 K 文件落盘，内置深浅主题。"));
    replace_in_place(html, "{bento_agent_card}", render_bento_agent_card(en));
    replace_in_place(html, "{bento_orbit_card}", render_bento_orbit_card(en));
    replace_in_place(html, "{bento_cli_card}", render_bento_cli_card(en));
    replace_in_place(html, "{bento_token_card}", render_bento_token_card(en));
    replace_in_place(html, "{bento_theme_card}", render_bento_theme_card(en));

    replace_in_place(html, "{faq_heading}", tr(en, "Questions, answered", "常见问题"));
    replace_in_place(html, "{faq_items}", render_faq_items(en, count));
    html
}
