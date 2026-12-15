// BrandRegionsScreen — Regional AI search visibility screen with interactive 175-country
// choropleth world map, continent zoom presets, measure/period/dimension filters,
// centroid-anchored inspection cards, measured-anchor popovers, keyboard navigation,
// loading skeletons, and empty states inside full AppShell or standalone mode.
// 1:1 source-level pure-K port of KUI registry/src/components/brand_regions.rs.

namespace kui_brand_regions;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.svg;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

// --- Inline Hugeicons & Country Flag SVG Constants (1:1 with brand_regions.rs) ---

let TAG_ICON_SVG: const u8[:] = "<circle cx=\"17.5\" cy=\"6.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M2.77423 11.1439C1.77108 12.2643 1.7495 13.9546 2.67016 15.1437C4.49711 17.5033 6.49674 19.5029 8.85633 21.3298C10.0454 22.2505 11.7357 22.2289 12.8561 21.2258C15.8979 18.5022 18.6835 15.6559 21.3719 12.5279C21.6377 12.2187 21.8039 11.8397 21.8412 11.4336C22.0062 9.63798 22.3452 4.46467 20.9403 3.05974C19.5353 1.65481 14.362 1.99377 12.5664 2.15876C12.1603 2.19608 11.7813 2.36233 11.472 2.62811C8.34412 5.31646 5.49781 8.10211 2.77423 11.1439Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7.00002 14.0002L10 17.0002\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let HASH_ICON_SVG: const u8[:] = "<path d=\"M7 3V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 3V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M21 7L3 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M21 17L3 17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let LAYERS_ICON_SVG: const u8[:] = "<path d=\"M8.64298 3.14559L6.93816 3.93362C4.31272 5.14719 3 5.75397 3 6.75C3 7.74603 4.31272 8.35281 6.93817 9.56638L8.64298 10.3544C10.2952 11.1181 11.1214 11.5 12 11.5C12.8786 11.5 13.7048 11.1181 15.357 10.3544L17.0618 9.56638C19.6873 8.35281 21 7.74603 21 6.75C21 5.75397 19.6873 5.14719 17.0618 3.93362L15.357 3.14559C13.7048 2.38186 12.8786 2 12 2C11.1214 2 10.2952 2.38186 8.64298 3.14559Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.788 11.0972C20.9293 11.2959 21 11.5031 21 11.7309C21 12.7127 19.6873 13.3109 17.0618 14.5072L15.357 15.284C13.7048 16.0368 12.8786 16.4133 12 16.4133C11.1214 16.4133 10.2952 16.0368 8.64298 15.284L6.93817 14.5072C4.31272 13.3109 3 12.7127 3 11.7309C3 11.5031 3.07067 11.2959 3.212 11.0972\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.3767 16.2661C20.7922 16.5971 21 16.927 21 17.3176C21 18.2995 19.6873 18.8976 17.0618 20.0939L15.357 20.8707C13.7048 21.6236 12.8786 22 12 22C11.1214 22 10.2952 21.6236 8.64298 20.8707L6.93817 20.0939C4.31272 18.8976 3 18.2995 3 17.3176C3 16.927 3.20778 16.5971 3.62334 16.2661\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let LOCATION_PIN_SVG: const u8[:] = "<path d=\"M13.6177 21.367C13.1841 21.773 12.6044 22 12.0011 22C11.3978 22 10.8182 21.773 10.3845 21.367C6.41302 17.626 1.09076 13.4469 3.68627 7.37966C5.08963 4.09916 8.45834 2 12.0011 2C15.5439 2 18.9126 4.09916 20.316 7.37966C22.9082 13.4393 17.599 17.6389 13.6177 21.367Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M15.5 11C15.5 12.933 13.933 14.5 12 14.5C10.067 14.5 8.5 12.933 8.5 11C8.5 9.067 10.067 7.5 12 7.5C13.933 7.5 15.5 9.067 15.5 11Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";

let AI_BUBBLE_SVG: const u8[:] = "<path d=\"M14.1706 20.8905C18.3536 20.6125 21.6856 17.2332 21.9598 12.9909C22.0134 12.1607 22.0134 11.3009 21.9598 10.4707C21.6856 6.22838 18.3536 2.84913 14.1706 2.57107C12.7435 2.47621 11.2536 2.47641 9.8294 2.57107C5.64639 2.84913 2.31441 6.22838 2.04024 10.4707C1.98659 11.3009 1.98659 12.1607 2.04024 12.9909C2.1401 14.536 2.82343 15.9666 3.62791 17.1746C4.09501 18.0203 3.78674 19.0758 3.30021 19.9978C2.94941 20.6626 2.77401 20.995 2.91484 21.2351C3.05568 21.4752 3.37026 21.4829 3.99943 21.4982C5.24367 21.5285 6.08268 21.1757 6.74868 20.6846C7.1264 20.4061 7.31527 20.2668 7.44544 20.2508C7.5756 20.2348 7.83177 20.3403 8.34401 20.5513C8.8044 20.7409 9.33896 20.8579 9.8294 20.8905C11.2536 20.9852 12.7435 20.9854 14.1706 20.8905Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.5 15L9.34189 9.47434C9.43631 9.19107 9.7014 9 10 9C10.2986 9 10.5637 9.19107 10.6581 9.47434L12.5 15M15.5 9V15M8.5 13H11.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

// Exact Rust SVG path data for iconic flag emblems (20x14 viewBox)
let FLAG_CN_STAR_D: const u8[:] = "M4 2.2l.8 2.3h2.4l-1.9 1.4.7 2.3L4 6.8 2 8.2l.7-2.3L.8 4.5h2.4z";
let FLAG_BR_DIAMOND_D: const u8[:] = "M10 1.8L18 7l-8 5.2L2 7z";
let FLAG_CH_CROSS_D: const u8[:] = "M8.8 3h2.4v2.8H14v2.4h-2.8V11H8.8V8.2H6V5.8h2.8z";
let FLAG_CA_LEAF_D: const u8[:] = "M10 3.2l.9 1.7 1.2-.4-.4 2.3 1.4-.6-.4 1.6 1-.2-1.6 1.6.2.9-2.3-.3V12h-.4V9.8l-2.3.3.2-.9-1.6-1.6 1 .2-.4-1.6 1.4.6-.4-2.3 1.2.4z";

let FLAG_US_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#fff\"/><rect y=\"0\" width=\"20\" height=\"1.08\" fill=\"#b22234\"/><rect y=\"2\" width=\"20\" height=\"1.08\" fill=\"#b22234\"/><rect y=\"4\" width=\"20\" height=\"1.08\" fill=\"#b22234\"/><rect y=\"6\" width=\"20\" height=\"1.08\" fill=\"#b22234\"/><rect y=\"8\" width=\"20\" height=\"1.08\" fill=\"#b22234\"/><rect y=\"10\" width=\"20\" height=\"1.08\" fill=\"#b22234\"/><rect y=\"12\" width=\"20\" height=\"1.08\" fill=\"#b22234\"/><rect width=\"9\" height=\"7.5\" fill=\"#3c3b6e\"/></svg>";
let FLAG_AR_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#74acdf\"/><rect y=\"4.67\" width=\"20\" height=\"4.67\" fill=\"#fff\"/><circle cx=\"10\" cy=\"7\" r=\"1.4\" fill=\"#f6b40e\"/></svg>";
let FLAG_MX_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"6.67\" height=\"14\" fill=\"#006847\"/><rect x=\"6.67\" width=\"6.67\" height=\"14\" fill=\"#fff\"/><rect x=\"13.33\" width=\"6.67\" height=\"14\" fill=\"#ce1126\"/><circle cx=\"10\" cy=\"7\" r=\"1.3\" fill=\"#8c6b3a\"/></svg>";
let FLAG_CN_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#de2910\"/><path d=\"M4 2.2l.8 2.3h2.4l-1.9 1.4.7 2.3L4 6.8 2 8.2l.7-2.3L.8 4.5h2.4z\" fill=\"#ffde00\"/></svg>";
let FLAG_IN_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"4.67\" fill=\"#ff9933\"/><rect y=\"4.67\" width=\"20\" height=\"4.67\" fill=\"#fff\"/><rect y=\"9.33\" width=\"20\" height=\"4.67\" fill=\"#138808\"/><circle cx=\"10\" cy=\"7\" r=\"1.4\" fill=\"none\" stroke=\"#000080\" stroke-width=\"0.6\"/></svg>";
let FLAG_ES_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#aa151b\"/><rect y=\"3.5\" width=\"20\" height=\"7\" fill=\"#f1bf00\"/></svg>";
let FLAG_DE_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"4.67\" fill=\"#1f1f1f\"/><rect y=\"4.67\" width=\"20\" height=\"4.67\" fill=\"#dd0000\"/><rect y=\"9.33\" width=\"20\" height=\"4.67\" fill=\"#ffce00\"/></svg>";
let FLAG_LK_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#ffbe29\"/><rect x=\"1\" y=\"1\" width=\"2.6\" height=\"12\" fill=\"#00534e\"/><rect x=\"3.6\" y=\"1\" width=\"2.6\" height=\"12\" fill=\"#eb7400\"/><rect x=\"7\" y=\"1\" width=\"12\" height=\"12\" fill=\"#8d153a\"/></svg>";
let FLAG_TH_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#a51931\"/><rect y=\"2.33\" width=\"20\" height=\"9.33\" fill=\"#f4f5f8\"/><rect y=\"4.67\" width=\"20\" height=\"4.67\" fill=\"#2d2a4a\"/></svg>";
let FLAG_BR_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#009c3b\"/><path d=\"M10 1.8 18 7l-8 5.2L2 7z\" fill=\"#ffdf00\"/><circle cx=\"10\" cy=\"7\" r=\"2.7\" fill=\"#002776\"/></svg>";
let FLAG_CH_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#d52b1e\"/><path d=\"M8.8 3h2.4v2.8H14v2.4h-2.8V11H8.8V8.2H6V5.8h2.8z\" fill=\"#fff\"/></svg>";
let FLAG_GB_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#012169\"/><path d=\"M0 0 20 14M20 0 0 14\" stroke=\"#fff\" stroke-width=\"2.8\"/><path d=\"M0 0 20 14M20 0 0 14\" stroke=\"#c8102e\" stroke-width=\"1\"/><path d=\"M10 0v14M0 7h20\" stroke=\"#fff\" stroke-width=\"4.2\"/><path d=\"M10 0v14M0 7h20\" stroke=\"#c8102e\" stroke-width=\"2.4\"/></svg>";
let FLAG_FR_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"6.67\" height=\"14\" fill=\"#002395\"/><rect x=\"6.67\" width=\"6.67\" height=\"14\" fill=\"#fff\"/><rect x=\"13.33\" width=\"6.67\" height=\"14\" fill=\"#ed2939\"/></svg>";
let FLAG_JP_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#fff\"/><circle cx=\"10\" cy=\"7\" r=\"3.6\" fill=\"#bc002d\"/></svg>";
let FLAG_CA_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#fff\"/><rect width=\"5\" height=\"14\" fill=\"#d80621\"/><rect x=\"15\" width=\"5\" height=\"14\" fill=\"#d80621\"/><path d=\"M10 3.2l.9 1.7 1.2-.4-.4 2.3 1.4-.6-.4 1.6 1-.2-1.6 1.6.2.9-2.3-.3V12h-.4V9.8l-2.3.3.2-.9-1.6-1.6 1 .2-.4-1.6 1.4.6-.4-2.3 1.2.4z\" fill=\"#d80621\"/></svg>";
let FLAG_AU_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" fill=\"#012169\"/><path d=\"M0 0 9 7M9 0 0 7\" stroke=\"#fff\" stroke-width=\"1.4\"/><path d=\"M4.5 0v7M0 3.5h9\" stroke=\"#fff\" stroke-width=\"2\"/><path d=\"M4.5 0v7M0 3.5h9\" stroke=\"#c8102e\" stroke-width=\"1\"/><circle cx=\"4.5\" cy=\"11\" r=\"0.8\" fill=\"#fff\"/><circle cx=\"15\" cy=\"3\" r=\"0.8\" fill=\"#fff\"/><circle cx=\"17.5\" cy=\"6.5\" r=\"0.8\" fill=\"#fff\"/><circle cx=\"13\" cy=\"8\" r=\"0.8\" fill=\"#fff\"/><circle cx=\"15.5\" cy=\"11.5\" r=\"0.8\" fill=\"#fff\"/></svg>";

let TAG_OPTIONS: (const u8[:])[3] = ["Branded", "Competitors", "Pricing"];
let TOPIC_OPTIONS: (const u8[:])[3] = ["AI visibility", "SEO tools", "Content"];
let PLATFORM_OPTIONS: (const u8[:])[4] = ["ChatGPT", "Perplexity", "Gemini", "Claude"];

// --- Buffer & Key Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    var n = min(s.len, 16);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    var n = min(s.len, 32);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn ascii_lower16(s: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = min(s.len, 16);
    for i in 0..n {
        let b = s[i];
        out.push(if b >= 'A' && b <= 'Z' { b + 32 } else { b });
    }
    out
}

// --- Public Enums & Data Structures (1:1 Rust Parity) ---

// Top brand insight tabs in BrandRegionsScreen.
enum BrandRegionsTab {
    Visibility,
    Sentiment,
    Topics,
    Platforms,
    Regions,
    Shopping,
    Citations,
}

fn tab_all() -> BrandRegionsTab[7] {
    [
        BrandRegionsTab.Visibility,
        BrandRegionsTab.Sentiment,
        BrandRegionsTab.Topics,
        BrandRegionsTab.Platforms,
        BrandRegionsTab.Regions,
        BrandRegionsTab.Shopping,
        BrandRegionsTab.Citations,
    ]
}

fn tab_index(tab: BrandRegionsTab) -> i64 {
    match tab {
        Visibility => 0,
        Sentiment => 1,
        Topics => 2,
        Platforms => 3,
        Regions => 4,
        Shopping => 5,
        Citations => 6,
    }
}

fn tab_from_index(idx: i64) -> BrandRegionsTab {
    let m = ((idx % 7) + 7) % 7;
    if m == 0 { return BrandRegionsTab.Visibility; }
    if m == 1 { return BrandRegionsTab.Sentiment; }
    if m == 2 { return BrandRegionsTab.Topics; }
    if m == 3 { return BrandRegionsTab.Platforms; }
    if m == 4 { return BrandRegionsTab.Regions; }
    if m == 5 { return BrandRegionsTab.Shopping; }
    BrandRegionsTab.Citations
}

fn tab_slug(tab: BrandRegionsTab) -> const u8[:] {
    match tab {
        Visibility => "visibility",
        Sentiment => "sentiment",
        Topics => "topics",
        Platforms => "platforms",
        Regions => "regions",
        Shopping => "shopping",
        Citations => "citations",
    }
}

fn tab_label(ui: const kui_ui::Ui&, tab: BrandRegionsTab) -> const u8[:] {
    match tab {
        Visibility => kui::tr(ui, "Visibility", "可见度"),
        Sentiment => kui::tr(ui, "Sentiment", "情感倾向"),
        Topics => kui::tr(ui, "Topics", "主题"),
        Platforms => kui::tr(ui, "Platforms", "平台"),
        Regions => kui::tr(ui, "Regions", "国家与地区"),
        Shopping => kui::tr(ui, "Shopping", "购物推荐"),
        Citations => kui::tr(ui, "Citations", "引用来源"),
    }
}

// Time window pills on the BrandRegionsScreen toolbar.
enum BrandRegionsPeriod {
    Days7,
    Days15,
    Days30,
    Custom,
}

fn period_all() -> BrandRegionsPeriod[4] {
    [
        BrandRegionsPeriod.Days7,
        BrandRegionsPeriod.Days15,
        BrandRegionsPeriod.Days30,
        BrandRegionsPeriod.Custom,
    ]
}

fn period_index(per: BrandRegionsPeriod) -> i64 {
    match per {
        Days7 => 0,
        Days15 => 1,
        Days30 => 2,
        Custom => 3,
    }
}

fn period_from_index(idx: i64) -> BrandRegionsPeriod {
    let m = ((idx % 4) + 4) % 4;
    if m == 0 { return BrandRegionsPeriod.Days7; }
    if m == 1 { return BrandRegionsPeriod.Days15; }
    if m == 2 { return BrandRegionsPeriod.Days30; }
    BrandRegionsPeriod.Custom
}

fn period_slug(per: BrandRegionsPeriod) -> const u8[:] {
    match per {
        Days7 => "7d",
        Days15 => "15d",
        Days30 => "30d",
        Custom => "custom",
    }
}

fn period_label(ui: const kui_ui::Ui&, per: BrandRegionsPeriod) -> const u8[:] {
    match per {
        Days7 => "7d",
        Days15 => "15d",
        Days30 => "30d",
        Custom => kui::tr(ui, "Custom", "自定义"),
    }
}

fn period_scale_factor(per: BrandRegionsPeriod) -> f32 {
    match per {
        Days7 => 1.0,
        Days15 => 0.94,
        Days30 => 0.88,
        Custom => 0.90,
    }
}

// Active regional metric shaded on the world map and ranked in the side list.
enum BrandRegionsMeasure {
    Visibility,
    ShareOfVoice,
    Sentiment,
}

fn measure_all() -> BrandRegionsMeasure[3] {
    [
        BrandRegionsMeasure.Visibility,
        BrandRegionsMeasure.ShareOfVoice,
        BrandRegionsMeasure.Sentiment,
    ]
}

fn measure_index(m: BrandRegionsMeasure) -> i64 {
    match m {
        Visibility => 0,
        ShareOfVoice => 1,
        Sentiment => 2,
    }
}

fn measure_from_index(idx: i64) -> BrandRegionsMeasure {
    let m = ((idx % 3) + 3) % 3;
    if m == 0 { return BrandRegionsMeasure.Visibility; }
    if m == 1 { return BrandRegionsMeasure.ShareOfVoice; }
    BrandRegionsMeasure.Sentiment
}

fn measure_slug(m: BrandRegionsMeasure) -> const u8[:] {
    match m {
        Visibility => "visibility",
        ShareOfVoice => "sov",
        Sentiment => "sentiment",
    }
}

fn measure_short_label(ui: const kui_ui::Ui&, m: BrandRegionsMeasure) -> const u8[:] {
    match m {
        Visibility => kui::tr(ui, "Visibility", "可见度"),
        ShareOfVoice => kui::tr(ui, "Share of Voice", "声量占比"),
        Sentiment => kui::tr(ui, "Sentiment", "情感度"),
    }
}

fn measure_long_label(ui: const kui_ui::Ui&, m: BrandRegionsMeasure) -> const u8[:] {
    match m {
        Visibility => kui::tr(ui, "Visibility", "可见度"),
        ShareOfVoice => kui::tr(ui, "Share of voice", "声量占比"),
        Sentiment => kui::tr(ui, "Positive sentiment", "正面情感度"),
    }
}

fn measure_upper_label(ui: const kui_ui::Ui&, m: BrandRegionsMeasure) -> const u8[:] {
    match m {
        Visibility => kui::tr(ui, "VISIBILITY", "可见度"),
        ShareOfVoice => kui::tr(ui, "SHARE OF VOICE", "声量占比"),
        Sentiment => kui::tr(ui, "POSITIVE SENTIMENT", "正面情感度"),
    }
}

// Geographic viewport preset in the "Chart config" menu.
enum BrandMapZoom {
    World,
    Americas,
    Europe,
    Asia,
}

fn zoom_all() -> BrandMapZoom[4] {
    [
        BrandMapZoom.World,
        BrandMapZoom.Americas,
        BrandMapZoom.Europe,
        BrandMapZoom.Asia,
    ]
}

fn zoom_index(z: BrandMapZoom) -> i64 {
    match z {
        World => 0,
        Americas => 1,
        Europe => 2,
        Asia => 3,
    }
}

fn zoom_slug(z: BrandMapZoom) -> const u8[:] {
    match z {
        World => "world",
        Americas => "americas",
        Europe => "europe",
        Asia => "asia",
    }
}

fn zoom_label(ui: const kui_ui::Ui&, z: BrandMapZoom) -> const u8[:] {
    match z {
        World => kui::tr(ui, "World", "全球"),
        Americas => kui::tr(ui, "Americas", "美洲"),
        Europe => kui::tr(ui, "Europe", "欧洲"),
        Asia => kui::tr(ui, "Asia", "亚洲"),
    }
}

fn zoom_view_box(z: BrandMapZoom) -> f32[4] {
    match z {
        World => [0.0, 0.0, 1000.0, 440.0],
        Americas => [130.0, 15.0, 313.0, 431.0],
        Europe => [435.0, 17.0, 182.0, 104.0],
        Asia => [634.0, 54.0, 286.0, 237.0],
    }
}

// Active floating popover menu.
enum OpenPopover {
    None,
    More,
    Tags,
    Topics,
    Platforms,
    ChartConfig,
}

enum HoverSource {
    None,
    Map,
    List,
    Key,
}

// Point-change deltas (percentage points vs. prior period) for a BrandRegionRow.
struct BrandRegionDeltas {
    visibility: f32 = 0.0,
    sov: f32 = 0.0,
    sentiment: f32 = 0.0,
}

fn deltas_new(visibility: f32, sov: f32, sentiment: f32) -> BrandRegionDeltas {
    BrandRegionDeltas { visibility: visibility, sov: sov, sentiment: sentiment }
}

fn get(d: BrandRegionDeltas, measure: BrandRegionsMeasure) -> f32 {
    match measure {
        Visibility => d.visibility,
        ShareOfVoice => d.sov,
        Sentiment => d.sentiment,
    }
}

// Regional AI answer metrics for one country (id is ISO 3166-1 numeric code, e.g. "840").
struct BrandRegionRow {
    id: u8[..16] = [],
    name: u8[..64] = [],
    flag: u8[..16] = [],
    visibility: f32 = 0.0,
    sov: f32 = 0.0,
    sentiment: f32 = 0.0,
    change: BrandRegionDeltas = BrandRegionDeltas {},
}

fn region_row_new(
    id: const u8[:],
    name: const u8[:],
    flag: const u8[:],
    visibility: f32,
    sov: f32,
    sentiment: f32,
    change: BrandRegionDeltas,
) -> BrandRegionRow {
    BrandRegionRow {
        id: buf16(id),
        name: buf64(name),
        flag: buf16(flag),
        visibility: visibility,
        sov: sov,
        sentiment: sentiment,
        change: change,
    }
}

fn metric(r: const BrandRegionRow&, measure: BrandRegionsMeasure) -> f32 {
    match measure {
        Visibility => r.visibility,
        ShareOfVoice => r.sov,
        Sentiment => r.sentiment,
    }
}

// Typed events emitted by BrandRegionsScreen (all 9 Rust variants).
enum BrandRegionsEvent {
    Navigate { label: u8[..64] },
    TabChanged { tab: BrandRegionsTab },
    PeriodChanged { period: BrandRegionsPeriod },
    MeasureChanged { measure: BrandRegionsMeasure },
    ZoomChanged { zoom: BrandMapZoom },
    ShadingToggled { shading: bool },
    FiltersChanged {
        tags_mask: i64,
        topics_mask: i64,
        platforms_mask: i64,
        tags_csv: u8[..64],
        topics_csv: u8[..64],
        platforms_csv: u8[..64],
    },
    OpenAnswers,
    ExportCsv,
}

// One country entry in the 175-country 1000x440 world atlas.
struct WorldCountry {
    id: const u8[:],
    cx: i32,
    cy: i32,
    path_d: const u8[:],
}

// --- Formatting & Filter Helpers ---

fn format_pct(v: f32) -> u8[..16] {
    var out: u8[..16] = [];
    if !is_finite(v) {
        out.append("–");
        return out;
    }
    let neg = v < 0.0;
    let av = if neg { -v } else { v };
    let tenths = (av * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let dec = tenths % 10;
    let s = if neg && tenths > 0 {
        str("-", whole, ".", dec, "%")
    } else {
        str(whole, ".", dec, "%")
    };
    let n = min(s.len, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn format_delta_pct(v: f32) -> u8[..16] {
    var out: u8[..16] = [];
    if !is_finite(v) {
        out.append("–");
        return out;
    }
    let av = if v < 0.0 { -v } else { v };
    if av < 0.05 {
        out.append("0.0%");
        return out;
    }
    let tenths = (av * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let dec = tenths % 10;
    let s = if v > 0.0 {
        str("+", whole, ".", dec, "%")
    } else {
        str("−", whole, ".", dec, "%")
    };
    let n = min(s.len, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn format_answers_count(count: u64) -> u8[..32] {
    var out: u8[..32] = [];
    if count >= 999950 {
        let tenths = (count / 100000.0 + 0.5) as i64;
        let whole = tenths / 10;
        let dec = tenths % 10;
        let s = if dec == 0 { str(whole, "M") } else { str(whole, ".", dec, "M") };
        let n = min(s.len, 32);
        if n > 0 { out.append(s[0..n]); }
        return out;
    }
    if count >= 1000 {
        let tenths = (count / 100.0 + 0.5) as i64;
        let whole = tenths / 10;
        let dec = tenths % 10;
        let s = if dec == 0 { str(whole, "k") } else { str(whole, ".", dec, "k") };
        let n = min(s.len, 32);
        if n > 0 { out.append(s[0..n]); }
        return out;
    }
    let s = str(count);
    let n = min(s.len, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn popcount_bits(mask: i64, bits: i64) -> i64 {
    var c: i64 = 0;
    for i in 0..bits {
        if ((mask >> i) & 1) != 0 { c += 1; }
    }
    c
}

fn filter_csv(mask: i64, opts: const (const u8[:])[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var first = true;
    for i in 0..opts.len {
        if ((mask >> i) & 1) != 0 {
            if !first && out.len + 1 <= 64 { out.push(','); }
            first = false;
            let opt = opts[i];
            let rem = max(0, 64 - out.len);
            let n = min(opt.len, rem);
            if n > 0 { out.append(opt[0..n]); }
        }
    }
    out
}

fn default_regions() -> BrandRegionRow[..32] {
    var rows: BrandRegionRow[..32] = [];
    rows.push(region_row_new("840", "United States", "us", 52.1, 44.9, 72.3, deltas_new(14.5, 6.2, 3.1)));
    rows.push(region_row_new("032", "Argentina", "ar", 35.5, 28.4, 66.0, deltas_new(15.1, 4.8, -1.2)));
    rows.push(region_row_new("484", "Mexico", "mx", 64.1, 51.2, 70.4, deltas_new(11.0, 7.9, 2.4)));
    rows.push(region_row_new("156", "China", "cn", 19.5, 12.3, 58.1, deltas_new(10.0, 2.1, -3.4)));
    rows.push(region_row_new("356", "India", "in", 18.3, 14.7, 69.2, deltas_new(10.1, 3.6, 4.0)));
    rows.push(region_row_new("724", "Spain", "es", 17.2, 15.1, 63.8, deltas_new(10.3, -1.4, 1.1)));
    rows.push(region_row_new("276", "Germany", "de", 15.5, 18.6, 61.5, deltas_new(11.4, 2.7, -0.6)));
    rows.push(region_row_new("144", "Sri Lanka", "lk", 12.1, 8.2, 64.9, deltas_new(10.0, 1.9, 2.2)));
    rows.push(region_row_new("764", "Thailand", "th", 12.1, 9.4, 67.3, deltas_new(12.0, 2.4, 1.8)));
    rows.push(region_row_new("076", "Brazil", "br", 11.8, 10.6, 62.7, deltas_new(10.2, 3.3, -2.1)));
    rows.push(region_row_new("756", "Switzerland", "ch", 11.7, 13.2, 71.6, deltas_new(11.4, 1.2, 0.9)));
    rows.push(region_row_new("826", "United Kingdom", "gb", 11.5, 16.8, 65.4, deltas_new(10.9, -2.6, 1.5)));
    rows.push(region_row_new("250", "France", "fr", 9.8, 11.4, 59.9, deltas_new(6.1, 1.7, -1.8)));
    rows.push(region_row_new("392", "Japan", "jp", 8.6, 7.9, 68.8, deltas_new(4.4, 0.8, 2.9)));
    rows.push(region_row_new("124", "Canada", "ca", 8.1, 9.7, 73.1, deltas_new(3.9, 1.1, 0.4)));
    rows.push(region_row_new("036", "Australia", "au", 7.4, 8.8, 70.2, deltas_new(-1.3, 0.6, 1.2)));
    rows
}

// --- World Map Geometry, Pre-Triangulation Cache, & Ray-Casting Hit-Testing ---

struct Pt2 {
    x: f32,
    y: f32,
}

root struct WorldCountriesGeo {
    initialized: bool = false,
    ring_pts: Pt2[>..] = [],
    ring_start: i64[>..] = [],
    ring_count: i64[>..] = [],
    country_ring_start: i64[175] = [0; 175],
    country_ring_count: i64[175] = [0; 175],
    tri_pts: Pt2[>..] = [],
    tri_start: i64[175] = [0; 175],
    tri_count: i64[175] = [0; 175],
    min_x: f32[175] = [0.0; 175],
    min_y: f32[175] = [0.0; 175],
    max_x: f32[175] = [0.0; 175],
    max_y: f32[175] = [0.0; 175],
}

var wc_geo: WorldCountriesGeo = WorldCountriesGeo { .. };

fn world_countries_len() -> i64 {
    WORLD_COUNTRIES.len
}

fn world_country_find(country_id: const u8[:]) -> i64 {
    for i in 0..WORLD_COUNTRIES.len {
        if WORLD_COUNTRIES[i].id == country_id { return i; }
    }
    -1
}

fn country_continent_zoom(country_id: const u8[:]) -> BrandMapZoom {
    let ci = world_country_find(country_id);
    if ci < 0 { return BrandMapZoom.World; }
    let cx = WORLD_COUNTRIES[ci].cx;
    let cy = WORLD_COUNTRIES[ci].cy;
    if cx < 440 { return BrandMapZoom.Americas; }
    if cx < 620 && cy < 140 { return BrandMapZoom.Europe; }
    if cx > 630 { return BrandMapZoom.Asia; }
    BrandMapZoom.World
}

fn scan_path_f32(s: const u8[:], start: i64) -> f32, i64, bool {
    var i = start;
    while i < s.len && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r' || s[i] == ',') {
        i += 1;
    }
    if i >= s.len { return 0.0, i, false; }
    var neg = false;
    if s[i] == '-' { neg = true; i += 1; }
    else if s[i] == '+' { i += 1; }
    var int_p: f64 = 0.0;
    var has_d = false;
    while i < s.len && s[i] >= '0' && s[i] <= '9' {
        int_p = int_p * 10.0 + (s[i] - '0');
        has_d = true;
        i += 1;
    }
    var frac_p: f64 = 0.0;
    var frac_d: f64 = 1.0;
    if i < s.len && s[i] == '.' {
        i += 1;
        while i < s.len && s[i] >= '0' && s[i] <= '9' {
            frac_p = frac_p * 10.0 + (s[i] - '0');
            frac_d *= 10.0;
            has_d = true;
            i += 1;
        }
    }
    if !has_d { return 0.0, start, false; }
    var val = int_p + frac_p / frac_d;
    if neg { val = -val; }
    return val as f32, i, true;
}

// Even-odd ray-casting test across all closed `M...L...Z` subpaths in an SVG path string.
fn point_in_svg_subpaths(px_x: f32, px_y: f32, d: const u8[:]) -> bool {
    var inside = false;
    var pts: Pt2[>..] = [];
    var i: i64 = 0;
    while i < d.len {
        let ch = d[i];
        if ch == 'Z' || ch == 'z' {
            if pts.len >= 3 {
                var j = pts.len - 1;
                for k in 0..pts.len {
                    let xi = pts[k].x;
                    let yi = pts[k].y;
                    let xj = pts[j].x;
                    let yj = pts[j].y;
                    if ((yi > px_y) != (yj > px_y))
                        && (px_x < (xj - xi) * (px_y - yi) / (yj - yi) + xi)
                    {
                        inside = !inside;
                    }
                    j = k;
                }
            }
            pts.resize(0);
            i += 1;
        } else if ch == 'M' || ch == 'L' || ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == ',' {
            i += 1;
        } else {
            let xv, n1, ok1 = scan_path_f32(d, i);
            if !ok1 { i += 1; continue; }
            let yv, n2, ok2 = scan_path_f32(d, n1);
            if !ok2 { i = n1; continue; }
            pts.push(Pt2 { x: xv, y: yv });
            i = n2;
        }
    }
    if pts.len >= 3 {
        var j = pts.len - 1;
        for k in 0..pts.len {
            let xi = pts[k].x;
            let yi = pts[k].y;
            let xj = pts[j].x;
            let yj = pts[j].y;
            if ((yi > px_y) != (yj > px_y))
                && (px_x < (xj - xi) * (px_y - yi) / (yj - yi) + xi)
            {
                inside = !inside;
            }
            j = k;
        }
    }
    inside
}

fn build_country_geo(ci: i64, d: const u8[:], tmp_pb: kui_ui::PathBuilder&, tmp_dl: kui_ui::DrawList&) {
    wc_geo.country_ring_start[ci] = wc_geo.ring_start.len;
    wc_geo.tri_start[ci] = wc_geo.tri_pts.len;
    var mnx: f32 = 100000.0;
    var mny: f32 = 100000.0;
    var mxx: f32 = -100000.0;
    var mxy: f32 = -100000.0;

    tmp_pb.reset();
    tmp_dl.vertices.resize(0);
    tmp_dl.tri_ranges.resize(0);
    tmp_dl.ops.resize(0);

    var cur: Pt2[>..] = [];
    var i: i64 = 0;
    while i < d.len {
        let ch = d[i];
        if ch == 'Z' || ch == 'z' {
            if cur.len >= 3 {
                let r_start = wc_geo.ring_pts.len;
                for pt in cur {
                    wc_geo.ring_pts.push(pt);
                    if pt.x < mnx { mnx = pt.x; }
                    if pt.y < mny { mny = pt.y; }
                    if pt.x > mxx { mxx = pt.x; }
                    if pt.y > mxy { mxy = pt.y; }
                }
                wc_geo.ring_start.push(r_start);
                wc_geo.ring_count.push(cur.len);
                tmp_pb.move_to(kui_ui::point(cur[0].x, cur[0].y));
                for k in 1..cur.len {
                    tmp_pb.line_to(kui_ui::point(cur[k].x, cur[k].y));
                }
                tmp_pb.close();
            }
            cur.resize(0);
            i += 1;
        } else if ch == 'M' || ch == 'L' || ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == ',' {
            i += 1;
        } else {
            let xv, n1, ok1 = scan_path_f32(d, i);
            if !ok1 { i += 1; continue; }
            let yv, n2, ok2 = scan_path_f32(d, n1);
            if !ok2 { i = n1; continue; }
            cur.push(Pt2 { x: xv, y: yv });
            i = n2;
        }
    }

    wc_geo.country_ring_count[ci] = wc_geo.ring_start.len - wc_geo.country_ring_start[ci];
    if mnx <= mxx {
        wc_geo.min_x[ci] = mnx;
        wc_geo.min_y[ci] = mny;
        wc_geo.max_x[ci] = mxx;
        wc_geo.max_y[ci] = mxy;
    }

    if tmp_pb.subs.len > 0 {
        tmp_pb.fill_into(tmp_dl, kui_ui::rgb(0xffffff));
        for v in tmp_dl.vertices {
            wc_geo.tri_pts.push(Pt2 { x: v.x, y: v.y });
        }
    }
    wc_geo.tri_count[ci] = wc_geo.tri_pts.len - wc_geo.tri_start[ci];
}

fn ensure_world_geo() {
    if wc_geo.initialized { return; }
    var tmp_pb = kui_ui::PathBuilder { .. };
    var tmp_dl = kui_ui::DrawList { .. };
    for ci in 0..WORLD_COUNTRIES.len {
        build_country_geo(ci, WORLD_COUNTRIES[ci].path_d, tmp_pb, tmp_dl);
    }
    wc_geo.initialized = true;
}

fn point_in_country_geo(ci: i64, px_x: f32, px_y: f32) -> bool {
    if ci < 0 || ci >= WORLD_COUNTRIES.len { return false; }
    if px_x < wc_geo.min_x[ci] || px_x > wc_geo.max_x[ci] || px_y < wc_geo.min_y[ci] || px_y > wc_geo.max_y[ci] {
        return false;
    }
    var inside = false;
    let r0 = wc_geo.country_ring_start[ci];
    let rc = wc_geo.country_ring_count[ci];
    for ri in r0..(r0 + rc) {
        let p0 = wc_geo.ring_start[ri];
        let pc = wc_geo.ring_count[ri];
        if pc < 3 { continue; }
        var j = pc - 1;
        for k in 0..pc {
            let xi = wc_geo.ring_pts[p0 + k].x;
            let yi = wc_geo.ring_pts[p0 + k].y;
            let xj = wc_geo.ring_pts[p0 + j].x;
            let yj = wc_geo.ring_pts[p0 + j].y;
            if ((yi > px_y) != (yj > px_y))
                && (px_x < (xj - xi) * (px_y - yi) / (yj - yi) + xi)
            {
                inside = !inside;
            }
            j = k;
        }
    }
    inside
}

// Hit-test world coordinates `(map_x, map_y)` in 1000x440 space against data countries.
fn hit_test_data_country(
    map_x: f32,
    map_y: f32,
    scaled_rows: const BrandRegionRow[:],
) -> u8[..16] {
    ensure_world_geo();
    for row in scaled_rows {
        let ci = world_country_find(row.id);
        if ci >= 0 && point_in_country_geo(ci, map_x, map_y) {
            return buf16(row.id);
        }
    }
    var empty_id: u8[..16] = [];
    empty_id
}

// --- Accurate SVG Vector Country Flags (16x11, 20x14 viewBox) ---

fn country_flag_svg(code: const u8[:]) -> const u8[:] {
    let lc = ascii_lower16(code);
    if lc == "us" { return FLAG_US_SVG; }
    if lc == "ar" { return FLAG_AR_SVG; }
    if lc == "mx" { return FLAG_MX_SVG; }
    if lc == "cn" { return FLAG_CN_SVG; }
    if lc == "in" { return FLAG_IN_SVG; }
    if lc == "es" { return FLAG_ES_SVG; }
    if lc == "de" { return FLAG_DE_SVG; }
    if lc == "lk" { return FLAG_LK_SVG; }
    if lc == "th" { return FLAG_TH_SVG; }
    if lc == "br" { return FLAG_BR_SVG; }
    if lc == "ch" { return FLAG_CH_SVG; }
    if lc == "gb" { return FLAG_GB_SVG; }
    if lc == "fr" { return FLAG_FR_SVG; }
    if lc == "jp" { return FLAG_JP_SVG; }
    if lc == "ca" { return FLAG_CA_SVG; }
    if lc == "au" { return FLAG_AU_SVG; }
    ""
}

fn add_five_star(pb: kui_ui::PathBuilder&, cx: f32, cy: f32, r_out: f32, r_in: f32) {
    let start_ang = -(PI as f32) * 0.5;
    for k in 0..10 {
        let r = if (k % 2) == 0 { r_out } else { r_in };
        let ang = start_ang + (k / 10.0) * TAU;
        let pt = kui_ui::point(cx + cos(ang) * r, cy + sin(ang) * r);
        if k == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.close();
}

fn draw_us_canton_stars(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, sx: f32, sy: f32) {
    let xs: f32[8] = [1.7, 4.5, 7.3, 3.1, 5.9, 1.7, 4.5, 7.3];
    let ys: f32[8] = [1.55, 1.55, 1.55, 3.75, 3.75, 5.95, 5.95, 5.95];
    let r_out = 0.62 * sx;
    let r_in = 0.26 * sx;
    for i in 0..8 {
        pb.reset();
        add_five_star(pb, xs[i] * sx, ys[i] * sy, r_out, r_in);
        pb.fill_into(dl, kui_ui::rgb(0xffffff));
    }
}

fn draw_au_stars(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, sx: f32, sy: f32) {
    let xs: f32[5] = [4.5, 15.0, 17.5, 13.0, 15.5];
    let ys: f32[5] = [11.0, 3.0, 6.5, 8.0, 11.5];
    let rs: f32[5] = [1.15, 0.88, 0.88, 0.88, 0.88];
    for i in 0..5 {
        pb.reset();
        add_five_star(pb, xs[i] * sx, ys[i] * sy, rs[i] * sx, rs[i] * 0.42 * sx);
        pb.fill_into(dl, kui_ui::rgb(0xffffff));
    }
}

fn render_country_flag(ui: kui_ui::Ui&, code: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let w: f32 = 16.0;
    let h: f32 = 11.0;
    let sx: f32 = w / 20.0;
    let sy: f32 = h / 14.0;
    let avg_s: f32 = (sx + sy) * 0.5;
    let lc = ascii_lower16(code);
    let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    var known = true;

    if lc == "us" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        for si in 0..7 {
            pb.reset();
            pb.add_rect(0.0, (si * 2.0) * sy, w, 1.08 * sy);
            pb.fill_into(dl, kui_ui::rgb(0xb22234));
        }
        pb.reset(); pb.add_rect(0.0, 0.0, 9.0 * sx, 7.5 * sy); pb.fill_into(dl, kui_ui::rgb(0x3c3b6e));
        draw_us_canton_stars(dl, pb, sx, sy);
    } else if lc == "ar" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x74acdf));
        pb.reset(); pb.add_rect(0.0, 4.67 * sy, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_circle(10.0 * sx, 7.0 * sy, 1.4 * avg_s, 14); pb.fill_into(dl, kui_ui::rgb(0xf6b40e));
    } else if lc == "mx" {
        pb.add_rect(0.0, 0.0, 6.67 * sx, h); pb.fill_into(dl, kui_ui::rgb(0x006847));
        pb.reset(); pb.add_rect(6.67 * sx, 0.0, 6.67 * sx, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(13.33 * sx, 0.0, 6.67 * sx, h); pb.fill_into(dl, kui_ui::rgb(0xce1126));
        pb.reset(); pb.add_circle(10.0 * sx, 7.0 * sy, 1.3 * avg_s, 12); pb.fill_into(dl, kui_ui::rgb(0x8c6b3a));
    } else if lc == "cn" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xde2910));
        pb.reset();
        kui_ui::parse_svg_path_d(pb, FLAG_CN_STAR_D, 0.0, 0.0, sx, sy);
        pb.fill_into(dl, kui_ui::rgb(0xffde00));
    } else if lc == "in" {
        pb.add_rect(0.0, 0.0, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0xff9933));
        pb.reset(); pb.add_rect(0.0, 4.67 * sy, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(0.0, 9.33 * sy, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0x138808));
        pb.reset(); pb.add_circle(10.0 * sx, 7.0 * sy, 1.4 * avg_s, 16);
        pb.stroke_into(dl, 0.6 * avg_s, kui_ui::rgb(0x000080), false);
    } else if lc == "es" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xaa151b));
        pb.reset(); pb.add_rect(0.0, 3.5 * sy, w, 7.0 * sy); pb.fill_into(dl, kui_ui::rgb(0xf1bf00));
    } else if lc == "de" {
        pb.add_rect(0.0, 0.0, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0x1f1f1f));
        pb.reset(); pb.add_rect(0.0, 4.67 * sy, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0xdd0000));
        pb.reset(); pb.add_rect(0.0, 9.33 * sy, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0xffce00));
    } else if lc == "lk" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffbe29));
        pb.reset(); pb.add_rect(1.0 * sx, 1.0 * sy, 2.6 * sx, 12.0 * sy); pb.fill_into(dl, kui_ui::rgb(0x00534e));
        pb.reset(); pb.add_rect(3.6 * sx, 1.0 * sy, 2.6 * sx, 12.0 * sy); pb.fill_into(dl, kui_ui::rgb(0xeb7400));
        pb.reset(); pb.add_rect(7.0 * sx, 1.0 * sy, 12.0 * sx, 12.0 * sy); pb.fill_into(dl, kui_ui::rgb(0x8d153a));
    } else if lc == "th" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xa51931));
        pb.reset(); pb.add_rect(0.0, 2.33 * sy, w, 9.33 * sy); pb.fill_into(dl, kui_ui::rgb(0xf4f5f8));
        pb.reset(); pb.add_rect(0.0, 4.67 * sy, w, 4.67 * sy); pb.fill_into(dl, kui_ui::rgb(0x2d2a4a));
    } else if lc == "br" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x009c3b));
        pb.reset();
        kui_ui::parse_svg_path_d(pb, FLAG_BR_DIAMOND_D, 0.0, 0.0, sx, sy);
        pb.fill_into(dl, kui_ui::rgb(0xffdf00));
        pb.reset(); pb.add_circle(10.0 * sx, 7.0 * sy, 2.7 * avg_s, 18); pb.fill_into(dl, kui_ui::rgb(0x002776));
    } else if lc == "ch" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xd52b1e));
        pb.reset();
        kui_ui::parse_svg_path_d(pb, FLAG_CH_CROSS_D, 0.0, 0.0, sx, sy);
        pb.fill_into(dl, kui_ui::rgb(0xffffff));
    } else if lc == "gb" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x012169));
        pb.reset(); pb.move_to(kui_ui::point(0.0, 0.0)); pb.line_to(kui_ui::point(w, h));
        pb.move_to(kui_ui::point(w, 0.0)); pb.line_to(kui_ui::point(0.0, h));
        pb.stroke_into(dl, 2.8 * avg_s, kui_ui::rgb(0xffffff), false);
        pb.reset(); pb.move_to(kui_ui::point(0.0, 0.0)); pb.line_to(kui_ui::point(w, h));
        pb.move_to(kui_ui::point(w, 0.0)); pb.line_to(kui_ui::point(0.0, h));
        pb.stroke_into(dl, 1.0 * avg_s, kui_ui::rgb(0xc8102e), false);
        pb.reset(); pb.move_to(kui_ui::point(10.0 * sx, 0.0)); pb.line_to(kui_ui::point(10.0 * sx, h));
        pb.move_to(kui_ui::point(0.0, 7.0 * sy)); pb.line_to(kui_ui::point(w, 7.0 * sy));
        pb.stroke_into(dl, 4.2 * avg_s, kui_ui::rgb(0xffffff), false);
        pb.reset(); pb.move_to(kui_ui::point(10.0 * sx, 0.0)); pb.line_to(kui_ui::point(10.0 * sx, h));
        pb.move_to(kui_ui::point(0.0, 7.0 * sy)); pb.line_to(kui_ui::point(w, 7.0 * sy));
        pb.stroke_into(dl, 2.4 * avg_s, kui_ui::rgb(0xc8102e), false);
    } else if lc == "fr" {
        pb.add_rect(0.0, 0.0, 6.67 * sx, h); pb.fill_into(dl, kui_ui::rgb(0x002395));
        pb.reset(); pb.add_rect(6.67 * sx, 0.0, 6.67 * sx, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(13.33 * sx, 0.0, 6.67 * sx, h); pb.fill_into(dl, kui_ui::rgb(0xed2939));
    } else if lc == "jp" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_circle(10.0 * sx, 7.0 * sy, 3.6 * avg_s, 18); pb.fill_into(dl, kui_ui::rgb(0xbc002d));
    } else if lc == "ca" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(0.0, 0.0, 5.0 * sx, h); pb.fill_into(dl, kui_ui::rgb(0xd80621));
        pb.reset(); pb.add_rect(15.0 * sx, 0.0, 5.0 * sx, h); pb.fill_into(dl, kui_ui::rgb(0xd80621));
        pb.reset();
        kui_ui::parse_svg_path_d(pb, FLAG_CA_LEAF_D, 0.0, 0.0, sx, sy);
        pb.fill_into(dl, kui_ui::rgb(0xd80621));
    } else if lc == "au" {
        let uw = 9.0 * sx;
        let uh = 7.0 * sy;
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x012169));
        pb.reset(); pb.move_to(kui_ui::point(0.0, 0.0)); pb.line_to(kui_ui::point(uw, uh));
        pb.move_to(kui_ui::point(uw, 0.0)); pb.line_to(kui_ui::point(0.0, uh));
        pb.stroke_into(dl, 1.4 * avg_s, kui_ui::rgb(0xffffff), false);
        pb.reset(); pb.move_to(kui_ui::point(0.0, 0.0)); pb.line_to(kui_ui::point(uw, uh));
        pb.move_to(kui_ui::point(uw, 0.0)); pb.line_to(kui_ui::point(0.0, uh));
        pb.stroke_into(dl, 0.55 * avg_s, kui_ui::rgb(0xc8102e), false);
        pb.reset(); pb.move_to(kui_ui::point(4.5 * sx, 0.0)); pb.line_to(kui_ui::point(4.5 * sx, uh));
        pb.move_to(kui_ui::point(0.0, 3.5 * sy)); pb.line_to(kui_ui::point(uw, 3.5 * sy));
        pb.stroke_into(dl, 2.0 * avg_s, kui_ui::rgb(0xffffff), false);
        pb.reset(); pb.move_to(kui_ui::point(4.5 * sx, 0.0)); pb.line_to(kui_ui::point(4.5 * sx, uh));
        pb.move_to(kui_ui::point(0.0, 3.5 * sy)); pb.line_to(kui_ui::point(uw, 3.5 * sy));
        pb.stroke_into(dl, 1.0 * avg_s, kui_ui::rgb(0xc8102e), false);
        draw_au_stars(dl, pb, sx, sy);
    } else {
        known = false;
    }

    var wrap = kui_ui::div(ui)
        .w(w).h(h).flex_none().rounded(2.5).overflow_hidden().border_1().border_color(bdr);
    if known {
        wrap = wrap.child(kui_ui::canvas_el(ui, w, h, dl.vertices));
    } else {
        wrap = wrap.bg(p.chip_hover);
    }
    wrap
}

// --- World Map Renderer (All 175 Countries, Exact Rust Shading & Borders) ---

fn paint_country_geo(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    ci: i64,
    vx: f32,
    vy: f32,
    scale: f32,
    fill_col: kgpui::Hsla,
    stroke_col: kgpui::Hsla,
    stroke_px: f32,
) {
    let t_start = wc_geo.tri_start[ci];
    let t_count = wc_geo.tri_count[ci];
    if t_count >= 3 && fill_col.a > 0.002 {
        let rgba = kui_ui::to_rgba(fill_col);
        let v0 = dl.begin_tris();
        var k: i64 = 0;
        while k + 2 < t_count {
            let a = wc_geo.tri_pts[t_start + k];
            let b = wc_geo.tri_pts[t_start + k + 1];
            let c = wc_geo.tri_pts[t_start + k + 2];
            dl.emit_tri(
                (a.x - vx) * scale, (a.y - vy) * scale,
                (b.x - vx) * scale, (b.y - vy) * scale,
                (c.x - vx) * scale, (c.y - vy) * scale,
                rgba,
            );
            k += 3;
        }
        dl.end_tris(v0);
    }

    if stroke_px > 0.05 && stroke_col.a > 0.002 {
        pb.reset();
        let r0 = wc_geo.country_ring_start[ci];
        let rc = wc_geo.country_ring_count[ci];
        for ri in r0..(r0 + rc) {
            let p0 = wc_geo.ring_start[ri];
            let pc = wc_geo.ring_count[ri];
            if pc < 3 { continue; }
            let first = wc_geo.ring_pts[p0];
            pb.move_to(kui_ui::point((first.x - vx) * scale, (first.y - vy) * scale));
            for k in 1..pc {
                let pt = wc_geo.ring_pts[p0 + k];
                pb.line_to(kui_ui::point((pt.x - vx) * scale, (pt.y - vy) * scale));
            }
            pb.close();
        }
        if pb.subs.len > 0 {
            pb.stroke_into(dl, stroke_px, stroke_col, false);
        }
    }
}

fn find_row_idx_by_id(rows: const BrandRegionRow[:], cid: const u8[:]) -> i64 {
    for i in 0..rows.len {
        if rows[i].id == cid { return i; }
    }
    -1
}

fn render_world_map_canvas(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    scaled_rows: const BrandRegionRow[:],
    measure: BrandRegionsMeasure,
    max_val: f32,
    shading: bool,
    skeleton: bool,
    empty: bool,
    hovered_id: const u8[:],
    vx: f32,
    vy: f32,
    vw: f32,
    vh: f32,
    drawn_w: f32,
    drawn_h: f32,
    alpha_mul: f32,
    br_blue: kgpui::Hsla,
) -> kui_ui::El {
    ensure_world_geo();
    if drawn_w <= 4.0 || drawn_h <= 4.0 || vw <= 1.0 || vh <= 1.0 {
        return kui_ui::div(ui).w(max(1.0, drawn_w)).h(max(1.0, drawn_h));
    }
    let scale = min(drawn_w / vw, drawn_h / vh);
    let card_bg = if p.dark { kui_ui::rgb(0x1b1b1e) } else { kui_ui::rgb(0xffffff) };
    let land_base = if p.dark {
        kui::pro_mix_color(card_bg, kui_ui::rgb(0xffffff), 0.085)
    } else {
        kui::pro_mix_color(card_bg, kui_ui::rgb(0x000000), 0.07)
    };
    let skel_fill = if p.dark {
        kui::pro_mix_color(card_bg, kui_ui::rgb(0xffffff), 0.07)
    } else {
        kui::pro_mix_color(card_bg, kui_ui::rgb(0x000000), 0.055)
    };

    let base_stroke = kui_ui::clampf(0.55 * (vw / 680.0) * scale, 0.45, 1.15);
    let active_stroke = kui_ui::clampf(1.25 * (vw / 680.0) * scale, 1.0, 2.0);
    let safe_max = max(1.0, max_val);
    let has_hover = hovered_id.len > 0 && !skeleton && !empty;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    var active_ci: i64 = -1;
    var active_fill = br_blue;

    for ci in 0..WORLD_COUNTRIES.len {
        if wc_geo.max_x[ci] < vx - 2.0 || wc_geo.min_x[ci] > vx + vw + 2.0
            || wc_geo.max_y[ci] < vy - 2.0 || wc_geo.min_y[ci] > vy + vh + 2.0
        {
            continue;
        }
        if skeleton {
            paint_country_geo(dl, pb, ci, vx, vy, scale, skel_fill.opacity(alpha_mul), card_bg, base_stroke);
            continue;
        }
        let cid = WORLD_COUNTRIES[ci].id;
        let reg_idx = if empty { -1 } else { find_row_idx_by_id(scaled_rows, cid) };
        let is_on = reg_idx >= 0 && hovered_id.len > 0 && hovered_id == cid;
        let raw_fill = if reg_idx >= 0 {
            let mv = max(0.0, scaled_rows[reg_idx].metric(measure));
            let alpha = if is_on {
                0.90
            } else if shading {
                0.18 + (mv / safe_max) * 0.62
            } else {
                0.36
            };
            kui::pro_mix_color(card_bg, br_blue, alpha)
        } else {
            land_base
        };
        let final_fill = (if has_hover && !is_on {
            kui::pro_mix_color(card_bg, raw_fill, 0.55)
        } else {
            raw_fill
        }).opacity(alpha_mul);

        if is_on {
            active_ci = ci;
            active_fill = final_fill;
        } else {
            paint_country_geo(dl, pb, ci, vx, vy, scale, final_fill, card_bg, base_stroke);
        }
    }

    if active_ci >= 0 {
        paint_country_geo(dl, pb, active_ci, vx, vy, scale, active_fill, br_blue.opacity(alpha_mul), active_stroke);
    }

    kui_ui::canvas_el(ui, drawn_w, drawn_h, dl.vertices)
}

// --- BrandRegionsScreen State, Constructors, Builders & Mutators ---

struct BrandRegionsScreen {
    id_str: const u8[:] = "brand-regions",
    standalone: bool = false,
    shell: kui::AppShell = kui::AppShell {
        id_str: "brand-regions-shell",
        layout: kui::AppShellLayout.Inset,
        workspace_idx: 2,
        active_nav: 1,
        side_cards: true,
        has_work_area: false,
        panel_open: false,
        ..
    },
    workspace: u8[..64] = [],
    custom_ws: bool = false,
    user_name: u8[..64] = [],
    user_email: u8[..64] = [],
    has_brand: bool = false,
    brand: u8[..64] = [],
    regions: BrandRegionRow[..32] = [],
    answers: u64 = 5600,
    date_label: u8[..32] = [],
    active_tab: BrandRegionsTab = BrandRegionsTab.Regions,
    period: BrandRegionsPeriod = BrandRegionsPeriod.Days7,
    measure: BrandRegionsMeasure = BrandRegionsMeasure.Visibility,
    zoom: BrandMapZoom = BrandMapZoom.World,
    shading: bool = true,
    hovered_id: u8[..16] = [],
    hover_source: HoverSource = HoverSource.None,
    focused_row_idx: i64 = 0,
    tags_mask: i64 = 0,
    topics_mask: i64 = 0,
    platforms_mask: i64 = 0,
    open_popover: OpenPopover = OpenPopover.None,
    last_popover: OpenPopover = OpenPopover.None,
    loading: bool = false,
    empty: bool = false,
    toast_kind: i64 = 0, // 0=none, 1=tab, 2=answers, 3=csv, 4=link, 5=report
    toast_tab: BrandRegionsTab = BrandRegionsTab.Regions,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    boot_at: f64 = -1.0,
    last_vp_w: f32 = 0.0,
    last_vp_h: f32 = 0.0,
    last_vx: f32 = 0.0,
    last_vy: f32 = 0.0,
    last_vw: f32 = 1000.0,
    last_vh: f32 = 440.0,
    last_vb_init: bool = false,
    tip_has_cache: bool = false,
    tip_cache_row: BrandRegionRow = BrandRegionRow {},
    tip_cache_tx: f32 = 0.0,
    tip_cache_ty: f32 = 0.0,
    events: BrandRegionsEvent[..16] = [],
}

fn init_screen(s: BrandRegionsScreen&, id: const u8[:], is_standalone: bool) {
    s.id_str = id;
    s.standalone = is_standalone;
    s.shell = kui::app_shell_with_work_area(
        kui::app_shell_with_side_cards(
            kui::app_shell_with_active(
                kui::app_shell_new("brand-regions-shell", kui::AppShellLayout.Inset),
                1,
            ),
            true,
        ),
        false,
        false,
    );
    s.shell.workspace_idx = 2; // Northwind
    s.workspace = buf64("Northwind");
    s.custom_ws = false;
    s.user_name = buf64("Alex Morgan");
    s.user_email = buf64("alex@northwind.ai");
    s.has_brand = false;
    s.brand.resize(0);
    s.regions = default_regions();
    s.answers = 5600;
    s.date_label = buf32("Nov 23");
    s.active_tab = BrandRegionsTab.Regions;
    s.period = BrandRegionsPeriod.Days7;
    s.measure = BrandRegionsMeasure.Visibility;
    s.zoom = BrandMapZoom.World;
    s.shading = true;
    s.hovered_id.resize(0);
    s.hover_source = HoverSource.None;
    s.focused_row_idx = 0;
    s.tags_mask = 0;
    s.topics_mask = 0;
    s.platforms_mask = 0;
    s.open_popover = OpenPopover.None;
    s.last_popover = OpenPopover.None;
    s.loading = false;
    s.empty = false;
    s.toast_kind = 0;
    s.toast_tab = BrandRegionsTab.Regions;
    s.toast_timer = kui::ProToastTimer {};
    s.boot_at = -1.0;
    s.last_vp_w = 0.0;
    s.last_vp_h = 0.0;
    s.last_vx = 0.0;
    s.last_vy = 0.0;
    s.last_vw = 1000.0;
    s.last_vh = 440.0;
    s.last_vb_init = false;
    s.tip_has_cache = false;
    s.tip_cache_tx = 0.0;
    s.tip_cache_ty = 0.0;
    s.events.resize(0);
}

fn new(id: const u8[:] = "brand-regions") -> BrandRegionsScreen {
    var s = BrandRegionsScreen {};
    init_screen(s, id, false);
    s
}

fn standalone(id: const u8[:] = "brand-regions") -> BrandRegionsScreen {
    var s = BrandRegionsScreen {};
    init_screen(s, id, true);
    s
}

fn with_standalone(s: BrandRegionsScreen, is_standalone: bool) -> BrandRegionsScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn with_layout(s: BrandRegionsScreen, layout: kui::AppShellLayout) -> BrandRegionsScreen {
    var out = s;
    out.shell.layout = layout;
    out
}

fn with_workspace(s: BrandRegionsScreen, workspace: const u8[:]) -> BrandRegionsScreen {
    var out = s;
    out.workspace = buf64(workspace);
    if workspace == "Acme" {
        out.shell.workspace_idx = 0;
        out.custom_ws = false;
    } else if workspace == "Fieldwork" {
        out.shell.workspace_idx = 1;
        out.custom_ws = false;
    } else if workspace == "Northwind" {
        out.shell.workspace_idx = 2;
        out.custom_ws = false;
    } else {
        out.shell.workspace_idx = 0;
        out.custom_ws = true;
    }
    out
}

fn with_user(s: BrandRegionsScreen, name: const u8[:], email: const u8[:]) -> BrandRegionsScreen {
    var out = s;
    out.user_name = buf64(name);
    out.user_email = buf64(email);
    out
}

fn with_brand(s: BrandRegionsScreen, brand: const u8[:]) -> BrandRegionsScreen {
    var out = s;
    out.has_brand = true;
    out.brand = buf64(brand);
    out
}

fn with_regions(s: BrandRegionsScreen, regions: const BrandRegionRow[:]) -> BrandRegionsScreen {
    var out = s;
    out.regions.resize(0);
    let n = min(regions.len, 32);
    for i in 0..n {
        out.regions.push(regions[i]);
    }
    out
}

fn with_answers(s: BrandRegionsScreen, answers: u64) -> BrandRegionsScreen {
    var out = s;
    out.answers = answers;
    out
}

fn with_date_label(s: BrandRegionsScreen, label: const u8[:]) -> BrandRegionsScreen {
    var out = s;
    out.date_label = buf32(label);
    out
}

fn with_default_tab(s: BrandRegionsScreen, tab: BrandRegionsTab) -> BrandRegionsScreen {
    var out = s;
    out.active_tab = tab;
    out
}

fn with_period(s: BrandRegionsScreen, per: BrandRegionsPeriod) -> BrandRegionsScreen {
    var out = s;
    out.period = per;
    out
}

fn with_measure(s: BrandRegionsScreen, m: BrandRegionsMeasure) -> BrandRegionsScreen {
    var out = s;
    out.measure = m;
    out
}

fn with_zoom(s: BrandRegionsScreen, z: BrandMapZoom) -> BrandRegionsScreen {
    var out = s;
    out.zoom = z;
    let vb = zoom_view_box(z);
    out.last_vx = vb[0];
    out.last_vy = vb[1];
    out.last_vw = vb[2];
    out.last_vh = vb[3];
    out.last_vb_init = true;
    out
}

fn with_shading(s: BrandRegionsScreen, shading: bool) -> BrandRegionsScreen {
    var out = s;
    out.shading = shading;
    out
}

fn with_loading(s: BrandRegionsScreen, loading: bool) -> BrandRegionsScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: BrandRegionsScreen, empty: bool) -> BrandRegionsScreen {
    var out = s;
    out.empty = empty;
    out
}

fn emit(s: BrandRegionsScreen&, ev: BrandRegionsEvent) {
    if s.events.len >= 16 {
        for i in 1..16 { s.events[i - 1] = s.events[i]; }
        s.events.resize(15);
    }
    s.events.push(ev);
}

fn clear_events(s: BrandRegionsScreen&) {
    s.events.resize(0);
}

fn show_toast(s: BrandRegionsScreen&, kind: i64, tab: BrandRegionsTab = BrandRegionsTab.Regions) {
    s.toast_kind = kind;
    s.toast_tab = tab;
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn is_loading(s: const BrandRegionsScreen&) -> bool { s.loading }

fn set_loading(s: BrandRegionsScreen&, loading: bool) {
    if s.loading != loading {
        s.loading = loading;
        s.boot_at = kui_ui::now_secs();
    }
}

fn is_empty(s: const BrandRegionsScreen&) -> bool { s.empty }

fn set_empty(s: BrandRegionsScreen&, empty: bool) {
    if s.empty != empty {
        s.empty = empty;
    }
}

fn period(s: const BrandRegionsScreen&) -> BrandRegionsPeriod { s.period }

fn set_period(s: BrandRegionsScreen&, per: BrandRegionsPeriod) {
    if s.period != per {
        s.period = per;
        s.emit(BrandRegionsEvent.PeriodChanged { period: per });
    }
}

fn measure(s: const BrandRegionsScreen&) -> BrandRegionsMeasure { s.measure }

fn set_measure(s: BrandRegionsScreen&, m: BrandRegionsMeasure) {
    if s.measure != m {
        s.measure = m;
        s.focused_row_idx = 0;
        s.emit(BrandRegionsEvent.MeasureChanged { measure: m });
    }
}

fn zoom(s: const BrandRegionsScreen&) -> BrandMapZoom { s.zoom }

fn set_zoom(s: BrandRegionsScreen&, z: BrandMapZoom) {
    s.open_popover = OpenPopover.None;
    if s.zoom != z {
        s.zoom = z;
        s.emit(BrandRegionsEvent.ZoomChanged { zoom: z });
    }
}

fn toggle_country_zoom(s: BrandRegionsScreen&, country_id: const u8[:]) {
    let target = country_continent_zoom(country_id);
    let next = if s.zoom == target { BrandMapZoom.World } else { target };
    s.set_zoom(next);
}

fn is_shading(s: const BrandRegionsScreen&) -> bool { s.shading }

fn set_shading(s: BrandRegionsScreen&, shading: bool) {
    s.open_popover = OpenPopover.None;
    if s.shading != shading {
        s.shading = shading;
        s.emit(BrandRegionsEvent.ShadingToggled { shading: shading });
    }
}

fn select_tab(s: BrandRegionsScreen&, tab: BrandRegionsTab) {
    s.active_tab = tab;
    s.emit(BrandRegionsEvent.TabChanged { tab: tab });
    if tab != BrandRegionsTab.Regions {
        s.show_toast(1, tab);
    }
}

fn emit_filters_changed(s: BrandRegionsScreen&) {
    s.emit(BrandRegionsEvent.FiltersChanged {
        tags_mask: s.tags_mask,
        topics_mask: s.topics_mask,
        platforms_mask: s.platforms_mask,
        tags_csv: filter_csv(s.tags_mask, TAG_OPTIONS),
        topics_csv: filter_csv(s.topics_mask, TOPIC_OPTIONS),
        platforms_csv: filter_csv(s.platforms_mask, PLATFORM_OPTIONS),
    });
}

fn shell(s: BrandRegionsScreen&) -> kui::AppShell& {
    s.shell
}

// Compute scaled and sorted regional rows for the current period, filters, and measure.
fn ranked_regions(s: const BrandRegionsScreen&) -> BrandRegionRow[..32] {
    var rows: BrandRegionRow[..32] = [];
    if s.empty { return rows; }
    let filter_count = popcount_bits(s.tags_mask, 3)
        + popcount_bits(s.topics_mask, 3)
        + popcount_bits(s.platforms_mask, 4);
    let factor = kui_ui::clampf(
        period_scale_factor(s.period) * (1.0 - 0.04 * filter_count),
        0.25,
        1.5,
    );
    for i in 0..s.regions.len {
        var copy = s.regions[i];
        copy.visibility = copy.visibility * factor;
        copy.sov = copy.sov * factor;
        copy.sentiment = min(100.0, copy.sentiment * (0.5 + factor * 0.5));
        rows.push(copy);
    }
    let m = s.measure;
    for i in 1..rows.len {
        let cur_row = rows[i];
        let kv = max(0.0, cur_row.metric(m));
        var j = i - 1;
        while j >= 0 && max(0.0, rows[j].metric(m)) < kv {
            rows[j + 1] = rows[j];
            j -= 1;
        }
        rows[j + 1] = cur_row;
    }
    rows
}

// --- Key Alias Helpers ---

fn key_is_left(k: const u8[:]) -> bool { k == "Left" || k == "ArrowLeft" || k == "left" }
fn key_is_right(k: const u8[:]) -> bool { k == "Right" || k == "ArrowRight" || k == "right" }
fn key_is_down(k: const u8[:]) -> bool { k == "Down" || k == "ArrowDown" || k == "down" }
fn key_is_up(k: const u8[:]) -> bool { k == "Up" || k == "ArrowUp" || k == "up" }
fn key_is_home(k: const u8[:]) -> bool { k == "Home" || k == "home" }
fn key_is_end(k: const u8[:]) -> bool { k == "End" || k == "end" }
fn key_is_enter(k: const u8[:]) -> bool { k == "Return" || k == "Enter" || k == "enter" }
fn key_is_escape(k: const u8[:]) -> bool { k == "Escape" || k == "escape" }

fn tab_eid(base: u64, tab: BrandRegionsTab) -> u64 {
    key(base, str("tab-", tab_slug(tab)))
}

fn period_eid(base: u64, per: BrandRegionsPeriod) -> u64 {
    key(base, str("per-", period_slug(per)))
}

fn measure_eid(base: u64, m: BrandRegionsMeasure) -> u64 {
    key(base, str("meas-", measure_slug(m)))
}

fn zoom_opt_eid(base: u64, z: BrandMapZoom) -> u64 {
    key(base, str("cfg-zoom-", zoom_slug(z)))
}

fn region_row_eid(base: u64, country_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "region-row"), country_id)
}

fn point_in_bounds(b: kui_ui::Bounds, pt: kgpui::Point) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && pt.x >= b.origin.x && pt.x <= b.origin.x + b.size.width
        && pt.y >= b.origin.y && pt.y <= b.origin.y + b.size.height
}

// --- Frame Input Handling (Popovers, Controls, Map Hit-Testing, Keyboard Shortcuts) ---

fn handle_inputs(
    s: BrandRegionsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pre_rows: const BrandRegionRow[:],
    cur_vx: f32,
    cur_vy: f32,
    cur_vw: f32,
    cur_vh: f32,
    page_w: f32,
    target_card_h: f32,
    stack_layout: bool,
    compact_split: bool,
) {
    let scrim_id = key(base, "popover-scrim");
    let stage_id = key(base, "map-stage");
    let tip_id = key(base, "map-tooltip");
    let tabs_id = key(base, "tabs-strip");
    let period_id = key(base, "period-seg");
    let measure_id = key(base, "measure-seg");
    let scroll_id = key(base, "regions-scroll");

    // 1. Popover scrim & popover option clicks
    let pop_was_open = s.open_popover != OpenPopover.None;
    if pop_was_open && ui.was_clicked(scrim_id) {
        s.open_popover = OpenPopover.None;
    }

    match s.open_popover {
        More => {
            for ai in 0..3 {
                if ui.was_clicked(key(base, str("more-item-", ai))) {
                    s.open_popover = OpenPopover.None;
                    if ai == 0 {
                        s.emit(BrandRegionsEvent.ExportCsv);
                        s.show_toast(3);
                    } else if ai == 1 {
                        s.show_toast(4);
                    } else {
                        s.show_toast(5);
                    }
                }
            }
        },
        Tags => {
            for oi in 0..3 {
                if ui.was_clicked(key(base, str("flt-opt-tags-", oi))) {
                    s.tags_mask = s.tags_mask ^ (1 << oi);
                    s.emit_filters_changed();
                }
            }
            if ui.was_clicked(key(base, "flt-clear")) {
                s.tags_mask = 0;
                s.open_popover = OpenPopover.None;
                s.emit_filters_changed();
            }
        },
        Topics => {
            for oi in 0..3 {
                if ui.was_clicked(key(base, str("flt-opt-topics-", oi))) {
                    s.topics_mask = s.topics_mask ^ (1 << oi);
                    s.emit_filters_changed();
                }
            }
            if ui.was_clicked(key(base, "flt-clear")) {
                s.topics_mask = 0;
                s.open_popover = OpenPopover.None;
                s.emit_filters_changed();
            }
        },
        Platforms => {
            for oi in 0..4 {
                if ui.was_clicked(key(base, str("flt-opt-platforms-", oi))) {
                    s.platforms_mask = s.platforms_mask ^ (1 << oi);
                    s.emit_filters_changed();
                }
            }
            if ui.was_clicked(key(base, "flt-clear")) {
                s.platforms_mask = 0;
                s.open_popover = OpenPopover.None;
                s.emit_filters_changed();
            }
        },
        ChartConfig => {
            let zooms = zoom_all();
            for z in zooms {
                if ui.was_clicked(zoom_opt_eid(base, z)) {
                    s.set_zoom(z);
                }
            }
            if ui.was_clicked(key(base, "cfg-shading")) {
                s.set_shading(!s.shading);
            }
        },
        None => {},
    }

    // 2. Header tabs, More, Answers, Period, Filter triggers, Chart Config, Measure clicks
    let all_tabs = tab_all();
    for tab in all_tabs {
        if ui.was_clicked(tab_eid(base, tab)) {
            s.select_tab(tab);
        }
    }

    if ui.was_clicked(key(base, "more-btn")) {
        if s.open_popover == OpenPopover.More {
            s.open_popover = OpenPopover.None;
        } else {
            s.open_popover = OpenPopover.More;
            s.last_popover = OpenPopover.More;
        }
    }
    if ui.was_clicked(key(base, "answers-btn")) {
        s.emit(BrandRegionsEvent.OpenAnswers);
        s.show_toast(2);
    }

    let all_periods = period_all();
    for per in all_periods {
        if ui.was_clicked(period_eid(base, per)) {
            s.set_period(per);
        }
    }

    if ui.was_clicked(key(base, "flt-tags")) {
        if s.open_popover == OpenPopover.Tags { s.open_popover = OpenPopover.None; }
        else { s.open_popover = OpenPopover.Tags; s.last_popover = OpenPopover.Tags; }
    }
    if ui.was_clicked(key(base, "flt-topics")) {
        if s.open_popover == OpenPopover.Topics { s.open_popover = OpenPopover.None; }
        else { s.open_popover = OpenPopover.Topics; s.last_popover = OpenPopover.Topics; }
    }
    if ui.was_clicked(key(base, "flt-platforms")) {
        if s.open_popover == OpenPopover.Platforms { s.open_popover = OpenPopover.None; }
        else { s.open_popover = OpenPopover.Platforms; s.last_popover = OpenPopover.Platforms; }
    }
    if ui.was_clicked(key(base, "chart-config-btn")) {
        if s.open_popover == OpenPopover.ChartConfig { s.open_popover = OpenPopover.None; }
        else { s.open_popover = OpenPopover.ChartConfig; s.last_popover = OpenPopover.ChartConfig; }
    }

    let all_measures = measure_all();
    for m in all_measures {
        if ui.was_clicked(measure_eid(base, m)) {
            s.set_measure(m);
        }
    }

    // 3. Country list row hover & click
    let moved = ui.has_mouse_move();
    var hovered_row_idx: i64 = -1;
    if !s.loading && !s.empty {
        for ri in 0..pre_rows.len {
            let rid = region_row_eid(base, pre_rows[ri].id);
            if ui.is_hovered(rid) {
                hovered_row_idx = ri;
            }
            if ui.was_clicked(rid) {
                s.focused_row_idx = ri;
                s.hovered_id = buf16(pre_rows[ri].id);
                s.hover_source = HoverSource.List;
                s.toggle_country_zoom(pre_rows[ri].id);
            }
        }
    }
    if moved {
        if hovered_row_idx >= 0 {
            s.hovered_id = buf16(pre_rows[hovered_row_idx].id);
            s.focused_row_idx = hovered_row_idx;
            s.hover_source = HoverSource.List;
        } else if s.hover_source == HoverSource.List {
            s.hovered_id.resize(0);
            s.hover_source = HoverSource.None;
        }
    }

    // 4. Interactive Map Canvas hover ray-casting & click-to-zoom
    let sb = ui.bounds_of(stage_id);
    if !s.loading && !s.empty && s.open_popover == OpenPopover.None && sb.size.width > 40.0 && sb.size.height > 40.0 {
        let fallback_stage_w: f32 = if stack_layout {
            max(240.0, page_w - 52.0)
        } else if compact_split {
            max(220.0, page_w - 332.0)
        } else {
            max(260.0, page_w - 428.0)
        };
        let stage_w = max(120.0, if sb.size.width > 1.0 { sb.size.width } else { fallback_stage_w });
        let stage_h = max(120.0, if sb.size.height > 1.0 { sb.size.height } else { max(240.0, target_card_h - 56.0) });
        let pad_top: f32 = 4.0;
        let pad_bot: f32 = 20.0;
        let avail_w = max(80.0, stage_w - 8.0);
        let avail_h = max(80.0, stage_h - pad_top - pad_bot);
        let fit_scale = min(avail_w / max(1.0, cur_vw), avail_h / max(1.0, cur_vh));
        let drawn_w = cur_vw * fit_scale;
        let drawn_h = cur_vh * fit_scale;
        let map_left = (stage_w - drawn_w) * 0.5;
        let map_top = pad_top + (avail_h - drawn_h) * 0.5;

        let over_stage = (ui.hovered_eid == stage_id || ui.hovered_eid == tip_id)
            && point_in_bounds(sb, ui.mouse_pos);
        if moved {
            if over_stage {
                let lx = ui.mouse_pos.x - sb.origin.x;
                let ly = ui.mouse_pos.y - sb.origin.y;
                let mx = cur_vx + (lx - map_left) / max(0.001, fit_scale);
                let my = cur_vy + (ly - map_top) / max(0.001, fit_scale);
                let hit = hit_test_data_country(mx, my, pre_rows);
                s.hovered_id = hit;
                s.hover_source = if hit.len > 0 { HoverSource.Map } else { HoverSource.None };
            } else if s.hover_source == HoverSource.Map {
                s.hovered_id.resize(0);
                s.hover_source = HoverSource.None;
            }
        }

        // Click on map stage toggles continent zoom for the hit data country
        let stage_clicked = ui.was_clicked(stage_id) || ui.was_clicked(tip_id);
        if stage_clicked && point_in_bounds(sb, ui.mouse_pos) {
            let lx = ui.mouse_pos.x - sb.origin.x;
            let ly = ui.mouse_pos.y - sb.origin.y;
            let mx = cur_vx + (lx - map_left) / max(0.001, fit_scale);
            let my = cur_vy + (ly - map_top) / max(0.001, fit_scale);
            let hit = hit_test_data_country(mx, my, pre_rows);
            if hit.len > 0 {
                s.hovered_id = hit;
                s.hover_source = HoverSource.Map;
                s.toggle_country_zoom(hit);
            }
        }
    }

    // 5. Keyboard navigation: Left/Right on tabs, period, measure; Down/Up/Home/End/Return on list; Escape on page
    let shell_overlay_open = !s.standalone
        && (s.shell.cmd_open || s.shell.ws_menu_open || s.shell.user_menu_open || s.shell.mobile_side_open);

    var focus_in_tabs = ui.is_focused(tabs_id);
    if !focus_in_tabs {
        for tab in all_tabs {
            if ui.is_focused(tab_eid(base, tab)) { focus_in_tabs = true; break; }
        }
    }
    var focus_in_period = ui.is_focused(period_id);
    if !focus_in_period {
        for per in all_periods {
            if ui.is_focused(period_eid(base, per)) { focus_in_period = true; break; }
        }
    }
    var focus_in_measure = ui.is_focused(measure_id);
    if !focus_in_measure {
        for m in all_measures {
            if ui.is_focused(measure_eid(base, m)) { focus_in_measure = true; break; }
        }
    }
    var focus_on_list_box = ui.is_focused(scroll_id);
    var focus_on_row_idx: i64 = -1;
    if !focus_on_list_box {
        for ri in 0..pre_rows.len {
            if ui.is_focused(region_row_eid(base, pre_rows[ri].id)) {
                focus_on_row_idx = ri;
                break;
            }
        }
    }
    let focus_in_list = focus_on_list_box || focus_on_row_idx >= 0;

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let kname = ui.event_key_name(ev);

        if key_is_escape(kname) && !shell_overlay_open {
            if s.open_popover != OpenPopover.None {
                s.open_popover = OpenPopover.None;
            } else if s.hovered_id.len > 0 {
                s.hovered_id.resize(0);
                s.hover_source = HoverSource.None;
            }
            continue;
        }

        if s.open_popover != OpenPopover.None { continue; }

        if focus_in_tabs {
            if key_is_left(kname) {
                let next_tab = tab_from_index(tab_index(s.active_tab) - 1);
                s.select_tab(next_tab);
                if !ui.is_focused(tabs_id) { ui.set_focus(tab_eid(base, next_tab), true); }
                continue;
            }
            if key_is_right(kname) {
                let next_tab = tab_from_index(tab_index(s.active_tab) + 1);
                s.select_tab(next_tab);
                if !ui.is_focused(tabs_id) { ui.set_focus(tab_eid(base, next_tab), true); }
                continue;
            }
        }

        if focus_in_period {
            if key_is_left(kname) {
                let next_per = period_from_index(period_index(s.period) - 1);
                s.set_period(next_per);
                if !ui.is_focused(period_id) { ui.set_focus(period_eid(base, next_per), true); }
                continue;
            }
            if key_is_right(kname) {
                let next_per = period_from_index(period_index(s.period) + 1);
                s.set_period(next_per);
                if !ui.is_focused(period_id) { ui.set_focus(period_eid(base, next_per), true); }
                continue;
            }
        }

        if focus_in_measure {
            if key_is_left(kname) {
                let next_m = measure_from_index(measure_index(s.measure) - 1);
                s.set_measure(next_m);
                if !ui.is_focused(measure_id) { ui.set_focus(measure_eid(base, next_m), true); }
                continue;
            }
            if key_is_right(kname) {
                let next_m = measure_from_index(measure_index(s.measure) + 1);
                s.set_measure(next_m);
                if !ui.is_focused(measure_id) { ui.set_focus(measure_eid(base, next_m), true); }
                continue;
            }
        }

        if focus_in_list && !s.loading && pre_rows.len > 0 {
            let last = pre_rows.len - 1;
            let cur = min(last, max(0, if focus_on_row_idx >= 0 { focus_on_row_idx } else { s.focused_row_idx }));
            if key_is_down(kname) {
                let next = min(last, cur + 1);
                s.focused_row_idx = next;
                s.hovered_id = buf16(pre_rows[next].id);
                s.hover_source = HoverSource.Key;
                if focus_on_row_idx >= 0 { ui.set_focus(region_row_eid(base, pre_rows[next].id), true); }
            } else if key_is_up(kname) {
                let next = max(0, cur - 1);
                s.focused_row_idx = next;
                s.hovered_id = buf16(pre_rows[next].id);
                s.hover_source = HoverSource.Key;
                if focus_on_row_idx >= 0 { ui.set_focus(region_row_eid(base, pre_rows[next].id), true); }
            } else if key_is_home(kname) {
                s.focused_row_idx = 0;
                s.hovered_id = buf16(pre_rows[0].id);
                s.hover_source = HoverSource.Key;
                if focus_on_row_idx >= 0 { ui.set_focus(region_row_eid(base, pre_rows[0].id), true); }
            } else if key_is_end(kname) {
                s.focused_row_idx = last;
                s.hovered_id = buf16(pre_rows[last].id);
                s.hover_source = HoverSource.Key;
                if focus_on_row_idx >= 0 { ui.set_focus(region_row_eid(base, pre_rows[last].id), true); }
            } else if key_is_enter(kname) && focus_on_list_box {
                // Only toggle directly when container list box is focused; focused row buttons activate via was_clicked.
                let cid = buf16(pre_rows[cur].id);
                s.hovered_id = cid;
                s.hover_source = HoverSource.Key;
                s.toggle_country_zoom(cid);
            }
        }
    }
}

// --- Extracted Element Builders (Compiler-Safe Outside Loops) ---

fn build_tab_btn(
    ui: kui_ui::Ui&,
    base: u64,
    tab: BrandRegionsTab,
    selected: bool,
    uline_ready: bool,
    compact_split: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = tab_label(ui, tab);
    var btn = kui_ui::div(ui)
        .id_u64(tab_eid(base, tab))
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .tab_index(0)
        .selected(selected)
        .relative()
        .h(40.0)
        .px_pad(if compact_split { 3.5 } else { 6.0 })
        .flex_shrink_0()
        .rounded(6.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(if compact_split { 12.0 } else { 13.0 })
                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if selected { p.strong } else { p.muted })
                .whitespace_nowrap()
        );
    if selected && !uline_ready {
        btn = btn.child(
            kui_ui::div(ui).absolute().left(0.0).right(0.0).bottom(0.0).h(1.5).rounded(0.75).bg(p.strong)
        );
    }
    btn
}

fn build_period_pill(
    ui: kui_ui::Ui&,
    base: u64,
    per: BrandRegionsPeriod,
    active: bool,
    pill_ready: bool,
    thumb_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = period_label(ui, per);
    var pill = kui_ui::div(ui)
        .id_u64(period_eid(base, per))
        .role(kgpui::Role.RadioButton)
        .aria_label(lbl)
        .tab_index(0)
        .checked(active)
        .relative()
        .h(26.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(6.0)
        .bg(if active && !pill_ready { thumb_bg } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if active { p.strong } else { p.muted })
                .whitespace_nowrap()
        );
    if active && !pill_ready {
        pill = pill.border_1().border_color(p.line).shadow_sm();
    } else if !active {
        pill = pill.hover_bg(p.hover);
    }
    pill
}

fn build_measure_pill(
    ui: kui_ui::Ui&,
    base: u64,
    m: BrandRegionsMeasure,
    active: bool,
    pill_ready: bool,
    compact_split: bool,
    thumb_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = measure_short_label(ui, m);
    var pill = kui_ui::div(ui)
        .id_u64(measure_eid(base, m))
        .role(kgpui::Role.RadioButton)
        .aria_label(lbl)
        .tab_index(0)
        .checked(active)
        .relative()
        .flex_grow(1.0)
        .flex_shrink_0()
        .h(26.0)
        .px_pad(if compact_split { 5.0 } else { 7.0 })
        .rounded(6.0)
        .bg(if active && !pill_ready { thumb_bg } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(if compact_split { 11.5 } else { 12.5 })
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if active { p.strong } else { p.muted })
                .whitespace_nowrap()
        );
    if active && !pill_ready {
        pill = pill.border_1().border_color(p.line).shadow_sm();
    } else if !active {
        pill = pill.hover_bg(p.hover);
    }
    pill
}

fn build_filter_trigger(
    ui: kui_ui::Ui&,
    base: u64,
    slug: const u8[:],
    label: const u8[:],
    icon_svg: const u8[:],
    count: i64,
    is_open: bool,
    br_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let tid = key(base, str("flt-", slug));
    let active = is_open || count > 0;
    let bdr = if active { p.line_strong } else { p.line };
    var btn = kui_ui::div(ui)
        .id_u64(tid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .expanded(is_open)
        .h(28.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(bdr)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_svg(ui, icon_svg, 14.0, 24.0, p.muted))
        .child(kui_ui::text_el(ui, label).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if count > 0 {
        btn = btn.child(
            kui_ui::div(ui)
                .min_w(16.0)
                .h(16.0)
                .px_pad(4.0)
                .rounded(4.0)
                .bg(br_blue.opacity(0.12))
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_swap_label(
                    ui,
                    key(base, str("flt-cnt-", slug)),
                    str(count),
                    11.0,
                    br_blue,
                    true,
                ))
        );
    }
    btn.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted))
}

fn build_more_menu_item(
    ui: kui_ui::Ui&,
    base: u64,
    ai: i64,
    lbl: const u8[:],
    ic: kui::ProIcon,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(key(base, str("more-item-", ai)))
        .role(kgpui::Role.MenuItem)
        .aria_label(lbl)
        .tab_index(0)
        .w_full()
        .h(32.0)
        .px_pad(10.0)
        .rounded(6.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(kui::pro_icon(ui, ic, 14.0, p.muted))
        .child(kui_ui::text_el(ui, lbl).text_size(13.0).text_color(p.text).whitespace_nowrap())
}

fn build_filter_option_item(
    ui: kui_ui::Ui&,
    base: u64,
    pop_slug: const u8[:],
    oi: i64,
    opt_lbl: const u8[:],
    icon_svg: const u8[:],
    checked: bool,
    br_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(key(base, str("flt-opt-", pop_slug, "-", oi)))
        .role(kgpui::Role.MenuItem)
        .aria_label(opt_lbl)
        .tab_index(0)
        .checked(checked)
        .w_full()
        .h(32.0)
        .px_pad(10.0)
        .rounded(6.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(kui::pro_svg(ui, icon_svg, 14.0, 24.0, p.muted))
        .child(
            kui_ui::text_el(ui, opt_lbl)
                .flex_1()
                .min_w_0()
                .text_size(13.0)
                .font_weight(if checked { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if checked { p.ink } else { p.text })
                .truncate()
        )
        .child(kui::pro_check_draw(
            ui,
            key(base, str("flt-chk-", pop_slug, "-", oi)),
            checked,
            14.0,
            true,
            br_blue,
        ))
}

fn build_zoom_option_item(
    ui: kui_ui::Ui&,
    base: u64,
    z: BrandMapZoom,
    checked: bool,
    br_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = zoom_label(ui, z);
    let lead = if z == BrandMapZoom.World {
        kui::pro_icon(ui, kui::ProIcon.Globe, 14.0, p.muted)
    } else {
        kui::pro_svg(ui, LOCATION_PIN_SVG, 14.0, 24.0, p.muted)
    };
    kui_ui::div(ui)
        .id_u64(zoom_opt_eid(base, z))
        .role(kgpui::Role.MenuItem)
        .aria_label(lbl)
        .tab_index(0)
        .checked(checked)
        .w_full()
        .h(32.0)
        .px_pad(10.0)
        .rounded(6.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(lead)
        .child(
            kui_ui::text_el(ui, lbl)
                .flex_1()
                .min_w_0()
                .text_size(13.0)
                .font_weight(if checked { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if checked { p.ink } else { p.text })
                .truncate()
        )
        .child(kui::pro_check_draw(
            ui,
            key(base, str("cfg-zchk-", zoom_slug(z))),
            checked,
            14.0,
            false,
            br_blue,
        ))
}

fn build_popover_overlay(
    s: const BrandRegionsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pop: OpenPopover,
    is_open: bool,
    pop_amt: f32,
    br_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let page_root_id = key(base, "page-root");
    let pb = ui.bounds_of(page_root_id);
    let anchor_id = match pop {
        More => key(base, "more-anchor"),
        Tags => key(base, "flt-tags"),
        Topics => key(base, "flt-topics"),
        Platforms => key(base, "flt-platforms"),
        ChartConfig => key(base, "chart-config-btn"),
        None => 0,
    };
    let ab = ui.bounds_of(anchor_id);
    if pb.size.width <= 1.0 || ab.size.width <= 1.0 {
        if is_open { ui.request_animation_frame(); }
        return kui_ui::div(ui), false;
    }

    let min_w: f32 = match pop {
        More => 184.0,
        Tags => 188.0,
        Topics => 196.0,
        Platforms => 196.0,
        ChartConfig => 236.0,
        None => 184.0,
    };
    let align_end = pop != OpenPopover.ChartConfig;
    let top_px = (ab.origin.y + ab.size.height - pb.origin.y) + 5.0;
    let max_left = max(8.0, pb.size.width - min_w - 8.0);
    let raw_left = if align_end {
        (ab.origin.x + ab.size.width - pb.origin.x) - min_w
    } else {
        ab.origin.x - pb.origin.x
    };
    let left_px = kui_ui::clampf(raw_left, 8.0, max_left);

    var panel = kui_ui::div(ui)
        .id_u64(key(base, "active-popover"))
        .role(kgpui::Role.Menu)
        .w(min_w)
        .p(4.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(1.0);
    if is_open {
        ui.nodes[panel.idx].style.stop_propagation = true;
    }

    match pop {
        More => {
            panel = panel
                .child(build_more_menu_item(ui, base, 0, kui::tr(ui, "Export CSV", "导出 CSV"), kui::ProIcon.Download, p))
                .child(build_more_menu_item(ui, base, 1, kui::tr(ui, "Copy link", "复制链接"), kui::ProIcon.ExternalArrow, p))
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(build_more_menu_item(ui, base, 2, kui::tr(ui, "Report settings", "报表设置"), kui::ProIcon.Settings, p));
        },
        Tags => {
            panel = panel.child(
                kui_ui::div(ui).px_pad(10.0).pt(5.0).pb(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Tags", "标签")).text_size(12.0).font_medium().text_color(p.faint))
            );
            for oi in 0..3 {
                let checked = ((s.tags_mask >> oi) & 1) != 0;
                panel = panel.child(build_filter_option_item(ui, base, "tags", oi, TAG_OPTIONS[oi], TAG_ICON_SVG, checked, br_blue, p));
            }
            if s.tags_mask != 0 {
                panel = panel
                    .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "flt-clear")).role(kgpui::Role.MenuItem).tab_index(0)
                            .w_full().h(32.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().gap(9.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Clear", "清除筛选")).text_size(13.0).text_color(p.text))
                    );
            }
        },
        Topics => {
            panel = panel.child(
                kui_ui::div(ui).px_pad(10.0).pt(5.0).pb(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Topics", "主题")).text_size(12.0).font_medium().text_color(p.faint))
            );
            for oi in 0..3 {
                let checked = ((s.topics_mask >> oi) & 1) != 0;
                panel = panel.child(build_filter_option_item(ui, base, "topics", oi, TOPIC_OPTIONS[oi], HASH_ICON_SVG, checked, br_blue, p));
            }
            if s.topics_mask != 0 {
                panel = panel
                    .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "flt-clear")).role(kgpui::Role.MenuItem).tab_index(0)
                            .w_full().h(32.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().gap(9.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Clear", "清除筛选")).text_size(13.0).text_color(p.text))
                    );
            }
        },
        Platforms => {
            panel = panel.child(
                kui_ui::div(ui).px_pad(10.0).pt(5.0).pb(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Platforms", "平台")).text_size(12.0).font_medium().text_color(p.faint))
            );
            for oi in 0..4 {
                let checked = ((s.platforms_mask >> oi) & 1) != 0;
                panel = panel.child(build_filter_option_item(ui, base, "platforms", oi, PLATFORM_OPTIONS[oi], AI_BUBBLE_SVG, checked, br_blue, p));
            }
            if s.platforms_mask != 0 {
                panel = panel
                    .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "flt-clear")).role(kgpui::Role.MenuItem).tab_index(0)
                            .w_full().h(32.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().gap(9.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Clear", "清除筛选")).text_size(13.0).text_color(p.text))
                    );
            }
        },
        ChartConfig => {
            panel = panel.child(
                kui_ui::div(ui).px_pad(10.0).pt(5.0).pb(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Chart config", "地图配置")).text_size(12.0).font_medium().text_color(p.faint))
            );
            let zooms = zoom_all();
            for z in zooms {
                panel = panel.child(build_zoom_option_item(ui, base, z, s.zoom == z, br_blue, p));
            }
            let shade_on = s.shading;
            let shade_lbl = if shade_on {
                kui::tr(ui, "Shading on", "深浅着色已开启")
            } else {
                kui::tr(ui, "Shading off", "深浅着色已关闭")
            };
            let shade_desc = if shade_on {
                kui::tr(ui, "Deeper blue for higher values", "数值越高蓝色越深")
            } else {
                kui::tr(ui, "Countries with data in one tone", "有数据国家使用同一色调")
            };
            panel = panel
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "cfg-shading"))
                        .role(kgpui::Role.MenuItem)
                        .aria_label(shade_lbl)
                        .tab_index(0)
                        .checked(shade_on)
                        .w_full()
                        .py_pad(6.0)
                        .px_pad(10.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .child(kui::pro_svg(ui, LAYERS_ICON_SVG, 14.0, 24.0, p.muted))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                                .child(kui_ui::text_el(ui, shade_lbl).text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, shade_desc).text_size(11.5).text_color(p.faint).truncate())
                        )
                        .child(kui::pro_check_draw(ui, key(base, "cfg-schk"), shade_on, 14.0, true, br_blue))
                );
        },
        None => {},
    }

    let pop_wrap = kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(22)
        .left(left_px)
        .top(top_px - 5.0 * (1.0 - pop_amt))
        .opacity(pop_amt)
        .child(panel);
    return pop_wrap, true;
}

fn build_tooltip_measure_row(
    ui: kui_ui::Ui&,
    base: u64,
    region: const BrandRegionRow&,
    m: BrandRegionsMeasure,
    active_measure: BrandRegionsMeasure,
    br_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let on = active_measure == m;
    let m_val = kui_ui::clampf(region.metric(m), 0.0, 100.0);
    let m_lbl = measure_long_label(ui, m);
    let shown, dy = kui::pro_rolling_value(ui, key(base, str("br-tip-num-", measure_slug(m))), m_val);
    let val_buf = format_pct(shown as f32);
    kui_ui::div(ui)
        .h(26.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, m_lbl)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(12.0)
                .text_color(if on { p.ink } else { p.muted })
        )
        .child(
            kui_ui::div(ui)
                .w(36.0)
                .flex_none()
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    key(base, str("br-tip-bar-", measure_slug(m))),
                    m_val / 100.0,
                    if on { br_blue } else { p.muted.opacity(0.55) },
                    p.chip,
                    3.5,
                    2.0,
                ))
        )
        .child(
            kui_ui::div(ui)
                .min_w(40.0)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(
                    kui_ui::text_el(ui, val_buf)
                        .relative()
                        .top(dy)
                        .text_size(12.0)
                        .font_weight(if on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(if on { p.strong } else { p.ink })
                        .whitespace_nowrap()
                )
        )
}

fn build_country_tooltip(
    ui: kui_ui::Ui&,
    base: u64,
    region: const BrandRegionRow&,
    date_lbl: const u8[:],
    active_measure: BrandRegionsMeasure,
    glide_tx: f32,
    glide_ty: f32,
    tip_w: f32,
    tip_amt: f32,
    br_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var m_col = kui_ui::div(ui).mt(6.0).flex_col();
    let all_m = measure_all();
    for m in all_m {
        m_col = m_col.child(build_tooltip_measure_row(ui, base, region, m, active_measure, br_blue, p));
    }

    let card = kui_ui::div(ui)
        .id_u64(key(base, "map-tooltip"))
        .role(kgpui::Role.Status)
        .w(tip_w)
        .pt(10.0)
        .px_pad(12.0)
        .pb(8.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .pb(8.0)
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(render_country_flag(ui, region.flag, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .overflow_hidden()
                        .child(kui::pro_swap_label(
                            ui,
                            key(base, "br-tip-country"),
                            region.name,
                            13.0,
                            p.strong,
                            true,
                        ))
                )
                .child(
                    kui_ui::text_el(ui, date_lbl)
                        .flex_none()
                        .text_size(12.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        )
        .child(m_col);

    kui_ui::div(ui)
        .absolute()
        .left(glide_tx)
        .top(glide_ty - 4.0 * (1.0 - tip_amt))
        .opacity(tip_amt)
        .child(card)
}

fn build_skeleton_row(ui: kui_ui::Ui&, si: i64, w_bar: f32, skel_phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .h(29.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 11.0, 2.5, skel_phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, w_bar, 9.0, 4.0, skel_phase))
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 76.0, 9.0, 4.0, skel_phase));
    if si > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn build_region_row(
    ui: kui_ui::Ui&,
    base: u64,
    ri: i64,
    row: const BrandRegionRow&,
    measure: BrandRegionsMeasure,
    safe_max: f32,
    is_on: bool,
    compact_split: bool,
    br_blue: kgpui::Hsla,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let val = row.metric(measure);
    let delta = row.change.get(measure);
    let delta_color = if delta >= 0.05 {
        up_color
    } else if delta <= -0.05 {
        down_color
    } else {
        p.muted
    };
    let bar_ratio = kui_ui::clamp01(val / safe_max);
    let val_pct = format_pct(val);
    let del_pct = format_delta_pct(delta);
    let aria = str(row.name, ": ", measure_long_label(ui, measure), " ", val_pct, ", ", del_pct, " on the period before");

    let shown_val, val_dy = kui::pro_rolling_value(ui, kui_ui::eid_child(key(base, "br-rval"), row.id), val);
    let shown_buf = format_pct(shown_val as f32);

    var btn = kui_ui::div(ui)
        .id_u64(region_row_eid(base, row.id))
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .selected(is_on)
        .w_full()
        .h(29.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if is_on { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .flex_1()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(render_country_flag(ui, row.flag, p))
                .child(kui_ui::text_el(ui, row.name).min_w_0().truncate().text_size(12.5).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(if compact_split { 7.0 } else { 9.0 })
                .child(
                    kui_ui::div(ui)
                        .w(if compact_split { 32.0 } else { 44.0 })
                        .flex_none()
                        .child(kui::pro_spring_bar_keyed(
                            ui,
                            kui_ui::eid_child(key(base, "br-rbar"), row.id),
                            bar_ratio,
                            if is_on { br_blue } else { br_blue.opacity(0.65) },
                            p.chip,
                            3.0,
                            1.5,
                        ))
                )
                .child(
                    kui_ui::div(ui)
                        .min_w(40.0)
                        .flex_none()
                        .flex_row()
                        .justify_end()
                        .child(
                            kui_ui::text_el(ui, shown_buf)
                                .relative()
                                .top(val_dy)
                                .text_size(12.5)
                                .font_medium()
                                .text_color(p.strong)
                                .whitespace_nowrap()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .min_w(42.0)
                        .flex_none()
                        .flex_row()
                        .justify_end()
                        .child(kui::pro_swap_label(
                            ui,
                            kui_ui::eid_child(key(base, "br-rdel"), row.id),
                            del_pct,
                            12.0,
                            delta_color,
                            false,
                        ))
                )
        );
    if is_on {
        btn = btn.border_1().border_color(br_blue.opacity(0.28));
    }
    var wrap = kui_ui::div(ui).w_full().child(btn);
    if ri > 0 && !is_on {
        wrap = wrap.border_t_1().border_color(p.line);
    }
    wrap
}

// --- Main Page Render ---

fn render_page(s: BrandRegionsScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    let stack_layout = page_w < 540.0;
    let compact_split = page_w < 780.0;
    let mobile = page_w < 500.0;

    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }
    if !s.last_vb_init {
        let init_vb = zoom_view_box(s.zoom);
        s.last_vx = init_vb[0];
        s.last_vy = init_vb[1];
        s.last_vw = init_vb[2];
        s.last_vh = init_vb[3];
        s.last_vb_init = true;
    }

    let target_card_h = round(kui_ui::clampf(
        (page_w - (if compact_split { 36.0 } else { 64.0 })) * 0.54,
        368.0,
        468.0,
    ));

    // Process all frame inputs against the previously-rendered viewBox and rankings
    let pre_rows = s.ranked_regions();
    s.handle_inputs(
        ui,
        base,
        pre_rows,
        s.last_vx,
        s.last_vy,
        s.last_vw,
        s.last_vh,
        page_w,
        target_card_h,
        stack_layout,
        compact_split,
    );

    if s.open_popover != OpenPopover.None {
        s.last_popover = s.open_popover;
    }

    // Loading skeleton shimmer & map breathing pulse
    let elapsed = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let skel_phase: f32 = if rm {
        0.25
    } else {
        let cyc = elapsed / 1.6;
        cyc - floor(cyc)
    };
    if s.loading && !rm {
        ui.request_animation_frame();
    }
    let map_pulse: f32 = if !s.loading || rm {
        1.0
    } else {
        0.55 + 0.45 * (0.5 + 0.5 * cos(elapsed * TAU / 1.6))
    };

    let br_blue = if p.dark { kui_ui::rgb(0x4d8dff) } else { kui_ui::rgb(0x0060e2) };
    let up_color = if p.dark { kui_ui::rgb(0x3dd68c) } else { kui_ui::rgb(0x12a150) };
    let down_color = if p.dark { kui_ui::rgb(0xff6369) } else { kui_ui::rgb(0xe5484d) };
    let thumb_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };

    // Fresh ranked rows & max metric after input mutations
    let scaled_rows = s.ranked_regions();
    var max_val: f32 = 0.0;
    for row in scaled_rows {
        let mv = row.metric(s.measure);
        if mv > max_val { max_val = mv; }
    }

    let brand_heading: const u8[:] = if s.has_brand && s.brand.len > 0 {
        s.brand
    } else {
        kui::tr(ui, "Brand", "品牌洞察")
    };

    // --- Header Block: Brand heading + 7 Tabs (sliding underline) + More + Answers ---
    let tabs_surface_id = key(base, "tabs-strip");
    let active_tab_id = tab_eid(base, s.active_tab);
    let uline_ready = ui.bounds_of(tabs_surface_id).size.width >= 1.0
        && ui.bounds_of(active_tab_id).size.width >= 1.0;

    var tabs_strip = kui_ui::div(ui)
        .id_u64(tabs_surface_id)
        .role(kgpui::Role.TabList)
        .aria_label(str(brand_heading, " insights"))
        .relative()
        .flex_1()
        .min_w_0()
        .overflow_x_scroll()
        .flex_row()
        .items_center()
        .gap(if compact_split { 4.0 } else { 12.0 })
        .child(kui::pro_underline_indicator(ui, tabs_surface_id, active_tab_id, 1.5, p.strong));

    let all_tabs = tab_all();
    for tab in all_tabs {
        tabs_strip = tabs_strip.child(build_tab_btn(ui, base, tab, s.active_tab == tab, uline_ready, compact_split, p));
    }

    let more_open = s.open_popover == OpenPopover.More;
    let more_btn = kui_ui::div(ui)
        .id_u64(key(base, "more-anchor"))
        .relative()
        .flex_none()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "more-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "More", "更多操作"))
                .tab_index(0)
                .expanded(more_open)
                .size(28.0)
                .flex_none()
                .rounded(7.0)
                .bg(if more_open { p.select } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.MoreHorizontal, 15.0, if more_open { p.ink } else { p.muted }))
        );

    let ans_count_buf = format_answers_count(s.answers);
    let answers_txt = if s.loading {
        str("– ", kui::tr(ui, "answers", "条回答"))
    } else {
        str(ans_count_buf, " ", kui::tr(ui, "answers", "条回答"))
    };
    let answers_btn = kui_ui::div(ui)
        .id_u64(key(base, "answers-btn"))
        .role(kgpui::Role.Button)
        .aria_label(answers_txt)
        .tab_index(0)
        .h(28.0)
        .px_pad(if compact_split { 8.0 } else { 10.0 })
        .flex_none()
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(if compact_split { 5.0 } else { 6.0 })
        .child(kui::pro_swap_label(
            ui,
            key(base, "answers-lbl"),
            answers_txt,
            if compact_split { 12.5 } else { 13.0 },
            p.ink,
            true,
        ))
        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 13.0, p.muted));

    let header_block = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .mb(10.0)
                .child(
                    kui_ui::text_el(ui, brand_heading)
                        .text_size(24.0)
                        .line_height(32.0)
                        .font_medium()
                        .text_color(p.strong)
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .border_b_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(if compact_split { 8.0 } else { 12.0 })
                .child(tabs_strip)
                .child(
                    kui_ui::div(ui)
                        .pb(6.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(if compact_split { 6.0 } else { 8.0 })
                        .child(more_btn)
                        .child(answers_btn)
                )
        );

    // --- Toolbar Row: Period Segmented Control (sliding pill) + Filter Triggers ---
    let period_surface_id = key(base, "period-seg");
    let active_period_id = period_eid(base, s.period);
    let period_pill_ready = ui.bounds_of(period_surface_id).size.width >= 1.0
        && ui.bounds_of(active_period_id).size.height >= 1.0;

    var period_seg = kui_ui::div(ui)
        .id_u64(period_surface_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Period", "统计周期"))
        .relative()
        .flex_none()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, period_surface_id, active_period_id, 6.0, thumb_bg, p.line, true));

    let all_periods = period_all();
    for per in all_periods {
        period_seg = period_seg.child(build_period_pill(ui, base, per, s.period == per, period_pill_ready, thumb_bg, p));
    }

    let filters_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .flex_wrap()
        .gap(8.0)
        .child(build_filter_trigger(
            ui, base, "tags", kui::tr(ui, "Tags", "标签"), TAG_ICON_SVG,
            popcount_bits(s.tags_mask, 3), s.open_popover == OpenPopover.Tags, br_blue, p,
        ))
        .child(build_filter_trigger(
            ui, base, "topics", kui::tr(ui, "Topics", "主题"), HASH_ICON_SVG,
            popcount_bits(s.topics_mask, 3), s.open_popover == OpenPopover.Topics, br_blue, p,
        ))
        .child(build_filter_trigger(
            ui, base, "platforms", kui::tr(ui, "Platforms", "平台"), LAYERS_ICON_SVG,
            popcount_bits(s.platforms_mask, 4), s.open_popover == OpenPopover.Platforms, br_blue, p,
        ));

    let toolbar_row = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .flex_wrap()
        .gap(12.0)
        .child(period_seg)
        .child(filters_row);

    // --- Left Map Stage: Chart config + Spring-Zoomed 175-Country World Map + Centroid Tooltip + Legend ---
    let cfg_open = s.open_popover == OpenPopover.ChartConfig;
    let chart_cfg_btn = kui_ui::div(ui)
        .id_u64(key(base, "chart-config-btn"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Chart config", "地图配置"))
        .tab_index(0)
        .expanded(cfg_open)
        .h(28.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(6.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(if cfg_open { p.line_strong } else { p.line })
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Chart config", "地图配置")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "·").text_size(13.0).text_color(p.faint))
        .child(kui::pro_swap_label(ui, key(base, "cfg-zoom-lbl"), zoom_label(ui, s.zoom), 12.0, br_blue, true))
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let tvb = zoom_view_box(s.zoom);
    let vx = kui::pro_spring_f32(ui, key(base, "br-zoom-vx"), tvb[0], 0.34);
    let vy = kui::pro_spring_f32(ui, key(base, "br-zoom-vy"), tvb[1], 0.34);
    let vw = max(10.0, kui::pro_spring_f32(ui, key(base, "br-zoom-vw"), tvb[2], 0.34));
    let vh = max(10.0, kui::pro_spring_f32(ui, key(base, "br-zoom-vh"), tvb[3], 0.34));
    s.last_vx = vx;
    s.last_vy = vy;
    s.last_vw = vw;
    s.last_vh = vh;

    let stage_id = key(base, "map-stage");
    let sb = ui.bounds_of(stage_id);
    let fallback_stage_w: f32 = if stack_layout {
        max(240.0, page_w - 52.0)
    } else if compact_split {
        max(220.0, page_w - 332.0)
    } else {
        max(260.0, page_w - 428.0)
    };
    let fallback_stage_h: f32 = if stack_layout { 240.0 } else { max(240.0, target_card_h - 56.0) };
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5 || abs(ui.viewport_h - s.last_vp_h) > 0.5;
    let stage_w = if sb.size.width > 40.0 && !vp_changed { max(120.0, sb.size.width) } else { fallback_stage_w };
    let stage_h = if sb.size.height > 40.0 && !vp_changed { max(120.0, sb.size.height) } else { fallback_stage_h };
    if sb.size.width <= 1.0 { ui.request_animation_frame(); }

    let pad_top: f32 = 4.0;
    let pad_bot: f32 = 20.0;
    let avail_w = max(80.0, stage_w - 8.0);
    let avail_h = max(80.0, stage_h - pad_top - pad_bot);
    let fit_scale = min(avail_w / vw, avail_h / vh);
    let drawn_w = vw * fit_scale;
    let drawn_h = vh * fit_scale;
    let map_left = (stage_w - drawn_w) * 0.5;
    let map_top = pad_top + (avail_h - drawn_h) * 0.5;

    // Centroid-anchored country inspection card (hidden when centroid outside viewBox; smooth spring glide)
    let tip_w: f32 = if mobile { 196.0 } else { 236.0 };
    let tip_h: f32 = 128.0;
    var tip_open = false;
    if !s.loading && !s.empty && s.hovered_id.len > 0 {
        let r_idx = find_row_idx_by_id(scaled_rows, s.hovered_id);
        let c_idx = world_country_find(s.hovered_id);
        if r_idx >= 0 && c_idx >= 0 {
            let fx = WORLD_COUNTRIES[c_idx].cx as f32;
            let fy = WORLD_COUNTRIES[c_idx].cy as f32;
            if fx >= vx && fx <= vx + vw && fy >= vy && fy <= vy + vh {
                let anchor_x = map_left + (fx - vx) * fit_scale;
                let anchor_y = map_top + (fy - vy) * fit_scale;
                let place_left = (fx - vx) / vw > 0.55;
                let raw_tx = if place_left { anchor_x - tip_w - 16.0 } else { anchor_x + 16.0 };
                let tx = kui_ui::clampf(raw_tx, 8.0, max(8.0, stage_w - tip_w - 8.0));
                let ty = kui_ui::clampf(anchor_y - tip_h * 0.5, 4.0, max(4.0, stage_h - tip_h - 4.0));
                tip_open = true;
                s.tip_has_cache = true;
                s.tip_cache_row = scaled_rows[r_idx];
                s.tip_cache_tx = tx;
                s.tip_cache_ty = ty;
            }
        }
    }

    let tip_amt = kui::pro_phase(ui, key(base, "map-tooltip-pres"), tip_open, 0.16, 0.12);
    let map_canvas = render_world_map_canvas(
        ui, p, scaled_rows, s.measure, max_val,
        s.shading, s.loading, s.empty, s.hovered_id,
        vx, vy, vw, vh, drawn_w, drawn_h, map_pulse, br_blue,
    );

    let map_aria = str("World map, ", measure_long_label(ui, s.measure), " by country");
    var map_stage = kui_ui::div(ui)
        .id_u64(stage_id)
        .role(kgpui::Role.Image)
        .aria_label(map_aria)
        .relative()
        .w_full()
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(map_left)
                .top(map_top)
                .w(drawn_w)
                .h(drawn_h)
                .overflow_hidden()
                .child(map_canvas)
        );
    if stack_layout {
        map_stage = map_stage.h(240.0).flex_none();
    } else {
        map_stage = map_stage.flex_1().min_h(280.0);
    }
    if s.hovered_id.len > 0 && !s.loading && !s.empty {
        map_stage = map_stage.cursor_pointer();
    }

    if s.tip_has_cache && tip_amt > 0.001 {
        let glide_tx = kui::pro_spring_f32(ui, key(base, "br-tip-tx"), s.tip_cache_tx, 0.18);
        let glide_ty = kui::pro_spring_f32(ui, key(base, "br-tip-ty"), s.tip_cache_ty, 0.18);
        let date_str: const u8[:] = if s.date_label.len > 0 { s.date_label } else { "Nov 23" };
        map_stage = map_stage.child(build_country_tooltip(
            ui, base, s.tip_cache_row, date_str, s.measure,
            glide_tx, glide_ty, tip_w, tip_amt, br_blue, p,
        ));
    }

    if s.empty && !s.loading {
        map_stage = map_stage.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .px_pad(16.0)
                .child(
                    kui_ui::div(ui)
                        .max_w(300.0)
                        .child(kui::pro_empty_state(
                            ui,
                            kui::ProIcon.Globe,
                            kui::tr(ui, "No answers yet", "暂无回答数据"),
                            kui::tr(ui, "Once your prompts run in a few countries, they show up here.", "当提问在多个国家与地区运行后，地域分布将显示在此处。"),
                        ))
                )
        );
    }

    let show_legend = s.shading && !s.loading && !s.empty && scaled_rows.len > 0;
    var map_col = kui_ui::div(ui)
        .relative()
        .min_w_0()
        .p(if mobile { 10.0 } else { 14.0 })
        .flex_col()
        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(chart_cfg_btn))
        .child(map_stage);
    if stack_layout {
        map_col = map_col.w_full().flex_none();
    } else {
        map_col = map_col.flex_1();
    }

    if show_legend {
        let leg_val, leg_dy = kui::pro_rolling_value(ui, key(base, "br-legend-max"), max_val);
        let leg_buf = format_pct(leg_val as f32);
        map_col = map_col.child(
            kui_ui::div(ui)
                .id_u64(key(base, "map-legend"))
                .absolute()
                .left(18.0)
                .bottom(14.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Low", "低")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .w(88.0)
                        .h(6.0)
                        .flex_none()
                        .rounded(3.0)
                        .bg_gradient(br_blue.opacity(0.18), br_blue.opacity(0.82), 0.0)
                )
                .child(
                    kui_ui::text_el(ui, leg_buf)
                        .relative()
                        .top(leg_dy)
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
    }

    // --- Right Column: Measure Switcher (sliding pill) + Header + Ranked Country List ---
    let measure_surface_id = key(base, "measure-seg");
    let active_measure_id = measure_eid(base, s.measure);
    let measure_pill_ready = ui.bounds_of(measure_surface_id).size.width >= 1.0
        && ui.bounds_of(active_measure_id).size.height >= 1.0;

    var measure_seg = kui_ui::div(ui)
        .id_u64(measure_surface_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Measure", "统计指标"))
        .relative()
        .w_full()
        .flex_none()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, measure_surface_id, active_measure_id, 6.0, thumb_bg, p.line, true));

    let all_measures = measure_all();
    for m in all_measures {
        measure_seg = measure_seg.child(build_measure_pill(
            ui, base, m, s.measure == m, measure_pill_ready, compact_split, thumb_bg, p,
        ));
    }

    let col_head = kui_ui::div(ui)
        .mt(6.0)
        .w_full()
        .h(24.0)
        .px_pad(8.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .child(kui_ui::text_el(ui, kui::tr(ui, "REGION", "国家 / 地区")).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
        .child(kui::pro_swap_label(
            ui,
            key(base, "br-col-head-lbl"),
            measure_upper_label(ui, s.measure),
            10.0,
            p.muted,
            true,
        ));

    var list_body = kui_ui::div(ui);
    if s.loading {
        let skel_widths: f32[10] = [120.0, 96.0, 84.0, 110.0, 72.0, 90.0, 104.0, 80.0, 98.0, 88.0];
        var skel_col = kui_ui::div(ui).w_full().flex_col();
        for si in 0..10 {
            skel_col = skel_col.child(build_skeleton_row(ui, si, skel_widths[si], skel_phase, p));
        }
        list_body = skel_col;
    } else if scaled_rows.len == 0 {
        list_body = kui_ui::div(ui).w_full().pt(8.0).child(kui::pro_empty_state(
            ui,
            kui::ProIcon.List,
            kui::tr(ui, "No regions yet", "暂无地区排名"),
            kui::tr(ui, "Countries show up as answers come in from them.", "收到来自各国的回答后，排名列表将自动展示。"),
        ));
    } else {
        var rows_col = kui_ui::div(ui).w_full().flex_col();
        let safe_max = max(1.0, max_val);
        for ri in 0..scaled_rows.len {
            let is_on = s.hovered_id.len > 0 && s.hovered_id == scaled_rows[ri].id;
            rows_col = rows_col.child(build_region_row(
                ui, base, ri, scaled_rows[ri], s.measure, safe_max,
                is_on, compact_split, br_blue, up_color, down_color, p,
            ));
        }
        list_body = kui::pro_view_transition(
            ui,
            key(base, "regions-list-tx"),
            measure_index(s.measure),
            rows_col,
        );
    }

    var list_scroll = kui_ui::div(ui)
        .id_u64(key(base, "regions-scroll"))
        .role(kgpui::Role.List)
        .aria_label(str("Regions by ", measure_long_label(ui, s.measure)))
        .tab_index(0)
        .focus_ring(p.focus)
        .flex_1()
        .min_h_0()
        .overflow_y_scroll()
        .child(list_body);
    if stack_layout {
        list_scroll = list_scroll.max_h(420.0);
    }

    var right_side = kui_ui::div(ui)
        .min_h_0()
        .pt(10.0)
        .px_pad(if compact_split { 10.0 } else { 12.0 })
        .pb(4.0)
        .flex_col()
        .child(measure_seg)
        .child(col_head)
        .child(list_scroll);
    if stack_layout {
        right_side = right_side.w_full().border_t_1().border_color(p.line_strong);
    } else {
        right_side = right_side
            .w(if compact_split { 268.0 } else { 336.0 })
            .flex_none()
            .border_l_1()
            .border_color(p.line_strong);
    }

    var split_card = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden();
    if stack_layout {
        split_card = split_card.flex_col().child(map_col).child(right_side);
    } else {
        split_card = split_card.flex_none().h(target_card_h).flex_row().child(map_col).child(right_side);
    }

    let scroll = kui_ui::div(ui)
        .id_u64(key(base, "scroll"))
        .size_full()
        .min_h_0()
        .overflow_y_scroll()
        .pt(if mobile { 14.0 } else if compact_split { 20.0 } else { 28.0 })
        .px_pad(if mobile { 12.0 } else if compact_split { 18.0 } else { 32.0 })
        .pb(if mobile { 16.0 } else { 24.0 })
        .flex_col()
        .gap(if mobile { 12.0 } else { 16.0 })
        .child(header_block)
        .child(toolbar_row)
        .child(split_card);

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .child(scroll);

    // --- Measured-Anchor Floating Popover Overlay ---
    let is_pop_open = s.open_popover != OpenPopover.None;
    let active_pop = if is_pop_open { s.open_popover } else { s.last_popover };
    let pop_amt = kui::pro_phase(ui, key(base, "br-pop-pres"), is_pop_open, 0.16, 0.12);
    if active_pop != OpenPopover.None && pop_amt > 0.001 {
        let pop_wrap, has_pop = build_popover_overlay(s, ui, base, active_pop, is_pop_open, pop_amt, br_blue, p);
        if has_pop {
            if is_pop_open {
                page = page.child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "popover-scrim"))
                        .absolute()
                        .overlay()
                        .z_index(20)
                        .inset_0()
                );
            }
            page = page.child(pop_wrap);
        }
    }

    // --- Auto-Dismissing Bottom-Right Toast Banner (hover-paused) ---
    if s.toast_kind != 0 {
        let tab_toast = str(
            tab_label(ui, s.toast_tab),
            " ",
            kui::tr(ui, "opens here – this screen shows Regions", "将在此打开 — 当前界面展示国家与地区"),
        );
        let toast_msg: const u8[:] = if s.toast_kind == 1 {
            tab_toast
        } else if s.toast_kind == 2 {
            kui::tr(ui, "The answers open here", "采样回答列表将在此打开")
        } else if s.toast_kind == 3 {
            kui::tr(ui, "regions.csv downloaded", "已下载 regions.csv")
        } else if s.toast_kind == 4 {
            kui::tr(ui, "Link copied", "已复制链接")
        } else {
            kui::tr(ui, "Report settings open here", "报表设置将在此打开")
        };
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, toast_msg)
                .overlay()
                .z_index(25)
        );
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Northwind Frame or Standalone Mode) ---

fn render(s: BrandRegionsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    let fallback_w: f32 = if s.standalone {
        ui.viewport_w
    } else if ui.viewport_w < 680.0 {
        let inset: f32 = if s.shell.layout == kui::AppShellLayout.Flat { 0.0 } else { 18.0 };
        max(1.0, ui.viewport_w - inset)
    } else {
        let side_w = s.shell.page_sidebar_width(ui, shell_base);
        let inset: f32 = if s.shell.layout == kui::AppShellLayout.Flat { 0.0 } else { 10.0 };
        max(1.0, ui.viewport_w - side_w - inset)
    };
    let measured_w = ui.bounds_of(key(base, "page-root")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5 || abs(ui.viewport_h - s.last_vp_h) > 0.5;
    let page_w = if measured_w > 40.0 && !vp_changed { measured_w } else { fallback_w };
    if measured_w <= 1.0 { ui.request_animation_frame(); }

    let page = s.render_page(ui, base, page_w);
    s.last_vp_w = ui.viewport_w;
    s.last_vp_h = ui.viewport_h;

    if s.standalone {
        return page;
    }

    let items: kui::ShellNavItem[5] = [
        kui::ShellNavItem { id: "overview", label: kui::tr(ui, "Overview", "概览"), icon: kui::ProIcon.Grid },
        kui::ShellNavItem { id: "answer-engine-insights", label: kui::tr(ui, "Answer Engine Insights", "答案引擎洞察"), icon: kui::ProIcon.Bolt },
        kui::ShellNavItem { id: "my-website", label: kui::tr(ui, "My Website", "我的网站"), icon: kui::ProIcon.Globe },
        kui::ShellNavItem { id: "conversations", label: kui::tr(ui, "Conversations", "对话探索"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "actions", label: kui::tr(ui, "Actions", "自动化动作"), icon: kui::ProIcon.Refresh },
    ];
    let groups: kui::ShellNavGroup[1] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
    ];

    let ws_arg: const u8[:] = if s.custom_ws && s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname_arg: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_arg: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@northwind.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_arg,
        uname_arg,
        uemail_arg,
        items,
        groups,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(BrandRegionsEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: BrandRegionsScreen[16] = [BrandRegionsScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("brand-regions:preview") {
        init_screen(s, "brand-regions", false);
    }
    s.render(ui)
}

// --- Authentic 175-Country World Atlas (1000x440 coordinates, verbatim from brand_regions.rs) ---
let WORLD_COUNTRIES: WorldCountry[175] = [
    WorldCountry { id: "242", cx: 954, cy: 311, path_d: "M993,312L993.9,311.3L994.5,312.4L993.4,314.4L991.5,314.9L990.1,314.4L990.4,312.8L991.9,311.5ZM999.4,308.4L997.3,309.3L995.3,310.1L995.4,308.7L997.1,308L998,307.8L1000,306.6L1000,306.6L999.4,308.4ZM0,306.6L0,306.6L0,306.6L0.5,306.4L0.8,308.2L0.6,308.4L0.6,308.4L0,306.6Z" },
    WorldCountry { id: "834", cx: 598, cy: 270, path_d: "M596,249.4L596.4,249.8L606.6,257.6L606.8,259.8L610.8,263.6L609.4,268.3L609.5,270.4L611.3,271.8L611.3,272.8L610.5,275.1L610.6,276.2L610.4,278.1L611.2,280.4L612.3,284.2L613.2,285L610.9,287.2L607.8,288.6L606.1,288.6L605,289.7L603.1,289.8L602.3,290.3L599,289.2L596.9,289.5L596.3,284.4L595.4,282.6L594.9,281.6L592.2,280.9L590.6,279.7L588.8,279.1L587.7,278.5L586.6,277.5L585.2,272.7L583.6,270.6L583.1,268.4L583.4,266.4L582.9,262.9L584.1,262.7L585.1,261.3L586.3,259.4L587,258.6L587,257.3L586.4,256.5L586.2,255L587,254.5L587.2,252.2L586.1,250.1L587.1,249.6L590.2,249.7Z" },
    WorldCountry { id: "732", cx: 467, cy: 155, path_d: "M476.8,142.5L476.8,142.7L476.7,143.4L476.6,148.8L467.8,148.6L467.5,157.9L465,158.2L464.3,160.1L464.6,165.4L453.9,165.4L453.2,166.6L453.4,165.1L453.5,165.1L459.6,164.8L460,163.4L461.2,161.8L462.3,156.8L466.2,152.8L467.6,148.3L468.5,148L469.4,145.2L471.7,144.8L472.7,145.3L473.9,145.3L474.8,144.5L476.4,144.4L476.4,142.5Z" },
    WorldCountry { id: "124", cx: 290, cy: 46, path_d: "M210.9,71.5L210.5,71.5L208.3,68.5L207.7,67.3L204.5,66.1L205.4,63.5L207.2,61.7L205.4,60.5L207,58.2L206.2,56.1L207.5,54.7L210,53.4L211.7,51.6L209.6,49.9L210.5,46.8L211.1,45L210.4,43.8L210.1,42.7L210.5,41.4L207.4,42.2L203.7,43.7L203.7,42L203.5,40.9L202.2,40.2L200.2,40.1L217.4,26.7L228.3,19L231.2,19.5L232.9,20.4L234.7,20.6L237.6,19.8L240.8,19.2L243.3,19.4L247.4,18.5L251.2,18.1L251.4,18.9L253.5,18.4L255.1,17.5L256.2,17.7L257.1,19.4L261.4,18.1L259.7,19.6L262.5,19.3L264,18.7L266.2,18.8L268.1,19.6L271.7,20.4L274,20.7L276,20.6L277.4,21.6L273.5,22.6L276.5,23.1L282.1,22.8L284.2,22.5L284.9,23.7L288.2,22.7L287.2,21.8L289.2,21.1L291.7,21L293.5,20.8L294.5,21.3L295.3,22.4L297.7,22.2L300.2,23.2L303.6,22.8L306.4,22.9L307.4,21.6L309.5,21.2L311.9,21.9L309.9,23.9L312.8,22.2L314.3,22.3L317.2,20.3L316.3,19L314.9,18.3L317.1,16.2L320.8,14.9L322.9,15.2L324,16L324.5,18.1L321.9,19L325.1,19.4L323.2,21.5L327.3,19.9L328.4,21.2L326.5,22.7L327.1,24.1L330.5,22.6L333.5,20.8L335.5,18.7L338.1,18.8L340.7,19.1L342.5,20.1L341.8,21.1L339.4,22.2L339.9,23.3L338.8,24.3L333.7,25.8L330.6,26.1L329.1,25.5L327.6,26.6L324.1,28.4L322.7,29.4L319,31L316,31.1L313.6,32.1L312.2,33.6L309.5,33.9L305.4,35.9L300.8,38.6L298.4,40.6L296,43.6L298.8,44L298,46.4L297.5,48.5L301,47.9L304.2,49.1L305.7,50.1L306.5,51.4L308.8,52.1L310.4,53.3L314,53.5L316.2,53.7L314.4,56.1L313.5,59L313.3,62.2L315.3,64.9L317.5,64L320.4,61L321.7,56.5L320.9,55.1L325.3,53.8L328.9,51.8L331.2,49.9L332.1,48.2L332,45.9L330.6,43.9L334.8,41.2L335.4,39L337.3,35.1L339.1,34.6L342.2,35.2L344.2,35.5L346.4,34.8L347.8,35.7L349.5,37.1L349.5,38L353.2,38.2L351.9,40.3L350.7,43.5L352.5,43.9L353.2,45.5L357.1,44L360.7,41.2L362.7,40L363.2,42.3L364.3,45.6L365.2,48.8L363.5,50.5L365.7,52L367,53.6L370.3,54.3L371.3,55.2L371.3,57.5L372.9,57.9L373.4,59L372.3,62.2L370.2,63.3L368.2,64.3L364,65.4L360.1,67.8L356,68.3L351.2,67.6L347.7,67.6L345.3,67.8L342.4,70L338.8,71.3L333.7,75.3L329.8,78.1L332,77.6L337.5,73.6L343.5,71.1L347.1,70.8L348.6,72.3L345.6,74.3L345.1,77.6L345,79.9L347.6,81.5L351.7,81L355.3,77.6L354.7,79.8L355.9,80.9L352.2,83L346.2,84.8L343.3,86.1L339.8,88.4L338,88.2L338.9,85.5L344,82.9L340.1,83L337.3,83.4L336.4,81.6L338,77.4L337.3,76.5L335.5,77L335,76.2L332.3,78.5L330.6,80.9L329.1,82.4L327.9,82.9L327.1,83L326.5,83.8L322.1,83.8L318.4,83.8L317,84.4L313.5,86.7L313.1,86.9L311.8,88.2L309.6,88.2L307.2,88.2L305.8,88.7L306,89.3L305.8,90.3L305.6,90.6L301.7,92.2L299,92.7L295.4,94.4L294.8,94.4L294.1,93.9L294,93.5L294.2,93.1L295.3,92L297.2,90.2L298.7,88.3L299.4,85.6L300.2,82.7L298.4,81.3L299,80.7L298.8,80.3L298.1,80.3L297.9,79.8L298.1,79.1L297.5,79.4L296.9,79.3L297.2,79L296.8,78.7L296.9,77.9L295.6,76.9L294.2,75.9L292.5,74.7L290.8,73.6L288.2,74.5L287.5,74.5L285,73.7L282.8,74.1L281.1,73.2L278.9,72.7L277.4,72.5L276.9,72L277.5,70.3L276.7,70.3L276,71.5L271.1,71.5L263.1,71.5L255.1,71.5L248,71.5L241,71.5L234,71.5L226.8,71.5L224.5,71.5L217.5,71.5ZM325.3,34.8L327.6,33.7L330.5,33.7L330.1,34.2L326.7,35.5L325.2,35.5ZM351.2,13.3L349.9,12.4L350.6,11.9L351.5,11.7L355.6,11.9L358,12.8L357.8,13.3L355.8,13.3L353.9,13.2L351.6,13.4ZM332.3,35.7L333.6,35L334.4,35L334.6,35.5L332.9,36.8L332.1,36.6L332.1,35.9ZM329.1,9.8L327.5,10.4L324.9,10.3L323.2,9.9L324.9,9.2L328,8.8L329,9.3ZM332.7,6.2L331.8,6.2L328.6,6.2L328.5,5.8L332.1,5.8L333.1,6ZM329.3,4.6L330.9,5.1L329.9,5.5L327,5.8L325.9,5.5L325.7,5L326.2,4.5L328.4,4.6ZM338.2,10.7L335.4,10.5L331.1,10L331.3,9.2L331.9,8.5L330.8,7.8L327.2,7.7L325.6,7.2L327,6.7L330.6,6.8L332.1,7.2L335.6,7.2L336.6,7.6L335.7,8.2L337.4,8.5L338.2,8.9L340.6,8.9L343.1,9.1L346.3,8.7L350.1,8.6L352.9,8.7L354.4,9.3L354.2,9.9L352.7,10.3L349.6,10.6L347.5,10.5L342,10.7ZM302.7,5.4L305,5.6L303.9,6L300,6.3L298,5.9L299.9,5.5ZM304.3,4.6L306.3,4.8L303.8,5.1L300.9,5.1L301.1,4.9L303.4,4.5ZM371.6,64.6L369.7,66.5L367.2,69.1L369.1,68.1L370.4,68.7L369.2,69.7L371,70.6L372.3,69.8L374.4,70.7L372.9,73L374.7,72.4L374.5,74L374.6,75.9L372.8,78.6L371.7,78.8L370.3,78.2L371.6,75.7L371.1,75.3L367.4,77.9L366.1,77.8L368.2,76.4L366.2,75.6L363.6,75.8L359,75.7L358.9,74.8L360.8,73.8L360,72.9L362.7,71.1L366.9,66.4L368.9,64.7L371.3,63.7L372.3,63.8ZM330.3,28.7L331.9,29.4L333.7,30.1L333,31.2L334.7,31L335.5,31.8L333.2,32.6L330.4,32L330,30.9L327.1,32.2L323.2,33.4L323.6,32L320.6,32.2L323.3,31.1L325,29.3L327.4,27.2L328.7,27.4L328.3,28.4L329.6,28.1ZM352.4,14.1L354.7,13.4L358.1,14.3L360,15.2L359.6,15.9L363.5,15.5L364.5,16.7L368.6,17.4L369.7,18.2L370.2,20L366,21L369.7,22.3L372.5,22.7L374.1,24.7L377.2,24.8L375.6,26.3L370.5,28.9L368.6,27.9L366.8,25.8L364,26.1L363,27.4L364.2,28.7L366.3,29.7L366.8,30.3L366.8,32.6L365.1,34.3L362.8,33.7L358.8,31.8L360.5,33.8L361.8,35.2L361.6,36.1L356.5,35.1L352.9,33.7L351.2,32.6L352.3,31.9L350.1,30.7L347.9,29.6L347.5,30.3L341.3,30.7L340.2,29.9L342.7,28.2L346.5,28.2L350.9,27.9L350.8,27.1L352.3,26L356.4,23.9L356.5,23L356.2,22.3L354,21.3L350.6,20.6L352.2,20.1L351.2,18.9L349.6,18.8L348.6,18.1L347.1,18.7L343.4,18.9L336.8,18.5L333.2,17.9L330.4,17.7L329.4,17L332.2,16.2L329.5,16.1L330.7,14.3L333.7,12.8L336.3,12.1L341.5,11.7L339.1,12.7L339.5,13.8L342.6,12.4L347.9,11.8L349.5,13.5L348.2,14.6ZM326,11.1L329.8,11.2L332.9,11.6L328.6,13.1L326.1,13.4L322.7,14.7L320.6,14.6L321.1,13.1L322,12.3L323.7,11.6ZM278.1,8.1L282.7,7.1L287.6,6.2L290.3,6.2L293.1,6L291.4,7.1L289.3,7.5L287.6,7.6L283.4,8.2L280.2,8.4ZM200.6,56.8L203,56.6L199.3,59.8L199.2,62.1L198.3,62.1L198.1,60.8L198.5,59.5L198.1,58.6L198.9,57.3L199.9,56.5ZM314.7,4L318,4.2L322.2,4.6L322.8,5.2L322.9,5.7L320.2,5.6L317.8,5.2L313.9,5.1L316,4.7L314.3,4.5ZM208.2,73L206.6,73.4L203.8,72L203.9,71L202.7,69.9L202.9,69.1L201,68.5L201.4,66.9L202.2,66.2L204.1,66.9L205.1,67.3L207.1,67.6L207,68.7L207.1,70.1L208.5,71.3ZM277,10.6L279.1,11L283.7,11.1L284.9,11.5L286,12.2L283.1,12.6L276.9,13.8L273,15.1L271.9,15.8L265.8,16.7L265.9,15.9L262.8,15L264.6,14.2L267.7,13L270.8,11.9L270.4,10.9ZM304.8,8.5L306.7,8.3L308.5,8.3L308,9.1L306,9.8L299.5,10L294,10.7L291.2,10.7L291.6,10.2L296.3,9.5L287.8,9.7L285.6,9.4L290.1,8L292.3,7.6L296.7,8.1L298.8,9L301.8,9.1L301,7.7L303.4,7.2L305,7.3L304.7,8ZM301.8,12.9L303.1,13.6L302.3,15.3L301.4,16.6L303.6,17.5L306.1,18.4L305,19.2L301.6,19.4L302,20.2L300.6,20.9L297.4,20.6L294.7,20L292.3,20.2L287.9,20.8L282.6,21.1L278.9,21.3L279,20.4L277,19.8L275,20.1L274.5,18.5L276,18.3L279.4,18L282,18.1L284.9,17.7L281.7,17.3L277.5,17.4L274.8,17.4L274.7,16.7L280,16L277,16L274.4,15.5L277.7,14.2L279.9,13.5L286.2,12.5L287.7,12.8L285.7,13.6L290.6,13.1L292.1,14L295.3,13.1L296.3,13.6L295.7,15.4L297.6,14.6L298.4,12.9L300.3,12.6ZM312.4,13.5L311.6,12.4L314.7,11.6L316.5,11.9L320.1,11.7L320,12.2L317.4,13L319.4,13.8L317.4,15.3L313.6,16.1L311.9,15.9L311.3,15.2L308.2,13.8L308.9,13.3ZM302.7,12L305.3,11.9L306.3,12.3L303.3,13.4L301.8,12.2ZM323.1,7.3L323.7,7.9L322.9,8.7L320.8,9.8L317.7,9.9L316,9.7L317,8.8L313.9,8.9L315.2,7.8L317.1,7.9L320.3,7.4L322.8,7.5ZM333,2.6L334.6,2.3L336.4,2.2L335.9,2L340,2L341.7,2.5L344.3,2.7L347,2.9L347.6,3.6L349.3,4L346.5,4.3L342.3,5.2L339.1,5.3L335.6,5.2L334.2,4.7L334.8,4.2L336.5,3.9L333.3,3.9L331.8,3.6L331.3,3.1ZM342.1,1.4L344.9,1.2L346.9,1.2L350.4,1.1L353.3,0.7L355.4,0.8L357,1L358.8,0.6L361.2,0.5L364.3,0.4L369.6,0.3L370.4,0.4L375.5,0.3L379.1,0.3L382.8,0.4L387.3,0.5L390.9,0.6L393.9,0.8L393.6,1L389.1,1.4L384.8,1.5L383.1,1.7L386.8,1.7L382.3,2.3L379.2,2.6L375.5,3.5L371.7,3.6L370.4,3.9L364.9,4L367.2,4.1L365.8,4.3L366.7,4.9L364.7,5.4L361.6,5.7L360.3,6.2L357.4,6.6L357.4,6.9L360.5,6.9L360.2,7.2L354.6,8L350.3,7.6L344.8,7.9L342.3,7.7L338.9,7.6L339.4,7L343,6.7L343.2,5.7L344.3,5.6L348.5,6.2L346.9,5.4L344.3,5.1L346.3,4.6L349.7,4.4L350.6,4L348.6,3.5L348.4,3L353.1,3L354.4,3.1L357.5,2.8L353.7,2.6L347.6,2.7L344.9,2.4L343.9,2L342.2,1.7ZM351.5,23.6L349.8,24.2L347.5,24.3L347.8,23.3L349.5,22.1L351.5,21.8L352.6,22.4L352,23.3ZM314.1,19.4L314.5,20.2L312.6,20.9L310.6,20.3L308.8,20.5L307.1,19.6L309.4,19L311.6,18.2L313.1,18.7L313.9,19.1ZM349.2,68.9L350.1,68.6L352.9,69.4L354.8,70.6L354.6,71.2L353.5,71.2L350.8,70.3ZM347,77.5L347.3,79L348.9,79.4L351.1,79.3L349.5,80.6L348.5,80.8L346,79.5L345.7,78.4Z" },
    WorldCountry { id: "840", cx: 241, cy: 92, path_d: "M210.9,71.5L217.5,71.5L224.5,71.5L226.8,71.5L234,71.5L241,71.5L248,71.5L255.1,71.5L263.1,71.5L271.1,71.5L276,71.5L276.7,70.3L277.5,70.3L276.9,72L277.4,72.5L278.9,72.7L281.1,73.2L282.8,74.1L285,73.7L287.5,74.5L288.2,74.5L290.8,73.6L292.5,74.7L294.2,75.9L295.6,76.9L296.9,77.9L296.8,78.7L297.2,79L296.9,79.3L297.5,79.4L298.1,79.1L297.9,79.8L298.1,80.3L298.8,80.3L299,80.7L298.4,81.3L300.2,82.7L299.4,85.6L298.7,88.3L297.2,90.2L295.3,92L294.2,93.1L294,93.5L294.1,93.9L294.8,94.4L295.4,94.4L299,92.7L301.7,92.2L305.6,90.6L305.8,90.3L306,89.3L305.8,88.7L307.2,88.2L309.6,88.2L311.8,88.2L313.1,86.9L313.5,86.7L317,84.4L318.4,83.8L322.1,83.8L326.5,83.8L327.1,83L327.9,82.9L329.1,82.4L330.6,80.9L332.3,78.5L335,76.2L335.5,77L337.3,76.5L338,77.4L336.4,81.6L337.3,83.4L337.3,84.4L334.2,85.9L331.2,87L328.3,88L326.3,89.9L325.6,90.6L325,92.3L325.2,94L326.2,94.1L326.3,92.9L326.8,93.6L326.3,94.6L324.4,95.1L323.3,95L321.2,95.6L320.1,95.8L318.6,95.9L316.2,96.9L320,96.3L320.6,96.9L316.7,97.9L315.1,97.9L315.3,97.5L314.3,98.4L314.9,98.5L313.6,100.9L310.8,103.4L310.9,102.6L310.5,102.4L309.9,101.6L309.8,103.4L310.2,104L309.8,105.2L308.6,106.5L306.3,109.2L306.1,109.1L307.6,106.8L306.8,105.5L307.4,102.7L306.4,104.2L306.2,106.3L304.8,105.8L306.1,106.9L305.2,110.1L305.8,110.3L305.7,111.5L305,114.9L302.6,117.4L299.6,118.4L297.2,120.4L295.9,120.6L294.2,121.9L293.4,123.1L289.9,125.3L287.9,127L286.1,129.1L284.9,131.6L284.7,134L284.8,137L285.3,139.5L284.9,141.1L285.2,145.2L284.5,147.7L284.1,149.1L282.9,151.3L282,151.7L280.7,151.3L280.7,149.7L279.9,148.9L279.2,145.8L278.6,143L278.6,141.6L279.7,139.3L279.5,137.3L278.3,134.4L277.4,133.8L274.3,135.4L273.9,135.2L273,133.6L271.7,132.7L268.5,133.2L266.3,132.8L264.2,133L263,133.6L263.1,134.5L262.7,135.9L263,136.6L262.4,137.1L261.5,136.6L260.3,137.3L258.4,137.1L257,135.3L254.6,135.7L252.9,134.9L251.2,135.1L248.7,136L245.4,138.6L242.3,140.1L240.3,141.8L239.2,143.4L238.5,145.9L238.1,147.6L238.3,148.9L237.2,149L235.5,148.2L233.7,147.1L233.5,145.4L233.7,142.9L232.7,140.8L232.5,138.7L231.9,136.3L230.5,134.9L228.4,135L225.7,137.8L223.9,136.7L222.9,135.6L222.9,133.7L222.7,131.9L221.7,130.3L220.8,129.2L220.3,128L215.7,128L215.2,129.4L213.1,129.4L207.9,129.4L202.9,127L199.6,125.3L200.2,124.6L196.7,125L193.6,125.2L193.9,123.5L193.1,121.5L192.1,121.1L192.3,120.1L190.9,119.9L190.4,119L188.2,118.6L187.8,118.1L188.4,116.2L187.6,112.8L188,108.1L188.5,107.3L188,106.2L187.6,103.4L188.8,100.7L188.5,98.9L190.7,96.2L192.3,93.4L193.1,90.9L196.1,87.9L198.3,85L200.5,82.2L203.1,78L204.2,75.4L204.6,74L205.4,73.4L208,74.4L207.2,77.3L208.3,76.5L209.8,74ZM72.9,170L73.3,170.3L73.6,170.8L73.8,172.1L73.7,172.3L72.4,173.1L71.3,173.7L70.7,174.3L70.2,173.8L70.6,172.7L70.6,171.4L70.9,171L71.6,170.4L71.6,169.7L71.9,169.3L72.1,169.4ZM72.2,167.5L71.8,167.9L70.8,168.2L70.6,167.4L70.4,167.1L70.4,166.9L70.8,166.6L71.7,166.9ZM70.6,166L70.4,166.4L69,166.2L69.4,165.8ZM67.9,164L68.1,164.2L68.4,165.4L68.2,165.6L68,165.6L67.1,165.5L67,164.6L67,164.5ZM65,162.2L64.7,163L64.2,163.4L63.6,162.7L63.8,162.4L64.4,162.1ZM146.4,39.9L147.7,40.1L146.6,41.1L144.7,41.5L144,41L143.7,40.3ZM166.7,46.1L167.9,46.3L167.8,47.1L164.4,48.4L161,49.4L160.7,48.7L161.9,47.5L165,46.5ZM228.3,19L217.4,26.7L200.2,40.1L202.2,40.2L203.5,40.9L203.7,42L203.7,43.7L207.4,42.2L210.5,41.4L210.1,42.7L210.4,43.8L211.1,45L210.5,46.8L209.6,49.9L211.7,51.6L210,53.4L207.5,54.7L207.3,53.6L206.2,52.8L207.9,50.4L207.3,48.2L208.8,45.7L206.9,45.5L203.5,45.5L201.8,44.7L200.4,42.1L198.9,41.6L196.2,40.7L193,40.9L190.2,39.7L189,38.7L186,39.2L184.3,40.9L182.9,41.1L179.8,41.6L176.8,42.5L173.7,43L175.3,41.5L179.4,39.1L182.7,38.3L182.9,37.7L178.4,39L174.8,40.7L169.4,42.5L169.4,43.8L165.1,45.7L161.4,46.8L158.2,47.6L156.2,48.7L151.1,50.1L148.9,51.4L144.9,52.6L143.6,52.4L140.6,53.1L137.2,54.1L134.3,55L129.4,55.8L129.7,55.3L133.7,54L136.9,53.2L141.1,51.7L144.2,51.4L146.6,50.3L151.7,48.6L152.8,48.1L155.6,47.2L158.5,45.2L161.5,43.6L158,44.4L157.9,44L155.5,44.9L155.8,43.6L154,44.5L154.9,43.2L151.4,44.3L150,44.3L151.9,42.7L153.5,41.8L153.4,40.9L149.9,41.4L149.8,40.2L149.2,39.6L151.2,38.2L151,37.1L153.9,35.7L157.6,34.4L160.1,33.2L162,33L162.9,33.4L166.2,32.2L167.4,32.4L170.1,31.7L171.3,30.7L170.7,30.3L173.6,29.4L172.3,29.4L169.4,29.9L168,30.4L167.2,29.9L163.9,30.2L161.7,29.6L162.3,28.7L161.9,27.4L166.2,26.5L172.3,25.4L174,25.4L172,26.5L176.3,26.4L176.8,25.1L175.7,24.3L176,23.2L175.6,22.3L174,21.7L176.9,20.6L180.5,20.6L184.5,19.7L186.5,18.7L190.1,17.8L192.3,17.6L197.3,16.8L198.9,16.9L203.5,15.9L205.7,16.3L205.7,17.1L207.1,16.8L210.2,16.9L209.3,17.3L211.7,17.6L214,17.4L217.1,18L220.5,18.2L221.6,18.5L224.6,18.1L226.7,18.7ZM147.6,31.7L148.2,32.1L149.9,31.9L150.6,32.5L152.1,32.8L151.6,33.1L149.2,33.6L148.5,33.1L148.3,32.6L146.3,32.8L146.1,32.6Z" },
    WorldCountry { id: "398", cx: 659, cy: 75, path_d: "M705.3,70.8L704.6,72.9L702.8,73.1L704.2,76.2L703.6,77.6L698.4,76.6L699.3,82.1L698.4,82.8L694.1,84.1L698.7,89.6L697.4,90.4L698.3,92.3L696.6,91.8L694.9,90.6L691.1,90.3L687,90.2L686.2,90.6L682.2,89.2L681.1,89.9L681.4,91.8L676.9,90.7L675.5,91.1L675.5,92.5L674.2,93.1L671.8,95.4L671.5,97.7L670.5,97.7L669.3,96.2L666.1,96.1L664.7,93.4L663.5,93.4L662.6,90.2L658.9,87.8L654.8,88.1L652,88.6L648.8,85.7L646.4,84.5L641.9,82.2L641.3,82L635.7,83.8L639.3,95.6L638,95.8L635.6,93.2L633.7,92.3L631,93L630.2,94.1L629.9,93.3L630.1,92L629.3,90.8L626.2,89.7L624.3,86.9L622.7,86.1L622.4,85L624.8,85.3L624.3,83L626.2,82.5L628.4,83L628,80L626.9,78L624.6,78.2L622.3,77.4L620,78.8L617.9,79.4L616.5,78.9L616.3,77.4L614.2,75.3L612.5,75.4L609.9,73.3L610.6,71L609.7,70.4L610.6,67.2L613.5,68.9L613.2,66.7L616.9,63.5L620.5,63.5L626.3,65.5L629.4,66.7L631.4,65.4L635.1,65.4L638.6,66.9L639,66L642.3,66.1L642.3,64.8L637.8,62.8L639.4,61.3L638.6,60.6L640.5,59.8L638,57.9L638.6,56.9L646.6,55.9L647.4,55.2L652.5,54.2L653.9,53.1L658.3,53.7L660.5,56.6L662.5,55.9L665.8,56.8L666.5,58.4L668.6,58.2L672.8,55.6L672.4,56.4L676.5,58.6L685.6,65.9L686,64.4L690.1,66.1L693,65.4L694.6,65.9L696.6,67.6L698.6,68.2L700.2,69.4L703,69Z" },
    WorldCountry { id: "860", cx: 657, cy: 94, path_d: "M639.3,95.6L635.7,83.8L641.3,82L641.9,82.2L646.4,84.5L648.8,85.7L652,88.6L654.8,88.1L658.9,87.8L662.6,90.2L663.5,93.4L664.7,93.4L666.1,96.1L669.3,96.2L670.5,97.7L671.5,97.7L671.8,95.4L674.2,93.1L675.5,92.5L676.3,92.8L675,94.9L677.2,96.2L678.7,95.4L682.3,97.1L679.9,99.4L677.9,99.1L676.9,99.2L676.2,98.3L676.2,96.8L673.1,97.5L673,99.6L672.4,101.5L670.3,101.3L670.1,102.8L672.2,103.6L673.5,106L673.1,109.4L671,108.7L669.6,108.7L669,106.7L665.2,105.2L662.1,103.6L660,102L656.4,99.8L654.2,96.4L653.2,95.8L650.5,95.9L649.4,95.3L648.3,92.7L644.5,91L643,92.8L641.2,94L642,95.6Z" },
    WorldCountry { id: "598", cx: 910, cy: 270, path_d: "M898.9,255.7L903.7,258.3L908.8,260.5L910.7,262.4L912.1,264.3L912.3,266.6L916.8,268.9L917.3,270.9L914.7,271.4L915,273.9L917.2,276.4L918.5,280.4L920.1,280.3L919.8,282L921.8,282.6L920.9,283.3L923.6,284.9L923.1,286L921.2,286.3L920.7,285.3L918.3,284.9L915.6,284.3L913.8,281.9L912.5,279.8L911.5,276.5L908,274.8L905.5,275.9L903.6,277.1L903.6,279.9L901.2,281.2L899.7,280.6L896.8,280.4L898.2,268.1ZM931.7,259.7L932.7,260.9L932.9,262.9L931.9,263.9L931.5,261.7L931,260.2L929.8,259L928.2,257.3L926.3,256.2L927.1,255.3L928.6,256.4L929.5,257.2L930.6,258.1ZM927.2,268L925.6,268.9L924.1,269.8L922.6,269.8L920.4,268.7L918.8,267.7L919.2,266.5L921.7,267L923.2,266.7L923.8,264.9L924.2,264.8L924.3,266.8L926,266.5L926.9,265.2L928.6,263.9L928.4,261.6L930.1,261.6L930.6,262.2L930.4,264.3L929.3,266.6L927.8,266.9ZM937.2,266.1L938,267L939.1,269.4L940.3,270.7L939.8,271.7L938.9,272.1L937.9,270.7L936.9,268.2L936.6,265.3L937,265Z" },
    WorldCountry { id: "360", cx: 832, cy: 254, path_d: "M898.9,255.7L898.2,268.1L896.8,280.4L894.7,277.3L892,276.6L891.1,277.7L887.5,277.8L889.1,274.7L891,273.6L890.7,269.5L889.6,266.3L884.4,263.1L882.1,262.8L878,259.2L877.1,261.1L876,261.4L875.4,260L875.5,258.4L873.4,256.5L876.5,255.1L878.5,255.2L878.3,254.2L874.2,254.2L873.1,251.9L870.6,251.2L869.4,249.3L873.3,248.4L874.7,247.2L879.3,248.7L879.7,250.1L880.3,256.3L883.1,258.6L885.7,254.5L889,252.3L891.5,252.2L893.9,253.6L895.9,254.9ZM851.7,279.6L851.9,280.3L851.8,281.5L849.6,284.3L847.1,285.1L846.8,284.7L847.3,283.4L848.8,281.1ZM878.6,272L878.6,269.2L879.2,267.8L879.9,266.5L880.5,267.6L880.3,269.4ZM833.3,230L831.8,233.4L834,237L833.6,238.8L836.8,242.3L833.5,242.8L832.6,245.4L832.7,248.8L829.9,251.4L829.7,255.2L828.4,261L828.1,259.7L824.8,261.4L823.7,259.1L821.7,258.9L820.4,257.6L817,259L816,257.2L814.1,257.4L811.8,256.9L811.5,251.8L810.1,250.8L808.8,247.5L808.4,244.2L808.7,240.6L810.3,238.1L810.9,240.7L812.8,242.8L814.6,242L816.5,242.3L818.1,240.4L819.4,240L822.1,241.1L824.4,240.3L825.7,235L826.8,233.7L827.5,229.3L830.8,229.3ZM866,256.4L869.1,257.5L870,260.5L867.7,258.9L865.3,258.6L863.7,258.8L861.8,258.7L862.5,256.6ZM858.8,260.2L856.9,259.5L856.4,257.9L859.2,257.7L859.9,258.9ZM862,237.5L862.3,239.5L864,239.9L864.3,241.4L864.1,244.8L862.7,244.4L862.2,246.7L863.4,248.7L862.6,249.2L861.5,246.8L860.6,241.9L861.1,238.9ZM848,242.4L851.2,242.3L854,239.5L854.5,240.3L852.2,244.1L850.1,244.9L847.4,244.1L842.7,244.3L840.2,244.8L839.8,247.7L842.3,251.1L843.8,249.4L849.1,248.1L848.9,249.9L847.7,249.3L846.4,251.5L843.9,253L846.4,257.9L845.8,259.2L848.1,263.6L847.9,266.1L846.3,267.2L845.3,265.9L846.9,262.8L844,264.2L843.4,263.2L843.8,261.7L841.9,259.5L842.3,255.8L840.3,256.9L840.4,261.4L840.1,266.8L838.3,267.4L837.2,266.3L838.2,262.8L838,259.1L836.8,259L836,256.4L837.3,253.9L837.7,250.9L839.2,245.2L839.8,243.6L842.2,240.8L844.4,241.9ZM837.9,284.8L834.5,282.1L837.2,281.4L838.6,282.5L839.4,283.7L839.1,284.7ZM841.7,278.2L843.6,278L846.3,276.6L845.6,278.7L841.3,279.8L837.6,279.3L837.7,277.9L840,277.1ZM833.1,277.6L834.8,277.3L835.4,278.9L832,279.7L830,280.2L828.5,280.1L829.7,277.9L831.3,277.9L832.2,276.6ZM806.2,270.2L806.5,271.6L811.8,272L812.6,270.4L817.7,272.2L818.5,274.7L822.6,275.4L825.9,277.6L822.5,279.1L819.6,277.5L817,277.6L814.1,277.4L811.5,276.7L808.4,275.2L806.4,274.8L805.2,275.3L800.2,273.8L799.8,272.1L797.2,271.8L799.4,268.2L802.9,268.4L805,269.9ZM795.4,249.9L795.9,252.5L796.8,254.7L798.9,255L800.2,257.4L799.3,262.2L798.8,268.1L795.7,268.1L793.5,264.9L790,261.8L788.9,259.5L786.9,256.4L785.5,253.6L783.5,248.2L781,245.1L780.1,241.8L779,238.8L776.4,236.4L774.9,233.1L772.7,231L769.5,226.8L769.2,224.9L771,225L775.4,225.8L778.1,229.5L780.4,232.1L782,233.7L784.8,237.7L787.7,237.8L790.1,240.4L791.8,243.6L793.9,245.4L792.8,248.5L794.4,249.8Z" },
    WorldCountry { id: "032", cx: 333, cy: 373, path_d: "M343.2,430.7L344.7,432L346.9,434.2L350.6,435.8L354.1,436.5L353.8,437.9L351.7,438.1L350.1,437.1L348.7,437L346.3,437ZM347.6,358.1L347.5,361L347.5,364.6L348.3,368L347.9,368.8L348.2,371L348.5,372.8L352.4,375.8L352.6,378.1L354.6,379.6L354.9,381.2L353.5,385.5L350.2,387.3L345.3,388L342.5,387.7L343.6,389.7L343.8,392.1L344.7,393.8L343.6,395L341.2,395.4L338.4,394.2L337.7,395.1L339.1,398.3L341.1,399.3L342.1,398.3L343.4,399.9L341.5,400.9L340.2,402.9L340.9,406.1L341,407.8L338.7,407.8L337.4,409.4L337.6,411.8L340.8,414L343.4,414.6L343.6,417.4L341.5,419.1L341.5,422.6L339.9,423.8L339.5,425.2L341.7,428.2L344,429.9L342.9,429.7L340.6,429.3L334.9,428.9L333.1,427.2L332.1,425L330.6,425.2L329.3,424.1L327.6,421L328.8,419.6L328.7,417.7L327.8,416.2L327.9,413.6L327.1,409.5L326.1,407.6L326.9,407L326.2,405.8L324.8,405.2L325.1,403.9L323.6,402.6L321.6,398.9L322.4,398.3L320.5,394.3L319.9,390.9L319.6,388L320.7,386.8L318.9,383.5L318,380.4L319.2,378.2L318.4,375.3L318.9,372L318,368.8L317.2,368.2L314.4,362.2L315.2,358.6L314.1,355.1L314.3,351.9L315.3,348.6L316.7,346.3L315.7,344.9L316,343.8L314.7,337.7L317.3,336L317.6,332.2L317.1,331.3L318.9,327.9L322.6,328.8L324.6,331.5L325.2,328.5L328.3,328.7L328.9,329.5L334.8,335.4L337.2,336L340.9,338.7L343.9,340.1L344.6,341.7L342.9,347.1L345.7,348.1L348.8,348.7L350.9,348.1L352.8,345.3L352.8,342.2L354,341.5L355.7,343.6L356.1,346.4L354.1,348.4L352.6,349.9L350.2,353.3Z" },
    WorldCountry { id: "152", cx: 320, cy: 381, path_d: "M343.2,430.7L346.3,437L348.7,437L350.1,437.1L349.9,438.2L348.4,439.1L347.3,439L345.9,438.7L343.8,437.9L341.3,437.5L337.6,436L334.5,434.5L329.8,431.3L332,431.9L336.1,433.8L339.6,434.8L340.1,433.5L339.9,431.5L341.5,430.4ZM307.4,312.2L309.1,314.8L309.9,317.4L311.5,319L311.2,322.6L313.3,326.7L315.3,331.8L317.1,331.3L317.6,332.2L317.3,336L314.7,337.7L316,343.8L315.7,344.9L316.7,346.3L315.3,348.6L314.3,351.9L314.1,355.1L315.2,358.6L314.4,362.2L317.2,368.2L318,368.8L318.9,372L318.4,375.3L319.2,378.2L318,380.4L318.9,383.5L320.7,386.8L319.6,388L319.9,390.9L320.5,394.3L322.4,398.3L321.6,398.9L323.6,402.6L325.1,403.9L324.8,405.2L326.2,405.8L326.9,407L326.1,407.6L327.1,409.5L327.9,413.6L327.8,416.2L328.7,417.7L328.8,419.6L327.6,421L329.3,424.1L330.6,425.2L332.1,425L333.1,427.2L334.9,428.9L340.6,429.3L342.9,429.7L340.9,429.7L340.1,430.4L338.6,431.5L339.5,434.1L338.6,434.2L335.6,433.3L332,431.3L328.3,429.6L326.6,427.8L326.4,426.1L324.3,424.1L321.6,419L321.2,416.1L322.7,413.7L318.7,412.8L319.8,410.1L318.5,404.9L321.6,406L320.3,399.4L318.4,398.5L319.1,402.5L317.4,402.1L316.4,397.5L315.1,391.4L315.5,389.1L313.6,385.9L312.2,382.1L313.2,382L313.1,376.5L313.3,371L313,365.9L311,360.6L311.1,357.7L309.7,353.3L310.3,349L309.3,342L308.7,334.5L308.2,326.3L307,320.3L305.7,315.1L306.9,314.1Z" },
    WorldCountry { id: "180", cx: 567, cy: 257, path_d: "M582.9,262.9L583.4,266.4L583.1,268.4L583.6,270.6L585.2,272.7L586.6,277.5L585.5,277.1L581.7,277.8L580.9,278.2L580,280.6L580.6,282.3L580,286.8L579.5,290.6L580.2,291.2L582.1,292.7L582.9,292L583,296.1L580.9,296L579.8,294L578.8,292.4L576.7,291.8L576.1,289.9L574.4,291.1L572.2,290.5L571.3,288.8L569.5,288.5L568.2,288.6L568.1,287.4L567.1,287.3L565.8,287.1L564.1,287.6L562.9,287.5L562.2,287.9L562.4,283.4L561.5,282L561.4,279.7L561.8,277.4L561.3,275.9L561.3,273.5L557.8,273.6L558.1,272.2L556.7,272.2L556.5,272.9L554.8,273L554,275.2L553.6,276.2L552,275.6L551.1,276.2L549.2,276.5L548.2,274.5L547.5,273.3L546.8,271L546.1,268.1L537.8,268.1L536.8,268.6L536,268.5L534.8,269L534.4,267.8L535.1,267.4L535.2,265.8L535.7,264.8L536.7,264L537.5,264.4L538.4,262.9L540,262.9L540.2,264L541.2,264.7L542.9,262.3L544.5,260.4L545.3,259.2L545.2,256.1L546.4,252.4L547.7,250.4L549.6,248.6L549.9,247.4L550,246L550.5,244.7L550.3,242.5L550.7,239.1L551.2,236.7L552,234.7L552.2,232.4L552.4,229.7L553.5,227.8L555,226.6L557.3,227.9L559.2,229.3L561.2,229.7L563.3,230.4L564.2,228.1L564.6,227.8L565.8,228.2L569,226.3L570.1,227.1L571,227L571.4,226.1L572.5,225.7L574.6,226.1L576.4,226.2L577.3,225.8L579.1,229L580.4,229.4L581.1,228.8L582.4,229L584,228.2L584.7,229.8L587.2,232.4L587.1,236.8L588.2,237.3L587.3,238.7L586.2,239.7L585.2,241.7L584.6,243.5L584.4,246.5L583.8,248L583.7,250.9L582.9,251.9L582.8,254.2L582.4,254.5L582.1,256.6L582.8,258.3Z" },
    WorldCountry { id: "706", cx: 629, cy: 228, path_d: "M617.7,252.2L616,249L615.9,235.1L618.4,230.8L619.1,229.6L620.9,229.5L623.4,226.9L627,226.7L634.6,215.3L636.5,212.1L637.6,209.8L637.5,207.8L637.3,204L637.2,202.4L637.2,202.4L638.1,202.3L639.4,201.8L640.9,201.4L642.1,200.1L643.2,200.1L643.3,201.1L643.2,203.3L643.3,205.3L642.8,206.7L642.2,210.8L641.1,215L639.5,219.8L637.3,225.4L635,229.7L631.7,234.9L628.9,238L624.7,241.7L622.1,244.6L619,249.3L618.3,251.3Z" },
    WorldCountry { id: "404", cx: 607, cy: 243, path_d: "M610.8,263.6L606.8,259.8L606.6,257.6L596.4,249.8L596,249.4L595.9,245.3L596.8,243.8L598.1,241.3L599.2,238.5L597.9,234.1L597.5,232.2L596.1,229.6L597.8,227.3L599.7,224.8L601.2,225.4L601.2,227.5L602.2,228.8L604.2,228.8L607.8,232L608.7,232.1L609.4,232L610,232.4L611.9,232.7L612.7,231.1L615.3,229.5L616.4,230.8L618.4,230.8L615.9,235.1L616,249L617.7,252.2L615.7,253.7L615,255.3L613.9,255.6L613.5,258.2L612.6,259.8L612,262.3Z" },
    WorldCountry { id: "729", cx: 583, cy: 185, path_d: "M569.2,214.4L567,212.8L566,211.7L565.8,210.5L566.2,208.9L566.2,207.4L564.5,205L564.1,203.4L564.1,202.5L563.1,201.4L563,199.2L562.4,197.7L561.4,197.9L561.6,196.6L562.3,195L561.9,193.4L562.8,192.3L562.2,191.4L562.8,189.1L564,186.3L566.4,186.6L565.6,171.8L565.6,170.3L568.7,170.3L568.3,162.9L579.3,162.9L589.9,162.9L600.7,162.9L601.9,166.5L601.4,167.2L602.1,171L603.4,175.4L604.6,176.3L606.2,177.7L604.9,179.8L602.9,180.4L602.1,181.6L602,184.1L601.2,189.6L601.6,191.1L601.3,194.3L600.4,198L598.8,199.9L597.7,202.7L597.5,204.3L596.2,205.3L595.5,209.3L595.6,212.7L595.5,209.7L595.1,209.7L595.1,207.8L594.7,206.5L593.2,205L592.8,202.3L593,199.5L591.7,199.2L591.5,200.1L589.8,200.3L590.6,201.4L590.9,203.6L589.4,205.7L588.1,208.4L586.7,208.8L584.3,206.6L583.2,207.4L583,208.5L581.5,209.2L581.5,210L578.7,210L578.3,209.2L576.2,209.1L575.2,209.7L574.5,209.4L572.9,207.2L572.4,206.2L570.4,206.7L569.7,208.4L569.1,211.8L568.1,212.5L567.3,212.9Z" },
    WorldCountry { id: "148", cx: 552, cy: 188, path_d: "M565.6,171.8L566.4,186.6L564,186.3L562.8,189.1L562.2,191.4L562.8,192.3L561.9,193.4L562.3,195L561.6,196.6L561.4,197.9L562.4,197.7L563,199.2L563.1,201.4L564.1,202.5L564.1,203.4L562.4,204L561,205.6L559.1,209.7L556.5,211.5L553.7,211.2L552.9,211.6L553.2,212.9L551.8,214.2L550.6,215.7L547.1,217.2L546.4,216.3L545.9,216.2L545.4,217.2L543.1,217.5L543.5,216.5L542.6,213.8L542.2,212.3L540.9,211.6L539.2,209.4L539.8,207.6L541.1,208L541.9,207.7L543.5,207.8L541.9,204.4L541.9,201.8L541.7,199.3L540.5,196.9L540.8,195.2L539,195.1L538.9,192.7L537.8,191.3L538.9,186.3L542.3,182.8L542.3,178L543.1,170.5L543.7,168.9L542.5,167.6L542.4,166.4L541.3,165.5L540.5,159.8L543.1,157.8L554.3,164.8Z" },
    WorldCountry { id: "332", cx: 300, cy: 174, path_d: "M302.7,171.4L302.6,173.4L302.2,174.8L301.5,175.4L302,176.5L301.8,177.5L300.1,176.9L298.7,177.2L297.1,176.9L295.7,177.6L294.4,176.4L294.8,175.2L297.2,175.7L299.3,176L300.4,175.2L299.4,173.6L299.6,172.2L298,171.6L298.8,170.6L300.4,170.8Z" },
    WorldCountry { id: "214", cx: 306, cy: 174, path_d: "M301.8,177.5L302,176.5L301.5,175.4L302.2,174.8L302.6,173.4L302.7,171.4L303.1,170.7L305.3,170.7L306.8,171.7L307.5,171.6L307.8,172.9L309.3,172.8L309.1,173.9L310.3,174.1L311.5,175.4L310.2,176.9L309,176.1L307.7,176.3L306.8,176.1L306.3,176.8L305.2,177L304.9,176.1L303.9,176.6L302.4,179.2L301.8,178.6Z" },
    WorldCountry { id: "643", cx: 702, cy: 41, path_d: "M662.6,2.2L666.1,2L670,2.5L675.3,3.5L676.1,4.5L672.5,4.7L667.2,4.3L663.7,3.9L661.5,3.1L658.9,2.9ZM680.7,4L686,4.7L686.1,5.2L676.7,5.7L678,4.1L679.2,4ZM750.7,8.1L755.5,8.2L763.4,8.9L763.8,10.1L757,10L754.6,10.4L749.4,9.4L748.7,8.4ZM769.6,9.3L774.9,9.7L773.8,10.3L770.7,10.1L766.2,9.5L765.8,9ZM759.4,12.4L760.1,11.7L762.2,11.6L765.9,12.2L766.8,12.6L764,12.7L759.9,12.5ZM578,2.6L581.3,2.4L583.9,2.4L584.4,2.7L585.3,2.5L586.8,2.3L589.5,2.5L589,2.7L586.7,2.8L585.2,2.9L585.1,3.1L583.1,3.2L581.1,3L581.9,2.7ZM551.2,56L547,56.1L544.2,55.7L544.5,54.5L547.5,53.6L549.9,54.1L551,54.5L550.9,55.3ZM598.9,11.8L602.4,10.4L601.5,9.7L605,8.9L610.3,7.9L616.1,7.7L618.8,7.1L622.2,7L623.8,7.5L623,8L617.1,8.7L612.1,9.4L607.5,10.9L605.7,12.4L603.9,14.1L605.1,15.6L609.7,17.1L608.7,17.2L602.3,17L601.3,16.2L597.6,15.7L596.8,14.7L598.5,14.3L597.9,13.4L600.7,12ZM823.4,57.8L826.9,60.5L829.6,63.3L833.4,66.3L840.6,71.6L836.2,70.6L838.6,74.9L843.6,78.1L845.3,80.3L841.9,78.4L842.3,80.8L839.7,78.2L837.5,75.2L834.4,71.9L832.9,69.7L829.4,65.7L825.3,62.8L821.7,58.9L822.5,57.6L820.3,56.3L820.9,55.9ZM150.4,20.5L150.4,20.5L152.3,22L153.8,24.1L151.4,25.4L151.8,25.9L154,24.4L158.8,24.7L159.4,26.7L155.8,27.7L152.1,27.9L148.5,30.1L146.9,30.6L145.1,30.5L144.8,29.7L143.2,29.1L144.4,28.1L142.9,27.7L140.2,28L140.4,27.2L142.3,26.4L138.9,27L138.1,28L135.3,28.9L135.3,28.9L150.4,20.5ZM864.7,28.9L864.7,29L863.8,30L860.9,29.8L864.7,31L869.1,32.9L871.1,33.6L872.9,34.5L873.4,35.2L868.7,34.7L865.7,36.5L864.3,36.8L863.6,38.5L862.8,40L863.7,41.2L858.1,39.4L855.4,41.4L853.1,40.5L852.5,41.6L849.2,41.2L850.8,42.9L851.5,45.4L853,46.5L856.2,47.1L860.8,51L858.9,51.1L860.7,53.3L863.1,54.5L860.8,56L863.7,59.2L861.1,59.9L863.5,62.8L863.1,65.5L860.1,63.5L854.7,59.3L846.4,53.1L843.1,49.3L843,47.7L841.6,46.5L844.2,45.9L843.9,42.6L844,40L845.1,38L841.8,34.6L839.6,34.8L841.2,36.8L839.6,39.5L833.7,36.5L829.4,37.3L829.7,41.5L833.4,43.1L829.5,43.7L826.5,44L824.3,42.1L820.5,41.7L819.4,43L812.3,42.6L806.1,43.3L804.8,48.5L803,54.9L806.8,55.2L809.7,57L812.5,57.6L812.5,56.2L815.2,56.4L821.6,59.5L824,61.9L825,64.8L828,68.4L831.1,73.2L831.2,77.6L832.1,79.7L831.7,83.4L831.1,87L830.9,88.9L829,90.8L827.4,90.8L824.8,89.3L823.1,91.6L823.4,92.7L823.4,92.7L822.7,92.1L821.6,90.5L822.8,90.4L820.5,86.6L818,83.9L819.2,82.8L822.6,83.4L821.9,80.3L820.1,76.9L820.1,75.8L819.1,73.1L816,74L814.9,75.2L811.3,75.2L808,72.3L803.5,70.2L798.7,69.2L795.4,66.3L793.1,64.5L791.2,63.3L787.3,60.4L784.4,59.3L780.2,58.5L777.3,58.5L774.9,59L774.2,60.5L776,61.1L777.4,62.7L776.8,63.7L777.2,66.8L778.2,68.1L776.3,70L772.7,68.8L770.1,69.1L768.1,68.1L766.5,67.8L764.6,69.9L761.9,70.4L760.2,71.1L756.9,70.6L754.8,70.6L752.3,69.1L749,67.7L746.4,67.3L743.7,67.7L741.9,68.2L737.8,67L735.9,64.8L732.6,64L730.3,63.7L726.9,62.5L726.5,65.5L728.6,67.3L727.6,69.3L723.8,68.6L721.4,68.5L719,67.1L716.5,67L714,66.1L711.2,67.5L708.2,70.1L706.1,70.6L705.3,70.8L703,69L700.2,69.4L698.6,68.2L696.6,67.6L694.6,65.9L693,65.4L690.1,66.1L686,64.4L685.6,65.9L676.5,58.6L672.4,56.4L672.8,55.6L668.6,58.2L666.5,58.4L665.8,56.8L662.5,55.9L660.5,56.6L658.3,53.7L653.9,53.1L652.5,54.2L647.4,55.2L646.6,55.9L638.6,56.9L638,57.9L640.5,59.8L638.6,60.6L639.4,61.3L637.8,62.8L642.3,64.8L642.3,66.1L639,66L638.6,66.9L635.1,65.4L631.4,65.4L629.4,66.7L626.3,65.5L620.5,63.5L616.9,63.5L613.2,66.7L613.5,68.9L610.6,67.2L609.7,70.4L610.6,71L609.9,73.3L612.5,75.4L614.2,75.3L616.3,77.4L616.5,78.9L617.9,79.4L617.3,81.3L615.1,81.8L613.6,85L616.6,88.1L616.9,90.2L620.5,94L619.3,95.3L619.1,96.1L617.9,95.9L615.8,94L615,93.8L613.3,93.1L612.2,91.8L609.8,91.1L608.4,91.6L607.8,91L604.1,89.5L600.4,88.9L598.2,88.4L598,88.8L594.3,86.1L591.3,84.9L588.8,83L590.5,82.5L591.9,79.9L590.3,78.7L593.6,77.4L593.3,76.8L591.3,77.3L591.1,75.9L592.1,75.1L594.4,74.8L594.5,73.8L593.5,72.1L594.1,70.6L593.9,69.7L590.2,68.7L588.8,68.8L587,67.4L585.4,67.8L582.2,66.8L582.1,66.2L581,64.9L579.1,64.8L578.7,63.9L579.1,63.3L577.3,61.7L575,61.9L574.3,61.8L573.8,62.5L572.9,62.3L572,60.5L571.2,59.6L571.6,59.3L573.5,59.4L574.2,58.8L573.4,58L571.7,57.5L571.8,57L570.7,56.5L568.9,54.7L569.2,53.9L568.7,52.6L566.4,52L565.3,52.3L564.8,51.6L562.3,50.9L561.3,49.3L560.8,48L559.6,47.4L560.4,46.6L559.2,44.1L560.4,42.7L560,42.2L562.1,40.8L559.6,39.6L563.3,36.5L564.8,35.1L565.3,33.8L561.8,32.2L562.2,30.7L559.9,29L560.7,27.1L557.7,24.6L559,23L555.6,21.7L555.5,20.3L557,20.1L560,19.3L561.8,18.6L565.4,19.8L570.8,20.3L579.1,22.6L581,23.6L581.7,25L580,26.1L576.9,26.7L567.4,25L566.1,25.3L569.9,26.9L570.3,27.9L571.2,30.2L574.1,30.9L575.9,31.5L575.8,30.4L574.2,29.4L575.2,28.6L580.6,30L582.1,29.4L580.1,27.8L583.9,25.6L585.8,25.8L588,26.5L588.5,25L586.3,23.8L586.8,22.5L584.8,21.3L590.5,21.9L592.2,23.1L589.8,23.3L590.3,24.5L592.2,25.2L595.1,24.8L594.9,23.4L598.6,22.4L604.5,20.7L606,20.8L604.7,22L607.3,22.2L608.3,21.5L611.9,21.5L614.3,20.6L617.3,21.9L618.7,20.5L615.9,19.4L616.5,18.7L622.6,19.3L625.7,19.9L634.3,22.2L634.9,21.2L632.1,20.1L631.8,19.7L629.3,19.5L629.3,18.6L627.2,17.1L626.7,16.5L629,14.9L629,13.3L630.2,12.9L635.5,13.4L636.6,14.4L636,15.8L637.6,16.4L639.3,17.7L640.8,20.4L643.9,21.6L644.1,23L642.4,26L644.9,26.3L645.1,25.5L646.9,25L646.7,23.9L647.6,22.9L645.6,21.7L645.5,20.4L643.3,20.3L641.9,19.2L642,17.2L638.3,15.7L640.7,14.5L639.2,13.3L640.1,13.3L641.9,14.2L642.6,15.9L644.9,16.3L643,15L645.5,14.3L649.3,14.2L653.7,15.2L650.7,13.7L648.9,11.9L651.8,11.6L656.3,11.7L660.1,11.5L657.8,10.6L658.9,9.6L661,9.6L663.7,8.8L668.3,8.6L668.5,8.2L673.1,8.1L674.9,8.4L678.1,7.7L681.4,7.7L681.2,7.1L682.2,6.5L685.8,6L689.3,6.4L687.3,6.7L691.6,6.9L693,7.6L694.2,7.3L699.5,7.3L704.5,8L706.6,8.5L707.2,9.3L705.8,9.7L702.1,10.6L701.3,11.1L703.9,11.3L707.1,11.7L708.4,11.4L710.7,12.4L710.9,12L713.5,11.8L719.8,12L721.3,12.8L729.5,13.1L727.8,11.8L732.1,12.1L735.1,12.1L739.3,12.9L741.8,14L741.7,14.8L746.1,16.2L750.1,16.9L749.2,15L753.4,15.8L755.9,15.4L760.4,15.9L761,15.4L764.5,15.7L760.6,14L761.9,13.3L780.6,14.4L784,15.4L791.2,16.8L798.3,16.5L802.7,16.8L805.6,17.6L807.7,19L811,19.5L812.9,19.1L816.3,19.1L820.6,19.5L823.8,19.2L830.3,21L831.6,20.4L827.8,19.1L827.1,18.3L834.2,18.8L838,18.7L845.3,19.6L849.6,20.5L864.7,28.9ZM842.8,16.9L840.8,17L839.4,16.4L840.3,15.6L842.8,16.9ZM159.7,15.6L159.7,15.6L159.7,15.6L160.1,15.5L161.7,15.5L163.4,16.1L162.8,16.3L160,16.8L157.2,16.9L157.2,16.9L159.7,15.6ZM580.5,80.8L581,80L582.9,80.7L583.7,80.8L584.1,81.4L584.5,81.5L584.6,81.8L585.9,82.5L588.3,82.3L588.1,83.5L585.5,84L582.6,85.8L581.1,85.2L581.4,83.7L578.5,82.8L578.9,82.2L581,81.1Z" },
    WorldCountry { id: "044", cx: 290, cy: 150, path_d: "M288,145.6L289.3,145.3L291.1,145.4L290.9,146.3L287.9,146.9ZM291.4,144.7L293.1,146.3L292.1,148.8L291.7,148.4L292.2,146.5L291.3,145.1ZM288.8,151.3L289.6,151.4L289.9,154.4L289.5,156.5L288.8,156.7L288.5,154.6L287.7,153.6Z" },
    WorldCountry { id: "238", cx: 363, cy: 428, path_d: "M359.3,428.4L361.3,426.7L363.6,427.4L364.5,426.2L366.9,427.6L366.6,428.6L363.8,429.4L362.4,428.4L361,429.7Z" },
    WorldCountry { id: "578", cx: 528, cy: 27, path_d: "M526.5,3.6L527.1,3.2L529.7,3.2L532,3.6L537.9,4.4L533.6,4.9L532.8,5.8L531.3,6L530.7,7.2L528.6,7.2L524.6,6.4L526.1,5.9L523.4,5.5L519.8,4.5L518.3,3.6L523,3.2L524,3.6ZM560,19.3L557,20.1L555.5,20.3L555.9,18.9L553.2,18.1L550.4,18.8L549.8,20.2L548.2,21.1L546,20.6L543.5,20.7L541.1,19.7L540,20.2L538.9,20.3L538.8,21.6L535.1,21.3L534.8,22.4L532.9,22.4L531.8,23.9L530.2,26.3L527.5,29.4L528.4,30.2L527.8,31.1L525.7,31L524.7,33.2L525.1,36.4L526.6,37.6L526.2,40.6L524.6,42.3L523.8,43.8L522.2,42.2L518.2,45.2L515.3,45.8L512.2,44.5L511.4,41.7L510.4,36L512.3,34.4L517.6,32.4L521.4,30.1L524.8,26.9L529,22.8L532.1,21.3L536.9,18.8L541,18L544.1,18.1L546.6,16.5L550.1,16.6L553.4,16.2L559.8,17.6L557.5,18.1ZM547.9,3.2L545.5,3.8L540.4,3.9L535.2,3.7L534.8,3.4L532.3,3.4L530.3,2.9L535.6,2.6L538.2,2.9L539.8,2.6L544.3,2.8ZM544,5.8L540.1,6.3L536.9,6L538,5.7L536.9,5.3L540.5,5L541.3,5.5Z" },
    WorldCountry { id: "304", cx: 422, cy: 14, path_d: "M419.8,0.8L425.8,0.3L431.8,0.3L434.1,0.1L440.1,0L453.7,0.1L464.3,0.7L461,1L454.4,1L445.1,1.1L445.9,1.3L452.1,1.2L457.1,1.5L460.6,1.2L461.9,1.5L459.9,2.1L464.4,1.7L472.8,1.4L478,1.5L478.9,1.9L471.7,2.6L470.6,2.9L465,3.1L469.1,3.1L466.8,3.9L465.2,4.7L465,6L466.9,6.9L464.1,7L461,7.4L464.2,8.1L464.3,9.4L462.3,9.5L464.4,10.9L460.3,11L462.3,11.6L461.5,12.2L458.9,12.5L456.3,12.5L458.3,13.6L458.1,14.4L454.6,13.7L453.5,14.2L455.9,14.6L458.1,15.7L458.5,17.2L455,17.5L453.7,16.8L451.7,15.8L452,17L449.5,18L454.5,18.1L457.1,18.2L451.5,19.9L445.8,21.5L439.9,22.2L437.7,22.2L435.4,23L431.9,25.2L427.1,26.7L425.7,26.8L422.8,27.4L419.7,27.9L417.5,29.3L416.8,30.9L415.2,32.4L411.1,34.3L411.3,36.2L409.6,38.2L407.6,40.6L404.5,40.8L402.2,38.7L398,38.7L396.5,37.4L396.1,35L393.9,32L393.6,30.5L394.3,28.5L392.6,26.5L394.1,24.9L393.2,24.1L396.4,21.7L399.8,20.9L401,20.1L402.2,18.6L399.6,19.3L398.4,19.6L396.5,19.8L394.5,19.2L395.1,17.9L396.5,16.9L398.3,16.9L401.9,17.4L399.3,16.2L397.9,15.6L395.9,15.8L394.6,15.4L397.7,13.7L396.9,13.1L396.2,11.9L395.1,10.2L393.2,9.6L393.6,9L389.4,8.1L385.6,8L380.7,8.1L376.2,8.2L374.5,7.7L372.1,6.9L377.2,6.5L380.8,6.4L373.5,6L369.9,5.5L370.6,5L377.8,4.5L384.7,3.9L385.7,3.5L381.3,3.1L383.1,2.7L389.7,2L392.3,1.9L391.9,1.5L396.2,1.3L401.6,1.1L406.9,1.1L408.6,1.4L413.4,0.9L417.3,1.2L419.7,1.3L423.1,1.6L419.3,1.1Z" },
    WorldCountry { id: "626", cx: 855, cy: 279, path_d: "M851.7,279.6L852.2,278.7L854.7,277.8L856.7,277.7L857.6,277.2L858.6,277.7L857.5,278.7L854.3,280.4L851.8,281.5L851.9,280.3Z" },
    WorldCountry { id: "710", cx: 567, cy: 353, path_d: "M543.6,352.3L544.9,350.6L545.9,351.5L546.3,353.1L547.5,353.3L549.1,354L550.5,353.7L553,351.9L553.8,338.7L554.5,339.2L555.9,342.6L555.5,344.8L556.1,346.1L558,345.7L559.5,344.1L560.8,343L561.6,341.3L563,340.5L564.1,340.9L565.3,341.9L567.5,342.1L569.3,341.2L569.6,340.1L570.2,338.4L571.7,338.1L572.6,336.7L573.7,334.3L576.3,331.6L580.4,328.9L581.5,328.9L582.8,329.6L583.7,329.1L585.1,329.5L586,334.6L586.5,337.2L585.7,341.2L585.8,342.5L584.5,341.9L583.7,342.1L583.3,343.2L582.5,344.5L582.4,345.8L583.8,347.7L585.4,347.3L586.1,345.7L588.1,345.8L587.2,348.4L586.6,351.3L585.7,353L583.7,354.7L583.2,355.3L581.9,357.1L580.9,358.9L579.2,361.4L575.8,365L573.7,367.1L571.6,368.7L568.7,370L567.4,370.2L567,371.1L565.4,370.6L564.1,371.3L561.3,370.6L559.7,371L558.7,370.9L555.9,372.2L553.6,372.8L551.9,374.1L550.7,374.1L549.7,372.9L548.8,372.9L547.8,371.3L547.7,371.8L547.4,370.9L547.6,368.9L546.9,366.5L547.8,365.9L547.9,363.2L546.4,359.9L545.2,356.9L545.2,356.9ZM577.1,353.7L576,352.6L574.7,353.3L573.1,354.7L571.5,356.9L573.3,359.6L574.2,359.3L574.8,358.2L576.4,357.6L576.9,356.5L577.9,354.7Z" },
    WorldCountry { id: "426", cx: 575, cy: 356, path_d: "M577.1,353.7L577.9,354.7L576.9,356.5L576.4,357.6L574.8,358.2L574.2,359.3L573.3,359.6L571.5,356.9L573.1,354.7L574.7,353.3L576,352.6Z" },
    WorldCountry { id: "484", cx: 223, cy: 157, path_d: "M193.6,125.2L196.7,125L200.2,124.6L199.6,125.3L202.9,127L207.9,129.4L213.1,129.4L215.2,129.4L215.7,128L220.3,128L220.8,129.2L221.7,130.3L222.7,131.9L222.9,133.7L222.9,135.6L223.9,136.7L225.7,137.8L228.4,135L230.5,134.9L231.9,136.3L232.5,138.7L232.7,140.8L233.7,142.9L233.5,145.4L233.7,147.1L235.5,148.2L237.2,149L238.3,148.9L236.4,152L235.2,154.7L233.7,159.5L233,161.3L233,163.3L233.4,165.1L233.4,168L234.6,170.7L234.8,172.8L235.5,174.6L238.2,175.6L239.1,177.2L241.7,176.1L243.9,175.7L246.1,175.1L247.9,174.5L250,172.9L251,170.8L251.9,167.7L252.6,166.6L254.6,165.6L257.7,164.8L260.1,164.9L261.8,164.6L262.3,165.4L261.9,167.2L260,169.4L258.9,171.6L259.3,172.2L258.6,173.8L257.4,176.7L256.8,175.8L256.2,175.8L255.7,175.9L254.3,178.1L253.9,177.7L253.5,177.9L253.5,178.4L250.9,178.4L248.3,178.4L247.9,180.5L246.7,180.5L247.5,181.7L248.4,182.6L248.6,183.4L249,183.6L248.7,184.9L245.1,184.9L243.3,187.9L243.6,188.6L243.2,189.5L242.9,190.6L240.4,186.6L239.2,185.4L237.1,184.4L235.5,184.7L233,186.1L231.5,186.4L229.7,185.5L227.8,184.8L225.5,183L223.5,182.5L220.7,180.8L218.7,179L218.2,178L216.7,177.8L214.1,176.6L213.3,174.9L210.8,172.8L210,170.5L209.7,168.7L210.7,168.3L210.7,167.3L211.6,166.3L211.9,165.1L211.4,163.4L211.5,162L211.1,160.1L209.7,156.5L207.8,153.6L207.2,151.4L205.3,149.9L205.1,149L206.2,146.8L205.1,146L204.1,144.2L204.3,141.7L203,141.4L202.1,139.6L201.5,137.8L201.7,136.7L201.3,134.1L201.4,131.4L202,130L200.7,128.6L199.8,128.8L198.6,127.8L197.6,129.2L197.4,130.9L196.6,133.6L196.9,135L198,137.5L198.1,138.3L198.4,138.5L198.3,139.8L198.8,139.7L198.5,142L199,142.9L199.2,144.2L200.2,146L200,149.4L200.3,150.9L200.5,152.6L200.1,154.6L201.4,154.7L202,156.3L202.5,158L202.2,158.6L200.7,159.9L200.2,159.9L200.2,157.7L199,155.6L197.6,153.9L196.5,153L197.4,150.3L197.6,148.4L196.7,147.2L195.4,145.6L194.9,146.1L194.5,145.2L193.2,144.3L192.3,142.2L192.6,142L193.6,142.2L195.1,140.8L195.8,139.2L194.7,136.7L193.5,135.7L193.4,133.5L193.4,131.2L193.3,128.4Z" },
    WorldCountry { id: "858", cx: 354, cy: 367, path_d: "M347.6,358.1L349.2,357.8L352.4,360.5L353.4,360.4L356.5,362.6L359,364.6L360.9,366.9L360.1,368.6L361.2,370.5L360.6,372.7L358.1,374.6L356,373.9L354.7,374.3L352,372.8L350.2,372.9L348.2,371L347.9,368.8L348.3,368L347.5,364.6L347.5,361Z" },
    WorldCountry { id: "076", cx: 351, cy: 286, path_d: "M361.2,370.5L360.1,368.6L360.9,366.9L359,364.6L356.5,362.6L353.4,360.4L352.4,360.5L349.2,357.8L347.6,358.1L350.2,353.3L352.6,349.9L354.1,348.4L356.1,346.4L355.7,343.6L354,341.5L352.8,342.2L353,340.1L353,337.9L352.7,335.9L351.6,335.3L350.7,335.9L349.7,335.7L349.1,334.3L348.4,331L347.8,329.9L345.8,328.9L344.8,329.6L341.8,328.9L341.3,323.9L340.2,321.9L341,321.1L340.4,319L341,317.4L341.1,314.5L340.2,312.1L338.6,311.1L338.1,309.6L338.3,307.5L333,307.3L331.4,303L332.3,302.9L332.1,301.3L331.4,300.2L331.1,298L329.4,296.9L327.6,296.9L326.4,295.9L324.4,295.1L323.2,293.7L320,293.1L316.7,289.7L316.7,287.2L316.2,285.7L316.3,282.9L312.7,283.5L311.3,284.9L309,286.5L308.4,287.6L307,287.7L304.9,287.4L303.4,288L302.1,287.6L301.8,281.9L299.6,284.1L297.2,284L295.9,282L294.1,281.8L294.5,280.1L292.8,277.8L291.4,274.4L292.1,273.7L292,272.1L293.7,271L293.3,269L294,267.6L294.1,265.9L297.2,263.3L299.5,262.5L299.9,262L302.4,262.1L303.5,251.7L303.5,250L303.1,247.8L301.8,246.5L301.8,243.7L303.4,243.1L304,243.5L304.1,242L302.4,241.6L302.4,239.2L307.9,239.3L308.9,238L309.6,239.2L310.2,241.4L310.7,241L312.3,243L314.5,242.7L315,241.6L317.1,240.7L318.3,240.1L318.6,238.4L320.7,237.4L320.5,236.6L318.2,236.2L317.8,233.8L318,231.3L316.7,230.3L317.3,229.9L319.4,230.4L321.6,231.4L322.4,230.5L324.5,229.9L327.7,228.5L328.8,227L328.4,225.9L329.9,225.8L330.5,226.6L330.1,228.3L331.1,228.9L331.7,230.7L330.8,232L330.3,235.2L331,237.2L331.2,238.9L332.9,240.7L334.3,240.9L334.6,240.2L335.5,240L336.8,239.3L337.7,238.3L339.3,238.6L340,238.5L341.5,238.8L341.8,238L341.3,237.3L341.6,236.2L342.8,236.5L344.1,236.1L345.7,236.9L346.9,237.7L347.8,236.7L348.5,236.9L348.8,237.9L350.2,237.7L351.3,236.2L352.2,233.4L354,229.9L354.9,229.7L355.6,231.8L357.1,238.5L358.6,239.1L358.6,241.8L356.5,244.9L357.4,246.1L362.4,246.6L362.5,250.5L364.6,248L368.2,249.3L372.9,251.7L374.3,253.9L373.9,256L377.1,254.8L382.7,256.9L386.9,256.7L391.1,259.9L394.8,264.1L397,265.2L399.4,265.4L400.5,266.6L401.5,271.4L402.1,273.7L401.1,280L399.8,282.5L396.1,287.7L394.5,292L392.6,295.3L391.9,295.3L391.3,298.1L391.9,305.1L391.5,310.9L391.4,313.3L390.7,314.8L390.6,319.7L388.2,324.5L388.1,328.3L386.1,329.9L385.7,332.1L382.7,332.1L378.6,333.5L376.9,335.1L374,336.2L371.1,339.1L369.3,342.7L369.3,345.3L370.1,347.3L370.1,350.9L369.8,352.7L368.2,354.6L366.4,360.8L364.6,363.6L363.1,365.3L362.6,368.6Z" },
    WorldCountry { id: "068", cx: 321, cy: 309, path_d: "M304.9,287.4L307,287.7L308.4,287.6L309,286.5L311.3,284.9L312.7,283.5L316.3,282.9L316.2,285.7L316.7,287.2L316.7,289.7L320,293.1L323.2,293.7L324.4,295.1L326.4,295.9L327.6,296.9L329.4,296.9L331.1,298L331.4,300.2L332.1,301.3L332.3,302.9L331.4,303L333,307.3L338.3,307.5L338.1,309.6L338.6,311.1L340.2,312.1L341.1,314.5L341,317.4L340.4,319L341,321.1L340.2,321.9L340,320.7L337.2,318.8L334.6,318.8L330,319.9L329.1,323.1L329.3,325.1L328.9,329.5L328.3,328.7L325.2,328.5L324.6,331.5L322.6,328.8L318.9,327.9L317.1,331.3L315.3,331.8L313.3,326.7L311.2,322.6L311.5,319L309.9,317.4L309.1,314.8L307.4,312.2L308.6,308.2L307.1,305.1L307.6,303.8L306.9,302.4L307.8,300.6L307.5,297.4L307.4,294.7L307.9,293.5Z" },
    WorldCountry { id: "604", cx: 291, cy: 280, path_d: "M302.4,262.1L299.9,262L299.5,262.5L297.2,263.3L294.1,265.9L294,267.6L293.3,269L293.7,271L292,272.1L292.1,273.7L291.4,274.4L292.8,277.8L294.5,280.1L294.1,281.8L295.9,282L297.2,284L299.6,284.1L301.8,281.9L302.1,287.6L303.4,288L304.9,287.4L307.9,293.5L307.4,294.7L307.5,297.4L307.8,300.6L306.9,302.4L307.6,303.8L307.1,305.1L308.6,308.2L307.4,312.2L306.9,314.1L305.7,315.1L302.6,313L302.1,311.4L296.1,307.7L290.6,303.6L288.2,301.3L286.7,298.2L287,297.1L284.1,292.2L280.7,285.2L277.4,277.7L276.1,275.9L275.1,273.2L272.7,270.7L270.6,269.1L271.5,267.4L269.9,263.8L270.7,261.1L272.9,258.7L273.3,260.3L272.5,261.2L272.6,262.6L273.8,262.3L274.9,262.7L276.2,264.7L277.7,263.1L278.2,260.5L279.8,257.2L283.2,255.7L286.2,251.7L287,249.2L286.6,246.3L287.4,246L289.3,247.8L290.2,249.6L291.5,250.6L293.2,254.6L295.3,255L296.9,254L297.9,254.7L299.6,254.4L301.8,256.1L300.1,260L300.9,260.1Z" },
    WorldCountry { id: "170", cx: 294, cy: 231, path_d: "M310.7,241L310.2,241.4L309.6,239.2L308.9,238L307.9,239.3L302.4,239.2L302.4,241.6L304.1,242L304,243.5L303.4,243.1L301.8,243.7L301.8,246.5L303.1,247.8L303.5,250L303.5,251.7L302.4,262.1L300.9,260.1L300.1,260L301.8,256.1L299.6,254.4L297.9,254.7L296.9,254L295.3,255L293.2,254.6L291.5,250.6L290.2,249.6L289.3,247.8L287.4,246L286.6,246.3L285.4,245.4L284,244.2L283.2,244.8L280.8,244.2L280.1,242.6L279.6,242.7L276.8,240.5L276.4,239.3L277.5,239L277.4,237.1L278.1,235.7L279.5,235.5L280.8,233.1L281.9,231.1L280.9,230.2L281.5,228L281,224.5L281.7,223.5L281.4,220.3L280.4,218.2L280.9,216.4L281.7,216.7L282.3,215.5L281.8,213.3L282.2,212.8L283.7,212.9L286,210.2L287.2,209.8L287.3,208.6L288.1,205.4L289.8,203.6L291.6,203.6L291.9,202.8L294.1,203.1L296.5,201.2L297.6,200.3L299.2,198.5L300.1,198.7L300.8,199.7L300.1,201L298.3,201.6L297.4,203.5L296.2,204.6L295.3,206L294.7,208.7L293.8,210.9L295.2,211.2L295.4,212.9L296,213.8L296.1,215.3L295.7,216.7L295.7,217.5L296.4,217.8L297,219.1L300.7,218.8L302.3,219.2L304.1,222.5L305.3,222.1L307.3,222.3L308.9,221.9L309.9,222.5L309.3,224.6L308.6,225.9L308.3,228.6L308.8,231.1L309.6,232.2L309.6,233.1L308.2,235L309.2,235.8L309.9,237.2Z" },
    WorldCountry { id: "591", cx: 274, cy: 213, path_d: "M282.2,212.8L281.8,213.3L282.3,215.5L281.7,216.7L280.9,216.4L280.4,218.2L279.5,217.1L279,215.1L279.8,214.1L279.1,213.8L278.7,212.6L277.3,211.5L276.1,211.8L275.4,213.1L274.2,214L273.6,214.2L273.3,214.9L274.5,217L273.7,217.5L273.2,218.1L271.9,218.3L271.6,216L271.1,216.6L270.2,216.4L269.8,214.9L268.6,214.6L267.9,214.2L266.7,214.2L266.6,215L266.3,214.4L266.5,213.7L266.8,212.9L266.7,212.2L267.2,211.8L266.7,211.2L266.8,209.7L267.9,209.4L268.8,210.7L268.7,211.5L269.8,211.7L270.1,211.4L270.8,212.3L272.2,212L273.4,211.1L275.2,210.3L276.3,209.2L277.8,209.4L277.7,209.8L279.2,209.9L280.4,210.6L281.2,211.7Z" },
    WorldCountry { id: "188", cx: 263, cy: 208, path_d: "M267.9,209.4L266.8,209.7L266.7,211.2L267.2,211.8L266.7,212.2L266.8,212.9L266.5,213.7L266.3,214.4L264.8,213.6L264.3,212.8L264.7,212.1L264.7,211.3L264,210.4L262.9,209.7L262,209.2L261.9,208.1L261.2,207.4L261.3,208.5L260.7,209.4L260.1,208.3L259.3,208L258.9,207.2L259.1,206.1L259.6,204.9L258.8,204.3L259.5,203.6L260,203.1L261.8,204.1L262.4,203.6L263.3,203.9L263.7,204.7L264.5,205L265.2,204.2L265.8,206.2L266.7,207.7Z" },
    WorldCountry { id: "558", cx: 262, cy: 197, path_d: "M265.2,204.2L264.5,205L263.7,204.7L263.3,203.9L262.4,203.6L261.8,204.1L260,203.1L259.5,203.6L258.7,202.4L257.5,200.9L257.1,199.6L256,198.4L254.8,196.7L255.2,196.2L255.6,196.7L255.9,196.5L256.7,196.3L257.2,195.4L257.6,195.4L257.8,193.6L258.5,193.5L259,193.5L259.8,192.5L260.5,193.3L260.8,192.8L261.4,192.3L262.5,191.3L262.7,190.5L262.9,190.6L263.4,189.7L263.7,189.6L264.1,190.1L264.7,190.3L265.3,189.8L266,189.8L267.1,189.3L267.5,188.8L268.5,188.9L268.2,189.3L267.9,190.1L268,191.5L267.2,192.8L266.7,194.3L266.4,195.9L266.5,196.9L266.4,198.6L265.9,199L265.4,200.6L265.5,201.6L264.9,202.5L264.9,203.5Z" },
    WorldCountry { id: "340", cx: 259, cy: 190, path_d: "M268.5,188.9L267.5,188.8L267.1,189.3L266,189.8L265.3,189.8L264.7,190.3L264.1,190.1L263.7,189.6L263.4,189.7L262.9,190.6L262.7,190.5L262.5,191.3L261.4,192.3L260.8,192.8L260.5,193.3L259.8,192.5L259,193.5L258.5,193.5L257.8,193.6L257.6,195.4L257.2,195.4L256.7,196.3L255.9,196.5L255.5,195.3L254.7,195L255.1,193.4L254.8,193L254.2,192.8L252.9,193.2L252.9,192.7L252.2,192.1L251.7,191.4L250.9,191L251.6,190.1L251.5,189.4L251.8,188.6L253.3,187.6L254.7,186.2L255,186.3L255.7,185.7L256.5,185.6L256.7,185.9L257.2,185.7L258.4,186.1L259.7,186L260.7,185.5L261.1,185.1L261.9,185.3L262.6,185.6L263.3,185.5L263.9,185.2L265.1,185.7L265.5,185.8L266.3,186.5L266.9,187.3L267.9,187.9Z" },
    WorldCountry { id: "222", cx: 252, cy: 194, path_d: "M250.9,191L251.7,191.4L252.2,192.1L252.9,192.7L252.9,193.2L254.2,192.8L254.8,193L255.1,193.4L254.7,195L254.3,195.8L252.7,195.8L251.7,195.4L250.7,194.7L249.1,194.4L248.5,193.6L248.6,193.1L249.7,192.1L250.3,191.7L250.2,191.3Z" },
    WorldCountry { id: "320", cx: 249, cy: 186, path_d: "M242.9,190.6L243.2,189.5L243.6,188.6L243.3,187.9L245.1,184.9L248.7,184.9L249,183.6L248.6,183.4L248.4,182.6L247.5,181.7L246.7,180.5L247.9,180.5L248.3,178.4L250.9,178.4L253.5,178.4L252.9,181.4L252,185.6L252.9,185.6L253.7,186.2L254,185.7L254.7,186.2L253.3,187.6L251.8,188.6L251.5,189.4L251.6,190.1L250.9,191L250.2,191.3L250.3,191.7L249.7,192.1L248.6,193.1L248.5,193.6L247.1,193L245.4,192.9L244.2,192.2Z" },
    WorldCountry { id: "084", cx: 254, cy: 181, path_d: "M253.5,178.4L253.5,177.9L253.9,177.7L254.3,178.1L255.7,175.9L256.2,175.8L256.2,176.4L256.7,176.4L256.4,177.4L255.7,179L255.9,179.6L255.3,180.9L255.5,181.3L254.8,183.2L254.1,184.2L253.6,184.3L252.9,185.6L252,185.6L252.9,181.4Z" },
    WorldCountry { id: "862", cx: 314, cy: 219, path_d: "M328.4,225.9L328.8,227L327.7,228.5L324.5,229.9L322.4,230.5L321.6,231.4L319.4,230.4L317.3,229.9L316.7,230.3L318,231.3L317.8,233.8L318.2,236.2L320.5,236.6L320.7,237.4L318.6,238.4L318.3,240.1L317.1,240.7L315,241.6L314.5,242.7L312.3,243L310.7,241L309.9,237.2L309.2,235.8L308.2,235L309.6,233.1L309.6,232.2L308.8,231.1L308.3,228.6L308.6,225.9L309.3,224.6L309.9,222.5L308.9,221.9L307.3,222.3L305.3,222.1L304.1,222.5L302.3,219.2L300.7,218.8L297,219.1L296.4,217.8L295.7,217.5L295.7,216.7L296.1,215.3L296,213.8L295.4,212.9L295.2,211.2L293.8,210.9L294.7,208.7L295.3,206L296.2,204.6L297.4,203.5L298.3,201.6L300.1,201L299.9,201.9L298.3,202.3L299,204.1L298.8,206L297.4,208.2L298.3,211.2L299.5,211L300.3,208.2L299.6,206.9L299.6,204.1L303.3,202.5L303,200.7L304.1,199.6L304.9,202.2L306.9,202.3L308.5,204.4L308.5,205.6L311,205.7L314.1,205.3L315.6,207L317.7,207.4L319.3,206.2L319.4,205.3L322.9,205.1L326.3,205L323.8,206.1L324.7,207.9L326.9,208.2L328.9,210.1L329.2,213.1L330.6,213L331.7,213.9L329.3,216.1L329,217.5L329.9,218.9L329.2,219.6L327.4,220.2L327.4,222L326.6,223.1Z" },
    WorldCountry { id: "328", cx: 333, cy: 228, path_d: "M340,238.5L339.3,238.6L337.7,238.3L336.8,239.3L335.5,240L334.6,240.2L334.3,240.9L332.9,240.7L331.2,238.9L331,237.2L330.3,235.2L330.8,232L331.7,230.7L331.1,228.9L330.1,228.3L330.5,226.6L329.9,225.8L328.4,225.9L326.6,223.1L327.4,222L327.4,220.2L329.2,219.6L329.9,218.9L329,217.5L329.3,216.1L331.7,213.9L333.5,215.3L335.1,217.8L335.1,219.7L336.2,219.8L337.6,221.7L338.6,223L338.1,226.4L336.3,227.4L336.5,228.3L335.9,230.3L337.1,233L338,233L338.3,235.2Z" },
    WorldCountry { id: "740", cx: 342, cy: 230, path_d: "M345.7,236.9L344.1,236.1L342.8,236.5L341.6,236.2L341.3,237.3L341.8,238L341.5,238.8L340,238.5L338.3,235.2L338,233L337.1,233L335.9,230.3L336.5,228.3L336.3,227.4L338.1,226.4L338.6,223L342,223.8L342.3,223.1L344.6,222.8L347.6,223.8L346.1,227.1L346.2,229.7L347.3,232L346.7,233.6L346.5,235.3Z" },
    WorldCountry { id: "250", cx: 485, cy: 99, path_d: "M354,229.9L352.2,233.4L351.3,236.2L350.2,237.7L348.8,237.9L348.5,236.9L347.8,236.7L346.9,237.7L345.7,236.9L346.5,235.3L346.7,233.6L347.3,232L346.2,229.7L346.1,227.1L347.6,223.8L348.6,224.2L350.6,225.1L353.5,228.4ZM514.5,70.1L515.6,70.9L519.1,71.4L518,73.5L517.8,75.7L517.1,76.2L516,75.9L516.1,76.7L514.5,78.4L514.5,79.8L515.6,79.3L516.5,80.7L516.4,81.6L517.2,82.8L516.4,83.7L517.1,86.2L518.4,86.6L518.2,87.9L516,89.8L511.2,88.9L507.6,89.9L507.4,91.9L504.5,92.3L501.7,90.8L500.8,91.5L496.3,90.1L495.3,88.8L496.6,86.9L497.1,80.6L494.7,77.4L492.9,75.8L489.3,74.7L489.2,72.4L492.2,71.8L496.2,72.6L495.5,69.2L497.7,70.5L503.1,68.1L503.8,65.7L505.8,65.1L506.2,66.1L507.2,66.2L508.4,67.4L510,68.8L511.2,68.5L513.3,69.9L513.8,70.2ZM521.6,91.4L523.1,90.1L523.7,92.9L523,95.4L521.8,94.7L521.1,92.6Z" },
    WorldCountry { id: "218", cx: 278, cy: 251, path_d: "M286.6,246.3L287,249.2L286.2,251.7L283.2,255.7L279.8,257.2L278.2,260.5L277.7,263.1L276.2,264.7L274.9,262.7L273.8,262.3L272.6,262.6L272.5,261.2L273.3,260.3L272.9,258.7L274.3,255.9L273.7,254.2L272.6,256L270.9,254.3L271.4,253.2L270.9,249.8L271.9,249.2L272.4,246.8L273.5,244.4L273.3,242.8L274.9,242L276.8,240.5L279.6,242.7L280.1,242.6L280.8,244.2L283.2,244.8L284,244.2L285.4,245.4Z" },
    WorldCountry { id: "630", cx: 316, cy: 177, path_d: "M317,175.8L318.4,176.1L318.8,176.9L318,177.8L315.9,177.8L314.3,177.9L314.3,176.3L314.8,175.8Z" },
    WorldCountry { id: "388", cx: 286, cy: 177, path_d: "M285.9,175.9L287.7,176.2L289,177.1L289.3,178.1L287.3,178.2L286.4,178.8L285,178.2L283.6,176.9L284,176L285.2,175.8Z" },
    WorldCountry { id: "192", cx: 284, cy: 164, path_d: "M276.2,158.6L278.5,158.9L280.6,158.9L282.9,160.1L283.7,161.5L286.3,161.1L287.1,161.9L289,164.2L290.4,165.9L291.3,165.8L292.8,166.5L292.5,167.6L294.5,167.7L296.3,169.2L295.8,170.1L293.9,170.6L292,170.8L290.2,170.5L286.2,170.8L288.4,168.8L287.4,167.8L285.7,167.6L284.9,166.5L284.7,164.4L283.1,164.6L280.7,163.6L280.1,162.8L276.6,162.2L275.8,161.5L277,160.6L274.4,160.4L272,162.3L270.9,162.4L270.3,163.3L268.9,163.7L267.8,163.3L269.5,162.2L270.3,160.9L271.7,160.1L273.3,159.3L275.4,159Z" },
    WorldCountry { id: "716", cx: 582, cy: 317, path_d: "M585.1,329.5L583.7,329.1L582.8,329.6L581.5,328.9L580.4,328.9L578.8,327.2L576.7,326.7L576,324.3L576.1,323.1L574.9,322.7L572.1,318.6L571.3,316.5L570.8,315.8L569.9,312.8L573,313.2L573.8,313.7L574.8,313.6L576.4,311.2L579,308.1L580,307.8L580.4,306.5L582.1,305L584.2,304.5L584.3,305.9L586.6,305.8L587.9,306.6L588.4,307.5L589.7,307.8L591.1,309L590.8,313.7L590.1,316.3L589.8,319.1L590.2,320.2L589.7,322.3L589.3,322.7L588.3,325.3Z" },
    WorldCountry { id: "072", cx: 565, cy: 329, path_d: "M580.4,328.9L576.3,331.6L573.7,334.3L572.6,336.7L571.7,338.1L570.2,338.4L569.6,340.1L569.3,341.2L567.5,342.1L565.3,341.9L564.1,340.9L563,340.5L561.6,341.3L560.8,343L559.5,344.1L558,345.7L556.1,346.1L555.5,344.8L555.9,342.6L554.5,339.2L553.8,338.7L554.4,328L557.1,327.9L557.8,314.7L559.8,314.6L564.1,313.3L565.1,314.8L567,313.4L567.8,313.4L569.4,312.5L569.9,312.8L570.8,315.8L571.3,316.5L572.1,318.6L574.9,322.7L576.1,323.1L576,324.3L576.7,326.7L578.8,327.2Z" },
    WorldCountry { id: "516", cx: 547, cy: 329, path_d: "M553.8,338.7L553,351.9L550.5,353.7L549.1,354L547.5,353.3L546.3,353.1L545.9,351.5L544.9,350.6L543.6,352.3L541.7,349.6L540.8,347L540.3,343.5L539.8,340.9L539.1,335.3L539.2,331L538.9,329L537.9,327.5L536.6,324.4L535.3,320L534.8,317.7L532.6,314.1L532.5,311.2L533.8,310.5L535.5,309.9L537.3,310L538.9,311.7L539.4,311.4L550.6,311.2L552.4,313L559.1,313.5L564.3,312L566.6,311.2L568.3,311.4L569.4,312.2L569.4,312.5L567.8,313.4L567,313.4L565.1,314.8L564.1,313.3L559.8,314.6L557.8,314.7L557.1,327.9L554.4,328Z" },
    WorldCountry { id: "686", cx: 460, cy: 191, path_d: "M453.3,194.2L452.2,191.2L450.9,189.9L452.1,189.2L453.6,186.6L454.3,184.6L455.3,183.4L456.6,183.8L458,183L459.6,182.9L460.9,184L462.7,185L464.3,187.8L466.1,190.3L466.2,192.7L466.7,194.8L467.7,195.9L467.9,197.3L467.8,198.5L467.4,198.7L465.8,198.4L465.6,198.8L465,198.9L463,198L461.7,198L456.5,197.8L455.7,198.2L454.8,198.1L453.3,198.7L452.9,195.8L455.5,195.9L456.2,195.4L456.7,195.3L457.7,194.5L458.9,195.3L460.1,195.3L461.3,194.5L460.8,193.4L459.9,194L459,194L457.9,193.1L457,193.2L456.4,194.1Z" },
    WorldCountry { id: "466", cx: 490, cy: 181, path_d: "M467.8,198.5L467.9,197.3L467.7,195.9L466.7,194.8L466.2,192.7L466.1,190.3L467,189.6L467.5,187.4L468.4,187.4L470.4,188.4L471.9,187.7L473,187.9L473.4,187.1L484.6,187L485.2,184.4L484.8,183.9L483.6,167.9L482.6,152.2L486.7,152.1L495.8,160L505,168L505.7,169.8L507.4,170.8L508.7,171.4L508.7,173.8L511.8,173.4L511.8,182L510.3,184.5L510.1,186.8L507.6,187.4L503.9,187.7L502.8,189L501,189.2L499.3,189.2L498.6,188.5L497,189L494.4,190.5L493.9,191.7L491.7,193.4L491.3,194.4L490.2,195.1L488.8,194.6L488,195.5L487.6,198.1L485.4,201.2L485.4,202.5L484.6,204.1L484.8,206.3L483.7,206.9L483,207.4L482.6,205.7L481.8,206.2L481.3,206.1L480.8,207.2L478.6,207.2L477.8,206.6L477.4,206.9L476.6,205.8L476.8,204.7L476.4,204.3L475.8,204.7L475.9,203.4L476.5,202.5L475.4,200.9L475.1,199.8L474.4,199L473.9,198.9L473.2,199.4L472.3,199.9L471.5,200.8L470.3,200.4L469.6,199.5L469.1,199.4L468.4,199.9L467.9,199.9Z" },
    WorldCountry { id: "478", cx: 472, cy: 170, path_d: "M453.2,166.6L453.9,165.4L464.6,165.4L464.3,160.1L465,158.2L467.5,157.9L467.8,148.6L476.6,148.8L476.7,143.4L486.7,152.1L482.6,152.2L483.6,167.9L484.8,183.9L485.2,184.4L484.6,187L473.4,187.1L473,187.9L471.9,187.7L470.4,188.4L468.4,187.4L467.5,187.4L467,189.6L466.1,190.3L464.3,187.8L462.7,185L460.9,184L459.6,182.9L458,183L456.6,183.8L455.3,183.4L454.3,184.6L454.1,182.6L454.9,180.8L455.4,177.3L455.2,173.6L454.9,171.8L455.3,170L454.6,168.2Z" },
    WorldCountry { id: "204", cx: 507, cy: 209, path_d: "M507.6,221.9L505.3,222.3L504.6,219.7L504.7,211L504.1,210.2L504,208.4L503,207.1L502.2,205.9L502.5,203.9L503.5,203.5L504.1,201.9L505.4,201.5L506,200.4L507,199.3L508,199.3L510.1,201.4L510,202.7L510.7,204.9L510.1,206.5L510.4,207.5L509.1,209.8L508.2,211L507.7,213.4L507.7,215.8Z" },
    WorldCountry { id: "562", cx: 526, cy: 180, path_d: "M540.5,159.8L541.3,165.5L542.4,166.4L542.5,167.6L543.7,168.9L543.1,170.5L542.3,178L542.3,182.8L538.9,186.3L537.8,191.3L538.9,192.7L539,195.1L540.8,195.2L540.5,196.9L539.8,197.1L539.7,198.3L539.2,198.4L537.2,194.3L536.5,194.2L534.4,196.3L532.2,195.2L530.7,194.9L529.9,195.5L528.3,195.4L526.6,197L525.2,197L521.8,195.1L520.5,196L519.1,196L518,194.5L515.2,193.1L512.2,193.6L511.5,194.4L511.1,196.6L510.3,198.1L510.1,201.4L508,199.3L507,199.3L506,200.4L506.1,197.8L502.9,197L502.8,195.1L501.2,192.7L500.8,191L501,189.2L502.8,189L503.9,187.7L507.6,187.4L510.1,186.8L510.3,184.5L511.8,182L511.8,173.4L515.6,171.8L523.5,164.5L532.6,157.6L537,159.1L538.6,161.1Z" },
    WorldCountry { id: "566", cx: 522, cy: 210, path_d: "M507.6,221.9L507.7,215.8L507.7,213.4L508.2,211L509.1,209.8L510.4,207.5L510.1,206.5L510.7,204.9L510,202.7L510.1,201.4L510.3,198.1L511.1,196.6L511.5,194.4L512.2,193.6L515.2,193.1L518,194.5L519.1,196L520.5,196L521.8,195.1L525.2,197L526.6,197L528.3,195.4L529.9,195.5L530.7,194.9L532.2,195.2L534.4,196.3L536.5,194.2L537.2,194.3L539.2,198.4L539.7,198.3L540.8,199.8L540.5,200.5L540.4,201.8L538.1,204.7L537.4,207.1L537,209.1L536.4,209.9L535.9,212.6L534.4,214.1L534,216.1L533.4,217.6L533.1,219.2L531.2,220.4L529.6,218.9L528.5,218.9L526.9,221.2L526.1,221.2L524.7,224.9L524,227.6L521.1,228.9L520,228.7L518.9,229.6L516.7,229.5L515.2,227.1L514.2,224.4L512.2,221.9L510.1,221.9Z" },
    WorldCountry { id: "120", cx: 536, cy: 224, path_d: "M540.5,196.9L541.7,199.3L541.9,201.8L541.9,204.4L543.5,207.8L541.9,207.7L541.1,208L539.8,207.6L539.2,209.4L540.9,211.6L542.2,212.3L542.6,213.8L543.5,216.5L543.1,217.5L541.7,221.3L541,222L540.8,225L541.1,226.6L540.9,227.7L542.3,229.7L542.5,231.1L543.6,233L544.9,234.3L545,236L545.3,237.1L545.1,239.2L542.9,238.3L540.6,237.3L537,237.1L536.6,236.9L535,237.4L533.3,236.9L531.9,237.1L527.3,237L527.7,234L526.6,231.5L525.3,230.9L524.7,229.2L524,228.6L524,227.6L524.7,224.9L526.1,221.2L526.9,221.2L528.5,218.9L529.6,218.9L531.2,220.4L533.1,219.2L533.4,217.6L534,216.1L534.4,214.1L535.9,212.6L536.4,209.9L537,209.1L537.4,207.1L538.1,204.7L540.4,201.8L540.5,200.5L540.8,199.8L539.7,198.3L539.8,197.1Z" },
    WorldCountry { id: "768", cx: 503, cy: 214, path_d: "M502.5,203.9L502.2,205.9L503,207.1L504,208.4L504.1,210.2L504.7,211L504.6,219.7L505.3,222.3L503,223.2L502.4,221.8L501.6,219.4L501.4,217.5L502,214.1L501.3,212.7L501,209.7L501,207L499.9,205L500.1,203.9Z" },
    WorldCountry { id: "288", cx: 497, cy: 216, path_d: "M500.1,203.9L499.9,205L501,207L501,209.7L501.3,212.7L502,214.1L501.4,217.5L501.6,219.4L502.4,221.8L503,223.2L498.6,225.4L497,226.7L494.4,227.8L491.9,226.7L492.1,225.2L490.8,221.9L491.6,217.6L492.8,214.5L492,209.1L491.7,206.2L491.8,204.1L496.6,203.9L497.9,204.2L498.8,203.6Z" },
    WorldCountry { id: "384", cx: 484, cy: 217, path_d: "M477.4,206.9L477.8,206.6L478.6,207.2L480.8,207.2L481.3,206.1L481.8,206.2L482.6,205.7L483,207.4L483.7,206.9L484.8,206.3L486.1,207.1L486.6,208.4L487.8,209.2L488.8,208.2L490.1,208.1L492,209.1L492.8,214.5L491.6,217.6L490.8,221.9L492.1,225.2L491.9,226.7L490.6,226.8L488.7,226L486.9,226.1L483.5,226.7L481.5,227.8L478.7,229.2L478.2,229.1L478.4,226L478.7,225.5L478.6,224L477.4,222.4L476.5,222.2L475.7,221.1L476.3,219.4L476.1,217.6L476.2,216.5L476.7,216.5L476.8,214.8L476.6,214.1L476.9,213.6L477.9,213.1L477.3,210.1L476.6,208.5L476.9,207.2Z" },
    WorldCountry { id: "324", cx: 469, cy: 206, path_d: "M461.7,198L463,198L465,198.9L465.6,198.8L465.8,198.4L467.4,198.7L467.8,198.5L467.9,199.9L468.4,199.9L469.1,199.4L469.6,199.5L470.3,200.4L471.5,200.8L472.3,199.9L473.2,199.4L473.9,198.9L474.4,199L475.1,199.8L475.4,200.9L476.5,202.5L475.9,203.4L475.8,204.7L476.4,204.3L476.8,204.7L476.6,205.8L477.4,206.9L476.9,207.2L476.6,208.5L477.3,210.1L477.9,213.1L476.9,213.6L476.6,214.1L476.8,214.8L476.7,216.5L476.2,216.5L475.4,216.4L474.8,217.9L474,217.9L473.5,217.1L473.7,215.6L472.5,213.2L471.8,213.7L471.2,213.8L470.4,214L470.5,212.6L470,211.6L470.1,210.5L469.5,208.9L468.8,207.5L466.5,207.5L465.8,208.3L465.1,208.3L464.6,209.2L464.2,210.2L462.7,211.9L461.5,209.6L460.4,208.1L459.7,207.7L459,206.9L458.7,205.2L458.3,204.4L457.6,203.8L458.8,201.9L459.7,202L460.4,201.4L461,201.4L461.5,200.9L461.3,199.6L461.6,199.2Z" },
    WorldCountry { id: "624", cx: 458, cy: 200, path_d: "M453.3,198.7L454.8,198.1L455.7,198.2L456.5,197.8L461.7,198L461.6,199.2L461.3,199.6L461.5,200.9L461,201.4L460.4,201.4L459.7,202L458.8,201.9L457.6,203.8L456.1,202.2L454.9,202L454.3,200.9L454.3,200.3L453.5,199.5Z" },
    WorldCountry { id: "430", cx: 473, cy: 221, path_d: "M476.2,216.5L476.1,217.6L476.3,219.4L475.7,221.1L476.5,222.2L477.4,222.4L478.6,224L478.7,225.5L478.4,226L478.2,229.1L477.5,229.2L474.6,227.3L472,224.4L469.6,222.4L467.7,219.9L468.4,218.7L468.6,217.6L469.9,215.5L471.2,213.8L471.8,213.7L472.5,213.2L473.7,215.6L473.5,217.1L474,217.9L474.8,217.9L475.4,216.4Z" },
    WorldCountry { id: "694", cx: 467, cy: 213, path_d: "M462.7,211.9L464.2,210.2L464.6,209.2L465.1,208.3L465.8,208.3L466.5,207.5L468.8,207.5L469.5,208.9L470.1,210.5L470,211.6L470.5,212.6L470.4,214L471.2,213.8L469.9,215.5L468.6,217.6L468.4,218.7L467.7,219.9L467,219.6L465,218.1L463.5,216.1L463,214.7Z" },
    WorldCountry { id: "854", cx: 495, cy: 199, path_d: "M484.8,206.3L484.6,204.1L485.4,202.5L485.4,201.2L487.6,198.1L488,195.5L488.8,194.6L490.2,195.1L491.3,194.4L491.7,193.4L493.9,191.7L494.4,190.5L497,189L498.6,188.5L499.3,189.2L501,189.2L500.8,191L501.2,192.7L502.8,195.1L502.9,197L506.1,197.8L506,200.4L505.4,201.5L504.1,201.9L503.5,203.5L502.5,203.9L500.1,203.9L498.8,203.6L497.9,204.2L496.6,203.9L491.8,204.1L491.7,206.2L492,209.1L490.1,208.1L488.8,208.2L487.8,209.2L486.6,208.4L486.1,207.1Z" },
    WorldCountry { id: "140", cx: 557, cy: 221, path_d: "M577.3,225.8L576.4,226.2L574.6,226.1L572.5,225.7L571.4,226.1L571,227L570.1,227.1L569,226.3L565.8,228.2L564.6,227.8L564.2,228.1L563.3,230.4L561.2,229.7L559.2,229.3L557.3,227.9L555,226.6L553.5,227.8L552.4,229.7L552.2,232.4L550.4,232.2L548.5,231.5L546.8,233.6L545.3,237.1L545,236L544.9,234.3L543.6,233L542.5,231.1L542.3,229.7L540.9,227.7L541.1,226.6L540.8,225L541,222L541.7,221.3L543.1,217.5L545.4,217.2L545.9,216.2L546.4,216.3L547.1,217.2L550.6,215.7L551.8,214.2L553.2,212.9L552.9,211.6L553.7,211.2L556.5,211.5L559.1,209.7L561,205.6L562.4,204L564.1,203.4L564.5,205L566.2,207.4L566.2,208.9L565.8,210.5L566,211.7L567,212.8L569.2,214.4L570.8,216L570.8,217.2L572.8,219.2L574,220.8L574.7,223.1L576.9,224.6Z" },
    WorldCountry { id: "178", cx: 543, cy: 249, path_d: "M552.2,232.4L552,234.7L551.2,236.7L550.7,239.1L550.3,242.5L550.5,244.7L550,246L549.9,247.4L549.6,248.6L547.7,250.4L546.4,252.4L545.2,256.1L545.3,259.2L544.5,260.4L542.9,262.3L541.2,264.7L540.2,264L540,262.9L538.4,262.9L537.5,264.4L536.7,264L535.7,262.7L534.8,263.3L533.7,265L531.4,260.9L533.5,258.8L532.5,256.3L533.4,255.3L535.4,254.9L535.6,253.2L537.1,255L539.6,255.2L540.5,253.4L540.8,250.8L540.5,247.9L539.2,245.6L540.4,241.2L539.7,240.4L537.6,240.7L536.8,238.8L537,237.1L540.6,237.3L542.9,238.3L545.1,239.2L545.3,237.1L546.8,233.6L548.5,231.5L550.4,232.2Z" },
    WorldCountry { id: "266", cx: 533, cy: 248, path_d: "M531.9,237.1L533.3,236.9L535,237.4L536.6,236.9L537,237.1L536.8,238.8L537.6,240.7L539.7,240.4L540.4,241.2L539.2,245.6L540.5,247.9L540.8,250.8L540.5,253.4L539.6,255.2L537.1,255L535.6,253.2L535.4,254.9L533.4,255.3L532.5,256.3L533.5,258.8L531.4,260.9L528.5,257.1L526.6,253.9L524.9,250L525,248.7L525.6,247.5L526.3,244.7L526.9,241.9L527.8,241.7L531.9,241.7Z" },
    WorldCountry { id: "226", cx: 529, cy: 239, path_d: "M527.3,237L531.9,237.1L531.9,241.7L527.8,241.7L526.9,241.9L526.3,241.3Z" },
    WorldCountry { id: "894", cx: 578, cy: 296, path_d: "M586.6,277.5L587.7,278.5L588.8,279.1L590.6,279.7L592.2,280.9L593.4,282.6L594,285.8L593.5,286.8L592.8,289.9L593.2,293L592.3,294.3L591.3,297.8L592.7,298.8L584.1,301.8L584.2,304.5L582.1,305L580.4,306.5L580,307.8L579,308.1L576.4,311.2L574.8,313.6L573.8,313.7L573,313.2L569.9,312.8L569.4,312.5L569.4,312.2L568.3,311.4L566.6,311.2L564.3,312L562.5,309.7L560.8,306.7L561.3,294.7L567.2,294.8L567,293.5L567.4,292.1L567,290.3L567.4,288.5L567.1,287.3L568.1,287.4L568.2,288.6L569.5,288.5L571.3,288.8L572.2,290.5L574.4,291.1L576.1,289.9L576.7,291.8L578.8,292.4L579.8,294L580.9,296L583,296.1L582.9,292L582.1,292.7L580.2,291.2L579.5,290.6L580,286.8L580.6,282.3L580,280.6L580.9,278.2L581.7,277.8L585.5,277.1Z" },
    WorldCountry { id: "454", cx: 596, cy: 296, path_d: "M592.2,280.9L594.9,281.6L595.4,282.6L596.3,284.4L596.9,289.5L596,292.4L596.5,297.3L597.5,297.2L598.4,298.4L599.5,301.2L599.4,306L598.2,306.8L597.1,309.3L595.5,307L595.4,304.4L596.1,302.7L596,301.2L595,300.2L594.2,300.6L592.7,298.8L591.3,297.8L592.3,294.3L593.2,293L592.8,289.9L593.5,286.8L594,285.8L593.4,282.6Z" },
    WorldCountry { id: "508", cx: 598, cy: 311, path_d: "M596.9,289.5L599,289.2L602.3,290.3L603.1,289.8L605,289.7L606.1,288.6L607.8,288.6L610.9,287.2L613.2,285L613.6,286.7L613.3,290.4L613.5,293.8L613.2,299.6L613.6,301.5L612.6,304.1L611.3,306.7L609.4,309L606.8,310.5L603.5,312.3L600.1,316.3L599,316.9L596.9,319.6L595.7,320.4L595.2,323L596.3,325.8L596.7,328L596.6,329.1L597.1,328.9L596.7,332.5L596.1,334.2L596.7,334.8L596.2,336.3L594.9,337.6L592.6,338.8L589.1,340.8L587.8,342.1L587.9,343.6L588.6,343.9L588.1,345.8L586.1,345.7L586,344.2L585.8,342.5L585.7,341.2L586.5,337.2L586,334.6L585.1,329.5L588.3,325.3L589.3,322.7L589.7,322.3L590.2,320.2L589.8,319.1L590.1,316.3L590.8,313.7L591.1,309L589.7,307.8L588.4,307.5L587.9,306.6L586.6,305.8L584.3,305.9L584.2,304.5L584.1,301.8L592.7,298.8L594.2,300.6L595,300.2L596,301.2L596.1,302.7L595.4,304.4L595.5,307L597.1,309.3L598.2,306.8L599.4,306L599.5,301.2L598.4,298.4L597.5,297.2L596.5,297.3L596,292.4Z" },
    WorldCountry { id: "748", cx: 584, cy: 345, path_d: "M586.1,345.7L585.4,347.3L583.8,347.7L582.4,345.8L582.5,344.5L583.3,343.2L583.7,342.1L584.5,341.9L585.8,342.5L586,344.2Z" },
    WorldCountry { id: "024", cx: 549, cy: 292, path_d: "M536.7,264L535.7,264.8L535.2,265.8L535.1,267.4L534.4,267.8L533.7,265L534.8,263.3L535.7,262.7ZM534.8,269L536,268.5L536.8,268.6L537.8,268.1L546.1,268.1L546.8,271L547.5,273.3L548.2,274.5L549.2,276.5L551.1,276.2L552,275.6L553.6,276.2L554,275.2L554.8,273L556.5,272.9L556.7,272.2L558.1,272.2L557.8,273.6L561.3,273.5L561.3,275.9L561.8,277.4L561.4,279.7L561.5,282L562.4,283.4L562.2,287.9L562.9,287.5L564.1,287.6L565.8,287.1L567.1,287.3L567.4,288.5L567,290.3L567.4,292.1L567,293.5L567.2,294.8L561.3,294.7L560.8,306.7L562.5,309.7L564.3,312L559.1,313.5L552.4,313L550.6,311.2L539.4,311.4L538.9,311.7L537.3,310L535.5,309.9L533.8,310.5L532.5,311.2L532.3,308.9L532.7,305.6L533.8,302.2L533.9,300.5L534.9,297.2L535.6,295.6L537.3,293.2L538.2,291.5L538.5,288.7L538.4,286.5L537.6,285.2L536.9,282.9L536.2,280.6L536.4,279.8L537.3,278.3L536.5,274.7L535.9,272.1L534.5,269.7Z" },
    WorldCountry { id: "108", cx: 585, cy: 259, path_d: "M586.2,255L586.4,256.5L587,257.3L587,258.6L586.3,259.4L585.1,261.3L584.1,262.7L582.9,262.9L582.8,258.3L582.1,256.6L583.8,256.9L584.7,254.7Z" },
    WorldCountry { id: "376", cx: 592, cy: 129, path_d: "M593.4,124.6L593.1,125.7L592,125.2L591.8,127.6L592.5,128L591.9,128.4L591.9,129.4L593.1,128.9L593.3,130.3L592.7,135.9L592.3,135L590.2,129.8L590.8,128.7L590.6,128.5L591.1,126.9L591.3,124.2L591.6,123.4L591.6,123.3L592.5,123.3L592.7,122.7L593.4,122.7L593.6,124.1L593.3,124.6Z" },
    WorldCountry { id: "422", cx: 593, cy: 120, path_d: "M593.4,122.7L592.7,122.7L592.5,123.3L591.6,123.3L592.2,120.5L593.1,118.1L593.2,118L594.3,118.1L595,119.5L593.7,120.8Z" },
    WorldCountry { id: "450", cx: 629, cy: 319, path_d: "M638.7,293.1L639.3,294.7L639.8,297.2L639.9,301.7L640.5,303.5L640.1,305.3L639.5,306.4L638.7,304.2L638.1,305.3L638.4,308L638,309.6L637.1,310.5L636.7,313.6L635.2,318L633.3,323L630.8,330L629.1,335.1L627.3,339.3L625,340.1L622.5,341.7L621,340.7L619.1,339.4L618.5,337.5L618.7,334.3L618.1,331.4L618.1,328.8L618.9,326.1L620.2,325.5L620.4,324.3L622,321.5L622.4,319.1L622,317.4L621.6,315L621.7,311.6L622.9,309.5L623.4,307.2L624.8,307L626.4,306.3L627.5,305.6L628.7,305.5L630.5,303.4L633,301.1L633.9,299.2L633.7,297.6L634.8,298.1L636.5,295.4L636.8,293.2L637.8,291.5Z" },
    WorldCountry { id: "275", cx: 593, cy: 127, path_d: "M593.1,128.9L591.9,129.4L591.9,128.4L592.5,128L591.8,127.6L592,125.2L593.1,125.7L593.3,127.9Z" },
    WorldCountry { id: "270", cx: 457, cy: 195, path_d: "M453.3,194.2L456.4,194.1L457,193.2L457.9,193.1L459,194L459.9,194L460.8,193.4L461.3,194.5L460.1,195.3L458.9,195.3L457.7,194.5L456.7,195.3L456.2,195.4L455.5,195.9L452.9,195.8Z" },
    WorldCountry { id: "788", cx: 525, cy: 120, path_d: "M525.1,133L523.7,126.7L522.1,125.3L522,124.5L519.8,122.4L519.5,119.8L521.1,117.9L521.6,115.1L521.1,111.9L521.5,110.1L524.2,108.8L526,109.2L526,110.9L528.2,109.6L528.4,110.3L527.2,111.9L527.2,113.5L528.1,114.4L527.9,117.3L526.3,119L526.9,120.9L528.2,121L528.9,122.6L530,123.2L529.9,125.8L528.7,126.8L527.9,127.9L526.2,129.3L526.5,130.7L526.3,132.2Z" },
    WorldCountry { id: "012", cx: 507, cy: 141, path_d: "M476.7,143.4L476.8,142.7L476.8,142.5L476.9,138.2L481.3,135.6L483.9,135.1L486.1,134.1L487.2,132.4L490.3,131L490.4,128.4L491.9,128.1L493.1,126.8L496.6,126.2L497.1,124.8L496.4,124.1L495.5,120.4L495.4,118.4L494.4,116.2L496.9,114.3L499.7,113.7L501.3,112.3L503.8,111.3L508.1,110.7L512.3,110.4L513.6,110.9L516,109.6L518.7,109.5L519.8,110.3L521.5,110.1L521.1,111.9L521.6,115.1L521.1,117.9L519.5,119.8L519.8,122.4L522,124.5L522.1,125.3L523.7,126.7L525.1,133L526,136.2L526.2,137.8L525.8,140.7L526.1,142.3L525.8,144.3L526.1,146.6L525.1,148.1L526.7,150.7L526.9,152.2L527.9,154.3L529.2,153.6L531.4,155.3L532.6,157.6L523.5,164.5L515.6,171.8L511.8,173.4L508.7,173.8L508.7,171.4L507.4,170.8L505.7,169.8L505,168L495.8,160L486.7,152.1Z" },
    WorldCountry { id: "400", cx: 597, cy: 130, path_d: "M593.1,125.7L593.4,124.6L596.5,126L601.1,122.3L602.7,126.5L602.3,127.1L597.3,128.8L600.4,132.3L599.6,132.9L599.3,134.1L597.3,134.6L596.9,135.9L595.9,137L592.8,136.4L592.7,135.9L593.3,130.3L593.1,128.9L593.3,127.9Z" },
    WorldCountry { id: "784", cx: 647, cy: 156, path_d: "M639.8,154.8L640.3,154.6L640.5,155.6L642.6,155L644.8,155.1L646.5,155.2L648,152.7L649.6,150.4L651,148.2L651.7,149.4L652.5,152.3L651.1,152.3L651.2,154.7L651.8,155.2L650.7,155.9L650.9,157.4L650.3,158.9L650.5,160.4L650,161.1L641.6,159.3L640,155.6Z" },
    WorldCountry { id: "634", cx: 638, cy: 151, path_d: "M637.5,152.9L636.9,150.3L637.4,148.4L638,148L639,149.1L639.4,151.2L639.1,153.4L638.4,153.6Z" },
    WorldCountry { id: "414", cx: 626, cy: 137, path_d: "M627,134.2L627.9,135.8L627.7,136.6L629,139.3L627.2,139.4L626.2,137.7L623.8,137.3L625.2,133.9Z" },
    WorldCountry { id: "368", cx: 614, cy: 124, path_d: "M602.7,126.5L601.1,122.3L606.2,118.7L606.5,114.6L605.9,112.1L607.1,111.3L608,109.2L609,108.6L612.1,109.1L613.1,109.9L614.3,109.4L616.7,113.4L618.6,114.4L619.1,116.4L618.1,117.6L617.9,120.3L620.3,123.6L623.9,125.5L625.7,128.1L625.7,130.7L626.5,130.7L626.9,132.5L628.6,134.4L627,134.2L625.2,133.9L623.8,137.3L618.8,137L610.3,129.9L606,127.5Z" },
    WorldCountry { id: "512", cx: 654, cy: 168, path_d: "M650.5,160.4L650.3,158.9L650.9,157.4L650.7,155.9L651.8,155.2L651.2,154.7L651.1,152.3L652.5,152.3L654.1,154.8L655.8,156.1L657.9,156.6L659.6,157.2L661.1,159.3L662,160.5L663.1,161L663.2,161.8L662.5,164L662.2,165L661.3,166.2L660.6,168.7L659.3,168.5L658.8,169.4L658.6,171.3L659.3,173.7L659.1,174.2L657.8,174.2L656.2,175.6L656.2,177.4L655.6,178.2L653.9,178.1L652.9,179.1L653.1,180.6L651.9,181.6L650.3,181.3L648.6,182.5L647.3,182.7L646.2,180.1L643.4,174L651.2,170.3L652.1,162.9ZM651.7,149.4L651,148.2L651.5,147L651.9,147.3L651.9,148.8Z" },
    WorldCountry { id: "548", cx: 965, cy: 305, path_d: "M964.7,306L965.8,308.1L964.7,308.6L964.3,307ZM963.7,305.1L963.6,304.1L964.4,301.2L965.4,302.4L965,305.4L964.4,304.9Z" },
    WorldCountry { id: "116", cx: 793, cy: 198, path_d: "M787.3,199.5L785.9,194.9L787.3,191.8L790.7,191.1L793.4,191.6L796,193.1L796.8,190.5L799.5,191.9L800.6,194.4L800.9,198.9L796.6,201.8L798.1,204.1L795.2,204.4L793,205.9L790.6,205.3L789.2,203.4Z" },
    WorldCountry { id: "764", cx: 781, cy: 189, path_d: "M793.4,191.6L790.7,191.1L787.3,191.8L785.9,194.9L787.3,199.5L784.5,197.7L782.1,197.8L782.1,194.8L779.7,194.9L780,199L779.2,204.5L778.7,207.9L779.1,210.6L781,210.7L782.4,214.2L783.2,217.5L785,219.6L786.7,220.1L788.3,222L787.5,223.6L785.7,224.1L785.3,222.1L782.9,220.5L782.5,221.1L781.2,219.7L780.6,217.8L778.9,215.6L777.4,213.8L777.1,216.1L776.4,214L776.5,211.6L777,208L777.9,204.1L779,200.6L777.5,197.1L777.3,195.4L776.6,193.3L774.3,190.3L773.3,188.4L774.2,187.7L774.7,184.5L773.1,182L770.8,179.3L768.9,176L769.9,175.4L770.3,171.4L772.2,171.2L773.5,169.6L774.9,168.8L776.3,169.9L776.9,172.1L778.8,172.3L779,176.2L779.7,179.5L782.2,177.3L783.2,177.9L784.8,177.8L785,176.6L787.2,176.8L789.9,179.8L790.8,183.5L793.6,186.8L794.1,189.9Z" },
    WorldCountry { id: "418", cx: 786, cy: 176, path_d: "M799.5,191.9L796.8,190.5L796,193.1L793.4,191.6L794.1,189.9L793.6,186.8L790.8,183.5L789.9,179.8L787.2,176.8L785,176.6L784.8,177.8L783.2,177.9L782.2,177.3L779.7,179.5L779,176.2L778.8,172.3L776.9,172.1L776.3,169.9L774.9,168.8L775.1,167.4L776.9,165L777.4,165.9L778.8,166L777.4,161.8L778.7,161.2L781,164.1L783,167.5L786.4,167.5L788.2,170.7L786.7,171.7L786.2,173L790,175.2L793.2,179.6L795.6,182.9L798.2,185.5L799.4,188.1Z" },
    WorldCountry { id: "104", cx: 764, cy: 167, path_d: "M774.9,168.8L773.5,169.6L772.2,171.2L770.3,171.4L769.9,175.4L768.9,176L770.8,179.3L773.1,182L774.7,184.5L774.2,187.7L773.3,188.4L774.3,190.3L776.6,193.3L777.3,195.4L777.5,197.1L779,200.6L777.9,204.1L777,208L776.4,205.2L776.9,202.3L775.7,200L775.4,195.9L774,194L772.4,189.5L771.1,184.8L769.3,181.7L767.8,183.6L765.1,186.2L763.5,185.9L761.7,185L761.8,180.4L760.6,176.9L757.6,172.6L757.7,171.3L756,170.8L753.4,167.8L752.6,164.9L753.7,165.4L753.1,162.8L754.3,161.9L753.6,160.4L753.9,159.1L753.1,155.4L755.5,156.2L755.9,153.2L755.6,151.4L756.2,148.4L755.6,146.3L758.3,143.9L760.4,144.5L759.6,142.3L760.3,141.7L759.7,140.3L761.2,140L762.7,142.1L764.1,143L765,145.7L765.8,148.7L764.1,151.7L764.9,156L767.6,155.4L769.1,158.8L771,159.5L771,162.5L773.4,163.9L774.7,164.6L776.4,163.5L776.9,165L775.1,167.4Z" },
    WorldCountry { id: "704", cx: 795, cy: 183, path_d: "M793,205.9L795.2,204.4L798.1,204.1L796.6,201.8L800.9,198.9L800.6,194.4L799.5,191.9L799.4,188.1L798.2,185.5L795.6,182.9L793.2,179.6L790,175.2L786.2,173L786.7,171.7L788.2,170.7L786.4,167.5L783,167.5L781,164.1L778.7,161.2L779.9,160.3L782.1,160.4L784.6,159.9L786.4,158L788.1,159.4L790.8,160L790.9,162.1L792.6,163.6L795.6,164.6L792.7,167.7L791.3,171.2L791.2,173.8L794.2,177.7L797.8,182.5L800.7,184.9L803,187.9L805.5,194.8L806.1,201.4L804.1,203.9L801.1,206.3L799.2,209.5L796.1,213L794.8,210.6L795.3,208Z" },
    WorldCountry { id: "408", cx: 819, cy: 100, path_d: "M823.4,92.7L823.4,92.7L823.4,92.7ZM822.7,92.1L823.4,92.7L822.4,92.5L822,93.6L822,94.7L823.6,97L822.8,97.7L822.7,98.3L822.3,99.3L821,99.8L820.5,100.7L821.2,102.2L821.2,102.5L822.5,103.1L824.8,104.5L824.9,105.3L823.9,105.6L822.2,105.7L822.1,107.2L820.9,107.1L820.9,107.4L819.3,106.8L819.4,107.4L818.8,107.7L818.3,107L817.5,106.7L816.5,106.2L816.4,104.7L816.8,104.4L816.2,103.7L815.8,101.9L815.3,101.4L813.6,101L811.9,100.2L812.7,98.1L814.4,96.3L814.6,94L816.4,95L818.7,95.1L817.2,93.4L820.1,92L819.9,90.2Z" },
    WorldCountry { id: "410", cx: 828, cy: 112, path_d: "M820.9,107.4L820.9,107.1L822.1,107.2L822.2,105.7L823.9,105.6L824.9,105.3L824.8,104.5L829.2,108.5L831.1,110.7L833.3,114.6L833.3,116.5L831.3,117.1L830,118.5L827.8,118.8L826.5,117L825.7,114.4L822.7,110.9L824.3,110.3Z" },
    WorldCountry { id: "496", cx: 747, cy: 78, path_d: "M706.1,70.6L708.2,70.1L711.2,67.5L714,66.1L716.5,67L719,67.1L721.4,68.5L723.8,68.6L727.6,69.3L728.6,67.3L726.5,65.5L726.9,62.5L730.3,63.7L732.6,64L735.9,64.8L737.8,67L741.9,68.2L743.7,67.7L746.4,67.3L749,67.7L752.3,69.1L754.8,70.6L756.9,70.6L760.2,71.1L761.9,70.4L764.6,69.9L766.5,67.8L768.1,68.1L770.1,69.1L772.7,68.8L773.2,71.1L773.7,74.1L775.2,75.4L776.2,75L778.9,75.4L779.9,74.3L782.6,75.3L786.2,77.4L786.7,78.5L784.6,78.2L781.4,78.6L780.3,79.5L779.9,81.5L777,82.7L775.6,84.4L772.8,83.8L771.2,83.5L771.2,85.5L772.7,86.7L773.7,87.8L772.7,88.9L771.9,90.6L769.6,91.7L766,91.8L762.6,93L760.7,94.7L759,93.7L756,93.7L751.4,91.7L748.7,91.2L745.6,91.7L740.2,91L737.5,91L735.1,89.1L732.5,86.2L730.8,85.9L726.8,83.9L723.3,83.4L720.2,82.9L718.6,81.6L717.7,77.9L714.7,75.5L710.7,74.3L707.8,72.7Z" },
    WorldCountry { id: "356", cx: 716, cy: 161, path_d: "M759.7,140.3L760.3,141.7L759.6,142.3L760.4,144.5L758.3,143.9L755.6,146.3L756.2,148.4L755.6,151.4L755.9,153.2L755.5,156.2L753.1,155.4L753.9,159.1L753.6,160.4L754.3,161.9L753.1,162.8L750.3,157L749.6,157L749.7,159.3L747.8,157.4L748.1,155.4L749.3,155.2L749.7,152.1L748,151.5L745.5,151.5L742.8,151L741.9,148.5L740.6,148.3L738.1,146.8L737.8,149.2L740.2,151.2L738.8,152.5L738.5,153.8L740.4,154.8L740.5,157L742.1,159.7L743.2,162.7L743.1,164.1L741.2,164L738,164.8L738.7,167.6L737.7,169.7L734.2,172.2L731.9,176.6L730.2,178.9L727.8,181.4L728,183.1L726.8,184L724.5,185.3L723.2,185.5L722.8,188.4L724,193.3L724.5,196.4L723.7,200L724.3,206.4L722.9,206.6L721.8,209.4L722.8,210.7L720.3,211.8L719.5,214.3L718.5,215.4L715.6,211.9L713.8,206.6L712.4,202.8L711.3,201L709.4,197.4L708.2,192.7L707.5,190.3L704.3,185.2L702.2,178L700.6,173.2L699.9,168.7L698.8,165.3L695.2,167.5L693.2,167.1L688.9,162.6L690,161.3L688.9,159.9L685.2,156.8L686.5,154.3L692.5,154.3L691.3,151.2L689.5,149.4L688.6,146.6L686.5,145L688.6,141.3L691.8,141.5L693.7,137.8L694.5,134.2L696.2,130.7L695.5,128.2L697.1,126.2L694.5,124.4L693,122.1L691.2,119.1L692,117.6L696.2,118.4L698.9,117.9L700.5,115L704.6,119.1L705.2,121.9L706.7,123.7L707.2,125.4L705.2,125L707,128.8L710.2,131L714.6,133.5L713.3,135.1L713.2,138.4L716.1,139.7L719.1,141.5L723.1,143.5L726.9,144L728.9,145.8L731.1,146.1L734.5,147L736.7,146.9L736.7,145.5L735.7,143.2L735.5,141.7L736.9,140.9L737.9,143.7L738.2,144.5L741,145.8L742.5,145.3L744.8,145.5L747,145.4L746.6,143.2L745.2,142L747.2,141.6L748.8,138.9L751.2,136.7L753.7,137.6L755.1,136.1L757.1,138.3L756.6,139.8Z" },
    WorldCountry { id: "050", cx: 745, cy: 156, path_d: "M753.1,162.8L753.7,165.4L752.6,164.9L753.4,167.8L752.2,165.9L751.6,164L750.7,162.3L749.1,160.1L746.6,160L747.1,161.5L746.7,163.5L745.4,162.8L745.2,163.5L744.3,163.1L743.2,162.7L742.1,159.7L740.5,157L740.4,154.8L738.5,153.8L738.8,152.5L740.2,151.2L737.8,149.2L738.1,146.8L740.6,148.3L741.9,148.5L742.8,151L745.5,151.5L748,151.5L749.7,152.1L749.3,155.2L748.1,155.4L747.8,157.4L749.7,159.3L749.6,157L750.3,157Z" },
    WorldCountry { id: "064", cx: 742, cy: 143, path_d: "M745.2,142L746.6,143.2L747,145.4L744.8,145.5L742.5,145.3L741,145.8L738.2,144.5L737.9,143.7L739,141.1L740.1,140.2L742.3,141L743.7,141.1Z" },
    WorldCountry { id: "524", cx: 724, cy: 140, path_d: "M735.5,141.7L735.7,143.2L736.7,145.5L736.7,146.9L734.5,147L731.1,146.1L728.9,145.8L726.9,144L723.1,143.5L719.1,141.5L716.1,139.7L713.2,138.4L713.3,135.1L714.6,133.5L715.4,132.6L717.9,133.7L721.2,136L722.8,136.5L724.2,138.2L726.5,138.9L729,140.5L732.3,141.3Z" },
    WorldCountry { id: "586", cx: 683, cy: 135, path_d: "M700.5,115L698.9,117.9L696.2,118.4L692,117.6L691.2,119.1L693,122.1L694.5,124.4L697.1,126.2L695.5,128.2L696.2,130.7L694.5,134.2L693.7,137.8L691.8,141.5L688.6,141.3L686.5,145L688.6,146.6L689.5,149.4L691.3,151.2L692.5,154.3L686.5,154.3L685.2,156.8L683,155.8L681.7,153.2L679.1,150.5L674.3,151.2L669.9,151.2L666.2,151.7L666.5,147.5L670,145.7L669.5,144L668.1,143.4L667.4,140.3L664.5,138.7L663,136.6L661.3,134.7L666.1,136.5L668.7,136L670.4,136.5L670.7,135.7L672.6,136L675.8,134.5L675.2,131.5L676.2,129.5L678.1,129.5L678.2,128.6L680.1,128.1L681.1,128.4L681.9,127.5L681.2,125.4L681.8,123.3L683.2,122.4L681.6,120.1L684.1,120.2L684.4,119L683.9,117.6L684.8,116.2L684,114.5L683,113.1L684,111.6L686.6,110.9L689.4,110.5L690.5,109.9L691.8,109.5L694.2,111.1L695.8,113.7Z" },
    WorldCountry { id: "004", cx: 672, cy: 121, path_d: "M669.6,108.7L671,108.7L673.1,109.4L674,109.9L675.5,108.8L676.6,109.4L677,107.9L678.5,108L678.7,107.5L678.6,106.1L679.3,104.9L680.9,105.7L681,106.7L681.8,106.9L682.4,109.7L683.8,110.8L684.5,110.1L685.5,109.8L686.6,108.3L688.4,108.5L691.1,108.5L691.8,109.5L690.5,109.9L689.4,110.5L686.6,110.9L684,111.6L683,113.1L684,114.5L684.8,116.2L683.9,117.6L684.4,119L684.1,120.2L681.6,120.1L683.2,122.4L681.8,123.3L681.2,125.4L681.9,127.5L681.1,128.4L680.1,128.1L678.2,128.6L678.1,129.5L676.2,129.5L675.2,131.5L675.8,134.5L672.6,136L670.7,135.7L670.4,136.5L668.7,136L666.1,136.5L661.3,134.7L663,131.5L662.3,129.3L660.2,128.7L659.5,126.5L658,123.7L658.7,121.8L657.4,121.3L657.6,118.8L657.5,114.5L660.5,115.8L662.3,115.4L662.5,113.8L664.4,113.3L665.5,112.3L665.3,109.6L667.2,108.9L667.3,107.7L668.8,108.6Z" },
    WorldCountry { id: "762", cx: 680, cy: 105, path_d: "M673.1,109.4L673.5,106L672.2,103.6L670.1,102.8L670.3,101.3L672.4,101.5L673,99.6L673.1,97.5L676.2,96.8L676.2,98.3L676.9,99.2L677.9,99.1L677.3,100.1L674.4,99.6L674.8,101.5L677.4,101.2L680.9,102.3L685.5,101.8L687.2,104.9L687.9,104.5L689.7,105.3L690,106.6L691.1,108.5L688.4,108.5L686.6,108.3L685.5,109.8L684.5,110.1L683.8,110.8L682.4,109.7L681.8,106.9L681,106.7L680.9,105.7L679.3,104.9L678.6,106.1L678.7,107.5L678.5,108L677,107.9L676.6,109.4L675.5,108.8L674,109.9Z" },
    WorldCountry { id: "417", cx: 685, cy: 95, path_d: "M675.5,92.5L675.5,91.1L676.9,90.7L681.4,91.8L681.1,89.9L682.2,89.2L686.2,90.6L687,90.2L691.1,90.3L694.9,90.6L696.6,91.8L698.3,92.3L698.3,93L695.1,94.7L694.7,96L691.6,96.4L691.5,98.5L688.7,98.1L687.2,98.7L685.3,100.3L686,101L685.5,101.8L680.9,102.3L677.4,101.2L674.8,101.5L674.4,99.6L677.3,100.1L677.9,99.1L679.9,99.4L682.3,97.1L678.7,95.4L677.2,96.2L675,94.9L676.3,92.8Z" },
    WorldCountry { id: "795", cx: 650, cy: 103, path_d: "M630.2,94.1L631,93L633.7,92.3L635.6,93.2L638,95.8L639.3,95.6L642,95.6L641.2,94L643,92.8L644.5,91L648.3,92.7L649.4,95.3L650.5,95.9L653.2,95.8L654.2,96.4L656.4,99.8L660,102L662.1,103.6L665.2,105.2L669,106.7L669.6,108.7L668.8,108.6L667.3,107.7L667.2,108.9L665.3,109.6L665.5,112.3L664.4,113.3L662.5,113.8L662.3,115.4L660.5,115.8L657.5,114.5L656.6,111.7L654.6,111.5L650.9,108.5L648.8,108.2L645.6,106.5L643.7,106.2L642.7,106.8L641,106.7L639.7,108.6L637.6,109.3L636.5,106.9L636.1,103.4L633.8,102.3L633.9,100L632.2,99.8L632,97.1L634.6,97.9L636.5,96.8L634.2,94.8L632.9,93L631.2,93.8L631.6,96.2Z" },
    WorldCountry { id: "364", cx: 642, cy: 126, path_d: "M628.6,134.4L626.9,132.5L626.5,130.7L625.7,130.7L625.7,128.1L623.9,125.5L620.3,123.6L617.9,120.3L618.1,117.6L619.1,116.4L618.6,114.4L616.7,113.4L614.3,109.4L612.3,106.7L612.6,105.6L611.1,101.8L612.6,100.9L613.2,102.1L614.8,103.7L616.7,104.1L617.6,104L620,101.6L620.9,101.3L621.9,102.3L621.4,103.9L623.3,105.7L623.9,105.5L625.3,108L627.8,108.7L630,110.4L633.7,110.9L637.5,110.1L637.6,109.3L639.7,108.6L641,106.7L642.7,106.8L643.7,106.2L645.6,106.5L648.8,108.2L650.9,108.5L654.6,111.5L656.6,111.7L657.5,114.5L657.6,118.8L657.4,121.3L658.7,121.8L658,123.7L659.5,126.5L660.2,128.7L662.3,129.3L663,131.5L661.3,134.7L663,136.6L664.5,138.7L667.4,140.3L668.1,143.4L669.5,144L670,145.7L666.5,147.5L666.2,151.7L660.9,150.6L657.8,149.8L654.7,149.3L652.8,144.9L651.4,144.3L649.5,144.9L647.1,146.7L643.6,145.5L640.4,142.7L637.7,141.7L635.4,138.3L632.6,133.6L631.3,134.2L629.4,133Z" },
    WorldCountry { id: "760", cx: 600, cy: 117, path_d: "M593.4,124.6L593.3,124.6L593.6,124.1L593.4,122.7L593.7,120.8L595,119.5L594.3,118.1L593.2,118L592.5,115.3L593,113.9L593.5,113.2L594.1,112.4L593.9,110.6L594.9,111.2L597.6,110.3L599,110.9L601.1,110.9L603.8,109.6L605.2,109.7L608,109.2L607.1,111.3L605.9,112.1L606.5,114.6L606.2,118.7L601.1,122.3L596.5,126Z" },
    WorldCountry { id: "051", cx: 613, cy: 99, path_d: "M617.6,104L616.7,104.1L615.2,102.2L615.1,101.7L614,101.7L613.1,100.8L612.6,100.9L611.4,99.9L609.4,99.1L609.3,97.5L608.6,96.3L611.9,95.8L612.6,96.7L613.7,97.3L613.4,98.1L615,99.2L614.5,100.3L615.8,101.2L617,101.7Z" },
    WorldCountry { id: "752", cx: 534, cy: 35, path_d: "M523.8,43.8L524.6,42.3L526.2,40.6L526.6,37.6L525.1,36.4L524.7,33.2L525.7,31L527.8,31.1L528.4,30.2L527.5,29.4L530.2,26.3L531.8,23.9L532.9,22.4L534.8,22.4L535.1,21.3L538.8,21.6L538.9,20.3L540,20.2L542.8,21.2L546.2,22.6L547,25.8L547.9,26.7L544.6,27.3L543,28.8L543.6,30.2L540.7,32.1L537,34.1L536,37.5L537.8,39.3L540,40.7L538.5,43.6L536.3,44.2L536.1,48.6L535.2,51.1L532.4,50.8L531.4,53L528.9,53.1L527.9,50.6L525.8,47.5Z" },
    WorldCountry { id: "112", cx: 563, cy: 58, path_d: "M562.3,50.9L564.8,51.6L565.3,52.3L566.4,52L568.7,52.6L569.2,53.9L568.9,54.7L570.7,56.5L571.8,57L571.7,57.5L573.4,58L574.2,58.8L573.5,59.4L571.6,59.3L571.2,59.6L572,60.5L572.9,62.3L571,62.5L570.4,63.1L570.6,64.6L569.6,64.3L567.5,64.5L566.8,63.8L566,64.3L565.1,63.9L563.3,63.8L560.6,63.1L558.2,62.9L556.4,63L555.3,63.7L554.2,63.9L554,62.6L553.1,61.2L554.3,60.6L554.2,59.5L553.3,58.4L553,57.2L555.2,57.2L557.5,56.1L557.7,54.6L559.4,53.7L558.9,52.4L560.2,52Z" },
    WorldCountry { id: "804", cx: 574, cy: 71, path_d: "M572.9,62.3L573.8,62.5L574.3,61.8L575,61.9L577.3,61.7L579.1,63.3L578.7,63.9L579.1,64.8L581,64.9L582.1,66.2L582.2,66.8L585.4,67.8L587,67.4L588.8,68.8L590.2,68.7L593.9,69.7L594.1,70.6L593.5,72.1L594.5,73.8L594.4,74.8L592.1,75.1L591.1,75.9L591.3,77.3L589.5,77.5L588.1,78.5L585.9,78.7L584,79.8L584.5,81.5L584.1,81.4L583.7,80.8L582.9,80.7L581,80L580.5,80.8L580.2,80.4L576.3,79.6L575.9,78.5L573.7,78.9L573.2,80.6L571.7,82.9L570.5,82.4L569.4,82.9L568.3,82.3L568.8,81.9L569.1,80.9L569.6,79.9L569.3,79.3L569.8,79.1L570.1,79.5L571.5,79.6L572.1,79.4L571.6,79L571.7,78.6L570.7,77.8L570.1,76.5L569.2,76L569.2,75L568,74.2L567,74L565.1,73.1L563.5,73.4L563,73.8L562,73.8L561.6,74.6L559.9,74.9L559.1,75.3L557.9,74.6L556.4,74.6L554.9,74.2L553.9,74.9L553.7,74.1L552.2,73.2L552.5,72L553.1,71.2L553.6,71.4L552.8,70.1L554.6,67.6L555.7,67.2L555.8,66.4L554.2,63.9L555.3,63.7L556.4,63L558.2,62.9L560.6,63.1L563.3,63.8L565.1,63.9L566,64.3L566.8,63.8L567.5,64.5L569.6,64.3L570.6,64.6L570.4,63.1L571,62.5Z" },
    WorldCountry { id: "616", cx: 544, cy: 62, path_d: "M553,57.2L553.3,58.4L554.2,59.5L554.3,60.6L553.1,61.2L554,62.6L554.2,63.9L555.8,66.4L555.7,67.2L554.6,67.6L552.8,70.1L553.6,71.4L553.1,71.2L550.7,70.1L549,70.5L547.9,70.2L546.6,70.8L545.3,69.8L544.4,70.2L544.2,70L543,68.5L541.2,68.4L540.9,67.4L539.2,67.1L539,67.9L537.6,67.3L537.7,66.4L535.9,66.2L534.7,65.2L533.6,63.4L533.7,62.4L533,60.8L532,59.8L532.6,59.1L531.9,57.6L533.4,56.8L536.8,55.5L539.5,54.6L541.8,55L542,55.7L544.2,55.7L547,56.1L551.2,56L552.4,56.3Z" },
    WorldCountry { id: "040", cx: 533, cy: 76, path_d: "M540.2,74.1L540.2,75.4L538.9,75.4L539.4,76.1L538.8,78L538.4,78.6L536.3,78.6L535.1,79.3L533.1,79.1L529.6,78.3L529,77.2L526.7,77.8L526.5,78.4L525,77.9L523.8,77.8L522.6,77.3L523,76.5L522.8,76L523.6,75.8L524.8,76.7L525.1,75.8L527.2,76L528.9,75.4L530,75.5L530.8,76.1L531,75.6L530.5,73.6L531.3,73.3L532,71.9L533.9,72.8L535.1,71.6L535.9,71.4L537.8,72.3L538.9,72.1L540.1,72.7L539.9,73.1Z" },
    WorldCountry { id: "348", cx: 546, cy: 77, path_d: "M552.2,73.2L553.7,74.1L553.9,74.9L552.6,75.5L551.7,77.6L550.5,79.7L548.7,80.3L547.1,80.1L545.4,81L544.5,81.4L542.5,80.8L540.5,79.5L539.7,79.1L539.2,78.1L538.8,78L539.4,76.1L538.9,75.4L540.2,75.4L540.2,74.1L541.5,74.9L542.4,75.3L544.4,74.9L544.5,74.3L545.5,74.2L546.5,73.7L546.8,73.9L547.9,73.5L548.4,72.8L549.1,72.6L551.8,73.5Z" },
    WorldCountry { id: "498", cx: 568, cy: 77, path_d: "M563,73.8L563.5,73.4L565.1,73.1L567,74L568,74.2L569.2,75L569.2,76L570.1,76.5L570.7,77.8L571.7,78.6L571.6,79L572.1,79.4L571.5,79.6L570.1,79.5L569.8,79.1L569.3,79.3L569.6,79.9L569.1,80.9L568.8,81.9L568.3,82.3L567.6,80.9L567.6,79.5L567.3,78.2L565.7,76.3L564.7,75L563.8,74.1Z" },
    WorldCountry { id: "642", cx: 560, cy: 81, path_d: "M568.3,82.3L569.4,82.9L570.5,82.4L571.7,82.9L571.9,83.7L570.8,84.4L570,84.1L569.9,87.9L568.4,87.6L566.5,86.4L563.7,87.2L562.6,88L559,87.8L557.1,87.3L556.1,87.5L555.3,86.2L554.8,85.7L555.3,85.1L554.6,84.7L553.9,85.5L552.4,84.5L552.1,83.2L550.5,82.5L550.1,81.5L548.7,80.3L550.5,79.7L551.7,77.6L552.6,75.5L553.9,74.9L554.9,74.2L556.4,74.6L557.9,74.6L559.1,75.3L559.9,74.9L561.6,74.6L562,73.8L563,73.8L563.8,74.1L564.7,75L565.7,76.3L567.3,78.2L567.6,79.5L567.6,80.9Z" },
    WorldCountry { id: "440", cx: 553, cy: 53, path_d: "M558.9,52.4L559.4,53.7L557.7,54.6L557.5,56.1L555.2,57.2L553,57.2L552.4,56.3L551.2,56L550.9,55.3L551,54.5L549.9,54.1L547.5,53.6L546.6,51.3L549,50.5L552.8,50.7L554.9,50.4L555.3,50.9L556.5,51.1Z" },
    WorldCountry { id: "428", cx: 555, cy: 49, path_d: "M559.6,47.4L560.8,48L561.3,49.3L562.3,50.9L560.2,52L558.9,52.4L556.5,51.1L555.3,50.9L554.9,50.4L552.8,50.7L549,50.5L546.6,51.3L546.4,49.3L547.2,47.6L549.1,46.7L551.2,48.7L552.9,48.6L553,46.6L554.7,46.1L555.8,46.4L557.8,47.4Z" },
    WorldCountry { id: "233", cx: 556, cy: 44, path_d: "M560,42.2L560.4,42.7L559.2,44.1L560.4,46.6L559.6,47.4L557.8,47.4L555.8,46.4L554.7,46.1L553,46.6L552.9,45L552.2,45.4L550.6,44.4L550.2,42.9L552.7,42.2L555.4,41.9L557.8,42.3Z" },
    WorldCountry { id: "276", cx: 524, cy: 65, path_d: "M531.9,57.6L532.6,59.1L532,59.8L533,60.8L533.7,62.4L533.6,63.4L534.7,65.2L533.7,65.5L533.1,65.2L532.6,65.8L531,66.3L530.2,67.1L528.5,67.7L529,68.6L529.3,69.9L530.6,70.6L532,71.9L531.3,73.3L530.5,73.6L531,75.6L530.8,76.1L530,75.5L528.9,75.4L527.2,76L525.1,75.8L524.8,76.7L523.6,75.8L522.8,76L520.2,75L519.8,75.7L517.8,75.7L518,73.5L519.1,71.4L515.6,70.9L514.5,70.1L514.6,68.8L514.1,68.1L514.3,66.1L513.8,63.1L515.2,63.1L515.7,62L516.1,59.4L515.7,58.4L516.1,57.8L518,57.6L518.4,58.3L519.9,56.9L519.3,55.8L519.1,54.2L520.8,54.6L522.2,54.2L522.3,55.3L524.6,55.9L524.7,56.9L526.9,56.4L528.1,55.6L530.8,56.7Z" },
    WorldCountry { id: "100", cx: 562, cy: 91, path_d: "M555.3,86.2L556.1,87.5L557.1,87.3L559,87.8L562.6,88L563.7,87.2L566.5,86.4L568.4,87.6L569.9,87.9L568.8,89.2L568.3,91.5L569.3,93.4L567.1,92.9L564.8,94L564.9,95.6L562.7,95.9L560.8,94.7L559,95.6L557.1,95.5L556.7,93.4L555.3,92.4L555.7,91.9L555.4,91.5L555.7,90.5L556.5,89.5L555.1,88.1L554.8,86.9Z" },
    WorldCountry { id: "300", cx: 557, cy: 103, path_d: "M567.8,115.7L567.6,116.7L563.9,117L563.9,116.4L560.6,115.8L561,114.3L562.5,115.5L564.5,115.3L566.4,115.5L566.4,116.1ZM557.1,95.5L559,95.6L560.8,94.7L562.7,95.9L564.9,95.6L564.8,94L566.1,94.8L565.6,96.9L565,97.2L563.5,97.1L562.2,96.8L559.2,97.7L561.2,99.5L560,100.1L558.6,100.1L557.1,98.4L556.7,99.1L557.5,101.1L558.9,102.6L558,103.3L559.6,104.9L560.9,105.8L561.2,107.7L558.7,106.8L559.7,108.6L558.1,108.9L559.3,111.9L557.6,111.9L555.4,110.5L554.2,107.8L553.5,105.5L552.4,104L550.9,102.1L550.7,101.2L551.7,99.6L551.7,98.5L552.5,98L552.5,97.2L554.1,96.9L554.9,96.2L556.3,96.2L556.6,95.7Z" },
    WorldCountry { id: "792", cx: 589, cy: 103, path_d: "M614.3,109.4L613.1,109.9L612.1,109.1L609,108.6L608,109.2L605.2,109.7L603.8,109.6L601.1,110.9L599,110.9L597.6,110.3L594.9,111.2L593.9,110.6L594.1,112.4L593.5,113.2L593,113.9L591.8,112.4L592.6,111.1L591,111.4L588.8,110.6L587.3,112.6L583.5,113L581.1,111.1L578.4,111L578,112.4L576.2,112.8L573.5,111L570.7,111.1L568.8,107.7L566.8,105.9L567.7,103.3L565.9,101.7L568.3,98.5L572.1,98.4L572.8,95.9L577.6,96.4L580.3,94.2L583,93.3L587.1,93.3L591.8,95.6L595.6,96.8L598.4,96.3L600.6,96.6L603.2,94.9L605.8,94.7L608.6,96.3L609.3,97.5L609.4,99.1L611.4,99.9L612.6,100.9L611.1,101.8L612.6,105.6L612.3,106.7ZM564.8,94L567.1,92.9L569.3,93.4L569.8,94.6L572.1,95.7L571.8,96.5L568.9,96.6L567.9,97.7L566.1,99.4L565.1,97.9L565,97.2L565.6,96.9L566.1,94.8Z" },
    WorldCountry { id: "008", cx: 550, cy: 96, path_d: "M552.5,97.2L552.5,98L551.7,98.5L551.7,99.6L550.7,101.2L550.2,100.9L550.1,100.2L548.6,99.1L548.2,97.5L548.2,95.3L548.5,94.3L548,93.8L547.8,92.8L548.7,91.2L548.9,91.8L549.5,91.5L550.1,92.4L550.8,92.7L551,93.9L550.8,95L551.3,96.4Z" },
    WorldCountry { id: "191", cx: 540, cy: 84, path_d: "M539.7,79.1L540.5,79.5L542.5,80.8L544.5,81.4L545.4,81L546.1,82.2L547,83.1L546.2,84.3L545,83.6L543.3,83.6L541.2,83.1L540,83.1L539.6,83.8L538.7,83.1L538.3,84.4L539.6,85.9L540.2,86.8L541.4,88L542.4,88.7L543.5,90.1L545.8,91.3L545.5,91.8L543.1,90.7L541.6,89.5L539.3,88.5L537,86.2L537.5,86L536.3,84.6L536.1,83.6L534.5,83.1L533.9,84.4L533.1,83.4L533.1,82.3L533.2,82.2L534.8,82.3L535.2,81.8L536.1,82.3L537.1,82.4L537,81.5L537.8,81.2L537.9,79.9Z" },
    WorldCountry { id: "756", cx: 519, cy: 78, path_d: "M522.8,76L523,76.5L522.6,77.3L523.8,77.8L525,77.9L524.9,79.2L523.8,79.7L522,79.3L521.6,80.6L520.4,80.7L520,80.2L518.7,81.2L517.5,81.4L516.5,80.7L515.6,79.3L514.5,79.8L514.5,78.4L516.1,76.7L516,75.9L517.1,76.2L517.8,75.7L519.8,75.7L520.2,75Z" },
    WorldCountry { id: "442", cx: 514, cy: 69, path_d: "M514.1,68.1L514.6,68.8L514.5,70.1L513.8,70.2L513.3,69.9L513.5,68.2Z" },
    WorldCountry { id: "056", cx: 511, cy: 67, path_d: "M514.3,66.1L514.1,68.1L513.5,68.2L513.3,69.9L511.2,68.5L510,68.8L508.4,67.4L507.2,66.2L506.2,66.1L505.8,65.1L507.7,64.5L509.4,64.8L511.5,64.2L513,65.4Z" },
    WorldCountry { id: "528", cx: 513, cy: 62, path_d: "M515.7,58.4L516.1,59.4L515.7,62L515.2,63.1L513.8,63.1L514.3,66.1L513,65.4L511.5,64.2L509.4,64.8L507.7,64.5L508.8,63.7L510.7,59.5L513.8,58.3Z" },
    WorldCountry { id: "620", cx: 480, cy: 101, path_d: "M477.6,93.8L478.5,93L479.6,92.5L480.1,94.1L481.6,94.1L482,93.7L483.5,93.8L484.1,95.4L482.9,96.3L482.8,98.8L482.4,99.3L482.2,100.9L481.1,101.1L482.1,103.1L481.3,105.3L482.2,106.3L481.8,107.2L480.8,108.5L481,109.6L479.9,110.5L478.6,110L477.3,110.4L477.7,107.7L477.6,105.7L476.5,105.4L475.9,104.1L476.2,101.9L477.3,100.7L477.5,99.4L478.1,97.4L478.1,96L477.7,94.9Z" },
    WorldCountry { id: "724", cx: 491, cy: 99, path_d: "M481,109.6L480.8,108.5L481.8,107.2L482.2,106.3L481.3,105.3L482.1,103.1L481.1,101.1L482.2,100.9L482.4,99.3L482.8,98.8L482.9,96.3L484.1,95.4L483.5,93.8L482,93.7L481.6,94.1L480.1,94.1L479.6,92.5L478.5,93L477.6,93.8L477.8,91.5L476.9,90.1L480.5,87.8L483.4,88.3L486.7,88.3L489.3,88.9L491.4,88.7L495.3,88.8L496.3,90.1L500.8,91.5L501.7,90.8L504.5,92.3L507.4,91.9L507.5,93.7L505.2,95.9L502,96.6L501.8,97.7L500.3,99.5L499.3,102.2L500.3,104.1L498.8,105.6L498.3,107.8L496.3,108.4L494.5,111L491.3,111.1L488.8,111L487.2,112.2L486.2,113.5L484.9,113.2L484,112.1L483.3,110.1Z" },
    WorldCountry { id: "372", cx: 482, cy: 59, path_d: "M486,57.3L486.3,59.3L484.4,61.9L480.3,63.6L477.1,63.2L479.1,60.2L478.1,57.3L481.3,55.1L483.1,53.8L483.5,55.3L482.9,56.8L484.3,56.7Z" },
    WorldCountry { id: "540", cx: 953, cy: 326, path_d: "M954.2,325.2L955.6,327.5L956.3,329.2L954.9,330L953.8,329L952.5,327.4L951.5,325.4L950.7,322.9L950.8,321.6L951.9,321.7L953,322.9L953.7,324.2Z" },
    WorldCountry { id: "090", cx: 950, cy: 279, path_d: "M955.3,285.6L955.8,286.9L953.8,286.9L953.2,284.6L954.7,285.5ZM954.6,282.3L954.1,283L952.5,279.7L952.3,277.4L953.2,277.4L953.8,280.5ZM952.1,283.3L951,283.4L949.3,283L948.9,282.4L949.3,280.9L951,281.5L951.8,282.3ZM949.8,276.3L950.3,277.5L950.3,278.3L948.3,276.6L947,275.3L946.1,274L946.5,273.6L947.7,274.5ZM943.2,272.5L944.2,273.7L943.6,273.9L942.5,273.1L941.5,271.5L941.7,270.9Z" },
    WorldCountry { id: "554", cx: 929, cy: 396, path_d: "M943.6,391.8L941.2,393.6L938,395.8L934.9,397.1L935.2,396.3L934.6,395.8L938.4,393.1L939.1,391.3L937.4,390L938.5,388.8L941.2,387.6L943.7,385L945.3,382.9L945.9,380.6L946.5,380L946.3,378.6L946.4,375.6L947,373.2L948.2,372.9L948.3,374.8L949.6,375.7L948.2,378.7L947.3,382.3L949.1,380L949.6,380.9L948,383.4L949.2,384.5L950.7,384.8L953.2,383.5L954.2,383.9L951.2,386.9L948.8,388.8L946.9,388.8L945.4,389.8L944.5,391.2ZM915.8,403.1L919.4,401.4L922.4,399.8L925.6,397.4L927.3,396.5L929.2,394.7L932.2,393.2L931.6,394.6L931,395.9L933.9,394.6L933.4,396L932.2,397.4L930,398.9L926.3,401.2L923.8,402.5L923.3,404.1L921.4,404.1L918.2,405.3L915.6,407.4L911.2,410.5L908,411.9L905.9,412.8L903.8,412.7L903.2,411.7L900.8,411.5L901.5,410.4L904.9,408L910.9,404.9L913,404.3Z" },
    WorldCountry { id: "036", cx: 862, cy: 341, path_d: "M868.6,394.2L870,394.5L867.3,398.3L865.6,399.4L863.4,402L863.2,401.1L859.8,403.4L859.4,403.2L858,403.1L858.5,400.4L859.8,398.2L860.4,395.4L861.5,393.9L863,394.2L864.6,395.3L866.2,394.9ZM830.5,365.1L826.9,366.9L824.3,367.7L822.9,369.6L821.3,371L819,371L817.3,371.3L815.3,370.7L813.2,371.1L811.4,371.3L809,373.1L808.3,372.9L806.5,373.9L804.7,375L802.9,374.9L801.2,374.9L799.5,372.7L798.4,372L799.3,370L800.8,369.6L801.6,368.8L802.1,367.5L803.4,365.1L804,363L804.1,359.5L804.4,357.5L805.3,355.5L805.2,353.2L805.5,352.1L804.8,350.7L805.5,347.9L804.9,345.1L805.1,343.5L805.7,345.1L805.9,341.7L806.9,342.8L807.3,344.2L807.8,342.3L807.4,339.5L807.5,338.3L807.2,337.3L808.2,335.2L809,334.3L809.9,332.4L810.2,330.3L812.1,327.7L811.5,330.5L813.4,327.9L815.9,326.7L817.7,325.1L820.1,323.8L821.5,323.5L822.1,324L824.6,322.6L826.4,322.2L827,321.4L827.9,321L829.3,321.1L832.5,320L834.4,318.4L835.6,316.4L837.7,314.5L838.2,313.1L838.8,311L841.4,307.9L841.9,311.1L843.2,310.3L842.6,308.6L843.9,306.8L844.9,307.6L845.9,304.7L847.8,302.9L848.8,301.4L850.3,300.8L850.6,299.7L851.7,300.2L851.9,299.2L853.3,298.7L854.7,298.2L856.4,299.9L857.5,302.1L859.3,302.1L861,302.5L860.8,300.4L862.7,297.4L864.2,296.5L863.9,295.5L865.5,293.4L867.5,292L868.8,292.5L871.3,291.8L871.6,289.8L869.7,288.6L871.3,288.1L873,289L874.2,290.5L876.4,291.5L877.3,291.1L878.8,292.3L880.7,291.2L881.7,291.5L882.4,290.8L883.4,292.7L882.3,294.7L880.9,296.2L879.9,296.3L879.9,297.8L878.7,299.7L877.3,301.6L877.3,302.6L879.1,304.7L880.9,305.9L882,307.2L883.5,309.4L884.3,309.4L885.5,310.3L885.6,311.5L887.9,312.7L890.1,311.5L891.1,309.5L892.1,307.8L893,305.8L894.5,302.8L894.6,301L895,299.9L895.2,297.7L896.1,294.9L896.8,294.1L896.6,292.9L897.7,290.9L898.5,288.8L898.8,287.7L900.1,286.3L900.6,288.2L900.3,290.5L901,291L900.8,292.6L901.4,294.5L901.2,296.6L900.8,298L901.1,300.9L903.3,299.5L903.8,301.1L904.8,302.6L904.1,304.2L903.9,307.4L903.8,309.3L904.4,309.7L904.3,312.9L903.5,314.8L903.6,317.4L906,319.3L907.4,321L908.7,322.7L908,323.5L908.8,325.9L908.4,329.8L909.8,329L910.3,330.6L911.2,330L910.2,333.9L911.2,336.1L911.9,337.5L912.8,340.5L912.3,343.4L911.4,345.4L910.2,347.6L910,350.7L908.3,353.8L907,355.5L904.6,358.6L903.6,360.6L901.7,363.1L898.8,366.3L895.9,368L893.4,370.7L891.5,372.4L888.9,375.4L886.9,377.1L884.6,379.6L882.8,381.9L882.2,383L880,384.2L877.1,384.3L873.8,385.7L871.8,387L869.3,388.4L868.2,386.9L867,386.3L868.6,384.6L866.8,385.2L863,387.6L861.4,386.7L860.3,386.2L859,386L857.1,385L856.8,382.9L857.8,380.4L858.3,378.7L857.8,377.3L855.6,376.9L857.4,375.2L858.2,372.7L855.6,375L852.9,375.7L855.3,373.8L856.8,371.8L858.7,370.1L859.9,367.5L856.2,370.5L853.9,371.7L851.5,374.4L850.2,373L851.3,371.2L850.9,368.6L850.2,367.4L851.1,366.5L848.8,364.4L847,364.3L845.3,362.6L840.4,363L836.5,364.2L832.9,365.4Z" },
    WorldCountry { id: "144", cx: 727, cy: 216, path_d: "M730.6,217.1L730.4,221.1L729.3,222.1L726.9,223L725.3,220L724.5,214.5L725.3,208.4L727.4,210.5L728.9,213.2Z" },
    WorldCountry { id: "156", cx: 765, cy: 114, path_d: "M802.5,177L799.9,175.8L799.1,172.6L800.1,171L802.9,169.9L804.5,170L805.4,171.4L804.6,173L804.5,175.2ZM698.3,92.3L697.4,90.4L698.7,89.6L694.1,84.1L698.4,82.8L699.3,82.1L698.4,76.6L703.6,77.6L704.2,76.2L702.8,73.1L704.6,72.9L705.3,70.8L706.1,70.6L707.8,72.7L710.7,74.3L714.7,75.5L717.7,77.9L718.6,81.6L720.2,82.9L723.3,83.4L726.8,83.9L730.8,85.9L732.5,86.2L735.1,89.1L737.5,91L740.2,91L745.6,91.7L748.7,91.2L751.4,91.7L756,93.7L759,93.7L760.7,94.7L762.6,93L766,91.8L769.6,91.7L771.9,90.6L772.7,88.9L773.7,87.8L772.7,86.7L771.2,85.5L771.2,83.5L772.8,83.8L775.6,84.4L777,82.7L779.9,81.5L780.3,79.5L781.4,78.6L784.6,78.2L786.7,78.5L786.2,77.4L782.6,75.3L779.9,74.3L778.9,75.4L776.2,75L775.2,75.4L773.7,74.1L773.2,71.1L772.7,68.8L776.3,70L778.2,68.1L777.2,66.8L776.8,63.7L777.4,62.7L776,61.1L774.2,60.5L774.9,59L777.3,58.5L780.2,58.5L784.4,59.3L787.3,60.4L791.2,63.3L793.1,64.5L795.4,66.3L798.7,69.2L803.5,70.2L808,72.3L811.3,75.2L814.9,75.2L816,74L819.1,73.1L820.1,75.8L820.1,76.9L821.9,80.3L822.6,83.4L819.2,82.8L818,83.9L820.5,86.6L822.8,90.4L821.6,90.5L822.7,92.1L819.9,90.2L820.1,92L817.2,93.4L818.7,95.1L816.4,95L814.6,94L814.4,96.3L812.7,98.1L811.9,100.2L809,101.1L808,102.7L805.8,103.6L806.3,102L805,100.8L805.7,98.5L803.4,96.8L801.9,98L800.4,100.3L800,102.4L797.6,102.6L797.2,104.1L799.7,106.4L802.1,106.9L803,108.4L805.5,109.4L807.1,107L810,108.3L811.7,108.4L813.1,110.2L810,111.1L809.7,112.9L808.1,114.7L807.9,117L811.6,118.9L814.2,122.3L817.3,125.5L820.2,128.2L821.3,130.8L820.1,131.7L821.5,133.6L823.5,134.7L824.3,137.6L824.7,140.4L823.4,140.7L822.9,144.6L822.3,149.3L821.3,153.7L818.6,157L815.8,160.1L812.8,160.5L811.6,162.1L810.3,160.9L809.3,162.8L806,164.6L803.2,165.1L803.3,169L801.8,169.3L800.4,166.6L800.7,165.2L796.7,164L795.6,164.6L792.6,163.6L790.9,162.1L790.8,160L788.1,159.4L786.4,158L784.6,159.9L782.1,160.4L779.9,160.3L778.7,161.2L777.4,161.8L778.8,166L777.4,165.9L776.9,165L776.4,163.5L774.7,164.6L773.4,163.9L771,162.5L771,159.5L769.1,158.8L767.6,155.4L764.9,156L764.1,151.7L765.8,148.7L765,145.7L764.1,143L762.7,142.1L761.2,140L759.7,140.3L756.6,139.8L757.1,138.3L755.1,136.1L753.7,137.6L751.2,136.7L748.8,138.9L747.2,141.6L745.2,142L743.7,141.1L742.3,141L740.1,140.2L739,141.1L737.9,143.7L736.9,140.9L735.5,141.7L732.3,141.3L729,140.5L726.5,138.9L724.2,138.2L722.8,136.5L721.2,136L717.9,133.7L715.4,132.6L714.6,133.5L710.2,131L707,128.8L705.2,125L707.2,125.4L706.7,123.7L705.2,121.9L704.6,119.1L700.5,115L695.8,113.7L694.2,111.1L691.8,109.5L691.1,108.5L690,106.6L689.7,105.3L687.9,104.5L687.2,104.9L685.5,101.8L686,101L685.3,100.3L687.2,98.7L688.7,98.1L691.5,98.5L691.6,96.4L694.7,96L695.1,94.7L698.3,93Z" },
    WorldCountry { id: "158", cx: 828, cy: 157, path_d: "M829.9,154.2L830.2,160L829.9,163.1L827.5,160L826.4,157.3L826.8,153.7L828.1,150.9L829.7,152Z" },
    WorldCountry { id: "380", cx: 530, cy: 91, path_d: "M525,77.9L526.5,78.4L526.7,77.8L529,77.2L529.6,78.3L533.1,79.1L533,80.6L533.7,82L531.7,81.5L529.8,82.6L530.1,84.2L529.8,85.1L530.7,86.7L533.1,88.3L534.6,90.9L537.5,93.5L539.5,93.5L540.1,94.2L539.5,94.9L541.8,96.1L543.7,97L546,98.8L546.3,99.4L546,100.5L544.4,99L542.2,98.5L541.3,100.6L543.2,101.8L543.1,103.6L542,103.8L540.9,106.6L539.9,106.9L539.8,105.9L540.2,104.1L540.7,103.4L539.6,101.4L538.7,99.8L537.6,99.4L536.8,97.9L535.1,97.3L533.9,96L532.1,95.8L530,94.3L527.7,92.2L525.9,90.4L524.9,87.2L523.7,86.9L521.7,85.8L520.6,86.2L519.2,87.7L518.2,87.9L518.4,86.6L517.1,86.2L516.4,83.7L517.2,82.8L516.4,81.6L516.5,80.7L517.5,81.4L518.7,81.2L520,80.2L520.4,80.7L521.6,80.6L522,79.3L523.8,79.7L524.9,79.2ZM537.5,106.1L539.4,105.8L538.6,108.4L539.1,109.5L538.7,111.2L536.6,109.9L535.3,109.6L531.6,107.9L531.9,106.1L534.9,106.5ZM521.7,97L522.9,96L524.5,98.3L524.4,102.7L523.2,102.4L522.2,103.5L521.3,102.7L521,98.7L520.3,96.8Z" },
    WorldCountry { id: "208", cx: 522, cy: 51, path_d: "M522.2,54.2L520.8,54.6L519.1,54.2L518.1,52.7L517.8,49.9L518.2,49.2L518.7,48.4L520.7,48.2L521.4,47.5L523.1,46.7L523.1,48.1L522.5,49L522.9,49.7L524.1,50.1L523.6,51.2L522.9,50.9L521.5,52.8ZM527.4,51.1L528.2,52.5L527.1,54.7L524.6,53.1L524.2,52Z" },
    WorldCountry { id: "826", cx: 494, cy: 58, path_d: "M486,57.3L484.3,56.7L482.9,56.8L483.5,55.3L483.1,53.8L485,53.7L487.3,55.4ZM493,58.6L493,58.6L493.3,57L491.9,55.2L491.9,55.2L489.1,54.7L488.6,54L489.5,52.7L488.8,52L487.5,53.3L487.5,50.6L486.5,49.3L487.4,46.5L489.2,44.4L490.9,44.6L493.5,44.4L491.1,47.2L493.3,46.9L495.7,46.9L495.1,49L493.1,51.5L495.4,51.6L495.5,51.9L497.5,55.2L499,55.6L500.4,58.8L501.1,60L503.8,60.5L503.6,62.3L502.4,63.2L503.3,64.7L501.3,66.2L498.2,66.2L494.2,67L493.1,66.4L491.6,67.8L489.4,67.5L487.8,68.6L486.5,68L490,64.9L492.1,64.3L492.1,64.3L488.5,63.8L487.9,62.7L490.3,61.8L489.1,60.2L489.6,58.4Z" },
    WorldCountry { id: "352", cx: 462, cy: 29, path_d: "M471.1,25.7L470.4,27.1L472.5,28.6L469.6,30.3L463.5,31.9L461.6,32.4L459,32L453.4,31.3L455.6,30.3L451.4,29.1L455.1,28.7L455.2,28L451,27.5L452.7,26.1L455.8,25.8L458.6,27.3L461.9,26.1L464.3,26.7L467.8,25.5Z" },
    WorldCountry { id: "031", cx: 619, cy: 99, path_d: "M615,93.8L615.8,94L617.9,95.9L619.1,96.1L619.3,95.3L620.5,94L622.2,95.7L624,98L625.2,98.2L626.2,99.1L624.2,99.3L624.4,101.9L624.2,103.1L623.5,103.8L623.9,105.5L623.3,105.7L621.4,103.9L621.9,102.3L620.9,101.3L620,101.6L617.6,104L617,101.7L615.8,101.2L614.5,100.3L615,99.2L613.4,98.1L613.7,97.3L612.6,96.7L611.9,95.8L612.4,95.3L614.5,96.2L615.9,96.4L616.1,96L614.5,94.3ZM616.7,104.1L614.8,103.7L613.2,102.1L612.6,100.9L613.1,100.8L614,101.7L615.1,101.7L615.2,102.2Z" },
    WorldCountry { id: "268", cx: 608, cy: 93, path_d: "M598,88.8L598.2,88.4L600.4,88.9L604.1,89.5L607.8,91L608.4,91.6L609.8,91.1L612.2,91.8L613.3,93.1L615,93.8L614.5,94.3L616.1,96L615.9,96.4L614.5,96.2L612.4,95.3L611.9,95.8L608.6,96.3L605.8,94.7L603.2,94.9L603.3,93.5L602.2,91.3L600.6,90.1L599.1,89.8Z" },
    WorldCountry { id: "608", cx: 844, cy: 201, path_d: "M838,197.5L836.1,194.6L838.5,194.8L839.8,196.1L839.5,199.4ZM844.5,207.8L845.1,206.7L845,204.4L846.6,204.2L846.5,206.7L848,203.1L848.3,206.7L847.4,207.9L846.9,210.3L846.1,211.4L844.1,208.8ZM855.9,213.7L856.5,216.2L856.8,218.4L856.2,221.8L854.8,218L853.7,219.9L854.8,222.7L854.2,224.5L850.7,222.3L849.6,219.5L850.3,217.7L848.3,215.9L847.6,217.5L846.3,217.4L844.4,219.5L843.8,218.4L844.6,215.2L846.3,214.1L847.6,212.7L848.8,214.4L850.9,213.3L851.1,211.7L853.1,211.6L852.6,208.6L855.1,210.4L855.5,212.3ZM833.3,210.3L830,213.9L831.1,211.2L832.8,208.9L834.2,206.3L835.1,202.5L836.1,205.6L834.5,207.7ZM838,176.9L837.9,178.4L839.5,181.1L839.4,184.2L838.1,185.4L838.2,188.4L839.5,191.4L841,191.8L842.2,191.4L846,193.5L846.1,195.5L847.2,196.4L847.2,198.1L844.7,196.3L843.3,194.3L842.9,195.7L840.7,193.4L838.2,194L836.7,193.2L836.6,191.6L837.3,190.7L836.3,189.8L836.2,191.2L834.4,189L833.6,187.4L832.8,183.8L834.2,185L833.1,179.2L833.2,175.8L834.9,175.8L836.9,176.9L837.5,175.9ZM842.2,202.4L841.5,200.6L843.3,201.7L845.1,201.7L845.3,203.3L844.2,204.9L842.6,206.1L842.3,204.3ZM851.5,199.5L852.9,203.8L850.6,202.8L850.8,204L851.9,206.4L850.6,207.2L850.2,204.5L849.3,204.4L848.5,202.1L850.2,202.4L849.9,200.9L847.7,198.1L850.4,198.1Z" },
    WorldCountry { id: "458", cx: 810, cy: 232, path_d: "M782.5,221.1L782.9,220.5L785.3,222.1L785.7,224.1L787.5,223.6L788.3,222L789,222.4L790.8,224.7L792.1,227.2L792.4,229.8L792.2,231.5L792.5,232.9L792.8,235.1L793.9,236.2L795,239.5L795,240.8L793,241.1L790.3,238.3L786.8,235.2L786.5,233.3L784.7,230.7L784.2,227.6L783.1,225.5L783.2,222.7ZM833.3,230L830.8,229.3L827.5,229.3L826.8,233.7L825.7,235L824.4,240.3L822.1,241.1L819.4,240L818.1,240.4L816.5,242.3L814.6,242L812.8,242.8L810.9,240.7L810.3,238.1L812.4,239.4L814.6,238.7L815.1,235.5L816.3,234.7L819.6,233.9L821.5,230.9L822.8,228.5L824.2,230.5L824.7,229.2L826.1,229.3L826.1,226.9L826.1,225L828.1,222.3L829.3,219.4L830.4,219.4L832,221.3L832.3,222.9L834.2,224L836.7,225.1L836.6,226.6L834.7,226.8L835.3,228.7Z" },
    WorldCountry { id: "096", cx: 825, cy: 228, path_d: "M826.1,225L826.1,226.9L826.1,229.3L824.7,229.2L824.2,230.5L822.8,228.5L823.8,227.1Z" },
    WorldCountry { id: "705", cx: 536, cy: 80, path_d: "M533.1,79.1L535.1,79.3L536.3,78.6L538.4,78.6L538.8,78L539.2,78.1L539.7,79.1L537.9,79.9L537.8,81.2L537,81.5L537.1,82.4L536.1,82.3L535.2,81.8L534.8,82.3L533.2,82.2L533.7,82L533,80.6Z" },
    WorldCountry { id: "246", cx: 553, cy: 31, path_d: "M555.5,20.3L555.6,21.7L559,23L557.7,24.6L560.7,27.1L559.9,29L562.2,30.7L561.8,32.2L565.3,33.8L564.8,35.1L563.3,36.5L559.6,39.6L555.8,39.8L552.2,40.7L548.8,41.3L547.3,39.9L545.1,39.1L545.2,36.6L543.7,34.5L544.5,33.1L546,31.6L550.2,29.1L551.4,28.6L551,27.7L547.9,26.7L547,25.8L546.2,22.6L542.8,21.2L540,20.2L541.1,19.7L543.5,20.7L546,20.6L548.2,21.1L549.8,20.2L550.4,18.8L553.2,18.1L555.9,18.9Z" },
    WorldCountry { id: "703", cx: 546, cy: 72, path_d: "M553.1,71.2L552.5,72L552.2,73.2L551.8,73.5L549.1,72.6L548.4,72.8L547.9,73.5L546.8,73.9L546.5,73.7L545.5,74.2L544.5,74.3L544.4,74.9L542.4,75.3L541.5,74.9L540.2,74.1L539.9,73.1L540.1,72.7L540.3,72L541.4,72.1L542.1,71.8L542.2,71.5L542.6,71.4L542.7,70.7L543.2,70.5L543.5,70L544.2,70L544.4,70.2L545.3,69.8L546.6,70.8L547.9,70.2L549,70.5L550.7,70.1Z" },
    WorldCountry { id: "203", cx: 536, cy: 69, path_d: "M534.7,65.2L535.9,66.2L537.7,66.4L537.6,67.3L539,67.9L539.2,67.1L540.9,67.4L541.2,68.4L543,68.5L544.2,70L543.5,70L543.2,70.5L542.7,70.7L542.6,71.4L542.2,71.5L542.1,71.8L541.4,72.1L540.3,72L540.1,72.7L538.9,72.1L537.8,72.3L535.9,71.4L535.1,71.6L533.9,72.8L532,71.9L530.6,70.6L529.3,69.9L529,68.6L528.5,67.7L530.2,67.1L531,66.3L532.6,65.8L533.1,65.2L533.7,65.5Z" },
    WorldCountry { id: "232", cx: 608, cy: 187, path_d: "M601.6,191.1L601.2,189.6L602,184.1L602.1,181.6L602.9,180.4L604.9,179.8L606.2,177.7L608.1,182L609.1,185.4L610.8,187.3L614.8,190.8L616.5,192.9L618.1,195.1L619.1,196.4L620.5,197.5L619.7,198.4L618.5,198.1L617.5,196.9L616.2,194.7L614.9,193.5L614.1,192.2L611.6,190.7L609.7,190.6L608.9,189.9L607.4,190.7L605.6,189L604.9,191.8Z" },
    WorldCountry { id: "392", cx: 851, cy: 109, path_d: "M857.8,102.6L857.6,106L859.8,109.5L860.5,112.2L861.9,113.9L862,116.3L859.6,117.9L855.2,118.1L853.6,122L851.1,120.7L849.7,118.1L845.6,118.9L843.3,120.5L840.3,120.6L844.3,123.1L845.4,129L844.4,130.5L842.5,129.1L841.6,126L839.5,125L837.3,122.6L839.2,121.5L839.4,119.4L841.1,117.6L841.7,115.3L846.3,114.2L849.4,114.9L848.6,108.9L851.3,110.5L853,107.2L853.6,105.9L852.6,101.8L849.7,98.1L849.3,96L851.6,95.4L856.1,100ZM853.4,87.1L854.1,85.8L857.4,89.3L854.5,90.2L854.6,93.4L849.2,91.2L850.3,94.7L847.6,94.8L845,91.6L844.4,89.1L846.9,88.9L844.3,84.5L843.1,82.1L848.5,85.4L851.2,86.4ZM844.7,122L845.1,120L846.7,120.4L847,118.9L849.3,119.7L850.3,120.8L849.9,122.9L848.3,121.8L847.3,122.6L847.7,124.7L845.5,123.7Z" },
    WorldCountry { id: "600", cx: 341, cy: 333, path_d: "M340.2,321.9L341.3,323.9L341.8,328.9L344.8,329.6L345.8,328.9L347.8,329.9L348.4,331L349.1,334.3L349.7,335.7L350.7,335.9L351.6,335.3L352.7,335.9L353,337.9L353,340.1L352.8,342.2L352.8,345.3L350.9,348.1L348.8,348.7L345.7,348.1L342.9,347.1L344.6,341.7L343.9,340.1L340.9,338.7L337.2,336L334.8,335.4L328.9,329.5L329.3,325.1L329.1,323.1L330,319.9L334.6,318.8L337.2,318.8L340,320.7Z" },
    WorldCountry { id: "887", cx: 632, cy: 186, path_d: "M643.4,174L646.2,180.1L647.3,182.7L645.4,183.7L645,185.4L645.1,186.7L642.4,188.2L638.1,190L635.8,192.6L634.6,192.8L633.8,192.6L632.2,194.2L630.5,194.9L628.2,195.1L627.5,195.3L626.9,196.3L626.2,196.6L625.9,197.5L624.5,197.4L623.6,198L621.7,197.8L620.8,195.6L620.8,193.5L620.2,192.4L619.5,189.6L618.6,188.1L619.1,187.9L618.7,186.2L619,185.5L618.8,183.9L619.9,182.7L619.5,181.1L620.1,179.3L621.3,180.2L622,179.9L625.2,179.8L625.7,180.2L628.4,180.6L629.5,180.4L630.3,181.6L631.5,181L633.1,177.1L635.5,175.4Z" },
    WorldCountry { id: "682", cx: 621, cy: 156, path_d: "M592.8,136.4L595.9,137L596.9,135.9L597.3,134.6L599.3,134.1L599.6,132.9L600.4,132.3L597.3,128.8L602.3,127.1L602.7,126.5L606,127.5L610.3,129.9L618.8,137L623.8,137.3L626.2,137.7L627.2,139.4L629,139.3L630.5,142.3L632,143.2L632.6,144.4L634.7,145.9L635.1,147.4L635,148.6L635.5,149.8L636.4,150.8L636.9,152L637.5,152.9L638.4,153.6L639.1,153.4L639.8,154.8L640,155.6L641.6,159.3L650,161.1L650.5,160.4L652.1,162.9L651.2,170.3L643.4,174L635.5,175.4L633.1,177.1L631.5,181L630.3,181.6L629.5,180.4L628.4,180.6L625.7,180.2L625.2,179.8L622,179.9L621.3,180.2L620.1,179.3L619.5,181.1L619.9,182.7L618.8,183.9L618.3,182.3L617.3,181.1L617,179.7L615.5,178.3L613.7,175.2L612.7,172.2L610.6,169.7L609.3,169L607.2,165.5L606.6,163L606.5,160.8L604.6,156.8L603.1,155.4L601.6,154.6L600.5,152.5L600.5,151.7L599.6,149.8L598.7,149L597.4,146.3L595.4,143.5L593.8,141L592.5,141L592.7,139.1L592.7,137.8Z" },
    WorldCountry { id: "x158", cx: 587, cy: 116, path_d: "M584.5,116.3L584.7,116.2L584.9,115.4L586.8,115.5L589,114.4L587.4,115.9L587.7,116.5L587.4,116.4L587,116.7L586.6,116.6L586.5,116.7L586.4,116.4L586.2,116.2L585.6,116.1L585,116.4Z" },
    WorldCountry { id: "196", cx: 585, cy: 117, path_d: "M584.5,116.3L585,116.4L585.6,116.1L586.2,116.2L586.4,116.4L586.5,116.7L586.6,116.6L587,116.7L587.4,116.4L587.7,116.5L587.8,116.8L585.4,118.2L584.1,117.8L583.3,116.4Z" },
    WorldCountry { id: "504", cx: 477, cy: 135, path_d: "M494.4,116.2L495.4,118.4L495.5,120.4L496.4,124.1L497.1,124.8L496.6,126.2L493.1,126.8L491.9,128.1L490.4,128.4L490.3,131L487.2,132.4L486.1,134.1L483.9,135.1L481.3,135.6L476.9,138.2L476.8,142.5L476.4,142.5L476.4,144.4L474.8,144.5L473.9,145.3L472.7,145.3L471.7,144.8L469.4,145.2L468.5,148L467.6,148.3L466.2,152.8L462.3,156.8L461.2,161.8L460,163.4L459.6,164.8L453.5,165.1L453.4,165.1L453.6,163.4L454.7,162.4L455.7,160.5L455.5,159.2L456.6,156.6L458.2,154.3L459.1,153.8L459.9,151.6L460.1,149.7L461.1,147.5L463,146.2L464.9,142.5L464.9,142.5L466.3,141.1L468.8,140.7L471,138.3L472.4,137.3L474.7,134.4L474.2,130L475.3,127L475.7,125.1L477.4,122.8L480.1,121.2L482.1,119.8L483.9,116.2L484.7,114.1L486.6,114.2L488.2,115.6L490.6,115.4L493.3,116.1Z" },
    WorldCountry { id: "818", cx: 580, cy: 147, path_d: "M600.7,162.9L589.9,162.9L579.3,162.9L568.3,162.9L567.4,149.5L566.4,136.8L565.4,134L565.9,131.8L565.3,130.3L566.1,128.6L569.6,128.6L572.3,129.5L575,130.5L576.3,131.1L578.2,130L579.1,128.9L581.4,128.7L583.3,129.1L584.3,130.8L584.7,129.7L586.9,130.5L589,130.7L590.2,129.8L592.3,135L592.7,135.9L592.1,137.3L591.8,140L591.3,141.9L590.7,142.5L589.7,141.3L588.4,139.7L585.9,134.7L585.7,135L587.2,138.7L589.2,142.3L591.8,147.9L593,149.8L594,151.9L596.9,155.9L596.4,156.5L596.7,158.9L600.2,162.2Z" },
    WorldCountry { id: "434", cx: 548, cy: 145, path_d: "M568.3,162.9L568.7,170.3L565.6,170.3L565.6,171.8L554.3,164.8L543.1,157.8L540.5,159.8L538.6,161.1L537,159.1L532.6,157.6L531.4,155.3L529.2,153.6L527.9,154.3L526.9,152.2L526.7,150.7L525.1,148.1L526.1,146.6L525.8,144.3L526.1,142.3L525.8,140.7L526.2,137.8L526,136.2L525.1,133L526.3,132.2L526.5,130.7L526.2,129.3L527.9,127.9L528.7,126.8L529.9,125.8L530,123.2L533.1,124.3L534.2,124.1L536.4,124.6L539.9,126.2L541.3,129.3L543.7,130L547.5,131.4L550.5,133.2L551.7,132.3L552.9,130.7L552.1,128L552.7,126.3L554.5,124.6L556.3,124.2L559.9,124.9L560.9,126.4L561.9,126.5L562.8,127L565.4,127.5L566.1,128.6L565.3,130.3L565.9,131.8L565.4,134L566.4,136.8L567.4,149.5Z" },
    WorldCountry { id: "231", cx: 611, cy: 213, path_d: "M634.6,215.3L627,226.7L623.4,226.9L620.9,229.5L619.1,229.6L618.4,230.8L616.4,230.8L615.3,229.5L612.7,231.1L611.9,232.7L610,232.4L609.4,232L608.7,232.1L607.8,232L604.2,228.8L602.2,228.8L601.2,227.5L601.2,225.4L599.7,224.8L597.9,220.6L596.6,219.8L596.1,218.2L594.6,216.4L592.9,216.1L593.8,213.9L595.3,213.9L595.6,212.7L595.5,209.3L596.2,205.3L597.5,204.3L597.7,202.7L598.8,199.9L600.4,198L601.3,194.3L601.6,191.1L604.9,191.8L605.6,189L607.4,190.7L608.9,189.9L609.7,190.6L611.6,190.7L614.1,192.2L614.9,193.5L616.2,194.7L617.5,196.9L618.5,198.1L617.6,199.8L616.8,201.6L617.1,202.6L617.1,203.7L618.7,203.8L619.4,203.5L620,204.2L619.5,205.6L620.6,207.6L621.7,209.5L622.9,210.8L632.3,215.3Z" },
    WorldCountry { id: "262", cx: 619, cy: 201, path_d: "M618.5,198.1L619.7,198.4L620.5,197.5L621.3,198.7L621.3,200.3L619.7,201.2L621,202.2L620,204.2L619.4,203.5L618.7,203.8L617.1,203.7L617.1,202.6L616.8,201.6L617.6,199.8Z" },
    WorldCountry { id: "x165", cx: 630, cy: 209, path_d: "M637.2,202.4L637.2,202.4L637.3,204L637.5,207.8L637.6,209.8L636.5,212.1L634.6,215.3L632.3,215.3L622.9,210.8L621.7,209.5L620.6,207.6L619.5,205.6L620,204.2L621,202.2L621.9,202.9L622.5,204.5L623.9,206L625.3,206L627.9,205.1L630.9,204.6L633.3,203.5L634.7,203.2L635.7,202.5Z" },
    WorldCountry { id: "800", cx: 592, cy: 241, path_d: "M596,249.4L590.2,249.7L587.1,249.6L586.1,250.1L584.4,251.3L583.7,250.9L583.8,248L584.4,246.5L584.6,243.5L585.2,241.7L586.2,239.7L587.3,238.7L588.2,237.3L587.1,236.8L587.2,232.4L588.4,231.3L590.2,232.2L592.4,231.3L594.4,231.3L596.1,229.6L597.5,232.2L597.9,234.1L599.2,238.5L598.1,241.3L596.8,243.8L595.9,245.3Z" },
    WorldCountry { id: "646", cx: 585, cy: 253, path_d: "M586.1,250.1L587.2,252.2L587,254.5L586.2,255L584.7,254.7L583.8,256.9L582.1,256.6L582.4,254.5L582.8,254.2L582.9,251.9L583.7,250.9L584.4,251.3Z" },
    WorldCountry { id: "070", cx: 543, cy: 86, path_d: "M545.8,91.3L543.5,90.1L542.4,88.7L541.4,88L540.2,86.8L539.6,85.9L538.3,84.4L538.7,83.1L539.6,83.8L540,83.1L541.2,83.1L543.3,83.6L545,83.6L546.2,84.3L547,84.2L546.6,85.6L547.9,86.8L547.7,88.3L547.1,88.5L546.7,88.8L546,89.5Z" },
    WorldCountry { id: "807", cx: 554, cy: 95, path_d: "M555.3,92.4L556.7,93.4L557.1,95.5L556.6,95.7L556.3,96.2L554.9,96.2L554.1,96.9L552.5,97.2L551.3,96.4L550.8,95L551,93.9L551.4,93.9L551.4,93.2L552.8,92.7L553.4,92.6L554.2,92.4Z" },
    WorldCountry { id: "688", cx: 551, cy: 86, path_d: "M545.4,81L547.1,80.1L548.7,80.3L550.1,81.5L550.5,82.5L552.1,83.2L552.4,84.5L553.9,85.5L554.6,84.7L555.3,85.1L554.8,85.7L555.3,86.2L554.8,86.9L555.1,88.1L556.5,89.5L555.7,90.5L555.4,91.5L555.7,91.9L555.3,92.4L554.2,92.4L553.4,92.6L553.2,92.4L553.5,92L553.7,91.2L553.3,91.2L552.8,90.6L552.4,90.5L552,89.9L551.5,89.7L551.1,89.3L550.7,89.5L550.5,90.5L549.9,90.8L550.1,90.5L549.1,89.8L548.2,89.5L547.8,89L547.1,88.5L547.7,88.3L547.9,86.8L546.6,85.6L547,84.2L546.2,84.3L547,83.1L546.1,82.2Z" },
    WorldCountry { id: "499", cx: 548, cy: 91, path_d: "M549.5,91.5L548.9,91.8L548.7,91.2L547.8,92.8L548,93.8L547.5,93.5L546.7,92.5L545.5,91.8L545.8,91.3L546,89.5L546.7,88.8L547.1,88.5L547.8,89L548.2,89.5L549.1,89.8L550.1,90.5L549.9,90.8Z" },
    WorldCountry { id: "x172", cx: 552, cy: 92, path_d: "M551,93.9L550.8,92.7L550.1,92.4L549.5,91.5L549.9,90.8L550.5,90.5L550.7,89.5L551.1,89.3L551.5,89.7L552,89.9L552.4,90.5L552.8,90.6L553.3,91.2L553.7,91.2L553.5,92L553.2,92.4L553.4,92.6L552.8,92.7L551.4,93.2L551.4,93.9Z" },
    WorldCountry { id: "780", cx: 328, cy: 206, path_d: "M326.9,204.8L328.5,204.4L329.1,204.5L328.8,207.3L326.4,207.7L325.9,207.4L326.8,206.3Z" },
    WorldCountry { id: "728", cx: 585, cy: 218, path_d: "M587.2,232.4L584.7,229.8L584,228.2L582.4,229L581.1,228.8L580.4,229.4L579.1,229L577.3,225.8L576.9,224.6L574.7,223.1L574,220.8L572.8,219.2L570.8,217.2L570.8,216L569.2,214.4L567.3,212.9L568.1,212.5L569.1,211.8L569.7,208.4L570.4,206.7L572.4,206.2L572.9,207.2L574.5,209.4L575.2,209.7L576.2,209.1L578.3,209.2L578.7,210L581.5,210L581.5,209.2L583,208.5L583.2,207.4L584.3,206.6L586.7,208.8L588.1,208.4L589.4,205.7L590.9,203.6L590.6,201.4L589.8,200.3L591.5,200.1L591.7,199.2L593,199.5L592.8,202.3L593.2,205L594.7,206.5L595.1,207.8L595.1,209.7L595.5,209.7L595.6,212.7L595.3,213.9L593.8,213.9L592.9,216.1L594.6,216.4L596.1,218.2L596.6,219.8L597.9,220.6L599.7,224.8L597.8,227.3L596.1,229.6L594.4,231.3L592.4,231.3L590.2,232.2L588.4,231.3Z" },
];
