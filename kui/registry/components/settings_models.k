// SettingsModels — Workspace AI model routing, regional provider controls (EU / Global / Custom),
// dynamic 5-slot Auto drum wheel explainer, expandable per-model access scope strips,
// dynamic custom OpenAI-compatible endpoints, and masked BYOK API key management inside AppShell.
// 1:1 source-level pure-K port of KUI registry/src/components/settings_models.rs.

namespace kui_settings_models;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const MAX_PROVIDERS: i64 = 8;
const MAX_MODELS_PER_PROVIDER: i64 = 10;
const MAX_API_KEYS: i64 = 16;
const MAX_EVENTS: i64 = 8;

const SVG_KEY: const u8[:] = "<path d=\"M13.4998 13.5C15.1242 14.1962 15.9365 14.5443 16.7554 14.4351C16.8478 14.4227 16.9396 14.4061 17.0305 14.3852C17.8357 14.2003 18.4742 13.5894 19.7513 12.3676L19.9012 12.2242C20.8695 11.2559 21.3537 10.7717 21.4713 9.78342C21.5889 8.79514 21.3365 8.38218 20.8317 7.55626C20.3833 6.82247 19.7571 5.98593 18.8855 5.11433C18.0139 4.24272 17.1773 3.61654 16.4435 3.16808C15.6176 2.66332 15.2047 2.41094 14.2164 2.52851C13.2281 2.64609 12.7439 3.13027 11.7756 4.09863L11.6322 4.24843C10.4105 5.52557 9.7996 6.16413 9.61466 6.96941C9.59382 7.0602 9.57721 7.1519 9.56489 7.24423C9.45564 8.06322 9.80375 8.87548 10.5 10.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10.5002 10.499L2.50021 18.4997V21.4997H5.50021V19.4997H7.50021V17.4997H9.50021L13.5002 13.4997\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17.0002 7L16.0002 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const EU_FLAG_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"28\" viewBox=\"0 0 20 14\"><rect width=\"20\" height=\"14\" rx=\"2.5\" fill=\"#1c3f94\"/><circle cx=\"10\" cy=\"2.8\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"12.1\" cy=\"3.36\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"13.64\" cy=\"4.9\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"14.2\" cy=\"7.0\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"13.64\" cy=\"9.1\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"12.1\" cy=\"10.64\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"10\" cy=\"11.2\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"7.9\" cy=\"10.64\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"6.36\" cy=\"9.1\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"5.8\" cy=\"7.0\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"6.36\" cy=\"4.9\" r=\"0.78\" fill=\"#ffcc00\"/><circle cx=\"7.9\" cy=\"3.36\" r=\"0.78\" fill=\"#ffcc00\"/></svg>";

const ANTHROPIC_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\"><path fill=\"#D97757\" d=\"m4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0608-.7467.2307-.2429 1.9064-1.3114Z\"/></svg>";

const GEMINI_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\"><path fill=\"#2E7BFF\" d=\"M11.04 19.32Q12 21.51 12 24q0-2.49.93-4.68.96-2.19 2.58-3.81t3.81-2.55Q21.51 12 24 12q-2.49 0-4.68-.93a12.3 12.3 0 0 1-3.81-2.58 12.3 12.3 0 0 1-2.58-3.81Q12 2.49 12 0q0 2.49-.96 4.68-.93 2.19-2.55 3.81a12.3 12.3 0 0 1-3.81 2.58Q2.49 12 0 12q2.49 0 4.68.96 2.19.93 3.81 2.55t2.55 3.81\"/></svg>";

const MISTRAL_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"-2 -2 29 29\"><rect x=\"0\" y=\"0\" width=\"5\" height=\"5\" fill=\"#FFD800\"/><rect x=\"20\" y=\"0\" width=\"5\" height=\"5\" fill=\"#FFD800\"/><rect x=\"0\" y=\"5\" width=\"5\" height=\"5\" fill=\"#FFAF00\"/><rect x=\"5\" y=\"5\" width=\"5\" height=\"5\" fill=\"#FFAF00\"/><rect x=\"15\" y=\"5\" width=\"5\" height=\"5\" fill=\"#FFAF00\"/><rect x=\"20\" y=\"5\" width=\"5\" height=\"5\" fill=\"#FFAF00\"/><rect x=\"0\" y=\"10\" width=\"5\" height=\"5\" fill=\"#FF8205\"/><rect x=\"5\" y=\"10\" width=\"5\" height=\"5\" fill=\"#FF8205\"/><rect x=\"10\" y=\"10\" width=\"5\" height=\"5\" fill=\"#FF8205\"/><rect x=\"15\" y=\"10\" width=\"5\" height=\"5\" fill=\"#FF8205\"/><rect x=\"20\" y=\"10\" width=\"5\" height=\"5\" fill=\"#FF8205\"/><rect x=\"0\" y=\"15\" width=\"5\" height=\"5\" fill=\"#FA500F\"/><rect x=\"10\" y=\"15\" width=\"5\" height=\"5\" fill=\"#FA500F\"/><rect x=\"20\" y=\"15\" width=\"5\" height=\"5\" fill=\"#FA500F\"/><rect x=\"0\" y=\"20\" width=\"5\" height=\"5\" fill=\"#E10500\"/><rect x=\"20\" y=\"20\" width=\"5\" height=\"5\" fill=\"#E10500\"/></svg>";

// --- Key & Buffer Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn switch_eid(id_str: const u8[:], pi: i64, mi: i64) -> u64 {
    kui_ui::eid_hash(str(id_str, "-sw-", pi, "-", mi))
}

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_clip(s, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(s, 24);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ws_cp(cp: u32) -> bool {
    cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r'
        || cp == 0x0B || cp == 0x0C || cp == 0x00A0
        || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A)
        || cp == 0x2028 || cp == 0x2029 || cp == 0x202F
        || cp == 0x205F || cp == 0x3000
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < s.len {
        let cp, nxt = kui_ui::utf8_next(s, lo);
        if !is_ws_cp(cp) { break; }
        if nxt <= lo { lo += 1; } else { lo = nxt; }
    }
    var hi: i64 = s.len;
    while hi > lo {
        var prev = hi - 1;
        while prev > lo && (s[prev] & 0xc0) == 0x80 { prev -= 1; }
        let cp, _ = kui_ui::utf8_next(s, prev);
        if !is_ws_cp(cp) { break; }
        hi = prev;
    }
    s[lo..hi]
}

fn slugify_model_name(name: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    var off: i64 = 0;
    while off < name.len {
        let cp, nxt = kui_ui::utf8_next(name, off);
        if nxt <= off { off += 1; } else { off = nxt; }
        if out.len >= 48 { break; }
        if (cp >= 'a' && cp <= 'z') || (cp >= '0' && cp <= '9') {
            out.push(cp as u8);
        } else if cp >= 'A' && cp <= 'Z' {
            out.push((cp + 32) as u8);
        } else {
            out.push('-');
        }
    }
    out
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Hosting residency region for a model provider group.
enum HostingRegion {
    Eu,
    Global,
    Custom,
}

fn region_title(ui: const kui_ui::Ui&, reg: HostingRegion) -> const u8[:] {
    match reg {
        Eu => kui::tr(ui, "Hosted in the EU", "欧盟托管"),
        Global => kui::tr(ui, "Global", "全球节点"),
        Custom => kui::tr(ui, "Custom endpoints", "自定义端点"),
    }
}

fn region_note(ui: const kui_ui::Ui&, reg: HostingRegion) -> const u8[:] {
    match reg {
        Eu => kui::tr(ui, "Zero data retention, data stays in Frankfurt", "零数据留存，数据保留在法兰克福"),
        Global => kui::tr(ui, "Runs where the provider runs it, mostly in the US", "在供应商原生计算区域运行（主要位于美国）"),
        Custom => kui::tr(ui, "OpenAI-compatible endpoints managed by your workspace", "由工作区自行托管的 OpenAI 标准模型接口"),
    }
}

// Modality category of a workspace model.
enum ModelKind {
    Chat,
    Image,
}

// Filter segment on the models toolbar.
enum ModelFilter {
    All,
    Chat,
    Image,
    Custom,
}

fn filter_label(ui: const kui_ui::Ui&, f: ModelFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Chat => kui::tr(ui, "Chat", "对话"),
        Image => kui::tr(ui, "Image", "图像"),
        Custom => kui::tr(ui, "Custom", "自定义"),
    }
}

fn filter_to_int(f: ModelFilter) -> i64 {
    match f {
        All => 0,
        Chat => 1,
        Image => 2,
        Custom => 3,
    }
}

fn filter_from_int(v: i64) -> ModelFilter {
    if v == 1 { return ModelFilter.Chat; }
    if v == 2 { return ModelFilter.Image; }
    if v == 3 { return ModelFilter.Custom; }
    ModelFilter.All
}

