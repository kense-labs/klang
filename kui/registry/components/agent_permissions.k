// AgentPermissions — Autonomous agent permission presets (Careful, Balanced, Hands-off),
// connected apps, per-action capability rules, spending limits, and locked red lines.
// Source-to-source pure-K port of KUI registry/src/components/agent_permissions.rs.

namespace kui_agent_permissions;

import std;
import math;
import engine.motion;
import engine.text;
import engine.geom;
import primitives.field;
import primitives.family;
import kgpui;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const SVG_CAREFUL: const u8[:] = "<path d=\"M18.7088 3.49534C16.8165 2.55382 14.5009 2 12 2C9.4991 2 7.1835 2.55382 5.29116 3.49534C4.36318 3.95706 3.89919 4.18792 3.4496 4.91378C3 5.63965 3 6.34248 3 7.74814V11.2371C3 16.9205 7.54236 20.0804 10.173 21.4338C10.9067 21.8113 11.2735 22 12 22C12.7265 22 13.0933 21.8113 13.8269 21.4338C16.4576 20.0804 21 16.9205 21 11.2371L21 7.74814C21 6.34249 21 5.63966 20.5504 4.91378C20.1008 4.18791 19.6368 3.95706 18.7088 3.49534Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M9 11.5C9 11.5 10.4079 11.7519 11 13.5C11 13.5 12.5 10.5 15 9.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_BALANCED: const u8[:] = "<circle cx=\"12\" cy=\"5\" r=\"2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M10 5H4M14 5H20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 21H7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 7V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M16 14L18.5 8H19.5L22 14C22 15.6569 20.6569 17 19 17C17.3431 17 16 15.6569 16 14ZM22 14H16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M2 14L4.5 8H5.5L8 14C8 15.6569 6.65685 17 5 17C3.34315 17 2 15.6569 2 14ZM8 14H2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_REFUND: const u8[:] = "<path d=\"M14.4998 14.001C14.4998 15.3817 13.3805 16.501 11.9998 16.501C10.619 16.501 9.49976 15.3817 9.49976 14.001C9.49976 12.6203 10.619 11.501 11.9998 11.501C13.3805 11.501 14.4998 12.6203 14.4998 14.001Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 7.00293C18.9452 7.08767 20.3228 7.40675 21.1329 7.6578C21.6756 7.82599 22 8.34037 22 8.90853V18.6833C22 19.7984 20.7719 20.6375 19.6762 20.4305C18.7361 20.253 17.5107 20.1104 16 20.1104C11.2491 20.1104 10.1096 21.9161 3.1448 20.3802C2.47265 20.232 2 19.6275 2 18.9392V8.92217C2 7.94632 2.92079 7.23467 3.87798 7.42461C5.31598 7.70997 6.49012 7.8435 7.5 7.87953\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M2 11.001C3.95133 11.001 5.70483 9.40605 5.92901 7.75514M18.5005 7.50098C18.5005 9.54062 20.2655 11.47 22 11.47M22 17.001C20.1009 17.001 18.2601 18.3112 18.102 20.0993M6.00049 20.4971C6.00049 18.2879 4.20963 16.4971 2.00049 16.4971\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 8.50098L12 3.00098M12 8.50098C12.7002 8.50098 14.5 6.00098 14.5 6.00098M12 8.50098C11.2998 8.50098 9.5 6.00098 9.5 6.00098\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_PRICE_TAG: const u8[:] = "<circle cx=\"17.5\" cy=\"6.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M2.77423 11.1439C1.77108 12.2643 1.7495 13.9546 2.67016 15.1437C4.49711 17.5033 6.49674 19.5029 8.85633 21.3298C10.0454 22.2505 11.7357 22.2289 12.8561 21.2258C15.8979 18.5022 18.6835 15.6559 21.3719 12.5279C21.6377 12.2187 21.8039 11.8397 21.8412 11.4336C22.0062 9.63798 22.3452 4.46467 20.9403 3.05974C19.5353 1.65481 14.362 1.99377 12.5664 2.15876C12.1603 2.19608 11.7813 2.36233 11.472 2.62811C8.34412 5.31646 5.49781 8.10211 2.77423 11.1439Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7.00002 14.0002L10 17.0002\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";


enum AutonomyPreset {
    Cautious,
    Balanced,
    HandsOff,
}

enum PermissionLevel {
    Allow,
    Ask,
    Never,
}

enum PermissionRuleKind {
    Read,
    Write,
    Risky,
}

enum PermissionActionIcon {
    Eye,
    Refund,
    PriceTag,
    Mail,
    Thread,
    Trash,
    Code,
    GitBranch,
    Folder,
    Link,
    Calendar,
    Globe,
    CreditCard,
    Shield,
}

enum PermissionEventOutcome {
    Done,
    Approved,
    Declined,
    Blocked,
}

struct ConnectedApp {
    id: const u8[:],
    name: const u8[:],
    account: const u8[:] = "",
    icon: kui::ProIcon = kui::ProIcon.Globe,
    has_icon: bool = false,
}
fn app(id:const u8[:],name:const u8[:]) -> ConnectedApp { ConnectedApp {id:id,name:name} }
fn with_account(a:ConnectedApp,account:const u8[:]) -> ConnectedApp { ConnectedApp {account:account,..a} }
fn with_icon(a:ConnectedApp,icon:kui::ProIcon) -> ConnectedApp { ConnectedApp {icon:icon,has_icon:true,..a} }

struct PermissionLimit {
    value: u64 = 0,
    unit: const u8[:] = "",
}
struct PermissionRecentEvent {
    what: const u8[:],
    action: const u8[:],
    outcome: PermissionEventOutcome,
    at: const u8[:],
}
struct PermissionRule {
    id: const u8[:],
    app: const u8[:],
    action: const u8[:],
    kind: PermissionRuleKind,
    level: PermissionLevel,
    default_level: PermissionLevel,
    detail: const u8[:] = "",
    icon: PermissionActionIcon = PermissionActionIcon.Eye,
    locked: bool = false,
    has_limit: bool = false,
    limit: PermissionLimit = PermissionLimit {},
    recent: PermissionRecentEvent[..12] = [],
}

fn rule(id:const u8[:],app_id:const u8[:],name:const u8[:],kind:PermissionRuleKind,level:PermissionLevel) -> PermissionRule {
    PermissionRule {id:id,app:app_id,action:name,kind:kind,level:level,default_level:level}
}
fn with_detail(r:PermissionRule,value:const u8[:]) -> PermissionRule { PermissionRule {detail:value,..r} }
fn with_icon(r:PermissionRule,icon:PermissionActionIcon) -> PermissionRule { PermissionRule {icon:icon,..r} }
fn with_locked(r:PermissionRule,locked:bool) -> PermissionRule {
    if locked && r.level == PermissionLevel.Allow {
        return PermissionRule {locked:true,level:PermissionLevel.Ask,default_level:PermissionLevel.Ask,..r};
    }
    PermissionRule {locked:locked,..r}
}
fn with_limit(r:PermissionRule,value:u64,unit:const u8[:]) -> PermissionRule {
    PermissionRule {has_limit:true,limit:PermissionLimit {value:value,unit:unit},..r}
}
fn with_recent(r:PermissionRule,events:PermissionRecentEvent[..12]) -> PermissionRule { PermissionRule {recent:events,..r} }

enum AgentPermissionsEvent { Change, Preset, SelectApp, Connect, Navigate }
struct Event {
    kind: AgentPermissionsEvent,
    id: const u8[:] = "",
    index: i64 = -1,
    level: PermissionLevel = PermissionLevel.Ask,
    limit: PermissionLimit = PermissionLimit {},
    preset: AutonomyPreset = AutonomyPreset.Balanced,
}

