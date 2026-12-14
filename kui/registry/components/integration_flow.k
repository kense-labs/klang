// IntegrationFlow — Rotating integration pills along a dashed orbit beaming into a central Kense hub.
// Source-to-source pure-K translation of upstream `registry/src/components/integration_flow.rs`.

namespace kui_integration_flow;

import std;
import kgpui;
import primitives.control;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

// ── Upstream Data Types & Math ───────────────────────────────────────────────

struct IntegrationItem {
    id_str: const u8[:],
    name: const u8[:],
    mono: bool = false,
    title: const u8[:] = "", svg: const u8[:] = "", viewbox: f32 = 24.0,
}

struct SlotPacket {
    slot: i64 = 0,
    born: f64 = -10.0,
    active: bool = false,
}

fn default_item(idx: i64) -> IntegrationItem {
    let m = ((idx % 5) + 5) % 5;
    if m == 0 { return IntegrationItem { id_str: "okta", name: "Okta", mono: true }; }
    if m == 1 { return IntegrationItem { id_str: "snowflake", name: "Snowflake", mono: false }; }
    if m == 2 { return IntegrationItem { id_str: "slack", name: "Slack", mono: false }; }
    if m == 3 { return IntegrationItem { id_str: "clickup", name: "ClickUp", mono: false }; }
    IntegrationItem { id_str: "zendesk", name: "Zendesk", mono: true }
}

fn smooth_taper(e0: f32, e1: f32, x: f32) -> f32 {
    let t = max(0.0, min(1.0, (x - e0) / (e1 - e0)));
    t * t * (3.0 - 2.0 * t)
}

// Evaluate orbit slot `(dx, dy, opacity)` in `1800 x 1117.5` artboard coordinates.
fn orbit_pill_offset(s: f32) -> f32, f32, f32 {
    let dy = s * 279.5;
    let ratio = max(-0.98, min(0.98, dy / 776.625));
    let x_on_ellipse = 757.5 * sqrt(1.0 - ratio * ratio);
    let dx = (757.5 - x_on_ellipse) * 1.48;
    let a = abs(s);
    let op = if a <= 1.15 { 1.0 } else { 1.0 - smooth_taper(1.15, 2.35, a) };
    return dx, dy, op;
}

// Evaluate loop state `(step_index, shift_frac, has_beam, beam_prog, charge_glow)` at `elapsed_s`.
fn evaluate_orbit_cycle(elapsed_s: f32, item_count: i64) -> i64, f32, bool, f32, f32 {
    if item_count <= 0 { return 0, 0.0, false, 0.0, 0.0; }
    let period: f32 = 2.35;
    let step = (floor(elapsed_s / period) as i64) % item_count;
    let within = elapsed_s - floor(elapsed_s / period) * period;
    if within < 1.15 {
        let bt = max(0.0, min(1.0, within / 1.10));
        let charge = max(0.0, min(1.0, 1.0 - abs((bt - 0.5) * 2.0)));
        return step, 0.0, true, bt, charge;
    }
    if within < 1.45 {
        return step, 0.0, false, 0.0, 0.0;
    }
    let u = max(0.0, min(1.0, (within - 1.45) / 0.90));
    return step, kui::pro_ease(u), false, 0.0, 0.0;
}

// ── Brand SVG Artwork (matching upstream monochrome & color variants) ────────

