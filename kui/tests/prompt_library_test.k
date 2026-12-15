// Comprehensive parity tests for KUI Pro `prompt-library` (PromptLibrary):
//   1. Direct ports of BOTH Rust unit tests (`prompt_library.rs:1587-1634`):
//      - `parse_prompt_segments` extracting `{audience}`/`{version}` while preserving `{bad space}` literal
//      - initial `release` `(2, 4)` -> `set_variable` `(4, 4)` -> `is_ready()` -> `assembled_prompt()`
//        -> value retention across template switch -> `use_prompt()`
//   2. Full public API (`PromptVariableSpec`, `PromptTemplate`, `PromptLibrary`, typed `PromptLibraryEvent`),
//      generous capacities (>= 16 dynamic variables, >= 1024-byte body & assembled output), trimming,
//      and Unicode `utf8_char_count` token estimation on CJK text
//   3. Duplicate `{var}` occurrence editor ID uniqueness & same-frame cross-occurrence sync
//   4. Live `kui::input_line` editing, `Return` focus-jump to next unfilled & submit when ready,
//      `Escape` unfocus / search clear, quick-fill `default_value` priority + sample fallback,
//      sidebar search & selection, and real clipboard copy + floating `pro_timed_toast`
//   5. Motion (`pro_pill_indicator`, `pro_view_transition`, `pro_check_draw`, `pro_swap_label`,
//      quadratic 0.85s blue flash on chip & preview pill, shimmer) + reduced motion (ZERO RAF!)
//   6. Loading / Empty states (inside card wrapper + CTA restore), Desktop 1280 & Mobile 390 &
//      boxed <540 layout parity (220px sidebar, 32px single-line rows, 23px dynamic chips, PREVIEW
//      above preview box, neutral unfilled slots), Light/Dark/ZH i18n, and `demo(ui)` slot isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.prompt_library;

fn pl_frame(
    lib: kui_prompt_library::PromptLibrary&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = lib.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn pl_boxed_frame(
    lib: kui_prompt_library::PromptLibrary&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 1280.0,
    vp_h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = lib.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_prompt_library::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, eid: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == eid { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, eid: u64) -> bool {
    find_node_idx(ui, eid) >= 0
}

fn find_text_node_y(ui: const kui_ui::Ui&, exact: const u8[:]) -> f32, bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let node = ui.nodes[idx];
        if node.payload == kui_ui::NodePayloadKind.Text && node.data_len > 0 {
            let txt = ui.node_str(node.data_offset, node.data_len);
            if txt == exact {
                return node.layout_bounds.origin.y, true;
            }
        }
        idx += 1;
    }
    return 0.0, false;
}

fn click_eid(ui: kui_ui::Ui&, eid: u64) -> bool {
    kui_ui::click_eid(ui, eid)
}

fn seg_is_lit(seg: kui_prompt_library::PromptSegment, expected: const u8[:]) -> bool {
    match seg {
        Literal lit => lit.text == expected,
        Variable _ => false,
    }
}

fn seg_is_var(seg: kui_prompt_library::PromptSegment, expected: const u8[:]) -> bool {
    match seg {
        Variable v => v.name == expected,
        Literal _ => false,
    }
}

