// SettingsModels — Workspace AI model routing, regional provider controls (EU / Global / Custom),
// Auto drum wheel explainer, per-model access scope controls, custom endpoints, and BYOK API keys.
// Faithful pure-K source-to-source port of KUI registry/src/components/settings_models.rs.

namespace kui_settings_models;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let SVG_KEY: const u8[:] = "<path d=\"M13.4998 13.5C15.1242 14.1962 15.9365 14.5443 16.7554 14.4351C16.8478 14.4227 16.9396 14.4061 17.0305 14.3852C17.8357 14.2003 18.4742 13.5894 19.7513 12.3676L19.9012 12.2242C20.8695 11.2559 21.3537 10.7717 21.4713 9.78342C21.5889 8.79514 21.3365 8.38218 20.8317 7.55626C20.3833 6.82247 19.7571 5.98593 18.8855 5.11433C18.0139 4.24272 17.1773 3.61654 16.4435 3.16808C15.6176 2.66332 15.2047 2.41094 14.2164 2.52851C13.2281 2.64609 12.7439 3.13027 11.7756 4.09863L11.6322 4.24843C10.4105 5.52557 9.7996 6.16413 9.61466 6.96941C9.59382 7.0602 9.57721 7.1519 9.56489 7.24423C9.45564 8.06322 9.80375 8.87548 10.5 10.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10.5002 10.499L2.50021 18.4997V21.4997H5.50021V19.4997H7.50021V17.4997H9.50021L13.5002 13.4997\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17.0002 7L16.0002 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let EU_FLAG_SVG: const u8[:] = "<rect width=\"20\" height=\"14\" rx=\"2.5\" fill=\"#1c3f94\"/><circle cx=\"10\" cy=\"2.8\" r=\"0.9\" fill=\"#ffcc00\"/><circle cx=\"13.6\" cy=\"4.9\" r=\"0.9\" fill=\"#ffcc00\"/><circle cx=\"13.6\" cy=\"9.1\" r=\"0.9\" fill=\"#ffcc00\"/><circle cx=\"10\" cy=\"11.2\" r=\"0.9\" fill=\"#ffcc00\"/><circle cx=\"6.4\" cy=\"9.1\" r=\"0.9\" fill=\"#ffcc00\"/><circle cx=\"6.4\" cy=\"4.9\" r=\"0.9\" fill=\"#ffcc00\"/>";

enum HostingRegion {
    Eu,
    Global,
    Custom,
}

enum ModelKind {
    Chat,
    Image,
}

enum ModelFilter {
    All,
    Chat,
    Image,
    Custom,
}

enum ModelAccess {
    Everyone,
    AdminsOnly,
    Engineering,
}

enum OpenMenu {
    None,
    ChatDefault,
    FallbackDefault,
    ImageDefault,
}

struct ModelEntry {
    id: const u8[:],
    name: const u8[:],
    subtitle: const u8[:],
    provider_idx: i64, // 0=Anthropic, 1=OpenAI, 2=Mistral, 3=Google, 4=xAI
    kind: ModelKind,
    context_window: const u8[:],
    pricing: const u8[:],
    default_on: bool,
    default_access: ModelAccess,
}

struct ProviderSpec {
    id: const u8[:],
    name: const u8[:],
    logo: const u8[:],
    region: HostingRegion,
}

struct State {
    id_str: const u8[:],
    default_chat_idx: i64 = 0,     // 0=Auto, 1..=model idx + 1
    default_fallback_idx: i64 = 1, // index into chat models (1=Claude Sonnet 5.5)
    default_image_idx: i64 = 6,    // index into models (6=GPT Image 2)
    filter: ModelFilter = ModelFilter.All,
    open_menu: OpenMenu = OpenMenu.None,
    prov_expanded_mask: i64 = 1,   // bit 0..4 (Anthropic expanded by default)
    model_on_mask: i64 = 0,        // bits 0..13 for 14 built-in models
    model_access_packed: i64 = 0,  // 2 bits per model (0=Everyone,1=AdminsOnly,2=Engineering)
    wheel_index: i64 = 0,
    custom_form_open: bool = false,
    custom_kind: ModelKind = ModelKind.Chat,
    custom_added: bool = false,
    key_form_open: bool = false,
    key_provider_idx: i64 = 0,     // 0=Anthropic,1=OpenAI,2=Google Gemini,3=Mistral,4=xAI
    key_tested: bool = false,
    key_saved_mask: i64 = 0,       // bits 0..4 for saved BYOK keys
    key_revealed_mask: i64 = 0,
    search_q: u8[..256] = [],
    custom_name: u8[..256] = [],
    custom_url: u8[..256] = [],
    key_secret: u8[..256] = [],
    toast_kind: i64 = 0, // 0=none,1=saved,2=custom_added,3=key_saved,4=key_tested,5=key_removed
    active_nav: i64 = 6, // 6=Models
    sidebar_open: bool = true,
}

fn default_on_mask() -> i64 {
    // 0:Opus(1), 1:Sonnet(1), 2:Haiku(1), 3:GPT-6(1), 4:GPT-6 mini(1), 5:GPT-5.6(0),
    // 6:GPT Image 2(1), 7:Mistral L3(0), 8:Mistral M3(0), 9:Gemini 3 Pro(1),
    // 10:Gemini 3 Flash(0), 11:Imagen 5(0), 12:Grok 4(1), 13:Grok 4 mini(0)
    (1 << 0) | (1 << 1) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 6) | (1 << 9) | (1 << 12)
}

fn default_access_packed() -> i64 {
    // Model 5 (GPT-5.6) = AdminsOnly(1), Model 13 (Grok 4 mini) = AdminsOnly(1)
    (1 << (5 * 2)) | (1 << (13 * 2))
}

fn filter_from_int(v: i64) -> ModelFilter {
    if v == 1 { return ModelFilter.Chat; }
    if v == 2 { return ModelFilter.Image; }
    if v == 3 { return ModelFilter.Custom; }
    ModelFilter.All
}

fn filter_to_int(f: ModelFilter) -> i64 {
    match f { All => 0, Chat => 1, Image => 2, Custom => 3 }
}

fn access_from_int(v: i64) -> ModelAccess {
    if v == 1 { return ModelAccess.AdminsOnly; }
    if v == 2 { return ModelAccess.Engineering; }
    ModelAccess.Everyone
}