enum Menu { None, Group, Rule, RedLine }
struct AgentPermissionsScreen {
    id_str: const u8[:] = "agent-permissions",
    shell: kui::AppShell = kui::AppShell {id_str:"permission-shell",preset:kui::AppShellPreset.Agent,workspace_idx:1,active_nav:7,sidebar_width:272.0,panel_width:360.0,side_cards:false},
    workspace: const u8[:] = "Fieldwork",
    user_name: const u8[:] = "Alex Morgan",
    email: const u8[:] = "alex@fieldwork.co",
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    apps: ConnectedApp[..64] = [],
    rules: PermissionRule[..128] = [],
    selected_app: const u8[:] = "stripe",
    last_preset: AutonomyPreset = AutonomyPreset.Balanced,
    menu: Menu = Menu.None,
    menu_id: u64 = 0,
    editing_limit: i64 = -1,
    limit_editor: kui::Field = kui::Field {placeholder:"50",height:24.0},
    search_open: bool = false,
    search: kui::Field = kui::Field {height:28.0},
    boot: f64 = -1.0,
    bar_start: f64 = -1.0,
    previous: f32[3] = [0.0,0.0,0.0],
    events: Event[..132] = [],
}

fn new(id:const u8[:] = "agent-permissions") -> AgentPermissionsScreen {
    AgentPermissionsScreen {id_str:id,apps:default_connected_apps(),rules:default_permission_rules()}
}
fn with_apps(s:AgentPermissionsScreen,apps:ConnectedApp[..64]) -> AgentPermissionsScreen {
    AgentPermissionsScreen {apps:apps,..s}
}
fn with_rules(s:AgentPermissionsScreen,rules:PermissionRule[..128]) -> AgentPermissionsScreen {
    var screen = AgentPermissionsScreen {rules:rules,..s};
    screen.last_preset = screen.active_preset();
    screen
}
fn with_default_app(s:AgentPermissionsScreen,id:const u8[:] = "") -> AgentPermissionsScreen {
    let sh = kui::AppShell {panel_open:id.len > 0,..s.shell};
    AgentPermissionsScreen {selected_app:id,shell:sh,..s}
}
fn with_workspace(s:AgentPermissionsScreen,name:const u8[:]) -> AgentPermissionsScreen {
    AgentPermissionsScreen {workspace:name,..s}
}
fn with_user(s:AgentPermissionsScreen,name:const u8[:],email:const u8[:]) -> AgentPermissionsScreen {
    AgentPermissionsScreen {user_name:name,email:email,..s}
}
fn with_standalone(s:AgentPermissionsScreen,standalone:bool=true) -> AgentPermissionsScreen {
    AgentPermissionsScreen {standalone:standalone,..s}
}
fn with_loading(s:AgentPermissionsScreen,loading:bool) -> AgentPermissionsScreen { AgentPermissionsScreen {loading:loading,..s} }
fn set_loading(s:AgentPermissionsScreen&,loading:bool) { s.loading = loading; }
fn with_empty(s:AgentPermissionsScreen,empty:bool) -> AgentPermissionsScreen {
    var screen = s;
    screen.set_empty(empty);
    screen
}
fn set_empty(s:AgentPermissionsScreen&,empty:bool) {
    s.empty = empty;
    if empty { s.shell.panel_open = false; s.menu = Menu.None; s.editing_limit = -1; }
}

fn default_connected_apps() -> ConnectedApp[..64] {
    [
        app("gmail", "Gmail").with_account("alex@fieldwork.co"),
        app("slack", "Slack").with_account("Fieldwork workspace"),
        app("github", "GitHub").with_account("fieldwork-labs"),
        app("drive", "Google Drive").with_account("Shared drive · Clients"),
        app("stripe", "Stripe").with_account("Fieldwork GmbH"),
        app("calendar", "Google Calendar").with_account("alex@fieldwork.co"),
        app("web", "Web")
            .with_account("Browser")
            .with_icon(kui::ProIcon.Globe),
    ]
}

/// Default 26 capability rules (14 `Allow`, 6 `Ask`, 6 `Never`, 7 locked red lines) matching the reference specification.
fn default_permission_rules() -> PermissionRule[..128] {
    [
        // 1. Gmail (3 allow · 1 ask · 1 never)
        rule("gmail-read-threads","gmail","Read emails and threads",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Eye)
        .with_recent([PermissionRecentEvent {what:"Summarised 6 replies from Northwind procurement",action:"Read emails and threads",outcome:PermissionEventOutcome.Done,at:"35 minutes ago"}]),
        rule("gmail-search-contacts","gmail","Search contacts and labels",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Mail),
        rule("gmail-save-drafts","gmail","Create and update drafts",PermissionRuleKind.Write,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Thread)
        .with_recent([PermissionRecentEvent {what:"Drafted Monday follow-up to Priya Shah",action:"Create and update drafts",outcome:PermissionEventOutcome.Done,at:"3 hours ago"}]),
        rule("gmail-send-email","gmail","Send email",PermissionRuleKind.Risky,PermissionLevel.Ask)
        .with_detail("External recipients")
        .with_icon(PermissionActionIcon.Mail)
        .with_recent([PermissionRecentEvent {what:"Send Q3 invoice summary to finance@northwind.co",action:"Send email",outcome:PermissionEventOutcome.Approved,at:"yesterday"}]),
        rule("gmail-delete","gmail","Delete email",PermissionRuleKind.Risky,PermissionLevel.Never)
        .with_icon(PermissionActionIcon.Trash)
        .with_locked(true),
        // 2. Slack (2 allow · 1 ask · 1 never)
        rule("slack-read-channels","slack","Read public channels",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Eye),
        rule("slack-reply-threads","slack","Reply in threads and DMs",PermissionRuleKind.Write,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Thread)
        .with_recent([PermissionRecentEvent {what:"Posted staging test summary in #release-ops",action:"Reply in threads and DMs",outcome:PermissionEventOutcome.Done,at:"1 hour ago"}]),
        rule("slack-manage-channels","slack","Create or archive channels",PermissionRuleKind.Risky,PermissionLevel.Ask)
        .with_icon(PermissionActionIcon.Folder),
        rule("slack-post-general","slack","Post in #general",PermissionRuleKind.Risky,PermissionLevel.Never)
        .with_detail("1,284 members")
        .with_icon(PermissionActionIcon.Thread)
        .with_locked(true),
        // 3. GitHub (2 allow · 1 ask · 1 never)
        rule("gh-read-code","github","Read code, issues and pull requests",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Code),
        rule("gh-open-pr","github","Push branches and open draft PRs",PermissionRuleKind.Write,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.GitBranch)
        .with_recent([PermissionRecentEvent {what:"Opened draft PR #419 for v1 traffic deprecation notice",action:"Push branches and open draft PRs",outcome:PermissionEventOutcome.Done,at:"4 hours ago"}]),
        rule("gh-merge-main","github","Merge to main",PermissionRuleKind.Risky,PermissionLevel.Ask)
        .with_icon(PermissionActionIcon.GitBranch)
        .with_locked(true)
        .with_recent([PermissionRecentEvent {what:"Merge PR #414 into main after CI green",action:"Merge to main",outcome:PermissionEventOutcome.Approved,at:"2 days ago"}]),
        rule("gh-deploy-prod","github","Deploy to production",PermissionRuleKind.Risky,PermissionLevel.Never)
        .with_icon(PermissionActionIcon.Shield)
        .with_locked(true),
        // 4. Google Drive (2 allow · 1 ask · 1 never)
        rule("drive-read-docs","drive","Read documents and sheets",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Eye),
        rule("drive-edit-docs","drive","Create and edit workspace files",PermissionRuleKind.Write,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Folder)
        .with_recent([PermissionRecentEvent {what:"Updated Q3 client rollout tracker sheet",action:"Create and edit workspace files",outcome:PermissionEventOutcome.Done,at:"5 hours ago"}]),
        rule("drive-share-external","drive","Share files outside Fieldwork",PermissionRuleKind.Risky,PermissionLevel.Ask)
        .with_icon(PermissionActionIcon.Link),
        rule("drive-delete-files","drive","Delete files",PermissionRuleKind.Risky,PermissionLevel.Never)
        .with_icon(PermissionActionIcon.Trash)
        .with_locked(true),
        // 5. Stripe (2 allow · 0 ask · 1 never) — default open app in inspector
        rule("stripe-read-payments","stripe","Read payments",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Eye),
        rule("stripe-issue-refunds","stripe","Issue refunds",PermissionRuleKind.Risky,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Refund)
        .with_limit(50, "€")
        .with_recent([
            PermissionRecentEvent {what:"Refund 38 € to Hannah Kim – charged twice",action:"Issue refunds",outcome:PermissionEventOutcome.Done,at:"2 hours ago"},
            PermissionRecentEvent {what:"Refund 240 € to Lumen Studio",action:"Issue refunds",outcome:PermissionEventOutcome.Approved,at:"yesterday"},
            PermissionRecentEvent {what:"Refund 12 € to Jo Park",action:"Issue refunds",outcome:PermissionEventOutcome.Done,at:"3 days ago"},
        ]),
        rule("stripe-change-prices","stripe","Change prices",PermissionRuleKind.Risky,PermissionLevel.Never)
        .with_icon(PermissionActionIcon.PriceTag)
        .with_locked(true),
        // 6. Google Calendar (2 allow · 1 ask · 0 never)
        rule("cal-read-events","calendar","Read calendar and availability",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Eye),
        rule("cal-hold-blocks","calendar","Hold internal focus blocks",PermissionRuleKind.Write,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Calendar)
        .with_recent([PermissionRecentEvent {what:"Held 10:00 CET prep block before Northwind review",action:"Hold internal focus blocks",outcome:PermissionEventOutcome.Done,at:"yesterday"}]),
        rule("cal-external-invites","calendar","Send or move external invites",PermissionRuleKind.Risky,PermissionLevel.Ask)
        .with_icon(PermissionActionIcon.Mail),
        // 7. Web (1 allow · 1 ask · 1 never)
        rule("web-read-pages","web","Read public pages and search",PermissionRuleKind.Read,PermissionLevel.Allow)
        .with_icon(PermissionActionIcon.Globe)
        .with_recent([PermissionRecentEvent {what:"Checked EU VAT rate changes on ec.europa.eu",action:"Read public pages and search",outcome:PermissionEventOutcome.Done,at:"6 hours ago"}]),
        rule("web-submit-forms","web","Submit forms and sign in",PermissionRuleKind.Risky,PermissionLevel.Ask)
        .with_icon(PermissionActionIcon.Link),
        rule("web-buy-things","web","Buy things",PermissionRuleKind.Risky,PermissionLevel.Never)
        .with_detail("With a saved card")
        .with_icon(PermissionActionIcon.CreditCard)
        .with_locked(true),
    ]
}

