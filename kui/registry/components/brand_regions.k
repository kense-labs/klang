// BrandRegionsScreen — Regional AI search visibility screen with interactive choropleth
// world map, continent zoom presets, measure/period/dimension filters, and 16-country rankings.
// Faithful pure-K source-to-source port of KUI registry/src/components/brand_regions.rs.

namespace kui_brand_regions;

import std;
import math;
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

let TAG_ICON_SVG: const u8[:] = "<circle cx=\"17.5\" cy=\"6.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M2.77423 11.1439C1.77108 12.2643 1.7495 13.9546 2.67016 15.1437C4.49711 17.5033 6.49674 19.5029 8.85633 21.3298C10.0454 22.2505 11.7357 22.2289 12.8561 21.2258C15.8979 18.5022 18.6835 15.6559 21.3719 12.5279C21.6377 12.2187 21.8039 11.8397 21.8412 11.4336C22.0062 9.63798 22.3452 4.46467 20.9403 3.05974C19.5353 1.65481 14.362 1.99377 12.5664 2.15876C12.1603 2.19608 11.7813 2.36233 11.472 2.62811C8.34412 5.31646 5.49781 8.10211 2.77423 11.1439Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7.00002 14.0002L10 17.0002\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let HASH_ICON_SVG: const u8[:] = "<path d=\"M7 3V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 3V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M21 7L3 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M21 17L3 17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let LAYERS_ICON_SVG: const u8[:] = "<path d=\"M8.64298 3.14559L6.93816 3.93362C4.31272 5.14719 3 5.75397 3 6.75C3 7.74603 4.31272 8.35281 6.93817 9.56638L8.64298 10.3544C10.2952 11.1181 11.1214 11.5 12 11.5C12.8786 11.5 13.7048 11.1181 15.357 10.3544L17.0618 9.56638C19.6873 8.35281 21 7.74603 21 6.75C21 5.75397 19.6873 5.14719 17.0618 3.93362L15.357 3.14559C13.7048 2.38186 12.8786 2 12 2C11.1214 2 10.2952 2.38186 8.64298 3.14559Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.788 11.0972C20.9293 11.2959 21 11.5031 21 11.7309C21 12.7127 19.6873 13.3109 17.0618 14.5072L15.357 15.284C13.7048 16.0368 12.8786 16.4133 12 16.4133C11.1214 16.4133 10.2952 16.0368 8.64298 15.284L6.93817 14.5072C4.31272 13.3109 3 12.7127 3 11.7309C3 11.5031 3.07067 11.2959 3.212 11.0972\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.3767 16.2661C20.7922 16.5971 21 16.927 21 17.3176C21 18.2995 19.6873 18.8976 17.0618 20.0939L15.357 20.8707C13.7048 21.6236 12.8786 22 12 22C11.1214 22 10.2952 21.6236 8.64298 20.8707L6.93817 20.0939C4.31272 18.8976 3 18.2995 3 17.3176C3 16.927 3.20778 16.5971 3.62334 16.2661\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let LOCATION_PIN_SVG: const u8[:] = "<path d=\"M13.6177 21.367C13.1841 21.773 12.6044 22 12.0011 22C11.3978 22 10.8182 21.773 10.3845 21.367C6.41302 17.626 1.09076 13.4469 3.68627 7.37966C5.08963 4.09916 8.45834 2 12.0011 2C15.5439 2 18.9126 4.09916 20.316 7.37966C22.9082 13.4393 17.599 17.6389 13.6177 21.367Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M15.5 11C15.5 12.933 13.933 14.5 12 14.5C10.067 14.5 8.5 12.933 8.5 11C8.5 9.067 10.067 7.5 12 7.5C13.933 7.5 15.5 9.067 15.5 11Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";

let AI_BUBBLE_SVG: const u8[:] = "<path d=\"M14.1706 20.8905C18.3536 20.6125 21.6856 17.2332 21.9598 12.9909C22.0134 12.1607 22.0134 11.3009 21.9598 10.4707C21.6856 6.22838 18.3536 2.84913 14.1706 2.57107C12.7435 2.47621 11.2536 2.47641 9.8294 2.57107C5.64639 2.84913 2.31441 6.22838 2.04024 10.4707C1.98659 11.3009 1.98659 12.1607 2.04024 12.9909C2.1401 14.536 2.82343 15.9666 3.62791 17.1746C4.09501 18.0203 3.78674 19.0758 3.30021 19.9978C2.94941 20.6626 2.77401 20.995 2.91484 21.2351C3.05568 21.4752 3.37026 21.4829 3.99943 21.4982C5.24367 21.5285 6.08268 21.1757 6.74868 20.6846C7.1264 20.4061 7.31527 20.2668 7.44544 20.2508C7.5756 20.2348 7.83177 20.3403 8.34401 20.5513C8.8044 20.7409 9.33896 20.8579 9.8294 20.8905C11.2536 20.9852 12.7435 20.9854 14.1706 20.8905Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.5 15L9.34189 9.47434C9.43631 9.19107 9.7014 9 10 9C10.2986 9 10.5637 9.19107 10.6581 9.47434L12.5 15M15.5 9V15M8.5 13H11.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

enum BrandRegionsTab {
    Visibility,
    Sentiment,
    Topics,
    Platforms,
    Regions,
    Shopping,
    Citations,
}

enum BrandRegionsPeriod {
    Days7,
    Days15,
    Days30,
    Custom,
}

enum BrandRegionsMeasure {
    Visibility,
    ShareOfVoice,
    Sentiment,
}

enum BrandMapZoom {
    World,
    Americas,
    Europe,
    Asia,
}

enum OpenPopover {
    None,
    More,
    Tags,
    Topics,
    Platforms,
    ChartConfig,
}

struct BrandRegionDeltas {
    visibility: f32,
    sov: f32,
    sentiment: f32,
}

struct BrandRegionRow {
    id: const u8[:],
    name: const u8[:],
    flag: const u8[:],
    visibility: f32,
    sov: f32,
    sentiment: f32,
    change: BrandRegionDeltas,
    cx: f32,
    cy: f32,
    poly: const u8[:],
}

struct State {
    id_str: const u8[:],
    active_nav: i64 = 1,       // Answer Engine Insights
    sidebar_open: bool = true,
    active_tab: i64 = 4,       // 4=Regions (default)
    period: i64 = 0,           // 0=7d, 1=15d, 2=30d, 3=Custom
    measure: i64 = 0,          // 0=Visibility, 1=Share of Voice, 2=Sentiment
    zoom: i64 = 0,             // 0=World, 1=Americas, 2=Europe, 3=Asia
    shading: bool = true,
    selected_idx: i64 = -1,    // -1=none locked; 0..15 base region index
    tags_mask: i64 = 0,        // bits 0..2: Branded, Competitors, Pricing
    topics_mask: i64 = 0,      // bits 0..2: AI visibility, SEO tools, Content
    platforms_mask: i64 = 0,   // bits 0..3: ChatGPT, Perplexity, Gemini, Claude
    open_popover: i64 = 0,     // 0=None, 1=More, 2=Tags, 3=Topics, 4=Platforms, 5=ChartConfig
    toast_kind: i64 = 0,       // 0=none, 1=tab, 2=answers, 3=csv, 4=link, 5=report
    toast_tab: i64 = 0,
    toast_ts: f32 = 0.0,
}

fn new(id: const u8[:] = "brand-regions") -> State {
    State { id_str: id, .. }
}

fn tab_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Visibility", "可见度"); }
    if idx == 1 { return kui::tr(ui, "Sentiment", "情感倾向"); }
    if idx == 2 { return kui::tr(ui, "Topics", "主题"); }
    if idx == 3 { return kui::tr(ui, "Platforms", "平台"); }
    if idx == 4 { return kui::tr(ui, "Regions", "国家与地区"); }
    if idx == 5 { return kui::tr(ui, "Shopping", "购物推荐"); }
    kui::tr(ui, "Citations", "引用来源")
}

fn period_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return "7d"; }
    if idx == 1 { return "15d"; }
    if idx == 2 { return "30d"; }
    kui::tr(ui, "Custom", "自定义")
}

fn period_scale_factor(idx: i64) -> f32 {
    if idx == 0 { return 1.0; }
    if idx == 1 { return 0.94; }
    if idx == 2 { return 0.88; }
    0.90
}

fn measure_short_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Visibility", "可见度"); }
    if idx == 1 { return kui::tr(ui, "Share of Voice", "声量占比"); }
    kui::tr(ui, "Sentiment", "情感度")
}

fn measure_long_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Visibility", "可见度"); }
    if idx == 1 { return kui::tr(ui, "Share of voice", "声量占比"); }
    kui::tr(ui, "Positive sentiment", "正面情感度")
}

fn measure_upper_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "VISIBILITY", "可见度"); }
    if idx == 1 { return kui::tr(ui, "SHARE OF VOICE", "声量占比"); }
    kui::tr(ui, "POSITIVE SENTIMENT", "正面情感度")
}

fn zoom_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "World", "全球"); }
    if idx == 1 { return kui::tr(ui, "Americas", "美洲"); }
    if idx == 2 { return kui::tr(ui, "Europe", "欧洲"); }
    kui::tr(ui, "Asia", "亚洲")
}

fn zoom_view_box(idx: i64) -> f32[4] {
    if idx == 1 { return [130.0, 15.0, 313.0, 431.0]; }
    if idx == 2 { return [435.0, 17.0, 182.0, 104.0]; }
    if idx == 3 { return [634.0, 54.0, 286.0, 237.0]; }
    [0.0, 0.0, 1000.0, 440.0]
}

fn country_continent_zoom(cx: f32, cy: f32) -> i64 {
    if cx < 440.0 { return 1; }
    if cx < 620.0 && cy < 140.0 { return 2; }
    if cx > 630.0 { return 3; }
    0
}