// Workspace role scope allowed to invoke a model.
enum ModelAccess {
    Everyone,
    AdminsOnly,
    Engineering,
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

fn access_to_int(a: ModelAccess) -> i64 {
    match a {
        Everyone => 0,
        AdminsOnly => 1,
        Engineering => 2,
    }
}

fn access_from_int(v: i64) -> ModelAccess {
    if v == 1 { return ModelAccess.AdminsOnly; }
    if v == 2 { return ModelAccess.Engineering; }
    ModelAccess.Everyone
}

// One configurable model entry inside a ModelProvider (1:1 with Rust ModelEntry).
struct WorkspaceModel {
    id: u8[..64] = [],
    name: u8[..64] = [],
    subtitle: u8[..128] = [],
    kind: ModelKind = ModelKind.Chat,
    context_window: u8[..16] = [],
    pricing: u8[..24] = [],
    enabled: bool = false,
    access: ModelAccess = ModelAccess.Everyone,
}

type ModelEntry = WorkspaceModel;

fn workspace_model_new(
    id: const u8[:],
    name: const u8[:],
    subtitle: const u8[:],
    kind: ModelKind,
    context_window: const u8[:],
    pricing: const u8[:],
    enabled: bool,
) -> WorkspaceModel {
    WorkspaceModel {
        id: buf64(id),
        name: buf64(name),
        subtitle: buf128(subtitle),
        kind: kind,
        context_window: buf16(context_window),
        pricing: buf24(pricing),
        enabled: enabled,
        access: ModelAccess.Everyone,
    }
}

fn model_entry_new(
    id: const u8[:],
    name: const u8[:],
    subtitle: const u8[:],
    kind: ModelKind,
    context_window: const u8[:],
    pricing: const u8[:],
    enabled: bool,
) -> ModelEntry {
    workspace_model_new(id, name, subtitle, kind, context_window, pricing, enabled)
}

fn with_access(m: WorkspaceModel, access: ModelAccess) -> WorkspaceModel {
    var out = m;
    out.access = access;
    out
}

// Provider group containing one or more model rows (1:1 with Rust ModelProvider).
struct ModelProvider {
    id: u8[..48] = [],
    name: u8[..48] = [],
    logo: u8[..48] = [],
    region: HostingRegion = HostingRegion.Eu,
    expanded: bool = false,
    models: WorkspaceModel[..10] = [],
}

fn model_provider_new(
    id: const u8[:],
    name: const u8[:],
    logo: const u8[:],
    region: HostingRegion,
    expanded: bool,
    models: const WorkspaceModel[:],
) -> ModelProvider {
    var prov = ModelProvider {
        id: buf48(id),
        name: buf48(name),
        logo: buf48(logo),
        region: region,
        expanded: expanded,
        models: [],
    };
    let n = min(models.len, MAX_MODELS_PER_PROVIDER);
    for i in 0..n {
        prov.models.push(models[i]);
    }
    prov
}

fn enabled_count(prov: const ModelProvider&) -> i64 {
    var count: i64 = 0;
    for i in 0..prov.models.len {
        if prov.models[i].enabled {
            count += 1;
        }
    }
    count
}

// Bring-your-own-key credential stored for direct provider billing.
struct ProviderApiKey {
    provider: u8[..48] = [],
    masked: u8[..64] = [],
    raw_preview: u8[..128] = [],
    added: u8[..48] = [],
    verified: bool = false,
}

fn provider_api_key_new(
    provider: const u8[:],
    masked: const u8[:],
    added: const u8[:],
) -> ProviderApiKey {
    let m = buf64(masked);
    ProviderApiKey {
        provider: buf48(provider),
        masked: m,
        raw_preview: buf128(masked),
        added: buf48(added),
        verified: false,
    }
}

// Mask a raw API key string while preserving recognizable prefix and last 4 chars (1:1 Rust).
fn mask_api_key(raw: const u8[:]) -> u8[..64] {
    let trimmed = trim_slice(raw);
    var starts: i64[..257] = [];
    var off: i64 = 0;
    while off < trimmed.len && starts.len < 256 {
        starts.push(off);
        let _, nxt = kui_ui::utf8_next(trimmed, off);
        if nxt <= off { off += 1; } else { off = nxt; }
    }
    starts.push(trimmed.len);
    let char_len = starts.len - 1;

    var out: u8[..64] = [];
    let dots: const u8[:] = "••••••••";
    if char_len <= 8 {
        out.append(dots);
        let tail_start = if char_len >= 2 { starts[char_len - 2] } else { 0 };
        let tail = trimmed[tail_start..trimmed.len];
        let rem = max(0, 64 - out.len);
        let tn = utf8_clip(tail, rem);
        if tn > 0 { out.append(tail[0..tn]); }
        return out;
    }

    let is_ant = trimmed.len >= 7 && trimmed[0..7] == "sk-ant-";
    let prefix_chars: i64 = if is_ant { 7 } else { 4 };
    let pre = trimmed[0..starts[prefix_chars]];
    let suf = trimmed[starts[char_len - 4]..trimmed.len];

    let pn = utf8_clip(pre, 24);
    if pn > 0 { out.append(pre[0..pn]); }
    let drem = max(0, 64 - out.len);
    let dn = utf8_clip(dots, drem);
    if dn > 0 { out.append(dots[0..dn]); }
    let srem = max(0, 64 - out.len);
    let sn = utf8_clip(suf, srem);
    if sn > 0 { out.append(suf[0..sn]); }
    out
}

// Snapshot of all workspace model settings emitted on save/change.
struct ModelSettingsSnapshot {
    default_chat: u8[..64] = [],
    default_fallback: u8[..64] = [],
    default_image: u8[..64] = [],
    providers: ModelProvider[..8] = [],
    keys: ProviderApiKey[..16] = [],
}

// Events emitted by SettingsModelsScreen.
enum SettingsModelsEvent {
    Navigate { label: u8[..64] },
    Saved { snapshot: ModelSettingsSnapshot },
    KeyTested { provider: u8[..48], ok: bool },
}

// Filtered provider match pair (K equivalent of Rust `(usize, Vec<usize>)`).
struct FilteredProvider {
    provider_idx: i64 = 0,
    model_indices: i64[..10] = [],
}

// Default sample providers matching the reference `Settings / Models` specification.
fn default_model_providers() -> ModelProvider[..8] {
    var out: ModelProvider[..8] = [];

    let anth_models: WorkspaceModel[3] = [
        model_entry_new("claude-opus-5-5", "Claude Opus 5.5", "Hosted by Anthropic in the EU", ModelKind.Chat, "200k", "$15 / $75", true),
        model_entry_new("claude-sonnet-5-5", "Claude Sonnet 5.5", "Hosted by Anthropic in the EU", ModelKind.Chat, "200k", "$3 / $15", true),
        model_entry_new("claude-haiku-5-5", "Claude Haiku 5.5", "Hosted by Anthropic in the EU", ModelKind.Chat, "200k", "$0.80 / $4", true),
    ];
    out.push(model_provider_new("anthropic", "Anthropic", "Anthropic", HostingRegion.Eu, true, anth_models));

    let oai_models: WorkspaceModel[4] = [
        model_entry_new("gpt-6", "GPT-6", "Hosted by OpenAI in the EU", ModelKind.Chat, "256k", "$5 / $15", true),
        model_entry_new("gpt-6-mini", "GPT-6 mini", "Hosted by OpenAI in the EU", ModelKind.Chat, "256k", "$0.40 / $1.60", true),
        model_entry_new("gpt-5-6", "GPT-5.6", "Hosted by OpenAI in the EU", ModelKind.Chat, "128k", "$2.50 / $10", false).with_access(ModelAccess.AdminsOnly),
        model_entry_new("gpt-image", "GPT Image 2", "Hosted by OpenAI in the EU", ModelKind.Image, "Image", "$0.04 / img", true),
    ];
    out.push(model_provider_new("openai", "OpenAI", "OpenAI", HostingRegion.Eu, false, oai_models));

    let mistral_models: WorkspaceModel[2] = [
        model_entry_new("mistral-large-3", "Mistral Large 3", "Hosted by Mistral in the EU", ModelKind.Chat, "128k", "$2 / $6", false),
        model_entry_new("mistral-medium-3", "Mistral Medium 3", "Hosted by Mistral in the EU", ModelKind.Chat, "128k", "$0.40 / $2", false),
    ];
    out.push(model_provider_new("mistral", "Mistral", "Mistral", HostingRegion.Eu, false, mistral_models));

    let google_models: WorkspaceModel[3] = [
        model_entry_new("gemini-3-pro", "Gemini 3 Pro", "Hosted by Google", ModelKind.Chat, "2M", "$1.25 / $5", true),
        model_entry_new("gemini-3-flash", "Gemini 3 Flash", "Hosted by Google", ModelKind.Chat, "1M", "$0.10 / $0.40", false),
        model_entry_new("imagen-5", "Imagen 5", "Hosted by Google", ModelKind.Image, "Image", "$0.03 / img", false),
    ];
    out.push(model_provider_new("google", "Google", "Google Gemini", HostingRegion.Global, false, google_models));

    let xai_models: WorkspaceModel[2] = [
        model_entry_new("grok-4", "Grok 4", "Hosted by xAI", ModelKind.Chat, "256k", "$3 / $15", true),
        model_entry_new("grok-4-mini", "Grok 4 mini", "Hosted by xAI", ModelKind.Chat, "128k", "$0.30 / $1.20", false).with_access(ModelAccess.AdminsOnly),
    ];
    out.push(model_provider_new("xai", "xAI", "xAI", HostingRegion.Global, false, xai_models));

    out
}

fn is_model_enabled(providers: const ModelProvider[:], target: const u8[:], kind: ModelKind) -> bool {
    for pi in 0..providers.len {
        for mi in 0..providers[pi].models.len {
            let m = providers[pi].models[mi];
            if m.id == target && m.kind == kind && m.enabled {
                return true;
            }
        }
    }
    false
}

fn first_enabled_model_id(providers: const ModelProvider[:], kind: ModelKind) -> u8[..64] {
    for pi in 0..providers.len {
        for mi in 0..providers[pi].models.len {
            let m = providers[pi].models[mi];
            if m.kind == kind && m.enabled {
                return m.id;
            }
        }
    }
    buf64("auto")
}

// Reconcile default model ids when a model is disabled (`chat` falls back to `"auto"`).
fn reconcile_model_defaults(
    providers: const ModelProvider[:],
    default_chat: u8[..64]&,
    default_fallback: u8[..64]&,
    default_image: u8[..64]&,
) {
    if default_chat != "auto" && !is_model_enabled(providers, default_chat, ModelKind.Chat) {
        default_chat = buf64("auto");
    }
    if !is_model_enabled(providers, default_fallback, ModelKind.Chat) {
        default_fallback = first_enabled_model_id(providers, ModelKind.Chat);
    }
    if default_image != "auto" && !is_model_enabled(providers, default_image, ModelKind.Image) {
        default_image = first_enabled_model_id(providers, ModelKind.Image);
    }
}

// Filter providers and models against the active ModelFilter and search query.
fn filter_model_providers(
    providers: const ModelProvider[:],
    filter: ModelFilter,
    query: const u8[:],
) -> FilteredProvider[..8] {
    let q = trim_slice(query);
    var out: FilteredProvider[..8] = [];
    for pi in 0..providers.len {
        let prov = providers[pi];
        if filter == ModelFilter.Custom && prov.region != HostingRegion.Custom {
            continue;
        }
        let prov_matches_q = q.len > 0 && kui::contains_ci(prov.name, q);
        var model_indices: i64[..10] = [];
        for mi in 0..prov.models.len {
            let m = prov.models[mi];
            let kind_ok = match filter {
                All => true,
                Custom => true,
                Chat => m.kind == ModelKind.Chat,
                Image => m.kind == ModelKind.Image,
            };
            if !kind_ok { continue; }
            let text_ok = q.len == 0
                || prov_matches_q
                || kui::contains_ci(m.name, q)
                || kui::contains_ci(m.id, q)
                || kui::contains_ci(m.subtitle, q);
            if text_ok && model_indices.len < MAX_MODELS_PER_PROVIDER {
                model_indices.push(mi);
            }
        }
        if model_indices.len > 0 && out.len < MAX_PROVIDERS {
            out.push(FilteredProvider {
                provider_idx: pi,
                model_indices: model_indices,
            });
        }
    }
    out
}

// --- Open Menu State ---

enum OpenMenu {
    None,
    ChatDefault,
    FallbackDefault,
    ImageDefault,
    Access { pi: i64, mi: i64 },
    KeyProvider,
}

fn is_menu_none(m: OpenMenu) -> bool {
    match m { None => true, _ => false }
}

fn is_menu_chat(m: OpenMenu) -> bool {
    match m { ChatDefault => true, _ => false }
}

fn is_menu_fallback(m: OpenMenu) -> bool {
    match m { FallbackDefault => true, _ => false }
}

fn is_menu_image(m: OpenMenu) -> bool {
    match m { ImageDefault => true, _ => false }
}

fn is_menu_key_provider(m: OpenMenu) -> bool {
    match m { KeyProvider => true, _ => false }
}

fn is_menu_access(m: OpenMenu, target_pi: i64, target_mi: i64) -> bool {
    match m {
        Access acc => acc.pi == target_pi && acc.mi == target_mi,
        _ => false,
    }
}

struct WheelEntry {
    name: u8[..64] = [],
    logo: u8[..48] = [],
}

// --- Main Screen Struct ---

struct SettingsModelsScreen {
    id_str: const u8[:] = "settings-models",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-models-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 6,
        back_label: "Settings",
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        ..
    },
    workspace: u8[..64] = [],
    user_name: u8[..64] = [],
    user_email: u8[..128] = [],
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    providers: ModelProvider[..8] = [],
    default_chat: u8[..64] = [],
    default_fallback: u8[..64] = [],
    default_image: u8[..64] = [],
    keys: ProviderApiKey[..16] = [],
    revealed_keys: bool[16] = [false; 16],
    filter: ModelFilter = ModelFilter.All,
    open_menu: OpenMenu = OpenMenu.None,
    wheel_index: i64 = 0,
    wheel_prev: i64 = 0,
    wheel_anim_start: f64 = -10.0,
    custom_form_open: bool = false,
    custom_kind: ModelKind = ModelKind.Chat,
    key_form_open: bool = false,
    key_provider: u8[..48] = [],
    key_test_banner: u8[..64] = [],
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    search_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    custom_name_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    custom_url_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    key_secret_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Password, masked: true, .. },
    started_at: f64 = -1.0,
    page_width: f32 = 920.0,
    last_vp_w: f32 = 0.0,
    events: SettingsModelsEvent[..8] = [],
}

type State = SettingsModelsScreen;

fn init_editors(s: SettingsModelsScreen&, base: u64) {
    s.search_ed = kui::Editor { id: key(base, "search-editor"), mode: kui::InputMode.Search, .. };
    s.custom_name_ed = kui::Editor { id: key(base, "custom-name-editor"), mode: kui::InputMode.Single, .. };
    s.custom_url_ed = kui::Editor { id: key(base, "custom-url-editor"), mode: kui::InputMode.Single, .. };
    s.key_secret_ed = kui::Editor { id: key(base, "key-secret-editor"), mode: kui::InputMode.Password, masked: true, .. };
}

fn ensure_editors(s: SettingsModelsScreen&, base: u64) {
    let want = key(base, "search-editor");
    if s.search_ed.id != want {
        init_editors(s, base);
    }
}