fn level_to_i64(l: PermissionLevel) -> i64 {
    match l { Allow => 0, Ask => 1, Never => 2 }
}

fn level_label(ui: kui_ui::Ui&, lvl: i64) -> const u8[:] {
    if lvl == 0 { return kui::tr(ui, "On its own", "自主执行"); }
    if lvl == 1 { return kui::tr(ui, "Asks first", "先询问"); }
    if lvl == 2 { return kui::tr(ui, "Never", "从不"); }
    kui::tr(ui, "Mixed", "混合")
}

fn presets() -> AutonomyPreset[3] { [AutonomyPreset.Cautious,AutonomyPreset.Balanced,AutonomyPreset.HandsOff] }
fn levels() -> PermissionLevel[3] { [PermissionLevel.Allow,PermissionLevel.Ask,PermissionLevel.Never] }
fn kinds() -> PermissionRuleKind[3] { [PermissionRuleKind.Read,PermissionRuleKind.Write,PermissionRuleKind.Risky] }
fn target_level_for_preset(r:const PermissionRule&, preset:AutonomyPreset) -> PermissionLevel {
    if r.locked { return r.level; }
    if r.kind == PermissionRuleKind.Read || preset == AutonomyPreset.HandsOff { return PermissionLevel.Allow; }
    if preset == AutonomyPreset.Cautious || (r.kind == PermissionRuleKind.Risky && !r.has_limit) { return PermissionLevel.Ask; }
    PermissionLevel.Allow
}
fn active_preset(s:const AgentPermissionsScreen&) -> AutonomyPreset {
    for preset in presets() {
        var matches = true;
        for i in 0..s.rules.len {
            let r .= s.rules[i];
            if r.level != target_level_for_preset(r,preset) { matches = false; break; }
        }
        if matches { return preset; }
    }
    s.last_preset
}
fn count_levels(s:const AgentPermissionsScreen&, app_id:const u8[:] = "") -> i64[3] {
    var counts:i64[3] = [0,0,0];
    for i in 0..s.rules.len {
        let r .= s.rules[i];
        if app_id.len == 0 || r.app == app_id { counts[level_to_i64(r.level)] += 1; }
    }
    counts
}
fn ratios(counts:i64[3]) -> f32[3] {
    let total = max(1,counts[0]+counts[1]+counts[2]) as f32;
    [counts[0]/total,counts[1]/total,counts[2]/total]
}
fn bar_ratios(s:const AgentPermissionsScreen&,now:f64,reduced:bool) -> f32[3] {
    var result = ratios(s.count_levels());
    if !reduced && s.bar_start >= 0.0 && now-s.bar_start < 0.52 {
        let phase = kui::pro_ease((now-s.bar_start) as f32/0.52);
        for i in 0..3 { result[i] = s.previous[i]+(result[i]-s.previous[i])*phase; }
    }
    result
}
fn record_transition(s:AgentPermissionsScreen&,previous:f32[3]) {
    let target = ratios(s.count_levels());
    s.previous = previous;
    s.bar_start = -1.0;
    for i in 0..3 { if abs(previous[i]-target[i]) > 0.005 { s.bar_start = kui_ui::now_secs(); break; } }
    s.menu = Menu.None;
}
fn notify_rule(s:AgentPermissionsScreen&,i:i64) {
    let r .= s.rules[i];
    if s.events.len < 132 {
        s.events.push(Event {kind:AgentPermissionsEvent.Change,id:r.id,index:i,level:r.level,limit:r.limit});
    }
}
fn change(s:AgentPermissionsScreen&,i:i64,level:PermissionLevel) {
    if i < 0 || i >= s.rules.len || s.rules[i].level == level { return; }
    if s.rules[i].locked && level == PermissionLevel.Allow { return; }
    s.rules[i].level = level;
    s.notify_rule(i);
}
fn choose_preset(s:AgentPermissionsScreen&,preset:AutonomyPreset) {
    let previous = ratios(s.count_levels());
    s.last_preset = preset;
    for i in 0..s.rules.len { s.change(i,target_level_for_preset(s.rules[i],preset)); }
    s.record_transition(previous);
    if s.events.len < 132 { s.events.push(Event {kind:AgentPermissionsEvent.Preset,preset:preset}); }
}
fn set_rule_level(s:AgentPermissionsScreen&,i:i64,level:PermissionLevel) {
    if i < 0 || i >= s.rules.len || (s.rules[i].locked && level == PermissionLevel.Allow) { return; }
    let previous = ratios(s.count_levels());
    s.change(i,level);
    s.last_preset = s.active_preset();
    s.record_transition(previous);
}
fn reset_rule(s:AgentPermissionsScreen&,i:i64) {
    if i >= 0 && i < s.rules.len { s.set_rule_level(i,s.rules[i].default_level); }
}
fn set_group_level(s:AgentPermissionsScreen&,app_id:const u8[:],kind:PermissionRuleKind,level:PermissionLevel) {
    let previous = ratios(s.count_levels());
    for i in 0..s.rules.len {
        if s.rules[i].app == app_id && s.rules[i].kind == kind { s.change(i,level); }
    }
    s.last_preset = s.active_preset();
    s.record_transition(previous);
}
fn app_index(s:const AgentPermissionsScreen&,id:const u8[:]) -> i64 {
    for i in 0..s.apps.len { if s.apps[i].id == id { return i; } }
    -1
}
fn group(s:const AgentPermissionsScreen&,kind:PermissionRuleKind) -> i64[..128],i64 {
    var indices:i64[..128] = [];
    var uniform:i64 = -1;
    for i in 0..s.rules.len {
        let r .= s.rules[i];
        if r.app != s.selected_app || r.kind != kind { continue; }
        let value = level_to_i64(r.level);
        if indices.len == 0 { uniform = value; }
        else if uniform != value { uniform = -1; }
        indices.push(i);
    }
    return indices,uniform;
}
fn select_app(s:AgentPermissionsScreen&,i:i64) {
    if s.empty || i < 0 || i >= s.apps.len { return; }
    s.selected_app = s.apps[i].id;
    s.shell.panel_open = true;
    s.menu = Menu.None;
    s.editing_limit = -1;
    if s.events.len < 132 { s.events.push(Event {kind:AgentPermissionsEvent.SelectApp,id:s.selected_app,index:i}); }
}

