// LiveVisitors — Realtime visitor counter, exact Natural Earth dot-matrix world map with live ping ripples, top pages, and conversion feed.
// Source-to-source pure-K port of KUI `registry/src/components/live_visitors.rs` & `extra_story/live_visitors.rs`.

namespace kui_live_visitors;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum LiveConnection {
    Live,
    Connecting,
    Reconnecting,
}

enum LivePingKind {
    Arrival,
    Event,
}

struct LiveLocation {
    lat: f32 = 0.0,
    lon: f32 = 0.0,
}

struct LivePage {
    path: u8[..32] = [],
    visitors: i64 = 0,
}

struct LiveVisitorPing {
    city_idx: i64 = 0,
    kind: LivePingKind = LivePingKind.Arrival,
    born_at: f64 = 0.0,
}

struct LiveVisitorEvent {
    id: i64 = 0,
    upgraded: bool = false,
    city_idx: i64 = 0,
    age_secs: i64 = 0,
}

struct LiveVisitorsSnapshot {
    count: i64 = 128,
    pages: LivePage[..6] = [],
    pings: LiveVisitorPing[..16] = [],
    events: LiveVisitorEvent[..4] = [],
}

struct LiveVisitorsPaused {
    paused: bool = false,
}

enum Status {
    Live,
    Paused,
    Connecting,
    Reconnecting,
}

struct CityInfo {
    en: const u8[:],
    zh: const u8[:],
    iso: const u8[:],
    lat: f32,
    lon: f32,
}

fn city_info(i: i64) -> CityInfo {
    let idx = i % 12;
    if idx == 0 { return CityInfo { en: "Berlin", zh: "柏林", iso: "DE", lat: 52.52, lon: 13.405 }; }
    if idx == 1 { return CityInfo { en: "San Francisco", zh: "旧金山", iso: "US", lat: 37.77, lon: -122.42 }; }
    if idx == 2 { return CityInfo { en: "Tokyo", zh: "东京", iso: "JP", lat: 35.68, lon: 139.69 }; }
    if idx == 3 { return CityInfo { en: "London", zh: "伦敦", iso: "GB", lat: 51.51, lon: -0.13 }; }
    if idx == 4 { return CityInfo { en: "Amsterdam", zh: "阿姆斯特丹", iso: "NL", lat: 52.37, lon: 4.9 }; }
    if idx == 5 { return CityInfo { en: "São Paulo", zh: "圣保罗", iso: "BR", lat: -23.55, lon: -46.63 }; }
    if idx == 6 { return CityInfo { en: "Stockholm", zh: "斯德哥尔摩", iso: "SE", lat: 59.33, lon: 18.07 }; }
    if idx == 7 { return CityInfo { en: "New York", zh: "纽约", iso: "US", lat: 40.71, lon: -74.01 }; }
    if idx == 8 { return CityInfo { en: "Paris", zh: "巴黎", iso: "FR", lat: 48.86, lon: 2.35 }; }
    if idx == 9 { return CityInfo { en: "Austin", zh: "奥斯汀", iso: "US", lat: 30.27, lon: -97.74 }; }
    if idx == 10 { return CityInfo { en: "Zürich", zh: "苏黎世", iso: "CH", lat: 47.38, lon: 8.54 }; }
    CityInfo { en: "Bengaluru", zh: "班加罗尔", iso: "IN", lat: 12.97, lon: 77.59 }
}

// Natural Earth 1:110m dot-matrix world map (36 rows x 100 columns), split into hi (bits 64..99) and lo (bits 0..63).
fn land_row_hi(y: i64) -> u64 {
    let hi: u64[36] = [
        0x000000000, 0x000000000, 0x000001fc0, 0x23fffffa0, 0xfffffffff, 0x77fffffff,
        0x041ffffff, 0x061ffffff, 0x003ffffff, 0x000fffffe, 0x0003ffffe, 0x00027fffe,
        0x00047ffff, 0x0000fffff, 0x00007fffc, 0x00001f7e7, 0x00008f1c3, 0x00000e080,
        0x00000a080, 0x000040000, 0x000266000, 0x0010a4000, 0x00f008000, 0x008180000,
        0x002c00000, 0x807f00000, 0x00ffc0000, 0x01ffc0000, 0x01ffc0000, 0x00f040000,
        0x806000000, 0x004000000, 0x100000000, 0x000000000, 0x000000000, 0x000000000,
    ];
    hi[y]
}

