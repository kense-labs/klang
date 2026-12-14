// Authoritative KUI Component Registry Module (ALL 397 catalog items).
// Preview = Source: StoryHost, CLI, Web/WASM, and tests all import this exact tree.

namespace kui;

import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.sizing;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;
import components.app_shell_flat;
import components.button.style;
import components.button.button;
import components.action_button;
import components.split_button;
import components.button_group;
import components.floating_button_group;
import components.expanding_button_group;
import components.copy_button;
import components.action_swap;
import components.icon_morph;
import components.confirm_morph;
import components.theme_switch;
import components.hold_to_confirm;
import components.swipe_actions;
import components.reactions;
import components.dropdown_menu;
import components.context_menu;
import components.user_menu;
import components.input;
import components.textarea;
import components.password_field;
import components.password_strength;
import components.search_field;
import components.expanding_search;
import components.inline_edit;
import components.dialog;
import components.popover;
import components.tabs;
import components.combobox;
import components.select;
import components.switch;
import components.resizable_panels;
import components.empty_state;
import components.checkbox;
import components.multi_select;
import components.number_field;
import components.tag_input;
import components.radio_group;
import components.segmented_control;
import components.slider;
import components.chip_group;
import components.mention_input;
import components.emoji_picker;
import components.color_picker;
import components.shortcut_recorder;
import components.calendar;
import components.date_picker;
import components.time_picker;
import components.date_range_picker;
import components.phone_input;
import components.rich_text_editor;
import components.file_dropzone;
import components.avatar_upload;
import components.chat_thread;
import components.starter_prompts;
import components.ai_translate;
import components.agent_timeline;
import components.context_window;
import components.agent_status;
import components.tool_call;
import components.agent_plan;
import components.reasoning_block;
import components.source_cards;
import components.generation_stats;
import components.comment_thread;
import components.code_suggestion;
import components.model_card;
import components.provider_keys;
import components.connector_setup;
import components.ai_command;
import components.share_access;
import components.team_switcher;
import components.tooltip;
import components.scroll_area;
import components.drawer;
import components.accordion;
import components.breadcrumb;
import components.tree_view;
import components.confirm_popover;
import components.pagination;
import components.filter_toolbar;
import components.sortable_data_table;
import components.reorderable_list;
import components.expandable_card;
import components.hover_card;
import components.expandable_text;
import components.toc_progress;
import components.code_block;
import components.json_viewer;
import components.data_grid;
import components.lightbox_gallery;
import components.alert;
import components.toast;
import components.progress;
import components.skeleton;
import components.badge;
import components.card;
import components.avatar;
import components.usage_meter;
import components.onboarding_checklist;
import components.stepper;
import components.avatar_group;
import components.timeline;
import components.metric_card;
import components.sparkline;
import components.bar_chart;
import components.activity_heatmap;
import components.line_chart;
import components.donut_chart;
import components.rating;
import components.billing_toggle;
import components.toggle_group;
import components.radio_cards;
import components.money_input;
import components.countdown;
import components.elastic_slider;
import components.range_histogram_slider;
import components.announcement_bar;
import components.cookie_consent;
import components.ruler_slider;
import components.signature_pad;
import components.scrub_input;
import components.morph_select;
import components.undo_toast;
import components.tree_table;
import components.mega_menu_morph;
import components.glass_segmented;
import components.glass_menu;
import components.presence_stack;
import components.tldr_toggle;
import components.smart_form_fill;
import components.enrich_column;
import components.ticket_router;
import components.reply_draft;
import components.ask_your_data;
import components.pii_redaction;
import components.booking_pill;
import components.date_reel;
import components.time_dial;
import components.gauge;
import components.animated_counter;
import components.waffle_chart;
import components.slope_chart;
import components.radar_chart;
import components.split_bar;
import components.race_bar_chart;
import components.funnel_chart;
import components.streamgraph;
import components.treemap;
import components.brush_chart;
import components.ridgeline;
import components.realtime_stream;
import components.sunburst;
import components.sankey_flow;
import components.metric_ticker;
import components.activity_rings;
import components.model_training;
import components.multi_region_failover;
import components.data_flow;
import components.payment_flow;
import components.dns_resolution;
import components.vector_search;
import components.branch_graph;
import components.text_reveal;
import components.in_view_title;
import components.text_morph;
import components.text_shimmer;
import components.slot_text;
import components.keycap_keyboard;
import components.typewriter_terminal;
import components.dot_grid;
import components.image_compare;
import components.carousel;
import components.card_stack;
import components.toast_stack;
import components.bottom_sheet;
import components.sheet_stack;
import components.product_gallery;
import components.photo_grid;
import components.cover_flow;
import components.orbit_logos;
import components.voice_orb;
import components.now_playing;
import components.voice_recorder;
import components.dictation_button;
import components.speech_player;
import components.stretch_refresh;
import components.morph_loader;
import components.skeleton_morph;
import components.charge_session;
import components.ticket_tear;
import components.ai_spark;
import components.provider_status;
import components.ghost_text;
import components.response_feedback;
import components.agent_loop;
import components.reasoning_tree;
import components.image_generation;
import components.speculative_decoding;
import components.image_reveal;
import components.prompt_cache;
import components.meeting_summary;
import components.ai_workflow;
import components.training_run;
import components.mixture_of_experts;
import components.agent_handoff;
import components.llm_cost_calculator;
import components.agent_cursor;
import components.link_unfurl;
import components.tone_tuner;
import components.ai_mascot;
import components.install_snippet;
import components.upgrade_prompt;
import components.referral_card;
import components.trial_banner;
import components.live_visitors;
import components.social_proof_toast;
import components.theme_switch_eclipse;
import components.theme_switch_split;
import components.theme_switch_rise;
import components.share_sheet;
import components.morph_nav;
import components.dock;
import components.liquid_tab_bar;
import components.orbit_menu;
import components.glass_card;
import components.glass_tabbar;
import components.action_morph;
import components.wallet_stack;
import components.control_center;
import components.card_to_article;
import components.holo_card;
import components.gradient_floor;
import components.agent_activity;
import components.agents;
import components.inbox;
import components.agent_inbox_board;
import components.agent_memory;
import components.agent_orchestration;
import components.agent_permissions;
import components.agent_run_detail;
import components.agent_schedules;
import components.agent_skills;
import components.agent_tasks;
import components.agent_thread;
import components.agent_tool_calls;
import components.agent_usage;
import components.assistant_home;
import components.assistant_overview;
import components.agent_chat;
import components.agent_chat_rail;
import components.agent_chat_progress;
import components.agent_run;
import components.ai_chat_revenue;
import components.ai_chat_spend;
import components.onboarding;
import components.onboarding_website;
import components.onboarding_brand;
import components.onboarding_tone;
import components.onboarding_ready;
import components.settings_general;
import components.settings_profile;
import components.settings_preferences;
import components.settings_models;
import components.settings_members;
import components.settings_subscription;
import components.settings_notifications;
import components.settings_privacy;
import components.settings_security;
import components.analytics;
import components.crm;
import components.evals;
import components.files;
import components.folder;
import components.integrations;
import components.kanban;
import components.workflow_builder;
import components.step_console;
import components.log_stream;
import components.packet_dissector;
import components.brand_regions;
import components.prompt_explorer;
import components.blur_crossfade;
import components.gradient_text;
import components.tilt_card;
import components.glass_folder;
import components.glow_keyboard;
import components.inspect_agent_card;
import components.inspect_composer;
import components.integration_flow;
import components.model_menu;
import components.outreach_branches;
import components.progress_pill;
import components.project_flow;
import components.voice_capture;
import components.world_map;
import components.agent_gallery;
import components.app_directory;
import components.client_context;
import components.invoice_credit;
import components.kpi_board;
import components.live_session;
import components.metrics_dashboard;
import components.mission_control;
import components.mission_timeline;
import components.pricing_plans;
import components.revenue_chat;
import components.run_inspector;
import components.task_board;
import components.ai_answer;
import components.chat_composer;
import components.cited_answer;
import components.model_picker;
import components.thinking_state;
import components.writing_assistant;
import components.command_menu;
import components.integration_picker;
import components.billing_schedule;
import components.integration_settings;
import components.prompt_library;
import components.stepper_form;
import components.dropzone;
import components.breakdown_chart;
import components.compact_breakdown;
import components.experiment_card;
import components.kpi_chart;
import components.metering_chart;
import components.model_usage;
import components.trend_chart;
import components.data_table;
import components.project_card;
import components.stat_card;
import components.setup_guide;
import components.toaster;
import components.comments_panel;
import components.agent_checkpoints;
import components.agent_crew;
import components.agent_cursors;
import components.agent_findings;
import components.agent_fleet;
import components.agent_graph;
import components.agent_inbox;
import components.agent_lanes;
import components.agent_ledger;
import components.agent_metro_map;
import components.agent_monitor;
import components.agent_overlap_map;
import components.agent_queue;
import components.agent_recap;
import components.agent_router;
import components.agent_sequence;
import components.agent_state_machine;
import components.agent_steering;
import components.agent_timing;
import components.agent_trail;
import components.agent_tree;
import components.agent_workbench;
import components.approval_card;
import components.approval_gates;
import components.autonomy_dial;
import components.away_summary;
import components.collaboration_stream;
import components.commit_trail;
import components.conflict_radar;
import components.context_compaction;
import components.context_map;
import components.cost_waterfall;
import components.decision_card;
import components.decision_tree;
import components.delegate_board;
import components.diff_timeline;
import components.fallback_chain;
import components.fan_out_grid;
import components.flow_builder;
import components.handoff_swimlanes;
import components.inline_diff;
import components.judge_bracket;
import components.memory_graph;
import components.memory_panel;
import components.model_router;
import components.parallel_attempts;
import components.permission_request;
import components.plan_vs_actual;
import components.rate_limit_planner;
import components.reasoning_summary;
import components.repo_map;
import components.response_stream;
import components.review_center;
import components.root_cause_tree;
import components.run_controls;
import components.running_now;
import components.scheduled_runs;
import components.tool_access_map;
import components.trace_waterfall;
import components.voice_session;