fn key(base:u64,name:const u8[:]) -> u64 { kui_ui::eid_child(base,name) }
fn app_id(base:u64,id:const u8[:]) -> u64 { key(key(base,"apps"),id) }
fn rule_id(base:u64,id:const u8[:],red:bool=false) -> u64 { key(key(base,if red {"red"} else {"rule"}),id) }
fn group_id(base:u64,id:const u8[:],kind:PermissionRuleKind) -> u64 {
    key(app_id(base,id),match kind {Read=>"read",Write=>"write",Risky=>"risky"})
}
fn editor_id(f:const kui::Field&) -> u64 { key(f.id,"editor") }
fn field_input(f:kui::Field&,ui:kui_ui::Ui&,width:f32) -> bool {
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    f.field_edit(ui,ed,layout,width) == kui::FieldEvent.Submitted
}
fn editable(f:kui::Field&,ui:kui_ui::Ui&,width:f32) -> kui_ui::El {
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    kui::restore_buffer(f.editor,ed);
    kui::field_shape(layout,ed,false,width,false);
    f.editor.focused = ui.is_focused(editor_id(f));
    f.field_text(ui,ed,layout,width,ui.reduced_motion || kui::disabled_motion())
}

// As in the host editor, only ASCII digits count. Invalid or overflowing entries leave the rule intact.
fn parse_limit(value:const u8[:]) -> u64 {
    var amount:u64 = 0;
    for ch in value {
        if ch < '0' || ch > '9' { continue; }
        let digit = (ch-'0') as u64;
        if amount > 1844674407370955161 || (amount == 1844674407370955161 && digit > 5) { return 0; }
        amount = amount*10+digit;
    }
    amount
}
fn close_filter(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64) {
    s.search.set_value("");
    s.search_open = false;
    ui.set_focus(base,true);
}
fn app_matches(s:const AgentPermissionsScreen&,a:ConnectedApp) -> bool {
    let q = trim(s.search.value());
    if q.len == 0 || kui::contains_ci(a.name,q) || kui::contains_ci(a.account,q) { return true; }
    for i in 0..s.rules.len {
        if s.rules[i].app == a.id && kui::contains_ci(s.rules[i].action,q) { return true; }
    }
    false
}
fn red_matches(s:const AgentPermissionsScreen&,i:i64) -> bool {
    let r .= s.rules[i];
    let q = trim(s.search.value());
    r.locked && (q.len == 0 || kui::contains_ci(r.action,q) || kui::contains_ci(r.app,q))
}
fn toggle(s:AgentPermissionsScreen&,menu:Menu,id:u64) {
    s.menu = if s.menu == menu && s.menu_id == id {Menu.None} else {menu};
    s.menu_id = id;
}
fn menu_choice(ui:const kui_ui::Ui&,id:u64) -> i64 {
    for i in 0..3 { if ui.was_clicked(kui_ui::eid_index(id,i+1)) { return i; } }
    -1
}
fn update(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,search_w:f32) {
    s.events.clear();
    if s.boot < 0.0 { s.boot = kui_ui::now_secs(); }
    s.limit_editor.id = key(base,"limit-editor");
    s.limit_editor.label = kui::tr(ui,"Limit","上限");
    s.search.id = key(base,"filter");
    s.search.label = kui::tr(ui,"Filter apps or actions","筛选应用或操作");
    s.search.placeholder = s.search.label;
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open { return; }
    if ui.was_clicked(key(base,"close-filter")) { s.close_filter(ui,base); return; }
    let escape = ui.key_pressed_named("Escape");
    if s.editing_limit >= 0 && s.editing_limit < s.rules.len {
        let i = s.editing_limit;
        if escape { s.editing_limit = -1; ui.set_focus(base,true); return; }
        if field_input(s.limit_editor,ui,40.0) {
            let value = parse_limit(s.limit_editor.value());
            if value > 0 && s.rules[i].has_limit {
                s.rules[i].limit.value = value;
                s.notify_rule(i);
            }
            s.editing_limit = -1;
            ui.set_focus(base,true);
            return;
        }
        if ui.is_focused(editor_id(s.limit_editor)) { return; }
    }
    if s.search_open {
        let _ = field_input(s.search,ui,search_w);
        if ui.is_focused(editor_id(s.search)) {
            if escape { s.close_filter(ui,base); }
            return;
        }
    }
    if escape {
        if s.menu != Menu.None || s.editing_limit >= 0 { s.menu = Menu.None; s.editing_limit = -1; }
        else if s.search_open { s.close_filter(ui,base); }
        return;
    }
    if s.loading { return; }
    let options = presets();
    for i in 0..3 { if ui.was_clicked(kui_ui::eid_index(base,10+i)) { s.choose_preset(options[i]); return; } }
    if ui.was_clicked(key(base,"connect-app")) {
        s.events.push(Event {kind:AgentPermissionsEvent.Connect});
        s.events.push(Event {kind:AgentPermissionsEvent.Navigate,id:"Integrations"});
        return;
    }
    for i in 0..s.apps.len {
        if ui.was_clicked(app_id(base,s.apps[i].id)) { s.select_app(i); return; }
    }
    for kind in kinds() {
        let id = group_id(base,s.selected_app,kind);
        let fold = key(id,"fold");
        if ui.was_clicked(fold) {
            let state .= ui.state_of(fold);
            state.bool_val = !state.bool_val;
            return;
        }
        if ui.was_clicked(id) { s.toggle(Menu.Group,id); return; }
        if s.menu == Menu.Group && s.menu_id == id {
            let pick = menu_choice(ui,id);
            if pick >= 0 { s.set_group_level(s.selected_app,kind,levels()[pick]); return; }
        }
    }
    for i in 0..s.rules.len {
        let id = rule_id(base,s.rules[i].id);
        if ui.was_clicked(key(id,"limit")) && s.rules[i].has_limit && s.rules[i].level == PermissionLevel.Allow {
            s.editing_limit = i;
            s.limit_editor.set_value(str(s.rules[i].limit.value));
            s.limit_editor.editor.selection.anchor = 0;
            ui.set_focus(editor_id(s.limit_editor),ui.focus_visible);
            return;
        }
        for red in [false,true] {
            let entry = rule_id(base,s.rules[i].id,red);
            let menu = if red {Menu.RedLine} else {Menu.Rule};
            if ui.was_clicked(entry) { s.toggle(menu,entry); return; }
            if s.menu != menu || s.menu_id != entry { continue; }
            let pick = menu_choice(ui,entry);
            if pick >= 0 { s.set_rule_level(i,levels()[pick]); return; }
            if ui.was_clicked(key(entry,"reset")) { s.reset_rule(i); return; }
        }
    }
    var committed = false;
    for ev in ui.events { if ev.kind == kui_ui::UiEventKind.TextInput { committed = true; } }
    for ev in ui.events {
        if ev.ctrl || ev.meta || (ev.kind != kui_ui::UiEventKind.TextInput && ev.kind != kui_ui::UiEventKind.KeyDown) { continue; }
        let k = ui.event_key_name(ev);
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 { continue; }
        let cp = ev.codepoint;
        if k == "/" || cp == 47 { s.search_open = true; ui.set_focus(editor_id(s.search),true); return; }
        if k == "Left" || k == "Right" || k == "ArrowLeft" || k == "ArrowRight" {
            let idx = match s.active_preset() {Cautious=>0,Balanced=>1,HandsOff=>2};
            let delta:i64 = if k == "Left" || k == "ArrowLeft" {-1} else {1};
            s.choose_preset(options[max(0,min(2,idx+delta))]);
            return;
        }
        let current = s.app_index(s.selected_app);
        if k == "j" || k == "J" || cp == 106 || cp == 74 || k == "Down" || k == "ArrowDown" { s.select_app(min(s.apps.len-1,current+1)); }
        if k == "k" || k == "K" || cp == 107 || cp == 75 || k == "Up" || k == "ArrowUp" { s.select_app(max(0,current-1)); }
    }
}

