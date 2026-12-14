// Standalone conversational revenue analyst block with KPI cards, interactive charts, and composer.
// Reference: registry/src/components/revenue_chat.rs.

namespace kui_revenue_chat;

import std;
import math;
import engine.motion;
import engine.text;
import primitives.editor;
import primitives.clipboard;
import components.pro_series;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let SVG_HAND_APPROVAL: const u8[:] = "<path d=\"M18 11V6a2 2 0 0 0-2-2 2 2 0 0 0-2 2M14 10V4a2 2 0 0 0-2-2 2 2 0 0 0-2 2v6M10 10.5V6a2 2 0 0 0-2-2 2 2 0 0 0-2 2v8\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/><path d=\"M18 8a2 2 0 1 1 4 0v6a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L7 15\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

enum RevenueApprovalPolicy {
    RequestApproval,
    AutoApproveReads,
    FullAutonomy,
}

enum RevenueChartKind {
    Trend,
    Split,
    Forecast,
    None,
}

enum RevenueChatEvent {
    None,
    Asked,
    RangeSelected,
    CopiedAnswer,
    DownloadedChart,
    LikedTurn,
    ApprovalPolicyChanged,
}

struct RevenueChatKpi {
    label: const u8[:],
    value: const u8[:],
    change: const u8[:],
    good: bool,
}

struct RevenueSplitPart {
    name: const u8[:],
    value: f64,
}

struct RevenueSplitBar {
    name: const u8[:],
    parts: RevenueSplitPart[..6] = [],
}

fn total(bar: const RevenueSplitBar&) -> f64 {
    var value: f64 = 0.0;
    for part in bar.parts { value += part.value; }
    value
}

struct RevenueSeries {
    labels: (const u8[:])[..32] = [],
    current: f64[..32] = [],
    previous: f64[..32] = [],
    mark: i64 = -1,
}

struct RevenueChartSelection {
    turn: i64 = -1,
    from: i64 = 0,
    to: i64 = 0,
    label: u8[..96] = [],
    detail: u8[..96] = [],
}

struct RevenueChatTurn {
    is_user: bool = false,
    text: u8[..512] = [],
    focus: RevenueChartSelection = RevenueChartSelection {},
    kpis: RevenueChatKpi[..6] = [],
    kind: RevenueChartKind = RevenueChartKind.None,
    caption: const u8[:] = "",
    series: RevenueSeries = RevenueSeries {},
    target: f64 = 0.0,
    groups: RevenueSplitBar[..8] = [],
    baseline: f64 = 0.0,
    since: const u8[:] = "",
    sources: (const u8[:])[..6] = [],
    prompts: (const u8[:])[..6] = [],
    liked: bool = false,
    started: f64 = -10.0,
    streaming: bool = false,
}

struct ActiveBrush {
    turn: i64 = -1,
    anchor: i64 = 0,
    to: i64 = 0,
    dragging: bool = false,
    open: bool = false,
}

struct RevenueChatBlock {
    id_str: const u8[:],
    turns: RevenueChatTurn[..32] = [],
    approval_policy: RevenueApprovalPolicy = RevenueApprovalPolicy.RequestApproval,
    model_index: i64 = 0,
    attached_context: bool = false,
    recording: bool = false,
    period_idx: i64 = 2,
    selected_turn: i64 = -1,
    selected_kpi: i64 = -1,
    hover_turn: i64 = -1,
    keyboard_point: i64 = 8,
    brush: ActiveBrush = ActiveBrush {},
    composer: kui::Editor = kui::Editor { id: 0, .. },
    followup: kui::Editor = kui::Editor { id: 0, .. },
    loading: bool = false,
    empty: bool = false,
    copied_turn: i64 = -1,
    toast_code: i64 = 0,
    timer: kui::ProToastTimer = kui::ProToastTimer {},
    event: RevenueChatEvent = RevenueChatEvent.None,
    event_turn: i64 = -1,
    selection: RevenueChartSelection = RevenueChartSelection {},
    scroll_to_end: bool = false,
}

fn approval_next(pol: RevenueApprovalPolicy) -> RevenueApprovalPolicy {
    match pol {
        RequestApproval => RevenueApprovalPolicy.AutoApproveReads,
        AutoApproveReads => RevenueApprovalPolicy.FullAutonomy,
        FullAutonomy => RevenueApprovalPolicy.RequestApproval,
    }
}

fn approval_label(ui: const kui_ui::Ui&, pol: RevenueApprovalPolicy) -> const u8[:] {
    match pol {
        RequestApproval => kui::tr(ui, "Request approval", "需人工确认"),
        AutoApproveReads => kui::tr(ui, "Auto-approve reads", "只读自动放行"),
        FullAutonomy => kui::tr(ui, "Full autonomy", "全自动执行"),
    }
}

fn composer_model_name(idx: i64) -> const u8[:] {
    if idx == 1 { "Sonnet 4.6" }
    else if idx == 2 { "Opus 4.6" }
    else if idx == 3 { "GPT-5.4" }
    else { "Auto" }
}

fn period_key(idx: i64) -> const u8[:] {
    if idx == 0 { "7d" } else if idx == 1 { "30d" } else if idx == 2 { "90d" } else { "12m" }
}


fn question(text: const u8[:], focus: RevenueChartSelection = RevenueChartSelection {}) -> RevenueChatTurn {
    var turn = RevenueChatTurn { is_user: true,focus: focus, .. };
    turn.text.append(text);
    turn
}

fn answer(text: const u8[:], kind: RevenueChartKind, caption: const u8[:] = "") -> RevenueChatTurn {
    var turn = RevenueChatTurn { kind: kind,caption: caption, .. };
    turn.text.append(text);
    turn.sources.push("Stripe");
    turn.sources.push("HubSpot");
    turn
}

fn kpi(t: RevenueChatTurn&, label: const u8[:], value: const u8[:], change: const u8[:], good: bool = true) {
    t.kpis.push(RevenueChatKpi { label: label, value: value, change: change,good: good });
}

fn group(t: RevenueChatTurn&, name: const u8[:], a: const u8[:], x: f64, b: const u8[:], y: f64, c: const u8[:] = "", z: f64 = 0.0) {
    var bar = RevenueSplitBar { name: name, .. };
    bar.parts.push(RevenueSplitPart { name: a,value: x });
    bar.parts.push(RevenueSplitPart { name: b,value: y });
    if c.len > 0 { bar.parts.push(RevenueSplitPart { name: c,value: z }); }
    t.groups.push(bar);
}

fn default_revenue_turns() -> RevenueChatTurn[>..] {
    var t = answer("Q3 closed at $1.24M – 18% more than a year ago. Growth was steady through August and jumped in the back-to-school week, then settled about 12% higher than before.",
        RevenueChartKind.Trend,"Weekly revenue · Q3 2026 against Q3 2025 · back to school in W35");
    t.kpi("Revenue","$1.24M","+18.2% vs. last year");
    t.kpi("New MRR","$86K","+9.4% vs. last year");
    t.kpi("Churn","2.1%","-0.6% vs. last year");
    t.series.labels = ["W27","W28","W29","W30","W31","W32","W33","W34","W35","W36","W37","W38","W39"];
    t.series.current = [82.0,86.0,84.0,89.0,91.0,94.0,93.0,97.0,134.0,104.0,102.0,106.0,109.0];
    t.series.previous = [74.0,75.0,73.0,77.0,78.0,79.0,81.0,80.0,84.0,86.0,85.0,88.0,90.0];
    t.series.mark = 8;
    t.prompts = ["Split it by region","Forecast Q4","Why did week 35 jump?"];
    [question("How did revenue develop last quarter?"),t]
}