// Render the live interactive demo for any of the 397 KUI catalog IDs.
fn render_component_demo(id: const u8[:], ui: kui_ui::Ui&) -> kui_ui::El, bool {
    if id == "kui-foundation" {
        let c = theme_global().tokens.colors;
        return kui_ui::div(ui).flex_col().gap(10.0).p(16.0).rounded(surface_radius()).bg(c.surface).border_1().border_color(c.border)
            .child(kui_ui::text_el(ui, "KUI Foundation Tokens").text_size(16.0).font_semibold().text_color(c.foreground))
            .child(kui_ui::text_el(ui, "Pure black/white chrome, 8px surface radius, 9999px capsule radius, 6 accent presets + WCAG contrast.").text_size(13.0).text_color(c.text_secondary)), true;
    }
    if id == "button" {
        return button_demo(ui), true;
    }
    if id == "app-shell" || id == "app-shell-flat" {
        return app_shell_demo(ui, id == "app-shell-flat"), true;
    }
    if id == "action-button" { return kui_action_button::demo(ui), true; }
    if id == "split-button" { return kui_split_button::demo(ui), true; }
    if id == "button-group" { return kui_button_group::demo(ui), true; }
    if id == "floating-button-group" { return kui_floating_button_group::demo(ui), true; }
    if id == "expanding-button-group" { return kui_expanding_button_group::demo(ui), true; }
    if id == "copy-button" { return kui_copy_button::demo(ui), true; }
    if id == "action-swap" { return kui_action_swap::demo(ui), true; }
    if id == "icon-morph" { return kui_icon_morph::demo(ui), true; }
    if id == "confirm-morph" { return kui_confirm_morph::demo(ui), true; }
    if id == "theme-switch" { return kui_theme_switch::demo(ui), true; }
    if id == "hold-to-confirm" { return kui_hold_to_confirm::demo(ui), true; }
    if id == "swipe-actions" { return kui_swipe_actions::demo(ui), true; }
    if id == "reactions" { return kui_reactions::demo(ui), true; }
    if id == "dropdown-menu" { return kui_dropdown_menu::demo(ui), true; }
    if id == "context-menu" { return kui_context_menu::demo(ui), true; }
    if id == "user-menu" { return kui_user_menu::demo(ui), true; }
    if id == "input" { return kui_input::demo(ui), true; }
    if id == "textarea" { return kui_textarea::demo(ui), true; }
    if id == "password-field" { return kui_password_field::demo(ui), true; }
    if id == "password-strength" { return kui_password_strength::demo(ui), true; }
    if id == "search-field" { return kui_search_field::demo(ui), true; }
    if id == "expanding-search" { return kui_expanding_search::demo(ui), true; }
    if id == "inline-edit" { return kui_inline_edit::demo(ui), true; }
    if id == "dialog" { return kui_dialog::demo(ui), true; }
    if id == "popover" { return kui_popover::demo(ui), true; }
    if id == "tabs" { return kui_tabs::demo(ui), true; }
    if id == "combobox" { return kui_combobox::demo(ui), true; }
    if id == "select" { return kui_select::demo(ui), true; }
    if id == "switch" { return kui_switch::demo(ui), true; }
    if id == "resizable-panels" { return kui_resizable_panels::demo(ui), true; }
    if id == "empty-state" { return kui_empty_state::demo(ui), true; }
    if id == "checkbox" { return kui_checkbox::demo(ui), true; }
    if id == "multi-select" { return kui_multi_select::demo(ui), true; }
    if id == "number-field" { return kui_number_field::demo(ui), true; }
    if id == "tag-input" { return kui_tag_input::demo(ui), true; }
    if id == "radio-group" { return kui_radio_group::demo(ui), true; }
    if id == "segmented-control" { return kui_segmented_control::demo(ui), true; }
    if id == "slider" { return kui_slider::demo(ui), true; }
    if id == "chip-group" { return kui_chip_group::demo(ui), true; }
    if id == "mention-input" { return kui_mention_input::demo(ui), true; }
    if id == "emoji-picker" { return kui_emoji_picker::demo(ui), true; }
    if id == "color-picker" { return kui_color_picker::demo(ui), true; }
    if id == "shortcut-recorder" { return kui_shortcut_recorder::demo(ui), true; }
    if id == "calendar" { return kui_calendar::demo(ui), true; }
    if id == "date-picker" { return kui_date_picker::demo(ui), true; }
    if id == "time-picker" { return kui_time_picker::demo(ui), true; }
    if id == "date-range-picker" { return kui_date_range_picker::demo(ui), true; }
    if id == "phone-input" { return kui_phone_input::demo(ui), true; }
    if id == "rich-text-editor" { return kui_rich_text_editor::demo(ui), true; }
    if id == "file-dropzone" { return kui_file_dropzone::demo(ui), true; }
    if id == "avatar-upload" { return kui_avatar_upload::demo(ui), true; }
    if id == "chat-thread" { return kui_chat_thread::demo(ui), true; }
    if id == "starter-prompts" { return kui_starter_prompts::demo(ui), true; }
    if id == "ai-translate" { return kui_ai_translate::demo(ui), true; }
    if id == "agent-timeline" { return kui_agent_timeline::demo(ui), true; }
    if id == "context-window" { return kui_context_window::demo(ui), true; }
    if id == "agent-status" { return kui_agent_status::demo(ui), true; }
    if id == "tool-call" { return kui_tool_call::demo(ui), true; }
    if id == "agent-plan" { return kui_agent_plan::demo(ui), true; }
    if id == "reasoning-block" { return kui_reasoning_block::demo(ui), true; }
    if id == "source-cards" { return kui_source_cards::demo(ui), true; }
    if id == "generation-stats" { return kui_generation_stats::demo(ui), true; }
    if id == "comment-thread" { return kui_comment_thread::demo(ui), true; }
    if id == "code-suggestion" { return kui_code_suggestion::demo(ui), true; }
    if id == "model-card" { return kui_model_card::demo(ui), true; }
    if id == "provider-keys" { return kui_provider_keys::demo(ui), true; }
    if id == "connector-setup" { return kui_connector_setup::demo(ui), true; }
    if id == "ai-command" { return kui_ai_command::demo(ui), true; }
    if id == "share-access" { return kui_share_access::demo(ui), true; }
    if id == "team-switcher" { return kui_team_switcher::demo(ui), true; }
    if id == "tooltip" { return kui_tooltip::demo(ui), true; }
    if id == "scroll-area" { return kui_scroll_area::demo(ui), true; }
    if id == "drawer" { return kui_drawer::demo(ui), true; }
    if id == "accordion" { return kui_accordion::demo(ui), true; }
    if id == "breadcrumb" { return kui_breadcrumb::demo(ui), true; }
    if id == "tree-view" { return kui_tree_view::demo(ui), true; }
    if id == "confirm-popover" { return kui_confirm_popover::demo(ui), true; }
    if id == "pagination" { return kui_pagination::demo(ui), true; }
    if id == "filter-toolbar" { return kui_filter_toolbar::demo(ui), true; }
    if id == "sortable-data-table" { return kui_sortable_data_table::demo(ui), true; }
    if id == "reorderable-list" { return kui_reorderable_list::demo(ui), true; }
    if id == "expandable-card" { return kui_expandable_card::demo(ui), true; }
    if id == "hover-card" { return kui_hover_card::demo(ui), true; }
    if id == "expandable-text" { return kui_expandable_text::demo(ui), true; }
    if id == "toc-progress" { return kui_toc_progress::demo(ui), true; }
    if id == "code-block" { return kui_code_block::demo(ui), true; }
    if id == "json-viewer" { return kui_json_viewer::demo(ui), true; }
    if id == "data-grid" { return kui_data_grid::demo(ui), true; }
    if id == "lightbox-gallery" { return kui_lightbox_gallery::demo(ui), true; }
    if id == "alert" { return kui_alert::demo(ui), true; }
    if id == "toast" { return kui_toast::demo(ui), true; }
    if id == "progress" { return kui_progress::demo(ui), true; }
    if id == "skeleton" { return kui_skeleton::demo(ui), true; }
    if id == "badge" { return kui_badge::demo(ui), true; }
    if id == "card" { return kui_card::demo(ui), true; }
    if id == "avatar" { return kui_avatar::demo(ui), true; }
    if id == "usage-meter" { return kui_usage_meter::demo(ui), true; }
    if id == "onboarding-checklist" { return kui_onboarding_checklist::demo(ui), true; }
    if id == "stepper" { return kui_stepper::demo(ui), true; }
    if id == "avatar-group" { return kui_avatar_group::demo(ui), true; }
    if id == "timeline" { return kui_timeline::demo(ui), true; }
    if id == "metric-card" { return kui_metric_card::demo(ui), true; }
    if id == "sparkline" { return kui_sparkline::demo(ui), true; }
    if id == "bar-chart" { return kui_bar_chart::demo(ui), true; }
    if id == "activity-heatmap" { return kui_activity_heatmap::demo(ui), true; }
    if id == "line-chart" { return kui_line_chart::demo(ui), true; }
    if id == "donut-chart" { return kui_donut_chart::demo(ui), true; }
    if id == "rating" { return kui_rating::demo(ui), true; }
    if id == "billing-toggle" { return kui_billing_toggle::demo(ui), true; }
    if id == "toggle-group" { return kui_toggle_group::demo(ui), true; }
    if id == "radio-cards" { return kui_radio_cards::demo(ui), true; }
    if id == "money-input" { return kui_money_input::demo(ui), true; }
    if id == "countdown" { return kui_countdown::demo(ui), true; }
    if id == "elastic-slider" { return kui_elastic_slider::demo(ui), true; }
    if id == "range-histogram-slider" { return kui_range_histogram_slider::demo(ui), true; }
    if id == "announcement-bar" { return kui_announcement_bar::demo(ui), true; }
    if id == "cookie-consent" { return kui_cookie_consent::demo(ui), true; }
    if id == "ruler-slider" { return kui_ruler_slider::demo(ui), true; }
    if id == "signature-pad" { return kui_signature_pad::demo(ui), true; }
    if id == "scrub-input" { return kui_scrub_input::demo(ui), true; }
    if id == "morph-select" { return kui_morph_select::demo(ui), true; }
    if id == "undo-toast" { return kui_undo_toast::demo(ui), true; }
    if id == "tree-table" { return kui_tree_table::demo(ui), true; }
    if id == "mega-menu-morph" { return kui_mega_menu_morph::demo(ui), true; }
    if id == "glass-segmented" { return kui_glass_segmented::demo(ui), true; }
    if id == "glass-menu" { return kui_glass_menu::demo(ui), true; }
    if id == "presence-stack" { return kui_presence_stack::demo(ui), true; }
    if id == "tldr-toggle" { return kui_tldr_toggle::demo(ui), true; }
    if id == "smart-form-fill" { return kui_smart_form_fill::demo(ui), true; }
    if id == "enrich-column" { return kui_enrich_column::demo(ui), true; }
    if id == "ticket-router" { return kui_ticket_router::demo(ui), true; }
    if id == "reply-draft" { return kui_reply_draft::demo(ui), true; }
    if id == "ask-your-data" { return kui_ask_your_data::demo(ui), true; }
    if id == "pii-redaction" { return kui_pii_redaction::demo(ui), true; }
    if id == "booking-pill" { return kui_booking_pill::demo(ui), true; }
    if id == "date-reel" { return kui_date_reel::demo(ui), true; }
    if id == "time-dial" { return kui_time_dial::demo(ui), true; }
    if id == "gauge" { return kui_gauge::demo(ui), true; }
    if id == "animated-counter" { return kui_animated_counter::demo(ui), true; }
    if id == "waffle-chart" { return kui_waffle_chart::demo(ui), true; }
    if id == "slope-chart" { return kui_slope_chart::demo(ui), true; }
    if id == "radar-chart" { return kui_radar_chart::demo(ui), true; }
    if id == "split-bar" { return kui_split_bar::demo(ui), true; }
    if id == "race-bar-chart" { return kui_race_bar_chart::demo(ui), true; }
    if id == "funnel-chart" { return kui_funnel_chart::demo(ui), true; }
    if id == "streamgraph" { return kui_streamgraph::demo(ui), true; }
    if id == "treemap" { return kui_treemap::demo(ui), true; }
    if id == "brush-chart" { return kui_brush_chart::demo(ui), true; }
    if id == "ridgeline" { return kui_ridgeline::demo(ui), true; }
    if id == "realtime-stream" { return kui_realtime_stream::demo(ui), true; }
    if id == "sunburst" { return kui_sunburst::demo(ui), true; }
    if id == "sankey-flow" { return kui_sankey_flow::demo(ui), true; }
    if id == "metric-ticker" { return kui_metric_ticker::demo(ui), true; }
    if id == "activity-rings" { return kui_activity_rings::demo(ui), true; }
    if id == "model-training" { return kui_model_training::demo(ui), true; }
    if id == "multi-region-failover" { return kui_multi_region_failover::demo(ui), true; }
    if id == "data-flow" { return kui_data_flow::demo(ui), true; }
    if id == "payment-flow" { return kui_payment_flow::demo(ui), true; }
    if id == "dns-resolution" { return kui_dns_resolution::demo(ui), true; }
    if id == "vector-search" { return kui_vector_search::demo(ui), true; }
    if id == "branch-graph" { return kui_branch_graph::demo(ui), true; }
    if id == "text-reveal" { return kui_text_reveal::demo(ui), true; }
    if id == "in-view-title" { return kui_in_view_title::demo(ui), true; }
    if id == "text-morph" { return kui_text_morph::demo(ui), true; }
    if id == "text-shimmer" { return kui_text_shimmer::demo(ui), true; }
    if id == "slot-text" { return kui_slot_text::demo(ui), true; }
    if id == "keycap-keyboard" { return kui_keycap_keyboard::demo(ui), true; }
    if id == "typewriter-terminal" { return kui_typewriter_terminal::demo(ui), true; }
    if id == "dot-grid" { return kui_dot_grid::demo(ui), true; }
    if id == "image-compare" { return kui_image_compare::demo(ui), true; }
    if id == "carousel" { return kui_carousel::demo(ui), true; }
    if id == "card-stack" { return kui_card_stack::demo(ui), true; }
    if id == "toast-stack" { return kui_toast_stack::demo(ui), true; }
    if id == "bottom-sheet" { return kui_bottom_sheet::demo(ui), true; }
    if id == "sheet-stack" { return kui_sheet_stack::demo(ui), true; }
    if id == "product-gallery" { return kui_product_gallery::demo(ui), true; }
    if id == "photo-grid" { return kui_photo_grid::demo(ui), true; }
    if id == "cover-flow" { return kui_cover_flow::demo(ui), true; }
    if id == "orbit-logos" { return kui_orbit_logos::demo(ui), true; }
    if id == "voice-orb" { return kui_voice_orb::demo(ui), true; }
    if id == "now-playing" { return kui_now_playing::demo(ui), true; }
    if id == "voice-recorder" { return kui_voice_recorder::demo(ui), true; }
    if id == "dictation-button" { return kui_dictation_button::demo(ui), true; }
    if id == "speech-player" { return kui_speech_player::demo(ui), true; }
    if id == "stretch-refresh" { return kui_stretch_refresh::demo(ui), true; }
    if id == "morph-loader" { return kui_morph_loader::demo(ui), true; }
    if id == "skeleton-morph" { return kui_skeleton_morph::demo(ui), true; }
    if id == "charge-session" { return kui_charge_session::demo(ui), true; }
    if id == "ticket-tear" { return kui_ticket_tear::demo(ui), true; }
    if id == "ai-spark" { return kui_ai_spark::demo(ui), true; }
    if id == "provider-status" { return kui_provider_status::demo(ui), true; }
    if id == "ghost-text" { return kui_ghost_text::demo(ui), true; }
    if id == "response-feedback" { return kui_response_feedback::demo(ui), true; }
    if id == "agent-loop" { return kui_agent_loop::demo(ui), true; }
    if id == "reasoning-tree" { return kui_reasoning_tree::demo(ui), true; }
    if id == "image-generation" { return kui_image_generation::demo(ui), true; }
    if id == "speculative-decoding" { return kui_speculative_decoding::demo(ui), true; }
    if id == "image-reveal" { return kui_image_reveal::demo(ui), true; }
    if id == "prompt-cache" { return kui_prompt_cache::demo(ui), true; }
    if id == "meeting-summary" { return kui_meeting_summary::demo(ui), true; }
    if id == "ai-workflow" { return kui_ai_workflow::demo(ui), true; }
    if id == "training-run" { return kui_training_run::demo(ui), true; }
    if id == "mixture-of-experts" { return kui_mixture_of_experts::demo(ui), true; }
    if id == "agent-handoff" { return kui_agent_handoff::demo(ui), true; }
    if id == "llm-cost-calculator" { return kui_llm_cost_calculator::demo(ui), true; }
    if id == "agent-cursor" { return kui_agent_cursor::demo(ui), true; }
    if id == "link-unfurl" { return kui_link_unfurl::demo(ui), true; }
    if id == "tone-tuner" { return kui_tone_tuner::demo(ui), true; }
    if id == "ai-mascot" { return kui_ai_mascot::demo(ui), true; }
    if id == "install-snippet" { return kui_install_snippet::demo(ui), true; }
    if id == "upgrade-prompt" { return kui_upgrade_prompt::demo(ui), true; }
    if id == "referral-card" { return kui_referral_card::demo(ui), true; }
    if id == "trial-banner" { return kui_trial_banner::demo(ui), true; }
    if id == "live-visitors" { return kui_live_visitors::demo(ui), true; }
    if id == "social-proof-toast" { return kui_social_proof_toast::demo(ui), true; }
    if id == "theme-switch-eclipse" { return kui_theme_switch_eclipse::demo(ui), true; }
    if id == "theme-switch-split" { return kui_theme_switch_split::demo(ui), true; }
    if id == "theme-switch-rise" { return kui_theme_switch_rise::demo(ui), true; }
    if id == "share-sheet" { return kui_share_sheet::demo(ui), true; }
    if id == "morph-nav" { return kui_morph_nav::demo(ui), true; }
    if id == "dock" { return kui_dock::demo(ui), true; }
    if id == "liquid-tab-bar" { return kui_liquid_tab_bar::demo(ui), true; }
    if id == "orbit-menu" { return kui_orbit_menu::demo(ui), true; }
    if id == "glass-card" { return kui_glass_card::demo(ui), true; }
    if id == "glass-tabbar" { return kui_glass_tabbar::demo(ui), true; }
    if id == "action-morph" { return kui_action_morph::demo(ui), true; }
    if id == "wallet-stack" { return kui_wallet_stack::demo(ui), true; }
    if id == "control-center" { return kui_control_center::demo(ui), true; }
    if id == "card-to-article" { return kui_card_to_article::demo(ui), true; }
    if id == "holo-card" { return kui_holo_card::demo(ui), true; }
    if id == "gradient-floor" { return kui_gradient_floor::demo(ui), true; }
    if id == "agent-activity" { return kui_agent_activity::demo(ui), true; }
    if id == "agents" { return kui_agents::demo(ui), true; }
    if id == "inbox" { return kui_inbox::demo(ui), true; }
    if id == "agent-inbox-board" { return kui_agent_inbox_board::demo(ui), true; }
    if id == "agent-memory" { return kui_agent_memory::demo(ui), true; }
    if id == "agent-orchestration" { return kui_agent_orchestration::demo(ui), true; }
    if id == "agent-permissions" { return kui_agent_permissions::demo(ui), true; }
    if id == "agent-run-detail" { return kui_agent_run_detail::demo(ui), true; }
    if id == "agent-schedules" { return kui_agent_schedules::demo(ui), true; }
    if id == "agent-skills" { return kui_agent_skills::demo(ui), true; }
    if id == "agent-tasks" { return kui_agent_tasks::demo(ui), true; }
    if id == "agent-thread" { return kui_agent_thread::demo(ui), true; }
    if id == "agent-tool-calls" { return kui_agent_tool_calls::demo(ui), true; }
    if id == "agent-usage" { return kui_agent_usage::demo(ui), true; }
    if id == "assistant-home" { return kui_assistant_home::demo(ui), true; }
    if id == "assistant-overview" { return kui_assistant_overview::demo(ui), true; }
    if id == "agent-chat" { return kui_agent_chat::demo(ui), true; }
    if id == "agent-chat-rail" { return kui_agent_chat_rail::demo(ui), true; }
    if id == "agent-chat-progress" { return kui_agent_chat_progress::demo(ui), true; }
    if id == "agent-run" { return kui_agent_run::demo(ui), true; }
    if id == "ai-chat-revenue" { return kui_ai_chat_revenue::demo(ui), true; }
    if id == "ai-chat-spend" { return kui_ai_chat_spend::demo(ui), true; }
    if id == "onboarding" { return kui_onboarding::demo(ui), true; }
    if id == "onboarding-website" { return kui_onboarding_website::demo(ui), true; }
    if id == "onboarding-brand" { return kui_onboarding_brand::demo(ui), true; }
    if id == "onboarding-tone" { return kui_onboarding_tone::demo(ui), true; }
    if id == "onboarding-ready" { return kui_onboarding_ready::demo(ui), true; }
    if id == "settings-general" { return kui_settings_general::demo(ui), true; }
    if id == "settings-profile" { return kui_settings_profile::demo(ui), true; }
    if id == "settings-preferences" { return kui_settings_preferences::demo(ui), true; }
    if id == "settings-models" { return kui_settings_models::demo(ui), true; }
    if id == "settings-members" { return kui_settings_members::demo(ui), true; }
    if id == "settings-subscription" { return kui_settings_subscription::demo(ui), true; }
    if id == "settings-notifications" { return kui_settings_notifications::demo(ui), true; }
    if id == "settings-privacy" { return kui_settings_privacy::demo(ui), true; }
    if id == "settings-security" { return kui_settings_security::demo(ui), true; }
    if id == "analytics" { return kui_analytics::demo(ui), true; }
    if id == "crm" { return kui_crm::demo(ui), true; }
    if id == "evals" { return kui_evals::demo(ui), true; }
    if id == "files" { return kui_files::demo(ui), true; }
    if id == "folder" { return kui_folder::demo(ui), true; }
    if id == "integrations" { return kui_integrations::demo(ui), true; }
    if id == "kanban" { return kui_kanban::demo(ui), true; }
    if id == "workflow-builder" { return kui_workflow_builder::demo(ui), true; }
    if id == "step-console" { return kui_step_console::demo(ui), true; }
    if id == "log-stream" { return kui_log_stream::demo(ui), true; }
    if id == "packet-dissector" { return kui_packet_dissector::demo(ui), true; }
    if id == "brand-regions" { return kui_brand_regions::demo(ui), true; }
    if id == "prompt-explorer" { return kui_prompt_explorer::demo(ui), true; }
    if id == "blur-crossfade" { return kui_blur_crossfade::demo(ui), true; }
    if id == "gradient-text" { return kui_gradient_text::demo(ui), true; }
    if id == "tilt-card" { return kui_tilt_card::demo(ui), true; }
    if id == "glass-folder" { return kui_glass_folder::demo(ui), true; }
    if id == "glow-keyboard" { return kui_glow_keyboard::demo(ui), true; }
    if id == "inspect-agent-card" { return kui_inspect_agent_card::demo(ui), true; }
    if id == "inspect-composer" { return kui_inspect_composer::demo(ui), true; }
    if id == "integration-flow" { return kui_integration_flow::demo(ui), true; }
    if id == "model-menu" { return kui_model_menu::demo(ui), true; }
    if id == "outreach-branches" { return kui_outreach_branches::demo(ui), true; }
    if id == "progress-pill" { return kui_progress_pill::demo(ui), true; }
    if id == "project-flow" { return kui_project_flow::demo(ui), true; }
    if id == "voice-capture" { return kui_voice_capture::demo(ui), true; }
    if id == "world-map" { return kui_world_map::demo(ui), true; }
    if id == "agent-gallery" { return kui_agent_gallery::demo(ui), true; }
    if id == "app-directory" { return kui_app_directory::demo(ui), true; }
    if id == "client-context" { return kui_client_context::demo(ui), true; }
    if id == "invoice-credit" { return kui_invoice_credit::demo(ui), true; }
    if id == "kpi-board" { return kui_kpi_board::demo(ui), true; }
    if id == "live-session" { return kui_live_session::demo(ui), true; }
    if id == "metrics-dashboard" { return kui_metrics_dashboard::demo(ui), true; }
    if id == "mission-control" { return kui_mission_control::demo(ui), true; }
    if id == "mission-timeline" { return kui_mission_timeline::demo(ui), true; }
    if id == "pricing-plans" { return kui_pricing_plans::demo(ui), true; }
    if id == "revenue-chat" { return kui_revenue_chat::demo(ui), true; }
    if id == "run-inspector" { return kui_run_inspector::demo(ui), true; }
    if id == "task-board" { return kui_task_board::demo(ui), true; }
    if id == "ai-answer" { return kui_ai_answer::demo(ui), true; }
    if id == "chat-composer" { return kui_chat_composer::demo(ui), true; }
    if id == "cited-answer" { return kui_cited_answer::demo(ui), true; }
    if id == "model-picker" { return kui_model_picker::demo(ui), true; }
    if id == "thinking-state" { return kui_thinking_state::demo(ui), true; }
    if id == "writing-assistant" { return kui_writing_assistant::demo(ui), true; }
    if id == "command-menu" { return kui_command_menu::demo(ui), true; }
    if id == "integration-picker" { return kui_integration_picker::demo(ui), true; }
    if id == "billing-schedule" { return kui_billing_schedule::demo(ui), true; }
    if id == "integration-settings" { return kui_integration_settings::demo(ui), true; }
    if id == "prompt-library" { return kui_prompt_library::demo(ui), true; }
    if id == "stepper-form" { return kui_stepper_form::demo(ui), true; }
    if id == "dropzone" { return kui_dropzone::demo(ui), true; }
    if id == "breakdown-chart" { return kui_breakdown_chart::demo(ui), true; }
    if id == "compact-breakdown" { return kui_compact_breakdown::demo(ui), true; }
    if id == "experiment-card" { return kui_experiment_card::demo(ui), true; }
    if id == "kpi-chart" { return kui_kpi_chart::demo(ui), true; }
    if id == "metering-chart" { return kui_metering_chart::demo(ui), true; }
    if id == "model-usage" { return kui_model_usage::demo(ui), true; }
    if id == "trend-chart" { return kui_trend_chart::demo(ui), true; }
    if id == "data-table" { return kui_data_table::demo(ui), true; }
    if id == "project-card" { return kui_project_card::demo(ui), true; }
    if id == "stat-card" { return kui_stat_card::demo(ui), true; }
    if id == "setup-guide" { return kui_setup_guide::demo(ui), true; }
    if id == "toaster" { return kui_toaster::demo(ui), true; }
    if id == "comments-panel" { return kui_comments_panel::demo(ui), true; }
    if id == "agent-checkpoints" { return kui_agent_checkpoints::demo(ui), true; }
    if id == "agent-crew" { return kui_agent_crew::demo(ui), true; }
    if id == "agent-cursors" { return kui_agent_cursors::demo(ui), true; }
    if id == "agent-findings" { return kui_agent_findings::demo(ui), true; }
    if id == "agent-fleet" { return kui_agent_fleet::demo(ui), true; }
    if id == "agent-graph" { return kui_agent_graph::demo(ui), true; }
    if id == "agent-inbox" { return kui_agent_inbox::demo(ui), true; }
    if id == "agent-lanes" { return kui_agent_lanes::demo(ui), true; }
    if id == "agent-ledger" { return kui_agent_ledger::demo(ui), true; }
    if id == "agent-metro-map" { return kui_agent_metro_map::demo(ui), true; }
    if id == "agent-monitor" { return kui_agent_monitor::demo(ui), true; }
    if id == "agent-overlap-map" { return kui_agent_overlap_map::demo(ui), true; }
    if id == "agent-queue" { return kui_agent_queue::demo(ui), true; }
    if id == "agent-recap" { return kui_agent_recap::demo(ui), true; }
    if id == "agent-router" { return kui_agent_router::demo(ui), true; }
    if id == "agent-sequence" { return kui_agent_sequence::demo(ui), true; }
    if id == "agent-state-machine" { return kui_agent_state_machine::demo(ui), true; }
    if id == "agent-steering" { return kui_agent_steering::demo(ui), true; }
    if id == "agent-timing" { return kui_agent_timing::demo(ui), true; }
    if id == "agent-trail" { return kui_agent_trail::demo(ui), true; }
    if id == "agent-tree" { return kui_agent_tree::demo(ui), true; }
    if id == "agent-workbench" { return kui_agent_workbench::demo(ui), true; }
    if id == "approval-card" { return kui_approval_card::demo(ui), true; }
    if id == "approval-gates" { return kui_approval_gates::demo(ui), true; }
    if id == "autonomy-dial" { return kui_autonomy_dial::demo(ui), true; }
    if id == "away-summary" { return kui_away_summary::demo(ui), true; }
    if id == "collaboration-stream" { return kui_collaboration_stream::demo(ui), true; }
    if id == "commit-trail" { return kui_commit_trail::demo(ui), true; }
    if id == "conflict-radar" { return kui_conflict_radar::demo(ui), true; }
    if id == "context-compaction" { return kui_context_compaction::demo(ui), true; }
    if id == "context-map" { return kui_context_map::demo(ui), true; }
    if id == "cost-waterfall" { return kui_cost_waterfall::demo(ui), true; }
    if id == "decision-card" { return kui_decision_card::demo(ui), true; }
    if id == "decision-tree" { return kui_decision_tree::demo(ui), true; }
    if id == "delegate-board" { return kui_delegate_board::demo(ui), true; }
    if id == "diff-timeline" { return kui_diff_timeline::demo(ui), true; }
    if id == "fallback-chain" { return kui_fallback_chain::demo(ui), true; }
    if id == "fan-out-grid" { return kui_fan_out_grid::demo(ui), true; }
    if id == "flow-builder" { return kui_flow_builder::demo(ui), true; }
    if id == "handoff-swimlanes" { return kui_handoff_swimlanes::demo(ui), true; }
    if id == "inline-diff" { return kui_inline_diff::demo(ui), true; }
    if id == "judge-bracket" { return kui_judge_bracket::demo(ui), true; }
    if id == "memory-graph" { return kui_memory_graph::demo(ui), true; }
    if id == "memory-panel" { return kui_memory_panel::demo(ui), true; }
    if id == "model-router" { return kui_model_router::demo(ui), true; }
    if id == "parallel-attempts" { return kui_parallel_attempts::demo(ui), true; }
    if id == "permission-request" { return kui_permission_request::demo(ui), true; }
    if id == "plan-vs-actual" { return kui_plan_vs_actual::demo(ui), true; }
    if id == "rate-limit-planner" { return kui_rate_limit_planner::demo(ui), true; }
    if id == "reasoning-summary" { return kui_reasoning_summary::demo(ui), true; }
    if id == "repo-map" { return kui_repo_map::demo(ui), true; }
    if id == "response-stream" { return kui_response_stream::demo(ui), true; }
    if id == "review-center" { return kui_review_center::demo(ui), true; }
    if id == "root-cause-tree" { return kui_root_cause_tree::demo(ui), true; }
    if id == "run-controls" { return kui_run_controls::demo(ui), true; }
    if id == "running-now" { return kui_running_now::demo(ui), true; }
    if id == "scheduled-runs" { return kui_scheduled_runs::demo(ui), true; }
    if id == "tool-access-map" { return kui_tool_access_map::demo(ui), true; }
    if id == "trace-waterfall" { return kui_trace_waterfall::demo(ui), true; }
    if id == "voice-session" { return kui_voice_session::demo(ui), true; }
    return kui_ui::div(ui).p(16.0).child(kui_ui::text_el(ui, str("Unknown component: ", id))), false;
}