fn text(ui:kui_ui::Ui&,value:const u8[:],size:f32,height:f32,color:kgpui::Hsla) -> kui_ui::El {
    kui_ui::text_el(ui,value).text_size(size).line_height(height).text_color(color)
}
fn button(ui:kui_ui::Ui&,id:u64,label:const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(label).tab_index(0)
        .cursor_pointer().rounded(8.0).focus_ring(p.focus).hover_bg(p.hover).flex_row().items_center()
}
fn card(ui:kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).w_full().flex_col().rounded(8.0).bg(p.card).border_1().border_color(p.line)
}
fn caption(ui:kui_ui::Ui&,label:const u8[:]) -> kui_ui::El {
    text(ui,label,12.0,19.5,kui::pro_palette().muted).font_medium()
}

fn render_app_mark(ui:kui_ui::Ui&,a:ConnectedApp,side:f32,p:kui::ProPalette) -> kui_ui::El {
    let _,known = kui::infer_app_brand(a.name);
    if !known && a.has_icon {
        let color = if kui::contains_ci(a.id,"web") {p.pink} else {p.blue};
        return kui_ui::div(ui).size(side).flex_none().rounded(kui_ui::clampf(side*0.25,5.0,8.0))
            .bg(color.opacity(if p.dark {0.18} else {0.13})).flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui,a.icon,kui_ui::clampf(round(side*0.58),11.0,18.0),color));
    }
    kui::pro_app_tile(ui,a.name,side)
}
fn render_action_icon(ui: kui_ui::Ui&, ic: PermissionActionIcon, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    match ic {
        Eye => kui::pro_icon(ui, kui::ProIcon.Eye, side, col),
        Refund => kui_ui::svg_el(ui, SVG_REFUND, side, 24.0, col),
        PriceTag => kui_ui::svg_el(ui, SVG_PRICE_TAG, side, 24.0, col),
        Mail => kui::pro_icon(ui, kui::ProIcon.Mail, side, col),
        Thread => kui::pro_icon(ui, kui::ProIcon.Thread, side, col),
        Trash => kui::pro_icon(ui, kui::ProIcon.Trash, side, col),
        Code => kui::pro_icon(ui, kui::ProIcon.Code, side, col),
        GitBranch => kui::pro_icon(ui, kui::ProIcon.GitBranch, side, col),
        Folder => kui::pro_icon(ui, kui::ProIcon.Folder, side, col),
        Link => kui::pro_icon(ui, kui::ProIcon.Link, side, col),
        Calendar => kui::pro_icon(ui, kui::ProIcon.Calendar, side, col),
        Globe => kui::pro_icon(ui, kui::ProIcon.Globe, side, col),
        CreditCard => kui::pro_icon(ui, kui::ProIcon.CreditCard, side, col),
        Shield => kui::pro_icon(ui, kui::ProIcon.Shield, side, col),
    }
}
fn render_level_dot(ui: kui_ui::Ui&, lvl: i64, locked: bool, side: f32, p: kui::ProPalette) -> kui_ui::El {
    if locked && lvl == 2 {
        return kui::pro_icon(ui, kui::ProIcon.Lock, 11.0, p.faint);
    }
    let never_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.25) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.22) };
    if lvl == 0 {
        return kui_ui::div(ui).size(side).flex_none().rounded_full().bg(p.blue);
    }
    if lvl == 1 {
        return kui_ui::div(ui).size(side).flex_none().rounded_full().bg(p.amber);
    }
    if lvl == 2 {
        return kui_ui::div(ui).size(side).flex_none().rounded_full().bg(never_c);
    }
    // Mixed two-tone dot
    kui_ui::div(ui).size(side).flex_none().rounded_full().overflow_hidden().flex_row()
        .child(kui_ui::div(ui).w(side * 0.5).h_full().bg(p.blue))
        .child(kui_ui::div(ui).w(side * 0.5).h_full().bg(p.amber))
}

fn segments(ui:kui_ui::Ui&,values:f32[3],width:f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let colors:kgpui::Hsla[3] = [p.blue,p.amber,if p.dark {kgpui::hsla(0.0,0.0,1.0,0.25)} else {kgpui::hsla(0.0,0.0,0.0,0.2)}];
    var sum:f32 = 0.0;
    var n:i64 = 0;
    for v in values { if v > 0.002 { n += 1; sum += v; } }
    var row = kui_ui::div(ui).w(width).h(4.0).flex_none().flex_row().gap(2.0);
    for i in 0..3 {
        if values[i] <= 0.002 { continue; }
        row = row.child(kui_ui::div(ui).w((width-2.0*(n-1))*values[i]/sum).min_w(3.0).h(4.0).rounded(2.0).bg(colors[i]));
    }
    row
}

fn presets_card(s:const AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,stack:bool,width:f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let names:const u8[:][3] = [kui::tr(ui,"Careful","稳健"),kui::tr(ui,"Balanced","均衡"),kui::tr(ui,"Hands-off","全托管")];
    let descriptions:const u8[:][3] = [
        kui::tr(ui,"Reads on its own, asks before it changes anything","自主读取信息，任何修改前均先询问"),
        kui::tr(ui,"Works on its own, asks before anything that needs care","日常操作自主完成，敏感事项先询问"),
        kui::tr(ui,"Does everything on its own – except the red lines","除红线操作外，其余全部自主完成"),
    ];
    let active = s.active_preset();
    let id = key(base,"presets");
    let selected = kui_ui::eid_index(base,match active {Cautious=>10,Balanced=>11,HandsOff=>12});
    var tiles = kui_ui::div(ui).id_u64(id).relative().w_full().p(3.0).rounded(8.0).bg(p.ink.opacity(0.035)).gap(2.0)
        .child(kui::pro_pill_indicator(ui,id,selected,8.0,p.card,p.line,true));
    if stack { tiles = tiles.flex_col(); } else { tiles = tiles.flex_row(); }
    for i in 0..3 {
        let pid = kui_ui::eid_index(base,10+i);
        let checked = pid == selected;
        let color = if checked {p.blue} else {p.faint};
        let ic = if i == 2 {kui::pro_icon(ui,kui::ProIcon.Bolt,15.0,color)}
            else {kui_ui::svg_el(ui,if i == 0 {SVG_CAREFUL} else {SVG_BALANCED},15.0,24.0,color)};
        var tile = button(ui,pid,names[i]).role(kgpui::Role.RadioButton).checked(checked).min_w_0()
            .pt(10.0).px_pad(12.0).pb(12.0).flex_col().items_stretch().gap(4.0);
        if checked { tile = tile.hover_bg(kgpui::transparent_black()); }
        if stack { tile = tile.w_full(); } else { tile = tile.flex_1(); }
        tiles = tiles.child(tile.child(kui_ui::div(ui).flex_row().items_center().gap(8.0)
            .child(kui_ui::div(ui).w(16.0).flex_none().flex_row().justify_center().child(ic))
            .child(text(ui,names[i],13.0,21.25,if checked {p.ink} else {p.text}).font_medium()))
            .child(text(ui,descriptions[i],12.0,16.0,p.muted).pl(24.0).min_w_0()));
    }
    let counts = s.count_levels();
    let ratios = s.bar_ratios(kui_ui::now_secs(),ui.reduced_motion || kui::disabled_motion());
    var line = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(4.0);
    let words:const u8[:][4] = [kui::tr(ui,"Does","自主完成"),kui::tr(ui,"things on its own","项操作"),
        kui::tr(ui,"asks before","先询问"),kui::tr(ui,"never does","禁止")];
    for i in 0..3 {
        if i > 0 { line = line.child(text(ui,"·",13.0,21.25,p.faint)); }
        line = line.child(text(ui,words[if i == 0 {0} else {i+1}],13.0,21.25,p.muted))
            .child(text(ui,str(counts[i]),13.0,21.25,p.ink).font_medium());
        if i == 0 { line = line.child(text(ui,words[1],13.0,21.25,p.muted)); }
    }
    let summary = kui_ui::div(ui).w_full().mt(6.0).pt(12.0).px_pad(8.0).pb(8.0).border_t_1().border_color(p.line_soft)
        .flex_col().gap(10.0).child(line).child(segments(ui,ratios,max(1.0,width-30.0)));
    kui_ui::div(ui).w_full().flex_col().gap(8.0).child(caption(ui,kui::tr(ui,"How much it does on its own","自主执行程度")))
        .child(card(ui).p(6.0).child(tiles).child(summary))
}