fn synthesize_revenue_reply(q: const u8[:], focus: RevenueChartSelection = RevenueChartSelection {}) -> RevenueChatTurn {
    if focus.turn >= 0 {
        var t = answer(str("Across ",focus.label," (",focus.detail,"), annual seat expansions and multi-workspace upgrades drove 64% of net volume, while involuntary churn stayed under 0.4%."),RevenueChartKind.None);
        t.focus = focus;
        t.kpi("Selected window","","");
        t.kpi("Annual share","64%","+7.1% vs. Q2");
        t.kpi("Net retention","114%","+2.4 pts YoY");
        t.prompts = ["Split it by region","Forecast Q4"];
        return t;
    }
    if kui::contains_ci(q,"region") || kui::contains_ci(q,"split") {
        var t = answer("Europe still brings in half, but North America grew fastest – up 31% on last quarter. Asia-Pacific is small and flat.",
            RevenueChartKind.Split,"Q3 revenue by region");
        t.kpi("Europe","$620K","50.0% of Q3 total");
        t.kpi("North America","$412K","+31.0% vs. Q2");
        t.kpi("Asia-Pacific","$136K","+1.2% vs. Q2",false);
        t.baseline = 1049000.0;
        t.since = "Q3 2025";
        t.group("Europe","Scale",340000.0,"Growth",196000.0,"Starter",84000.0);
        t.group("North America","Scale",228000.0,"Growth",132000.0,"Starter",52000.0);
        t.group("Asia-Pacific","Scale",64000.0,"Growth",48000.0,"Starter",24000.0);
        t.group("Rest of world","Scale",28000.0,"Growth",28000.0,"Starter",16000.0);
        t.prompts = ["Forecast Q4","Why did week 35 jump?"];
        return t;
    }
    if kui::contains_ci(q,"forecast") || kui::contains_ci(q,"q4") {
        var t = answer("Carrying September's 12% baseline lift into Q4 puts revenue on pace for $1.48M ($1.41M – $1.55M likely range), clearing the $1.40M Q4 plan by week 50.",
            RevenueChartKind.Forecast,"Weekly Q4 projection ($K) · dashed target at $115K/wk");
        t.kpi("Q4 forecast","$1.48M","+19.4% vs. Q3");
        t.kpi("Likely range","$1.41M–$1.55M","80% confidence");
        t.kpi("Plan coverage","105.7%","+$80K above target");
        t.series.labels = ["W36","W37","W38","W39","W40","W41","W42","W43","W44","W45","W46","W47","W48"];
        t.series.current = [104.0,102.0,106.0,109.0,111.0,113.0,115.0,118.0,121.0,126.0,132.0,129.0,134.0];
        t.series.mark = 3;
        t.target = 115.0;
        t.prompts = ["Split it by region","Why did week 35 jump?"];
        return t;
    }
    var t = answer("Week 35 jumped +38% ($134K vs. $97K in W34) when 14 annual education workspaces renewed together and the back-to-school Growth campaign converted 410 trial teams.",
        RevenueChartKind.Split,"Week 35 revenue drivers");
    t.kpi("W35 total","$134K","+59.5% vs. W35 last year");
    t.kpi("EDU renewals","$52K","14 annual contracts");
    t.kpi("Trial conversions","410","+2.1x weekly average");
    t.baseline = 84000.0;
    t.since = "W35 2025";
    t.group("EDU Annual","Renewals",38000.0,"Seat expansion",14000.0);
    t.group("Self-serve Growth","New annual",29000.0,"Monthly",15000.0);
    t.group("Scale","New logos",24000.0,"Add-ons",14000.0);
    t.prompts = ["Split it by region","Forecast Q4"];
    t
}

fn new(id: const u8[:] = "revenue-chat") -> RevenueChatBlock {
    var st = RevenueChatBlock { id_str: id, .. };
    st.turns.append(default_revenue_turns());
    st.composer = kui::editor_new(str(id,"-composer"));
    st.followup = kui::editor_new(str(id,"-followup"));
    st
}

fn with_turns(st: RevenueChatBlock&, turns: const RevenueChatTurn[:]) -> bool {
    if turns.len > 32 { return false; }
    for t in turns {
        if t.kind == RevenueChartKind.Trend || t.kind == RevenueChartKind.Forecast {
            if t.series.labels.len != t.series.current.len || t.series.labels.len < 2 { return false; }
            if t.kind == RevenueChartKind.Trend && t.series.previous.len != t.series.current.len { return false; }
        }
    }
    st.turns.clear();
    st.turns.append(turns);
    st.brush = ActiveBrush {};
    st.hover_turn = -1;
    st.selected_turn = -1;
    st.copied_turn = -1;
    true
}

fn trimmed(s: const u8[:]) -> const u8[:] {
    var start = 0;
    var end = s.len;
    while start < end && s[start] <= 32 { start += 1; }
    while end > start && s[end-1] <= 32 { end -= 1; }
    s[start..end]
}

fn series_for_period(t: const RevenueChatTurn&, period: i64) -> RevenueSeries {
    let src .= t.series;
    if t.kind != RevenueChartKind.Trend || period == 2 { return src; }
    let n = src.current.len;
    var out = RevenueSeries {};
    if period == 0 && n >= 7 {
        out.labels = ["Nov 18","Nov 19","Nov 20","Nov 21","Nov 22","Nov 23","Nov 24"];
        for i in (n-7)..n {
            out.current.push(max(8.0,round(src.current[i]/6.8)));
            out.previous.push(max(6.0,round(src.previous[i]/7.2)));
        }
        out.mark = 6;
    } else if period == 1 && n >= 5 {
        let start = max(0,n-6);
        out.labels.append(src.labels[start..]);
        out.current.append(src.current[start..]);
        out.previous.append(src.previous[start..]);
        out.mark = if src.mark >= start && src.mark < n { src.mark-start } else { n-start-1 };
    } else if period == 3 {
        out.labels = ["Dec","Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov"];
        var sum: f64 = 0.0;
        for v in src.current { sum += v; }
        let avg = if n == 0 { 95.0 } else { sum/n };
        for i in 0..12 {
            let lift = 0.78+i*0.045+(if i == 8 { 0.14 } else { 0.0 });
            out.current.push(round(avg*4.15*lift));
            out.previous.push(round(avg*3.65*(0.72+i*0.036)));
        }
        out.mark = 8;
    } else { return src; }
    out
}

fn compact_dollars(v: f64) -> u8[>..] {
    if v >= 1000000.0 { return str("$",kui_series::number(v/1000000.0,2,false),"M"); }
    if v >= 1000.0 { return str("$",kui_series::number(v/1000.0,if v >= 10000.0 { 0 } else { 1 },false),"K"); }
    str("$",kui_series::number(v,0,false))
}

fn dollars_k(v: f64) -> u8[>..] {
    if v >= 1000.0 { return str("$",kui_series::number(v/1000.0,2,false),"M"); }
    str("$",kui_series::number(v,0,false),"K")
}

fn signed_percent(v: f64) -> u8[>..] {
    str(if v >= 0.0 { "+" } else { "" },kui_series::number(v,1,false),"%")
}

fn grand_total(t: const RevenueChatTurn&) -> f64 {
    var sum: f64 = 0.0;
    for bar in t.groups { sum += bar.total(); }
    sum
}

fn selection_for_brush(st: const RevenueChatBlock&, br: ActiveBrush) -> RevenueChartSelection {
    if br.turn < 0 || br.turn >= st.turns.len { return RevenueChartSelection {}; }
    let t .= st.turns[br.turn];
    var sel = RevenueChartSelection { turn: br.turn, .. };
    if t.kind == RevenueChartKind.Split {
        if t.groups.len == 0 { return RevenueChartSelection {}; }
        sel.from = max(0,min(t.groups.len-1,br.anchor));
        sel.to = sel.from;
        let bar .= t.groups[sel.from];
        let sum = t.grand_total();
        let pct = if sum > 0.0 { round(100.0*bar.total()/sum) as i64 } else { 0 };
        sel.label.append(bar.name[0..min(96,bar.name.len)]);
        sel.detail.append(str(compact_dollars(bar.total())," · ",pct,"% share"));
        return sel;
    }
    let data = t.series_for_period(st.period_idx);
    if data.labels.len == 0 { return RevenueChartSelection {}; }
    let end = data.labels.len-1;
    sel.from = max(0,min(end,min(br.anchor,br.to)));
    sel.to = max(0,min(end,max(br.anchor,br.to)));
    let label = if sel.from == sel.to { str(data.labels[sel.from]) } else { str(data.labels[sel.from]," – ",data.labels[sel.to]) };
    sel.label.append(label[0..min(96,label.len)]);
    var sum: f64 = 0.0;
    var prev: f64 = 0.0;
    for i in sel.from..(sel.to+1) {
        sum += data.current[i];
        if i < data.previous.len { prev += data.previous[i]; }
    }
    sel.detail.append(dollars_k(sum));
    if t.kind == RevenueChartKind.Forecast { sel.detail.append(" projected"); }
    else if prev > 0.0 { sel.detail.append(str(" · ",signed_percent((sum-prev)*100.0/prev)," on last year")); }
    sel
}

fn ask(st: RevenueChatBlock&, raw: const u8[:], focus: RevenueChartSelection = RevenueChartSelection {}, reduced: bool = false) -> bool {
    let q = trimmed(raw);
    if st.loading || q.len == 0 || q.len > 512 || st.turns.len > 30 { return false; }
    st.empty = false;
    st.brush = ActiveBrush {};
    st.attached_context = false;
    var prompt = question(q,focus);
    var reply = synthesize_revenue_reply(q,focus);
    prompt.started = kui_ui::now_secs();
    reply.started = prompt.started;
    reply.streaming = !reduced && !kui::disabled_motion();
    st.turns.push(prompt);
    st.turns.push(reply);
    st.event = RevenueChatEvent.Asked;
    st.event_turn = st.turns.len-2;
    st.selection = focus;
    st.scroll_to_end = true;
    true
}