fn init_screen(s: SettingsModelsScreen&, id: const u8[:]) {
    let base = kui_ui::eid_hash(id);
    s.id_str = id;
    s.shell = kui::app_shell_with_active(
        kui::app_shell_with_preset(
            kui::app_shell_new("settings-models-shell", kui::AppShellLayout.Inset),
            kui::AppShellPreset.Settings,
        ),
        6,
    );
    s.workspace = buf64("Acme");
    s.user_name = buf64("Alex Morgan");
    s.user_email = buf128("alex@acme.ai");
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.providers = default_model_providers();
    s.default_chat = buf64("auto");
    s.default_fallback = buf64("claude-sonnet-5-5");
    s.default_image = buf64("gpt-image");
    s.keys.resize(0);
    for i in 0..16 { s.revealed_keys[i] = false; }
    s.filter = ModelFilter.All;
    s.open_menu = OpenMenu.None;
    s.wheel_index = 0;
    s.wheel_prev = 0;
    s.wheel_anim_start = -10.0;
    s.custom_form_open = false;
    s.custom_kind = ModelKind.Chat;
    s.key_form_open = false;
    s.key_provider = buf48("Anthropic");
    s.key_test_banner.resize(0);
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.page_width = 920.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
    init_editors(s, base);
}

fn new(id: const u8[:] = "settings-models") -> SettingsModelsScreen {
    var s = SettingsModelsScreen {};
    init_screen(s, id);
    s
}

// --- Builders & Mutators (1:1 Rust Parity) ---

fn standalone(s: SettingsModelsScreen) -> SettingsModelsScreen {
    var out = s;
    out.standalone = true;
    out
}

fn with_standalone(s: SettingsModelsScreen, is_standalone: bool) -> SettingsModelsScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn with_workspace(s: SettingsModelsScreen, workspace: const u8[:]) -> SettingsModelsScreen {
    var out = s;
    out.workspace = buf64(workspace);
    out
}

fn with_user(s: SettingsModelsScreen, name: const u8[:], email: const u8[:]) -> SettingsModelsScreen {
    var out = s;
    out.user_name = buf64(name);
    out.user_email = buf128(email);
    out
}

fn with_providers(s: SettingsModelsScreen, providers: const ModelProvider[:]) -> SettingsModelsScreen {
    var out = s;
    out.providers.resize(0);
    let n = min(providers.len, MAX_PROVIDERS);
    for i in 0..n {
        out.providers.push(providers[i]);
    }
    reconcile_model_defaults(out.providers, out.default_chat, out.default_fallback, out.default_image);
    out
}

fn with_default_chat(s: SettingsModelsScreen, model_id: const u8[:]) -> SettingsModelsScreen {
    var out = s;
    out.default_chat = buf64(model_id);
    out
}

fn with_default_fallback(s: SettingsModelsScreen, model_id: const u8[:]) -> SettingsModelsScreen {
    var out = s;
    out.default_fallback = buf64(model_id);
    out
}

fn with_default_image(s: SettingsModelsScreen, model_id: const u8[:]) -> SettingsModelsScreen {
    var out = s;
    out.default_image = buf64(model_id);
    out
}

fn with_keys(s: SettingsModelsScreen, keys: const ProviderApiKey[:]) -> SettingsModelsScreen {
    var out = s;
    out.keys.resize(0);
    for i in 0..16 { out.revealed_keys[i] = false; }
    let n = min(keys.len, MAX_API_KEYS);
    for i in 0..n {
        out.keys.push(keys[i]);
    }
    out
}

fn with_loading(s: SettingsModelsScreen, loading: bool) -> SettingsModelsScreen {
    var out = s;
    out.loading = loading;
    out
}

fn set_loading(s: SettingsModelsScreen&, loading: bool) {
    s.loading = loading;
}

fn with_empty(s: SettingsModelsScreen, empty: bool) -> SettingsModelsScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_empty(s: SettingsModelsScreen&, empty: bool) {
    s.empty = empty;
}

fn snapshot(s: const SettingsModelsScreen&) -> ModelSettingsSnapshot {
    ModelSettingsSnapshot {
        default_chat: s.default_chat,
        default_fallback: s.default_fallback,
        default_image: s.default_image,
        providers: s.providers,
        keys: s.keys,
    }
}