fn render_integration_mark(
    ui: kui_ui::Ui&,
    key: const u8[:],
    is_center: bool,
    dark: bool,
    side: f32,
) -> kui_ui::El {
    let snowflake_svg = "<path transform=\"translate(-2 -1)\" fill=\"currentColor\" d=\"M58.82 26.22L51.64 30.37L58.82 34.47C60.55 35.47 61.15 37.68 60.20 39.64C59.25 41.40 56.95 42.05 55.04 41.02L42.16 33.60C40.85 32.84 40.15 31.35 40.41 29.34C40.67 28.39 41.30 27.58 42.15 27.08L55.03 19.69C56.93 18.65 59.24 19.31 60.21 21.08C61.18 22.85 60.59 25.15 58.82 26.22ZM52.02 46.30L39.15 38.89C37.80 38.12 36.15 38.12 34.80 38.89C33.90 39.45 33.45 40.75 33.45 42.16V56.95C33.48 59.00 35.18 60.61 37.24 60.61C39.30 60.61 40.99 59.00 41.03 56.95V48.66L48.23 52.80C50.12 53.85 52.42 53.20 53.40 51.42C54.38 49.64 53.78 47.35 52.02 46.30ZM37.18 31.83L31.82 37.13H28.90L23.56 31.81V28.91L28.90 23.59H31.82L37.17 28.91V31.83ZM8.70 14.44L21.57 21.82C22.90 22.55 24.55 22.55 25.90 21.82C26.80 21.25 27.28 19.95 27.28 18.55V3.77C27.24 1.72 25.55 0.11 23.49 0.11C21.43 0.11 19.73 1.72 19.70 3.77V12.06L12.48 7.92C10.59 6.85 8.29 7.50 7.32 9.30C6.35 11.10 6.94 13.38 8.70 14.44ZM36.95 22.32C37.71 22.38 38.47 22.21 39.13 21.83L52.01 14.41C53.77 13.36 54.38 11.08 53.39 9.25C52.40 7.42 50.09 6.80 48.22 7.87L41.02 12.05V3.76C40.98 1.70 39.29 0.10 37.23 0.10C35.17 0.10 33.47 1.70 33.44 3.76V18.55C33.44 20.55 34.95 22.18 36.95 22.32ZM23.77 38.40C23.01 38.34 22.25 38.51 21.59 38.89L8.70 46.28C6.94 47.33 6.34 49.62 7.32 51.44C8.30 53.26 10.60 53.90 12.48 52.82L19.70 48.68V56.97C19.73 59.02 21.43 60.64 23.49 60.64C25.55 60.64 27.24 59.02 27.28 56.97V42.16C27.27 40.16 25.77 38.54 23.77 38.40ZM20.28 31.47C20.62 30.00 19.92 27.90 18.54 27.11L5.67 19.70C3.80 18.65 1.48 19.30 0.51 21.08C-0.46 22.86 0.13 25.15 1.90 26.22L9.08 30.37L1.90 34.47C0.13 35.52 -0.46 37.82 0.51 39.63C1.48 41.44 3.80 42.08 5.67 41.02L18.54 33.60C19.36 33.14 19.99 32.38 20.28 31.47Z\"/>";
    let okta_svg = "<path d=\"M21.200 12.000L20.889 14.373 M19.548 17.261L17.935 19.029 M15.184 20.631L12.850 21.161 M9.677 20.902L7.459 20.001 M5.004 17.975L3.700 15.968 M2.844 12.901L2.922 10.509 M3.973 7.504L5.405 5.586 M7.986 3.722L10.257 2.967 M13.440 2.913L15.735 3.592 M18.377 5.369L19.872 7.238\" stroke=\"currentColor\" stroke-width=\"3.6\" fill=\"none\"/><circle cx=\"12\" cy=\"12\" r=\"4.2\" fill=\"currentColor\"/>";
    let clickup_mono = "<path fill=\"currentColor\" d=\"M0 45.9L9.16 38.82C14.06 45.17 19.23 48.17 24.95 48.17C30.66 48.17 35.74 45.27 40.37 38.92L49.71 45.81C43.0 54.88 34.65 59.69 24.95 59.69C15.33 59.69 6.89 54.88 0 45.9ZM24.95 15.33L8.63 29.39L1.1 20.59L25.04 0L48.81 20.59L41.19 29.3L24.95 15.33Z\"/>";
    let slack_mono = "<path fill=\"currentColor\" d=\"M5.04 15.17a2.53 2.53 0 0 1-2.52 2.52A2.53 2.53 0 0 1 0 15.17a2.53 2.53 0 0 1 2.52-2.53h2.52zm1.27 0a2.53 2.53 0 0 1 2.53-2.53 2.53 2.53 0 0 1 2.52 2.53v6.31A2.53 2.53 0 0 1 8.84 24a2.53 2.53 0 0 1-2.53-2.52zM8.84 5.04a2.53 2.53 0 0 1-2.53-2.52A2.53 2.53 0 0 1 8.84 0a2.53 2.53 0 0 1 2.52 2.52v2.52zm0 1.27a2.53 2.53 0 0 1 2.52 2.53 2.53 2.53 0 0 1-2.52 2.52H2.52A2.53 2.53 0 0 1 0 8.84a2.53 2.53 0 0 1 2.52-2.53zM18.96 8.84a2.53 2.53 0 0 1 2.52-2.53A2.53 2.53 0 0 1 24 8.84a2.53 2.53 0 0 1-2.52 2.52h-2.52zm-1.27 0a2.53 2.53 0 0 1-2.53 2.52 2.53 2.53 0 0 1-2.52-2.52V2.52A2.53 2.53 0 0 1 15.16 0a2.53 2.53 0 0 1 2.53 2.52zM15.16 18.96a2.53 2.53 0 0 1 2.53 2.52A2.53 2.53 0 0 1 15.16 24a2.53 2.53 0 0 1-2.52-2.52v-2.52zm0-1.27a2.53 2.53 0 0 1-2.52-2.53 2.53 2.53 0 0 1 2.52-2.52h6.32A2.53 2.53 0 0 1 24 15.16a2.53 2.53 0 0 1-2.52 2.53z\"/>";
    let zendesk_svg = "<path fill=\"currentColor\" d=\"M12.914 2.904V16.29L24 2.905H12.914zM0 2.906C0 5.966 2.483 8.45 5.543 8.45s5.542-2.484 5.543-5.544H0zm11.086 4.807L0 21.096h11.086V7.713zm7.37 7.84c-3.063 0-5.542 2.48-5.542 5.543H24c0-3.06-2.48-5.543-5.543-5.543z\"/>";

    let ghost_white = kgpui::white().with_alpha(0.92);
    let mono_center = if dark { kgpui::white().with_alpha(0.92) } else { kgpui::black().with_alpha(0.86) };

    let artwork = kui::pro_app_artwork(key);
    if artwork.len > 0 && key != "snowflake" && key != "slack" && key != "okta" && key != "zendesk" && key != "clickup" {
        return kui_ui::svg_el(ui,artwork,side*0.88,24.0,if is_center { mono_center } else { ghost_white }).opacity(if is_center { 1.0 } else { 0.90 });
    }
    if !is_center {
        if key == "snowflake" { return kui_ui::svg_el(ui, snowflake_svg, side, 61.0, ghost_white); }
        if key == "okta" { return kui_ui::svg_el(ui, okta_svg, side, 24.0, ghost_white); }
        if key == "clickup" { return kui_ui::svg_el(ui, clickup_mono, side, 60.0, ghost_white); }
        if key == "slack" { return kui_ui::svg_el(ui, slack_mono, side * 0.88, 24.0, ghost_white); }
        if key == "zendesk" { return kui_ui::svg_el(ui, zendesk_svg, side * 0.88, 24.0, ghost_white); }
        return kui::pro_icon(ui, kui::ProIcon.Link, side * 0.8, ghost_white);
    }

    if key == "snowflake" { return kui_ui::svg_el(ui, snowflake_svg, side, 61.0, kui_ui::rgb(0x29b5e8)); }
    if key == "okta" { return kui_ui::svg_el(ui, okta_svg, side, 24.0, mono_center); }
    if key == "zendesk" { return kui_ui::svg_el(ui, zendesk_svg, side * 0.88, 24.0, mono_center); }
    if key == "clickup" {
        let cu_bot = "<path fill=\"currentColor\" d=\"M0 45.9L9.16 38.82C14.06 45.17 19.23 48.17 24.95 48.17C30.66 48.17 35.74 45.27 40.37 38.92L49.71 45.81C43.0 54.88 34.65 59.69 24.95 59.69C15.33 59.69 6.89 54.88 0 45.9Z\"/>";
        let cu_top = "<path fill=\"currentColor\" d=\"M24.95 15.33L8.63 29.39L1.1 20.59L25.04 0L48.81 20.59L41.19 29.3L24.95 15.33Z\"/>";
        return kui_ui::div(ui)
            .size(side)
            .relative()
            .child(kui_ui::svg_el(ui, cu_bot, side, 60.0, kui_ui::rgb(0x6e56cf)).absolute().left(0.0).top(0.0))
            .child(kui_ui::svg_el(ui, cu_top, side, 60.0, kui_ui::rgb(0xff3b9a)).absolute().left(0.0).top(0.0));
    }
    if key == "slack" {
        let s1 = "<path fill=\"currentColor\" d=\"M5.04 15.17a2.53 2.53 0 0 1-2.52 2.52A2.53 2.53 0 0 1 0 15.17a2.53 2.53 0 0 1 2.52-2.53h2.52v2.53zm1.27 0a2.53 2.53 0 0 1 2.53-2.53 2.53 2.53 0 0 1 2.52 2.53v6.31A2.53 2.53 0 0 1 8.84 24a2.53 2.53 0 0 1-2.53-2.52v-6.31z\"/>";
        let s2 = "<path fill=\"currentColor\" d=\"M8.84 5.04a2.53 2.53 0 0 1-2.53-2.52A2.53 2.53 0 0 1 8.84 0a2.53 2.53 0 0 1 2.52 2.52v2.52H8.84zm0 1.27a2.53 2.53 0 0 1 2.52 2.53 2.53 2.53 0 0 1-2.52 2.52H2.52A2.53 2.53 0 0 1 0 8.84a2.53 2.53 0 0 1 2.52-2.53h6.32z\"/>";
        let s3 = "<path fill=\"currentColor\" d=\"M18.96 8.84a2.53 2.53 0 0 1 2.52-2.53A2.53 2.53 0 0 1 24 8.84a2.53 2.53 0 0 1-2.52 2.52h-2.52V8.84zm-1.27 0a2.53 2.53 0 0 1-2.53 2.52 2.53 2.53 0 0 1-2.52-2.52V2.52A2.53 2.53 0 0 1 15.16 0a2.53 2.53 0 0 1 2.53 2.52v6.32z\"/>";
        let s4 = "<path fill=\"currentColor\" d=\"M15.16 18.96a2.53 2.53 0 0 1 2.53 2.52A2.53 2.53 0 0 1 15.16 24a2.53 2.53 0 0 1-2.52-2.52v-2.52h2.52zm0-1.27a2.53 2.53 0 0 1-2.52-2.53 2.53 2.53 0 0 1 2.52-2.52h6.32A2.53 2.53 0 0 1 24 15.16a2.53 2.53 0 0 1-2.52 2.53h-6.32z\"/>";
        let s_sz = side * 0.88;
        return kui_ui::div(ui)
            .size(s_sz)
            .relative()
            .child(kui_ui::svg_el(ui, s1, s_sz, 24.0, kui_ui::rgb(0xe01e5a)).absolute().left(0.0).top(0.0))
            .child(kui_ui::svg_el(ui, s2, s_sz, 24.0, kui_ui::rgb(0x36c5f0)).absolute().left(0.0).top(0.0))
            .child(kui_ui::svg_el(ui, s3, s_sz, 24.0, kui_ui::rgb(0x2eb67d)).absolute().left(0.0).top(0.0))
            .child(kui_ui::svg_el(ui, s4, s_sz, 24.0, kui_ui::rgb(0xecb22e)).absolute().left(0.0).top(0.0));
    }
    kui::pro_icon(ui, kui::ProIcon.Link, side * 0.8, mono_center)
}