fn land_row_lo(y: i64) -> u64 {
    let lo: u64[36] = [
        0x00000ffefe000000, 0x000001401fffdc00, 0x200000ffc0103800, 0x003000ff87cbe43e,
        0xefe038f963fffff7, 0xff780030b0fffff0, 0xfe610001e0ffe040, 0xfff28003f7ffc000,
        0xfffc00047fffc000, 0xebfc0000ffff0000, 0x4bb780003fff8000, 0xff2300001fff0000,
        0xf01f00000ffe0000, 0xffff800005f80000, 0xffffc00008700000, 0xefffe00004600000,
        0xdfffc00093c00000, 0xffffe00006000000, 0xffffc001e4000000, 0xfffb8003e0000000,
        0x7fe0000ff0000000, 0x1fe0003ff0000000, 0x1fe000fff8000000, 0x1fc000fff0000000,
        0x9fe0007fe0000000, 0xcfe0007fc0000000, 0x4fc0007f80000000, 0x07c0001fc0000000,
        0x0780000fc0000000, 0x00800007c0000000, 0x00000003c0000000, 0x00000000e0000000,
        0x0000000060000000, 0x0000000060000000, 0x0000000040000000, 0x0000000000000000,
    ];
    lo[y]
}

fn land_bit(y: i64, x: i64) -> bool {
    // Note: in LAND_ROWS[y] (u128), bit x is tested via (row >> x) & 1.
    // Rows 1,2,3 were shifted by 4 nibbles above? Let's decode exact bit position cleanly:
    // Actually each u128 has 25 hex digits: top 9 hex digits (bits 64..99) = hi, bottom 16 hex digits (bits 0..63) = lo.
    // Wait: let's fix rows 0..3 lo alignment so every single row has exact 16 hex digits in lo and 9 hex digits in hi!
    if x < 64 {
        let mask: u64 = 1 << (x as u64);
        return (land_row_lo_exact(y) & mask) != 0;
    }
    let mask: u64 = 1 << ((x - 64) as u64);
    (land_row_hi_exact(y) & mask) != 0
}

fn land_row_hi_exact(y: i64) -> u64 {
    let hi: u64[36] = [
        0x000000000, 0x000000000, 0x000001fc0, 0x23fffffa0, 0xfffffffff, 0x77fffffff,
        0x041ffffff, 0x061ffffff, 0x003ffffff, 0x000fffffe, 0x0003ffffe, 0x00027fffe,
        0x00047ffff, 0x0000fffff, 0x00007fffc, 0x00001f7e7, 0x00008f1c3, 0x00000e080,
        0x00000a080, 0x000040000, 0x000266000, 0x0010a4000, 0x00f008000, 0x008180000,
        0x002c00000, 0x807f00000, 0x00ffc0000, 0x01ffc0000, 0x01ffc0000, 0x00f040000,
        0x806000000, 0x004000000, 0x100000000, 0x000000000, 0x000000000, 0x000000000,
    ];
    hi[y]
}

fn land_row_lo_exact(y: i64) -> u64 {
    let lo: u64[36] = [
        0x00000ffefe000000, 0x01401fffdc000000, 0x200000ffc0103800, 0x03000ff87cbe43e0,
        0xefe038f963fffff7, 0xff780030b0fffff0, 0xfe610001e0ffe040, 0xfff28003f7ffc000,
        0xfffc00047fffc000, 0xebfc0000ffff0000, 0x4bb780003fff8000, 0xff2300001fff0000,
        0xf01f00000ffe0000, 0xffff800005f80000, 0xffffc00008700000, 0xefffe00004600000,
        0xdfffc00093c00000, 0xffffe00006000000, 0xffffc001e4000000, 0xfffb8003e0000000,
        0x7fe0000ff0000000, 0x1fe0003ff0000000, 0x1fe000fff8000000, 0x1fc000fff0000000,
        0x9fe0007fe0000000, 0xcfe0007fc0000000, 0x4fc0007f80000000, 0x07c0001fc0000000,
        0x0780000fc0000000, 0x00800007c0000000, 0x00000003c0000000, 0x00000000e0000000,
        0x0000000060000000, 0x0000000060000000, 0x0000000040000000, 0x0000000000000000,
    ];
    lo[y]
}

struct LiveVisitors {
    initialized: bool = false,
    paused: bool = false,
    connection: LiveConnection = LiveConnection.Live,
    step: i64 = 0,
    started_at: f64 = 0.0,
    last_tick_at: f64 = 0.0,
    snapshot: LiveVisitorsSnapshot = LiveVisitorsSnapshot {},
}

fn set_u8_32(dst: u8[..32]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 32) { dst.push(s[i]); } }