fn emit(s: SettingsModelsScreen&, ev: SettingsModelsEvent) {
    if s.events.len >= MAX_EVENTS {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const SettingsModelsScreen&) -> const SettingsModelsEvent[:] {
    s.events
}

fn clear_events(s: SettingsModelsScreen&) {
    s.events.resize(0);
}

fn show_toast(s: SettingsModelsScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn emit_saved(s: SettingsModelsScreen&, msg: const u8[:]) {
    reconcile_model_defaults(s.providers, s.default_chat, s.default_fallback, s.default_image);
    s.show_toast(msg);
    s.emit(SettingsModelsEvent.Saved { snapshot: s.snapshot() });
}

fn find_model_display(s: const SettingsModelsScreen&, target_id: const u8[:]) -> u8[..64], u8[..48], bool {
    for pi in 0..s.providers.len {
        let prov = s.providers[pi];
        for mi in 0..prov.models.len {
            let m = prov.models[mi];
            if m.id == target_id {
                return m.name, prov.logo, true;
            }
        }
    }
    return [], [], false;
}

fn enabled_wheel_models(s: const SettingsModelsScreen&) -> WheelEntry[..32] {
    var items: WheelEntry[..32] = [];
    for pi in 0..s.providers.len {
        let prov = s.providers[pi];
        for mi in 0..prov.models.len {
            let m = prov.models[mi];
            if m.kind == ModelKind.Chat && m.enabled && items.len < 32 {
                items.push(WheelEntry { name: m.name, logo: prov.logo });
            }
        }
    }
    if items.len == 0 {
        items.push(WheelEntry { name: buf64("Claude Opus 5.5"), logo: buf48("Anthropic") });
        items.push(WheelEntry { name: buf64("Claude Sonnet 5.5"), logo: buf48("Anthropic") });
        items.push(WheelEntry { name: buf64("Gemini 3 Pro"), logo: buf48("Google Gemini") });
    }
    items
}

// --- State Actions ---

fn toggle_model(s: SettingsModelsScreen&, pi: i64, mi: i64) {
    if pi < 0 || pi >= s.providers.len { return; }
    if mi < 0 || mi >= s.providers[pi].models.len { return; }
    s.providers[pi].models[mi].enabled = !s.providers[pi].models[mi].enabled;
    let mname = s.providers[pi].models[mi].name;
    let word: const u8[:] = if s.providers[pi].models[mi].enabled { "enabled" } else { "disabled" };
    s.emit_saved(str(mname, " ", word));
}

fn set_model_access(s: SettingsModelsScreen&, pi: i64, mi: i64, access: ModelAccess) {
    if pi < 0 || pi >= s.providers.len { return; }
    if mi < 0 || mi >= s.providers[pi].models.len { return; }
    s.providers[pi].models[mi].access = access;
    s.open_menu = OpenMenu.None;
    let mname = s.providers[pi].models[mi].name;
    s.emit_saved(str("Updated access for ", mname));
}

fn custom_id_exists(s: const SettingsModelsScreen&, candidate: const u8[:]) -> bool {
    for pi in 0..s.providers.len {
        for mi in 0..s.providers[pi].models.len {
            if s.providers[pi].models[mi].id == candidate {
                return true;
            }
        }
    }
    false
}

fn add_custom_model_values(
    s: SettingsModelsScreen&,
    raw_name: const u8[:],
    raw_url: const u8[:],
    kind: ModelKind,
    custom_id: const u8[:] = "",
) -> bool {
    let name = buf64(trim_slice(raw_name));
    if name.len == 0 {
        return false;
    }
    let trimmed_url = trim_slice(raw_url);
    let subtitle = if trimmed_url.len == 0 {
        buf128("https://inference.acme.internal/v1")
    } else {
        buf128(trimmed_url)
    };
    let explicit_id = trim_slice(custom_id);
    var model_id = if explicit_id.len > 0 {
        buf64(explicit_id)
    } else {
        let slug = slugify_model_name(name);
        buf64(str("custom-", slug))
    };
    if s.custom_id_exists(model_id) {
        for suffix in 2..20 {
            let next_id = buf64(str(model_id, "-", suffix));
            if !s.custom_id_exists(next_id) {
                model_id = next_id;
                break;
            }
        }
    }
    let ctx_win: const u8[:] = if kind == ModelKind.Chat { "128k" } else { "Image" };
    let entry = model_entry_new(model_id, name, subtitle, kind, ctx_win, "Self-hosted", true);

    var found_idx: i64 = -1;
    for pi in 0..s.providers.len {
        if s.providers[pi].region == HostingRegion.Custom {
            found_idx = pi;
            break;
        }
    }
    if found_idx >= 0 {
        if s.providers[found_idx].models.len >= MAX_MODELS_PER_PROVIDER {
            return false;
        }
        s.providers[found_idx].expanded = true;
        s.providers[found_idx].models.push(entry);
    } else {
        if s.providers.len >= MAX_PROVIDERS {
            return false;
        }
        let one: WorkspaceModel[1] = [entry];
        s.providers.push(model_provider_new("custom", "Self-hosted", "Custom", HostingRegion.Custom, true, one));
    }
    s.empty = false;
    s.custom_form_open = false;
    s.emit_saved(str("Added ", name));
    true
}

fn submit_custom_model(s: SettingsModelsScreen&) -> bool {
    let ok = s.add_custom_model_values(s.custom_name_ed.value, s.custom_url_ed.value, s.custom_kind);
    if ok {
        kui::set_text(s.custom_name_ed, "");
        kui::set_text(s.custom_url_ed, "");
    }
    ok
}

fn submit_api_key(s: SettingsModelsScreen&) -> bool {
    let raw = buf128(trim_slice(s.key_secret_ed.value));
    if raw.len == 0 {
        return false;
    }
    let masked = mask_api_key(raw);
    let prov = if s.key_provider.len > 0 { s.key_provider } else { buf48("Anthropic") };
    let rec = ProviderApiKey {
        provider: prov,
        masked: masked,
        raw_preview: raw,
        added: buf48("Added just now"),
        verified: s.key_test_banner.len > 0,
    };

    var existing_idx: i64 = -1;
    for ki in 0..s.keys.len {
        if s.keys[ki].provider == prov {
            existing_idx = ki;
            break;
        }
    }
    if existing_idx >= 0 {
        s.keys[existing_idx] = rec;
        s.revealed_keys[existing_idx] = false;
    } else {
        if s.keys.len >= MAX_API_KEYS {
            return false;
        }
        let idx = s.keys.len;
        s.keys.push(rec);
        s.revealed_keys[idx] = false;
    }

    s.key_form_open = false;
    s.key_test_banner.resize(0);
    if is_menu_key_provider(s.open_menu) {
        s.open_menu = OpenMenu.None;
    }
    kui::set_text(s.key_secret_ed, "");
    s.key_secret_ed.masked = true;
    s.emit_saved(str("Saved ", prov, " API key"));
    true
}

fn test_form_key(s: SettingsModelsScreen&) {
    let prov = if s.key_provider.len > 0 { s.key_provider } else { buf48("Anthropic") };
    s.key_test_banner = buf64("Connected · 38ms");
    s.emit(SettingsModelsEvent.KeyTested { provider: prov, ok: true });
}

fn test_saved_key(s: SettingsModelsScreen&, ki: i64) {
    if ki < 0 || ki >= s.keys.len { return; }
    s.keys[ki].verified = true;
    let prov = s.keys[ki].provider;
    s.emit(SettingsModelsEvent.KeyTested { provider: prov, ok: true });
    s.show_toast(str(prov, " connection verified"));
}

fn remove_api_key(s: SettingsModelsScreen&, ki: i64) {
    if ki < 0 || ki >= s.keys.len { return; }
    let prov = s.keys[ki].provider;
    let last = s.keys.len - 1;
    for i in ki..last {
        s.keys[i] = s.keys[i + 1];
        s.revealed_keys[i] = s.revealed_keys[i + 1];
    }
    s.keys.resize(last);
    s.revealed_keys[last] = false;
    s.emit_saved(str("Removed ", prov, " key"));
}

// --- Full-Color Brand Marks & Visual Primitives ---

fn eu_flag_badge(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w(18.0)
        .h(13.0)
        .rounded(3.0)
        .overflow_hidden()
        .flex_none()
        .child(kui_ui::svg_el(ui, EU_FLAG_SVG, 18.0, 20.0, p.blue).w(18.0).h(13.0))
}

fn provider_color_glyph(ui: kui_ui::Ui&, logo: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    if kui::contains_ci(logo, "anthropic") || kui::contains_ci(logo, "claude") {
        return kui_ui::svg_el(ui, ANTHROPIC_SVG, side, 24.0, p.ink);
    }
    if kui::contains_ci(logo, "google") || kui::contains_ci(logo, "gemini") || kui::contains_ci(logo, "imagen") {
        return kui_ui::svg_el(ui, GEMINI_SVG, side, 24.0, p.ink);
    }
    if kui::contains_ci(logo, "mistral") {
        return kui_ui::svg_el(ui, MISTRAL_SVG, side, 29.0, p.ink);
    }
    if kui::contains_ci(logo, "openai") || kui::contains_ci(logo, "gpt") {
        return kui::brand_mark_el(ui, kui::BrandMark.OpenAi, side, p.ink);
    }
    if kui::contains_ci(logo, "xai") || kui::contains_ci(logo, "grok") {
        return kui::brand_mark_el(ui, kui::BrandMark.XAi, side, p.ink);
    }
    let artwork = kui::pro_app_artwork(logo);
    if artwork.len > 0 {
        return kui_ui::svg_el(ui, artwork, side, 24.0, p.ink);
    }
    let bm, has_bm = kui::infer_app_brand(logo);
    if has_bm {
        return kui::brand_mark_el(ui, bm, side, p.ink);
    }
    kui::pro_icon(ui, kui::ProIcon.Terminal, side, p.muted)
}

fn provider_logo_tile(ui: kui_ui::Ui&, logo: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    kui_ui::div(ui)
        .size(28.0)
        .flex_none()
        .rounded(8.0)
        .bg(bg)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .justify_center()
        .child(provider_color_glyph(ui, logo, 15.0, p))
}

fn sm_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let height_px: f32 = if small { 28.0 } else { 32.0 };
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn sm_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    aria: const u8[:],
    size_px: f32,
    active: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, icon, max(12.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

// --- Frame Input Processing ---

fn update(s: SettingsModelsScreen&, ui: kui_ui::Ui&, base: u64) {
    s.ensure_editors(base);
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );

    if s.loading {
        return;
    }

    // Track whether any editor was focused BEFORE processing this frame's events (so `/` does not steal focus while typing URLs)
    let any_editor_focused = ui.is_focused(s.search_ed.id)
        || ui.is_focused(s.custom_name_ed.id)
        || ui.is_focused(s.custom_url_ed.id)
        || ui.is_focused(s.key_secret_ed.id);

    // Clicking outer editor containers focuses the embedded persistent editor
    let clear_search_eid = key(base, "clear-search");
    if ui.was_clicked(clear_search_eid) {
        kui::set_text(s.search_ed, "");
    } else if ui.was_clicked(key(base, "search-box")) {
        ui.set_focus(s.search_ed.id, false);
    }

    if s.custom_form_open {
        if ui.was_clicked(key(base, "custom-name-box")) {
            ui.set_focus(s.custom_name_ed.id, false);
        }
        if ui.was_clicked(key(base, "custom-url-box")) {
            ui.set_focus(s.custom_url_ed.id, false);
        }
    }

    let reveal_form_eid = key(base, "toggle-key-reveal");
    if s.key_form_open {
        if ui.was_clicked(reveal_form_eid) {
            s.key_secret_ed.masked = !s.key_secret_ed.masked;
        } else if ui.was_clicked(key(base, "key-secret-box")) {
            ui.set_focus(s.key_secret_ed.id, false);
        }
    }

    // Persistent Editor input handling
    let search_ev = kui::edit_input(s.search_ed, ui);
    if search_ev == kui::EditEvent.Cancelled {
        s.open_menu = OpenMenu.None;
    }

    if s.custom_form_open {
        let cn_ev = kui::edit_input(s.custom_name_ed, ui);
        if cn_ev == kui::EditEvent.Submitted {
            if s.submit_custom_model() && ui.is_focused(s.custom_name_ed.id) {
                ui.clear_focus();
            }
        } else if cn_ev == kui::EditEvent.Cancelled {
            s.custom_form_open = false;
            if ui.is_focused(s.custom_name_ed.id) { ui.clear_focus(); }
        }

        let cu_ev = kui::edit_input(s.custom_url_ed, ui);
        if cu_ev == kui::EditEvent.Submitted {
            if s.submit_custom_model() && ui.is_focused(s.custom_url_ed.id) {
                ui.clear_focus();
            }
        } else if cu_ev == kui::EditEvent.Cancelled {
            s.custom_form_open = false;
            if ui.is_focused(s.custom_url_ed.id) { ui.clear_focus(); }
        }
    }

    if s.key_form_open {
        let ks_ev = kui::edit_input(s.key_secret_ed, ui);
        if ks_ev == kui::EditEvent.Submitted {
            if s.submit_api_key() && ui.is_focused(s.key_secret_ed.id) {
                ui.clear_focus();
            }
        } else if ks_ev == kui::EditEvent.Cancelled {
            s.key_form_open = false;
            s.key_test_banner.resize(0);
            if is_menu_key_provider(s.open_menu) { s.open_menu = OpenMenu.None; }
            if ui.is_focused(s.key_secret_ed.id) { ui.clear_focus(); }
        }
    }

    // Default model triggers
    if ui.was_clicked(key(base, "pick-chat")) {
        s.open_menu = if is_menu_chat(s.open_menu) { OpenMenu.None } else { OpenMenu.ChatDefault };
    }
    if ui.was_clicked(key(base, "pick-image")) {
        s.open_menu = if is_menu_image(s.open_menu) { OpenMenu.None } else { OpenMenu.ImageDefault };
    }
    if ui.was_clicked(key(base, "pick-fallback")) {
        s.open_menu = if is_menu_fallback(s.open_menu) { OpenMenu.None } else { OpenMenu.FallbackDefault };
    }

    // Default model dropdown selection clicks
    if is_menu_chat(s.open_menu) {
        if ui.was_clicked(key(base, "opt-chat-auto")) {
            s.default_chat = buf64("auto");
            s.open_menu = OpenMenu.None;
            s.emit_saved("Default chat model set to Auto");
        } else {
            var picked = false;
            for pi in 0..s.providers.len {
                if picked { break; }
                for mi in 0..s.providers[pi].models.len {
                    let m = s.providers[pi].models[mi];
                    if m.kind != ModelKind.Chat || !m.enabled { continue; }
                    if ui.was_clicked(key(base, str("opt-def-", m.id))) {
                        s.default_chat = m.id;
                        s.open_menu = OpenMenu.None;
                        s.emit_saved(str("Default updated to ", m.name));
                        picked = true;
                        break;
                    }
                }
            }
        }
    } else if is_menu_image(s.open_menu) {
        var picked = false;
        for pi in 0..s.providers.len {
            if picked { break; }
            for mi in 0..s.providers[pi].models.len {
                let m = s.providers[pi].models[mi];
                if m.kind != ModelKind.Image || !m.enabled { continue; }
                if ui.was_clicked(key(base, str("opt-def-", m.id))) {
                    s.default_image = m.id;
                    s.open_menu = OpenMenu.None;
                    s.emit_saved(str("Default updated to ", m.name));
                    picked = true;
                    break;
                }
            }
        }
    } else if is_menu_fallback(s.open_menu) {
        var picked = false;
        for pi in 0..s.providers.len {
            if picked { break; }
            for mi in 0..s.providers[pi].models.len {
                let m = s.providers[pi].models[mi];
                if m.kind != ModelKind.Chat || !m.enabled { continue; }
                if ui.was_clicked(key(base, str("opt-fb-", m.id))) {
                    s.default_fallback = m.id;
                    s.open_menu = OpenMenu.None;
                    s.emit_saved(str("Default updated to ", m.name));
                    picked = true;
                    break;
                }
            }
        }
    }

    // 5-slot dynamic Auto Model Wheel clicks
    if s.default_chat == "auto" {
        let w_items = s.enabled_wheel_models();
        let w_len = w_items.len;
        if w_len > 0 {
            let center_idx = s.wheel_index % w_len;
            for slot_i in 0..5 {
                if ui.was_clicked(key(base, str("wheel-slot-", slot_i))) {
                    let offset = slot_i - 2;
                    let target_idx = ((center_idx + offset) % w_len + w_len) % w_len;
                    s.wheel_prev = center_idx;
                    s.wheel_index = target_idx;
                    s.wheel_anim_start = kui_ui::now_secs();
                    break;
                }
            }
        }
    }

    // Filter tabs
    for fi in 0..4 {
        if ui.was_clicked(key(base, str("filter-", fi))) {
            s.filter = filter_from_int(fi);
        }
    }

    // Custom model form controls
    if ui.was_clicked(key(base, "btn-custom-model")) {
        s.custom_form_open = !s.custom_form_open;
    }
    if ui.was_clicked(key(base, "empty-custom-model")) {
        s.custom_form_open = true;
    }
    if ui.was_clicked(key(base, "reset-model-filters")) {
        s.filter = ModelFilter.All;
        kui::set_text(s.search_ed, "");
    }
    if s.custom_form_open {
        if ui.was_clicked(key(base, "custom-kind-0")) {
            s.custom_kind = ModelKind.Chat;
        }
        if ui.was_clicked(key(base, "custom-kind-1")) {
            s.custom_kind = ModelKind.Image;
        }
        if ui.was_clicked(key(base, "custom-cancel")) {
            s.custom_form_open = false;
        }
        if ui.was_clicked(key(base, "custom-submit")) {
            let _ = s.submit_custom_model();
        }
    }

    // Provider headers, model switches, and per-model access fold strip
    for pi in 0..s.providers.len {
        let prov_id = s.providers[pi].id;
        if ui.was_clicked(key(base, str("prov-head-", prov_id))) {
            s.providers[pi].expanded = !s.providers[pi].expanded;
        }
        for mi in 0..s.providers[pi].models.len {
            if ui.was_clicked(key(base, str("access-", pi, "-", mi))) {
                s.open_menu = if is_menu_access(s.open_menu, pi, mi) {
                    OpenMenu.None
                } else {
                    OpenMenu.Access { pi: pi, mi: mi }
                };
            }
            if is_menu_access(s.open_menu, pi, mi) {
                for si in 0..3 {
                    if ui.was_clicked(key(base, str("acc-opt-", pi, "-", mi, "-", si))) {
                        s.set_model_access(pi, mi, access_from_int(si));
                        break;
                    }
                }
            }
            if ui.was_clicked(switch_eid(s.id_str, pi, mi)) {
                s.toggle_model(pi, mi);
            }
        }
    }

    // BYOK API keys form controls
    if ui.was_clicked(key(base, "btn-add-key")) {
        s.key_form_open = !s.key_form_open;
        s.key_test_banner.resize(0);
    }
    if ui.was_clicked(key(base, "empty-add-key")) {
        s.key_form_open = true;
    }
    if s.key_form_open {
        if ui.was_clicked(key(base, "key-prov-trigger")) {
            s.open_menu = if is_menu_key_provider(s.open_menu) { OpenMenu.None } else { OpenMenu.KeyProvider };
        }
        if is_menu_key_provider(s.open_menu) {
            let prov_choices: (const u8[:])[5] = ["Anthropic", "OpenAI", "Google Gemini", "Mistral", "xAI"];
            for ki in 0..5 {
                if ui.was_clicked(key(base, str("key-prov-opt-", ki))) {
                    s.key_provider = buf48(prov_choices[ki]);
                    s.open_menu = OpenMenu.None;
                    s.key_test_banner.resize(0);
                    break;
                }
            }
        }
        if ui.was_clicked(key(base, "key-test")) {
            s.test_form_key();
        }
        if ui.was_clicked(key(base, "key-cancel")) {
            s.key_form_open = false;
            s.key_test_banner.resize(0);
            if is_menu_key_provider(s.open_menu) { s.open_menu = OpenMenu.None; }
        }
        if ui.was_clicked(key(base, "key-save")) {
            let _ = s.submit_api_key();
        }
    }

    // Saved BYOK key rows: reveal, test, remove
    for ki in 0..s.keys.len {
        if ui.was_clicked(key(base, str("key-eye-", ki))) {
            s.revealed_keys[ki] = !s.revealed_keys[ki];
        }
        if ui.was_clicked(key(base, str("key-verify-", ki))) {
            s.test_saved_key(ki);
        }
        if ui.was_clicked(key(base, str("key-del-", ki))) {
            s.remove_api_key(ki);
            break;
        }
    }

    // Screen-level keyboard shortcuts: Escape closes open menus/forms; `/` focuses search
    if !shell_overlay_open {
        var esc_hit = false;
        var slash_hit = false;
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if k == "Escape" {
                    esc_hit = true;
                } else if k == "/" && !ev.meta && !ev.ctrl && !any_editor_focused {
                    slash_hit = true;
                }
            }
        }
        if esc_hit {
            if !is_menu_none(s.open_menu) || s.custom_form_open || s.key_form_open {
                s.open_menu = OpenMenu.None;
                s.custom_form_open = false;
                s.key_form_open = false;
                s.key_test_banner.resize(0);
                if ui.is_focused(s.custom_name_ed.id) || ui.is_focused(s.custom_url_ed.id) || ui.is_focused(s.key_secret_ed.id) {
                    ui.clear_focus();
                }
            }
        } else if slash_hit {
            ui.set_focus(s.search_ed.id, false);
        }
    }
}