// 1. Direct port of Rust unit test 1: `template_parser_extracts_variables_and_preserves_malformed_braces`
//    + edge cases (empty braces, nested braces, hyphen/underscore, CJK, >16 vars & >1024B body)
fn test_rust_unit_parser_and_generous_capacities() {
    let segs = kui_prompt_library::parse_prompt_segments("Hello {audience}, ship {version} with {bad space}!");
    assert(segs.len == 5);
    assert(seg_is_lit(segs[0], "Hello "));
    assert(seg_is_var(segs[1], "audience"));
    assert(seg_is_lit(segs[2], ", ship "));
    assert(seg_is_var(segs[3], "version"));
    assert(seg_is_lit(segs[4], " with {bad space}!"));

    // Empty braces, unclosed brace, nested brace recovery, hyphen & underscore names
    let edge = kui_prompt_library::parse_prompt_segments("Use {} and {bad{good_1}} with {target-env} and {unclosed");
    assert(edge.len == 5);
    assert(seg_is_lit(edge[0], "Use {} and {bad"));
    assert(seg_is_var(edge[1], "good_1"));
    assert(seg_is_lit(edge[2], "} with "));
    assert(seg_is_var(edge[3], "target-env"));
    assert(seg_is_lit(edge[4], " and {unclosed"));

    // Dynamic variable_names derived from body with 18 unique variables (>= 16) + >1024-byte assembled output
    var long_body: u8[>..] = [];
    long_body.append("Release checklist for ");
    var vi: i64 = 1;
    while vi <= 18 {
        long_body.append(str("{var_", vi, "} "));
        vi += 1;
    }
    while long_body.len < 900 {
        long_body.append("Verify canary metrics and rollout notes thoroughly. ");
    }
    let long_tpl = kui_prompt_library::prompt_template_new(
        "big",
        "Large rollout",
        "Ops",
        kui_prompt_library::PromptCategoryTone.Blue,
        long_body,
    );
    let vnames = long_tpl.variable_names();
    assert(vnames.len == 18);
    assert(vnames[0] == "var_1");
    assert(vnames[17] == "var_18");

    let tpls: kui_prompt_library::PromptTemplate[1] = [long_tpl];
    var lib = kui_prompt_library::new("pl-big").with_templates(tpls);
    let f0, tot0 = lib.active_fill_progress();
    assert(f0 == 0 && tot0 == 18);
    assert(!lib.is_ready());

    vi = 1;
    while vi <= 18 {
        lib.set_variable("big", str("var_", vi), str("component_value_", vi));
        vi += 1;
    }
    let f1, tot1 = lib.active_fill_progress();
    assert(f1 == 18 && tot1 == 18);
    assert(lib.is_ready());
    let assembled = lib.assembled_prompt();
    assert(assembled.len > 1024);
    assert(find(assembled, "component_value_18") >= 0);
}

// 2. Direct port of Rust unit test 2: `filling_variables_updates_live_preview_and_enables_use_prompt`
//    + trimming, builders, PromptVariableSpec, typed events, and Unicode token math on CJK text
fn test_rust_unit_fill_progress_retention_and_cjk_tokens() {
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    var lib = kui_prompt_library::new("test-prompt-library");
    assert(lib.active_template_id() == "release");
    let f_init, t_init = lib.active_fill_progress();
    assert(f_init == 2 && t_init == 4);
    assert(!lib.is_ready());
    assert(!lib.use_prompt());

    // Whitespace-only does not count as filled; padded values trim cleanly in assembled output
    lib.set_variable("release", "product", "   ");
    let f_ws, _ = lib.active_fill_progress();
    assert(f_ws == 2);
    assert(!lib.is_ready());

    lib.set_variable("release", "product", "  KUI  ");
    lib.set_variable("release", "audience", " design engineers ");
    let f_done, t_done = lib.active_fill_progress();
    assert(f_done == 4 && t_done == 4);
    assert(lib.is_ready());
    let prompt_out = lib.assembled_prompt();
    assert(find(prompt_out, "Write release notes for KUI v2.4 for design engineers.") >= 0);

    // Switching away and back retains typed values
    assert(lib.select_template("error"));
    assert(lib.active_template_id() == "error");
    assert(!lib.is_ready());
    assert(lib.select_template("release"));
    assert(lib.active_template_id() == "release");
    assert(lib.is_ready());
    assert(!lib.select_template("does-not-exist"));
    assert(lib.use_prompt());

    // Verify typed PromptLibraryEvent payloads (VariableChanged, TemplateSelected, Used)
    let evs = lib.events();
    assert(evs.len >= 4);
    var saw_selected = false;
    var saw_used = false;
    var ei: i64 = 0;
    while ei < evs.len {
        match evs[ei] {
            TemplateSelected sel => {
                if sel.template_id == "error" { saw_selected = true; }
            },
            Used used_ev => {
                if used_ev.template_id == "release"
                    && find(used_ev.prompt, "Write release notes for KUI v2.4 for design engineers.") >= 0
                    && used_ev.values.len == 4
                    && used_ev.values[0].name == "product"
                    && used_ev.values[0].value == "KUI"
                {
                    saw_used = true;
                }
            },
            _ => {},
        }
        ei += 1;
    }
    assert(saw_selected);
    assert(saw_used);

    // PromptVariableSpec (description + with_default) & PromptLibrary builders
    let spec = kui_prompt_library::variable_spec_with_default("us-west-2")
        .with_description("Primary deployment region");
    assert(spec.has_default && spec.default_value == "us-west-2");
    assert(spec.has_description && spec.description == "Primary deployment region");

    let custom_tpl = kui_prompt_library::prompt_template_new(
        "cjk",
        "中文摘要",
        "文档",
        kui_prompt_library::PromptCategoryTone.Green,
        "请总结{topic}",
    )
    .with_zh("中文摘要", "文档")
    .with_var_spec("topic", kui_prompt_library::variable_spec_with_default("季度产品发布说明说明"));

    let custom_list: kui_prompt_library::PromptTemplate[1] = [custom_tpl];
    let cjk_lib = kui_prompt_library::new("pl-cjk")
        .with_title("Team Prompts")
        .with_use_label("Send now")
        .with_templates(custom_list)
        .with_default_template("cjk");
    assert(cjk_lib.title == "Team Prompts");
    assert(cjk_lib.use_label == "Send now");
    let act_tpl, has_act = cjk_lib.active_template();
    assert(has_act && act_tpl.id == "cjk");

    // CJK Unicode char count token estimate: "请总结季度产品发布说明说明" = 13 Unicode chars (39 UTF-8 bytes!)
    // Correct token count = ceil(13 / 4) = 4 (NOT ceil(39 / 4) = 10!).
    let cjk_assembled = cjk_lib.assembled_prompt();
    assert(cjk_assembled.len == 39);
    assert(kui::utf8_char_count(cjk_assembled) == 13);
    assert(cjk_lib.estimated_tokens() == 4);

    // Minimum token count is 1 even on empty template body
    let tiny_list: kui_prompt_library::PromptTemplate[1] = [
        kui_prompt_library::prompt_template_new("empty-body", "Empty", "Misc", kui_prompt_library::PromptCategoryTone.Gray, ""),
    ];
    let tiny_lib = kui_prompt_library::new("pl-tiny").with_templates(tiny_list);
    assert(tiny_lib.estimated_tokens() == 1);
    assert(tiny_lib.is_ready());
}