fn stream_end(t: const RevenueChatTurn&, now: f64) -> i64 {
    if !t.streaming { return t.text.len; }
    let ratio = (now-t.started-0.26)/0.72;
    if ratio <= 0.0 { return 0; }
    if ratio >= 1.0 { return t.text.len; }
    var count = 0;
    for b in t.text { if (b&192) != 128 { count += 1; } }
    var pos = 0;
    for i in 0..(ceil(count*ratio) as i64) { pos = kui::following_char(t.text,pos); }
    pos
}


fn count(t: const RevenueChatTurn&, period: i64) -> i64 {
    if t.kind == RevenueChartKind.Split { return t.groups.len; }
    if t.kind == RevenueChartKind.None { return 0; }
    t.series_for_period(period).labels.len
}

fn finish_brush(st: RevenueChatBlock&, ui: kui_ui::Ui&) {
    st.brush.dragging = false;
    st.brush.open = true;
    st.selection = st.selection_for_brush(st.brush);
    st.event = RevenueChatEvent.RangeSelected;
    st.event_turn = st.brush.turn;
    st.followup.set_text("");
    ui.set_focus(st.followup.id);
}

fn close_brush(st: RevenueChatBlock&, ui: kui_ui::Ui&) {
    st.brush = ActiveBrush {};
    if ui.is_focused(st.followup.id) { ui.clear_focus(); }
}

fn plot_pointer(st: RevenueChatBlock&, ui: kui_ui::Ui&, base: u64) {
    let view = ui.bounds_of(kui_ui::eid_child(base,"thread"));
    for ev in ui.events {
        let down = ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1;
        let up = ev.kind == kui_ui::UiEventKind.MouseUp && ev.button == 1;
        if !down && !up && ev.kind != kui_ui::UiEventKind.MouseMove { continue; }
        var hovered = -1;
        for j in 0..st.turns.len {
            let t .= st.turns[j];
            if t.streaming || (t.kind != RevenueChartKind.Trend && t.kind != RevenueChartKind.Forecast) { continue; }
            let node = kui_ui::eid_child(kui_ui::eid_index(base,j+1),"plot");
            let b = ui.bounds_of(node);
            if b.size.width < 4.0 { continue; }
            let inside = ev.y >= view.origin.y && ev.y < view.origin.y+view.size.height &&
                ev.x >= b.origin.x && ev.x <= b.origin.x+b.size.width && ev.y >= b.origin.y && ev.y <= b.origin.y+b.size.height;
            let dragging = st.brush.dragging && st.brush.turn == j;
            if !inside && !dragging { continue; }
            if st.brush.dragging && !dragging { continue; }
            let n = t.count(st.period_idx);
            if n == 0 { continue; }
            let x = kui_ui::clamp01((ev.x-b.origin.x)/b.size.width);
            let idx = round(x*(n-1)) as i64;
            hovered = j;
            st.keyboard_point = idx;
            if down {
                st.brush = ActiveBrush { turn: j, anchor: idx, to: idx, dragging: true, .. };
            } else if dragging { st.brush.to = idx; }
            break;
        }
        st.hover_turn = hovered;
        if up && st.brush.dragging { st.finish_brush(ui); }
    }
}

fn keyboard(st: RevenueChatBlock&, ui: kui_ui::Ui&) {
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput && ev.codepoint == 47 { ui.set_focus(st.composer.id); return; }
        if ev.kind != kui_ui::UiEventKind.KeyDown || ev.ctrl || ev.meta { continue; }
        let key = ui.event_key_name(ev);
        if key == "/" { ui.set_focus(st.composer.id); return; }
        if key != "Left" && key != "Right" && key != "Home" && key != "End" && key != "Return" { continue; }
        if key == "Return" && ui.clicked_eid != 0 { continue; }
        for j in 0..st.turns.len {
            let i = st.turns.len-1-j;
            let n = st.turns[i].count(st.period_idx);
            if n < 1 || st.turns[i].streaming { continue; }
            let split = st.turns[i].kind == RevenueChartKind.Split;
            st.keyboard_point = min(n-1,max(0,st.keyboard_point));
            if key == "Return" {
                if st.brush.turn == i && !st.brush.open && !split { st.finish_brush(ui); }
                else {
                    st.brush = ActiveBrush { turn: i, anchor: st.keyboard_point, to: st.keyboard_point, .. };
                    if split { st.finish_brush(ui); }
                }
            } else {
                st.hover_turn = i;
                if key == "Left" { st.keyboard_point = max(0,st.keyboard_point-1); }
                if key == "Right" { st.keyboard_point = min(n-1,st.keyboard_point+1); }
                if key == "Home" { st.keyboard_point = 0; }
                if key == "End" { st.keyboard_point = n-1; }
                if st.brush.turn == i && !st.brush.open && !split { st.brush.to = st.keyboard_point; }
            }
            break;
        }
    }
}

let SAMPLE_CSV: const u8[:] = "week,this_year_k,last_year_k\nW33,93,81\nW34,97,80\nW35,134,84\nW36,104,86\nW39,109,90";

fn notify(st: RevenueChatBlock&, code: i64) {
    st.toast_code = code;
    st.timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
}

fn update(st: RevenueChatBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = RevenueChatEvent.None;
    st.event_turn = -1;
    let rm = ui.reduced_motion || kui::disabled_motion();
    let now = kui_ui::now_secs();
    if st.copied_turn >= 0 {
        if now-st.timer.started >= 2.0 { st.copied_turn = -1; } else { ui.request_animation_frame(); }
    }
    for i in 0..st.turns.len {
        if st.turns[i].streaming {
            if rm || now-st.turns[i].started >= 0.98 { st.turns[i].streaming = false; }
            else { ui.request_animation_frame(); }
            if i+1 == st.turns.len { st.scroll_to_end = true; }
        }
    }
    if st.loading { return; }
    if ui.key_pressed_named("Escape") || ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-cancel"))) {
        if st.brush.turn >= 0 { st.close_brush(ui); } else { ui.clear_focus(); }
        return;
    }
    if ui.was_clicked(kui_ui::eid_child(base,"starter")) { st.turns.clear(); st.turns.append(default_revenue_turns()); st.close_brush(ui); st.empty = false; return; }
    if ui.was_clicked(kui_ui::eid_child(base,"attach")) { st.attached_context = !st.attached_context; }
    if ui.was_clicked(kui_ui::eid_child(base,"policy")) {
        st.approval_policy = approval_next(st.approval_policy);
        st.event = RevenueChatEvent.ApprovalPolicyChanged;
    }
    if ui.was_clicked(kui_ui::eid_child(base,"model")) { st.model_index = (st.model_index+1)%4; }
    if ui.was_clicked(kui_ui::eid_child(base,"mic")) { st.recording = !st.recording; }
    let typing = ui.is_focused(st.composer.id) || ui.is_focused(st.followup.id);
    let main = kui::edit_input(st.composer,ui);
    let follow = kui::edit_input(st.followup,ui);
    if st.brush.open && (follow == kui::EditEvent.Submitted || ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-ask")))) {
        let sel = st.selection_for_brush(st.brush);
        let text = trimmed(st.followup.text_value());
        let q = if text.len == 0 { str("What drove ",sel.label,"?") } else { str(text) };
        if st.ask(q,sel,rm) { st.followup.set_text(""); ui.clear_focus(); }
        else if st.turns.len > 30 { st.notify(4); }
        return;
    }
    if main == kui::EditEvent.Submitted || ui.was_clicked(kui_ui::eid_child(base,"send")) {
        if st.ask(st.composer.text_value(),RevenueChartSelection {},rm) { st.composer.set_text(""); }
        else if st.turns.len > 30 { st.notify(4); }
        return;
    }
    if st.empty { return; }
    if !typing { st.keyboard(ui); }
    st.plot_pointer(ui,base);
    for i in 0..st.turns.len {
        let turn .= st.turns[i];
        if turn.is_user || turn.streaming { continue; }
        let id = kui_ui::eid_index(base,i+1);
        for j in 0..turn.kpis.len {
            if ui.was_clicked(kui_ui::eid_index(id,10+j)) {
                st.selected_kpi = if st.selected_turn == i && st.selected_kpi == j { -1 } else { j };
                st.selected_turn = if st.selected_kpi < 0 { -1 } else { i };
            }
        }
        for j in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(id,20+j)) && st.period_idx != j {
                st.period_idx = j;
                st.close_brush(ui);
                st.hover_turn = -1;
            }
        }
        for j in 0..turn.groups.len {
            if ui.was_clicked(kui_ui::eid_index(id,30+j)) {
                st.brush = ActiveBrush { turn: i,anchor: j,to: j, .. };
                st.finish_brush(ui);
                return;
            }
        }
        for j in 0..turn.prompts.len {
            if ui.was_clicked(kui_ui::eid_index(id,40+j)) {
                if !st.ask(turn.prompts[j],RevenueChartSelection {},rm) { st.notify(4); }
                return;
            }
        }
        for j in 0..2 {
            let key = kui_ui::eid_index(id,50+j);
            let result = kui::copy_feedback(ui,key,if j == 0 { turn.text } else { SAMPLE_CSV },ui.was_clicked(key));
            if result > 0 {
                st.copied_turn = if j == 0 { i } else { -1 };
                st.event = if j == 0 { RevenueChatEvent.CopiedAnswer } else { RevenueChatEvent.DownloadedChart };
                st.event_turn = i;
                st.notify(1+j);
            } else if result < 0 { st.notify(3); }
        }
        if ui.was_clicked(kui_ui::eid_index(id,52)) {
            turn.liked = !turn.liked;
            st.event = RevenueChatEvent.LikedTurn;
            st.event_turn = i;
        }
        if ui.was_clicked(kui_ui::eid_index(id,53)) && !rm { turn.streaming = true; turn.started = now; ui.request_animation_frame(); }
    }
}