// --- Extracted Sub-View Renderers (Compiler-Safe Loop Helpers) ---

fn render_wheel_slot(
    ui: kui_ui::Ui&,
    base: u64,
    slot_i: i64,
    offset: i64,
    entry: const WheelEntry&,
    prev_delta: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active = offset == 0;
    let abs_off = abs(offset);
    let alpha: f32 = if abs_off == 0 { 1.0 } else if abs_off == 1 { 0.46 } else { 0.18 };
    let fs: f32 = if abs_off == 0 { 13.5 } else if abs_off == 1 { 13.0 } else { 12.0 };
    var row = kui_ui::div(ui)
        .id_u64(key(base, str("wheel-slot-", slot_i)))
        .role(kgpui::Role.Button)
        .aria_label(entry.name)
        .tab_index(0)
        .h(if active { 34.0 } else { 28.0 })
        .px_pad(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(8.0)
        .opacity(alpha)
        .cursor_pointer()
        .focus_ring(p.focus);
    if active {
        row = row
            .mt(prev_delta * 0.25)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong);
    }
    var lbl = kui_ui::text_el(ui, entry.name)
        .text_size(fs)
        .text_color(if active { p.strong } else { p.muted })
        .whitespace_nowrap();
    if active { lbl = lbl.font_medium(); }
    row
        .child(provider_color_glyph(ui, entry.logo, if active { 15.0 } else { 13.5 }, p))
        .child(lbl)
}

fn render_model_wheel(
    s: SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let items = s.enabled_wheel_models();
    let len = items.len;
    let center_idx = s.wheel_index % len;

    var slide_t: f32 = 1.0;
    if s.wheel_anim_start >= 0.0 {
        if rm {
            s.wheel_anim_start = -10.0;
            slide_t = 1.0;
        } else {
            let elapsed = max(0.0, (kui_ui::now_secs() - s.wheel_anim_start) as f32);
            if elapsed < 0.36 {
                ui.request_animation_frame();
                slide_t = kui::pro_ease(kui_ui::clamp01(elapsed / 0.34));
            } else {
                s.wheel_anim_start = -10.0;
                slide_t = 1.0;
            }
        }
    }
    let prev_delta: f32 = if s.wheel_prev == center_idx { 0.0 } else { (1.0 - slide_t) * 8.0 };

    var drum = kui_ui::div(ui)
        .id_u64(key(base, "auto-wheel"))
        .w(if narrow { 220.0 } else { 232.0 })
        .h(164.0)
        .flex_none()
        .relative()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(4.0);

    for slot_i in 0..5 {
        let offset = slot_i - 2;
        let idx = ((center_idx + offset) % len + len) % len;
        drum = drum.child(render_wheel_slot(ui, base, slot_i, offset, items[idx], prev_delta, p));
    }
    drum
}

fn render_default_menu_option(
    ui: kui_ui::Ui&,
    eid: u64,
    logo: const u8[:],
    name: const u8[:],
    ctx_window: const u8[:],
    selected: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(name)
        .tab_index(0)
        .selected(selected)
        .w_full()
        .h(32.0)
        .flex_none()
        .px_pad(10.0)
        .rounded(6.0)
        .bg(if selected { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(provider_color_glyph(ui, logo, 14.0, p));

    var lbl = kui_ui::text_el(ui, name)
        .flex_1()
        .min_w_0()
        .truncate()
        .text_size(13.0)
        .text_color(p.ink);
    if selected { lbl = lbl.font_medium(); }

    row = row
        .child(lbl)
        .child(kui_ui::text_el(ui, ctx_window).flex_none().text_size(11.5).text_color(p.muted).whitespace_nowrap());
    if selected {
        row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
    }
    row
}

fn render_default_menu(
    s: const SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    kind: ModelKind,
    is_fallback: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let current: const u8[:] = if is_fallback {
        s.default_fallback
    } else if kind == ModelKind.Chat {
        s.default_chat
    } else {
        s.default_image
    };

    var list = kui_ui::div(ui)
        .w_full()
        .p(4.0)
        .rounded(10.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line_strong)
        .flex_col()
        .gap(1.0);

    if kind == ModelKind.Chat && !is_fallback {
        let sel = current == "auto";
        var auto_lbl = kui_ui::text_el(ui, kui::tr(ui, "Auto (recommended)", "自动 (推荐)"))
            .flex_1()
            .min_w_0()
            .truncate()
            .text_size(13.0)
            .text_color(p.ink);
        if sel { auto_lbl = auto_lbl.font_medium(); }
        var auto_row = kui_ui::div(ui)
            .id_u64(key(base, "opt-chat-auto"))
            .role(kgpui::Role.ListBoxOption)
            .aria_label(kui::tr(ui, "Auto (recommended)", "自动 (推荐)"))
            .tab_index(0)
            .selected(sel)
            .w_full()
            .h(32.0)
            .flex_none()
            .px_pad(10.0)
            .rounded(6.0)
            .bg(if sel { p.select } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(8.0)
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.ink))
            .child(auto_lbl);
        if sel {
            auto_row = auto_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
        }
        list = list.child(auto_row);
    }

    for pi in 0..s.providers.len {
        let prov = s.providers[pi];
        for mi in 0..prov.models.len {
            let m = prov.models[mi];
            if m.kind != kind || !m.enabled { continue; }
            let sel = current == m.id;
            let opt_eid = if is_fallback {
                key(base, str("opt-fb-", m.id))
            } else {
                key(base, str("opt-def-", m.id))
            };
            list = list.child(render_default_menu_option(ui, opt_eid, prov.logo, m.name, m.context_window, sel, p));
        }
    }

    kui_ui::div(ui).w_full().px_pad(16.0).pb(10.0).child(list)
}

fn render_defaults_card(
    s: SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    page_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let chat_open = is_menu_chat(s.open_menu);
    let fallback_open = is_menu_fallback(s.open_menu);
    let image_open = is_menu_image(s.open_menu);
    let auto_lbl = kui::tr(ui, "Auto", "自动 (Auto)");

    var chat_name = buf64(auto_lbl);
    var chat_logo: u8[..48] = [];
    var chat_has_logo = false;
    if s.default_chat != "auto" {
        let cn, cl, cok = s.find_model_display(s.default_chat);
        if cok {
            chat_name = cn;
            chat_logo = cl;
            chat_has_logo = true;
        }
    }

    var fb_name = buf64(auto_lbl);
    var fb_logo: u8[..48] = [];
    var fb_has_logo = false;
    if s.default_fallback != "auto" {
        let fnm, flg, fok = s.find_model_display(s.default_fallback);
        if fok {
            fb_name = fnm;
            fb_logo = flg;
            fb_has_logo = true;
        }
    }

    var img_name = buf64(auto_lbl);
    var img_logo: u8[..48] = [];
    var img_has_logo = false;
    if s.default_image != "auto" && !s.empty {
        let inm, ilg, iok = s.find_model_display(s.default_image);
        if iok {
            img_name = inm;
            img_logo = ilg;
            img_has_logo = true;
        } else {
            img_name = buf64("GPT Image 2");
            img_logo = buf48("OpenAI");
            img_has_logo = true;
        }
    }

    let pick_w: f32 = if narrow { min(240.0, max(160.0, page_w - 72.0)) } else { 200.0 };

    let chat_trigger = kui_ui::div(ui)
        .id_u64(key(base, "pick-chat"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Default chat model", "默认对话模型"))
        .tab_index(0)
        .w(pick_w)
        .flex_none()
        .h(32.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(if chat_open { p.ink } else { p.line_strong })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(if chat_has_logo {
            provider_color_glyph(ui, chat_logo, 15.0, p)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted)
        })
        .child(kui_ui::text_el(ui, chat_name).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
        .child(kui::pro_icon(ui, if chat_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted));

    let img_trigger = kui_ui::div(ui)
        .id_u64(key(base, "pick-image"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Default image model", "默认图像模型"))
        .tab_index(0)
        .w(pick_w)
        .flex_none()
        .h(32.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(if image_open { p.ink } else { p.line_strong })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(if img_has_logo {
            provider_color_glyph(ui, img_logo, 15.0, p)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted)
        })
        .child(kui_ui::text_el(ui, img_name).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
        .child(kui::pro_icon(ui, if image_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted));

    let fb_trigger = kui_ui::div(ui)
        .id_u64(key(base, "pick-fallback"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Fallback routing model", "故障回退模型"))
        .tab_index(0)
        .w(pick_w)
        .flex_none()
        .h(32.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(if fallback_open { p.ink } else { p.line_strong })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(if fb_has_logo {
            provider_color_glyph(ui, fb_logo, 15.0, p)
        } else {
            kui::pro_icon(ui, kui::ProIcon.GitBranch, 15.0, p.muted)
        })
        .child(kui_ui::text_el(ui, fb_name).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
        .child(kui::pro_icon(ui, if fallback_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted));

    var card = kui_ui::div(ui)
        .id_u64(key(base, "defaults-card"))
        .w_full()
        .flex_none()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();

    // Row 1: Chat model
    var chat_row = kui_ui::div(ui)
        .id_u64(key(base, "row-default-chat"))
        .w_full()
        .min_h(60.0)
        .pl(16.0)
        .pr(12.0)
        .py_pad(10.0)
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .when(!narrow) { it.flex_1() }
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Chat model", "对话模型")).text_size(13.0).line_height(20.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Every new chat starts with it. People can pick their own in their preferences.", "每次新建对话默认启用，成员可在个人偏好中自行切换。")).text_size(12.0).line_height(16.0).text_color(p.muted))
        )
        .child(chat_trigger);
    chat_row = if narrow {
        chat_row.flex_col().items_start().gap(10.0)
    } else {
        chat_row.flex_row().items_center().justify_between().gap(24.0)
    };
    card = card.child(chat_row);

    var enabled_chat_n: i64 = 0;
    var enabled_img_n: i64 = 0;
    for pi in 0..s.providers.len {
        for mi in 0..s.providers[pi].models.len {
            let m = s.providers[pi].models[mi];
            if !m.enabled { continue; }
            if m.kind == ModelKind.Chat { enabled_chat_n += 1; }
            else { enabled_img_n += 1; }
        }
    }
    let chat_menu_est: f32 = (1 + enabled_chat_n) * 33 + 20;
    let img_menu_est: f32 = max(1, enabled_img_n) * 33 + 20;
    let fb_menu_est: f32 = max(1, enabled_chat_n) * 33 + 20;

    let chat_fold_amt = kui::pro_phase(ui, key(base, "chat-def-menu-fold-phase"), chat_open, 0.22, 0.16);
    if chat_fold_amt > 0.001 {
        card = card.child(kui::pro_fold(
            ui,
            key(base, "chat-def-menu-fold"),
            chat_fold_amt,
            chat_menu_est,
            s.render_default_menu(ui, base, ModelKind.Chat, false, p),
        ));
    }

    // Auto explainer & 5-slot dynamic drum wheel
    let auto_fold_amt = kui::pro_phase(ui, key(base, "auto-wheel-fold-phase"), s.default_chat == "auto", 0.24, 0.18);
    if auto_fold_amt > 0.001 {
        let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.024) };
        let wheel_el = s.render_model_wheel(ui, base, narrow, p);
        var auto_inner = kui_ui::div(ui)
            .w_full()
            .px_pad(20.0)
            .py_pad(18.0)
            .rounded(10.0)
            .bg(frame_tint)
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .when(!narrow) { it.flex_1() }
                    .flex_col()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "How Auto works", "Auto 自动路由原理")).text_size(13.0).line_height(20.0).font_medium().text_color(p.strong))
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Auto picks the model and how long it thinks for each message – the strongest one for hard questions, a fast one for quick replies.", "Auto 会根据每条消息动态匹配推理深度——复杂问题调用最强主力模型，日常问答即时响应。"))
                            .mt(3.0).mb(10.0).max_w(400.0).text_size(12.5).line_height(18.0).text_color(p.muted)
                    )
                    .child(
                        kui_ui::div(ui).flex_col().gap(4.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.5, p.muted).flex_none())
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "The best answer for what it costs", "平衡回答质量与推理成本")).flex_1().min_w_0().text_size(12.5).line_height(18.0).text_color(p.text))
                            )
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.5, p.muted).flex_none())
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Only models you've turned on, hosted in the EU first", "仅调用已启用模型，优先欧盟零留存节点")).flex_1().min_w_0().text_size(12.5).line_height(18.0).text_color(p.text))
                            )
                    )
            )
            .child(
                kui_ui::div(ui)
                    .when(narrow) { it.w_full().flex_row().justify_center() }
                    .when(!narrow) { it.flex_none() }
                    .child(wheel_el)
            );
        auto_inner = if narrow {
            auto_inner.flex_col().items_stretch().gap(16.0)
        } else {
            auto_inner.flex_row().items_center().justify_between().gap(28.0)
        };
        let auto_wrap = kui_ui::div(ui).w_full().px_pad(16.0).pb(12.0).child(auto_inner);
        card = card.child(kui::pro_fold(
            ui,
            key(base, "auto-wheel-fold"),
            auto_fold_amt,
            if narrow { 360.0 } else { 204.0 },
            auto_wrap,
        ));
    }

    // Row 2: Image model
    var img_row = kui_ui::div(ui)
        .id_u64(key(base, "row-default-image"))
        .w_full()
        .min_h(60.0)
        .pl(16.0)
        .pr(12.0)
        .py_pad(10.0)
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .when(!narrow) { it.flex_1() }
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Image model", "图像生成模型")).text_size(13.0).line_height(20.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Used when someone asks for a picture", "成员请求生成图片时默认使用的模型")).text_size(12.0).line_height(16.0).text_color(p.muted))
        )
        .child(img_trigger);
    img_row = if narrow {
        img_row.flex_col().items_start().gap(10.0)
    } else {
        img_row.flex_row().items_center().justify_between().gap(24.0)
    };
    card = card.child(img_row);

    let img_fold_amt = kui::pro_phase(ui, key(base, "img-def-menu-fold-phase"), image_open, 0.22, 0.16);
    if img_fold_amt > 0.001 {
        card = card.child(kui::pro_fold(
            ui,
            key(base, "img-def-menu-fold"),
            img_fold_amt,
            img_menu_est,
            s.render_default_menu(ui, base, ModelKind.Image, false, p),
        ));
    }

    // Row 3: Fallback routing
    var fb_row = kui_ui::div(ui)
        .id_u64(key(base, "row-default-fallback"))
        .w_full()
        .min_h(60.0)
        .pl(16.0)
        .pr(12.0)
        .py_pad(10.0)
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .when(!narrow) { it.flex_1() }
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Fallback routing", "故障回退路由")).text_size(13.0).line_height(20.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Automatically routes retries when the primary provider is rate-limited", "当主供应商限流或不可达时自动切换备用模型")).text_size(12.0).line_height(16.0).text_color(p.muted))
        )
        .child(fb_trigger);
    fb_row = if narrow {
        fb_row.flex_col().items_start().gap(10.0)
    } else {
        fb_row.flex_row().items_center().justify_between().gap(24.0)
    };
    card = card.child(fb_row);

    let fb_fold_amt = kui::pro_phase(ui, key(base, "fb-def-menu-fold-phase"), fallback_open, 0.22, 0.16);
    if fb_fold_amt > 0.001 {
        card = card.child(kui::pro_fold(
            ui,
            key(base, "fb-def-menu-fold"),
            fb_fold_amt,
            fb_menu_est,
            s.render_default_menu(ui, base, ModelKind.Chat, true, p),
        ));
    }

    card
}