fn app_list(s:const AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,stack:bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var matches:i64[..64] = [];
    if !s.empty { for i in 0..s.apps.len { if s.app_matches(s.apps[i]) { matches.push(i); } } }
    var title = kui_ui::div(ui).flex_row().items_center().gap(6.0).child(caption(ui,kui::tr(ui,"Apps","已连接应用")));
    if !s.empty { title = title.child(text(ui,str(matches.len),12.0,18.0,p.faint)); }
    var list = card(ui).p(4.0).relative().id_u64(key(base,"app-list"));
    if s.empty || s.apps.len == 0 {
        let label = kui::tr(ui,"Connect app","连接应用");
        list = list.items_center().gap(8.0).pb(20.0).child(kui::pro_empty_state(ui,kui::ProIcon.Grid,
            kui::tr(ui,"No apps connected","尚未连接任何应用"),
            kui::tr(ui,"Connect the tools your agent works in to choose what it may read, change or ask about first.","连接智能体使用的工具，以配置其可自主读取、变更或需事先询问的权限。")))
            .child(button(ui,key(base,"connect-app"),label).h(28.0).px_pad(10.0).bg(p.primary)
                .child(text(ui,label,13.0,18.0,p.on_primary).font_medium()));
    } else {
        let index = s.app_index(s.selected_app);
        if index >= 0 && s.app_matches(s.apps[index]) {
            list = list.child(kui::pro_pill_indicator(ui,key(base,"app-list"),app_id(base,s.selected_app),8.0,p.ink.opacity(0.045),kgpui::transparent_black(),false));
        }
        for j in 0..matches.len {
            let a = s.apps[matches[j]];
            let current = s.selected_app == a.id;
            let counts = s.count_levels(a.id);
            var row = button(ui,app_id(base,a.id),a.name).selected(current).w_full().min_h(52.0).py_pad(8.0).px_pad(10.0).gap(12.0);
            if current { row = row.hover_bg(kgpui::transparent_black()); }
            var labels = kui_ui::div(ui).flex_col().min_w_0();
            if stack { labels = labels.flex_1(); } else { labels = labels.w(196.0).flex_none(); }
            labels = labels.child(text(ui,a.name,13.0,20.0,p.ink).font_medium().truncate());
            if a.account.len > 0 { labels = labels.child(text(ui,a.account,12.0,16.0,p.muted).truncate()); }
            row = row.child(render_app_mark(ui,a,28.0,p)).child(labels);
            var summary = kui_ui::div(ui).flex_row().items_center().justify_end().gap(10.0);
            if !stack { summary = summary.flex_1().min_w_0(); }
            summary = summary.child(segments(ui,ratios(counts),36.0));
            if !stack {
                var description:u8[..256] = [];
                let labels:const u8[:][3] = [kui::tr(ui,"on its own","项自主"),kui::tr(ui,"asks before","需询问"),kui::tr(ui,"never","禁止")];
                for i in 0..3 {
                    if counts[i] == 0 { continue; }
                    if description.len > 0 { description.append(" · "); }
                    description.append(str(counts[i]," ",labels[i]));
                }
                summary = summary.child(text(ui,description,12.0,17.0,p.muted).truncate());
            }
            row = row.child(summary.child(kui::pro_icon(ui,kui::ProIcon.ChevronRight,12.0,p.faint)));
            var wrap = kui_ui::div(ui).w_full().flex_col();
            if j > 0 { wrap = wrap.border_t_1().border_color(p.line_soft); }
            list = list.child(wrap.child(row));
        }
    }
    kui_ui::div(ui).w_full().flex_col().gap(8.0).child(title).child(list)
}

fn choice(ui:kui_ui::Ui&,id:u64,value:i64,locked:bool,open:bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let label = level_label(ui,value);
    var el = button(ui,id,label).expanded(open).flex_none().h(28.0).px_pad(8.0).gap(6.0).hover_bg(p.chip);
    if open { el = el.bg(p.chip); }
    el.child(render_level_dot(ui,value,locked,7.0,p)).child(text(ui,label,12.5,18.0,if open {p.ink} else {p.text}).whitespace_nowrap())
        .child(kui::pro_icon(ui,kui::ProIcon.ChevronDown,12.0,p.faint))
}
fn menu_view(ui:kui_ui::Ui&,id:u64,selected:i64,locked:bool,reset:bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var menu = card(ui).role(kgpui::Role.Menu).p(4.0).border_color(p.line_strong).gap(1.0);
    if locked {
        menu = menu.child(kui_ui::div(ui).px_pad(8.0).py_pad(5.0).flex_row().items_center().gap(6.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Lock,12.0,p.faint))
            .child(text(ui,kui::tr(ui,"Red line – never runs on its own","红线操作——绝不自主执行"),11.5,16.0,p.faint).flex_1()));
    }
    for i in 0..3 {
        if locked && i == 0 { continue; }
        let label = level_label(ui,i);
        let checked = selected == i;
        var name = text(ui,label,12.5,18.0,if checked {p.ink} else {p.text}).flex_1();
        if checked { name = name.font_medium(); }
        var option = button(ui,kui_ui::eid_index(id,i+1),label).role(kgpui::Role.MenuItem).selected(checked)
            .w_full().h(30.0).px_pad(9.0).gap(8.0).child(render_level_dot(ui,i,false,7.0,p)).child(name);
        if checked { option = option.child(kui::pro_icon(ui,kui::ProIcon.Check,13.0,p.ink)); }
        menu = menu.child(option);
    }
    if reset {
        let label = kui::tr(ui,"Reset to default","恢复默认");
        menu = menu.child(kui_ui::div(ui).h(1.0).mt(3.0).mb(3.0).ml(6.0).mr(6.0).bg(p.line))
            .child(button(ui,key(id,"reset"),label).role(kgpui::Role.MenuItem).h(28.0).px_pad(9.0).gap(8.0)
                .child(kui::pro_icon(ui,kui::ProIcon.Undo,12.0,p.faint)).child(text(ui,label,12.0,17.0,p.muted)));
    }
    menu
}

fn append_fold(ui:kui_ui::Ui&,parent:kui_ui::El,id:u64,open:bool,estimate:f32,gap:f32,content:kui_ui::El) -> kui_ui::El {
    let amount = kui::pro_phase(ui,key(id,"motion"),open,0.24,0.24);
    // GPUI keeps the zero-height disclosure in the flex column, including its gap.
    if !open && amount <= 0.002 { return parent.child(kui_ui::div(ui).h(0.0).flex_none()); }
    parent.child(kui::pro_fold(ui,key(id,"measured"),amount,estimate,content).mt(-gap*(1.0-amount)))
}

fn limit_row(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,id:u64,i:i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let limit = s.rules[i].limit;
    let title = str(limit.value," ",limit.unit);
    var cell = kui_ui::div(ui).h(24.0).flex_none().px_pad(8.0).flex_row().items_center().gap(3.0)
        .bg(p.card).rounded(8.0).border_1().border_color(p.muted);
    if s.editing_limit == i {
        cell = cell.w(80.0).child(editable(s.limit_editor,ui,40.0));
    } else {
        cell = cell.id_u64(id).role(kgpui::Role.Button).aria_label(title).tab_index(0).border_color(p.line_strong)
            .cursor_pointer().hover_bg(p.hover).focus_ring(p.focus).child(text(ui,str(limit.value),12.0,17.0,p.ink).truncate());
    }
    cell = cell.child(text(ui,limit.unit,12.0,17.0,p.muted));
    kui_ui::div(ui).w_full().pl(26.0).pb(4.0).flex_row().flex_wrap().items_center().gap(6.0)
        .child(text(ui,kui::tr(ui,"On its own up to","自主执行上限"),12.0,17.0,p.muted)).child(cell)
        .child(text(ui,kui::tr(ui,"asks above","超出则询问"),12.0,17.0,p.muted))
}