struct Amount {
    value: f64 = 0.0,
    digits: i64 = 0,
    prefix: const u8[:] = "",
    suffix: const u8[:] = "",
    numeric: bool = false,
}

fn kpi_amount(raw: const u8[:], period: i64) -> Amount {
    let s = trimmed(raw);
    var a = Amount {};
    if s.len == 0 { return a; }
    var lo = 0;
    var hi = s.len;
    if s[0] == '$' { lo = 1; a.prefix = "$"; }
    if s[0] == '+' { lo = 1; a.prefix = "+"; }
    if s[hi-1] == '%' { hi -= 1; a.suffix = "%"; }
    else if s[hi-1] == 'M' { hi -= 1; a.suffix = "M"; }
    else if s[hi-1] == 'K' { hi -= 1; a.suffix = "K"; }
    if hi <= lo { return a; }
    var clean: u8[..64] = [];
    var frac = false;
    for i in lo..hi {
        if s[i] == ',' { continue; }
        if clean.len == 64 { return a; }
        clean.push(s[i]);
        if frac { a.digits += 1; }
        if s[i] == '.' { frac = true; }
    }
    let v,ok = parse_flt(clean);
    if !ok || !is_finite(v) { return a; }
    a.numeric = true;
    a.value = v;
    if period == 2 { return a; }
    if a.suffix == "%" {
        a.value = max(0.1,v+(if period == 0 { -0.2 } else if period == 1 { -0.1 } else { 0.2 }));
    } else if a.prefix == "$" && a.suffix == "M" {
        if period == 3 { a.value = v*3.78; a.digits = 2; }
        else { a.value = round(v*1000.0*(if period == 0 { 0.088 } else { 0.34 })); a.digits = 0; a.suffix = "K"; }
    } else if a.prefix == "$" && a.suffix == "K" {
        a.value = max(1.0,round(v*(if period == 0 { 0.14 } else if period == 1 { 0.42 } else { 3.6 })));
        a.digits = 0;
    } else {
        a.value = max(1.0,v*(if period == 0 { 0.12 } else if period == 1 { 0.36 } else { 3.7 }));
    }
    a
}

fn button(ui: kui_ui::Ui&, id: u64, label: const u8[:], active: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let press = kui::pro_snappy(ui,kui_ui::eid_child(id,"press"),ui.is_pressed(id));
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).selected(active).cursor_pointer().focus_ring(p.focus)
        .aria_label(label).relative().top(0.5*press).rounded(8.0).hover_bg(p.hover).flex_row().items_center().justify_center()
}

fn kpi_card(st: const RevenueChatBlock&, ui: kui_ui::Ui&, turn: i64, id: u64, j: i64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let t .= st.turns[turn];
    let metric = t.kpis[j];
    let key = kui_ui::eid_index(id,10+j);
    let active = st.selected_turn == turn && st.selected_kpi == j;
    let selected = kui::pro_phase(ui,kui_ui::eid_child(key,"sel"),active,0.22,0.22);
    let dim = kui::pro_phase(ui,kui_ui::eid_child(key,"dim"),st.selected_turn == turn && !active,0.22,0.22);
    let period = if t.kind == RevenueChartKind.Trend { st.period_idx } else { 2 };
    let focused = t.focus.turn >= 0 && j == 0;
    let value = if focused { str(t.focus.label) } else { str(metric.value) };
    let change = if focused { str(t.focus.detail) } else { str(metric.change) };
    let a = kpi_amount(value,period);
    let number = kui_ui::eid_child(key,"val");
    let size: f32 = if kui_ui::measure_text_width(value,20.0) > w-26.0 { 15.0 } else { 20.0 };
    let label = if a.numeric { kui_series::roll(ui,number,a.value,a.digits,a.prefix,a.suffix,size,30.0) }
        else { kui::pro_swap_label(ui,number,value,size,p.ink,true) };
    button(ui,key,str(metric.label," ",value),active).w(w).h(90.0).flex_none().bg(p.card).border_1()
        .border_color(kui::pro_mix_color(p.line,p.blue.opacity(0.62),selected)).shadow_sm()
        .child(kui_ui::div(ui).w_full().flex_col().px_pad(13.0).gap(2.0).opacity(1.0-0.28*dim)
            .child(kui_ui::text_el(ui,metric.label).text_size(12.0).line_height(16.0).text_color(p.muted).truncate())
            .child(kui_ui::div(ui).h(30.0).flex_row().items_center().overflow_hidden().child(label))
            .child(kui_ui::text_el(ui,change).text_size(12.0).line_height(16.0).text_color(if metric.good { p.green_ink } else { p.red_ink }).truncate()))
}

fn kpi_strip(st: const RevenueChatBlock&, ui: kui_ui::Ui&, turn: i64, id: u64, w: f32, narrow: bool) -> kui_ui::El {
    let n = st.turns[turn].kpis.len;
    let gap: f32 = if narrow { 8.0 } else { 10.0 };
    let cols = min(n,max(1,((w+gap)/(if narrow { 138.0 } else { 160.0 })) as i64));
    var strip = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(gap);
    for j in 0..n {
        let span = if narrow && n == 3 { if j == 0 { 1 } else { min(2,cols) } } else { min(cols,n-(j/cols)*cols) };
        strip = strip.child(st.kpi_card(ui,turn,id,j,(w-(span-1)*gap)/span));
    }
    strip
}

fn animate(ui: kui_ui::Ui&, id: u64, v: f32, seconds: f32) -> f32 {
    let state .= ui.state_of(id);
    if !state.initialized { state.initialized = true; state.primary_slide.reset(v); }
    let rm = ui.reduced_motion || kui::disabled_motion();
    state.primary_slide.duration(v,seconds,rm);
    let value,moving = state.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    value
}

fn ask_bar(st: const RevenueChatBlock&, ui: kui_ui::Ui&, id: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let sel = st.selection_for_brush(st.brush);
    let text = str(sel.label," · ",sel.detail);
    let width = min(w-26.0,kui_ui::measure_text_width(text,12.0)+20.0);
    let wrap = width+258.0 > w;
    let badge = kui_ui::div(ui).h(23.0).w(width).px_pad(8.0).rounded(6.0).bg(p.accent_soft).flex_row().items_center()
        .child(kui_ui::text_el(ui,text).text_size(12.0).font_medium().text_color(p.blue).truncate());
    let go,_ = kui::pro_btn(ui,str(st.id_str,"-ask"),kui::tr(ui,"Ask","提问"),kui::ProBtnStyle.Primary,28.0);
    let cancel,_ = kui::pro_icon_btn(ui,str(st.id_str,"-cancel"),kui::ProIcon.Close,kui::tr(ui,"Clear selection","清除所选区间"),24.0);
    let input = kui::input_line(ui,st.followup,kui::tr(ui,"Ask about this selection…","针对所选区间提问…"),13.0,22.0,p.ink,p.muted,p.accent_soft);
    var tools = kui_ui::div(ui).flex_row().gap(8.0).items_center().child(input).child(go).child(cancel);
    var card = kui_ui::div(ui).w_full().px_pad(12.0).py_pad(8.0).gap(8.0).rounded(8.0)
        .bg(if p.dark { kui_ui::rgb(0x232327) } else { p.subtle }).border_1().border_color(p.blue.opacity(0.35));
    if wrap { card = card.flex_col(); tools = tools.w_full(); }
    else { card = card.flex_row().items_center(); tools = tools.flex_1().min_w_0(); }
    let key = kui_ui::eid_child(id,"ask-in");
    let t = kui::pro_phase(ui,key,true,0.20,0.16);
    card.opacity(t).relative().top(4.0*(1.0-t)).child(badge).child(tools)
}