// ── State ────────────────────────────────────────────────────────────────────

enum IntegrationFlowEvent { None, PausedChanged, Select }
struct IntegrationFlow {
    id_str: const u8[:] = "integration-flow",
    providers: IntegrationItem[..64] = [],
    hub_title: const u8[:] = "", hub_subtitle: const u8[:] = "", label: const u8[:] = "",
    background: kgpui::Hsla = kgpui::Hsla { .. }, fade_color: kgpui::Hsla = kgpui::Hsla { .. },
    custom_bg: bool = false, custom_fade: bool = false,
    height: f32 = 0.0,
    paused: bool = false, loading: bool = false, empty: bool = false,
    hovered_slot: i64 = -99,
    selected_id: const u8[:] = "",
    event: IntegrationFlowEvent = IntegrationFlowEvent.None,
    slot_illum: kui_ui::Slide[5] = [kui_ui::Slide {omega:20.14};5],
    slot_press: kui_ui::Slide[5] = [kui_ui::Slide {omega:20.14};5],
    hub_press: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    packets: SlotPacket[..32] = [],
    clock_start: f64 = -1.0,
}
fn item_new(id: const u8[:], name: const u8[:]) -> IntegrationItem { IntegrationItem {id_str:id,name:name} }
fn with_title(item: IntegrationItem, text: const u8[:]) -> IntegrationItem { IntegrationItem {title:text,..item} }
fn with_mono(item: IntegrationItem, mono: bool) -> IntegrationItem { IntegrationItem {mono:mono,..item} }
fn with_icon(item: IntegrationItem, svg: const u8[:], viewbox: f32 = 24.0) -> IntegrationItem {
    IntegrationItem {svg:svg,viewbox:max(1.0,viewbox),..item}
}
fn default_integration_items() -> IntegrationItem[..64] {
    var out: IntegrationItem[..64] = [];
    for i in 0..5 { out.push(default_item(i)); }
    out
}
fn new(id: const u8[:] = "integration-flow") -> IntegrationFlow {
    IntegrationFlow {id_str:id,providers:default_integration_items(),clock_start:kui_ui::now_secs()}
}
fn with_items(s: IntegrationFlow, providers: IntegrationItem[..64]) -> IntegrationFlow {
    IntegrationFlow {providers:providers,..s}
}
fn with_hub_title(s: IntegrationFlow, text: const u8[:]) -> IntegrationFlow { IntegrationFlow {hub_title:text,..s} }
fn with_hub_subtitle(s: IntegrationFlow, text: const u8[:]) -> IntegrationFlow { IntegrationFlow {hub_subtitle:text,..s} }
fn with_label(s: IntegrationFlow, text: const u8[:]) -> IntegrationFlow { IntegrationFlow {label:text,..s} }
fn with_background(s: IntegrationFlow, c: kgpui::Hsla) -> IntegrationFlow { IntegrationFlow {background:c,custom_bg:true,..s} }
fn with_fade_color(s: IntegrationFlow, c: kgpui::Hsla) -> IntegrationFlow { IntegrationFlow {fade_color:c,custom_fade:true,..s} }
fn with_paused(s: IntegrationFlow, v: bool) -> IntegrationFlow { IntegrationFlow {paused:v,..s} }
fn with_height(s: IntegrationFlow, h: f32) -> IntegrationFlow { IntegrationFlow {height:max(1.0,h),..s} }
fn with_loading(s: IntegrationFlow, v: bool) -> IntegrationFlow { IntegrationFlow {loading:v,..s} }
fn with_empty(s: IntegrationFlow, v: bool) -> IntegrationFlow { IntegrationFlow {empty:v,..s} }
fn items(s: const IntegrationFlow&) -> const IntegrationItem[:] { s.providers }
fn is_paused(s: const IntegrationFlow&) -> bool { s.paused }
fn is_loading(s: const IntegrationFlow&) -> bool { s.loading }
fn is_empty(s: const IntegrationFlow&) -> bool { s.empty }
fn set_paused(s: IntegrationFlow&, v: bool) {
    if s.paused != v { s.paused = v; s.event = IntegrationFlowEvent.PausedChanged; }
}
fn set_loading(s: IntegrationFlow&, v: bool) { s.loading = v; }
fn set_empty(s: IntegrationFlow&, v: bool) { s.empty = v; }
fn launch_packet(st: IntegrationFlow&, slot: i64, now: f64) {
    var used: i64 = 0;
    for i in 0..st.packets.len {
        let old = st.packets[i];
        if now-old.born < 0.92 && (i != 0 || st.packets.len < 32) {
            st.packets[used] = old;
            used += 1;
        }
    }
    st.packets.resize(used);
    st.packets.push(SlotPacket {slot:slot,born:now,active:true});
}