fn popcount_bits(mask: i64, bits: i64) -> i64 {
    var c: i64 = 0;
    for i in 0..bits {
        if ((mask >> i) & 1) != 0 { c += 1; }
    }
    c
}

fn format_pct(v: f32) -> u8[..16] {
    var out: u8[..16] = [];
    let clamped = if v < 0.0 { 0.0 } else { v };
    let tenths = (clamped * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let dec = tenths % 10;
    let s = str(whole, ".", dec, "%");
    let n = min(s.len, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn format_delta_pct(v: f32) -> u8[..16] {
    var out: u8[..16] = [];
    let av = if v < 0.0 { -v } else { v };
    if av < 0.05 {
        out.append("0.0%");
        return out;
    }
    let tenths = (av * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let dec = tenths % 10;
    let s = if v > 0.0 { str("+", whole, ".", dec, "%") } else { str("−", whole, ".", dec, "%") };
    let n = min(s.len, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn row_metric(r: BrandRegionRow, measure: i64) -> f32 {
    if measure == 0 { return r.visibility; }
    if measure == 1 { return r.sov; }
    r.sentiment
}

fn row_delta(r: BrandRegionRow, measure: i64) -> f32 {
    if measure == 0 { return r.change.visibility; }
    if measure == 1 { return r.change.sov; }
    r.change.sentiment
}

fn default_regions() -> BrandRegionRow[16] {
    [
        BrandRegionRow {
            id: "840", name: "United States", flag: "us",
            visibility: 52.1, sov: 44.9, sentiment: 72.3,
            change: BrandRegionDeltas { visibility: 14.5, sov: 6.2, sentiment: 3.1 },
            cx: 256.0, cy: 102.0,
            poly: "M210.9,71.5L248,71.5L277.5,70.3L285,73.7L295.6,76.9L298.1,79.1L300.2,82.7L294,93.5L305.6,90.6L311.8,88.2L326.5,83.8L335,76.2L337.3,84.4L325,92.3L324.4,95.1L320,96.3L314.9,98.5L309.8,103.4L307.6,106.8L306.1,106.9L299.6,118.4L287.9,127L284.9,141.1L280.7,151.3L279.7,139.3L273,133.6L263.1,134.5L258.4,137.1L245.4,138.6L238.3,148.9L232.7,140.8L223.9,136.7L220.3,128L199.6,125.3L192.1,121.1L188.4,116.2L188.8,100.7L198.3,85L208,74.4Z",
        },
        BrandRegionRow {
            id: "032", name: "Argentina", flag: "ar",
            visibility: 35.5, sov: 28.4, sentiment: 66.0,
            change: BrandRegionDeltas { visibility: 15.1, sov: 4.8, sentiment: -1.2 },
            cx: 334.0, cy: 372.0,
            poly: "M347.6,358.1L347.9,368.8L352.6,378.1L350.2,387.3L343.8,392.1L338.4,394.2L342.1,398.3L340.9,406.1L337.6,411.8L341.5,419.1L341.7,428.2L334.9,428.9L329.3,424.1L327.8,416.2L326.9,407L323.6,402.6L319.9,390.9L318,380.4L318,368.8L314.1,355.1L315.7,344.9L317.6,332.2L324.6,331.5L334.8,335.4L344.6,341.7L350.9,348.1L355.7,343.6L350.2,353.3Z",
        },
        BrandRegionRow {
            id: "484", name: "Mexico", flag: "mx",
            visibility: 64.1, sov: 51.2, sentiment: 70.4,
            change: BrandRegionDeltas { visibility: 11.0, sov: 7.9, sentiment: 2.4 },
            cx: 224.0, cy: 158.0,
            poly: "M193.6,125.2L199.6,125.3L213.1,129.4L220.3,128L222.7,131.9L223.9,136.7L230.5,134.9L232.7,140.8L233.7,147.1L238.3,148.9L233.7,159.5L233.4,165.1L234.8,172.8L239.1,177.2L246.1,175.1L251,170.8L254.6,165.6L261.8,164.6L260,169.4L258.6,173.8L256.2,175.8L253.9,177.7L250.9,178.4L246.7,180.5L248.6,183.4L245.1,184.9L243.2,189.5L239.2,185.4L233,186.1L227.8,184.8L220.7,180.8L216.7,177.8L210.8,172.8L210.7,168.3L211.9,165.1L211.1,160.1L207.2,151.4L206.2,146.8L204.3,141.7L201.5,137.8L201.4,131.4L199.8,128.8L197.4,130.9L198,137.5L198.3,139.8L199,142.9L200,149.4L200.1,154.6L202.5,158L200.2,159.9L197.6,153.9L197.6,148.4L194.9,146.1L192.3,142.2L195.1,140.8L193.5,135.7L193.3,128.4Z",
        },
        BrandRegionRow {
            id: "156", name: "China", flag: "cn",
            visibility: 19.5, sov: 12.3, sentiment: 58.1,
            change: BrandRegionDeltas { visibility: 10.0, sov: 2.1, sentiment: -3.4 },
            cx: 765.0, cy: 114.0,
            poly: "M698.3,92.3L698.4,76.6L706.1,70.6L720.2,82.9L737.5,91L759,93.7L772.7,88.9L775.6,84.4L786.7,78.5L775.2,75.4L777.2,66.8L777.3,58.5L795.4,66.3L816,74L819.2,82.8L819.9,90.2L814.4,96.3L806.3,102L800,102.4L805.5,109.4L809.7,112.9L820.2,128.2L824.7,140.4L815.8,160.1L803.2,165.1L795.6,164.6L784.6,159.9L777.4,165.9L771,159.5L765,145.7L757.1,138.3L745.2,142L736.9,140.9L722.8,136.5L707,128.8L700.5,115L689.7,105.3L687.2,98.7L698.3,93Z",
        },
        BrandRegionRow {
            id: "356", name: "India", flag: "in",
            visibility: 18.3, sov: 14.7, sentiment: 69.2,
            change: BrandRegionDeltas { visibility: 10.1, sov: 3.6, sentiment: 4.0 },
            cx: 716.0, cy: 161.0,
            poly: "M759.7,140.3L755.6,146.3L753.1,155.4L750.3,157L749.3,155.2L741.9,148.5L738.8,152.5L743.2,162.7L737.7,169.7L728,183.1L724,193.3L721.8,209.4L715.6,211.9L708.2,192.7L699.9,168.7L690,161.3L691.3,151.2L691.8,141.5L697.1,126.2L696.2,118.4L706.7,123.7L714.6,133.5L723.1,143.5L736.7,146.9L737.9,143.7L747,145.4L751.2,136.7Z",
        },
        BrandRegionRow {
            id: "724", name: "Spain", flag: "es",
            visibility: 17.2, sov: 15.1, sentiment: 63.8,
            change: BrandRegionDeltas { visibility: 10.3, sov: -1.4, sentiment: 1.1 },
            cx: 491.0, cy: 99.0,
            poly: "M481,109.6L481.8,107.2L481.3,105.3L481.1,101.1L482.4,99.3L482.9,96.3L483.5,93.8L481.6,94.1L479.6,92.5L477.6,93.8L476.9,90.1L483.4,88.3L489.3,88.9L495.3,88.8L500.8,91.5L504.5,92.3L507.5,93.7L502,96.6L500.3,99.5L500.3,104.1L498.3,107.8L494.5,111L488.8,111L486.2,113.5L484,112.1Z",
        },
        BrandRegionRow {
            id: "276", name: "Germany", flag: "de",
            visibility: 15.5, sov: 18.6, sentiment: 61.5,
            change: BrandRegionDeltas { visibility: 11.4, sov: 2.7, sentiment: -0.6 },
            cx: 524.0, cy: 65.0,
            poly: "M531.9,57.6L532,59.8L533.7,62.4L534.7,65.2L533.1,65.2L531,66.3L528.5,67.7L529.3,69.9L532,71.9L530.5,73.6L530.8,76.1L528.9,75.4L525.1,75.8L523.6,75.8L520.2,75L517.8,75.7L519.1,71.4L514.5,70.1L514.1,68.1L513.8,63.1L515.7,62L515.7,58.4L518,57.6L519.9,56.9L519.1,54.2L522.2,54.2L524.6,55.9L526.9,56.4L530.8,56.7Z",
        },
        BrandRegionRow {
            id: "144", name: "Sri Lanka", flag: "lk",
            visibility: 12.1, sov: 8.2, sentiment: 64.9,
            change: BrandRegionDeltas { visibility: 10.0, sov: 1.9, sentiment: 2.2 },
            cx: 727.0, cy: 216.0,
            poly: "M730.6,217.1L730.4,221.1L729.3,222.1L726.9,223L725.3,220L724.5,214.5L725.3,208.4L727.4,210.5L728.9,213.2Z",
        },
        BrandRegionRow {
            id: "764", name: "Thailand", flag: "th",
            visibility: 12.1, sov: 9.4, sentiment: 67.3,
            change: BrandRegionDeltas { visibility: 12.0, sov: 2.4, sentiment: 1.8 },
            cx: 780.0, cy: 192.0,
            poly: "M793.4,191.6L787.3,191.8L787.3,199.5L782.1,197.8L779.7,194.9L779.2,204.5L779.1,210.6L782.4,214.2L785,219.6L788.3,222L785.7,224.1L782.9,220.5L781.2,219.7L778.9,215.6L777.1,216.1L776.5,211.6L777.9,204.1L777.5,197.1L776.6,193.3L773.3,188.4L774.7,184.5L770.8,179.3L769.9,175.4L772.2,171.2L774.9,168.8L776.9,172.1L779,176.2L782.2,177.3L784.8,177.8L787.2,176.8L790.8,183.5L794.1,189.9Z",
        },
        BrandRegionRow {
            id: "076", name: "Brazil", flag: "br",
            visibility: 11.8, sov: 10.6, sentiment: 62.7,
            change: BrandRegionDeltas { visibility: 10.2, sov: 3.3, sentiment: -2.1 },
            cx: 356.0, cy: 292.0,
            poly: "M361.2,370.5L352.4,360.5L356.1,346.4L352.7,335.9L347.8,329.9L341,321.1L338.1,309.6L331.4,300.2L323.2,293.7L312.7,283.5L303.4,288L294.1,281.8L293.7,271L299.9,262L301.8,243.7L307.9,239.3L314.5,242.7L320.5,236.6L319.4,230.4L328.4,225.9L330.8,232L334.6,240.2L341.5,238.8L345.7,236.9L351.3,236.2L358.6,239.1L364.6,248L382.7,256.9L400.5,266.6L394.5,292L391.4,313.3L385.7,332.1L369.3,342.7L366.4,360.8Z",
        },
        BrandRegionRow {
            id: "756", name: "Switzerland", flag: "ch",
            visibility: 11.7, sov: 13.2, sentiment: 71.6,
            change: BrandRegionDeltas { visibility: 11.4, sov: 1.2, sentiment: 0.9 },
            cx: 519.0, cy: 78.0,
            poly: "M522.8,76L523,76.5L522.6,77.3L523.8,77.8L525,77.9L524.9,79.2L523.8,79.7L522,79.3L521.6,80.6L520.4,80.7L520,80.2L518.7,81.2L517.5,81.4L516.5,80.7L515.6,79.3L514.5,79.8L514.5,78.4L516.1,76.7L516,75.9L517.1,76.2L517.8,75.7L519.8,75.7L520.2,75Z",
        },
        BrandRegionRow {
            id: "826", name: "United Kingdom", flag: "gb",
            visibility: 11.5, sov: 16.8, sentiment: 65.4,
            change: BrandRegionDeltas { visibility: 10.9, sov: -2.6, sentiment: 1.5 },
            cx: 494.0, cy: 58.0,
            poly: "M493,58.6L493.3,57L491.9,55.2L488.6,54L488.8,52L487.5,50.6L487.4,46.5L490.9,44.6L491.1,47.2L495.7,46.9L493.1,51.5L495.5,51.9L499,55.6L501.1,60L503.6,62.3L503.3,64.7L498.2,66.2L493.1,66.4L489.4,67.5L486.5,68L492.1,64.3L488.5,63.8L490.3,61.8L489.6,58.4Z",
        },
        BrandRegionRow {
            id: "250", name: "France", flag: "fr",
            visibility: 9.8, sov: 11.4, sentiment: 59.9,
            change: BrandRegionDeltas { visibility: 6.1, sov: 1.7, sentiment: -1.8 },
            cx: 506.0, cy: 79.0,
            poly: "M514.5,70.1L519.1,71.4L517.8,75.7L516,75.9L514.5,78.4L515.6,79.3L516.4,81.6L516.4,83.7L518.4,86.6L516,89.8L507.6,89.9L504.5,92.3L500.8,91.5L495.3,88.8L497.1,80.6L492.9,75.8L489.2,72.4L496.2,72.6L497.7,70.5L503.8,65.7L506.2,66.1L508.4,67.4L511.2,68.5L513.8,70.2Z",
        },
        BrandRegionRow {
            id: "392", name: "Japan", flag: "jp",
            visibility: 8.6, sov: 7.9, sentiment: 68.8,
            change: BrandRegionDeltas { visibility: 4.4, sov: 0.8, sentiment: 2.9 },
            cx: 851.0, cy: 109.0,
            poly: "M857.8,102.6L859.8,109.5L861.9,113.9L859.6,117.9L853.6,122L849.7,118.1L843.3,120.5L844.3,123.1L844.4,130.5L841.6,126L837.3,122.6L839.4,119.4L841.7,115.3L849.4,114.9L851.3,110.5L853.6,105.9L849.7,98.1L851.6,95.4Z",
        },
        BrandRegionRow {
            id: "124", name: "Canada", flag: "ca",
            visibility: 8.1, sov: 9.7, sentiment: 73.1,
            change: BrandRegionDeltas { visibility: 3.9, sov: 1.1, sentiment: 0.4 },
            cx: 290.0, cy: 46.0,
            poly: "M210.9,71.5L207.5,54.7L203.7,43.7L237.6,19.8L261.4,18.1L273.5,22.6L294.5,21.3L312.8,22.2L321.9,19L338.1,18.8L327.6,26.6L298.4,40.6L310.4,53.3L320.9,55.1L339.1,34.6L352.5,43.9L367,53.6L360.1,67.8L337.5,73.6L354.7,79.8L337.3,83.4L327.1,83L305.8,88.7L294.2,93.1L297.9,79.8L290.8,73.6L276.7,70.3L217.5,71.5Z",
        },
        BrandRegionRow {
            id: "036", name: "Australia", flag: "au",
            visibility: 7.4, sov: 8.8, sentiment: 70.2,
            change: BrandRegionDeltas { visibility: -1.3, sov: 0.6, sentiment: 1.2 },
            cx: 862.0, cy: 341.0,
            poly: "M830.5,365.1L819,371L809,373.1L801.2,374.9L801.6,368.8L804.4,357.5L805.5,347.9L806.9,342.8L807.2,337.3L812.1,327.7L820.1,323.8L827,321.4L835.6,316.4L841.9,311.1L845.9,304.7L851.7,300.2L857.5,302.1L864.2,296.5L871.3,291.8L874.2,290.5L881.7,291.5L879.9,296.3L879.1,304.7L885.5,310.3L892.1,307.8L895.2,297.7L898.5,288.8L901,291L901.1,300.9L903.9,307.4L903.6,317.4L908.8,325.9L910.2,333.9L911.4,345.4L904.6,358.6L893.4,370.7L882.8,381.9L871.8,387L866.8,385.2L857.1,385L855.6,376.9L855.3,373.8L853.9,371.7L850.2,367.4L840.4,363Z",
        },
    ]
}

fn render_country_flag(ui: kui_ui::Ui&, code: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let w: f32 = 16.0;
    let h: f32 = 11.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if code == "us" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        for si in 0..7 {
            pb.reset();
            pb.add_rect(0.0, si * 1.62, w, 0.85);
            pb.fill_into(dl, kui_ui::rgb(0xb22234));
        }
        pb.reset(); pb.add_rect(0.0, 0.0, 7.2, 5.9); pb.fill_into(dl, kui_ui::rgb(0x3c3b6e));
    } else if code == "ar" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x74acdf));
        pb.reset(); pb.add_rect(0.0, 3.66, w, 3.68); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_circle(8.0, 5.5, 1.15, 12); pb.fill_into(dl, kui_ui::rgb(0xf6b40e));
    } else if code == "mx" {
        pb.add_rect(0.0, 0.0, 5.34, h); pb.fill_into(dl, kui_ui::rgb(0x006847));
        pb.reset(); pb.add_rect(5.34, 0.0, 5.33, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(10.67, 0.0, 5.33, h); pb.fill_into(dl, kui_ui::rgb(0xce1126));
        pb.reset(); pb.add_circle(8.0, 5.5, 1.05, 10); pb.fill_into(dl, kui_ui::rgb(0x8c6b3a));
    } else if code == "cn" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xde2910));
        pb.reset(); pb.add_circle(3.4, 3.6, 1.4, 10); pb.fill_into(dl, kui_ui::rgb(0xffde00));
    } else if code == "in" {
        pb.add_rect(0.0, 0.0, w, 3.67); pb.fill_into(dl, kui_ui::rgb(0xff9933));
        pb.reset(); pb.add_rect(0.0, 3.67, w, 3.67); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(0.0, 7.34, w, 3.66); pb.fill_into(dl, kui_ui::rgb(0x138808));
        pb.reset(); pb.add_circle(8.0, 5.5, 1.1, 12); pb.stroke_into(dl, 0.65, kui_ui::rgb(0x000080), true);
    } else if code == "es" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xaa151b));
        pb.reset(); pb.add_rect(0.0, 2.75, w, 5.5); pb.fill_into(dl, kui_ui::rgb(0xf1bf00));
    } else if code == "de" {
        pb.add_rect(0.0, 0.0, w, 3.67); pb.fill_into(dl, kui_ui::rgb(0x1f1f1f));
        pb.reset(); pb.add_rect(0.0, 3.67, w, 3.67); pb.fill_into(dl, kui_ui::rgb(0xdd0000));
        pb.reset(); pb.add_rect(0.0, 7.34, w, 3.66); pb.fill_into(dl, kui_ui::rgb(0xffce00));
    } else if code == "lk" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffbe29));
        pb.reset(); pb.add_rect(0.8, 0.8, 2.1, 9.4); pb.fill_into(dl, kui_ui::rgb(0x00534e));
        pb.reset(); pb.add_rect(2.9, 0.8, 2.1, 9.4); pb.fill_into(dl, kui_ui::rgb(0xeb7400));
        pb.reset(); pb.add_rect(5.6, 0.8, 9.6, 9.4); pb.fill_into(dl, kui_ui::rgb(0x8d153a));
    } else if code == "th" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xa51931));
        pb.reset(); pb.add_rect(0.0, 1.83, w, 7.34); pb.fill_into(dl, kui_ui::rgb(0xf4f5f8));
        pb.reset(); pb.add_rect(0.0, 3.67, w, 3.66); pb.fill_into(dl, kui_ui::rgb(0x2d2a4a));
    } else if code == "br" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x009c3b));
        pb.reset();
        pb.move_to(kui_ui::point(8.0, 1.4)); pb.line_to(kui_ui::point(14.4, 5.5));
        pb.line_to(kui_ui::point(8.0, 9.6)); pb.line_to(kui_ui::point(1.6, 5.5));
        pb.close(); pb.fill_into(dl, kui_ui::rgb(0xffdf00));
        pb.reset(); pb.add_circle(8.0, 5.5, 2.1, 14); pb.fill_into(dl, kui_ui::rgb(0x002776));
    } else if code == "ch" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xd52b1e));
        pb.reset(); pb.add_rect(7.0, 2.3, 2.0, 6.4); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(4.8, 4.5, 6.4, 2.0); pb.fill_into(dl, kui_ui::rgb(0xffffff));
    } else if code == "gb" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x012169));
        pb.reset(); pb.move_to(kui_ui::point(0.0, 0.0)); pb.line_to(kui_ui::point(w, h)); pb.stroke_into(dl, 2.1, kui_ui::rgb(0xffffff), false);
        pb.reset(); pb.move_to(kui_ui::point(w, 0.0)); pb.line_to(kui_ui::point(0.0, h)); pb.stroke_into(dl, 2.1, kui_ui::rgb(0xffffff), false);
        pb.reset(); pb.move_to(kui_ui::point(0.0, 0.0)); pb.line_to(kui_ui::point(w, h)); pb.stroke_into(dl, 0.9, kui_ui::rgb(0xc8102e), false);
        pb.reset(); pb.move_to(kui_ui::point(w, 0.0)); pb.line_to(kui_ui::point(0.0, h)); pb.stroke_into(dl, 0.9, kui_ui::rgb(0xc8102e), false);
        pb.reset(); pb.add_rect(6.5, 0.0, 3.0, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(0.0, 4.0, w, 3.0); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(7.1, 0.0, 1.8, h); pb.fill_into(dl, kui_ui::rgb(0xc8102e));
        pb.reset(); pb.add_rect(0.0, 4.6, w, 1.8); pb.fill_into(dl, kui_ui::rgb(0xc8102e));
    } else if code == "fr" {
        pb.add_rect(0.0, 0.0, 5.34, h); pb.fill_into(dl, kui_ui::rgb(0x002395));
        pb.reset(); pb.add_rect(5.34, 0.0, 5.33, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(10.67, 0.0, 5.33, h); pb.fill_into(dl, kui_ui::rgb(0xed2939));
    } else if code == "jp" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_circle(8.0, 5.5, 2.8, 16); pb.fill_into(dl, kui_ui::rgb(0xbc002d));
    } else if code == "ca" {
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(0.0, 0.0, 4.0, h); pb.fill_into(dl, kui_ui::rgb(0xd80621));
        pb.reset(); pb.add_rect(12.0, 0.0, 4.0, h); pb.fill_into(dl, kui_ui::rgb(0xd80621));
        pb.reset();
        pb.move_to(kui_ui::point(8.0, 2.4)); pb.line_to(kui_ui::point(9.8, 6.2));
        pb.line_to(kui_ui::point(8.0, 8.6)); pb.line_to(kui_ui::point(6.2, 6.2));
        pb.close(); pb.fill_into(dl, kui_ui::rgb(0xd80621));
    } else {
        // au
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x012169));
        pb.reset(); pb.add_rect(3.0, 0.0, 1.4, 5.5); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(0.0, 2.1, 7.4, 1.4); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_rect(3.3, 0.0, 0.8, 5.5); pb.fill_into(dl, kui_ui::rgb(0xc8102e));
        pb.reset(); pb.add_rect(0.0, 2.4, 7.4, 0.8); pb.fill_into(dl, kui_ui::rgb(0xc8102e));
        pb.reset(); pb.add_circle(12.2, 2.8, 0.65, 8); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_circle(13.8, 5.4, 0.65, 8); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_circle(10.8, 6.4, 0.65, 8); pb.fill_into(dl, kui_ui::rgb(0xffffff));
        pb.reset(); pb.add_circle(12.4, 8.8, 0.65, 8); pb.fill_into(dl, kui_ui::rgb(0xffffff));
    }

    let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };
    kui_ui::div(ui)
        .w(w).h(h).flex_none().rounded(2.5).overflow_hidden().border_1().border_color(bdr)
        .child(kui_ui::canvas_el(ui, w, h, dl.vertices))
}

