// KUI StoryHost — unified interactive host for ButtonGallery and all 397 catalog stories.
// Preview = Source: renders directly from `kui/registry/components/mod.k`.

namespace kui_story;

import std;
import kui.engine.color;
import kui.engine.style;
import kui.engine.state;
import kui.engine.element;
import kui.foundation.tokens;
import kui.foundation.theme;
import kui.primitives.family;
import kui.components.mod;
import .gallery;
import .kense_showcase;

struct StoryHost {
    story_id: u8[..128] = [],
    gallery: ButtonGallery,
    show_chrome: bool = false,
}

fn story_host_new(story_id: const u8[:], show_chrome: bool = false) -> StoryHost {
    var sid: u8[..128] = [];
    let key = story_key(story_id);
    let n = min(key.len, 128);
    if n > 0 { sid.append(key[0..n]); }
    StoryHost {
        story_id: sid,
        gallery: gallery_new(),
        show_chrome: show_chrome,
    }
}

// StoryHost::select accepts the documentation deep links as well as registry IDs.
fn story_key(id: const u8[:]) -> const u8[:] {
    if id == "theme-switch:eclipse" { return "theme-switch-eclipse"; }
    if id == "theme-switch:split" { return "theme-switch-split"; }
    if id == "theme-switch:rise" { return "theme-switch-rise"; }
    if id == "theme-switch:reveal" { return "theme-switch"; }
    id
}

fn is_theme_story(id: const u8[:]) -> bool {
    id == "theme-switch" || id == "theme-switch-split" || id == "theme-switch-rise" || id == "theme-switch-eclipse"
}

// extra_story/pro_screens.rs, family_story.rs and its workspace, fields and collections modules.
fn is_fullbleed_story(id: const u8[:]) -> bool {
    let ids: (const u8[:])[49] = [
        "gradient-floor", "app-shell", "app-shell-flat", "agent-activity",
        "agents", "inbox", "agent-inbox-board", "agent-memory",
        "agent-orchestration", "agent-permissions", "agent-run-detail", "agent-schedules",
        "agent-skills", "agent-tasks", "agent-thread", "agent-tool-calls",
        "agent-usage", "assistant-home", "assistant-overview", "agent-chat",
        "agent-chat-rail", "agent-chat-progress", "agent-run", "ai-chat-revenue",
        "ai-chat-spend", "onboarding", "onboarding-website", "onboarding-brand",
        "onboarding-tone", "onboarding-ready", "settings-general", "settings-profile",
        "settings-preferences", "settings-models", "settings-members", "settings-subscription",
        "settings-notifications", "settings-privacy", "settings-security", "analytics",
        "crm", "evals", "files", "folder",
        "integrations", "kanban", "workflow-builder", "prompt-explorer",
        "brand-regions",
    ];
    for key in ids { if id == key { return true; } }
    false
}

// apps/story/src/extra_story/affect_pro.rs separates edge-to-edge blocks from padded stories.
fn is_affect_block(id: const u8[:]) -> bool {
    let ids: (const u8[:])[15] = [
        "glow-keyboard", "integration-flow", "agent-gallery", "app-directory",
        "client-context", "invoice-credit", "kpi-board", "live-session",
        "metrics-dashboard", "mission-control", "mission-timeline", "pricing-plans",
        "revenue-chat", "run-inspector", "task-board",
    ];
    for key in ids { if key == id { return true; } }
    false
}