fn dashed(pb: kui_ui::PathBuilder&, a: kgpui::Point, b: kgpui::Point, dash: f32, gap: f32) {
    let dx = b.x-a.x;
    let dy = b.y-a.y;
    let dist = max(0.001,sqrt(dx*dx+dy*dy));
    var offset: f32 = 0.0;
    while offset < dist {
        let start = offset/dist;
        let end = min(1.0,(offset+dash)/dist);
        kui_series::line_segment(pb,a.x+dx*start,a.y+dy*start,a.x+dx*end,a.y+dy*end);
        offset += dash+gap;
    }
}

fn dot(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, pt: kgpui::Point, alpha: f32, color: kgpui::Hsla, radius: f32) {
    let scale = 0.78+0.22*alpha;
    pb.reset();
    pb.add_circle(pt.x,pt.y,(radius+2.0)*scale,24);
    pb.fill_into(dl,kui::pro_palette().card.opacity(alpha));
    pb.reset();
    pb.add_circle(pt.x,pt.y,radius*scale,24);
    pb.fill_into(dl,color.opacity(color.a*alpha));
}

fn axis(data: const RevenueSeries&, period: i64, forecast: bool) -> f64, f64 {
    if forecast { return 60.0,160.0; }
    if period == 2 || data.current.len == 0 { return 50.0,150.0; }
    var lo = data.current[0];
    var hi = lo;
    for v in data.current { lo = min(lo,v); hi = max(hi,v); }
    for v in data.previous { lo = min(lo,v); hi = max(hi,v); }
    let margin = max(4.0,(hi-lo)*0.18);
    return max(0.0,floor(lo-margin)),ceil(hi+margin);
}

fn scrub(ui: kui_ui::Ui&, id: u64, selected: i64, n: i64) -> f32, f32, i64 {
    let state .= ui.state_of(kui_ui::eid_child(id,"scrub"));
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let goal = max(0,selected)*1.0/max(n-1,1);
    if !state.initialized {
        state.initialized = true;
        state.primary_slide = kui_ui::slide_snappy(goal);
        state.secondary_slide = kui_ui::slide_snappy(if selected >= 0 { 1.0 } else { 0.0 });
    }
    let old,_ = state.secondary_slide.value(rm);
    if selected >= 0 {
        state.int_val = selected;
        if old < 0.08 { state.primary_slide.reset(goal); } else { state.primary_slide.set(goal,rm); }
    }
    state.secondary_slide.set(if selected >= 0 { 1.0 } else { 0.0 },rm);
    let x,moving = state.primary_slide.value(rm);
    let alpha,fading = state.secondary_slide.value(rm);
    if moving || fading { ui.request_animation_frame(); }
    return kui_ui::clamp01(x),kui_ui::clamp01(alpha),min(n-1,max(0,state.int_val));
}

fn prior_color() -> kgpui::Hsla {
    if kui::pro_palette().dark { kgpui::white().opacity(0.34) } else { kgpui::hsla(0.0,0.0,0.0,0.28) }
}

fn plot_canvas(st: const RevenueChatBlock&, ui: kui_ui::Ui&, turn: i64, id: u64, data: const RevenueSeries&, w: f32,
    lo: f64, hi: f64, x: f32, alpha: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let t .= st.turns[turn];
    let forecast = t.kind == RevenueChartKind.Forecast;
    let n = data.current.len;
    let denom = max(1,n-1) as f32;
    let h: f32 = 152.0;
    let scale = kui_series::ChartScale { lo: lo,span: max(1.0,hi-lo),w: w,h: h,top: 0.0,floor_y: h };
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for j in 0..3 { kui_series::line_segment(pb,0.0,j*h*0.5,w,j*h*0.5); }
    pb.stroke_into(dl,1.0,p.line,false);
    if st.brush.turn == turn {
        let a = st.brush.anchor;
        let b = st.brush.to;
        let extra: f32 = if a == b { 12.0 } else { 0.0 };
        let start = max(0.0,min(a,b)*w/denom-extra);
        let end = min(w,max(a,b)*w/denom+extra);
        pb.reset();
        pb.add_rect(start,0.0,max(2.0,end-start),h);
        pb.fill_into(dl,if forecast { p.purple.opacity(0.12) } else { p.blue.opacity(0.11) });
        if !forecast {
            pb.reset();
            kui_series::line_segment(pb,start,0.0,start,h);
            kui_series::line_segment(pb,end,0.0,end,h);
            pb.stroke_into(dl,1.0,p.blue.opacity(0.58),false);
        }
    }
    var cur: f64[..32] = [];
    var prev: f64[..32] = [];
    for j in 0..n {
        let v = kui_ui::clamp01(((data.current[j]-lo)/scale.span) as f32);
        cur.push(lo+scale.span*animate(ui,kui_ui::eid_index(id,100+j),v,0.26));
        if j < data.previous.len {
            let old = kui_ui::clamp01(((data.previous[j]-lo)/scale.span) as f32);
            prev.push(lo+scale.span*animate(ui,kui_ui::eid_index(id,150+j),old,0.26));
        }
    }
    let boundary = if forecast { min(n-1,max(0,data.mark)) } else { n-1 };
    if forecast {
        if t.target > 0.0 {
            pb.reset();
            dashed(pb,scale.point_at(0.0,t.target),scale.point_at(1.0,t.target),4.0,4.0);
            pb.stroke_into(dl,1.1,p.amber.opacity(0.65),false);
        }
        let violet = kui_ui::to_rgba(p.purple.opacity(0.14));
        pb.reset();
        for i in (boundary+1)..n {
            let a = (i-1)/denom;
            let b = i/denom;
            let band = 4.0+(i-boundary)*1.6;
            let p0 = scale.point_at(a,cur[i-1]+band-1.6);
            let p1 = scale.point_at(b,cur[i]+band);
            let p2 = scale.point_at(b,cur[i]-band);
            let p3 = scale.point_at(a,cur[i-1]-band+1.6);
            dl.emit_tri(p0.x,p0.y,p1.x,p1.y,p2.x,p2.y,violet);
            dl.emit_tri(p0.x,p0.y,p2.x,p2.y,p3.x,p3.y,violet);
            dashed(pb,scale.point_at(a,cur[i-1]),scale.point_at(b,cur[i]),3.5,3.0);
        }
        pb.stroke_into(dl,1.6,p.purple,false);
    } else {
        pb.reset();
        for i in 1..prev.len {
            dashed(pb,scale.point_at((i-1)/denom,prev[i-1]),scale.point_at(i/denom,prev[i]),3.0,3.0);
        }
        pb.stroke_into(dl,1.25,prior_color(),false);
        let col = kui_ui::to_rgba(p.blue.opacity(0.20));
        let start = dl.vertices.len;
        for i in 1..n {
            let a = scale.point_at((i-1)/denom,cur[i-1]);
            let b = scale.point_at(i/denom,cur[i]);
            dl.emit_tri(a.x,a.y,b.x,b.y,b.x,h,col);
            dl.emit_tri(a.x,a.y,b.x,h,a.x,h,col);
        }
        for j in start..dl.vertices.len { dl.vertices[j].a *= kui_ui::clamp01(1.0-dl.vertices[j].y/h); }
    }
    pb.reset();
    for i in 0..(boundary+1) {
        let q = scale.point_at(i/denom,cur[i]);
        if i == 0 { pb.move_to(q); } else { pb.line_to(q); }
    }
    pb.stroke_into(dl,if forecast { 1.7 } else { 1.8 },p.blue,false);
    if alpha > 0.01 {
        pb.reset();
        kui_series::line_segment(pb,x*w,0.0,x*w,h);
        pb.stroke_into(dl,1.0,p.line_strong.opacity(p.line_strong.a*alpha),false);
        if prev.len > 0 { dot(dl,pb,scale.point_at(x,kui_series::sample(prev,x)),alpha,prior_color(),3.0); }
        dot(dl,pb,scale.point_at(x,kui_series::sample(cur,x)),alpha,if x*denom > boundary+0.01 { p.purple } else { p.blue },4.0);
    }
    kui_ui::canvas_el(ui,w,h,dl.vertices)
}

fn tip_row(ui: kui_ui::Ui&, label: const u8[:], value: f64, color: kgpui::Hsla, line: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).w_full().h(19.0).flex_row().gap(6.0).items_center()
        .child(kui_ui::div(ui).w(7.0).h(if line { 2.0 } else { 7.0 }).rounded(2.0).bg(color))
        .child(kui_ui::text_el(ui,label).text_size(12.0).text_color(p.text).flex_1())
        .child(kui_ui::text_el(ui,dollars_k(value)).text_size(12.0).font_medium().text_color(p.strong))
}