fn render_filter_tab(
    ui: kui_ui::Ui&,
    base: u64,
    fi: i64,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = filter_label(ui, filter_from_int(fi));
    var tab = kui_ui::div(ui)
        .id_u64(key(base, str("filter-", fi)))
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .tab_index(0)
        .selected(active)
        .relative()
        .h(24.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(if active && !pill_ready { p.card } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .font_medium()
                .text_color(if active { p.ink } else { p.text })
                .whitespace_nowrap()
        );
    if active && !pill_ready {
        tab = tab.border_1().border_color(p.line);
    } else if !active {
        tab = tab.hover_bg(p.hover);
    }
    tab
}

fn render_toolbar(
    s: const SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active_fi = filter_to_int(s.filter);
    let surf_eid = key(base, "model-filter-pill");
    let active_tab_eid = key(base, str("filter-", active_fi));
    let pill_ready = ui.bounds_of(surf_eid).size.width >= 1.0
        && ui.bounds_of(active_tab_eid).size.height >= 1.0;

    var seg = kui_ui::div(ui)
        .id_u64(surf_eid)
        .relative()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, surf_eid, active_tab_eid, 6.0, p.card, p.line, true));

    for fi in 0..4 {
        seg = seg.child(render_filter_tab(ui, base, fi, active_fi == fi, pill_ready, p));
    }

    let search_focused = ui.is_focused(s.search_ed.id);
    var search_box = kui_ui::div(ui)
        .id_u64(key(base, "search-box"))
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(if search_focused { p.focus } else { p.line_strong })
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted).flex_none())
        .child(kui::input_line(
            ui,
            s.search_ed,
            kui::tr(ui, "Search models…", "搜索模型…"),
            12.5,
            24.0,
            p.ink,
            p.faint,
            p.accent_soft,
        ));
    search_box = if narrow {
        search_box.flex_1().min_w(120.0)
    } else {
        search_box.w(220.0).flex_none()
    };
    if s.search_ed.value.len > 0 {
        search_box = search_box.child(sm_icon_btn(
            ui,
            key(base, "clear-search"),
            kui::ProIcon.Close,
            kui::tr(ui, "Clear search", "清空搜索"),
            20.0,
            false,
        ));
    }

    let custom_btn = sm_btn(
        ui,
        key(base, "btn-custom-model"),
        kui::tr(ui, "Custom model", "自定义模型"),
        true,
        kui::ProIcon.Plus,
        kui::ProBtnStyle.Secondary,
        true,
    );

    let right_group = kui_ui::div(ui)
        .when(narrow) { it.w_full() }
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(search_box)
        .child(custom_btn);

    var bar = kui_ui::div(ui)
        .id_u64(key(base, "models-toolbar"))
        .w_full()
        .flex_none()
        .mt(36.0)
        .gap(8.0)
        .child(seg)
        .child(right_group);
    if narrow {
        bar.flex_col().items_start()
    } else {
        bar.flex_row().items_center().justify_between()
    }
}

fn render_custom_kind_tab(
    ui: kui_ui::Ui&,
    base: u64,
    ki: i64,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl: const u8[:] = if ki == 0 {
        kui::tr(ui, "Chat", "对话")
    } else {
        kui::tr(ui, "Image", "图像")
    };
    var tab = kui_ui::div(ui)
        .id_u64(key(base, str("custom-kind-", ki)))
        .role(kgpui::Role.RadioButton)
        .aria_label(lbl)
        .tab_index(0)
        .selected(active)
        .relative()
        .h(24.0)
        .px_pad(8.0)
        .rounded(5.0)
        .bg(if active && !pill_ready { p.card } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .font_medium()
                .text_color(if active { p.ink } else { p.muted })
                .whitespace_nowrap()
        );
    if active && !pill_ready {
        tab = tab.border_1().border_color(p.line);
    }
    tab
}

fn render_custom_model_form(
    s: const SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active_ki: i64 = if s.custom_kind == ModelKind.Chat { 0 } else { 1 };
    let surf_eid = key(base, "custom-kind-pill");
    let active_tab_eid = key(base, str("custom-kind-", active_ki));
    let pill_ready = ui.bounds_of(surf_eid).size.width >= 1.0
        && ui.bounds_of(active_tab_eid).size.height >= 1.0;

    var kind_seg = kui_ui::div(ui)
        .id_u64(surf_eid)
        .relative()
        .p(2.0)
        .rounded(7.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, surf_eid, active_tab_eid, 5.0, p.card, p.line, true));
    for ki in 0..2 {
        kind_seg = kind_seg.child(render_custom_kind_tab(ui, base, ki, active_ki == ki, pill_ready, p));
    }

    let name_focused = ui.is_focused(s.custom_name_ed.id);
    let url_focused = ui.is_focused(s.custom_url_ed.id);

    var name_box = kui_ui::div(ui)
        .id_u64(key(base, "custom-name-box"))
        .h(32.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.subtle)
        .border_1()
        .border_color(if name_focused { p.focus } else { p.line_strong })
        .flex_row()
        .items_center()
        .child(kui::input_line(
            ui,
            s.custom_name_ed,
            kui::tr(ui, "Model name (e.g. Llama 4 70B)", "模型名称"),
            12.5,
            28.0,
            p.ink,
            p.faint,
            p.accent_soft,
        ));
    name_box = if narrow { name_box.w_full() } else { name_box.flex_1().min_w_0() };

    var url_box = kui_ui::div(ui)
        .id_u64(key(base, "custom-url-box"))
        .h(32.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.subtle)
        .border_1()
        .border_color(if url_focused { p.focus } else { p.line_strong })
        .flex_row()
        .items_center()
        .child(kui::input_line(
            ui,
            s.custom_url_ed,
            "https://inference.acme.internal/v1",
            12.5,
            28.0,
            p.ink,
            p.faint,
            p.accent_soft,
        ));
    url_box = if narrow { url_box.w_full() } else { url_box.flex_1().min_w_0() };

    let actions = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(sm_btn(ui, key(base, "custom-cancel"), kui::tr(ui, "Cancel", "取消"), false, kui::ProIcon.Close, kui::ProBtnStyle.Ghost, true))
        .child(sm_btn(ui, key(base, "custom-submit"), kui::tr(ui, "Add", "添加"), false, kui::ProIcon.Plus, kui::ProBtnStyle.Primary, true));

    var controls = kui_ui::div(ui)
        .w_full()
        .mt(8.0)
        .gap(8.0)
        .child(name_box)
        .child(url_box)
        .child(kind_seg)
        .child(actions);
    controls = if narrow {
        controls.flex_col().items_start()
    } else {
        controls.flex_row().items_center()
    };

    kui_ui::div(ui)
        .w_full()
        .pt(12.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "custom-model-card"))
                .w_full()
                .p(16.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add custom model", "添加自定义模型")).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Connect any OpenAI-compatible chat or image endpoint.", "接入任意标准 OpenAI 协议的对话或图像推理端点。")).text_size(12.0).text_color(p.muted))
                .child(controls)
        )
}

fn render_access_option(
    ui: kui_ui::Ui&,
    base: u64,
    pi: i64,
    mi: i64,
    si: i64,
    chosen: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let sc = access_from_int(si);
    let lbl = access_label(ui, sc);
    var txt = kui_ui::text_el(ui, lbl)
        .text_size(12.5)
        .text_color(p.ink)
        .whitespace_nowrap();
    if chosen { txt = txt.font_medium(); }

    var opt = kui_ui::div(ui)
        .id_u64(key(base, str("acc-opt-", pi, "-", mi, "-", si)))
        .role(kgpui::Role.MenuItem)
        .aria_label(lbl)
        .tab_index(0)
        .selected(chosen)
        .relative()
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(if chosen && !pill_ready { p.card } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, access_icon(sc), 13.0, p.muted))
        .child(txt);
    if chosen && !pill_ready {
        opt = opt.border_1().border_color(p.line);
    } else if !chosen {
        opt = opt.hover_bg(p.hover);
    }
    opt
}