fn render_world_map(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    rows: const BrandRegionRow[:],
    measure: i64,
    max_val: f32,
    shading: bool,
    vx: f32,
    vy: f32,
    vw: f32,
    vh: f32,
    mw: f32,
    mh: f32,
    active_idx: i64,
    br_blue: kgpui::Hsla,
) -> kui_ui::El {
    let scale = min(mw / max(1.0, vw), mh / max(1.0, vh));
    let drawn_w = vw * scale;
    let drawn_h = vh * scale;
    let ox = (mw - drawn_w) * 0.5 - vx * scale;
    let oy = (mh - drawn_h) * 0.5 - vy * scale;

    let card_bg = if p.dark { kui_ui::rgb(0x1b1b1e) } else { kui_ui::rgb(0xffffff) };
    let land_base = if p.dark {
        kui::pro_mix_color(card_bg, kui_ui::rgb(0xffffff), 0.085)
    } else {
        kui::pro_mix_color(card_bg, kui_ui::rgb(0x000000), 0.07)
    };
    let has_active = active_idx >= 0 && active_idx < rows.len;
    let bg_fill = if has_active {
        kui::pro_mix_color(card_bg, land_base, 0.55)
    } else {
        land_base
    };
    let base_stroke = kui_ui::clampf(0.55 * (vw / 680.0) * scale, 0.45, 1.15);
    let active_stroke = kui_ui::clampf(1.25 * (vw / 680.0) * scale, 1.0, 2.0);

    var dl = kui_ui::DrawList { .. };

    // Unmeasured background continents & major countries (exact upstream WORLD_COUNTRIES coordinates)
    let bg_polys: const u8[:][15] = [
        // Greenland (304)
        "M419.8,0.8L440.1,0L454.4,1L457.1,1.5L464.4,1.7L471.7,2.6L466.8,3.9L464.1,7L462.3,9.5L461.5,12.2L458.1,14.4L458.1,15.7L451.7,15.8L457.1,18.2L437.7,22.2L425.7,26.8L416.8,30.9L409.6,38.2L398,38.7L393.6,30.5L393.2,24.1L402.2,18.6L394.5,19.2L401.9,17.4L394.6,15.4L395.1,10.2L385.6,8L372.1,6.9L369.9,5.5L385.7,3.5L392.3,1.9L406.9,1.1L419.7,1.3Z",
        // Russia (643)
        "M864.7,28.9L863.6,38.5L860.8,51L843.1,49.3L829.4,37.3L806.8,55.2L831.7,83.4L820.5,86.6L803.5,70.2L777.4,62.7L756.9,70.6L726.5,65.5L703,69L668.6,58.2L640.5,59.8L620.5,63.5L617.9,79.4L613.3,93.1L590.5,82.5L593.9,69.7L575,61.9L570.7,56.5L559.2,44.1L557.7,24.6L580,26.1L580.6,30L589.8,23.3L614.3,20.6L629.3,18.6L643.9,21.6L642,17.2L650.7,13.7L674.9,8.4L704.5,8L719.8,12L753.4,15.8L805.6,17.6L838,18.7Z",
        // Sweden (752)
        "M523.8,43.8L524.6,42.3L526.2,40.6L526.6,37.6L525.1,36.4L524.7,33.2L525.7,31L527.8,31.1L530.2,26.3L532.9,22.4L535.1,21.3L540,20.2L546.2,22.6L547.9,26.7L543,28.8L540.7,32.1L537,34.1L536,37.5L540,40.7L538.5,43.6L536.1,48.6L535.2,51.1L531.4,53L528.9,53.1L525.8,47.5Z",
        // Finland (246)
        "M555.5,20.3L559,23L557.7,24.6L560.7,27.1L562.2,30.7L565.3,33.8L563.3,36.5L559.6,39.6L552.2,40.7L548.8,41.3L545.1,39.1L543.7,34.5L546,31.6L551.4,28.6L547,25.8L546.2,22.6L542.8,21.2L546,20.6L553.2,18.1Z",
        // Poland (616)
        "M553,57.2L554.3,60.6L554.2,63.9L555.8,66.4L552.8,70.1L549,70.5L545.3,69.8L543,68.5L539.2,67.1L534.7,65.2L533.7,62.4L531.9,57.6L536.8,55.5L541.8,55L547,56.1L552.4,56.3Z",
        // Ukraine (804)
        "M572.9,62.3L577.3,61.7L581,64.9L585.4,67.8L593.9,69.7L594.5,73.8L591.3,77.3L585.9,78.7L584.5,81.5L576.3,79.6L571.7,82.9L568.3,82.3L569.6,79.9L569.2,75L565.1,73.1L559.1,75.3L552.2,73.2L554.6,67.6L554.2,63.9L560.6,63.1L566.8,63.8L570.6,64.6Z",
        // Italy (380)
        "M525,77.9L529.6,78.3L533,80.6L530.1,84.2L534.6,90.9L539.5,93.5L546.3,99.4L541.3,100.6L543.1,103.6L540.9,106.6L538.7,99.8L533.9,96L525.9,90.4L523.7,86.9L518.2,87.9L517.2,82.8L516.5,80.7L520.4,80.7L524.9,79.2Z",
        // Turkey (792)
        "M614.3,109.4L609,108.6L603.8,109.6L597.6,110.3L593.5,113.2L587.3,112.6L581.1,111.1L576.2,112.8L570.7,111.1L566.8,105.9L568.3,98.5L572.8,95.9L580.3,94.2L587.1,93.3L595.6,96.8L603.2,94.9L608.6,96.3L612.6,100.9L612.6,105.6Z",
        // Algeria (012)
        "M476.7,143.4L476.9,138.2L486.1,134.1L490.4,128.4L496.6,126.2L495.5,120.4L496.9,114.3L503.8,111.3L513.6,110.9L519.8,110.3L521.6,115.1L519.8,122.4L523.7,126.7L526.2,137.8L525.8,144.3L526.7,150.7L529.2,153.6L523.5,164.5L508.7,173.8L505.7,169.8L486.7,152.1Z",
        // Egypt (818)
        "M600.7,162.9L579.3,162.9L567.4,149.5L565.4,134L565.3,130.3L569.6,128.6L575,130.5L578.2,130L581.4,128.7L584.3,130.8L586.9,130.5L590.2,129.8L592.7,135.9L591.8,140L590.7,142.5L588.4,139.7L585.7,135L589.2,142.3L593,149.8L596.9,155.9L596.7,158.9Z",
        // Central & Southern Africa silhouette
        "M462,162L526,158L588,164L626,198L604,268L578,334L546,356L520,284L496,232L454,196Z",
        // Saudi Arabia (682)
        "M592.8,136.4L597.3,134.6L600.4,132.3L602.7,126.5L618.8,137L627.2,139.4L632,143.2L635.1,147.4L636.4,150.8L638.4,153.6L640,155.6L650.5,160.4L643.4,174L631.5,181L628.4,180.6L622,179.9L619.5,181.1L618.3,182.3L615.5,178.3L610.6,169.7L606.6,163L603.1,155.4L600.5,151.7L597.4,146.3L592.5,141Z",
        // Iran (364)
        "M628.6,134.4L625.7,128.1L620.3,123.6L617.9,120.3L618.6,114.4L614.3,109.4L611.1,101.8L616.7,104.1L621.9,102.3L627.8,108.7L633.7,110.9L642.7,106.8L650.9,108.5L657.5,114.5L658,123.7L663,131.5L664.5,138.7L670,145.7L666.2,151.7L657.8,149.8L651.4,144.3L643.6,145.5L635.4,138.3Z",
        // Chile (152)
        "M307.4,312.2L311.2,322.6L317.6,332.2L315.7,344.9L314.1,355.1L318,368.8L318,380.4L319.9,390.9L323.6,402.6L326.9,407L327.8,416.2L329.3,424.1L334.9,428.9L340.1,430.4L335.6,433.3L326.4,426.1L322.7,413.7L321.6,406L317.4,402.1L313.6,385.9L313.3,371L309.7,353.3L308.2,326.3Z",
        // New Zealand (554)
        "M943.6,391.8L938,395.8L934.6,395.8L939.1,391.3L943.7,385L946.4,375.6L948.2,372.9L949.6,375.7L948,383.4L954.2,383.9L948.8,388.8ZM915.8,403.1L925.6,397.4L932.2,393.2L932.2,397.4L923.8,402.5L915.6,407.4L905.9,412.8L900.8,411.5L904.9,408Z",
    ];
    for bp in bg_polys {
        var pb = kui_ui::PathBuilder { .. };
        kui_ui::parse_svg_path_d(pb, bp, ox, oy, scale, scale);
        pb.fill_into(dl, bg_fill);
        pb.stroke_into(dl, base_stroke, card_bg, true);
    }

    // Measured 16 countries (non-active first, then active overlay on top)
    let safe_max = max(1.0, max_val);
    for i in 0..rows.len {
        if i == active_idx { continue; }
        let r = rows[i];
        let v = max(0.0, row_metric(r, measure));
        let alpha = if shading { 0.18 + (v / safe_max) * 0.62 } else { 0.36 };
        let raw_fill = kui::pro_mix_color(card_bg, br_blue, alpha);
        let final_fill = if has_active { kui::pro_mix_color(card_bg, raw_fill, 0.55) } else { raw_fill };
        var pb = kui_ui::PathBuilder { .. };
        kui_ui::parse_svg_path_d(pb, r.poly, ox, oy, scale, scale);
        pb.fill_into(dl, final_fill);
        pb.stroke_into(dl, base_stroke, card_bg, true);
    }

    if has_active {
        let ar = rows[active_idx];
        let act_fill = kui::pro_mix_color(card_bg, br_blue, 0.90);
        var pb = kui_ui::PathBuilder { .. };
        kui_ui::parse_svg_path_d(pb, ar.poly, ox, oy, scale, scale);
        pb.fill_into(dl, act_fill);
        pb.stroke_into(dl, active_stroke, br_blue, true);

        let bx = ox + ar.cx * scale;
        let by = oy + ar.cy * scale;
        if bx >= 6.0 && bx <= mw - 6.0 && by >= 6.0 && by <= mh - 6.0 {
            var halo = kui_ui::PathBuilder { .. };
            halo.add_circle(bx, by, 7.5, 16);
            halo.fill_into(dl, br_blue.with_alpha(0.24));
            var pin = kui_ui::PathBuilder { .. };
            pin.add_circle(bx, by, 3.2, 14);
            pin.fill_into(dl, br_blue);
        }
    }

    kui_ui::canvas_el(ui, mw, mh, dl.vertices)
}