fn plot_tip(ui: kui_ui::Ui&, data: const RevenueSeries&, forecast: bool, i: i64, x: f32, alpha: f32, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let future = forecast && i > data.mark;
    let size: f32 = if forecast { 148.0 } else { 152.0 };
    let left = max(4.0,min(x*w-size*0.5,w-size-4.0));
    let label = if !forecast { kui::tr(ui,"This year","今年") } else if future { kui::tr(ui,"Forecast","预测") } else { kui::tr(ui,"Actual","实际") };
    var tip = kui_ui::div(ui).absolute().left(left).top(-4.0*alpha).opacity(alpha).w(size-8.0).px_pad(10.0).py_pad(7.0)
        .rounded(8.0).bg(if p.dark { kui_ui::rgb(0x252528) } else { p.card }).border_1().border_color(p.line_strong)
        .shadow_md().flex_col().gap(4.0)
        .child(kui_ui::text_el(ui,data.labels[i]).text_size(12.5).line_height(20.0).font_medium().text_color(p.strong))
        .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
        .child(tip_row(ui,label,data.current[i],if future { p.purple } else { p.blue },false));
    if !forecast { tip = tip.child(tip_row(ui,kui::tr(ui,"Last year","去年"),data.previous[i],prior_color(),true)); }
    tip
}


fn legend(ui: kui_ui::Ui&, text: const u8[:], color: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).flex_row().items_center().gap(5.0)
        .child(kui_ui::div(ui).w(9.0).h(2.5).rounded(1.5).bg(color))
        .child(kui_ui::text_el(ui,text).text_size(11.5).text_color(kui::pro_palette().muted).whitespace_nowrap())
}

fn periods(st: const RevenueChatBlock&, ui: kui_ui::Ui&, id: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let track = kui_ui::eid_child(id,"periods");
    let sel = kui_ui::eid_index(id,20+st.period_idx);
    var strip = kui_ui::div(ui).id_u64(track).relative().h(24.0).rounded(7.0).bg(p.chip).p(2.0).flex_row().items_center().gap(1.0)
        .child(kui::pro_pill_indicator(ui,track,sel,5.0,if p.dark { kui_ui::rgb(0x343438) } else { p.card },p.line,false));
    for i in 0..4 {
        let label = period_key(i);
        let key = kui_ui::eid_index(id,20+i);
        strip = strip.child(button(ui,key,label,key == sel).role(kgpui::Role.Tab).h(20.0).px_pad(6.0)
            .child(kui_ui::text_el(ui,label).text_size(11.0).font_medium().whitespace_nowrap().text_color(if key == sel { p.strong } else { p.muted })));
    }
    strip
}

fn line_chart(st: const RevenueChatBlock&, ui: kui_ui::Ui&, turn: i64, id: u64, w: f32, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let t .= st.turns[turn];
    let fc = t.kind == RevenueChartKind.Forecast;
    let data = t.series_for_period(st.period_idx);
    let n = data.labels.len;
    if n < 2 { return kui_ui::div(ui); }
    let lo,hi = axis(data,st.period_idx,fc);
    let inset: f32 = if narrow { 10.0 } else { 14.0 };
    let inner = w-2.0*inset-2.0;
    let selected = st.brush.turn == turn;
    let point = if selected { -1 } else if st.hover_turn == turn { min(n-1,st.keyboard_point) } else if fc { -1 } else { data.mark };
    let x,alpha,i = scrub(ui,id,point,n);
    let axis_w = max(27.0,ceil(kui_ui::measure_text_width(dollars_k(hi),11.0)));
    let plot_w = max(10.0,inner-axis_w-10.0);
    var plot = kui_ui::div(ui).id_u64(kui_ui::eid_child(id,"plot")).aria_label(t.caption).cursor_pointer()
        .relative().w(plot_w).h(152.0).flex_none().child(st.plot_canvas(ui,turn,id,data,plot_w,lo,hi,x,alpha));
    if alpha > 0.01 { plot = plot.child(plot_tip(ui,data,fc,i,x,alpha,plot_w)); }
    var yaxis = kui_ui::div(ui).h(152.0).w(axis_w).flex_none().flex_col().items_end().justify_between();
    var xaxis = kui_ui::div(ui).w_full().h(18.0).flex_row().items_center().justify_between();
    for j in 0..3 {
        let label = data.labels[if j == 0 { 0 } else if j == 1 { n/2 } else { n-1 }];
        yaxis = yaxis.child(kui_ui::text_el(ui,dollars_k(hi-j*0.5*(hi-lo))).text_size(11.0).line_height(17.0).text_color(p.muted).whitespace_nowrap());
        xaxis = xaxis.child(kui_ui::text_el(ui,label).text_size(11.0).text_color(p.muted).whitespace_nowrap());
    }
    let body = kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0).child(yaxis)
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(8.0).child(plot).child(xaxis));
    var legends = kui_ui::div(ui).flex_row().items_center().gap(10.0).flex_wrap()
        .child(legend(ui,if fc { kui::tr(ui,"Actual","实际") } else { kui::tr(ui,"This year","今年") },p.blue))
        .child(legend(ui,if fc { kui::tr(ui,"Forecast (p80)","预测区间") } else { kui::tr(ui,"Last year","去年") },if fc { p.purple } else { prior_color() }));
    if !fc { legends = legends.child(st.periods(ui,id)); }
    var head = kui_ui::div(ui).w_full().gap(8.0);
    var caption = kui_ui::text_el(ui,t.caption).text_size(if fc { 12.5 } else { 12.0 }).line_height(19.0).text_color(p.muted).truncate();
    if inner < (if fc { 505.0 } else { 474.0 }) { head = head.flex_col(); caption = caption.w_full(); }
    else { head = head.flex_row().items_center().justify_between(); caption = caption.flex_1().min_w_0(); legends = legends.flex_none(); }
    var card = kui_ui::div(ui).id_u64(kui_ui::eid_child(id,"chart")).w_full().flex_none().px_pad(inset).pt(if fc { 14.0 } else { 13.0 }).pb(10.0)
        .bg(p.card).rounded(8.0).border_1().border_color(p.line).shadow_sm().flex_col().gap(10.0).child(head.child(caption).child(legends));
    if selected && st.brush.open { card = card.child(st.ask_bar(ui,id,inner)); }
    else { let _ = kui::pro_phase(ui,kui_ui::eid_child(id,"ask-in"),false,0.20,0.16); }
    card = card.child(body);
    if !fc {
        card = card.child(kui_ui::text_el(ui,kui::tr(ui,"Drag across the chart to ask about those weeks","横向拖动图表区间即可针对所选周追问"))
            .text_size(12.0).line_height(19.0).text_color(p.faint));
    }
    card
}

fn split_legend(ui: kui_ui::Ui&, id: u64, totals: const RevenueSplitPart[:], sum: f64) -> kui_ui::El {
    let p = kui::pro_palette();
    let colors = [p.blue,p.purple,p.teal,p.amber];
    var legend_row = kui_ui::div(ui).w_full().pt(10.0).border_t_1().border_color(p.line_soft).flex_row().flex_wrap().gap(12.0);
    var j = 0;
    while j < totals.len {
        let part = totals[j];
        let ratio = part.value/max(0.001,sum);
        let f = animate(ui,kui_ui::eid_index(id,220+j),max(0.04,ratio) as f32,0.26);
        legend_row = legend_row.child(kui_ui::div(ui).flex_1().min_w(130.0).flex_row().gap(7.0).items_center()
            .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(colors[j%4]))
            .child(kui_ui::text_el(ui,part.name).flex_1().min_w_0().truncate().text_size(12.0).line_height(19.0).text_color(p.text))
            .child(kui::pro_spring_bar(ui,f,colors[j%4],4.0).w(44.0))
            .child(kui_ui::text_el(ui,str(round(ratio*100.0) as i64,"%")).text_size(12.0).font_medium().text_color(p.ink)));
        j += 1;
    }
    legend_row
}