fn render_access_strip(
    ui: kui_ui::Ui&,
    base: u64,
    pi: i64,
    mi: i64,
    current_access: ModelAccess,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active_si = access_to_int(current_access);
    let surf_eid = key(base, str("acc-pill-", pi, "-", mi));
    let active_opt_eid = key(base, str("acc-opt-", pi, "-", mi, "-", active_si));
    let pill_ready = ui.bounds_of(surf_eid).size.width >= 1.0
        && ui.bounds_of(active_opt_eid).size.height >= 1.0;

    var strip = kui_ui::div(ui)
        .id_u64(surf_eid)
        .relative()
        .p(4.0)
        .rounded(8.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(ui, surf_eid, active_opt_eid, 6.0, p.card, p.line, true));

    for si in 0..3 {
        strip = strip.child(render_access_option(ui, base, pi, mi, si, active_si == si, pill_ready, p));
    }
    kui_ui::div(ui).w_full().px_pad(16.0).pb(8.0).child(strip)
}

fn render_model_row(
    s: const SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pi: i64,
    mi: i64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let model = s.providers[pi].models[mi];
    let access_open = is_menu_access(s.open_menu, pi, mi);

    let access_btn = kui_ui::div(ui)
        .id_u64(key(base, str("access-", pi, "-", mi)))
        .role(kgpui::Role.Button)
        .aria_label(str("Access for ", model.name))
        .tab_index(0)
        .w(136.0)
        .flex_none()
        .h(28.0)
        .px_pad(9.0)
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(if access_open { p.ink } else { p.line_strong })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, access_icon(model.access), 13.5, p.muted))
        .child(kui_ui::text_el(ui, access_label(ui, model.access)).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.ink))
        .child(kui::pro_icon(ui, if access_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));

    // Switch already reconciled in update(); invert pre-click value when clicked this frame so pro_switch_aria renders matching state.
    let sw_id_str = str(s.id_str, "-sw-", pi, "-", mi);
    let sw_eid = kui_ui::eid_hash(sw_id_str);
    let sw_in = if ui.was_clicked(sw_eid) { !model.enabled } else { model.enabled };
    let sw_el, _ = kui::pro_switch_aria(ui, sw_id_str, sw_in, str("Enable ", model.name), 34.0, 20.0, false);

    var title_row = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, model.name).text_size(13.0).font_medium().text_color(p.strong));
    if model.kind == ModelKind.Image {
        title_row = title_row.child(kui::pro_badge(ui, "Image", kui::ProTone.Blue, false));
    }
    title_row = title_row
        .child(
            kui_ui::div(ui).px_pad(6.0).h(18.0).rounded(4.0).bg(p.chip).flex_row().items_center()
                .child(kui_ui::text_el(ui, model.context_window).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).px_pad(6.0).h(18.0).rounded(4.0).bg(p.chip).flex_row().items_center()
                .child(kui_ui::text_el(ui, model.pricing).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        );

    var info_col = kui_ui::div(ui)
        .min_w_0()
        .when(!narrow) { it.flex_1() }
        .flex_col()
        .gap(2.0)
        .child(title_row)
        .child(kui_ui::text_el(ui, model.subtitle).text_size(12.0).text_color(p.muted));
    if !model.enabled {
        info_col = info_col.opacity(0.5);
    }

    var row_main = kui_ui::div(ui)
        .id_u64(key(base, str("model-row-", pi, "-", mi)))
        .w_full()
        .min_h(56.0)
        .pl(16.0)
        .pr(14.0)
        .py_pad(9.0)
        .border_t_1()
        .border_color(p.line)
        .child(info_col)
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(access_btn)
                .child(sw_el)
        );
    row_main = if narrow {
        row_main.flex_col().items_start().gap(8.0)
    } else {
        row_main.flex_row().items_center().justify_between().gap(16.0)
    };

    var col = kui_ui::div(ui).w_full().flex_none().flex_col().child(row_main);

    let acc_fold_amt = kui::pro_phase(ui, key(base, str("acc-fold-phase-", pi, "-", mi)), access_open, 0.20, 0.14);
    if acc_fold_amt > 0.001 {
        col = col.child(kui::pro_fold(
            ui,
            key(base, str("acc-fold-", pi, "-", mi)),
            acc_fold_amt,
            46.0,
            render_access_strip(ui, base, pi, mi, model.access, p),
        ));
    }
    col
}

fn render_provider_card(
    s: const SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pi: i64,
    model_indices: const i64[:],
    searching: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let prov = s.providers[pi];
    let is_open = prov.expanded || searching;
    let on_count = prov.enabled_count();
    let total_count = prov.models.len;
    let on_ratio: f32 = if total_count == 0 {
        0.0
    } else {
        kui_ui::clamp01((on_count * 1.0 / total_count) as f32)
    };

    var head = kui_ui::div(ui)
        .id_u64(key(base, str("prov-head-", prov.id)))
        .role(kgpui::Role.Button)
        .aria_label(prov.name)
        .tab_index(0)
        .w_full()
        .min_h(56.0)
        .px_pad(14.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .child(provider_logo_tile(ui, prov.logo, p))
        .child(kui_ui::text_el(ui, prov.name).flex_1().min_w_0().truncate().text_size(13.0).font_medium().text_color(p.strong));

    if !narrow {
        let meter = kui::pro_spring_bar_keyed(
            ui,
            key(base, str("prov-meter-", prov.id)),
            on_ratio,
            if on_count > 0 { p.blue } else { p.faint },
            p.chip,
            4.0,
            2.0,
        );
        head = head.child(kui_ui::div(ui).id_u64(key(base, str("prov-meter-wrap-", prov.id))).w(44.0).flex_none().child(meter));
    }

    head = head
        .child(
            kui_ui::div(ui)
                .px_pad(8.0).h(20.0).rounded_full().bg(p.chip).flex_none()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, str(on_count, " / ", total_count, " on")).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
        )
        .child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.faint));

    var card = kui_ui::div(ui)
        .id_u64(key(base, str("prov-card-", prov.id)))
        .w_full()
        .flex_none()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(head);

    let fold_amt = kui::pro_phase(ui, key(base, str("prov-fold-phase-", prov.id)), is_open, 0.24, 0.18);
    if fold_amt > 0.001 {
        var rows_col = kui_ui::div(ui).w_full().flex_col();
        for idx in 0..model_indices.len {
            rows_col = rows_col.child(render_model_row(s, ui, base, pi, model_indices[idx], narrow, p));
        }
        let est_h: f32 = max(1, model_indices.len) * 58;
        card = card.child(kui::pro_fold(
            ui,
            key(base, str("prov-fold-", prov.id)),
            fold_amt,
            est_h,
            rows_col,
        ));
    }
    card
}

fn render_region_section(
    s: const SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    reg: HostingRegion,
    filtered: const FilteredProvider[:],
    searching: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    var has_any = false;
    for fi in 0..filtered.len {
        if s.providers[filtered[fi].provider_idx].region == reg {
            has_any = true;
            break;
        }
    }
    if !has_any {
        return kui_ui::div(ui), false;
    }

    let reg_icon = match reg {
        Eu => eu_flag_badge(ui, p),
        Global => kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted),
        Custom => kui::pro_icon(ui, kui::ProIcon.Terminal, 15.0, p.muted),
    };
    var head = kui_ui::div(ui)
        .mb(2.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(reg_icon)
        .child(kui_ui::text_el(ui, region_title(ui, reg)).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap());
    if !narrow {
        head = head.child(kui_ui::text_el(ui, region_note(ui, reg)).text_size(12.0).text_color(p.faint).truncate());
    }

    var sec = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .mt(28.0)
        .flex_col()
        .gap(8.0)
        .child(head);

    for fi in 0..filtered.len {
        let pi = filtered[fi].provider_idx;
        if s.providers[pi].region != reg { continue; }
        sec = sec.child(render_provider_card(s, ui, base, pi, filtered[fi].model_indices, searching, narrow, p));
    }
    return sec, true;
}

fn render_key_prov_chip(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    name: const u8[:],
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(key(base, str("key-prov-opt-", idx)))
        .role(kgpui::Role.MenuItem)
        .aria_label(name)
        .tab_index(0)
        .selected(active)
        .h(26.0)
        .px_pad(9.0)
        .rounded(6.0)
        .bg(if active { p.select } else { p.chip })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(provider_color_glyph(ui, name, 13.0, p))
        .child(kui_ui::text_el(ui, name).text_size(12.0).text_color(p.ink).whitespace_nowrap())
}