fn rule_row(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,i:i64,red:bool,border:bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let r = s.rules[i];
    let id = rule_id(base,r.id,red);
    let open = s.menu == (if red {Menu.RedLine} else {Menu.Rule}) && s.menu_id == id;
    var row = kui_ui::div(ui).w_full().py_pad(6.0).pl(8.0).pr(4.0).flex_col().gap(if red {0.0} else {2.0});
    if border { row = row.border_t_1().border_color(p.line_soft); }
    var line = kui_ui::div(ui).w_full().min_h(if red {36.0} else {34.0}).flex_row().items_center().gap(10.0);
    var detail:u8[>..] = [];
    if red {
        let idx = s.app_index(r.app);
        let a = if idx >= 0 {s.apps[idx]} else {app(r.app,r.app)};
        line = line.child(render_app_mark(ui,a,22.0,p));
        detail.append(a.name);
        if r.detail.len > 0 { detail.append(" · "); }
    } else {
        line = line.child(kui_ui::div(ui).w(16.0).flex_none().flex_row().justify_center()
            .child(render_action_icon(ui,r.icon,15.0,p.muted)));
    }
    detail.append(r.detail);
    var words = kui_ui::div(ui).flex_1().min_w_0().flex_col().child(text(ui,r.action,13.0,20.0,p.ink).truncate());
    if detail.len > 0 { words = words.child(text(ui,detail,12.0,16.0,p.muted).truncate()); }
    row = row.child(line.child(words).child(choice(ui,id,level_to_i64(r.level),r.locked,open)));
    if !red && r.has_limit {
        let limit = key(id,"limit");
        row = append_fold(ui,row,limit,r.level == PermissionLevel.Allow,28.0,0.0,s.limit_row(ui,limit,i));
    }
    var menu = kui_ui::div(ui).w_full().flex_col().pt(4.0);
    if red { menu = menu.pl(32.0); }
    // Closing menus stay mounted until their disclosure finishes.
    if open || ui.state_of(key(id,"motion")).primary_slide.started || ui.state_of(key(id,"motion")).primary_slide.to > 0.0 {
        menu = menu.child(menu_view(ui,id,level_to_i64(r.level),r.locked,r.level != r.default_level));
    }
    append_fold(ui,row,id,open,124.0,0.0,menu)
}

fn red_lines(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,body:kui_ui::El) -> kui_ui::El {
    if s.empty || s.apps.len == 0 { return body; }
    let p = kui::pro_palette();
    var count = 0;
    var list = card(ui).px_pad(4.0).py_pad(2.0);
    for i in 0..s.rules.len {
        if !s.red_matches(i) { continue; }
        list = list.child(s.rule_row(ui,base,i,true,count > 0));
        count += 1;
    }
    if count == 0 { return body; }
    body.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui,kui::ProIcon.Lock,12.0,p.muted))
            .child(caption(ui,kui::tr(ui,"Red lines","安全红线"))))
        .child(text(ui,kui::tr(ui,"These always ask – or never happen – whatever you pick above",
            "无论上方选择哪种模式，这些操作都必须先询问或严格禁止"),12.0,16.0,p.faint).mt(-4.0).mb(2.0)).child(list))
}

fn group_section(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,kind:PermissionRuleKind,panel:kui_ui::El) -> kui_ui::El {
    let p = kui::pro_palette();
    let indices, uniform = s.group(kind);
    if indices.len == 0 { return panel; }
    let id = group_id(base,s.selected_app,kind);
    let fold = key(id,"fold");
    let collapsed = ui.state_of(fold).bool_val;
    let label = match kind {
        Read => kui::tr(ui,"Reads","读取"),
        Write => kui::tr(ui,"Changes","变更"),
        Risky => kui::tr(ui,"Needs care","高风险"),
    };
    let menu = s.menu == Menu.Group && s.menu_id == id;
    var head = kui_ui::div(ui).w_full().min_h(24.0).flex_row().items_center().justify_between().gap(8.0)
        .child(button(ui,fold,label).expanded(!collapsed).ml(-6.0).px_pad(6.0).h(24.0).gap(5.0)
            .child(kui::pro_icon(ui,if collapsed {kui::ProIcon.ChevronRight} else {kui::ProIcon.ChevronDown},11.0,p.faint))
            .child(caption(ui,label)).child(text(ui,str(indices.len),12.0,18.0,p.faint)));
    if !collapsed && indices.len >= 2 { head = head.child(choice(ui,id,uniform,false,menu).mr(-4.0)); }
    var group = kui_ui::div(ui).w_full().flex_col().gap(8.0).child(head);
    if !collapsed && indices.len >= 2 {
        group = append_fold(ui,group,id,menu,104.0,0.0,menu_view(ui,id,uniform,false,false));
    }
    let phase = kui::pro_phase(ui,key(fold,"motion"),!collapsed,0.24,0.24);
    if !collapsed || phase > 0.002 {
        var list = kui_ui::div(ui).ml(-6.0).mr(-6.0).px_pad(4.0).py_pad(2.0).flex_col()
            .rounded(8.0).bg(p.card).border_1().border_color(p.line);
        for j in 0..indices.len { list = list.child(s.rule_row(ui,base,indices[j],false,j > 0)); }
        let content = kui_ui::div(ui).w_full().flex_col().child(list);
        group = group.child(kui::pro_fold(ui,key(fold,"height"),phase,max(52.0,(indices.len as f32)*48.0+8.0),content).mt(-8.0*(1.0-phase)));
    }
    panel.child(group)
}

fn recent_row(ui:kui_ui::Ui&,ev:PermissionRecentEvent,border:bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let label = match ev.outcome {
        Done => kui::tr(ui,"Done","已完成"), Approved => kui::tr(ui,"Approved","已批准"),
        Declined => kui::tr(ui,"Declined","已拒绝"), Blocked => kui::tr(ui,"Blocked","已阻止"),
    };
    let approved = ev.outcome == PermissionEventOutcome.Approved;
    let blocked = ev.outcome == PermissionEventOutcome.Blocked;
    let bg = if approved {p.accent_soft} else if blocked {p.red_soft} else {p.chip};
    let ink = if approved {if p.dark {kui_ui::rgb(0x8dccfe)} else {p.accent_info}} else if blocked {p.red_ink} else {p.muted};
    var row = kui_ui::div(ui).w_full().py_pad(8.0).flex_row().items_center().gap(10.0);
    if border { row = row.border_t_1().border_color(p.line_soft); }
    row.child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
        .child(text(ui,ev.what,13.0,20.0,p.ink).truncate())
        .child(text(ui,str(ev.action," · ",ev.at),12.0,16.0,p.muted).truncate()))
        .child(kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(bg).flex_none().flex_row().items_center()
            .child(text(ui,label,11.0,16.0,ink).font_medium()))
}

fn inspector(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,a:ConnectedApp) -> kui_ui::El {
    let p = kui::pro_palette();
    var labels = kui_ui::div(ui).flex_1().min_w_0().flex_col().child(text(ui,a.name,15.0,22.0,p.ink).font_medium().truncate());
    if a.account.len > 0 { labels = labels.child(text(ui,a.account,12.0,16.0,p.muted).truncate()); }
    var panel = kui_ui::div(ui).w_full().flex_col().pt(12.0).px_pad(14.0).pb(20.0).gap(22.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(12.0).child(render_app_mark(ui,a,36.0,p)).child(labels));
    for kind in kinds() { panel = s.group_section(ui,base,kind,panel); }
    var recent = kui_ui::div(ui).ml(-6.0).mr(-6.0).px_pad(12.0).py_pad(2.0).flex_col()
        .rounded(8.0).border_1().border_color(p.line).bg(p.card);
    var any = false;
    for i in 0..s.rules.len {
        let r .= s.rules[i];
        if r.app != a.id { continue; }
        for event in r.recent { recent = recent.child(recent_row(ui,event,any)); any = true; }
    }
    if any { panel = panel.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
        .child(caption(ui,kui::tr(ui,"Lately","近期记录"))).child(recent)); }
    panel
}