fn access_label(ui: const kui_ui::Ui&, a: ModelAccess) -> const u8[:] {
    match a {
        Everyone => kui::tr(ui, "Everyone", "所有成员"),
        AdminsOnly => kui::tr(ui, "Admins only", "仅管理员"),
        Engineering => kui::tr(ui, "Engineering", "工程团队"),
    }
}

fn access_icon(a: ModelAccess) -> kui::ProIcon {
    match a {
        Everyone => kui::ProIcon.Users,
        AdminsOnly => kui::ProIcon.Shield,
        Engineering => kui::ProIcon.Code,
    }
}

fn render_provider_glyph(ui: kui_ui::Ui&, pidx: i64, sz: f32, p: kui::ProPalette) -> kui_ui::El {
    if pidx == 0 { return kui::brand_mark_el(ui, kui::BrandMark.Claude, sz, p.ink); }
    if pidx == 1 { return kui::brand_mark_el(ui, kui::BrandMark.OpenAi, sz, p.ink); }
    if pidx == 2 { return kui::brand_mark_el(ui, kui::BrandMark.Mistral, sz, p.ink); }
    if pidx == 3 { return kui::brand_mark_el(ui, kui::BrandMark.Gemini, sz, p.ink); }
    if pidx == 4 { return kui::brand_mark_el(ui, kui::BrandMark.XAi, sz, p.ink); }
    kui::pro_icon(ui, kui::ProIcon.Terminal, sz, p.muted)
}

fn render_provider_tile(ui: kui_ui::Ui&, pidx: i64, p: kui::ProPalette) -> kui_ui::El {
    let bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    kui_ui::div(ui)
        .size(28.0).flex_none().rounded(8.0).bg(bg).border_1().border_color(p.line_strong)
        .flex_row().items_center().justify_center()
        .child(render_provider_glyph(ui, pidx, 15.0, p))
}

fn new(id: const u8[:] = "settings-models") -> State {
    State {
        id_str: id,
        default_chat_idx: 0,
        default_fallback_idx: 1,
        default_image_idx: 6,
        filter: ModelFilter.All,
        open_menu: OpenMenu.None,
        prov_expanded_mask: 1,
        model_on_mask: default_on_mask(),
        model_access_packed: default_access_packed(),
        wheel_index: 0,
        custom_form_open: false,
        custom_kind: ModelKind.Chat,
        custom_added: false,
        key_form_open: false,
        key_provider_idx: 0,
        key_tested: false,
        key_saved_mask: 0,
        key_revealed_mask: 0,
        search_q: [],
        custom_name: [],
        custom_url: [],
        key_secret: [],
        toast_kind: 0,
        active_nav: 6,
        sidebar_open: true,
    }
}

fn render_text_box(
    ui: kui_ui::Ui&,
    eid: u64,
    buf: u8[..256]&,
    placeholder: const u8[:],
    masked: bool = false,
) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kui::Editor {
        id: eid,
        mode: if masked { kui::InputMode.Password } else { kui::InputMode.Single },
        placeholder: placeholder,
        value: buf,
        cursor: buf.len,
        masked: masked,
        ..
    };
    let _ = ed.handle_input(ui);
    buf = ed.value;
    let empty = buf.len == 0;
    let shown: const u8[:] = if empty { placeholder } else if masked { "sk-ant-••••••••••••" } else { buf };
    kui_ui::div(ui)
        .id_u64(eid).role(kgpui::Role.TextInput).aria_label(placeholder).tab_index(0)
        .flex_1().min_w(0.0).h_full().flex_row().items_center().cursor_text().overflow_hidden()
        .child(kui_ui::text_el(ui, shown).text_size(12.5).text_color(if empty { p.faint } else { p.ink }).whitespace_nowrap().truncate())
}