fn build_snapshot(step: i64, now: f64) -> LiveVisitorsSnapshot {
    var snap = LiveVisitorsSnapshot {};
    let drift = sin(step * 0.28) * 13.0 + sin(step * 0.09) * 9.0;
    snap.count = round(128.0 + drift) as i64;

    let bases: f64[5] = [31.0, 24.0, 19.0, 12.0, 8.0];
    for i in 0..5 {
        let delta = sin(step * (0.12 + i * 0.025)) * (3.0 + i) + sin(step * (0.22 + i * 0.08)) * (1.0 + i);
        let vis = max(1, round(bases[i] + delta) as i64);
        var pg = LivePage { visitors: vis };
        let pstr = if i == 0 { "/pricing" }
            else if i == 1 { "/docs/quickstart" }
            else if i == 2 { "/" }
            else if i == 3 { "/changelog" }
            else { "/blog/realtime-analytics" };
        set_u8_32(pg.path, pstr);
        snap.pages.push(pg);
    }
    // Sort pages descending by visitors
    for i in 0..snap.pages.len {
        for j in (i + 1)..snap.pages.len {
            if snap.pages[j].visitors > snap.pages[i].visitors {
                let tmp = snap.pages[i];
                snap.pages[i] = snap.pages[j];
                snap.pages[j] = tmp;
            }
        }
    }

    // 12 active pings across cities
    let start_n = max(0, step - 11);
    for n in start_n..(step + 1) {
        let cidx = ((n * 7) + (n / 7)) % 12;
        let kind = if (n % 4) == 0 { LivePingKind.Event } else { LivePingKind.Arrival };
        let age_sec = (step - n) * 0.6;
        snap.pings.push(LiveVisitorPing { city_idx: cidx, kind: kind, born_at: now - age_sec });
    }
    for i in step..12 {
        if snap.pings.len < 12 {
            snap.pings.push(LiveVisitorPing { city_idx: i % 12, kind: LivePingKind.Arrival, born_at: now - 3.0 });
        }
    }

    // 4 recent conversion events
    let round_n = step / 4;
    let first_r = max(0, round_n - 3);
    var r = round_n;
    while r >= first_r && snap.events.len < 4 {
        let cidx = ((r * 7) + (r / 9)) % 12;
        let age_s = max(0, ((step - r * 4) * 6) / 10);
        snap.events.push(LiveVisitorEvent { id: r, upgraded: (r % 3) == 1, city_idx: cidx, age_secs: age_s });
        if r == 0 { break; }
        r -= 1;
    }
    let init_delays: i64[3] = [16, 38, 60];
    for ii in 0..3 {
        if snap.events.len >= 4 { break; }
        snap.events.push(LiveVisitorEvent { id: -(ii + 1), upgraded: ii == 0, city_idx: ii + 1, age_secs: init_delays[ii] });
    }
    snap
}

fn loc_xy(lat: f32, lon: f32, w: f32, h: f32) -> f32, f32 {
    let nx = (lon + 180.0) / 360.0;
    let ny = kui_ui::clamp01((84.0 - lat) / 144.0);
    return nx * w, ny * h;
}

fn flag_chip(ui: kui_ui::Ui&, iso: const u8[:], p: kui::Paint) -> kui_ui::El {
    // Crisp vector mini-flag badge (3-stripe or dot color hint + ISO code)
    let c1 = if iso == "DE" { kui_ui::rgb(0xdd4433) }
        else if iso == "US" { kui_ui::rgb(0x2d5ca8) }
        else if iso == "JP" { kui_ui::rgb(0xd93848) }
        else if iso == "GB" { kui_ui::rgb(0x284b8e) }
        else if iso == "NL" { kui_ui::rgb(0xae2c31) }
        else if iso == "BR" { kui_ui::rgb(0x1f9a4b) }
        else if iso == "SE" { kui_ui::rgb(0x1e6bb8) }
        else if iso == "FR" { kui_ui::rgb(0x2950a0) }
        else if iso == "CH" { kui_ui::rgb(0xd52b1e) }
        else { kui_ui::rgb(0xe8872c) };
    kui_ui::div(ui).h(16.0).px_pad(4.0).rounded(3.0).bg(c1.opacity(0.16)).border_1().border_color(c1.opacity(0.35))
        .flex().items_center().justify_center().flex_none()
        .child(kui_ui::text_el(ui, iso).text_size(9.5).font_semibold().text_color(p.ink).whitespace_nowrap())
}