fn render_key_row(
    ui: kui_ui::Ui&,
    base: u64,
    ki: i64,
    krec: const ProviderApiKey&,
    shown: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var name_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, krec.provider).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap());
    if krec.verified {
        name_row = name_row.child(kui::pro_badge(ui, kui::tr(ui, "Verified", "已验证"), kui::ProTone.Green, false));
    }

    let key_text: const u8[:] = if shown { krec.raw_preview } else { krec.masked };

    var right_col = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0);
    if !narrow {
        right_col = right_col.child(
            kui_ui::text_el(ui, krec.added)
                .id_u64(key(base, str("key-added-", ki)))
                .mr(4.0)
                .text_size(12.0)
                .text_color(p.faint)
                .whitespace_nowrap()
        );
    }
    right_col = right_col
        .child(sm_icon_btn(
            ui,
            key(base, str("key-eye-", ki)),
            kui::ProIcon.Eye,
            kui::tr(ui, "Reveal masked key", "切换密钥显示"),
            28.0,
            shown,
        ))
        .child(sm_btn(
            ui,
            key(base, str("key-verify-", ki)),
            kui::tr(ui, "Test", "测试"),
            false,
            kui::ProIcon.Check,
            kui::ProBtnStyle.Ghost,
            true,
        ))
        .child(sm_icon_btn(
            ui,
            key(base, str("key-del-", ki)),
            kui::ProIcon.Trash,
            str("Remove ", krec.provider, " key"),
            28.0,
            false,
        ));

    var row = kui_ui::div(ui)
        .id_u64(key(base, str("key-row-", ki)))
        .w_full()
        .flex_none()
        .min_h(54.0)
        .pl(16.0)
        .pr(12.0)
        .py_pad(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(provider_logo_tile(ui, krec.provider, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(name_row)
                        .child(kui_ui::text_el(ui, key_text).text_size(12.0).text_color(p.muted).truncate())
                )
        )
        .child(right_col);
    if ki > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_keys_section(
    s: const SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let key_prov_open = is_menu_key_provider(s.open_menu);
    let secret_revealed = !s.key_secret_ed.masked;
    let prov_label: const u8[:] = if s.key_provider.len > 0 { s.key_provider } else { "Anthropic" };

    var head_row = kui_ui::div(ui)
        .w_full()
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .when(!narrow) { it.flex_1() }
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "API keys", "API 密钥 (BYOK)")).text_size(14.0).line_height(20.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Bring your own key and that provider bills you directly – its usage no longer counts toward your plan.", "配置自有密钥后由供应商直接计费，相关调用不再消耗团队套餐额度。"))
                        .max_w(580.0).text_size(13.0).line_height(20.0).text_color(p.muted)
                )
        )
        .child(sm_btn(
            ui,
            key(base, "btn-add-key"),
            kui::tr(ui, "Add key", "添加密钥"),
            true,
            kui::ProIcon.Plus,
            kui::ProBtnStyle.Secondary,
            true,
        ));
    head_row = if narrow {
        head_row.flex_col().items_start().gap(10.0)
    } else {
        head_row.flex_row().items_end().justify_between().gap(24.0)
    };

    var section = kui_ui::div(ui)
        .id_u64(key(base, "keys-section"))
        .w_full()
        .flex_none()
        .mt(36.0)
        .flex_col()
        .child(head_row);

    // Inline BYOK key form inside pro_fold
    let key_form_amt = kui::pro_phase(ui, key(base, "key-form-fold-phase"), s.key_form_open, 0.22, 0.16);
    if key_form_amt > 0.001 {
        var form_head = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Add provider API key", "添加供应商 API 密钥")).text_size(13.0).font_medium().text_color(p.strong));
        if s.key_test_banner.len > 0 {
            form_head = form_head.child(kui::pro_badge(ui, s.key_test_banner, kui::ProTone.Green, true));
        }

        let prov_trigger = kui_ui::div(ui)
            .id_u64(key(base, "key-prov-trigger"))
            .role(kgpui::Role.Button)
            .aria_label(prov_label)
            .tab_index(0)
            .w(if narrow { 220.0 } else { 164.0 })
            .flex_none()
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(p.subtle)
            .border_1()
            .border_color(if key_prov_open { p.ink } else { p.line_strong })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(provider_color_glyph(ui, prov_label, 14.0, p))
            .child(kui_ui::text_el(ui, prov_label).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
            .child(kui::pro_icon(ui, if key_prov_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));

        let secret_focused = ui.is_focused(s.key_secret_ed.id);
        var secret_box = kui_ui::div(ui)
            .id_u64(key(base, "key-secret-box"))
            .h(32.0)
            .pl(10.0)
            .pr(4.0)
            .rounded(7.0)
            .bg(p.subtle)
            .border_1()
            .border_color(if secret_focused { p.focus } else { p.line_strong })
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::input_line(
                ui,
                s.key_secret_ed,
                "sk-ant-api03-••••••••••••••••",
                12.5,
                28.0,
                p.ink,
                p.faint,
                p.accent_soft,
            ))
            .child(sm_icon_btn(
                ui,
                key(base, "toggle-key-reveal"),
                kui::ProIcon.Eye,
                if secret_revealed { kui::tr(ui, "Hide key", "隐藏密钥") } else { kui::tr(ui, "Reveal key", "显示密钥") },
                24.0,
                secret_revealed,
            ));
        secret_box = if narrow { secret_box.w_full() } else { secret_box.flex_1().min_w_0() };

        let form_actions = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(sm_btn(ui, key(base, "key-test"), kui::tr(ui, "Test", "测试连接"), false, kui::ProIcon.Check, kui::ProBtnStyle.Secondary, true))
            .child(sm_btn(ui, key(base, "key-cancel"), kui::tr(ui, "Cancel", "取消"), false, kui::ProIcon.Close, kui::ProBtnStyle.Ghost, true))
            .child(sm_btn(ui, key(base, "key-save"), kui::tr(ui, "Save key", "保存密钥"), false, kui::ProIcon.Check, kui::ProBtnStyle.Primary, true));

        var form_row = kui_ui::div(ui)
            .w_full()
            .gap(8.0)
            .child(prov_trigger)
            .child(secret_box)
            .child(form_actions);
        form_row = if narrow {
            form_row.flex_col().items_start()
        } else {
            form_row.flex_row().items_center()
        };

        var form_card = kui_ui::div(ui)
            .id_u64(key(base, "key-form-card"))
            .w_full()
            .p(16.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(10.0)
            .child(form_head)
            .child(form_row);

        let prov_fold_amt = kui::pro_phase(ui, key(base, "key-prov-fold-phase"), key_prov_open, 0.20, 0.14);
        if prov_fold_amt > 0.001 {
            let prov_choices: (const u8[:])[5] = ["Anthropic", "OpenAI", "Google Gemini", "Mistral", "xAI"];
            var prov_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
            for ki in 0..5 {
                prov_row = prov_row.child(render_key_prov_chip(ui, base, ki, prov_choices[ki], prov_label == prov_choices[ki], p));
            }
            form_card = form_card.child(kui::pro_fold(
                ui,
                key(base, "key-prov-fold"),
                prov_fold_amt,
                32.0,
                prov_row,
            ));
        }

        section = section.child(kui::pro_fold(
            ui,
            key(base, "key-form-fold"),
            key_form_amt,
            if narrow { 210.0 } else { 118.0 },
            kui_ui::div(ui).w_full().pt(12.0).child(form_card),
        ));
    }

    if s.keys.len == 0 {
        let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
        section = section.child(
            kui_ui::div(ui)
                .id_u64(key(base, "keys-empty"))
                .w_full()
                .mt(12.0)
                .py_pad(44.0)
                .px_pad(24.0)
                .rounded(12.0)
                .bg(frame_tint)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .size(42.0).rounded(11.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, SVG_KEY, 18.0, 24.0, p.muted))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "No API keys", "尚未添加 API 密钥")).mt(14.0).text_size(13.5).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Usage runs on your plan until you add a provider's key.", "在添加自有供应商密钥前，所有调用将计入团队套餐额度。"))
                        .mt(4.0).max_w(360.0).text_center().text_size(13.0).text_color(p.muted)
                )
                .child(
                    kui_ui::div(ui).mt(16.0).child(sm_btn(
                        ui,
                        key(base, "empty-add-key"),
                        kui::tr(ui, "Add key", "添加密钥"),
                        true,
                        kui::ProIcon.Plus,
                        kui::ProBtnStyle.Secondary,
                        true,
                    ))
                )
        );
    } else {
        var card = kui_ui::div(ui)
            .id_u64(key(base, "keys-card"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();
        for ki in 0..s.keys.len {
            card = card.child(render_key_row(ui, base, ki, s.keys[ki], s.revealed_keys[ki], narrow, p));
        }
        section = section.child(card);
    }

    section
}

fn render_skeleton_prov_row(ui: kui_ui::Ui&, idx: i64, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 28.0, 28.0, 8.0, phase + (idx * 0.1) as f32))
                .child(kui::pro_skeleton_bar_shimmer(ui, 130.0, 14.0, 4.0, phase))
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 64.0, 18.0, 9.0, phase))
}

fn render_loading_skeleton(ui: kui_ui::Ui&, base: u64, narrow: bool, page_w: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let pick_w: f32 = if narrow { min(180.0, max(120.0, page_w - 84.0)) } else { 180.0 };
    let banner_w: f32 = min(320.0, max(160.0, page_w - 80.0));
    let bar1_w: f32 = min(220.0, max(120.0, page_w - 100.0));
    let bar2_w: f32 = min(180.0, max(110.0, page_w - 100.0));

    var r1 = kui_ui::div(ui).w_full().gap(10.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, bar1_w, 16.0, 4.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, pick_w, 30.0, 7.0, phase));
    r1 = if narrow { r1.flex_col().items_start() } else { r1.flex_row().items_center().justify_between() };

    var r2 = kui_ui::div(ui).w_full().gap(10.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, bar2_w, 16.0, 4.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, pick_w, 30.0, 7.0, phase));
    r2 = if narrow { r2.flex_col().items_start() } else { r2.flex_row().items_center().justify_between() };

    var tb = kui_ui::div(ui).w_full().gap(10.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, min(190.0, max(120.0, page_w - 60.0)), 26.0, 7.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, min(210.0, max(120.0, page_w - 60.0)), 26.0, 7.0, phase));
    tb = if narrow { tb.flex_col().items_start() } else { tb.flex_row().items_center().justify_between() };

    var col = kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .mt(36.0)
        .flex_col()
        .gap(20.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 14.0, 4.0, phase))
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(16.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(14.0)
                .child(r1)
                .child(kui::pro_skeleton_bar_shimmer(ui, banner_w, 96.0, 10.0, phase))
                .child(r2)
        )
        .child(tb);

    for i in 0..3 {
        col = col.child(render_skeleton_prov_row(ui, i, phase, p));
    }
    col
}

fn render_empty_card(
    ui: kui_ui::Ui&,
    card_eid: u64,
    icon: kui::ProIcon,
    title: const u8[:],
    desc: const u8[:],
    action_eid: u64,
    action_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(card_eid)
        .w_full()
        .flex_none()
        .mt(20.0)
        .p(28.0)
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0).rounded(10.0).bg(p.subtle)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, icon, 20.0, p.muted))
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc).max_w(380.0).text_size(13.0).text_color(p.muted).text_center())
        .child(
            kui_ui::div(ui).mt(4.0).child(sm_btn(
                ui,
                action_eid,
                action_label,
                false,
                kui::ProIcon.Plus,
                kui::ProBtnStyle.Secondary,
                true,
            ))
        )
}

// --- Inner Settings Page Renderer ---

fn render_page(s: SettingsModelsScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let narrow = page_w < 600.0;
    let query: const u8[:] = s.search_ed.value;
    let searching = trim_slice(query).len > 0;

    let skel_phase: f32 = if s.loading && !rm {
        ui.request_animation_frame();
        let elapsed = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
        let cyc = elapsed * 0.9;
        cyc - floor(cyc as f64) as f32
    } else {
        0.25
    };

    var content = kui_ui::div(ui)
        .w_full()
        .max_w(760.0)
        .flex_none()
        .pt(if narrow { 32.0 } else { 46.0 })
        .pb(56.0)
        .px_pad(if narrow { 20.0 } else { 32.0 })
        .flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Models", "模型")).text_size(24.0).line_height(32.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Choose the models people in your workspace can use.", "管理工作区成员可用的模型、路由规则与自有密钥。")).mt(4.0).text_size(13.0).line_height(20.0).text_color(p.text));

    if s.loading {
        content = content.child(render_loading_skeleton(ui, base, narrow, page_w, skel_phase, p));
    } else {
        content = content
            .child(kui_ui::text_el(ui, kui::tr(ui, "Defaults", "默认设置")).mt(36.0).text_size(14.0).line_height(20.0).font_medium().text_color(p.strong))
            .child(s.render_defaults_card(ui, base, narrow, page_w, p))
            .child(s.render_toolbar(ui, base, narrow, p));

        let custom_fold_amt = kui::pro_phase(ui, key(base, "custom-model-fold-phase"), s.custom_form_open, 0.22, 0.16);
        if custom_fold_amt > 0.001 {
            content = content.child(kui::pro_fold(
                ui,
                key(base, "custom-model-fold"),
                custom_fold_amt,
                if narrow { 220.0 } else { 120.0 },
                s.render_custom_model_form(ui, base, narrow, p),
            ));
        }

        let f_int = filter_to_int(s.filter);
        var list_key: i64 = 1 + f_int;
        var list_body = kui_ui::div(ui);
        if s.empty {
            list_key = 100;
            list_body = render_empty_card(
                ui,
                key(base, "models-empty-card"),
                kui::ProIcon.Sparkles,
                kui::tr(ui, "No models yet", "暂无可用模型"),
                kui::tr(ui, "Connect a custom endpoint or enable workspace providers to make models selectable in chat.", "添加自定义推理端点或开启模型供应商后，成员即可在对话中选用。"),
                key(base, "empty-custom-model"),
                kui::tr(ui, "Custom model", "自定义模型"),
                p,
            );
        } else {
            let filtered = filter_model_providers(s.providers, s.filter, query);
            if filtered.len == 0 {
                list_key = 20 + f_int;
                list_body = render_empty_card(
                    ui,
                    key(base, "models-no-match-card"),
                    kui::ProIcon.Search,
                    kui::tr(ui, "No matching models", "未找到匹配的模型"),
                    kui::tr(ui, "Try clearing your search or switching the model filter.", "请尝试清空搜索词或切换上方筛选标签。"),
                    key(base, "reset-model-filters"),
                    kui::tr(ui, "Reset filters", "重置筛选"),
                    p,
                );
            } else {
                var list_col = kui_ui::div(ui).w_full().flex_col();
                let regions: HostingRegion[3] = [HostingRegion.Eu, HostingRegion.Global, HostingRegion.Custom];
                for ri in 0..3 {
                    let sec_el, has_sec = render_region_section(s, ui, base, regions[ri], filtered, searching, narrow, p);
                    if has_sec {
                        list_col = list_col.child(sec_el);
                    }
                }
                list_body = list_col;
            }
        }

        content = content
            .child(kui::pro_view_transition(ui, key(base, "models-list-vtx"), list_key, list_body).flex_none())
            .child(s.render_keys_section(ui, base, narrow, p));
    }

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .min_h(520.0)
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .flex_col()
                .items_center()
                .child(content)
        );

    if s.toast_msg.len > 0 {
        page = page.child(kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg));
    }
    page
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsModelsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    let fallback_w: f32 = if s.standalone {
        ui.viewport_w
    } else {
        let side_w = s.shell.page_sidebar_width(ui, shell_base);
        let inset: f32 = if side_w == 0.0 { 16.0 } else { 8.0 };
        max(1.0, ui.viewport_w - side_w - inset - 2.0)
    };
    let measured = ui.bounds_of(key(base, "page-root")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if s.standalone && measured <= 1.0 {
        ui.request_animation_frame();
    }
    let page_w = if measured > 1.0 && !vp_changed { measured } else { fallback_w };
    s.page_width = page_w;

    let page = s.render_page(ui, base, page_w);
    if s.standalone {
        return page;
    }

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname_str: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(SettingsModelsEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsModelsEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsModelsScreen[16] = [SettingsModelsScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-models:preview") {
        init_screen(s, "settings-models");
    }
    s.render(ui)
}