fn is_affect_demo(id: const u8[:]) -> bool {
    let ids: (const u8[:])[98] = [
        "blur-crossfade", "gradient-text", "tilt-card", "glass-folder",
        "inspect-agent-card", "inspect-composer", "model-menu", "outreach-branches",
        "progress-pill", "project-flow", "voice-capture", "world-map",
        "ai-answer", "chat-composer", "cited-answer", "model-picker",
        "thinking-state", "writing-assistant", "command-menu", "integration-picker",
        "billing-schedule", "integration-settings", "prompt-library", "stepper-form",
        "dropzone", "breakdown-chart", "compact-breakdown", "experiment-card",
        "kpi-chart", "metering-chart", "model-usage", "trend-chart",
        "data-table", "project-card", "stat-card", "setup-guide",
        "toaster", "comments-panel", "agent-checkpoints", "agent-crew",
        "agent-cursors", "agent-findings", "agent-fleet", "agent-graph",
        "agent-inbox", "agent-lanes", "agent-ledger", "agent-metro-map",
        "agent-monitor", "agent-overlap-map", "agent-queue", "agent-recap",
        "agent-router", "agent-sequence", "agent-state-machine", "agent-steering",
        "agent-timing", "agent-trail", "agent-tree", "agent-workbench",
        "approval-card", "approval-gates", "autonomy-dial", "away-summary",
        "collaboration-stream", "commit-trail", "conflict-radar", "context-compaction",
        "context-map", "cost-waterfall", "decision-card", "decision-tree",
        "delegate-board", "diff-timeline", "fallback-chain", "fan-out-grid",
        "flow-builder", "handoff-swimlanes", "inline-diff", "judge-bracket",
        "memory-graph", "memory-panel", "model-router", "parallel-attempts",
        "permission-request", "plan-vs-actual", "rate-limit-planner", "reasoning-summary",
        "repo-map", "response-stream", "review-center", "root-cause-tree",
        "run-controls", "running-now", "scheduled-runs", "tool-access-map",
        "trace-waterfall", "voice-session",
    ];
    for key in ids { if key == id { return true; } }
    false
}

fn is_library_story(id: const u8[:]) -> bool {
    let ids: (const u8[:])[76] = [
        "checkbox", "multi-select", "number-field", "tag-input",
        "radio-group", "segmented-control", "slider", "chip-group",
        "mention-input", "emoji-picker", "color-picker", "shortcut-recorder",
        "calendar", "date-picker", "time-picker", "date-range-picker",
        "phone-input", "rich-text-editor", "file-dropzone", "avatar-upload",
        "chat-thread", "starter-prompts", "ai-translate", "agent-timeline",
        "context-window", "agent-status", "tool-call", "agent-plan",
        "reasoning-block", "source-cards", "generation-stats", "comment-thread",
        "code-suggestion", "model-card", "provider-keys", "connector-setup",
        "ai-command", "share-access", "team-switcher", "tooltip",
        "scroll-area", "drawer", "accordion", "breadcrumb",
        "tree-view", "confirm-popover", "pagination", "filter-toolbar",
        "sortable-data-table", "reorderable-list", "expandable-card", "hover-card",
        "expandable-text", "toc-progress", "code-block", "json-viewer",
        "data-grid", "lightbox-gallery", "alert", "toast",
        "progress", "skeleton", "badge", "card",
        "avatar", "usage-meter", "onboarding-checklist", "stepper",
        "avatar-group", "timeline", "metric-card", "sparkline",
        "bar-chart", "activity-heatmap", "line-chart", "donut-chart",
    ];
    for key in ids { if id == key { return true; } }
    false
}

fn is_control_story(id: const u8[:]) -> bool {
    let ids: (const u8[:])[32] = [
        "button", "action-button", "split-button", "button-group",
        "floating-button-group", "expanding-button-group", "copy-button", "action-swap",
        "icon-morph", "confirm-morph", "theme-switch", "input",
        "textarea", "password-field", "password-strength", "search-field",
        "expanding-search", "inline-edit", "dialog", "popover",
        "tabs", "combobox", "select", "switch",
        "resizable-panels", "empty-state", "hold-to-confirm", "swipe-actions",
        "reactions", "dropdown-menu", "context-menu", "user-menu",
    ];
    for key in ids { if id == key { return true; } }
    false
}