fn loading_view(ui: kui_ui::Ui&, base: u64, height: f32, elapsed: f32, reduced: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let alpha = if reduced { 0.55 } else { 0.42+0.26*abs(sin(elapsed/1.4*TAU)) };
    if !reduced { ui.request_animation_frame(); }
    let color = p.chip_hover.opacity(alpha);
    return kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"loading")).w_full().h(if height > 0.0 { height } else { 380.0 })
        .rounded(kui::surface_radius()).bg(p.card).border_1().border_color(p.line)
        .flex_row().items_center().justify_around().px_pad(32.0)
        .child(kui::pro_skeleton_bar(ui,210.0,62.0).rounded_full().bg(color))
        .child(kui_ui::div(ui).flex_col().gap(18.0)
            .child(kui::pro_skeleton_bar(ui,176.0,54.0).rounded_full().bg(color))
            .child(kui::pro_skeleton_bar(ui,188.0,62.0).rounded_full().bg(color))
            .child(kui::pro_skeleton_bar(ui,176.0,54.0).rounded_full().bg(color)));
}

// Six harmonic ellipses, each with a compact (1 - radius²)² profile.
fn backdrop_el(ui: kui_ui::Ui&, w: f32, h: f32, bg: kgpui::Hsla, fade: kgpui::Hsla, phase: f32) -> kui_ui::El {
    let dark = ui.dark_mode;
    let mul: f32 = if dark { 0.72 } else { 1.0 };
    let x: f32[6] = [0.08+0.05*cos(phase+0.4),0.32+0.06*sin(phase-1.1),0.18+0.05*cos(phase+2.0),
        0.64+0.05*cos(phase-0.7),0.86+0.04*sin(phase+1.5),0.54+0.04*cos(phase+2.7)];
    let y: f32[6] = [0.34+0.05*sin(phase+0.4),0.12+0.05*cos(phase-1.1),0.64+0.04*sin(phase+2.0),
        0.22+0.05*sin(phase-0.7),0.52+0.05*cos(phase+1.5),0.56+0.04*sin(phase+2.7)];
    let rx: f32[6] = [0.62,0.68,0.56,0.64,0.58,0.54];
    let ry: f32[6] = [0.72,0.76,0.66,0.78,0.70,0.62];
    let colors: u32[6] = [0xff7038,0xf55956,0xff8244,0xff928a,0xffa87c,0xffffff];
    let alpha: f32[6] = [0.78,0.74,0.76,0.54,0.44,0.42];
    let offset: f32[6] = [0.0,1.2,2.1,3.0,4.2,5.0];
    var backdrop = kui_ui::div(ui).absolute().inset_0().overflow_hidden().bg(bg);
    for i in 0..6 {
        if dark && i == 5 { break; }
        let a = mul*alpha[i]*(0.90+0.10*sin(phase+offset[i]));
        backdrop = backdrop.child(kui_ui::radial_glow_el(ui,w*rx[i]*2.0,h*ry[i]*2.0,kui_ui::rgb(colors[i]).with_alpha(a),true)
            .absolute().left((x[i]-rx[i])*w).top((y[i]-ry[i])*h));
    }
    backdrop.child(kui_ui::div(ui).absolute().left(0.0).top(h*0.59).w_full().h(h*0.385)
        .bg_gradient(fade.with_alpha(0.0),fade,1.5707963,true))
        .child(kui_ui::div(ui).absolute().left(0.0).top(h*0.975-1.0).bottom(0.0).w_full().bg(fade))
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

fn render(st: IntegrationFlow&, ui: kui_ui::Ui&, available_width: f32 = 0.0) -> kui_ui::El {
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    if st.clock_start < 0.0 { st.clock_start = now; }
    st.event = IntegrationFlowEvent.None;
    let base = kui_ui::eid_hash(st.id_str);
    let hub_id = kui_ui::eid_child(base,"kense-hub");
    let count = st.providers.len;
    let total_elapsed = max(0.0,now-st.clock_start) as f32;
    if st.loading { return loading_view(ui,base,st.height,total_elapsed,reduced); }
    if st.empty || count == 0 {
        return kui::pro_empty_state(ui,kui::ProIcon.Link,kui::tr(ui,"No integrations configured","暂无集成连接项"),
            kui::tr(ui,"Provide integration items to animate data flowing into the Kense hub.","添加集成应用条目后即可展示数据流向 Kense 中枢的动效。"))
            .id_u64(kui_ui::eid_child(base,"empty"));
    }
    let key = ui.is_focused(base) && (ui.key_pressed_named("Return") || ui.key_pressed_named("Enter") ||
        ui.key_pressed_named("Space") || ui.key_pressed_named(" "));
    if key || ui.was_clicked(base) {
        st.paused = !st.paused;
        st.event = IntegrationFlowEvent.PausedChanged;
        ui.set_focus(base,key);
    }
    let animate = !reduced && !st.paused;
    let elapsed_s: f32 = if animate { total_elapsed } else { 0.45 };

    let step_idx, shift_frac, has_beam, beam_prog, charge_glow = evaluate_orbit_cycle(elapsed_s, count);

    // Handle hub & satellite pill interactions
    st.hub_press.duration(if ui.is_pressed(hub_id) { 1.0 } else { 0.0 }, if ui.is_pressed(hub_id) { 0.08 } else { 0.14 }, reduced);
    if ui.was_clicked(hub_id) {
        launch_packet(st, -1, now);
        launch_packet(st, 0, now);
        launch_packet(st, 1, now);
        ui.set_focus(base,false);
    }

    var new_hovered: i64 = -99;
    for si in 0..5 {
        let slot = si - 2;
        let pid = kui_ui::eid_index(base, 40 + si);
        if ui.is_hovered(pid) {
            new_hovered = slot;
            if st.hovered_slot != slot {
                launch_packet(st, slot, now);
            }
        }
        st.slot_press[si].duration(if ui.is_pressed(pid) { 1.0 } else { 0.0 }, if ui.is_pressed(pid) { 0.08 } else { 0.14 }, reduced);
        if ui.was_clicked(pid) {
            let item_idx = (step_idx + 2 + slot) % count;
            st.selected_id = st.providers[item_idx].id_str;
            st.event = IntegrationFlowEvent.Select;
            launch_packet(st, slot, now);
            ui.set_focus(base,false);
        }
    }
    st.hovered_slot = new_hovered;

    if reduced { st.packets.clear(); }

    // Active manual packet progress + hub charge boost
    var any_packets = false;
    var manual_hub_glow: f32 = 0.0;
    for pi in 0..st.packets.len {
        if !st.packets[pi].active { continue; }
        let age = (now - st.packets[pi].born) as f32;
        if age >= 0.92 {
            st.packets[pi].active = false;
        } else if age >= 0.0 {
            any_packets = true;
            let pt = kui::pro_ease(max(0.0, min(1.0, age / 0.92)));
            let g = max(0.0, min(1.0, (pt - 0.55) / 0.45)) * (1.0 - pt) * 3.2;
            if g > manual_hub_glow { manual_hub_glow = g; }
        }
    }
    var used: i64 = 0;
    for i in 0..st.packets.len {
        if st.packets[i].active { st.packets[used] = st.packets[i]; used += 1; }
    }
    st.packets.resize(used);
    manual_hub_glow = min(1.0, manual_hub_glow);

    if animate || any_packets { ui.request_animation_frame(); }

    // Update per-slot illumination springs
    var slot_illums: f32[5] = [0.0, 0.0, 0.0, 0.0, 0.0];
    var slot_downs: f32[5] = [0.0, 0.0, 0.0, 0.0, 0.0];
    for si in 0..5 {
        let slot = si - 2;
        let item_idx = (step_idx + 2 + slot) % count;
        var has_pkt = false;
        for pi in 0..st.packets.len {
            if st.packets[pi].active && st.packets[pi].slot == slot { has_pkt = true; }
        }
        let target_illum: f32 = if st.hovered_slot == slot {
            1.0
        } else if st.selected_id == st.providers[item_idx].id_str || has_pkt {
            0.78
        } else {
            0.0
        };
        st.slot_illum[si].duration(target_illum, 0.20, reduced);
        slot_illums[si] = max(0.0, min(1.0, slide_get(st.slot_illum[si], ui)));
        slot_downs[si] = max(0.0, min(1.0, slide_get(st.slot_press[si], ui)));
    }
    let hub_down = max(0.0, min(1.0, slide_get(st.hub_press, ui)));

    let measured = ui.bounds_of(base);
    let stage_w = max(320.0,if available_width > 0.0 { available_width } else if measured.size.width > 40.0 { measured.size.width } else { ui.viewport_w });
    let auto_h = max(200.0,round(stage_w*1490.0/2400.0));
    let stage_h = if st.height > 0.0 { st.height } else if measured.size.height > 40.0 {
        max(auto_h,measured.size.height)
    } else { max(auto_h,ui.viewport_h) };
    let scale = stage_w / 1800.0;
    let y_off = (stage_h - 1117.5 * scale) * 0.5;
    let base_bg = if dark { kui_ui::rgb(0x1f1f22) } else { kgpui::white() };
    let bg = if st.custom_bg { st.background } else { base_bg };
    let fade = if st.custom_fade { st.fade_color } else { base_bg };
    let fraction = elapsed_s/16.0-floor(elapsed_s/16.0);
    let phase: f32 = if animate { min(999.0,round(fraction*1000.0))/1000.0 } else { 0.18 };
    let backdrop = backdrop_el(ui,stage_w,stage_h,bg,fade,phase*TAU);

    // ── Layer 1: Vector Canvas for Dashed Orbit Arc + 5 Curved Cubic-Bezier Beams + Glowing Data Pulses ──
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let orbit_c = if dark { kui_ui::rgb(0xffd9cc) } else { kgpui::white() };
    let pi_f = PI as f32;

    for i in 0..64 {
        let a0: f32 = pi_f * (0.64 + 0.72 * (i / 64.0));
        let a1: f32 = pi_f * (0.64 + 0.72 * ((i + 0.52) / 64.0));
        let y_scr = y_off + (559.0 + 776.625 * sin(a0)) * scale;
        let ny = max(-0.2, min(1.2, y_scr / stage_h));
        let top_f = smooth_taper(0.0, 0.10, ny);
        let bot_f = 1.0 - smooth_taper(0.60, 0.94, ny);
        let edge_fade = max(0.0, min(1.0, top_f * bot_f));
        if edge_fade <= 0.01 { continue; }
        let x0 = (1860.0 + 757.5 * cos(a0)) * scale;
        let y0 = y_off + (559.0 + 776.625 * sin(a0)) * scale;
        let x1 = (1860.0 + 757.5 * cos(a1)) * scale;
        let y1 = y_off + (559.0 + 776.625 * sin(a1)) * scale;
        pb.reset();
        pb.move_to(kui_ui::point(x0, y0));
        pb.line_to(kui_ui::point(x1, y1));
        pb.stroke_into(dl, max(1.2, 4.2 * scale), orbit_c.with_alpha(0.58 * edge_fade));
    }

    let hub_in_x: f32 = 780.0;
    let hub_in_y: f32 = 559.0;
    for si in 0..5 {
        let slot = si - 2;
        let s_f = slot - shift_frac;
        let dx, dy, _ = orbit_pill_offset(s_f);
        let src_x = 1020.0 + dx;
        let src_y = 559.0 + dy;
        let mid_x = (src_x + hub_in_x) * 0.5;
        let illum = slot_illums[si];

        let rest_a: f32 = if slot == 0 { 0.28 } else if slot == -1 || slot == 1 { 0.12 } else { 0.04 };
        let base_a = rest_a + (0.76 - rest_a) * illum;
        if base_a > 0.01 {
            pb.reset();
            pb.move_to(kui_ui::point(src_x * scale, y_off + src_y * scale));
            pb.cubic_to(
                kui_ui::point(mid_x * scale, y_off + src_y * scale),
                kui_ui::point(mid_x * scale, y_off + hub_in_y * scale),
                kui_ui::point(hub_in_x * scale, y_off + hub_in_y * scale),
            );
            pb.stroke_into(dl, max(1.0, (2.6 + 2.2 * illum) * scale), kgpui::white().with_alpha(base_a));
        }

        var pulse_ts: f32[..33] = [];
        if slot == 0 && has_beam {
            pulse_ts.push(beam_prog);
        } else if st.hovered_slot == slot && animate {
            let ht = total_elapsed * 0.95;
            pulse_ts.push(ht - floor(ht));
        }
        for pi in 0..st.packets.len {
            if st.packets[pi].active && st.packets[pi].slot == slot {
                let age = (now - st.packets[pi].born) as f32;
                pulse_ts.push(kui::pro_ease(max(0.0, min(1.0, age / 0.92))));
            }
        }

        for pti in 0..pulse_ts.len {
            let pt = pulse_ts[pti];
            let seg_u0 = max(0.0, min(1.0, pt * 1.25 - 0.25));
            let seg_u1 = max(0.0, min(1.0, pt * 1.25));
            if seg_u1 > seg_u0 + 0.01 {
                let pa = max(0.22, min(1.0, 1.0 - max(0.0, abs((pt - 0.5) * 1.8))));
                let wmuls: f32[2] = [10.5, 4.4];
                let amuls: f32[2] = [0.30, 0.96];
                for pass in 0..2 {
                    pb.reset();
                    for k in 0..9 {
                        let tk = seg_u0 + (seg_u1 - seg_u0) * (k / 8.0);
                        let inv = 1.0 - tk;
                        let bx = inv * inv * inv * src_x + 3.0 * inv * inv * tk * mid_x + 3.0 * inv * tk * tk * mid_x + tk * tk * tk * hub_in_x;
                        let by = inv * inv * inv * src_y + 3.0 * inv * inv * tk * src_y + 3.0 * inv * tk * tk * hub_in_y + tk * tk * tk * hub_in_y;
                        let q = kui_ui::point(bx * scale, y_off + by * scale);
                        if k == 0 { pb.move_to(q); } else { pb.line_to(q); }
                    }
                    pb.stroke_into(dl, max(1.5, wmuls[pass] * scale), kgpui::white().with_alpha(pa * amuls[pass]));
                }
            }
        }
    }

    // ── Card Palettes matching upstream light & dark surfaces ──
    let light_card_top = if dark { kgpui::hsla(240.0 / 360.0, 0.05, 0.145, 0.92) } else { kgpui::white().with_alpha(0.86) };
    let light_card_bot = if dark { kgpui::hsla(240.0 / 360.0, 0.05, 0.12, 0.84) } else { kgpui::white().with_alpha(0.56) };
    let light_card_bdr = if dark { kgpui::white().with_alpha(0.13) } else { kgpui::white().with_alpha(0.50) };
    let ghost_top = if dark { kgpui::white().with_alpha(0.11) } else { kgpui::white().with_alpha(0.20) };
    let ghost_bot = if dark { kgpui::white().with_alpha(0.05) } else { kgpui::white().with_alpha(0.10) };
    let ghost_bdr = if dark { kgpui::white().with_alpha(0.09) } else { kgpui::white().with_alpha(0.20) };

    let active_title_c = if dark { kgpui::white().with_alpha(0.93) } else { kgpui::black().with_alpha(0.84) };
    let active_sub_c = if dark { kgpui::white().with_alpha(0.64) } else { kgpui::black().with_alpha(0.45) };
    let ghost_title_c = kgpui::white().with_alpha(0.86);
    let ghost_sub_c = kgpui::white().with_alpha(0.54);

    let badge_bg = if dark { kui_ui::rgb(0x27272b) } else { kgpui::white() };
    let badge_bdr = if dark { kgpui::white().with_alpha(0.11) } else { kgpui::black().with_alpha(0.05) };
    let ghost_badge_bg = if dark { kgpui::hsla(240.0 / 360.0, 0.05, 0.17, 0.52) } else { kgpui::white().with_alpha(0.16) };
    let ghost_badge_bdr = if dark { kgpui::white().with_alpha(0.12) } else { kgpui::white().with_alpha(0.18) };

    // ── Central Kense `Data Analysis` Hub (`left=137, top=479.4, w=642.6, h=158.6`) ──
    let hub_x = 137.0 * scale;
    let hub_y = y_off + 479.4 * scale;
    let hub_w = 642.6 * scale;
    let hub_h = 158.6 * scale;
    let badge_d = max(28.0, 118.6 * scale);
    let pad_in = max(6.0, 20.0 * scale);
    let title_fs = max(11.0, min(24.0, 37.0 * scale));
    let sub_fs = max(10.0, min(21.0, 33.5 * scale));

    let hub_title = if st.hub_title.len > 0 { st.hub_title } else { kui::tr(ui, "Data Analysis", "数据分析中枢") };
    let hub_sub = if st.hub_subtitle.len > 0 { st.hub_subtitle } else { kui::tr(ui, "Centralized Data Processing", "集中式实时数据汇聚与处理") };
    let total_hub_glow = min(1.0, charge_glow + manual_hub_glow);
    let hub_inset = 2.0 * hub_down;

    let hub_el = kui_ui::div(ui)
        .id_u64(hub_id)
        .role(kgpui::Role.Button)
        .aria_label(hub_title)
        .absolute()
        .left(hub_x + hub_inset)
        .top(hub_y + hub_inset * 0.8)
        .w(max(40.0, hub_w - hub_inset * 2.0))
        .h(max(28.0, hub_h - hub_inset * 1.6))
        .rounded_full()
        .pl(max(12.0, 52.0 * scale))
        .pr(pad_in)
        .bg_gradient(light_card_top, light_card_bot, 1.5708)
        .border_1()
        .border_color(light_card_bdr)
        .shadow(kui_ui::box_shadow(
            kgpui::white().with_alpha(total_hub_glow * (if dark { 0.28 } else { 0.62 })),
            kui_ui::point(0.0, 0.0),
            22.0 * scale,
            0.0,
        ))
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_end()
        .gap(max(8.0, 20.0 * scale))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .items_end()
                .gap(max(1.5, 4.0 * scale))
                .child(kui_ui::text_el(ui, hub_title).text_size(title_fs).font_medium().line_height(title_fs*1.15).text_color(active_title_c).whitespace_nowrap().truncate())
                .child(kui_ui::text_el(ui, hub_sub).text_size(sub_fs).line_height(sub_fs*1.15).text_color(active_sub_c).whitespace_nowrap().truncate())
        )
        .child(
            kui_ui::div(ui)
                .size(badge_d)
                .flex_none()
                .rounded_full()
                .bg(badge_bg)
                .border_1()
                .border_color(badge_bdr)
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_integration_mark(ui, "snowflake", true, dark, max(14.0, round(badge_d * 0.56))))
        );

    let a11y = kui::tr(
        ui,
        "Integrations like Slack, Okta, and Snowflake beaming data into the central Kense analysis hub",
        "Slack、Okta、Snowflake 等集成应用沿轨道旋转并向中央 Kense 数据分析中枢传输光束",
    );

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Image)
        .aria_label(if st.label.len > 0 { st.label } else { a11y }).tab_index(0).focus_ring(kui::pro_palette().focus)
        .relative()
        .w_full()
        .overflow_hidden()
        .cursor_pointer()
        .child(backdrop)
        .child(kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices).absolute().left(0.0).top(0.0))
        .child(kui_ui::div(ui).absolute().left(hub_x+hub_inset).top(hub_y+hub_inset*0.8)
            .w(max(40.0,hub_w-hub_inset*2.0)).h(max(28.0,hub_h-hub_inset*1.6)).rounded_full()
            .shadow(kui_ui::box_shadow(kgpui::black().with_alpha(if dark { 0.30 } else { 0.07 }),
                kui_ui::point(0.0,10.0*scale),24.0*scale,0.0)))
        .child(hub_el);

    if st.height > 0.0 { root = root.h(st.height).flex_none(); }
    else { root = root.flex_1().h_full().min_h(auto_h); }

    // ── Visible Integration Orbit Pills (`slot` in `-2..=2`) ──
    let pill_w = 492.6 * scale;
    let pill_h = 158.6 * scale;
    let default_pill_title = kui::tr(ui, "API Integration", "API 集成");

    for si in 0..5 {
        let slot = si - 2;
        let item_idx = (step_idx + 2 + slot) % count;
        let item = st.providers[item_idx];

        let s_f = slot - shift_frac;
        let dx, dy, slot_op = orbit_pill_offset(s_f);
        let center_weight = max(0.0, min(1.0, 1.0 - abs(s_f)));
        let illum = slot_illums[si];
        let down = slot_downs[si];
        let active_mix = max(center_weight, illum);
        let is_center = active_mix > 0.52;

        let press_ix = 2.6 * down * scale * 2.2;
        let press_iy = 1.8 * down * scale * 2.2;
        let hover_lift = -2.2 * illum * (1.0 - down);
        let pill_x = (1020.0 + dx) * scale + press_ix;
        let pill_y = y_off + (479.4 + dy) * scale + hover_lift + press_iy;

        let pill_mid_ny = max(-0.3, min(1.3, (pill_y + pill_h * 0.5) / max(1.0, stage_h)));
        let top_fade = smooth_taper(-0.02, 0.18, pill_mid_ny);
        let bot_fade = 1.0 - smooth_taper(0.65, 0.90, pill_mid_ny);
        let final_op = max(0.0, min(1.0, slot_op * top_fade * bot_fade));
        if final_op <= 0.015 { continue; }

        let mark_px = max(13.0, round(badge_d * 0.54 * (1.0 - 0.06 * down)));
        let top_c = kui::pro_mix_color(ghost_top, light_card_top, active_mix);
        let bot_c = kui::pro_mix_color(ghost_bot, light_card_bot, active_mix);
        let bdr_c = kui::pro_mix_color(ghost_bdr, kui::pro_mix_color(light_card_bdr, kgpui::white().with_alpha(0.85), down * 0.55), active_mix);
        let t_col = kui::pro_mix_color(ghost_title_c, active_title_c, active_mix);
        let s_col = kui::pro_mix_color(ghost_sub_c, active_sub_c, active_mix);
        let b_bg = kui::pro_mix_color(ghost_badge_bg, badge_bg, active_mix);
        let b_bdr = kui::pro_mix_color(ghost_badge_bdr, badge_bdr, active_mix);

        let pid = kui_ui::eid_index(base, 40 + si);
        var pill_el = kui_ui::div(ui)
            .id_u64(pid)
            .role(kgpui::Role.Button)
            .aria_label(item.name)
            .absolute()
            .left(pill_x)
            .top(pill_y)
            .w(max(32.0, pill_w - press_ix * 2.0))
            .h(max(24.0, pill_h - press_iy * 2.0))
            .rounded_full()
            .pl(pad_in)
            .pr(max(12.0, 52.0 * scale))
            .bg_gradient(top_c, bot_c, 1.5708)
            .border_1()
            .border_color(bdr_c)
            .opacity(final_op)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(max(8.0, 20.0 * scale))
            .child(
                kui_ui::div(ui)
                    .size(badge_d)
                    .flex_none()
                    .rounded_full()
                    .bg(b_bg)
                    .border_1()
                    .border_color(b_bdr)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(if item.svg.len > 0 {
                        kui_ui::svg_el(ui,item.svg,mark_px,item.viewbox,if is_center && !dark { kgpui::black() } else { kgpui::white() })
                    } else { render_integration_mark(ui,item.id_str,is_center,dark,mark_px) })
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(max(1.5, 4.0 * scale))
                    .child(kui_ui::text_el(ui, if item.title.len == 0 { default_pill_title } else { item.title }).text_size(title_fs).font_medium().line_height(title_fs*1.15).text_color(t_col).whitespace_nowrap().truncate())
                    .child(kui_ui::text_el(ui, item.name).text_size(sub_fs).line_height(sub_fs*1.15).text_color(s_col).whitespace_nowrap().truncate())
            );

        if active_mix > 0.08 {
            let glow_amt = if slot == 0 { max(charge_glow, illum * 0.65) } else { illum * 0.72 };
            root = root.child(kui_ui::div(ui).absolute().left(pill_x).top(pill_y)
                .w(max(32.0,pill_w-press_ix*2.0)).h(max(24.0,pill_h-press_iy*2.0)).rounded_full().opacity(final_op)
                .shadow(kui_ui::box_shadow(kgpui::black().with_alpha((if dark { 0.30 } else { 0.07 })*active_mix),
                    kui_ui::point(0.0,10.0*scale*active_mix),24.0*scale,0.0)));
            pill_el = pill_el.shadow(kui_ui::box_shadow(
                kgpui::white().with_alpha(glow_amt * (if dark { 0.22 } else { 0.55 })),
                kui_ui::point(0.0, 0.0),
                22.0 * scale,
                0.0,
            ));
        }

        root = root.child(pill_el);
    }

    root
}

var previews: IntegrationFlow[24] = [IntegrationFlow {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let flow .= previews[ui.preview_slot];
    if ui.begin_demo("integration-flow:preview",true) { flow = new(); }
    flow.height = max(520.0,round(ui.viewport_w*1490.0/2400.0));
    flow.render(ui,ui.viewport_w)
}