fn skeleton(ui:kui_ui::Ui&,width:f32,height:f32,phase:f32,radius:f32=4.0) -> kui_ui::El {
    let pulse:f32 = if ui.reduced_motion || kui::disabled_motion() {0.55} else {0.42+0.26*abs(sin(phase*TAU))};
    kui_ui::div(ui).w(width).h(height).rounded(radius).bg(kui::pro_palette().chip_hover.opacity(pulse))
}
fn loading_view(ui:kui_ui::Ui&,width:f32,phase:f32,inspector:bool) -> kui_ui::El {
    if inspector {
        return kui_ui::div(ui).w_full().p(14.0).flex_col().gap(22.0)
            .child(kui_ui::div(ui).flex_row().items_center().gap(12.0).child(skeleton(ui,36.0,36.0,phase,8.0))
                .child(kui_ui::div(ui).flex_col().gap(5.0).child(skeleton(ui,84.0,14.0,phase)).child(skeleton(ui,104.0,10.0,phase+0.08))))
            .child(skeleton(ui,240.0,64.0,phase,8.0)).child(skeleton(ui,240.0,104.0,phase+0.12,8.0)).child(skeleton(ui,240.0,112.0,phase+0.2,8.0));
    }
    let w = min(width,680.0)-48.0;
    var tiles = kui_ui::div(ui).w_full().flex_row().gap(6.0);
    for i in 0..3 { tiles = tiles.child(skeleton(ui,min(160.0,max(8.0,(w-34.0)/3.0)),58.0,phase+i*0.08,8.0)); }
    var apps = card(ui).p(6.0);
    for i in 0..5 {
        var row = kui_ui::div(ui).w_full().h(52.0).px_pad(10.0).flex_row().items_center().gap(12.0)
            .child(skeleton(ui,28.0,28.0,phase,7.0))
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(5.0).child(skeleton(ui,96.0,12.0,phase+i*0.05)).child(skeleton(ui,124.0,10.0,phase)));
        if i > 0 { row = row.border_t_1().border_color(kui::pro_palette().line_soft); }
        if w > 360.0 { row = row.child(skeleton(ui,140.0,10.0,phase)); }
        apps = apps.child(row);
    }
    kui_ui::div(ui).w_full().max_w(680.0).pt(24.0).px_pad(24.0).pb(48.0).flex_col().gap(28.0)
        .child(skeleton(ui,min(w,340.0),12.0,phase))
        .child(kui_ui::div(ui).w_full().flex_col().gap(8.0).child(skeleton(ui,148.0,11.0,phase))
            .child(card(ui).p(10.0).gap(12.0).child(tiles).child(skeleton(ui,min(w-22.0,260.0),11.0,phase))))
        .child(kui_ui::div(ui).w_full().flex_col().gap(8.0).child(skeleton(ui,56.0,11.0,phase)).child(apps))
}

fn page(s:AgentPermissionsScreen&,ui:kui_ui::Ui&,base:u64,width:f32,field_width:f32,phase:f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let mobile = !s.standalone && ui.viewport_w < 680.0;
    let open = s.standalone || s.shell.panel_open;
    var head = kui_ui::div(ui).w_full().h(48.0).flex_none().pl(if mobile {44.0} else {20.0}).pr(if open {12.0} else {48.0})
        .border_b_1().border_color(p.line).flex_row().items_center().justify_between().gap(12.0)
        .child(text(ui,kui::tr(ui,"Permissions","权限策略"),13.0,18.0,p.ink).font_medium().min_w_0().truncate());
    let show = s.search_open || s.search.value().len > 0;
    let amount = kui::pro_phase(ui,key(base,"search-presence"),show,0.18,0.14);
    if show || amount > 0.002 {
        head = head.child(kui_ui::div(ui).relative().top(4.0*(1.0-amount)).opacity(amount).w(field_width+59.0).h(28.0)
            .flex_none().px_pad(8.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).flex_row().gap(6.0).items_center()
            .child(kui::pro_icon(ui,kui::ProIcon.Search,13.0,p.faint)).child(editable(s.search,ui,field_width))
            .child(button(ui,key(base,"close-filter"),kui::tr(ui,"Close filter","关闭筛选")).size(16.0).justify_center()
                .child(kui::pro_icon(ui,kui::ProIcon.Close,10.0,p.faint))));
    }
    let stacked = width < 620.0;
    let inset:f32 = if stacked {16.0} else {24.0};
    var body = kui_ui::div(ui).w_full().max_w(680.0).pt(24.0).px_pad(inset).pb(48.0).flex_col().gap(if stacked {24.0} else {28.0});
    if s.loading { body = loading_view(ui,width,phase,false); }
    else {
        body = body.child(text(ui,kui::tr(ui,"What your agent – and every agent it starts – may do without asking you first",
            "决定你的智能体及其启动的子智能体在无需询问的情况下可执行哪些操作"),13.0,20.0,p.muted).mb(-8.0))
            .child(s.presets_card(ui,base,stacked,min(680.0,width)-2.0*inset))
            .child(s.app_list(ui,base,stacked));
        body = s.red_lines(ui,base,body);
    }
    var content = kui_ui::div(ui).w_full().flex_col().items_center().child(body.flex_none());
    if !s.loading { content = kui::pro_view_transition(ui,key(base,"page-transition"),if s.empty {1} else {0},content); }
    kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).tab_index(0).size_full().min_h_0().min_w_0()
        .flex_col().bg(p.panel).overflow_hidden().child(head)
        .child(kui_ui::div(ui).id_u64(key(base,"scroll")).w_full().flex_1().min_h_0().overflow_y_scroll().flex_col().child(content.flex_none()))
}

fn render(s:AgentPermissionsScreen&,ui:kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell = key(base,"shell");
    let previous = s.shell.panel_open;
    let side = if s.standalone {0.0} else {s.shell.page_sidebar_width(ui,shell)};
    let initial = s.app_index(s.selected_app);
    let has_panel = s.loading || (!s.empty && initial >= 0);
    s.shell.has_work_area = has_panel;
    let pw = if s.standalone || !has_panel {0.0} else {s.shell.page_panel_width(ui,shell)};
    let inset:f32 = if side == 0.0 {18.0} else if has_panel && s.shell.panel_open && ui.viewport_w >= 860.0 {6.0} else {10.0};
    let w = if s.standalone {ui.viewport_w} else {max(1.0,ui.viewport_w-side-pw-inset)};
    let field_w = max(36.0,min(145.0,w-210.0));
    s.update(ui,base,field_w);
    let idx = s.app_index(s.selected_app);
    let now = kui_ui::now_secs();
    if previous != s.shell.panel_open || initial != idx { ui.request_animation_frame(); }
    if !ui.reduced_motion && !kui::disabled_motion() && (s.loading || (s.bar_start >= 0.0 && now-s.bar_start < 0.52)) { ui.request_animation_frame(); }
    let phase = ((now-s.boot)*0.85) as f32;
    let page = s.page(ui,base,w,field_w,phase);
    if s.standalone { return page; }
    var panel = kui_ui::div(ui);
    if pw > 1.0 && (s.loading || idx >= 0) {
        let title = if s.loading {kui::tr(ui,"App","应用")} else {s.apps[idx].name};
        let body = if s.loading {loading_view(ui,pw,phase,true)} else {s.inspector(ui,base,s.apps[idx])};
        panel = s.shell.inspector_panel(ui,shell,title,kui::ProIcon.Shield,body);
    }
    let before = s.shell.active_nav;
    let root = s.shell.app_shell_page(ui,page,true,shell,s.workspace,s.user_name,s.email,[],[],panel.idx,pw);
    let nav = s.shell.active_nav;
    if nav != before || ui.was_clicked(kui_ui::eid_index(shell,100+nav)) {
        let names:const u8[:][9] = ["Thread","Inbox","Tasks","Memory","Schedules","Activity","Usage","Permissions","Settings"];
        if nav >= 0 && nav < names.len && s.events.len < 132 { s.events.push(Event {kind:AgentPermissionsEvent.Navigate,id:names[nav]}); }
    }
    root
}

var previews:AgentPermissionsScreen[24] = [AgentPermissionsScreen {};24];
fn demo(ui:kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-permissions:preview") { s = new(); }
    s.render(ui)
}