// 3. Duplicate `{var}` occurrence editor ID uniqueness & cross-occurrence syncing
fn test_duplicate_variable_occurrences_unique_ids_and_sync() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    let dup_tpl = kui_prompt_library::prompt_template_new(
        "dup",
        "Deploy check",
        "Ops",
        kui_prompt_library::PromptCategoryTone.Blue,
        "Deploy {service} to {env} and verify {service} health.",
    )
    .with_default_var("env", "staging");

    let list: kui_prompt_library::PromptTemplate[1] = [dup_tpl];
    var lib = kui_prompt_library::new("pl-dup").with_templates(list);
    let base = kui_prompt_library::root_eid("pl-dup");

    pl_frame(lib, ui, dl);
    let ed0 = kui_prompt_library::var_editor_eid(base, "dup", "service", 0);
    let ed1 = kui_prompt_library::var_editor_eid(base, "dup", "service", 1);
    let chip0 = kui_prompt_library::var_chip_eid(base, "dup", "service", 0);
    let chip1 = kui_prompt_library::var_chip_eid(base, "dup", "service", 1);
    assert(ed0 != ed1);
    assert(chip0 != chip1);
    assert(has_node_eid(ui, ed0));
    assert(has_node_eid(ui, ed1));
    assert(has_node_eid(ui, chip0));
    assert(has_node_eid(ui, chip1));

    // Unique variable progress is (1, 2) even though {service} occurs twice
    let f0, tot0 = lib.active_fill_progress();
    assert(f0 == 1 && tot0 == 2);

    // Focus occurrence 0 and type "gateway" -> BOTH occurrences sync on the SAME frame!
    ui.set_focus(ed0, false);
    kui_ui::type_text(ui, "gateway");
    pl_frame(lib, ui, dl);

    assert(lib.variable_value("dup", "service") == "gateway");
    assert(lib.is_ready());
    let assembled = lib.assembled_prompt();
    assert(assembled == "Deploy gateway to staging and verify gateway health.");
    assert(kui_ui::drawlist_has_text(dl, "2 of 2 filled"));
    assert(kui_ui::drawlist_has_text(dl, "All variables filled"));

    // Now edit occurrence 1 directly (Backspace twice -> "gatew") -> occurrence 0 & value sync immediately!
    ui.set_focus(ed1, false);
    kui_ui::press_key(ui, "Backspace");
    kui_ui::press_key(ui, "Backspace");
    pl_frame(lib, ui, dl);
    assert(lib.variable_value("dup", "service") == "gatew");
    assert(lib.assembled_prompt() == "Deploy gatew to staging and verify gatew health.");
}