fn component_count() -> i64 { 397 }

fn all_component_ids() -> (const u8[:])[397] {
    [
        "kui-foundation",
        "button",
        "action-button",
        "split-button",
        "button-group",
        "floating-button-group",
        "expanding-button-group",
        "copy-button",
        "action-swap",
        "icon-morph",
        "confirm-morph",
        "theme-switch",
        "hold-to-confirm",
        "swipe-actions",
        "reactions",
        "dropdown-menu",
        "context-menu",
        "user-menu",
        "input",
        "textarea",
        "password-field",
        "password-strength",
        "search-field",
        "expanding-search",
        "inline-edit",
        "dialog",
        "popover",
        "tabs",
        "combobox",
        "select",
        "switch",
        "resizable-panels",
        "empty-state",
        "checkbox",
        "multi-select",
        "number-field",
        "tag-input",
        "radio-group",
        "segmented-control",
        "slider",
        "chip-group",
        "mention-input",
        "emoji-picker",
        "color-picker",
        "shortcut-recorder",
        "calendar",
        "date-picker",
        "time-picker",
        "date-range-picker",
        "phone-input",
        "rich-text-editor",
        "file-dropzone",
        "avatar-upload",
        "chat-thread",
        "starter-prompts",
        "ai-translate",
        "agent-timeline",
        "context-window",
        "agent-status",
        "tool-call",
        "agent-plan",
        "reasoning-block",
        "source-cards",
        "generation-stats",
        "comment-thread",
        "code-suggestion",
        "model-card",
        "provider-keys",
        "connector-setup",
        "ai-command",
        "share-access",
        "team-switcher",
        "tooltip",
        "scroll-area",
        "drawer",
        "accordion",
        "breadcrumb",
        "tree-view",
        "confirm-popover",
        "pagination",
        "filter-toolbar",
        "sortable-data-table",
        "reorderable-list",
        "expandable-card",
        "hover-card",
        "expandable-text",
        "toc-progress",
        "code-block",
        "json-viewer",
        "data-grid",
        "lightbox-gallery",
        "alert",
        "toast",
        "progress",
        "skeleton",
        "badge",
        "card",
        "avatar",
        "usage-meter",
        "onboarding-checklist",
        "stepper",
        "avatar-group",
        "timeline",
        "metric-card",
        "sparkline",
        "bar-chart",
        "activity-heatmap",
        "line-chart",
        "donut-chart",
        "rating",
        "billing-toggle",
        "toggle-group",
        "radio-cards",
        "money-input",
        "countdown",
        "elastic-slider",
        "range-histogram-slider",
        "announcement-bar",
        "cookie-consent",
        "ruler-slider",
        "signature-pad",
        "scrub-input",
        "morph-select",
        "undo-toast",
        "tree-table",
        "mega-menu-morph",
        "glass-segmented",
        "glass-menu",
        "presence-stack",
        "tldr-toggle",
        "smart-form-fill",
        "enrich-column",
        "ticket-router",
        "reply-draft",
        "ask-your-data",
        "pii-redaction",
        "booking-pill",
        "date-reel",
        "time-dial",
        "gauge",
        "animated-counter",
        "waffle-chart",
        "slope-chart",
        "radar-chart",
        "split-bar",
        "race-bar-chart",
        "funnel-chart",
        "streamgraph",
        "treemap",
        "brush-chart",
        "ridgeline",
        "realtime-stream",
        "sunburst",
        "sankey-flow",
        "metric-ticker",
        "activity-rings",
        "model-training",
        "multi-region-failover",
        "data-flow",
        "payment-flow",
        "dns-resolution",
        "vector-search",
        "branch-graph",
        "text-reveal",
        "in-view-title",
        "text-morph",
        "text-shimmer",
        "slot-text",
        "keycap-keyboard",
        "typewriter-terminal",
        "dot-grid",
        "image-compare",
        "carousel",
        "card-stack",
        "toast-stack",
        "bottom-sheet",
        "sheet-stack",
        "product-gallery",
        "photo-grid",
        "cover-flow",
        "orbit-logos",
        "voice-orb",
        "now-playing",
        "voice-recorder",
        "dictation-button",
        "speech-player",
        "stretch-refresh",
        "morph-loader",
        "skeleton-morph",
        "charge-session",
        "ticket-tear",
        "ai-spark",
        "provider-status",
        "ghost-text",
        "response-feedback",
        "agent-loop",
        "reasoning-tree",
        "image-generation",
        "speculative-decoding",
        "image-reveal",
        "prompt-cache",
        "meeting-summary",
        "ai-workflow",
        "training-run",
        "mixture-of-experts",
        "agent-handoff",
        "llm-cost-calculator",
        "agent-cursor",
        "link-unfurl",
        "tone-tuner",
        "ai-mascot",
        "install-snippet",
        "upgrade-prompt",
        "referral-card",
        "trial-banner",
        "live-visitors",
        "social-proof-toast",
        "theme-switch-eclipse",
        "theme-switch-split",
        "theme-switch-rise",
        "share-sheet",
        "morph-nav",
        "dock",
        "liquid-tab-bar",
        "orbit-menu",
        "glass-card",
        "glass-tabbar",
        "action-morph",
        "wallet-stack",
        "control-center",
        "card-to-article",
        "holo-card",
        "gradient-floor",
        "app-shell",
        "app-shell-flat",
        "agent-activity",
        "agents",
        "inbox",
        "agent-inbox-board",
        "agent-memory",
        "agent-orchestration",
        "agent-permissions",
        "agent-run-detail",
        "agent-schedules",
        "agent-skills",
        "agent-tasks",
        "agent-thread",
        "agent-tool-calls",
        "agent-usage",
        "assistant-home",
        "assistant-overview",
        "agent-chat",
        "agent-chat-rail",
        "agent-chat-progress",
        "agent-run",
        "ai-chat-revenue",
        "ai-chat-spend",
        "onboarding",
        "onboarding-website",
        "onboarding-brand",
        "onboarding-tone",
        "onboarding-ready",
        "settings-general",
        "settings-profile",
        "settings-preferences",
        "settings-models",
        "settings-members",
        "settings-subscription",
        "settings-notifications",
        "settings-privacy",
        "settings-security",
        "analytics",
        "crm",
        "evals",
        "files",
        "folder",
        "integrations",
        "kanban",
        "workflow-builder",
        "step-console",
        "log-stream",
        "packet-dissector",
        "brand-regions",
        "prompt-explorer",
        "blur-crossfade",
        "gradient-text",
        "tilt-card",
        "glass-folder",
        "glow-keyboard",
        "inspect-agent-card",
        "inspect-composer",
        "integration-flow",
        "model-menu",
        "outreach-branches",
        "progress-pill",
        "project-flow",
        "voice-capture",
        "world-map",
        "agent-gallery",
        "app-directory",
        "client-context",
        "invoice-credit",
        "kpi-board",
        "live-session",
        "metrics-dashboard",
        "mission-control",
        "mission-timeline",
        "pricing-plans",
        "revenue-chat",
        "run-inspector",
        "task-board",
        "ai-answer",
        "chat-composer",
        "cited-answer",
        "model-picker",
        "thinking-state",
        "writing-assistant",
        "command-menu",
        "integration-picker",
        "billing-schedule",
        "integration-settings",
        "prompt-library",
        "stepper-form",
        "dropzone",
        "breakdown-chart",
        "compact-breakdown",
        "experiment-card",
        "kpi-chart",
        "metering-chart",
        "model-usage",
        "trend-chart",
        "data-table",
        "project-card",
        "stat-card",
        "setup-guide",
        "toaster",
        "comments-panel",
        "agent-checkpoints",
        "agent-crew",
        "agent-cursors",
        "agent-findings",
        "agent-fleet",
        "agent-graph",
        "agent-inbox",
        "agent-lanes",
        "agent-ledger",
        "agent-metro-map",
        "agent-monitor",
        "agent-overlap-map",
        "agent-queue",
        "agent-recap",
        "agent-router",
        "agent-sequence",
        "agent-state-machine",
        "agent-steering",
        "agent-timing",
        "agent-trail",
        "agent-tree",
        "agent-workbench",
        "approval-card",
        "approval-gates",
        "autonomy-dial",
        "away-summary",
        "collaboration-stream",
        "commit-trail",
        "conflict-radar",
        "context-compaction",
        "context-map",
        "cost-waterfall",
        "decision-card",
        "decision-tree",
        "delegate-board",
        "diff-timeline",
        "fallback-chain",
        "fan-out-grid",
        "flow-builder",
        "handoff-swimlanes",
        "inline-diff",
        "judge-bracket",
        "memory-graph",
        "memory-panel",
        "model-router",
        "parallel-attempts",
        "permission-request",
        "plan-vs-actual",
        "rate-limit-planner",
        "reasoning-summary",
        "repo-map",
        "response-stream",
        "review-center",
        "root-cause-tree",
        "run-controls",
        "running-now",
        "scheduled-runs",
        "tool-access-map",
        "trace-waterfall",
        "voice-session",
    ]
}

fn component_id_at(idx: i64) -> const u8[:] {
    let ids = all_component_ids();
    if idx < 0 || idx >= ids.len { return ""; }
    ids[idx]
}