fn split_chart(st: const RevenueChatBlock&, ui: kui_ui::Ui&, turn: i64, id: u64, w: f32, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let colors = [p.blue,p.purple,p.teal,p.amber];
    let t .= st.turns[turn];
    let sum = t.grand_total();
    var peak: f64 = 1.0;
    var totals: RevenueSplitPart[..48] = [];
    for bar in t.groups {
        peak = max(peak,bar.total());
        for part in bar.parts {
            var found = false;
            for j in 0..totals.len {
                if totals[j].name == part.name { totals[j].value += part.value; found = true; break; }
            }
            if !found { totals.push(part); }
        }
    }
    let inset: f32 = if narrow { 12.0 } else { 18.0 };
    let inner = w-2.0*inset-2.0;
    let million = sum >= 1000000.0;
    var head = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(8.0)
        .child(kui_ui::text_el(ui,t.caption).text_size(13.0).line_height(20.0).text_color(p.text))
        .child(kui_series::roll(ui,kui_ui::eid_child(id,"total"),sum/(if million { 1000000.0 } else { 1000.0 }),
            if million { 2 } else if sum >= 10000.0 { 0 } else { 1 },"$",if million { "M" } else { "K" },13.0,20.0));
    if t.baseline > 0.0 {
        let pct = (sum-t.baseline)*100.0/t.baseline;
        let label = str(signed_percent(pct),if t.since.len > 0 { " vs. " } else { "" },t.since);
        head = head.child(kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(if pct >= 0.0 { p.green_soft } else { p.red_soft }).flex_row().items_center()
            .child(kui_ui::text_el(ui,label).text_size(11.5).text_color(if pct >= 0.0 { p.green_ink } else { p.red_ink })));
    }
    var bars = kui_ui::div(ui).w_full().h(164.0).pb(6.0).border_b_1().border_color(p.line).flex_row().items_end().gap(10.0);
    var labels = kui_ui::div(ui).w_full().flex_row().gap(10.0);
    let picked = if st.brush.turn == turn { st.brush.anchor } else { -1 };
    for j in 0..t.groups.len {
        let bar .= t.groups[j];
        let total = bar.total();
        let key = kui_ui::eid_index(id,30+j);
        let amount = animate(ui,kui_ui::eid_child(key,"height"),max(0.06,total/peak) as f32*132.0,0.30);
        let dim = kui::pro_phase(ui,kui_ui::eid_child(key,"dim"),picked >= 0 && picked != j,0.22,0.22);
        var stack = kui_ui::div(ui).w_full().max_w(64.0).h(max(8.0,amount)).rounded(7.0).overflow_hidden().flex_col().gap(1.5);
        if j == picked { stack = stack.border_2().border_color(p.blue); }
        for k in 0..bar.parts.len {
            let share = if total > 0.0 { max(0.05,bar.parts[k].value/total) } else { 0.33 };
            stack = stack.child(kui_ui::div(ui).w_full().h_pct(share as f32).bg(colors[k%4]));
        }
        bars = bars.child(button(ui,key,bar.name,j == picked).flex_1().min_w_0().h_full().px_pad(4.0).flex_col().justify_end().gap(6.0).opacity(1.0-dim*0.44)
            .child(kui_ui::text_el(ui,compact_dollars(total)).text_size(11.5).line_height(18.0).font_medium().text_color(p.ink)).child(stack));
        labels = labels.child(kui_ui::text_el(ui,bar.name).flex_1().min_w_0().text_center().truncate().text_size(12.0).line_height(19.0).text_color(p.text));
    }
    var card = kui_ui::div(ui).id_u64(kui_ui::eid_child(id,"chart")).w_full().px_pad(inset).pt(16.0).pb(14.0).gap(12.0)
        .rounded(8.0).border_1().border_color(p.line).bg(p.card).shadow_sm().flex_col().child(head);
    if picked >= 0 && st.brush.open { card = card.child(st.ask_bar(ui,id,inner)); }
    else { let _ = kui::pro_phase(ui,kui_ui::eid_child(id,"ask-in"),false,0.20,0.16); }
    card = card.child(bars).child(labels);
    if totals.len > 0 { card = card.child(split_legend(ui,id,totals,sum)); }
    kui_ui::div(ui).w_full().flex_col().gap(6.0).child(card)
        .child(kui_ui::text_el(ui,kui::tr(ui,"Click a bar to ask about that segment","点击任一柱条即可针对该区域追问"))
            .ml(2.0).text_size(12.0).line_height(19.0).text_color(p.faint))
}


let LIKE_SVG: const u8[:] = "<path d=\"M7 11V19C7 19.5523 6.55228 20 6 20H4C3.44772 20 3 19.5523 3 19V12C3 11.4477 3.44772 11 4 11H7ZM7 11L10.6 4.7C11.1 3.8 12.3 3.6 13.1 4.2C13.7 4.7 13.9 5.5 13.7 6.3L12.8 10H18.4C19.8 10 20.8 11.3 20.4 12.7L18.9 18.2C18.6 19.3 17.6 20 16.5 20H9C7.9 20 7 19.1 7 18\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

fn answer_tools(st: const RevenueChatBlock&, ui: kui_ui::Ui&, turn: i64, id: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let t .= st.turns[turn];
    var sources = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_wrap();
    if t.sources.len > 0 { sources = sources.child(kui_ui::text_el(ui,kui::tr(ui,"From","数据来自")).text_size(12.0).text_color(p.muted)); }
    for name in t.sources {
        let mark,ok = kui::infer_app_brand(name);
        var badge = kui_ui::div(ui).h(21.0).px_pad(6.0).rounded(5.0).bg(p.chip).border_1().border_color(p.line_soft).flex_row().items_center().gap(5.0);
        if ok { badge = badge.child(kui::brand_mark_el(ui,mark,11.5,p.text)); }
        sources = sources.child(badge.child(kui_ui::text_el(ui,name).text_size(12.0).text_color(p.text)));
    }
    let icons = [if st.copied_turn == turn { kui::ProIcon.Check } else { kui::ProIcon.Copy },kui::ProIcon.Download,kui::ProIcon.Check,kui::ProIcon.Refresh];
    let labels = [kui::tr(ui,"Copy answer","复制回答"),kui::tr(ui,"Download chart","导出图表数据"),kui::tr(ui,"Good answer","有帮助"),kui::tr(ui,"Try again","重新生成")];
    var actions = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    for j in 0..4 {
        let liked = j == 2 && t.liked;
        let icon = if j == 2 { kui_ui::svg_el(ui,LIKE_SVG,14.0,24.0,if liked { p.blue } else { p.text }) }
            else { kui::pro_icon(ui,icons[j],14.0,p.text) };
        var item = button(ui,kui_ui::eid_index(id,50+j),labels[j],liked).size(28.0).child(icon);
        if liked { item = item.bg(p.accent_soft); }
        actions = actions.child(item);
    }
    kui_ui::div(ui).w_full().flex_row().items_center().flex_wrap().justify_between().gap(8.0).child(sources).child(actions)
}

fn render_turn(st: const RevenueChatBlock&, ui: kui_ui::Ui&, base: u64, index: i64, width: f32, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let t .= st.turns[index];
    let id = kui_ui::eid_index(base,1+index);
    let rm = kui::disabled_motion() || ui.reduced_motion;
    if t.is_user {
        var row = kui_ui::div(ui).id_u64(id).w_full().flex_none().flex_col().gap(4.0).items_end();
        if t.focus.turn >= 0 {
            row = row.child(kui_ui::div(ui).max_w(width*0.84).px_pad(10.0).py_pad(3.0).rounded(8.0).bg(p.accent_soft).relative()
                .child(kui_ui::div(ui).absolute().left(0.0).top(0.0).bottom(0.0).w(2.0).bg(p.blue))
                .child(kui_ui::text_el(ui,str(t.focus.label," · ",t.focus.detail)).text_size(12.0).line_height(19.0).text_color(p.text)));
        }
        var alpha: f32 = 1.0;
        if index > 0 && !rm {
            let key = kui_ui::eid_child(id,"entry");
            if !ui.state_of(key).initialized { let _ = kui::pro_phase(ui,key,false,0.24,0.24); }
            alpha = kui::pro_phase(ui,key,true,0.24,0.24);
        }
        return row.relative().top(6.0*(1.0-alpha)).opacity(alpha)
            .child(kui_ui::div(ui).max_w(width*0.82).px_pad(14.0).py_pad(9.0).rounded(8.0).bg(p.chip)
                .child(kui_ui::text_el(ui,t.text).text_size(14.0).line_height(21.0).text_color(p.ink)));
    }
    let end = t.stream_end(kui_ui::now_secs());
    let waiting = t.streaming && end == 0;
    let w = if narrow && !waiting { width } else { width-32.0 };
    var row = kui_ui::div(ui).id_u64(id).w_full().flex_none().flex_row().items_start().gap(12.0);
    if !narrow || waiting { row = row.child(kui::pro_agent_avatar(ui,"claude",20.0).mt(2.0)); }
    if waiting {
        let msg = kui::tr(ui,"Reading Stripe and HubSpot…","正在读取 Stripe 与 HubSpot 数据…");
        return row.child(kui::pro_shimmer_text(ui,kui_ui::eid_child(id,"shimmer"),msg,p.muted,p.ink,13.0,22.0));
    }
    let text = if t.streaming { str(t.text[0..end],"▍") } else { str(t.text) };
    var body = kui_ui::div(ui).w(w).flex_none().flex_col().gap(14.0)
        .child(kui_ui::text_el(ui,text).w_full().text_size(14.0).line_height(22.0).text_color(p.ink));
    if t.streaming { return row.child(body); }
    if t.kpis.len > 0 { body = body.child(st.kpi_strip(ui,index,id,w,narrow)); }
    if t.kind == RevenueChartKind.Split { body = body.child(st.split_chart(ui,index,id,w,narrow)); }
    else if t.kind != RevenueChartKind.None { body = body.child(st.line_chart(ui,index,id,w,narrow)); }
    body = body.child(st.answer_tools(ui,index,id));
    if t.prompts.len > 0 {
        var prompts = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for j in 0..t.prompts.len {
            let label = t.prompts[j];
            prompts = prompts.child(button(ui,kui_ui::eid_index(id,40+j),label).h(31.0).pl(12.0).pr(10.0).gap(6.0).bg(p.card)
                .border_1().border_color(p.line).shadow_sm().flex_none()
                .child(kui_ui::text_el(ui,label).text_size(13.0).text_color(p.text).whitespace_nowrap())
                .child(kui::pro_icon(ui,kui::ProIcon.ExternalArrow,12.5,p.muted)));
        }
        body = body.child(prompts);
    }
    row.child(body)
}