fn render_filter_trigger(
    ui: kui_ui::Ui&,
    base: u64,
    slot: i64,
    label: const u8[:],
    icon_svg: const u8[:],
    count: i64,
    is_open: bool,
    br_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let tid = kui_ui::eid_index(base, slot);
    let clicked = ui.was_clicked(tid);
    let active = is_open || count > 0;
    let bdr = if active { p.line_strong } else { p.line };
    var btn = kui_ui::div(ui)
        .id_u64(tid).role(kgpui::Role.Button).aria_label(label).tab_index(0)
        .h(28.0).px_pad(10.0).flex_none().rounded(6.0).bg(p.card).hover_bg(p.hover)
        .border_1().border_color(bdr).cursor_pointer().focus_ring(p.focus)
        .flex_row().items_center().gap(6.0)
        .child(kui::pro_svg(ui, icon_svg, 14.0, 24.0, p.muted))
        .child(kui_ui::text_el(ui, label).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
    if count > 0 {
        btn = btn.child(
            kui_ui::div(ui).min_w(16.0).h(16.0).px_pad(4.0).rounded(4.0).bg(br_blue.with_alpha(0.12))
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, str(count)).text_size(11.0).font_medium().text_color(br_blue))
        );
    }
    btn = btn.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));
    return btn, clicked;
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let rm = kui::disabled_motion();
    let now_s = kui_ui::now_secs() as f32;

    let br_blue = if p.dark { kui_ui::rgb(0x4d8dff) } else { kui_ui::rgb(0x0060e2) };
    let up_color = if p.dark { kui_ui::rgb(0x3dd68c) } else { kui_ui::rgb(0x12a150) };
    let down_color = if p.dark { kui_ui::rgb(0xff6369) } else { kui_ui::rgb(0xe5484d) };
    let thumb_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };

    let content_w = max(420.0, ui.viewport_w - (if st.sidebar_open { 236.0 } else { 52.0 }));
    let stack_layout = content_w < 560.0;
    let compact_split = content_w < 820.0;
    let mobile = content_w < 500.0;

    // Close popover scrim click check
    let scrim_id = kui_ui::eid_index(base, 400);
    if st.open_popover != 0 && ui.was_clicked(scrim_id) {
        st.open_popover = 0;
    }

    // Popover option clicks (handle BEFORE computing filtered/sorted data!)
    if st.open_popover == 1 {
        for ai in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(base, 410 + ai)) {
                st.open_popover = 0;
                st.toast_kind = 3 + ai; // 3=csv, 4=link, 5=report
                st.toast_ts = now_s;
            }
        }
    } else if st.open_popover == 2 {
        for oi in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(base, 420 + oi)) {
                st.tags_mask = st.tags_mask ^ (1 << oi);
            }
        }
        if ui.was_clicked(kui_ui::eid_index(base, 429)) {
            st.tags_mask = 0;
            st.open_popover = 0;
        }
    } else if st.open_popover == 3 {
        for oi in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(base, 430 + oi)) {
                st.topics_mask = st.topics_mask ^ (1 << oi);
            }
        }
        if ui.was_clicked(kui_ui::eid_index(base, 439)) {
            st.topics_mask = 0;
            st.open_popover = 0;
        }
    } else if st.open_popover == 4 {
        for oi in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(base, 440 + oi)) {
                st.platforms_mask = st.platforms_mask ^ (1 << oi);
            }
        }
        if ui.was_clicked(kui_ui::eid_index(base, 449)) {
            st.platforms_mask = 0;
            st.open_popover = 0;
        }
    } else if st.open_popover == 5 {
        for zi in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(base, 450 + zi)) {
                st.zoom = zi;
                st.open_popover = 0;
            }
        }
        if ui.was_clicked(kui_ui::eid_index(base, 455)) {
            st.shading = !st.shading;
            st.open_popover = 0;
        }
    }

    // Header tabs click handling
    for ti in 0..7 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + ti)) {
            st.active_tab = ti;
            if ti != 4 {
                st.toast_kind = 1;
                st.toast_tab = ti;
                st.toast_ts = now_s;
            }
        }
    }

    // Period & measure switches click handling
    for pi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 30 + pi)) {
            st.period = pi;
        }
    }
    for mi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 40 + mi)) {
            st.measure = mi;
        }
    }

    // Compute scaled 16 regions using exact upstream period & filter formula
    let raw_regions = default_regions();
    let tags_cnt = popcount_bits(st.tags_mask, 3);
    let topics_cnt = popcount_bits(st.topics_mask, 3);
    let platforms_cnt = popcount_bits(st.platforms_mask, 4);
    let total_filters = tags_cnt + topics_cnt + platforms_cnt;
    let factor = kui_ui::clampf(period_scale_factor(st.period) * (1.0 - 0.04 * total_filters), 0.25, 1.5);

    var scaled: BrandRegionRow[16] = raw_regions;
    var max_val: f32 = 1.0;
    for i in 0..16 {
        scaled[i].visibility = raw_regions[i].visibility * factor;
        scaled[i].sov = raw_regions[i].sov * factor;
        scaled[i].sentiment = min(100.0, raw_regions[i].sentiment * (0.5 + factor * 0.5));
        let mv = row_metric(scaled[i], st.measure);
        if mv > max_val { max_val = mv; }
    }

    // Sort indices descending by active measure
    var order: i64[16] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];
    for i in 1..16 {
        let key = order[i];
        let kv = row_metric(scaled[key], st.measure);
        var j = i - 1;
        while j >= 0 && row_metric(scaled[order[j]], st.measure) < kv {
            order[j + 1] = order[j];
            j -= 1;
        }
        order[j + 1] = key;
    }

    // Row hover & click inspection (hover highlights live; click toggles continent zoom & pins inspection)
    var hovered_base: i64 = -1;
    for ri in 0..16 {
        let bidx = order[ri];
        let rid = kui_ui::eid_index(base, 100 + bidx);
        if ui.is_hovered(rid) { hovered_base = bidx; }
        if ui.was_clicked(rid) {
            let target_z = country_continent_zoom(scaled[bidx].cx, scaled[bidx].cy);
            if st.selected_idx == bidx && st.zoom == target_z {
                st.zoom = 0;
                st.selected_idx = -1;
            } else {
                st.selected_idx = bidx;
                st.zoom = if st.zoom == target_z { 0 } else { target_z };
            }
        }
    }
    let active_idx = if hovered_base >= 0 { hovered_base } else { st.selected_idx };

    // Smoothly spring-interpolate world map viewBox
    let tvb = zoom_view_box(st.zoom);
    var vx = tvb[0];
    var vy = tvb[1];
    var vw = tvb[2];
    var vh = tvb[3];
    var anim = false;
    {
        let s1 .= ui.state_of(kui_ui::eid_index(base, 500));
        if !s1.initialized {
            s1.initialized = true;
            s1.primary_slide.reset(tvb[0]);
            s1.secondary_slide.reset(tvb[1]);
        } else {
            s1.primary_slide.duration(tvb[0], 0.34, rm);
            s1.secondary_slide.duration(tvb[1], 0.34, rm);
        }
        let v0, a0 = s1.primary_slide.value(rm);
        let v1, a1 = s1.secondary_slide.value(rm);
        vx = v0; vy = v1;
        if a0 || a1 { anim = true; }
    }
    {
        let s2 .= ui.state_of(kui_ui::eid_index(base, 501));
        if !s2.initialized {
            s2.initialized = true;
            s2.primary_slide.reset(tvb[2]);
            s2.secondary_slide.reset(tvb[3]);
        } else {
            s2.primary_slide.duration(tvb[2], 0.34, rm);
            s2.secondary_slide.duration(tvb[3], 0.34, rm);
        }
        let v2, a2 = s2.primary_slide.value(rm);
        let v3, a3 = s2.secondary_slide.value(rm);
        vw = max(10.0, v2); vh = max(10.0, v3);
        if a2 || a3 { anim = true; }
    }
    if anim { ui.request_animation_frame(); }

    // --- Header Block: "Brand" + 7 tabs + More + 5.6k answers ---
    var tabs_strip = kui_ui::div(ui)
        .flex_1().min_w(0.0).overflow_hidden().flex_row().items_center().gap(if compact_split { 4.0 } else { 10.0 });
    for ti in 0..7 {
        let sel = st.active_tab == ti;
        let lbl = tab_label(ui, ti);
        var tab_btn = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(base, 10 + ti)).role(kgpui::Role.Tab).tab_index(0).selected(sel)
            .relative().h(38.0).px_pad(if compact_split { 4.0 } else { 6.0 }).flex_none().cursor_pointer()
            .hover_bg(p.hover).rounded(6.0).flex_row().items_center()
            .child(
                kui_ui::text_el(ui, lbl)
                    .text_size(if compact_split { 12.0 } else { 13.0 })
                    .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if sel { p.strong } else { p.muted })
                    .whitespace_nowrap()
            );
        if sel {
            tab_btn = tab_btn.child(
                kui_ui::div(ui).absolute().left(2.0).right(2.0).bottom(0.0).h(2.0).rounded_full().bg(p.strong)
            );
        }
        tabs_strip = tabs_strip.child(tab_btn);
    }

    let more_el, more_clicked = kui::pro_icon_btn(ui, str(st.id_str, "-more-btn"), kui::ProIcon.MoreHorizontal, kui::tr(ui, "More", "更多操作"), 28.0, st.open_popover == 1);
    if more_clicked { st.open_popover = if st.open_popover == 1 { 0 } else { 1 }; }

    let answers_id = kui_ui::eid_index(base, 25);
    if ui.was_clicked(answers_id) {
        st.toast_kind = 2;
        st.toast_ts = now_s;
    }
    let answers_lbl = kui::tr(ui, "5.6k answers", "5.6k 条回答");
    let answers_btn = kui_ui::div(ui)
        .id_u64(answers_id).role(kgpui::Role.Button).aria_label(answers_lbl).tab_index(0)
        .h(28.0).px_pad(if compact_split { 8.0 } else { 10.0 }).flex_none().rounded(6.0)
        .bg(p.card).hover_bg(p.hover).border_1().border_color(p.line).cursor_pointer().focus_ring(p.focus)
        .flex_row().items_center().gap(5.0)
        .child(kui_ui::text_el(ui, answers_lbl).text_size(if compact_split { 12.0 } else { 13.0 }).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 13.0, p.muted));

    let header_block = kui_ui::div(ui)
        .w_full().flex_none().flex_col()
        .child(
            kui_ui::div(ui).mb(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Brand", "品牌洞察")).text_size(24.0).line_height(30.0).font_medium().text_color(p.strong))
        )
        .child(
            kui_ui::div(ui).w_full().border_b_1().border_color(p.line_strong)
                .flex_row().items_center().justify_between().gap(8.0)
                .child(tabs_strip)
                .child(
                    kui_ui::div(ui).pb(5.0).flex_none().flex_row().items_center().gap(6.0)
                        .child(more_el)
                        .child(answers_btn)
                )
        );

    // --- Toolbar Row: Period segmented control + Tags/Topics/Platforms filters ---
    var period_seg = kui_ui::div(ui)
        .flex_none().p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0);
    for pi in 0..4 {
        let active = st.period == pi;
        let lbl = period_label(ui, pi);
        var pill = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(base, 30 + pi)).role(kgpui::Role.RadioButton).tab_index(0).checked(active)
            .h(26.0).px_pad(10.0).flex_none().rounded(6.0).cursor_pointer()
            .bg(if active { thumb_bg } else { kgpui::transparent_black() })
            .flex_row().items_center()
            .child(
                kui_ui::text_el(ui, lbl).text_size(12.5)
                    .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if active { p.strong } else { p.muted }).whitespace_nowrap()
            );
        if active { pill = pill.border_1().border_color(p.line).shadow_sm(); }
        else { pill = pill.hover_bg(p.hover); }
        period_seg = period_seg.child(pill);
    }

    let tags_btn, tags_clicked = render_filter_trigger(ui, base, 50, kui::tr(ui, "Tags", "标签"), TAG_ICON_SVG, tags_cnt, st.open_popover == 2, br_blue, p);
    if tags_clicked { st.open_popover = if st.open_popover == 2 { 0 } else { 2 }; }
    let topics_btn, topics_clicked = render_filter_trigger(ui, base, 51, kui::tr(ui, "Topics", "主题"), HASH_ICON_SVG, topics_cnt, st.open_popover == 3, br_blue, p);
    if topics_clicked { st.open_popover = if st.open_popover == 3 { 0 } else { 3 }; }
    let plat_btn, plat_clicked = render_filter_trigger(ui, base, 52, kui::tr(ui, "Platforms", "平台"), LAYERS_ICON_SVG, platforms_cnt, st.open_popover == 4, br_blue, p);
    if plat_clicked { st.open_popover = if st.open_popover == 4 { 0 } else { 4 }; }

    let toolbar_row = kui_ui::div(ui)
        .w_full().flex_none().flex_row().items_center().justify_between().flex_wrap().gap(10.0)
        .child(period_seg)
        .child(
            kui_ui::div(ui).flex_row().items_center().flex_wrap().gap(8.0)
                .child(tags_btn)
                .child(topics_btn)
                .child(plat_btn)
        );

    // --- Left Column: Chart config trigger + Choropleth World Map + Inspection Card + Legend ---
    let cfg_id = kui_ui::eid_index(base, 55);
    if ui.was_clicked(cfg_id) {
        st.open_popover = if st.open_popover == 5 { 0 } else { 5 };
    }
    let cfg_open = st.open_popover == 5;
    let chart_cfg_btn = kui_ui::div(ui)
        .id_u64(cfg_id).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).px_pad(10.0).flex_none().rounded(6.0).bg(p.card).hover_bg(p.hover)
        .border_1().border_color(if cfg_open { p.line_strong } else { p.line }).cursor_pointer().focus_ring(p.focus)
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Chart config", "地图配置")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "·").text_size(12.5).text_color(p.faint))
        .child(kui_ui::text_el(ui, zoom_label(ui, st.zoom)).text_size(12.0).font_medium().text_color(br_blue).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let right_col_w: f32 = if compact_split { 276.0 } else { 336.0 };
    let pad_x: f32 = if mobile { 12.0 } else if compact_split { 16.0 } else { 24.0 };
    let card_h: f32 = kui_ui::clampf((ui.viewport_h - 196.0), 310.0, 468.0);
    let map_col_w: f32 = if stack_layout {
        max(260.0, content_w - pad_x * 2.0 - 24.0)
    } else {
        max(220.0, content_w - pad_x * 2.0 - right_col_w - 30.0)
    };
    let map_h: f32 = max(180.0, if stack_layout { 230.0 } else { card_h - 76.0 });

    var map_stage = kui_ui::div(ui)
        .relative().w_full().flex_1().min_h(map_h).overflow_hidden()
        .flex_row().items_center().justify_center()
        .child(render_world_map(ui, p, scaled, st.measure, max_val, st.shading, vx, vy, vw, vh, map_col_w, map_h, active_idx, br_blue));

    // Floating country inspection card when hovering or selecting a country
    if active_idx >= 0 && active_idx < 16 {
        let ar = scaled[active_idx];
        let tip_w: f32 = if mobile { 192.0 } else { 228.0 };
        var m_rows = kui_ui::div(ui).mt(5.0).flex_col().gap(2.0);
        for mi in 0..3 {
            let on = st.measure == mi;
            let mv = kui_ui::clampf(row_metric(ar, mi), 0.0, 100.0);
            let mv_buf = format_pct(mv);
            m_rows = m_rows.child(
                kui_ui::div(ui).h(22.0).flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, measure_long_label(ui, mi)).flex_1().min_w(0.0).truncate().text_size(11.5).text_color(if on { p.ink } else { p.muted }))
                    .child(
                        kui_ui::div(ui).w(34.0).flex_none()
                            .child(kui::pro_spring_bar(ui, mv / 100.0, if on { br_blue } else { p.muted.with_alpha(0.55) }, 3.5))
                    )
                    .child(
                        kui_ui::div(ui).min_w(38.0).flex_none().flex_row().justify_end()
                            .child(
                                kui_ui::text_el(ui, mv_buf).text_size(11.5).font_mono()
                                    .font_weight(if on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(if on { p.strong } else { p.ink })
                            )
                    )
            );
        }
        let place_left = (ar.cx - vx) / max(1.0, vw) > 0.55;
        var tip_wrap = kui_ui::div(ui)
            .absolute().top(10.0)
            .w(tip_w).pt(9.0).px_pad(11.0).pb(8.0).rounded(10.0).bg(p.card)
            .border_1().border_color(p.line_strong).shadow_lg().flex_col()
            .child(
                kui_ui::div(ui).pb(7.0).border_b_1().border_color(p.line).flex_row().items_center().gap(7.0)
                    .child(render_country_flag(ui, ar.flag, p))
                    .child(kui_ui::text_el(ui, ar.name).flex_1().min_w(0.0).truncate().text_size(12.5).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Nov 23").flex_none().text_size(11.5).text_color(p.muted))
            )
            .child(m_rows);
        if place_left { tip_wrap = tip_wrap.left(10.0); } else { tip_wrap = tip_wrap.right(10.0); }
        map_stage = map_stage.child(tip_wrap);
    }

    var map_col = kui_ui::div(ui)
        .relative().flex_1().min_w(0.0).p(if mobile { 10.0 } else { 14.0 }).flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_none().flex_row().items_center().justify_between().gap(8.0)
                .child(chart_cfg_btn)
        )
        .child(map_stage);

    if st.shading {
        let max_buf = format_pct(max_val);
        map_col = map_col.child(
            kui_ui::div(ui).w_full().flex_none().flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Low", "低")).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::div(ui).w(88.0).h(6.0).rounded(3.0).bg_gradient(br_blue.with_alpha(0.18), br_blue.with_alpha(0.84), 0.0))
                        .child(kui_ui::text_el(ui, max_buf).text_size(11.0).font_mono().font_medium().text_color(p.muted))
                )
        );
    }

    // --- Right Column: 3-way Measure Switcher + Column Header + Scrollable 16-Country List ---
    var measure_seg = kui_ui::div(ui)
        .w_full().flex_none().p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0);
    for mi in 0..3 {
        let active = st.measure == mi;
        let lbl = measure_short_label(ui, mi);
        var mpill = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(base, 40 + mi)).role(kgpui::Role.RadioButton).tab_index(0).checked(active)
            .flex_1().h(26.0).px_pad(if compact_split { 4.0 } else { 6.0 }).rounded(6.0).cursor_pointer()
            .bg(if active { thumb_bg } else { kgpui::transparent_black() })
            .flex_row().items_center().justify_center()
            .child(
                kui_ui::text_el(ui, lbl).text_size(if compact_split { 11.5 } else { 12.0 })
                    .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if active { p.strong } else { p.muted }).whitespace_nowrap()
            );
        if active { mpill = mpill.border_1().border_color(p.line).shadow_sm(); }
        else { mpill = mpill.hover_bg(p.hover); }
        measure_seg = measure_seg.child(mpill);
    }

    let col_head = kui_ui::div(ui)
        .w_full().h(24.0).px_pad(8.0).mt(4.0).flex_none().flex_row().items_center().justify_between()
        .child(kui_ui::text_el(ui, kui::tr(ui, "REGION", "国家 / 地区")).text_size(10.5).font_medium().text_color(p.muted))
        .child(kui_ui::text_el(ui, measure_upper_label(ui, st.measure)).text_size(10.0).font_medium().text_color(p.muted));

    let safe_max = max(1.0, max_val);
    var rows_col = kui_ui::div(ui).w_full().flex_col();
    for ri in 0..16 {
        let bidx = order[ri];
        let row = scaled[bidx];
        let val = row_metric(row, st.measure);
        let delta = row_delta(row, st.measure);
        let d_col = if delta >= 0.05 { up_color } else if delta <= -0.05 { down_color } else { p.muted };
        let is_on = active_idx == bidx;
        let ratio = kui_ui::clamp01(val / safe_max);
        let val_buf = format_pct(val);
        let del_buf = format_delta_pct(delta);
        let rid = kui_ui::eid_index(base, 100 + bidx);

        var row_btn = kui_ui::div(ui)
            .id_u64(rid).role(kgpui::Role.Button).tab_index(0)
            .w_full().h(29.0).px_pad(8.0).rounded(6.0).cursor_pointer()
            .bg(if is_on { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).min_w(0.0).flex_1().flex_row().items_center().gap(7.0)
                    .child(render_country_flag(ui, row.flag, p))
                    .child(kui_ui::text_el(ui, row.name).min_w(0.0).truncate().text_size(12.5).text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).flex_none().flex_row().items_center().gap(if compact_split { 6.0 } else { 8.0 })
                    .child(
                        kui_ui::div(ui).w(if compact_split { 30.0 } else { 42.0 }).flex_none()
                            .child(kui::pro_spring_bar(ui, ratio, if is_on { br_blue } else { br_blue.with_alpha(0.65) }, 3.0))
                    )
                    .child(
                        kui_ui::div(ui).min_w(38.0).flex_none().flex_row().justify_end()
                            .child(kui_ui::text_el(ui, val_buf).text_size(12.0).font_mono().font_medium().text_color(p.strong))
                    )
                    .child(
                        kui_ui::div(ui).min_w(42.0).flex_none().flex_row().justify_end()
                            .child(kui_ui::text_el(ui, del_buf).text_size(11.5).font_mono().text_color(d_col))
                    )
            );
        if is_on { row_btn = row_btn.border_1().border_color(br_blue.with_alpha(0.28)); }

        var wrap = kui_ui::div(ui).w_full().child(row_btn);
        if ri > 0 && !is_on { wrap = wrap.border_t_1().border_color(p.line); }
        rows_col = rows_col.child(wrap);
    }

    var list_scroll = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(base, 60)).flex_1().min_h(0.0).overflow_y_scroll()
        .child(rows_col);
    if stack_layout { list_scroll = list_scroll.max_h(320.0); }

    var right_side = kui_ui::div(ui)
        .min_h(0.0).pt(10.0).px_pad(if compact_split { 10.0 } else { 12.0 }).pb(6.0).flex_col()
        .child(measure_seg)
        .child(col_head)
        .child(list_scroll);
    if stack_layout {
        right_side = right_side.w_full().border_t_1().border_color(p.line_strong);
    } else {
        right_side = right_side.w(right_col_w).flex_none().border_l_1().border_color(p.line_strong);
    }

    var split_card = kui_ui::div(ui)
        .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden();
    if stack_layout {
        split_card = split_card.flex_col().child(map_col).child(right_side);
    } else {
        split_card = split_card.flex_none().h(card_h).flex_row().child(map_col).child(right_side);
    }

    let scroll = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(base, 70))
        .size_full().min_h(0.0).overflow_y_scroll()
        .pt(if mobile { 12.0 } else if compact_split { 16.0 } else { 24.0 })
        .px_pad(pad_x)
        .pb(if mobile { 14.0 } else { 20.0 })
        .flex_col().gap(if mobile { 10.0 } else { 14.0 })
        .child(header_block)
        .child(toolbar_row)
        .child(split_card);

    var page = kui_ui::div(ui)
        .id_u64(base).relative().size_full().min_h(0.0).bg(p.panel).overflow_hidden()
        .child(scroll);

    // --- Active Popover Overlay ---
    if st.open_popover != 0 {
        var pop_panel = kui_ui::div(ui)
            .role(kgpui::Role.Menu).p(4.0).rounded(10.0).bg(p.card)
            .border_1().border_color(p.line_strong).shadow_lg().flex_col().gap(1.0);
        var pop_top: f32 = 104.0;
        var pop_right: f32 = pad_x;
        var align_left = false;

        if st.open_popover == 1 {
            // More menu
            pop_panel = pop_panel.w(186.0);
            pop_top = if compact_split { 90.0 } else { 102.0 };
            pop_right = pad_x + 112.0;
            let labels: const u8[:][3] = [
                kui::tr(ui, "Export CSV", "导出 CSV"),
                kui::tr(ui, "Copy link", "复制链接"),
                kui::tr(ui, "Report settings", "报表设置"),
            ];
            let icons: kui::ProIcon[3] = [kui::ProIcon.Download, kui::ProIcon.ExternalArrow, kui::ProIcon.Settings];
            for ai in 0..3 {
                if ai == 2 {
                    pop_panel = pop_panel.child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line));
                }
                pop_panel = pop_panel.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(base, 410 + ai)).role(kgpui::Role.Button).tab_index(0)
                        .w_full().h(32.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(9.0)
                        .child(kui::pro_icon(ui, icons[ai], 14.0, p.muted))
                        .child(kui_ui::text_el(ui, labels[ai]).text_size(13.0).text_color(p.text))
                );
            }
        } else if st.open_popover == 2 || st.open_popover == 3 || st.open_popover == 4 {
            // Tags / Topics / Platforms filter menu
            pop_panel = pop_panel.w(196.0);
            pop_top = if compact_split { 134.0 } else { 148.0 };
            if st.open_popover == 2 { pop_right = pad_x + 188.0; }
            else if st.open_popover == 3 { pop_right = pad_x + 96.0; }
            else { pop_right = pad_x; }

            let heading = if st.open_popover == 2 { kui::tr(ui, "Tags", "标签") }
                else if st.open_popover == 3 { kui::tr(ui, "Topics", "主题") }
                else { kui::tr(ui, "Platforms", "平台") };
            let f_icon = if st.open_popover == 2 { TAG_ICON_SVG }
                else if st.open_popover == 3 { HASH_ICON_SVG }
                else { AI_BUBBLE_SVG };
            let mask_val = if st.open_popover == 2 { st.tags_mask }
                else if st.open_popover == 3 { st.topics_mask }
                else { st.platforms_mask };
            let base_slot = if st.open_popover == 2 { 420 } else if st.open_popover == 3 { 430 } else { 440 };

            pop_panel = pop_panel.child(
                kui_ui::div(ui).px_pad(10.0).pt(5.0).pb(4.0)
                    .child(kui_ui::text_el(ui, heading).text_size(12.0).font_medium().text_color(p.faint))
            );
            let opt_cnt = if st.open_popover == 4 { 4 } else { 3 };
            for oi in 0..opt_cnt {
                let opt_lbl = if st.open_popover == 2 {
                    if oi == 0 { "Branded" } else if oi == 1 { "Competitors" } else { "Pricing" }
                } else if st.open_popover == 3 {
                    if oi == 0 { "AI visibility" } else if oi == 1 { "SEO tools" } else { "Content" }
                } else {
                    if oi == 0 { "ChatGPT" } else if oi == 1 { "Perplexity" } else if oi == 2 { "Gemini" } else { "Claude" }
                };
                let checked = ((mask_val >> oi) & 1) != 0;
                var orow = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, base_slot + oi)).role(kgpui::Role.Button).tab_index(0)
                    .w_full().h(32.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(9.0)
                    .child(kui::pro_svg(ui, f_icon, 14.0, 24.0, p.muted))
                    .child(
                        kui_ui::text_el(ui, opt_lbl).flex_1().text_size(13.0)
                            .font_weight(if checked { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if checked { p.ink } else { p.text })
                    );
                if checked { orow = orow.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, br_blue)); }
                pop_panel = pop_panel.child(orow);
            }
            if mask_val != 0 {
                pop_panel = pop_panel
                    .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(base, base_slot + 9)).role(kgpui::Role.Button).tab_index(0)
                            .w_full().h(32.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().gap(9.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Clear", "清除筛选")).text_size(13.0).text_color(p.text))
                    );
            }
        } else {
            // Chart config popover (zoom presets + shading toggle)
            pop_panel = pop_panel.w(238.0);
            pop_top = if compact_split { 184.0 } else { 200.0 };
            align_left = true;
            pop_panel = pop_panel.child(
                kui_ui::div(ui).px_pad(10.0).pt(5.0).pb(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Chart config", "地图配置")).text_size(12.0).font_medium().text_color(p.faint))
            );
            for zi in 0..4 {
                let checked = st.zoom == zi;
                let lead = if zi == 0 {
                    kui::pro_icon(ui, kui::ProIcon.Globe, 14.0, p.muted)
                } else {
                    kui::pro_svg(ui, LOCATION_PIN_SVG, 14.0, 24.0, p.muted)
                };
                var zrow = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 450 + zi)).role(kgpui::Role.Button).tab_index(0)
                    .w_full().h(32.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(9.0)
                    .child(lead)
                    .child(
                        kui_ui::text_el(ui, zoom_label(ui, zi)).flex_1().text_size(13.0)
                            .font_weight(if checked { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if checked { p.ink } else { p.text })
                    );
                if checked { zrow = zrow.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, br_blue)); }
                pop_panel = pop_panel.child(zrow);
            }
            let shade_lbl = if st.shading { kui::tr(ui, "Shading on", "深浅着色已开启") } else { kui::tr(ui, "Shading off", "深浅着色已关闭") };
            let shade_desc = if st.shading {
                kui::tr(ui, "Deeper blue for higher values", "数值越高蓝色越深")
            } else {
                kui::tr(ui, "Countries with data in one tone", "有数据国家使用同一色调")
            };
            var srow = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 455)).role(kgpui::Role.Button).tab_index(0)
                .w_full().py_pad(6.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(9.0)
                .child(kui::pro_svg(ui, LAYERS_ICON_SVG, 14.0, 24.0, p.muted))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, shade_lbl).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, shade_desc).text_size(11.5).text_color(p.faint).truncate())
                );
            if st.shading { srow = srow.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, br_blue)); }
            pop_panel = pop_panel
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(srow);
        }

        var pop_pos = kui_ui::div(ui).absolute().overlay().z_index(22).top(pop_top).child(pop_panel);
        if align_left { pop_pos = pop_pos.left(pad_x + 14.0); } else { pop_pos = pop_pos.right(pop_right); }

        page = page
            .child(kui_ui::div(ui).id_u64(scrim_id).absolute().overlay().z_index(20).inset_0())
            .child(pop_pos);
    }

    // --- Toast Notification Banner ---
    if st.toast_kind != 0 && (now_s - st.toast_ts) < 2.6 {
        let tab_toast = str(tab_label(ui, st.toast_tab), " ", kui::tr(ui, "opens here – this screen shows Regions", "将在此打开 — 当前界面展示国家与地区"));
        let toast_msg: const u8[:] = if st.toast_kind == 1 {
            tab_toast
        } else if st.toast_kind == 2 {
            kui::tr(ui, "The answers open here", "采样回答列表将在此打开")
        } else if st.toast_kind == 3 {
            kui::tr(ui, "regions.csv downloaded", "已下载 regions.csv")
        } else if st.toast_kind == 4 {
            kui::tr(ui, "Link copied", "已复制链接")
        } else {
            kui::tr(ui, "Report settings open here", "报表设置将在此打开")
        };
        page = page.child(
            kui_ui::div(ui).absolute().overlay().z_index(25).bottom(16.0).right(20.0)
                .child(kui::pro_toast_banner(ui, toast_msg, br_blue))
        );
    }

    let nav_items: kui::ShellNavItem[5] = [
        kui::ShellNavItem { id: "overview", label: kui::tr(ui, "Overview", "概览"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "answer-engine-insights", label: kui::tr(ui, "Answer Engine Insights", "答案引擎洞察"), icon: kui::ProIcon.Bolt, badge: "" },
        kui::ShellNavItem { id: "my-website", label: kui::tr(ui, "My Website", "我的网站"), icon: kui::ProIcon.Globe, badge: "" },
        kui::ShellNavItem { id: "conversations", label: kui::tr(ui, "Conversations", "对话探索"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "actions", label: kui::tr(ui, "Actions", "自动化动作"), icon: kui::ProIcon.Refresh, badge: "" },
    ];
    let shell_el, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Northwind", nav_items, st.active_nav, st.sidebar_open, page, false);
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid0 = kui_ui::eid_hash("demo:brand-regions:s0");
    let sid1 = kui_ui::eid_hash("demo:brand-regions:s1");
    let sid2 = kui_ui::eid_hash("demo:brand-regions:s2");
    var st = new("brand-regions");

    {
        let r0 .= ui.state_of(sid0);
        if r0.initialized {
            let v0 = r0.int_val;
            st.active_tab = v0 & 7;
            st.period = (v0 >> 3) & 3;
            st.measure = (v0 >> 5) & 3;
            st.zoom = (v0 >> 7) & 3;
            st.shading = ((v0 >> 9) & 1) != 0;
            let raw_sel = (v0 >> 10) & 31;
            st.selected_idx = if raw_sel == 31 { -1 } else { raw_sel };
            st.open_popover = (v0 >> 15) & 7;
            st.toast_kind = (v0 >> 18) & 7;
            st.toast_tab = (v0 >> 21) & 7;
            st.toast_ts = r0.float_val;
        }
    }
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.tags_mask = v1 & 7;
            st.topics_mask = (v1 >> 3) & 7;
            st.platforms_mask = (v1 >> 6) & 15;
            st.sidebar_open = r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.active_nav = r2.int_val;
        }
    }

    let out = render(st, ui);

    {
        let w0 .= ui.state_of(sid0);
        w0.initialized = true;
        let enc_sel = if st.selected_idx < 0 { 31 } else { st.selected_idx & 31 };
        w0.int_val = (st.active_tab & 7)
            | ((st.period & 3) << 3)
            | ((st.measure & 3) << 5)
            | ((st.zoom & 3) << 7)
            | ((if st.shading { 1 } else { 0 }) << 9)
            | (enc_sel << 10)
            | ((st.open_popover & 7) << 15)
            | ((st.toast_kind & 7) << 18)
            | ((st.toast_tab & 7) << 21);
        w0.float_val = st.toast_ts;
    }
    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        w1.int_val = (st.tags_mask & 7)
            | ((st.topics_mask & 7) << 3)
            | ((st.platforms_mask & 15) << 6);
        w1.bool_val = st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = st.active_nav;
    }
    out
}