// Logical scene heights and picker anchors from FamilyStory::render. A negative
// inset denotes a centered scene. An embedded preview may grow beyond this height.
fn story_geometry(id: const u8[:], width: f32) -> f32, f32 {
    let narrow = width < 532.0;
    if id == "date-picker" { return if narrow { 539.0 } else { 583.0 }, if narrow { 17.0 } else { 33.0 }; }
    if id == "time-picker" { return if narrow { 481.0 } else { 520.0 }, if narrow { 66.0 } else { 94.0 }; }
    if id == "date-range-picker" { return if narrow { 571.0 } else { 567.0 }, if narrow { 57.0 } else { 109.0 }; }
    if id == "mention-input" { return if narrow { 481.0 } else { 520.0 }, if narrow { 56.0 } else { 101.0 }; }
    if id == "shortcut-recorder" {
        if width < 620.0 { return 980.0, 16.0; }
        return 560.0, -1.0;
    }
    if id == "ai-translate" { return 600.0, if narrow { 32.0 } else { 106.0 }; }
    if id == "tool-call" { return 520.0, if narrow { 32.0 } else { 90.0 }; }
    if id == "agent-inbox" { return if width < 708.0 { 1200.0 } else { 640.0 }, if width < 520.0 { 20.0 } else { 56.0 }; }
    if id == "context-window" {
        // The grid has 20 columns, 10 rows, 2px gutters and a 6px threshold gap.
        // The story adds 8px per side and the panel has a 1px border and 16px padding.
        let grid = max(160.0,min(488.0,width-50.0));
        let actions = if width < 354.0 {40.0} else {0.0};
        return 475.0+grid*0.5+actions,25.0;
    }
    if id == "agent-plan" { return 520.0, if narrow { 25.0 } else { 54.0 }; }
    if id == "generation-stats" { return 520.0, if narrow { 55.0 } else { 152.0 }; }
    if id == "reasoning-block" { return 670.0, 52.0; }
    if id == "provider-keys" { return if narrow { 862.0 } else { 776.0 }, if narrow { 25.0 } else { 53.0 }; }
    if id == "json-viewer" { return 646.0, -1.0; }
    if id == "user-menu" { return 626.0, -1.0; }
    if id == "icon-morph" && narrow { return 560.0, -1.0; }
    if is_theme_story(id) { return 220.0, -1.0; }
    if id == "gradient-floor" { return 408.0, -1.0; }
    if is_fullbleed_story(id) { return 760.0, -1.0; }
    if id == "social-proof-toast" { return 300.0, -1.0; }
    return 520.0, -1.0;
}

fn story_min_viewport(story: const u8[:]) -> f32, f32 {
    if story == "agent-graph" { return 1020.0, 580.0; }
    if story == "agent-tree" { return 920.0, 600.0; }
    if story == "agent-sequence" { return 860.0, 690.0; }
    if story == "agent-fleet" { return 860.0, 760.0; }
    if story == "agent-router" { return 840.0, 710.0; }
    if story == "judge-bracket" { return 840.0, 770.0; }
    if story == "comments-panel" { return 840.0, 760.0; }
    if story == "memory-panel" { return 840.0, 755.0; }
    if story == "diff-timeline" { return 840.0, 720.0; }
    if story == "command-menu" { return 840.0, 700.0; }
    if story == "approval-gates" || story == "root-cause-tree" { return 840.0, 670.0; }
    if story == "collaboration-stream" || story == "inline-diff" { return 840.0, 650.0; }
    if story == "chat-thread" { return 840.0, 625.0; }
    if story == "agent-queue" { return 840.0, 620.0; }
    if story == "referral-card" || story == "voice-session" { return 840.0, 600.0; }
    if story == "ask-your-data" || story == "agent-cursors" || story == "ai-answer" { return 840.0, 585.0; }
    if story == "trace-waterfall" { return 840.0, 575.0; }
    if story == "model-usage" { return 840.0, 560.0; }
    if story == "cost-waterfall" { return 960.0, 580.0; }
    if story == "model-training" || story == "agent-metro-map" || story == "agent-crew"
        || story == "agent-state-machine" || story == "model-picker" || story == "prompt-cache"
        || story == "breakdown-chart" || story == "repo-map" || story == "training-run"
        || story == "mixture-of-experts" || story == "scheduled-runs" || story == "vector-search"
        || story == "agent-recap" || story == "cited-answer" || story == "model-router"
        || story == "agent-handoff" || story == "away-summary" {
        return 840.0, 620.0;
    }
    return 0.0, 0.0;
}

// Use the same canvas constraints for live and exported frames.
fn preview_size(id: const u8[:], w: f32, h: f32) -> f32, f32 {
    if is_fullbleed_story(id) { return w, h; }
    let height, _ = story_geometry(id, w);
    let min_w, min_h = story_min_viewport(id);
    if w < 480.0 { return w, max(height, h); }
    return max(min_w, w), max(height, max(min_h, h));
}