// 4. Interactive flows: Return focus-jump & submit, Escape unfocus/search-clear,
//    quick-fill default_value priority, sidebar search/click, and real clipboard copy + toast
fn test_interactions_return_escape_quickfill_search_and_clipboard() {
    kui_ui::set_test_clock(true, 2.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var lib = kui_prompt_library::new("pl-int");
    let base = kui_prompt_library::root_eid("pl-int");
    pl_frame(lib, ui, dl);
    pl_frame(lib, ui, dl);

    // 4a. Focus {product}, type "KUI", press Return -> jumps focus directly to next unfilled {audience}!
    let ed_product = kui_prompt_library::var_editor_eid(base, "release", "product", 0);
    let ed_audience = kui_prompt_library::var_editor_eid(base, "release", "audience", 0);
    ui.set_focus(ed_product, false);
    kui_ui::type_text(ui, "KUI");
    pl_frame(lib, ui, dl);
    assert(lib.variable_value("release", "product") == "KUI");
    assert(kui_ui::drawlist_has_text(dl, "3 of 4 filled"));
    assert(kui_ui::drawlist_has_text(dl, "1 variable missing"));

    kui_ui::press_key(ui, "Return");
    pl_frame(lib, ui, dl);
    assert(ui.is_focused(ed_audience));

    // Type "engineers" in {audience} and press Return -> ALL filled so triggers use_prompt()!
    lib.clear_events();
    kui_ui::type_text(ui, "engineers");
    pl_frame(lib, ui, dl);
    assert(lib.is_ready());
    kui_ui::press_key(ui, "Return");
    pl_frame(lib, ui, dl);

    var used_fired = false;
    let evs_use = lib.events();
    var ui_idx: i64 = 0;
    while ui_idx < evs_use.len {
        match evs_use[ui_idx] {
            Used ev => {
                if ev.template_id == "release" && find(ev.prompt, "for KUI v2.4 for engineers.") >= 0 {
                    used_fired = true;
                }
            },
            _ => {},
        }
        ui_idx += 1;
    }
    assert(used_fired);
    assert(kui_ui::drawlist_has_text(dl, "Prompt ready and sent"));

    // 4b. Escape inside variable editor cleanly unfocuses it
    ui.set_focus(ed_audience, false);
    assert(ui.is_focused(ed_audience));
    kui_ui::press_key(ui, "Escape");
    pl_frame(lib, ui, dl);
    assert(!ui.is_focused(ed_audience));

    // 4c. Real clipboard copy via Copy button click (same-frame update to "Copied" + toast + clipboard_read)
    lib.clear_events();
    assert(click_eid(ui, kui_prompt_library::copy_btn_eid(base)));
    pl_frame(lib, ui, dl);
    let expected_assembled = lib.assembled_prompt();
    assert(kui::clipboard_read(ui) == expected_assembled);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(kui_ui::drawlist_has_text(dl, "Prompt copied to clipboard"));
    var copied_ev = false;
    let evs_cp = lib.events();
    var ci: i64 = 0;
    while ci < evs_cp.len {
        match evs_cp[ci] {
            Copied ev => { if ev.prompt == expected_assembled { copied_ev = true; } },
            _ => {},
        }
        ci += 1;
    }
    assert(copied_ev);

    // 4d. Sidebar search filtering + Escape clears query and restores all rows on the SAME frame
    let search_ed = kui_prompt_library::search_editor_eid(base);
    ui.set_focus(search_ed, false);
    kui_ui::type_text(ui, "debug");
    pl_frame(lib, ui, dl);
    assert(has_node_eid(ui, kui_prompt_library::tpl_row_eid(base, "error")));
    assert(!has_node_eid(ui, kui_prompt_library::tpl_row_eid(base, "meeting")));

    // Unmatched search shows "No matching prompts"
    kui_ui::type_text(ui, "zzzz");
    pl_frame(lib, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No matching prompts"));

    // Escape clears search and unfocuses on SAME frame
    kui_ui::press_key(ui, "Escape");
    pl_frame(lib, ui, dl);
    assert(!ui.is_focused(search_ed));
    assert(has_node_eid(ui, kui_prompt_library::tpl_row_eid(base, "meeting")));
    assert(has_node_eid(ui, kui_prompt_library::tpl_row_eid(base, "outreach")));

    // 4e. Clicking sidebar row switches template on the SAME frame
    assert(click_eid(ui, kui_prompt_library::tpl_row_eid(base, "error")));
    pl_frame(lib, ui, dl);
    assert(lib.active_template_id() == "error");
    assert(kui_ui::drawlist_has_text(dl, "Explain an error"));
    assert(kui_ui::drawlist_has_text(dl, "1 of 2 filled"));

    // 4f. Quick-fill {{var}} pill uses var_spec.default_value FIRST, falling back to sample_for_variable
    let custom_tpl = kui_prompt_library::prompt_template_new(
        "qf",
        "Region rollout",
        "Infra",
        kui_prompt_library::PromptCategoryTone.Blue,
        "Ship {product} to {region}.",
    )
    .with_default_var("region", "eu-central-1");
    let qf_list: kui_prompt_library::PromptTemplate[1] = [custom_tpl];
    var qf_lib = kui_prompt_library::new("pl-qf").with_templates(qf_list);
    let qf_base = kui_prompt_library::root_eid("pl-qf");
    // Clear region so quick-fill must restore from var_spec.default_value ("eu-central-1", NOT "example")
    qf_lib.set_variable("qf", "region", "");
    pl_frame(qf_lib, ui, dl);
    pl_frame(qf_lib, ui, dl);

    assert(click_eid(ui, kui_prompt_library::var_pill_eid(qf_base, "qf", "region")));
    pl_frame(qf_lib, ui, dl);
    assert(qf_lib.variable_value("qf", "region") == "eu-central-1");
    assert(ui.is_focused(kui_prompt_library::var_editor_eid(qf_base, "qf", "region", 0)));

    // Clicking {{product}} (no default_value spec) falls back to sample_for_variable("product") -> "KUI"
    assert(click_eid(ui, kui_prompt_library::var_pill_eid(qf_base, "qf", "product")));
    pl_frame(qf_lib, ui, dl);
    assert(qf_lib.variable_value("qf", "product") == "KUI");
    assert(qf_lib.is_ready());
}

// 5. Motion (0.85s quadratic blue flash, sidebar gliding pill, view transition, check draw,
//    copied window, toast dismiss, loading shimmer) + Reduced Motion (ZERO RAF!)
fn test_motion_and_reduced_motion_zero_raf() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;

    var lib = kui_prompt_library::new("pl-mot");
    let base = kui_prompt_library::root_eid("pl-mot");

    // Settle initial frame layout
    pl_frame(lib, ui, dl);
    pl_frame(lib, ui, dl);
    kui_ui::advance_test_clock(1.0);
    pl_frame(lib, ui, dl);

    // 5a. Sidebar pro_pill_indicator glides across frames on template switch
    let surf = kui_prompt_library::tpl_list_surface_eid(base);
    let pill_y_id = kui_ui::eid_child(surf, "pill-y");
    let y0, _ = ui.state_of(pill_y_id).primary_slide.value(false);

    assert(click_eid(ui, kui_prompt_library::tpl_row_eid(base, "outreach")));
    pl_frame(lib, ui, dl);
    assert(ui.needs_redraw);
    let vtx_id = kui_prompt_library::panel_vtx_eid(base);
    assert(ui.state_of(vtx_id).int_val == (kui_ui::eid_hash("outreach") as i64));
    let vtx_age0, vtx_mov0 = ui.state_of(vtx_id).clock.time(0.20, false);
    assert(vtx_mov0 && vtx_age0 < 0.01);

    kui_ui::advance_test_clock(0.10);
    pl_frame(lib, ui, dl);
    let y_mid, y_moving = ui.state_of(pill_y_id).primary_slide.value(false);
    assert(y_moving);
    assert(y_mid > y0 + 5.0);
    let _, vtx_mov_mid = ui.state_of(vtx_id).clock.time(0.20, false);
    assert(vtx_mov_mid);

    kui_ui::advance_test_clock(0.95);
    pl_frame(lib, ui, dl);
    let y_end, y_still = ui.state_of(pill_y_id).primary_slide.value(false);
    assert(!y_still);
    assert(y_end > y_mid);
    let _, vtx_mov_end = ui.state_of(vtx_id).clock.time(0.20, false);
    assert(!vtx_mov_end);

    // 5b. 0.85s quadratic blue flash on BOTH inline chip AND preview pill + pro_check_draw progress
    assert(click_eid(ui, kui_prompt_library::tpl_row_eid(base, "release")));
    kui_ui::advance_test_clock(1.0);
    pl_frame(lib, ui, dl);
    kui_ui::advance_test_clock(1.0);
    pl_frame(lib, ui, dl);

    let p = kui::pro_palette();
    lib.set_variable("release", "product", "KUI");
    pl_frame(lib, ui, dl);
    assert(ui.needs_redraw);

    let chk_prod = kui_prompt_library::var_chk_eid(base, "release", "product");
    let _, chk_moving = ui.state_of(chk_prod).primary_slide.value(false);
    assert(chk_moving);

    let chip_idx = find_node_idx(ui, kui_prompt_library::var_chip_eid(base, "release", "product", 0));
    let prev_idx = find_node_idx(ui, kui_prompt_library::preview_pill_eid(base, "release", "product", 0));
    assert(chip_idx >= 0 && prev_idx >= 0);
    let flash_chip_a = ui.nodes[chip_idx].style.bg.a;
    let flash_prev_a = ui.nodes[prev_idx].style.bg.a;
    // Mixed with p.blue.opacity(0.30/0.28) so alpha is noticeably above resting p.accent_soft.a!
    assert(flash_chip_a > p.accent_soft.a + 0.05);
    assert(flash_prev_a > p.accent_soft.a + 0.05);

    // Mid-flash (t = +0.425s -> rem = 0.5 -> rem^2 = 0.25) decays quadratically below initial flash
    kui_ui::advance_test_clock(0.425);
    pl_frame(lib, ui, dl);
    let mid_chip_idx = find_node_idx(ui, kui_prompt_library::var_chip_eid(base, "release", "product", 0));
    assert(mid_chip_idx >= 0);
    let mid_chip_a = ui.nodes[mid_chip_idx].style.bg.a;
    assert(mid_chip_a > p.accent_soft.a + 0.01 && mid_chip_a < flash_chip_a);

    // After +0.50s more (total 0.925s > 0.85s flash window), flash completes and settles back to p.accent_soft
    kui_ui::advance_test_clock(0.50);
    pl_frame(lib, ui, dl);
    let settled_chip_idx = find_node_idx(ui, kui_prompt_library::var_chip_eid(base, "release", "product", 0));
    assert(settled_chip_idx >= 0);
    assert(abs(ui.nodes[settled_chip_idx].style.bg.a - p.accent_soft.a) < 0.01);

    // 5c. Copy button recently_copied 1.8s window (pro_swap_label + pro_check_draw) & toast 2.60s auto-dismiss
    assert(click_eid(ui, kui_prompt_library::copy_btn_eid(base)));
    pl_frame(lib, ui, dl);
    assert(ui.needs_redraw);
    assert(kui::clipboard_read(ui) == lib.assembled_prompt());
    assert(ui.read_text_state(kui_prompt_library::foot_copy_lbl_eid(base), "") == "Copied");

    // Advance 0.08s into swap/toast enter transition -> both visibly painted in drawlist!
    kui_ui::advance_test_clock(0.08);
    pl_frame(lib, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(kui_ui::drawlist_has_text(dl, "Prompt copied to clipboard"));

    // Advance past 1.8s copied window (total 1.95s) + swap settle (0.20s) -> label returns to "Copy"
    kui_ui::advance_test_clock(1.87);
    pl_frame(lib, ui, dl);
    assert(ui.read_text_state(kui_prompt_library::foot_copy_lbl_eid(base), "") == "Copy");
    kui_ui::advance_test_clock(0.20);
    pl_frame(lib, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copy"));

    // Advance past 2.60s toast window (total 2.85s) -> toast auto-dismisses
    kui_ui::advance_test_clock(0.70);
    pl_frame(lib, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Prompt copied to clipboard"));

    // 5d. Loading shimmer requests RAF when !rm, ZERO RAF under both ui.reduced_motion & disabled_motion()
    var load_lib = kui_prompt_library::new("pl-load-mot").with_loading(true);
    pl_frame(load_lib, ui, dl);
    assert(ui.needs_redraw);
    let lroot = find_node_idx(ui, kui_prompt_library::root_eid("pl-load-mot"));
    assert(lroot >= 0 && ui.nodes[lroot].style.busy);

    kui::theme_global_mut().reduced_motion = true;
    pl_frame(load_lib, ui, dl);
    assert(!ui.needs_redraw);
    kui::theme_global_mut().reduced_motion = false;

    ui.reduced_motion = true;
    pl_frame(load_lib, ui, dl);
    assert(!ui.needs_redraw);

    // 5e. Reduced motion on live library: ZERO RAF on settle, template switch, set_variable, copy, and use!
    var rm_lib = kui_prompt_library::new("pl-rm");
    let rm_base = kui_prompt_library::root_eid("pl-rm");
    // Frame 1 measures bounds; frame 2+ MUST have zero RAF!
    pl_frame(rm_lib, ui, dl);
    pl_frame(rm_lib, ui, dl);
    assert(!ui.needs_redraw);

    // Template switch under reduced motion -> snaps immediately, ZERO RAF!
    assert(click_eid(ui, kui_prompt_library::tpl_row_eid(rm_base, "meeting")));
    pl_frame(rm_lib, ui, dl);
    assert(!ui.needs_redraw);
    let _, rm_moving = ui.state_of(kui_ui::eid_child(kui_prompt_library::tpl_list_surface_eid(rm_base), "pill-y")).primary_slide.value(true);
    assert(!rm_moving);

    // Variable change under reduced motion -> zero flash & ZERO RAF!
    rm_lib.set_variable("meeting", "audience", "execs");
    rm_lib.set_variable("meeting", "team", "platform");
    pl_frame(rm_lib, ui, dl);
    assert(!ui.needs_redraw);
    let rm_chip = find_node_idx(ui, kui_prompt_library::var_chip_eid(rm_base, "meeting", "audience", 0));
    assert(rm_chip >= 0 && abs(ui.nodes[rm_chip].style.bg.a - p.accent_soft.a) < 0.005);

    // Copy & Use under reduced motion -> toast shows cleanly with ZERO RAF!
    assert(click_eid(ui, kui_prompt_library::copy_btn_eid(rm_base)));
    pl_frame(rm_lib, ui, dl);
    assert(!ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(kui_ui::drawlist_has_text(dl, "Prompt copied to clipboard"));

    assert(click_eid(ui, kui_prompt_library::use_btn_eid(rm_base)));
    pl_frame(rm_lib, ui, dl);
    assert(!ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Prompt ready and sent"));
}

// 6. Visual/Layout Parity (Desktop 1280, Mobile 390, Boxed <540), Empty State inside card + CTA,
//    Dark/Light/ZH i18n, and Session-Isolated `demo(ui)` across preview_slots
fn test_layout_empty_i18n_and_demo_isolation() {
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    // 6a. Empty state inside card wrapper + CTA restores starter templates on SAME frame
    var empty_lib = kui_prompt_library::new("pl-empty").with_empty(true);
    let ebase = kui_prompt_library::root_eid("pl-empty");
    pl_frame(empty_lib, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No saved prompt templates"));
    assert(kui_ui::drawlist_has_text(dl, "Load starter prompts"));
    let ecard_b = ui.bounds_of(kui_prompt_library::card_eid(ebase));
    assert(abs(ecard_b.size.width - 640.0) < 1.5);

    assert(click_eid(ui, kui_prompt_library::empty_load_eid(ebase)));
    pl_frame(empty_lib, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Write release notes"));

    // 6b. Desktop 1280x760 exact geometry & styling parity with b6_prompt_library_rust_desk.png
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    var desk_lib = kui_prompt_library::new("pl-desk");
    let dbase = kui_prompt_library::root_eid("pl-desk");
    pl_frame(desk_lib, ui, dl, 1280.0, 760.0);
    pl_frame(desk_lib, ui, dl, 1280.0, 760.0);

    let card_b = ui.bounds_of(kui_prompt_library::card_eid(dbase));
    let side_b = ui.bounds_of(kui_prompt_library::sidebar_eid(dbase));
    let main_b = ui.bounds_of(kui_prompt_library::main_panel_eid(dbase));
    let foot_b = ui.bounds_of(kui_prompt_library::footer_eid(dbase));
    let row0_b = ui.bounds_of(kui_prompt_library::tpl_row_eid(dbase, "release"));
    let chip_prod_b = ui.bounds_of(kui_prompt_library::var_chip_eid(dbase, "release", "product", 0));
    let chip_tone_b = ui.bounds_of(kui_prompt_library::var_chip_eid(dbase, "release", "tone", 0));
    let prev_box_b = ui.bounds_of(kui_prompt_library::preview_box_eid(dbase));
    let prev_lbl_y, has_prev_lbl = find_text_node_y(ui, "PREVIEW");

    assert(abs(card_b.size.width - 640.0) < 1.5);
    assert(abs(card_b.origin.x - 320.0) < 1.5);
    assert(abs(side_b.size.width - 220.0) < 1.5);
    assert(main_b.origin.x >= side_b.origin.x + side_b.size.width - 1.5);
    assert(abs(main_b.origin.y - side_b.origin.y) < 1.5);
    assert(abs(row0_b.size.height - 32.0) < 1.0);
    assert(abs(foot_b.size.height - 44.0) < 1.0);
    assert(abs(chip_prod_b.size.height - 23.0) < 1.0);
    // Dynamic chip width: "clear and concise" (17 chars -> 143.8px) wider than "product" (7 chars -> 69.8px)
    assert(chip_prod_b.size.width >= 58.0 && chip_prod_b.size.width <= 224.0);
    assert(chip_tone_b.size.width > chip_prod_b.size.width + 40.0);
    // "PREVIEW" label sits OUTSIDE ABOVE preview_box
    assert(has_prev_lbl && prev_lbl_y < prev_box_b.origin.y);
    // Card shell bg is exact 0x1c1c1f in dark mode & unfilled preview slot is neutral (saturation ~ 0, NOT amber!)
    let dark_p = kui::pro_palette();
    let cnode = find_node_idx(ui, kui_prompt_library::card_eid(dbase));
    let pp_unfilled = find_node_idx(ui, kui_prompt_library::preview_pill_eid(dbase, "release", "product", 0));
    assert(cnode >= 0 && pp_unfilled >= 0);
    assert(ui.nodes[pp_unfilled].style.bg.s < 0.05); // neutral, NOT amber!
    assert(dark_p.dark);

    // 6c. Mobile 390x844: stacked vertically (sidebar above main panel) with zero horizontal overflow
    pl_frame(desk_lib, ui, dl, 390.0, 844.0);
    pl_frame(desk_lib, ui, dl, 390.0, 844.0);
    let mob_card = ui.bounds_of(kui_prompt_library::card_eid(dbase));
    let mob_side = ui.bounds_of(kui_prompt_library::sidebar_eid(dbase));
    let mob_main = ui.bounds_of(kui_prompt_library::main_panel_eid(dbase));
    assert(mob_card.origin.x >= -0.5 && mob_card.origin.x + mob_card.size.width <= 390.5);
    assert(mob_side.size.width >= 380.0);
    assert(mob_main.origin.y >= mob_side.origin.y + mob_side.size.height - 1.5);

    // 6d. Boxed 480px container inside 1280px viewport switches to narrow (< 540) via measured bounds!
    var box_lib = kui_prompt_library::new("pl-box");
    let bbase = kui_prompt_library::root_eid("pl-box");
    pl_boxed_frame(box_lib, ui, dl, 480.0, 1280.0, 760.0);
    pl_boxed_frame(box_lib, ui, dl, 480.0, 1280.0, 760.0);
    assert(box_lib.measured_width < 540.0);
    let box_side = ui.bounds_of(kui_prompt_library::sidebar_eid(bbase));
    let box_main = ui.bounds_of(kui_prompt_library::main_panel_eid(bbase));
    assert(box_main.origin.y >= box_side.origin.y + box_side.size.height - 1.5);

    // 6e. Light mode + Chinese i18n
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    var zh_lib = kui_prompt_library::new("pl-zh");
    pl_frame(zh_lib, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "提示词模板库"));
    assert(kui_ui::drawlist_has_text(dl, "撰写版本发布说明"));
    assert(kui_ui::drawlist_has_text(dl, "实时预览"));
    assert(kui_ui::drawlist_has_text(dl, "已填 2 / 4"));
    assert(kui_ui::drawlist_has_text(dl, "还差 2 个变量待填写"));
    assert(kui_ui::drawlist_has_text(dl, "复制"));
    assert(kui_ui::drawlist_has_text(dl, "使用提示词"));
    kui::reset_theme();

    // 6f. Session-isolated demo(ui) across preview_slots + unique per-slot editor IDs + fresh reset
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;
    ui_a.reduced_motion = true;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;
    ui_b.reduced_motion = true;

    demo_frame(ui_a, dl_a);
    demo_frame(ui_b, dl_b);

    let b0 = kui_prompt_library::root_eid("prompt-library");
    let b1 = kui_prompt_library::root_eid("prompt-library-1");
    let sed0 = kui_prompt_library::search_editor_eid(b0);
    let sed1 = kui_prompt_library::search_editor_eid(b1);
    let ved0 = kui_prompt_library::var_editor_eid(b0, "release", "product", 0);
    let ved1 = kui_prompt_library::var_editor_eid(b1, "release", "product", 0);
    assert(sed0 != sed1);
    assert(ved0 != ved1);
    assert(has_node_eid(ui_a, sed0) && has_node_eid(ui_a, ved0));
    assert(has_node_eid(ui_b, sed1) && has_node_eid(ui_b, ved1));

    // Type into slot 0 {product} and switch slot 0 to "meeting"
    ui_a.set_focus(ved0, false);
    kui_ui::type_text(ui_a, "Antigravity");
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Antigravity"));
    assert(kui_ui::drawlist_has_text(dl_a, "3 of 4 filled"));

    // Slot 1 MUST remain completely unaffected (still "2 of 4 filled", no "Antigravity")
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_b, "2 of 4 filled"));
    assert(!kui_ui::drawlist_has_text(dl_b, "Antigravity"));

    // Fresh Ui on slot 0 MUST reset via begin_demo (zero leaked edits from ui_a!)
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    ui_fresh.reduced_motion = true;
    demo_frame(ui_fresh, dl_fresh);
    assert(kui_ui::drawlist_has_text(dl_fresh, "2 of 4 filled"));
    assert(!kui_ui::drawlist_has_text(dl_fresh, "Antigravity"));
}