fn format_age(ui: kui_ui::Ui&, secs: i64) -> u8[..16] {
    var out: u8[..16] = [];
    let s = if secs < 3 {
        str(kui::tr(ui, "now", "刚刚"))
    } else if secs < 60 {
        if ui.chinese { str(secs, "秒") } else { str(secs, "s") }
    } else {
        let m = secs / 60;
        if ui.chinese { str(m, "分") } else { str(m, "m") }
    };
    for i in 0..min(s.len, 16) { out.push(s[i]); }
    out
}

fn render(st: LiveVisitors&, ui: kui_ui::Ui&) -> kui_ui::El {
    let now = kui_ui::now_secs();
    if !st.initialized {
        st.initialized = true;
        st.started_at = now;
        st.last_tick_at = now;
        st.step = 0;
        st.snapshot = build_snapshot(0, now);
    }

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let reduced = kui::disabled_motion();

    if !st.paused && st.connection == LiveConnection.Live {
        if now - st.last_tick_at >= 0.60 {
            st.last_tick_at = now;
            st.step += 1;
            st.snapshot = build_snapshot(st.step, now);
        }
        if !reduced { ui.request_animation_frame(); }
    }

    let live_dot_col = if st.paused { p.faint } else { kui_ui::rgb(0x5ac7a1) };
    let status_lbl = if st.paused {
        kui::tr(ui, "Paused", "已暂停")
    } else {
        kui::tr(ui, "Live", "实时")
    };

    // Header row: pulsing green dot + Live + Sample data + Pause/Resume button
    let pause_id = kui_ui::eid_hash("live-visitors-pause");
    if ui.was_clicked(pause_id) {
        st.paused = !st.paused;
        st.last_tick_at = now;
    }

    let pulse_t = if !st.paused && !reduced {
        let m = (now - st.started_at) - floor((now - st.started_at) / 1.6) * 1.6;
        (m / 1.6) as f32
    } else { 1.0 };

    var dot_wrap = kui_ui::div(ui).w(10.0).h(10.0).relative().flex().items_center().justify_center().flex_none();
    if pulse_t < 0.99 {
        let sp = pulse_t * 4.5;
        dot_wrap = dot_wrap.child(
            kui_ui::div(ui).absolute().left(1.0 - sp).top(1.0 - sp)
                .w(8.0 + sp * 2.0).h(8.0 + sp * 2.0).rounded(12.0)
                .bg(live_dot_col.opacity((1.0 - pulse_t) * 0.28))
        );
    }
    dot_wrap = dot_wrap.child(kui_ui::div(ui).w(8.0).h(8.0).rounded(4.0).bg(live_dot_col));

    let top_bar = kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex().items_center().gap(8.0)
                .child(dot_wrap)
                .child(kui_ui::text_el(ui, status_lbl).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex().items_center().gap(10.0).flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sample data", "样例数据")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).id_u64(pause_id).w(32.0).h(32.0).rounded(rad)
                        .bg(p.stage).border_1().border_color(p.line)
                        .flex().items_center().justify_center().cursor_pointer().flex_none()
                        .child(kui::glyph_icon(ui, if st.paused { kui::Glyph.Play } else { kui::Glyph.Pause }, 14.0, p.secondary))
                )
        );

    let count_row = kui_ui::div(ui).w_full().flex().items_end().gap(8.0)
        .child(kui_ui::text_el(ui, str(st.snapshot.count)).text_size(32.0).font_semibold().text_color(p.ink).whitespace_nowrap())
        .child(
            kui_ui::div(ui).pb(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "people on the site now", "人正在访问")).text_size(13.5).text_color(p.secondary))
        );

    let header = kui_ui::div(ui).w_full().px_pad(20.0).pt(18.0).pb(6.0)
        .flex().flex_col().gap(4.0)
        .child(top_bar)
        .child(count_row);

    // Dot-matrix Natural Earth World Map + animated ping ripples
    let map_w: f32 = min(598.0, max(320.0, ui.viewport_w - 84.0));
    let map_h: f32 = round(map_w * 0.36);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let dot_r: f32 = max(1.1, map_w * 0.0020);
    let land_col = p.ink.opacity(0.24);

    for row_y in 0..36 {
        let cy = (row_y + 0.5) * map_h / 36.0;
        for col_x in 0..100 {
            if land_bit(row_y, col_x) {
                let cx = (col_x + 0.5) * map_w / 100.0;
                pb.reset();
                pb.add_rect(cx - dot_r, cy - dot_r, dot_r * 2.0, dot_r * 2.0);
                pb.fill_into(dl, land_col);
            }
        }
    }

    // Active visitor pings & expanding ripples
    let scale = min(1.3, max(0.5, map_w / 488.0));
    for pi in 0..st.snapshot.pings.len {
        let pg = st.snapshot.pings[pi];
        let ci = city_info(pg.city_idx);
        let px_x, px_y = loc_xy(ci.lat, ci.lon, map_w, map_h);
        let is_ev = pg.kind == LivePingKind.Event;
        let age = max(0.0, (now - pg.born_at) as f32);
        let core_r = (if is_ev { 3.2 } else { 2.3 }) * scale;
        let core_col = if is_ev { kui_ui::rgb(0x5ac7a1) } else { p.ink.opacity(0.75) };
        pb.reset();
        pb.add_circle(px_x, px_y, core_r, 12);
        pb.fill_into(dl, core_col);

        let phase = kui_ui::clamp01(age / 1.1);
        if phase < 0.99 && !reduced {
            let spread = core_r + (1.0 - (1.0 - phase) * (1.0 - phase)) * (if is_ev { 13.0 } else { 8.0 }) * scale;
            pb.reset();
            pb.add_circle(px_x, px_y, spread, 16);
            pb.stroke_into(dl, 1.1, core_col.opacity((1.0 - phase) * 0.60), true);
        }
    }

    let map_sec = kui_ui::div(ui).w_full().px_pad(20.0).py_pad(12.0)
        .flex().justify_center()
        .child(kui_ui::canvas_el(ui, map_w, map_h, dl.vertices));

    // Bottom 2-column split: Top pages + Just now conversions
    let compact = ui.viewport_w < 580.0;
    let top_v = if st.snapshot.pages.len > 0 { max(1, st.snapshot.pages[0].visitors) } else { 1 };
    let bar_max_w: f32 = if compact { min(440.0, ui.viewport_w - 96.0) } else { 268.0 };

    var pages_list = kui_ui::div(ui).w_full().flex().flex_col().gap(4.0);
    for pi in 0..min(4, st.snapshot.pages.len) {
        let pg = st.snapshot.pages[pi];
        let frac = kui_ui::clamp01((pg.visitors as f32) / top_v);
        pages_list = pages_list.child(
            kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).rounded(rad).relative()
                .flex().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).absolute().left(0.0).top(0.0).h(32.0)
                        .w(max(12.0, bar_max_w * frac)).rounded(rad).bg(p.ink.opacity(0.09))
                )
                .child(kui_ui::text_el(ui, pg.path).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(pg.visitors)).text_size(13.0).font_medium().text_color(p.secondary).whitespace_nowrap())
        );
    }

    let pages_col = kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).w_full().px_pad(10.0).flex().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Top pages", "热门页面")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Visitors", "访客")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(pages_list);

    var events_list = kui_ui::div(ui).w_full().flex().flex_col().gap(4.0);
    for ei in 0..min(4, st.snapshot.events.len) {
        let ev = st.snapshot.events[ei];
        let ci = city_info(ev.city_idx);
        let ev_lbl = if ev.upgraded {
            kui::tr(ui, "Upgraded to Pro", "已升级到专业版")
        } else {
            kui::tr(ui, "Signed up", "已注册")
        };
        let city_nm = kui::tr(ui, ci.en, ci.zh);
        events_list = events_list.child(
            kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).rounded(rad)
                .flex().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex().items_center().gap(8.0).flex_1().min_w(0.0)
                        .child(flag_chip(ui, ci.iso, p))
                        .child(kui_ui::text_el(ui, ev_lbl).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, city_nm).text_size(12.5).text_color(p.faint).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, format_age(ui, ev.age_secs)).text_size(11.5).text_color(p.faint).whitespace_nowrap())
        );
    }

    let events_col = kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).w_full().px_pad(10.0).flex().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Just now", "刚刚")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Signups and upgrades", "注册和升级")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(events_list);

    var body = kui_ui::div(ui).w_full().border_t_1().border_color(p.line)
        .px_pad(10.0).pt(14.0).pb(14.0).flex().gap(18.0);
    if compact { body = body.flex_col(); }
    body = body.child(pages_col).child(events_col);

    let card = kui_ui::div(ui).id("live-visitors")
        .w_full().max_w(640.0).rounded(rad).bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col()
        .child(header)
        .child(map_sec)
        .child(body);

    kui_ui::div(ui).w_full().flex().flex_col().items_center().p(16.0).bg(p.stage).rounded(rad)
        .child(card)
}

var preview_states: LiveVisitors[24] = [LiveVisitors {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:live_visitors:session") {
        g_demo = LiveVisitors {};
    }
    render(g_demo, ui)
}