fn settings_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[9] {
    [
        kui::ShellNavItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), icon: kui::ProIcon.User, badge: "" },
        kui::ShellNavItem { id: "preferences", label: kui::tr(ui, "Preferences", "偏好设置"), icon: kui::ProIcon.Sliders, badge: "" },
        kui::ShellNavItem { id: "notifications", label: kui::tr(ui, "Notifications", "通知"), icon: kui::ProIcon.Bell, badge: "" },
        kui::ShellNavItem { id: "privacy", label: kui::tr(ui, "Privacy", "隐私"), icon: kui::ProIcon.Shield, badge: "" },
        kui::ShellNavItem { id: "general", label: kui::tr(ui, "General", "常规"), icon: kui::ProIcon.Settings, badge: "" },
        kui::ShellNavItem { id: "members", label: kui::tr(ui, "Members", "成员与团队"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "models", label: kui::tr(ui, "Models", "模型"), icon: kui::ProIcon.Building, badge: "" },
        kui::ShellNavItem { id: "security", label: kui::tr(ui, "Security", "安全"), icon: kui::ProIcon.KeyLock, badge: "" },
        kui::ShellNavItem { id: "billing", label: kui::tr(ui, "Billing", "账单与订阅"), icon: kui::ProIcon.CreditCard, badge: "" },
    ]
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;

    let provs: ProviderSpec[5] = [
        ProviderSpec { id: "anthropic", name: "Anthropic", logo: "Anthropic", region: HostingRegion.Eu },
        ProviderSpec { id: "openai", name: "OpenAI", logo: "OpenAI", region: HostingRegion.Eu },
        ProviderSpec { id: "mistral", name: "Mistral", logo: "Mistral", region: HostingRegion.Eu },
        ProviderSpec { id: "google", name: "Google", logo: "Google Gemini", region: HostingRegion.Global },
        ProviderSpec { id: "xai", name: "xAI", logo: "xAI", region: HostingRegion.Global },
    ];

    let models: ModelEntry[14] = [
        ModelEntry { id: "claude-opus-5-5", name: "Claude Opus 5.5", subtitle: "Hosted by Anthropic in the EU", provider_idx: 0, kind: ModelKind.Chat, context_window: "200k", pricing: "$15 / $75", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", subtitle: "Hosted by Anthropic in the EU", provider_idx: 0, kind: ModelKind.Chat, context_window: "200k", pricing: "$3 / $15", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "claude-haiku-5-5", name: "Claude Haiku 5.5", subtitle: "Hosted by Anthropic in the EU", provider_idx: 0, kind: ModelKind.Chat, context_window: "200k", pricing: "$0.80 / $4", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "gpt-6", name: "GPT-6", subtitle: "Hosted by OpenAI in the EU", provider_idx: 1, kind: ModelKind.Chat, context_window: "256k", pricing: "$5 / $15", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "gpt-6-mini", name: "GPT-6 mini", subtitle: "Hosted by OpenAI in the EU", provider_idx: 1, kind: ModelKind.Chat, context_window: "256k", pricing: "$0.40 / $1.60", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "gpt-5-6", name: "GPT-5.6", subtitle: "Hosted by OpenAI in the EU", provider_idx: 1, kind: ModelKind.Chat, context_window: "128k", pricing: "$2.50 / $10", default_on: false, default_access: ModelAccess.AdminsOnly },
        ModelEntry { id: "gpt-image", name: "GPT Image 2", subtitle: "Hosted by OpenAI in the EU", provider_idx: 1, kind: ModelKind.Image, context_window: "Image", pricing: "$0.04 / img", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "mistral-large-3", name: "Mistral Large 3", subtitle: "Hosted by Mistral in the EU", provider_idx: 2, kind: ModelKind.Chat, context_window: "128k", pricing: "$2 / $6", default_on: false, default_access: ModelAccess.Everyone },
        ModelEntry { id: "mistral-medium-3", name: "Mistral Medium 3", subtitle: "Hosted by Mistral in the EU", provider_idx: 2, kind: ModelKind.Chat, context_window: "128k", pricing: "$0.40 / $2", default_on: false, default_access: ModelAccess.Everyone },
        ModelEntry { id: "gemini-3-pro", name: "Gemini 3 Pro", subtitle: "Hosted by Google", provider_idx: 3, kind: ModelKind.Chat, context_window: "2M", pricing: "$1.25 / $5", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "gemini-3-flash", name: "Gemini 3 Flash", subtitle: "Hosted by Google", provider_idx: 3, kind: ModelKind.Chat, context_window: "1M", pricing: "$0.10 / $0.40", default_on: false, default_access: ModelAccess.Everyone },
        ModelEntry { id: "imagen-5", name: "Imagen 5", subtitle: "Hosted by Google", provider_idx: 3, kind: ModelKind.Image, context_window: "Image", pricing: "$0.03 / img", default_on: false, default_access: ModelAccess.Everyone },
        ModelEntry { id: "grok-4", name: "Grok 4", subtitle: "Hosted by xAI", provider_idx: 4, kind: ModelKind.Chat, context_window: "256k", pricing: "$3 / $15", default_on: true, default_access: ModelAccess.Everyone },
        ModelEntry { id: "grok-4-mini", name: "Grok 4 mini", subtitle: "Hosted by xAI", provider_idx: 4, kind: ModelKind.Chat, context_window: "128k", pricing: "$0.30 / $1.20", default_on: false, default_access: ModelAccess.AdminsOnly },
    ];

    let chat_trg_eid = kui_ui::eid_child(base, "pick-chat");
    let img_trg_eid = kui_ui::eid_child(base, "pick-image");
    let fb_trg_eid = kui_ui::eid_child(base, "pick-fallback");
    let wheel_eid = kui_ui::eid_child(base, "wheel-cycle");
    let search_eid = kui_ui::eid_child(base, "search-models");
    let cname_eid = kui_ui::eid_child(base, "custom-name");
    let curl_eid = kui_ui::eid_child(base, "custom-url");
    let ksec_eid = kui_ui::eid_child(base, "key-secret");

    if ui.was_clicked(chat_trg_eid) { st.open_menu = if st.open_menu == OpenMenu.ChatDefault { OpenMenu.None } else { OpenMenu.ChatDefault }; }
    if ui.was_clicked(img_trg_eid) { st.open_menu = if st.open_menu == OpenMenu.ImageDefault { OpenMenu.None } else { OpenMenu.ImageDefault }; }
    if ui.was_clicked(fb_trg_eid) { st.open_menu = if st.open_menu == OpenMenu.FallbackDefault { OpenMenu.None } else { OpenMenu.FallbackDefault }; }
    if ui.was_clicked(wheel_eid) { st.wheel_index = (st.wheel_index + 1) % 6; }

    // Default model dropdown selection clicks
    if st.open_menu == OpenMenu.ChatDefault {
        if ui.was_clicked(kui_ui::eid_index(base, 100)) {
            st.default_chat_idx = 0; st.open_menu = OpenMenu.None; st.toast_kind = 1;
        }
        for mi in 0..14 {
            if ui.was_clicked(kui_ui::eid_index(base, 101 + mi)) {
                st.default_chat_idx = mi + 1; st.open_menu = OpenMenu.None; st.toast_kind = 1;
            }
        }
    } else if st.open_menu == OpenMenu.ImageDefault {
        for mi in 0..14 {
            if ui.was_clicked(kui_ui::eid_index(base, 140 + mi)) {
                st.default_image_idx = mi; st.open_menu = OpenMenu.None; st.toast_kind = 1;
            }
        }
    } else if st.open_menu == OpenMenu.FallbackDefault {
        for mi in 0..14 {
            if ui.was_clicked(kui_ui::eid_index(base, 180 + mi)) {
                st.default_fallback_idx = mi; st.open_menu = OpenMenu.None; st.toast_kind = 1;
            }
        }
    }

    // Filter tabs
    for fi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 220 + fi)) {
            st.filter = filter_from_int(fi);
        }
    }

    // Provider expand toggles
    for pi in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(base, 240 + pi)) {
            st.prov_expanded_mask = st.prov_expanded_mask ^ (1 << pi);
        }
    }

    // Per-model access cycle clicks
    for mi in 0..14 {
        if ui.was_clicked(kui_ui::eid_index(base, 260 + mi)) {
            let cur = (st.model_access_packed >> (mi * 2)) & 3;
            let nxt = (cur + 1) % 3;
            st.model_access_packed = (st.model_access_packed & ~(3 << (mi * 2))) | (nxt << (mi * 2));
            st.toast_kind = 1;
        }
    }

    // Key provider pills
    for ki in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(base, 320 + ki)) {
            st.key_provider_idx = ki;
            st.key_tested = false;
        }
        if ui.was_clicked(kui_ui::eid_index(base, 340 + ki)) {
            st.key_revealed_mask = st.key_revealed_mask ^ (1 << ki);
        }
        if ui.was_clicked(kui_ui::eid_index(base, 360 + ki)) {
            st.key_saved_mask = st.key_saved_mask & ~(1 << ki);
            st.toast_kind = 5;
        }
    }

    let custom_btn, custom_hit = kui::pro_btn_icon(ui, str(st.id_str, "-btn-custom"), kui::ProIcon.Plus, kui::tr(ui, "Custom model", "自定义模型"), kui::ProBtnStyle.Secondary, 28.0);
    if custom_hit { st.custom_form_open = !st.custom_form_open; }

    let custom_cancel, custom_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-c-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
    let custom_add, custom_add_hit = kui::pro_btn(ui, str(st.id_str, "-c-add"), kui::tr(ui, "Add", "添加"), kui::ProBtnStyle.Primary, 28.0);
    if custom_cancel_hit { st.custom_form_open = false; }
    if custom_add_hit {
        st.custom_added = true;
        st.custom_form_open = false;
        st.toast_kind = 2;
    }

    let add_key_btn, add_key_hit = kui::pro_btn_icon(ui, str(st.id_str, "-add-key"), kui::ProIcon.Plus, kui::tr(ui, "Add key", "添加密钥"), kui::ProBtnStyle.Secondary, 28.0);
    let empty_add_key, empty_add_key_hit = kui::pro_btn_icon(ui, str(st.id_str, "-empty-add-key"), kui::ProIcon.Plus, kui::tr(ui, "Add key", "添加密钥"), kui::ProBtnStyle.Secondary, 28.0);
    if add_key_hit || empty_add_key_hit {
        st.key_form_open = !st.key_form_open;
        st.key_tested = false;
    }

    let key_test_btn, key_test_hit = kui::pro_btn(ui, str(st.id_str, "-k-test"), kui::tr(ui, "Test", "测试连接"), kui::ProBtnStyle.Secondary, 28.0);
    let key_cancel_btn, key_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-k-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
    let key_save_btn, key_save_hit = kui::pro_btn(ui, str(st.id_str, "-k-save"), kui::tr(ui, "Save key", "保存密钥"), kui::ProBtnStyle.Primary, 28.0);
    if key_test_hit { st.key_tested = true; st.toast_kind = 4; }
    if key_cancel_hit { st.key_form_open = false; st.key_tested = false; }
    if key_save_hit {
        st.key_saved_mask = st.key_saved_mask | (1 << st.key_provider_idx);
        st.key_form_open = false;
        st.toast_kind = 3;
    }

    let search_el = render_text_box(ui, search_eid, st.search_q, kui::tr(ui, "Search models…", "搜索模型…"), false);
    let cname_el = render_text_box(ui, cname_eid, st.custom_name, kui::tr(ui, "Model name (e.g. Llama 4 70B)", "模型名称"), false);
    let curl_el = render_text_box(ui, curl_eid, st.custom_url, "https://inference.acme.internal/v1", false);
    let ksec_el = render_text_box(ui, ksec_eid, st.key_secret, "sk-ant-api03-••••••••••••••••", true);

    // Defaults card
    let chat_is_auto = st.default_chat_idx == 0;
    let chat_lbl = if chat_is_auto { kui::tr(ui, "Auto", "自动 (Auto)") } else { models[clamp(st.default_chat_idx - 1, 0, 13)].name };
    let chat_pidx = if chat_is_auto { -1 } else { models[clamp(st.default_chat_idx - 1, 0, 13)].provider_idx };
    let img_m = models[clamp(st.default_image_idx, 0, 13)];
    let fb_m = models[clamp(st.default_fallback_idx, 0, 13)];
    let pick_w: f32 = if narrow { 180.0 } else { 200.0 };

    let chat_open = st.open_menu == OpenMenu.ChatDefault;
    let img_open = st.open_menu == OpenMenu.ImageDefault;
    let fb_open = st.open_menu == OpenMenu.FallbackDefault;

    var defaults_card = kui_ui::div(ui)
        .w_full().mt(10.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).min_h(56.0).pl(16.0).pr(12.0).py_pad(10.0).flex_row().items_center().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Chat model", "对话模型")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Every new chat starts with it. People can pick their own in their preferences.", "每次新建对话默认启用，成员可在个人偏好中自行切换。")).text_size(12.0).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).id_u64(chat_trg_eid).role(kgpui::Role.Button).tab_index(0)
                        .w(pick_w).flex_none().h(32.0).px_pad(10.0).rounded(7.0).bg(p.card)
                        .border_1().border_color(if chat_open { p.ink } else { p.line_strong }).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(8.0)
                        .child(if chat_pidx < 0 { kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted) } else { render_provider_glyph(ui, chat_pidx, 15.0, p) })
                        .child(kui_ui::text_el(ui, chat_lbl).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate())
                        .child(kui::pro_icon(ui, if chat_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted))
                )
        );

    if chat_open {
        var menu = kui_ui::div(ui).ml(16.0).mr(16.0).mb(10.0).p(4.0).rounded(9.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_col().gap(1.0)
            .child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 100)).role(kgpui::Role.ListBoxOption).h(30.0).px_pad(10.0).rounded(6.0)
                    .bg(if chat_is_auto { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Auto (recommended)", "自动 (推荐)")).flex_1().text_size(12.5).text_color(p.ink))
            );
        for mi in 0..14 {
            let m = models[mi];
            if m.kind != ModelKind.Chat || ((st.model_on_mask >> mi) & 1) == 0 { continue; }
            let sel = st.default_chat_idx == mi + 1;
            menu = menu.child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 101 + mi)).role(kgpui::Role.ListBoxOption).h(30.0).px_pad(10.0).rounded(6.0)
                    .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(render_provider_glyph(ui, m.provider_idx, 14.0, p))
                    .child(kui_ui::text_el(ui, m.name).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate())
                    .child(kui_ui::text_el(ui, m.context_window).text_size(11.0).text_color(p.muted))
            );
        }
        defaults_card = defaults_card.child(menu);
    }

    // Auto explainer & 3D wheel
    if chat_is_auto {
        let wheel_ids: i64[6] = [0, 1, 3, 9, 12, 2];
        let wi = st.wheel_index % 6;
        let wm_prev = models[wheel_ids[(wi + 5) % 6]];
        let wm_cur = models[wheel_ids[wi]];
        let wm_next = models[wheel_ids[(wi + 1) % 6]];
        let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.024) };

        defaults_card = defaults_card.child(
            kui_ui::div(ui).px_pad(16.0).pb(12.0)
                .child(
                    kui_ui::div(ui).px_pad(18.0).py_pad(14.0).rounded(10.0).bg(frame_tint)
                        .flex_row().items_center().justify_between().gap(20.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "How Auto works", "Auto 自动路由原理")).text_size(13.0).font_medium().text_color(p.strong))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Auto picks the model and how long it thinks for each message – the strongest one for hard questions, a fast one for quick replies.", "Auto 会根据每条消息动态匹配推理深度——复杂问题调用最强主力模型，日常问答即时响应。")).text_size(12.0).text_color(p.muted).mb(6.0))
                                .child(
                                    kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.muted))
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "The best answer for what it costs", "平衡回答质量与推理成本")).text_size(12.0).text_color(p.text))
                                )
                                .child(
                                    kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.muted))
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Only models you've turned on, hosted in the EU first", "仅调用已启用模型，优先欧盟零留存节点")).text_size(12.0).text_color(p.text))
                                )
                        )
                        .child(
                            kui_ui::div(ui).id_u64(wheel_eid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                                .w(212.0).flex_none().flex_col().items_center().gap(4.0)
                                .child(
                                    kui_ui::div(ui).h(26.0).px_pad(10.0).opacity(0.45).flex_row().items_center().gap(7.0)
                                        .child(render_provider_glyph(ui, wm_prev.provider_idx, 13.0, p))
                                        .child(kui_ui::text_el(ui, wm_prev.name).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                                )
                                .child(
                                    kui_ui::div(ui).w_full().h(34.0).px_pad(12.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong)
                                        .flex_row().items_center().justify_center().gap(8.0)
                                        .child(render_provider_glyph(ui, wm_cur.provider_idx, 15.0, p))
                                        .child(kui_ui::text_el(ui, wm_cur.name).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                                )
                                .child(
                                    kui_ui::div(ui).h(26.0).px_pad(10.0).opacity(0.45).flex_row().items_center().gap(7.0)
                                        .child(render_provider_glyph(ui, wm_next.provider_idx, 13.0, p))
                                        .child(kui_ui::text_el(ui, wm_next.name).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                                )
                        )
                )
        );
    }

    // Row 2: Image model
    defaults_card = defaults_card.child(
        kui_ui::div(ui).min_h(56.0).pl(16.0).pr(12.0).py_pad(10.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between().gap(16.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Image model", "图像生成模型")).text_size(13.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Used when someone asks for a picture", "成员请求生成图片时默认使用的模型")).text_size(12.0).text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).id_u64(img_trg_eid).role(kgpui::Role.Button).tab_index(0)
                    .w(pick_w).flex_none().h(32.0).px_pad(10.0).rounded(7.0).bg(p.card)
                    .border_1().border_color(if img_open { p.ink } else { p.line_strong }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(render_provider_glyph(ui, img_m.provider_idx, 15.0, p))
                    .child(kui_ui::text_el(ui, img_m.name).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate())
                    .child(kui::pro_icon(ui, if img_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted))
            )
    );
    if img_open {
        var im = kui_ui::div(ui).ml(16.0).mr(16.0).mb(10.0).p(4.0).rounded(9.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_col().gap(1.0);
        for mi in 0..14 {
            let m = models[mi];
            if m.kind != ModelKind.Image { continue; }
            let sel = st.default_image_idx == mi;
            im = im.child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 140 + mi)).role(kgpui::Role.ListBoxOption).h(30.0).px_pad(10.0).rounded(6.0)
                    .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(render_provider_glyph(ui, m.provider_idx, 14.0, p))
                    .child(kui_ui::text_el(ui, m.name).flex_1().text_size(12.5).text_color(p.ink))
            );
        }
        defaults_card = defaults_card.child(im);
    }

    // Row 3: Fallback routing
    defaults_card = defaults_card.child(
        kui_ui::div(ui).min_h(56.0).pl(16.0).pr(12.0).py_pad(10.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between().gap(16.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Fallback routing", "故障回退路由")).text_size(13.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Automatically routes retries when the primary provider is rate-limited", "当主供应商限流或不可达时自动切换备用模型")).text_size(12.0).text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).id_u64(fb_trg_eid).role(kgpui::Role.Button).tab_index(0)
                    .w(pick_w).flex_none().h(32.0).px_pad(10.0).rounded(7.0).bg(p.card)
                    .border_1().border_color(if fb_open { p.ink } else { p.line_strong }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(render_provider_glyph(ui, fb_m.provider_idx, 15.0, p))
                    .child(kui_ui::text_el(ui, fb_m.name).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate())
                    .child(kui::pro_icon(ui, if fb_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted))
            )
    );
    if fb_open {
        var fm = kui_ui::div(ui).ml(16.0).mr(16.0).mb(10.0).p(4.0).rounded(9.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_col().gap(1.0);
        for mi in 0..14 {
            let m = models[mi];
            if m.kind != ModelKind.Chat || ((st.model_on_mask >> mi) & 1) == 0 { continue; }
            let sel = st.default_fallback_idx == mi;
            fm = fm.child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 180 + mi)).role(kgpui::Role.ListBoxOption).h(30.0).px_pad(10.0).rounded(6.0)
                    .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(render_provider_glyph(ui, m.provider_idx, 14.0, p))
                    .child(kui_ui::text_el(ui, m.name).flex_1().text_size(12.5).text_color(p.ink))
            );
        }
        defaults_card = defaults_card.child(fm);
    }

    // Toolbar: filter segmented + search + Custom model button
    let f_labels: const u8[:][4] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Chat", "对话"),
        kui::tr(ui, "Image", "图像"),
        kui::tr(ui, "Custom", "自定义"),
    ];
    var f_seg = kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_none().flex_row().items_center().gap(2.0);
    for fi in 0..4 {
        let act = filter_to_int(st.filter) == fi;
        var tab = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 220 + fi)).role(kgpui::Role.Tab).tab_index(0).selected(act)
            .h(24.0).px_pad(10.0).rounded(6.0).cursor_pointer()
            .bg(if act { p.card } else { kgpui::transparent_black() }).hover_bg(if act { p.card } else { p.hover })
            .flex_row().items_center()
            .child(kui_ui::text_el(ui, f_labels[fi]).text_size(12.0).font_medium().text_color(if act { p.ink } else { p.text }).whitespace_nowrap());
        if act { tab = tab.border_1().border_color(p.line); }
        f_seg = f_seg.child(tab);
    }

    let toolbar = kui_ui::div(ui).w_full().mt(24.0).flex_row().items_center().justify_between().gap(8.0)
        .child(f_seg)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).w(if narrow { 155.0 } else { 205.0 }).h(28.0).px_pad(9.0).rounded(7.0)
                        .bg(p.card).border_1().border_color(p.line_strong).flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Search, 13.5, p.muted))
                        .child(search_el)
                )
                .child(custom_btn)
        );

    // Regional provider groups
    var list_col = kui_ui::div(ui).w_full().flex_col();
    if st.custom_form_open {
        list_col = list_col.child(
            kui_ui::div(ui).w_full().mt(12.0).p(14.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add custom model", "添加自定义模型")).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Connect any OpenAI-compatible chat or image endpoint.", "接入任意标准 OpenAI 协议的对话或图像推理端点。")).text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).flex_1().h(32.0).px_pad(10.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(cname_el))
                        .child(kui_ui::div(ui).flex_1().h(32.0).px_pad(10.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(curl_el))
                        .child(custom_cancel)
                        .child(custom_add)
                )
        );
    }

    let regions: HostingRegion[2] = [HostingRegion.Eu, HostingRegion.Global];
    for ri in 0..2 {
        if st.filter == ModelFilter.Custom { continue; }
        let reg = regions[ri];
        var reg_sec = kui_ui::div(ui).w_full().mt(22.0).flex_col().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(if reg == HostingRegion.Eu {
                        kui_ui::div(ui).w(18.0).h(13.0).rounded(3.0).overflow_hidden().flex_none()
                            .child(kui_ui::svg_el(ui, EU_FLAG_SVG, 18.0, 20.0, p.blue))
                    } else {
                        kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted)
                    })
                    .child(kui_ui::text_el(ui, if reg == HostingRegion.Eu { kui::tr(ui, "Hosted in the EU", "欧盟托管") } else { kui::tr(ui, "Global", "全球节点") }).text_size(13.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, if reg == HostingRegion.Eu { kui::tr(ui, "Zero data retention, data stays in Frankfurt", "零数据留存，数据保留在法兰克福") } else { kui::tr(ui, "Runs where the provider runs it, mostly in the US", "在供应商原生计算区域运行（主要位于美国）") }).text_size(11.5).text_color(p.faint).truncate())
            );

        for pi in 0..5 {
            if provs[pi].region != reg { continue; }
            var total_c: i64 = 0;
            var on_c: i64 = 0;
            var match_c: i64 = 0;
            for mi in 0..14 {
                if models[mi].provider_idx != pi { continue; }
                total_c += 1;
                if ((st.model_on_mask >> mi) & 1) != 0 { on_c += 1; }
                let kind_ok = st.filter == ModelFilter.All
                    || (st.filter == ModelFilter.Chat && models[mi].kind == ModelKind.Chat)
                    || (st.filter == ModelFilter.Image && models[mi].kind == ModelKind.Image);
                let q_ok = st.search_q.len == 0 || kui::contains_ci(models[mi].name, st.search_q) || kui::contains_ci(provs[pi].name, st.search_q);
                if kind_ok && q_ok { match_c += 1; }
            }
            if match_c == 0 { continue; }

            let is_open = ((st.prov_expanded_mask >> pi) & 1) != 0 || st.search_q.len > 0;
            let ratio: f32 = if total_c > 0 { (on_c as f32) / total_c } else { 0.0 };

            var pcard = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 240 + pi)).role(kgpui::Role.Button).tab_index(0)
                        .min_h(52.0).px_pad(14.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(10.0)
                        .child(render_provider_tile(ui, pi, p))
                        .child(kui_ui::text_el(ui, provs[pi].name).flex_1().min_w(0.0).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::div(ui).w(44.0).flex_none().child(kui::pro_spring_bar(ui, ratio, if on_c > 0 { p.blue } else { p.faint }, 4.0)))
                        .child(kui::pro_badge(ui, str(on_c, " / ", total_c, " on"), kui::ProTone.Neutral, false))
                        .child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.faint))
                );

            if is_open {
                for mi in 0..14 {
                    let m = models[mi];
                    if m.provider_idx != pi { continue; }
                    let kind_ok = st.filter == ModelFilter.All
                        || (st.filter == ModelFilter.Chat && m.kind == ModelKind.Chat)
                        || (st.filter == ModelFilter.Image && m.kind == ModelKind.Image);
                    let q_ok = st.search_q.len == 0 || kui::contains_ci(m.name, st.search_q) || kui::contains_ci(provs[pi].name, st.search_q);
                    if !kind_ok || !q_ok { continue; }

                    var m_on = ((st.model_on_mask >> mi) & 1) != 0;
                    let sw_el, sw_hit = kui::pro_switch(ui, str(st.id_str, "-sw-", mi), m_on, "");
                    if sw_hit {
                        if m_on { st.model_on_mask = st.model_on_mask | (1 << mi); }
                        else { st.model_on_mask = st.model_on_mask & ~(1 << mi); }
                        st.toast_kind = 1;
                    }
                    let acc = access_from_int((st.model_access_packed >> (mi * 2)) & 3);

                    var name_row = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_wrap()
                        .child(kui_ui::text_el(ui, m.name).text_size(13.0).font_medium().text_color(p.strong));
                    if m.kind == ModelKind.Image {
                        name_row = name_row.child(kui::pro_badge(ui, "Image", kui::ProTone.Blue, false));
                    }
                    name_row = name_row
                        .child(kui::pro_badge(ui, m.context_window, kui::ProTone.Neutral, false))
                        .child(kui::pro_badge(ui, m.pricing, kui::ProTone.Neutral, false));

                    var info_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(name_row)
                        .child(kui_ui::text_el(ui, m.subtitle).text_size(11.5).text_color(p.muted));
                    if !m_on { info_col = info_col.opacity(0.5); }

                    pcard = pcard.child(
                        kui_ui::div(ui).min_h(54.0).pl(16.0).pr(14.0).py_pad(8.0).border_t_1().border_color(p.line)
                            .flex_row().items_center().justify_between().gap(12.0)
                            .child(info_col)
                            .child(
                                kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
                                    .child(
                                        kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 260 + mi)).role(kgpui::Role.Button).tab_index(0)
                                            .w(122.0).h(28.0).px_pad(8.0).rounded(6.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                                            .flex_row().items_center().gap(5.0)
                                            .child(kui::pro_icon(ui, access_icon(acc), 13.0, p.muted))
                                            .child(kui_ui::text_el(ui, access_label(ui, acc)).flex_1().min_w(0.0).text_size(11.5).text_color(p.ink).whitespace_nowrap().truncate())
                                    )
                                    .child(sw_el)
                            )
                    );
                }
            }
            reg_sec = reg_sec.child(pcard);
        }
        list_col = list_col.child(reg_sec);
    }

    if st.custom_added || st.filter == ModelFilter.Custom {
        if st.custom_added {
            let cname: const u8[:] = if st.custom_name.len > 0 { st.custom_name } else { "Llama 4 70B" };
            let curl: const u8[:] = if st.custom_url.len > 0 { st.custom_url } else { "https://inference.acme.internal/v1" };
            list_col = list_col.child(
                kui_ui::div(ui).w_full().mt(22.0).flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Terminal, 15.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Custom endpoints", "自定义端点")).text_size(13.0).font_medium().text_color(p.strong))
                    )
                    .child(
                        kui_ui::div(ui).w_full().p(14.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
                            .flex_row().items_center().justify_between()
                            .child(
                                kui_ui::div(ui).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, cname).text_size(13.0).font_medium().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, curl).text_size(11.5).font_mono().text_color(p.muted))
                            )
                            .child(kui::pro_badge(ui, "Self-hosted", kui::ProTone.Green, true))
                    )
            );
        } else {
            list_col = list_col.child(
                kui_ui::div(ui).w_full().mt(16.0)
                    .child(kui::pro_empty_state(ui, kui::ProIcon.Terminal, kui::tr(ui, "No custom endpoints yet", "暂无自定义端点"), kui::tr(ui, "Connect an OpenAI-compatible endpoint to expose self-hosted models.", "添加 OpenAI 兼容端点即可启用自托管模型。")))
            );
        }
    }

    // BYOK API Keys section
    let key_provs: const u8[:][5] = ["Anthropic", "OpenAI", "Google Gemini", "Mistral", "xAI"];
    let key_masks: const u8[:][5] = ["sk-ant-••••••••7f2a", "sk-proj-••••••••91c4", "AIza••••••••4b8e", "ms-live-••••••••3a09", "xai-••••••••6d12"];
    var keys_sec = kui_ui::div(ui).w_full().mt(26.0).flex_col()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_end().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "API keys", "API 密钥 (BYOK)")).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Bring your own key and that provider bills you directly – its usage no longer counts toward your plan.", "配置自有密钥后由供应商直接计费，相关调用不再消耗团队套餐额度。")).text_size(12.5).text_color(p.muted))
                )
                .child(add_key_btn)
        );

    if st.key_form_open {
        var prow = kui_ui::div(ui).flex_row().items_center().gap(5.0).flex_wrap();
        for ki in 0..5 {
            let act = st.key_provider_idx == ki;
            prow = prow.child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 320 + ki)).role(kgpui::Role.Button).tab_index(0)
                    .h(26.0).px_pad(9.0).rounded(6.0).bg(if act { p.select } else { p.chip }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(6.0)
                    .child(render_provider_glyph(ui, ki, 13.0, p))
                    .child(kui_ui::text_el(ui, key_provs[ki]).text_size(11.5).text_color(p.ink).whitespace_nowrap())
            );
        }
        var khead = kui_ui::div(ui).flex_row().items_center().justify_between()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Add provider API key", "添加供应商 API 密钥")).text_size(13.0).font_medium().text_color(p.strong));
        if st.key_tested { khead = khead.child(kui::pro_badge(ui, "Connected · 38ms", kui::ProTone.Green, true)); }

        keys_sec = keys_sec.child(
            kui_ui::div(ui).w_full().mt(10.0).p(14.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(9.0)
                .child(khead)
                .child(prow)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).flex_1().h(32.0).px_pad(10.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(ksec_el))
                        .child(key_test_btn)
                        .child(key_cancel_btn)
                        .child(key_save_btn)
                )
        );
    }

    if (st.key_saved_mask & 31) == 0 {
        let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
        keys_sec = keys_sec.child(
            kui_ui::div(ui).w_full().mt(12.0).py_pad(28.0).px_pad(20.0).rounded(12.0).bg(frame_tint).border_1().border_color(p.line)
                .flex_col().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).size(38.0).rounded(10.0).bg(p.chip).flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, SVG_KEY, 18.0, 24.0, p.muted))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "No API keys", "尚未添加 API 密钥")).text_size(13.5).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Usage runs on your plan until you add a provider's key.", "在添加自有供应商密钥前，所有调用将计入团队套餐额度。")).text_size(12.5).text_color(p.muted).text_center())
                .child(empty_add_key)
        );
    } else {
        var kcard = kui_ui::div(ui).w_full().mt(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col();
        var krow_idx: i64 = 0;
        for ki in 0..5 {
            if ((st.key_saved_mask >> ki) & 1) == 0 { continue; }
            let rev = ((st.key_revealed_mask >> ki) & 1) != 0;
            var krow = kui_ui::div(ui).min_h(52.0).pl(14.0).pr(12.0).py_pad(8.0).flex_row().items_center().justify_between().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(kui::pro_app_tile(ui, key_provs[ki], 28.0))
                        .child(
                            kui_ui::div(ui).flex_col().gap(1.0)
                                .child(
                                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                        .child(kui_ui::text_el(ui, key_provs[ki]).text_size(13.0).font_medium().text_color(p.strong))
                                        .child(kui::pro_badge(ui, kui::tr(ui, "Verified", "已验证"), kui::ProTone.Green, false))
                                )
                                .child(kui_ui::text_el(ui, if rev { "sk-live-9f8a4c2d1e7b6035a9c4e210" } else { key_masks[ki] }).text_size(11.5).font_mono().text_color(p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 340 + ki)).size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Eye, 14.0, if rev { p.ink } else { p.muted })))
                        .child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 360 + ki)).size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, p.muted)))
                );
            if krow_idx > 0 { krow = krow.border_t_1().border_color(p.line); }
            kcard = kcard.child(krow);
            krow_idx += 1;
        }
        keys_sec = keys_sec.child(kcard);
    }

    let scroll_col = kui_ui::div(ui)
        .w_full().max_w(720.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Models", "模型")).text_size(22.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Choose the models people in your workspace can use.", "管理工作区成员可用的模型、路由规则与自有密钥。")).text_size(13.0).text_color(p.text).mt(3.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Defaults", "默认设置")).text_size(14.0).font_medium().text_color(p.strong).mt(22.0))
        .child(defaults_card)
        .child(toolbar)
        .child(list_col)
        .child(keys_sec);

    var page = kui_ui::div(ui)
        .relative().size_full().bg(p.panel).overflow_hidden()
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "scroll")).size_full().overflow_y_scroll()
                .pt(22.0).pb(36.0).px_pad(if narrow { 18.0 } else { 28.0 })
                .flex_col().items_center().child(scroll_col)
        );

    if st.toast_kind != 0 {
        let tmsg = if st.toast_kind == 1 { kui::tr(ui, "Model routing updated", "模型路由设置已更新") }
            else if st.toast_kind == 2 { kui::tr(ui, "Custom endpoint added", "已添加自定义模型端点") }
            else if st.toast_kind == 3 { kui::tr(ui, "API key saved", "API 密钥已保存") }
            else if st.toast_kind == 4 { kui::tr(ui, "Connection verified · 38ms", "连接验证通过 · 38ms") }
            else { kui::tr(ui, "API key removed", "已移除 API 密钥") };
        page = page.child(kui_ui::div(ui).absolute().top(12.0).right(14.0).child(kui::pro_toast_banner(ui, tmsg, p.green)));
    }

    let navs = settings_nav_items(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, page, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:settings-models");
    let sid2 = kui_ui::eid_child(sid, "s2");
    let sid3 = kui_ui::eid_child(sid, "s3");
    let sq_id = kui_ui::eid_child(sid, "sq");
    let cn_id = kui_ui::eid_child(sid, "cn");
    let cu_id = kui_ui::eid_child(sid, "cu");
    let ks_id = kui_ui::eid_child(sid, "ks");

    var b1: i64 = 0;
    var b2: i64 = 0;
    var b3: i64 = 0;
    var side_closed = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = default_on_mask() | (1 << 16); // prov_expanded=1 (Anthropic)
        }
        b1 = r.int_val;
        side_closed = r.bool_val;
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.int_val = default_access_packed();
        }
        b2 = r2.int_val;
    }
    {
        let r3 .= ui.state_of(sid3);
        if !r3.initialized {
            r3.initialized = true;
            // default_chat=0, fb=1, img=6
            r3.int_val = (1 << 4) | (6 << 8);
        }
        b3 = r3.int_val;
    }

    let om_v = (b3 >> 14) & 3;
    let om = if om_v == 1 { OpenMenu.ChatDefault } else if om_v == 2 { OpenMenu.FallbackDefault } else if om_v == 3 { OpenMenu.ImageDefault } else { OpenMenu.None };

    var st = State {
        id_str: "settings-models",
        default_chat_idx: b3 & 15,
        default_fallback_idx: (b3 >> 4) & 15,
        default_image_idx: (b3 >> 8) & 15,
        filter: filter_from_int((b3 >> 12) & 3),
        open_menu: om,
        prov_expanded_mask: (b1 >> 16) & 31,
        model_on_mask: b1 & 0x3FFF,
        model_access_packed: b2,
        wheel_index: (b3 >> 16) & 7,
        custom_form_open: ((b3 >> 19) & 1) != 0,
        custom_kind: ModelKind.Chat,
        custom_added: ((b3 >> 20) & 1) != 0,
        key_form_open: ((b3 >> 21) & 1) != 0,
        key_provider_idx: (b3 >> 22) & 7,
        key_tested: ((b3 >> 25) & 1) != 0,
        key_saved_mask: (b3 >> 26) & 31,
        key_revealed_mask: (b3 >> 31) & 31,
        search_q: ui.read_text_state(sq_id, ""),
        custom_name: ui.read_text_state(cn_id, ""),
        custom_url: ui.read_text_state(cu_id, ""),
        key_secret: ui.read_text_state(ks_id, ""),
        toast_kind: (b1 >> 22) & 7,
        active_nav: 6,
        sidebar_open: !side_closed,
    };

    let el = st.render(ui);

    ui.write_text_state(sq_id, st.search_q);
    ui.write_text_state(cn_id, st.custom_name);
    ui.write_text_state(cu_id, st.custom_url);
    ui.write_text_state(ks_id, st.key_secret);

    let om_out = match st.open_menu { None => 0, ChatDefault => 1, FallbackDefault => 2, ImageDefault => 3 };
    {
        let rw .= ui.state_of(sid);
        rw.int_val = (st.model_on_mask & 0x3FFF) | ((st.prov_expanded_mask & 31) << 16) | ((st.toast_kind & 7) << 22);
        rw.bool_val = !st.sidebar_open;
    }
    {
        let rw2 .= ui.state_of(sid2);
        rw2.int_val = st.model_access_packed;
    }
    {
        let rw3 .= ui.state_of(sid3);
        rw3.int_val = (st.default_chat_idx & 15)
            | ((st.default_fallback_idx & 15) << 4)
            | ((st.default_image_idx & 15) << 8)
            | ((filter_to_int(st.filter) & 3) << 12)
            | ((om_out & 3) << 14)
            | ((st.wheel_index & 7) << 16)
            | (if st.custom_form_open { 1 << 19 } else { 0 })
            | (if st.custom_added { 1 << 20 } else { 0 })
            | (if st.key_form_open { 1 << 21 } else { 0 })
            | ((st.key_provider_idx & 7) << 22)
            | (if st.key_tested { 1 << 25 } else { 0 })
            | ((st.key_saved_mask & 31) << 26)
            | ((st.key_revealed_mask & 31) << 31);
    }
    el
}