fn render_story(host: StoryHost&, ui: kui_ui::Ui&) -> kui_ui::El {
    if host.story_id.len == 0 || host.story_id == "gallery" {
        return host.gallery.render_gallery(ui);
    }

    let sc_el, sc_ok = try_render_kense_showcase(ui, host.story_id);
    if sc_ok && !host.show_chrome {
        return sc_el;
    }

    let theme = kui::theme_global();
    let c = theme.tokens.colors;
    let body = if sc_ok {
        sc_el
    } else {
        let comp_el, _ = kui::render_component_demo(host.story_id, ui);
        comp_el
    };

    let p = kui::paint_get();
    let id = host.story_id;
    if !host.show_chrome && (is_fullbleed_story(id) || is_theme_story(id)) {
        return kui_ui::div(ui).size_full().flex_col().items_stretch()
            .overflow_hidden().bg(p.stage).text_color(p.ink).child(body);
    }

    var stage = kui_ui::div(ui)
        .size_full()
        .flex_col()
        .bg(c.background);

    if host.show_chrome {
        let t_btn_id = kui_ui::eid_hash("story-chrome-theme");
        let l_btn_id = kui_ui::eid_hash("story-chrome-lang");
        if ui.was_clicked(t_btn_id) {
            kui::theme_global_mut().toggle_mode();
            kui::sync_theme_to_ui(ui);
        }
        if ui.was_clicked(l_btn_id) {
            ui.chinese = !ui.chinese;
        }
        stage = stage.child(
            kui_ui::div(ui)
                .w_full().h(40.0).px_pad(16.0)
                .bg(p.panel).border_b_1().border_color(p.line)
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, str("KUI · ", host.story_id)).text_size(12.0).font_mono().text_color(p.ink))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(
                            kui_ui::div(ui).id_u64(t_btn_id).role(kgpui::Role.Button).tab_index(0)
                                .h(24.0).px_pad(8.0).rounded(6.0).bg(p.stage).hover_bg(p.hover)
                                .flex_row().items_center().cursor_pointer()
                                .child(kui_ui::text_el(ui, if ui.dark_mode { "Dark" } else { "Light" }).text_size(11.0).text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).id_u64(l_btn_id).role(kgpui::Role.Button).tab_index(0)
                                .h(24.0).px_pad(8.0).rounded(6.0).bg(p.stage).hover_bg(p.hover)
                                .flex_row().items_center().cursor_pointer()
                                .child(kui_ui::text_el(ui, if ui.chinese { "ZH" } else { "EN" }).text_size(11.0).text_color(p.ink))
                        )
                )
        );
    }

    let narrow = ui.viewport_w < 532.0;
    let lib = is_library_story(id);
    let height, inset = story_geometry(id, ui.viewport_w);
    let whole = is_affect_block(id);
    let inset_demo = is_affect_demo(id);
    let backdrop = if whole || inset_demo {
        kui_ui::rgb(if ui.dark_mode { 0x0c0c0e } else { 0xf8f8fa })
    } else { p.stage };
    var scene = kui_ui::div(ui).relative().w_full().flex_none().flex_col()
        .items_center().justify_center().bg(backdrop).text_color(p.ink).text_size(14.0);
    if whole { scene = scene.items_stretch(); }
    if inset_demo {
        let small = ui.viewport_w < 520.0;
        scene = scene.px_pad(if small { 16.0 } else { 44.0 }).py_pad(if small { 20.0 } else { 44.0 });
    }
    if lib || is_control_story(id) {
        scene = scene.px_pad(8.0);
        if lib { scene = scene.py_pad(24.0); }
        if narrow && (id == "time-picker" || id == "date-picker") { scene = scene.px_pad(17.0); }
        if narrow && id == "mention-input" { scene = scene.px_pad(25.0); }
        if id == "provider-keys" { scene = scene.p(inset); }
        if id == "shortcut-recorder" { scene = scene.p(if ui.viewport_w < 620.0 { 16.0 } else { 24.0 }); }
    }
    if inset >= 0.0 { scene = scene.justify_start().pt(inset); }
    let available = ui.viewport_h - (if host.show_chrome { 40.0 } else { 0.0 });
    // The full-block GPUI story lives in a scroll area. Its intrinsic height
    // remains stable when a filter reduces the number of rows.
    scene = scene.min_h(if whole { 520.0 } else { max(height, available) });
    stage.bg(if whole { c.background } else { backdrop }).child(
        kui_ui::div(ui).id(str("story-stage-", id)).flex_1().min_h_0().w_full()
            .overflow_y_scroll().flex_col().child(scene.child(body))
    )
}