fn compose(st: const RevenueChatBlock&, ui: kui_ui::Ui&, base: u64, w: f32, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let active = trimmed(st.composer.value).len > 0 && !st.loading;
    let t = kui::pro_phase(ui,kui_ui::eid_child(base,"ready"),active,0.18,0.18);
    let send = button(ui,kui_ui::eid_child(base,"send"),kui::tr(ui,"Send question","发送问题")).size(28.0).disabled(!active)
        .bg(kui::pro_mix_color(p.chip,p.primary,t)).child(kui::pro_icon(ui,kui::ProIcon.ArrowUp,14.0,kui::pro_mix_color(p.muted,p.on_primary,t)));
    var attach = button(ui,kui_ui::eid_child(base,"attach"),kui::tr(ui,"Add data context","添加数据上下文"),st.attached_context).size(28.0)
        .child(kui::pro_icon(ui,kui::ProIcon.Plus,14.0,p.text));
    if st.attached_context { attach = attach.bg(p.accent_soft); }
    let lbl = approval_label(ui,st.approval_policy);
    var policy = button(ui,kui_ui::eid_child(base,"policy"),lbl).h(28.0).px_pad(8.0).gap(6.0)
        .child(kui_ui::svg_el(ui,SVG_HAND_APPROVAL,14.0,24.0,p.text));
    if !narrow { policy = policy.child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"policy-label"),lbl,12.5,p.muted)); }
    let model = composer_model_name(st.model_index);
    let choose = button(ui,kui_ui::eid_child(base,"model"),model).h(28.0).px_pad(8.0).gap(4.0)
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"model-label"),model,12.5,p.ink))
        .child(kui::pro_icon(ui,kui::ProIcon.ChevronDown,12.0,p.muted));
    var mic = button(ui,kui_ui::eid_child(base,"mic"),kui::tr(ui,"Voice dictation","语音输入"),st.recording).size(28.0)
        .child(kui::pro_icon(ui,kui::ProIcon.Mic,14.0,if st.recording { p.blue } else { p.text }));
    if st.recording { mic = mic.bg(p.accent_soft); }
    let footer = kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0).child(attach).child(policy).child(kui_ui::div(ui).flex_1())
        .child(choose).child(mic).child(send);
    let file = kui_ui::div(ui).h(22.0).flex_row().items_center().child(kui_ui::div(ui).h(22.0).px_pad(8.0).rounded(6.0).bg(p.chip)
        .flex_row().items_center().gap(5.0).child(kui::pro_icon(ui,kui::ProIcon.Database,12.0,p.blue))
        .child(kui_ui::text_el(ui,"stripe.q3_settled_mrr.csv").text_size(12.0).text_color(p.text)));
    let fold = kui::pro_phase(ui,kui_ui::eid_child(base,"attached"),st.attached_context,0.22,0.22);
    let hint = kui::tr(ui,"Ask about revenue, customers or plans...","询问营收趋势、客户留存或订阅方案…");
    let editor = kui_ui::div(ui).w_full().h(26.0).px_pad(2.0).flex_row().items_center()
        .child(kui::input_line(ui,st.composer,hint,13.5,26.0,p.ink,p.muted,p.accent_soft));
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"compose")).w(w).flex_none().flex_col().gap(10.0).px_pad(12.0).pt(12.0).pb(10.0)
        .rounded(8.0).bg(p.card).shadow_sm().border_1()
        .border_color(if ui.is_focus_visible(st.composer.id) { p.focus } else if ui.is_focused(st.composer.id) { p.line_strong } else { p.line })
        .child(kui::pro_fold(ui,kui_ui::eid_child(base,"attached-file"),fold,22.0,file)).child(editor).child(footer)
}

fn render(st: RevenueChatBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    let p = kui::pro_palette();
    let measured = ui.bounds_of(base).size.width;
    let width = if measured > 10.0 && measured <= ui.viewport_w { measured } else { ui.viewport_w };
    if measured <= 10.0 { ui.request_animation_frame(); }
    let narrow = width < 560.0;
    let w = min(width,760.0)-(if narrow { 24.0 } else { 48.0 });
    let rm = kui::disabled_motion() || ui.reduced_motion;
    st.update(ui,base);
    let scroll = kui_ui::eid_child(base,"thread");
    if st.scroll_to_end { ui.state_of(scroll).scroll_y = 100000.0; st.scroll_to_end = false; }
    if !rm && (st.loading || st.recording) { ui.request_animation_frame(); }
    var body = kui_ui::div(ui).w(w).flex_none().flex_col().pt(if narrow { 20.0 } else { 28.0 }).pb(20.0).gap(26.0);
    if st.loading {
        let alpha = if rm { 1.0 } else { (0.72+0.28*sin(kui_ui::now_secs()*4.488)) as f32 };
        var cards = kui_ui::div(ui).w_full().flex_row().gap(10.0);
        for i in 0..3 { cards = cards.child(kui::pro_skeleton_bar(ui,min(160.0,(w-20.0)/3.0),68.0)); }
        body = body.gap(16.0).opacity(alpha)
            .child(kui_ui::div(ui).w_full().flex_row().justify_end().child(kui::pro_skeleton_bar(ui,min(220.0,w),36.0)))
            .child(kui::pro_skeleton_bar(ui,min(340.0,w),16.0)).child(cards).child(kui::pro_skeleton_bar(ui,min(480.0,w),180.0));
    } else if st.empty || st.turns.len == 0 {
        let label = kui::tr(ui,"How did revenue develop last quarter?","上季度营收表现如何？");
        body = body.items_center().child(kui::pro_empty_state(ui,kui::ProIcon.UsageChart,
            kui::tr(ui,"Ask about revenue, MRR, or cohorts","开始探索营收、MRR 与留存趋势"),
            kui::tr(ui,"Answers combine Stripe and HubSpot numbers into KPI cards and brushable charts.","回答将自动汇总 Stripe 与 HubSpot 指标并生成可框选追问的交互图表。")))
            .child(button(ui,kui_ui::eid_child(base,"starter"),label).h(32.0).px_pad(12.0).bg(p.primary)
                .child(kui_ui::text_el(ui,label).text_size(13.0).text_color(p.on_primary)));
    } else {
        for i in 0..st.turns.len { body = body.child(st.render_turn(ui,base,i,w,narrow)); }
    }
    let mode = if st.loading { 0 } else if st.empty || st.turns.len == 0 { 1 } else { 2 };
    let thread = kui_ui::div(ui).id_u64(scroll).w_full().min_h(444.0).max_h(max(444.0,ui.viewport_h-116.0))
        .overflow_y_scroll().flex_col().items_center()
        .child(kui::pro_view_transition(ui,kui_ui::eid_child(base,"mode"),mode,body).items_center().flex_none());
    var root = kui_ui::div(ui).id_u64(base).w_full().relative().flex_none().flex_col().items_center().pb(18.0)
        .child(thread).child(st.compose(ui,base,w,narrow));
    if st.toast_code > 0 {
        let message = if st.toast_code == 1 { kui::tr(ui,"Copied answer","已复制分析回答") }
            else if st.toast_code == 2 { kui::tr(ui,"Copied chart CSV","已复制图表 CSV") }
            else if st.toast_code == 3 { kui::tr(ui,"Copy failed","复制失败") }
            else { kui::tr(ui,"Conversation is full","已达对话条数上限") };
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.timer,message));
    }
    root
}

var previews: RevenueChatBlock[24] = [RevenueChatBlock { id_str: "revenue-chat", .. };24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:revenue-chat:session") { st = new(); }
    st.render(ui)
}
