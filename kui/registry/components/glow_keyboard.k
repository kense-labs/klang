// GlowKeyboard — Self-typing AI chat input above a frosted glass 6-row macOS keyboard & reactive aurora floor.
// Source-to-source pure-K translation of upstream `registry/src/components/glow_keyboard.rs`
// preserving the visual richness of `cover-glow-keyboard-zh-dark.jpg`.

namespace kui_glow_keyboard;

import std;
import kgpui;
import primitives.control;
import primitives.pro_icons;
import primitives.editor;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import engine.text;
import foundation.theme;
import components.pro_chrome;

// ── Upstream Key Layout Types ────────────────────────────────────────────────

enum KeyStyle {
    Alpha,
    Mod,
    ModSmall,
    FKey,
    TouchId,
    Arrow,
    HalfArrow,
}

struct KeySpec {
    id_str: const u8[:],
    legend: const u8[:],
    icon_kind: i64 = 0, // 0=text, 1=TouchID, 2=Backspace, 3=Tab, 4=Caps, 5=Return, 6=Shift, 7=Ctrl, 8=Opt, 9=Cmd, 10=Left, 11=Up, 12=Down, 13=Right
    x: f32 = 0.0,
    y: f32 = 0.0,
    w: f32 = 96.0,
    h: f32 = 96.0,
    style: KeyStyle = KeyStyle.Alpha,
}

struct KeyCapAnim {
    held: bool = false,
    until: f64 = -1.0,
    press: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    hover: kui_ui::Slide = kui_ui::slide_snappy(0.0),
}

struct WavePulse {
    u_x: f32 = 1100.0,
    born: f64 = 0.0,
}

// ── CJK Pinyin & Key Mapping (matching upstream cjk_pinyin + map_char_to_key) ─

fn is_cjk_ideograph(cp: u32) -> bool {
    (cp >= 0x3400 && cp <= 0x9FFF) || (cp >= 0xF900 && cp <= 0xFAFF) || (cp >= 0x20000 && cp <= 0x2CEAF)
}

fn cjk_pinyin(cp: u32) -> const u8[:] {
    // Built-in hiking prompts and the custom-prompt vocabulary.
    if cp == 0x89C4 { return "gui"; }    // 规
    if cp == 0x5212 { return "hua"; }    // 划
    if cp == 0x516D { return "liu"; }    // 六
    if cp == 0x6708 { return "yue"; }    // 月
    if cp == 0x591A { return "duo"; }    // 多
    if cp == 0x6D1B { return "luo"; }    // 洛
    if cp == 0x7C73 { return "mi"; }     // 米
    if cp == 0x8482 { return "di"; }     // 蒂
    if cp == 0x4E09 { return "san"; }    // 三
    if cp == 0x5929 { return "tian"; }   // 天
    if cp == 0x4E24 { return "liang"; }  // 两
    if cp == 0x591C { return "ye"; }     // 夜
    if cp == 0x5C71 { return "shan"; }   // 山
    if cp == 0x5C4B { return "wu"; }     // 屋
    if cp == 0x5F92 { return "tu"; }     // 徒
    if cp == 0x6B65 { return "bu"; }     // 步
    if cp == 0x8DEF { return "lu"; }     // 路
    if cp == 0x7EBF { return "xian"; }   // 线
    if cp == 0x6574 { return "zheng"; }  // 整
    if cp == 0x7406 { return "li"; }     // 理
    if cp == 0x516C { return "gong"; }   // 公
    if cp == 0x65A4 { return "jin"; }    // 斤
    if cp == 0x4EE5 { return "yi"; }     // 以
    if cp == 0x5185 { return "nei"; }    // 内
    if cp == 0x7684 { return "de"; }     // 的
    if cp == 0x4E91 { return "yun"; }    // 云
    if cp == 0x96FE { return "wu"; }     // 雾
    if cp == 0x810A { return "ji"; }     // 脊
    if cp == 0x8F7B { return "qing"; }   // 轻
    if cp == 0x91CF { return "liang"; }  // 量
    if cp == 0x5316 { return "hua"; }    // 化
    if cp == 0x88C5 { return "zhuang"; } // 装
    if cp == 0x5907 { return "bei"; }    // 备
    if cp == 0x6E05 { return "qing"; }   // 清
    if cp == 0x5355 { return "dan"; }    // 单
    if cp == 0x67E5 { return "cha"; }    // 查
    if cp == 0x627E { return "zhao"; }   // 找
    if cp == 0x5200 { return "dao"; }    // 刀
    if cp == 0x950B { return "feng"; }   // 锋
    if cp == 0x4E0E { return "yu"; }     // 与
    if cp == 0x4F11 { return "xiu"; }    // 休
    if cp == 0x65AF { return "si"; }     // 斯
    if cp == 0x9AD8 { return "gao"; }    // 高
    if cp == 0x539F { return "yuan"; }   // 原
    if cp == 0x9644 { return "fu"; }     // 附
    if cp == 0x8FD1 { return "jin"; }    // 近
    if cp == 0x65E5 { return "ri"; }     // 日
    if cp == 0x51FA { return "chu"; }    // 出
    if cp == 0x89C2 { return "guan"; }   // 观
    if cp == 0x666F { return "jing"; }   // 景
    if cp == 0x673A { return "ji"; }     // 机
    if cp == 0x4F4D { return "wei"; }    // 位
    if cp == 0x5E2E { return "bang"; } // 帮
    if cp == 0x6211 { return "wo"; } // 我
    if cp == 0x5199 { return "xie"; } // 写
    if cp == 0x4E00 { return "yi"; } // 一
    if cp == 0x4EFD { return "fen"; } // 份
    if cp == 0x5206 { return "fen"; } // 分
    if cp == 0x6790 { return "xi"; } // 析
    if cp == 0x62A5 { return "bao"; } // 报
    if cp == 0x544A { return "gao"; } // 告
    if cp == 0x8BBE { return "she"; } // 设
    if cp == 0x8BA1 { return "ji"; } // 计
    if cp == 0x751F { return "sheng"; } // 生
    if cp == 0x6210 { return "cheng"; } // 成
    if cp == 0x603B { return "zong"; } // 总
    if cp == 0x7ED3 { return "jie"; } // 结
    if cp == 0x4EE3 { return "dai"; } // 代
    if cp == 0x7801 { return "ma"; } // 码
    if cp == 0x4F18 { return "you"; } // 优
    if cp == 0x65B9 { return "fang"; } // 方
    if cp == 0x6848 { return "an"; } // 案
    if cp == 0x641C { return "sou"; } // 搜
    if cp == 0x7D22 { return "suo"; } // 索
    if cp == 0x7FFB { return "fan"; } // 翻
    if cp == 0x8BD1 { return "yi"; } // 译
    if cp == 0x6570 { return "shu"; } // 数
    if cp == 0x636E { return "ju"; } // 据
    let fallbacks: const u8[:][24] = [
                "shi", "zhe", "wei", "lai", "kan", "hao", "xin", "ren", "jia", "dao", "cheng",
                "gong", "jian", "ming", "tian", "wen", "dong", "shui", "guang", "xing", "hai",
                "yang", "chun", "lin",];
    fallbacks[((cp as i64) * 17) % 24]
}

fn map_ascii_to_key(ch: u8) -> const u8[:], bool {
    if ch >= 'a' && ch <= 'z' {
        let low: const u8[:][26] = [
            "a","b","c","d","e","f","g","h","i","j","k","l","m",
            "n","o","p","q","r","s","t","u","v","w","x","y","z",
        ];
        return low[(ch - 'a') as i64], false;
    }
    if ch >= 'A' && ch <= 'Z' {
        let low: const u8[:][26] = [
            "a","b","c","d","e","f","g","h","i","j","k","l","m",
            "n","o","p","q","r","s","t","u","v","w","x","y","z",
        ];
        return low[(ch - 'A') as i64], true;
    }
    if ch == '0' || ch == ')' { return "0", ch == ')'; }
    if ch == '1' || ch == '!' { return "1", ch == '!'; }
    if ch == '2' || ch == '@' { return "2", ch == '@'; }
    if ch == '3' || ch == '#' { return "3", ch == '#'; }
    if ch == '4' || ch == '$' { return "4", ch == '$'; }
    if ch == '5' || ch == '%' { return "5", ch == '%'; }
    if ch == '6' || ch == '^' { return "6", ch == '^'; }
    if ch == '7' || ch == '&' { return "7", ch == '&'; }
    if ch == '8' || ch == '*' { return "8", ch == '*'; }
    if ch == '9' || ch == '(' { return "9", ch == '('; }
    if ch == ' ' { return "space", false; }
    if ch == '-' { return "-", false; }
    if ch == '_' { return "-", true; }
    if ch == '=' { return "=", false; }
    if ch == '+' { return "=", true; }
    if ch == ',' { return ",", false; }
    if ch == '.' { return ".", false; }
    if ch == '/' { return "/", false; }
    if ch == '?' { return "/", true; }
    if ch == ';' { return ";", false; }
    if ch == ':' { return ";", true; }
    if ch == '[' { return "[", false; }
    if ch == ']' { return "]", false; }
    if ch == '\'' || ch == '"' { return "'", ch == '"'; }
    if ch == '\\' || ch == '|' { return "\\",ch == '|'; }
    if ch == '`' || ch == '~' { return "`",ch == '~'; }
    if ch == '{' { return "[",true; }
    if ch == '}' { return "]",true; }
    if ch == '<' { return ",",true; }
    if ch == '>' { return ".",true; }
    return "space", false;
}

// Default 3 bilingual hiking prompts from upstream `default_glow_prompts`
fn default_glow_prompt(zh: bool, idx: i64) -> const u8[:] {
    let i = idx % 3;
    if zh {
        if i == 0 { return "规划六月多洛米蒂三天两夜山屋徒步路线"; }
        if i == 1 { return "整理 8 公斤以内的云雾山脊轻量化徒步装备清单"; }
        return "查找刀锋山与休斯高原附近的日出观景机位";
    }
    if i == 0 { return "Plan a 3-day Dolomites hut-to-hut hike in June"; }
    if i == 1 { return "Pack list for misty ridge trails under 8 kg"; }
    "Find sunrise viewpoints near Seceda and Alpe di Siusi"
}

// ── Complete 78-key 6-row Apple Magic Keyboard geometry (`1575 x 634`) ───────

fn fill_keyboard_layout(keys: KeySpec[..80]&) {
    keys.resize(0);
    // Row 0: Function row (`y = 25, h = 56`)
    keys.push(KeySpec { id_str: "escape", legend: "esc", icon_kind: 0, x: 25.0, y: 25.0, w: 149.0, h: 56.0, style: KeyStyle.ModSmall });
    let flabels: const u8[:][12] = ["F1","F2","F3","F4","F5","F6","F7","F8","F9","F10","F11","F12"];
    var cx_u: f32 = 25.0 + 149.0 + 10.0;
    for fi in 0..12 {
        keys.push(KeySpec { id_str: flabels[fi], legend: flabels[fi], icon_kind: 0, x: cx_u, y: 25.0, w: 96.0, h: 56.0, style: KeyStyle.FKey });
        cx_u += 106.0;
    }
    keys.push(KeySpec { id_str: "touchid", legend: "", icon_kind: 1, x: cx_u, y: 25.0, w: 94.0, h: 56.0, style: KeyStyle.TouchId });

    // Row 1: Number row (`y = 91, h = 96`)
    let r1: const u8[:][13] = ["`","1","2","3","4","5","6","7","8","9","0","-","="];
    cx_u = 25.0;
    for i in 0..13 {
        keys.push(KeySpec { id_str: r1[i], legend: r1[i], icon_kind: 0, x: cx_u, y: 91.0, w: 96.0, h: 96.0, style: KeyStyle.Alpha });
        cx_u += 106.0;
    }
    keys.push(KeySpec { id_str: "backspace", legend: "", icon_kind: 2, x: cx_u, y: 91.0, w: 147.0, h: 96.0, style: KeyStyle.Mod });

    // Row 2: Top alpha row (`y = 197, h = 96`)
    keys.push(KeySpec { id_str: "tab", legend: "", icon_kind: 3, x: 25.0, y: 197.0, w: 147.0, h: 96.0, style: KeyStyle.Mod });
    let r2: const u8[:][13] = ["q","w","e","r","t","y","u","i","o","p","[","]","\\"];
    cx_u = 25.0 + 147.0 + 10.0;
    for i in 0..13 {
        keys.push(KeySpec { id_str: r2[i], legend: r2[i], icon_kind: 0, x: cx_u, y: 197.0, w: 96.0, h: 96.0, style: KeyStyle.Alpha });
        cx_u += 106.0;
    }

    // Row 3: Home alpha row (`y = 303, h = 96`)
    keys.push(KeySpec { id_str: "capslock", legend: "", icon_kind: 4, x: 25.0, y: 303.0, w: 172.0, h: 96.0, style: KeyStyle.Mod });
    let r3: const u8[:][11] = ["a","s","d","f","g","h","j","k","l",";","'"];
    cx_u = 25.0 + 172.0 + 10.0;
    for i in 0..11 {
        keys.push(KeySpec { id_str: r3[i], legend: r3[i], icon_kind: 0, x: cx_u, y: 303.0, w: 96.0, h: 96.0, style: KeyStyle.Alpha });
        cx_u += 106.0;
    }
    keys.push(KeySpec { id_str: "enter", legend: "", icon_kind: 5, x: cx_u, y: 303.0, w: 177.0, h: 96.0, style: KeyStyle.Mod });

    // Row 4: Bottom alpha row (`y = 409, h = 96`)
    keys.push(KeySpec { id_str: "shift-l", legend: "", icon_kind: 6, x: 25.0, y: 409.0, w: 225.0, h: 96.0, style: KeyStyle.Mod });
    let r4: const u8[:][10] = ["z","x","c","v","b","n","m",",",".","/"];
    cx_u = 25.0 + 225.0 + 10.0;
    for i in 0..10 {
        keys.push(KeySpec { id_str: r4[i], legend: r4[i], icon_kind: 0, x: cx_u, y: 409.0, w: 96.0, h: 96.0, style: KeyStyle.Alpha });
        cx_u += 106.0;
    }
    keys.push(KeySpec { id_str: "shift-r", legend: "", icon_kind: 6, x: cx_u, y: 409.0, w: 230.0, h: 96.0, style: KeyStyle.Mod });

    // Row 5: Modifiers, spacebar, and inverted-T arrows (`y = 515, h = 96`)
    cx_u = 25.0;
    keys.push(KeySpec { id_str: "fn", legend: "fn", icon_kind: 0, x: cx_u, y: 515.0, w: 96.0, h: 96.0, style: KeyStyle.ModSmall });
    cx_u += 106.0;
    keys.push(KeySpec { id_str: "ctrl", legend: "", icon_kind: 7, x: cx_u, y: 515.0, w: 96.0, h: 96.0, style: KeyStyle.ModSmall });
    cx_u += 106.0;
    keys.push(KeySpec { id_str: "alt-l", legend: "", icon_kind: 8, x: cx_u, y: 515.0, w: 96.0, h: 96.0, style: KeyStyle.ModSmall });
    cx_u += 106.0;
    keys.push(KeySpec { id_str: "cmd-l", legend: "", icon_kind: 9, x: cx_u, y: 515.0, w: 122.0, h: 96.0, style: KeyStyle.ModSmall });
    cx_u += 132.0;
    keys.push(KeySpec { id_str: "space", legend: "", icon_kind: 0, x: cx_u, y: 515.0, w: 529.0, h: 96.0, style: KeyStyle.Alpha });
    cx_u += 539.0;
    keys.push(KeySpec { id_str: "cmd-r", legend: "", icon_kind: 9, x: cx_u, y: 515.0, w: 122.0, h: 96.0, style: KeyStyle.ModSmall });
    cx_u += 132.0;
    keys.push(KeySpec { id_str: "alt-r", legend: "", icon_kind: 8, x: cx_u, y: 515.0, w: 96.0, h: 96.0, style: KeyStyle.ModSmall });
    cx_u += 106.0;
    keys.push(KeySpec { id_str: "left", legend: "", icon_kind: 10, x: cx_u, y: 565.0, w: 96.0, h: 46.0, style: KeyStyle.Arrow });
    cx_u += 106.0;
    keys.push(KeySpec { id_str: "up", legend: "", icon_kind: 11, x: cx_u, y: 515.0, w: 96.0, h: 45.0, style: KeyStyle.HalfArrow });
    keys.push(KeySpec { id_str: "down", legend: "", icon_kind: 12, x: cx_u, y: 566.0, w: 96.0, h: 45.0, style: KeyStyle.HalfArrow });
    cx_u += 106.0;
    keys.push(KeySpec { id_str: "right", legend: "", icon_kind: 13, x: cx_u, y: 565.0, w: 96.0, h: 46.0, style: KeyStyle.Arrow });
}

// ── Crisp macOS vector keycap SVG glyphs ─────────────────────────────────────

fn key_svg_icon(ui: kui_ui::Ui&, icon_kind: i64, sz: f32, col: kgpui::Hsla) -> kui_ui::El {
    var frag: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"6.5\" stroke=\"currentColor\" stroke-width=\"1.4\"/>";
    if icon_kind == 2 {
        frag = "<path d=\"M9.5 6.5H19.5C20.33 6.5 21 7.17 21 8V16C21 16.83 20.33 17.5 19.5 17.5H9.5L4 12L9.5 6.5Z\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linejoin=\"round\"/><path d=\"M12.5 9.8L16.7 14.2M16.7 9.8L12.5 14.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\"/>";
    } else if icon_kind == 3 {
        frag = "<path d=\"M4 12H16M16 12L11.5 7.5M16 12L11.5 16.5M19.5 6.5V17.5\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
    } else if icon_kind == 4 {
        frag = "<path d=\"M12 4.5L5.5 11.5H9.2V15.5H14.8V11.5H18.5L12 4.5Z\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linejoin=\"round\"/><path d=\"M9.2 18.8H14.8\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\"/>";
    } else if icon_kind == 5 {
        frag = "<path d=\"M19 6.5V12.5C19 13.6 18.1 14.5 17 14.5H6M6 14.5L9.8 10.7M6 14.5L9.8 18.3\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
    } else if icon_kind == 6 {
        frag = "<path d=\"M12 5.5l6.5 7H14.8v6h-5.6v-6H5.5l6.5-7Z\" stroke=\"currentColor\" stroke-width=\"1.45\"/>";
    } else if icon_kind == 7 {
        frag = "<path d=\"M6.5 14.5L12 8.5L17.5 14.5\" stroke=\"currentColor\" stroke-width=\"2.0\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
    } else if icon_kind == 8 {
        frag = "<path d=\"M4.5 7.5H9.2L14.8 16.5H19.5M14.2 7.5H19.5\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
    } else if icon_kind == 9 {
        frag = "<path d=\"M9 9V6.8a2.2 2.2 0 1 0-2.2 2.2H9Zm0 0h6m0 0V6.8a2.2 2.2 0 1 1 2.2 2.2H15Zm0 0v6m0 0h2.2a2.2 2.2 0 1 1-2.2 2.2V15Zm0 0H9m0 0v2.2A2.2 2.2 0 1 1 6.8 15H9Zm0 0V9\" stroke=\"currentColor\" stroke-width=\"1.45\"/>";
    } else if icon_kind == 10 {
        frag = "<path d=\"M20 2L4 12L20 22Z\" fill=\"currentColor\"/>";
    } else if icon_kind == 11 {
        frag = "<path d=\"M12 3L23 21H1Z\" fill=\"currentColor\"/>";
    } else if icon_kind == 12 {
        frag = "<path d=\"M12 21L1 3H23Z\" fill=\"currentColor\"/>";
    } else if icon_kind == 13 {
        frag = "<path d=\"M4 2L20 12L4 22Z\" fill=\"currentColor\"/>";
    }
    kui_ui::svg_el(ui, frag, sz, 24.0, col)
}

// ── State ────────────────────────────────────────────────────────────────────

enum GlowKeyboardEvent { Submit, Change, DemoPaused }
struct GlowKeyboard {
    id_str: const u8[:] = "glow-keyboard",
    prompts: const u8[:][..32] = [],
    custom_prompts: bool = false,
    placeholder: const u8[:] = "",
    label: const u8[:] = "",
    background: kgpui::Hsla = kgpui::Hsla {..},
    custom_bg: bool = false,
    height: f32 = 0.0,
    paused: bool = false,
    loading: bool = false,
    empty: bool = false,
    keys: KeySpec[..80] = [],
    key_anims: KeyCapAnim[..80] = [],
    pulses: WavePulse[..8] = [],
    manual_mode: bool = false,
    manual_text: u8[..4096] = [],
    submitted: u8[..4096] = [],
    events: GlowKeyboardEvent[..256] = [],
    caps_lock: bool = false,
    sticky_shift: bool = false,
    hover_idx: i64 = -1,
    idle_at: f64 = -1.0,
    demo_epoch: f64 = 0.0,
    last_demo_step: i64 = -1,
    last_zh: bool = false,
    submit_at: f64 = -10.0,
    glow_x: kui_ui::Slide = kui_ui::slide_new(1100.0),
    glow_y: kui_ui::Slide = kui_ui::slide_new(757.0),
    glow_energy: kui_ui::Slide = kui_ui::slide_snappy(0.58),
    composer_hover: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    composer_press: kui_ui::Slide = kui_ui::slide_snappy(0.0),
}

fn new(id: const u8[:] = "glow-keyboard") -> GlowKeyboard { GlowKeyboard {id_str:id} }
fn with_prompts(s: GlowKeyboard, prompts: const u8[:][..32]) -> GlowKeyboard {
    GlowKeyboard {prompts:prompts,custom_prompts:true,..s}
}
fn with_placeholder(s: GlowKeyboard, text: const u8[:]) -> GlowKeyboard { GlowKeyboard {placeholder:text,..s} }
fn with_label(s: GlowKeyboard, text: const u8[:]) -> GlowKeyboard { GlowKeyboard {label:text,..s} }
fn with_background(s: GlowKeyboard, bg: kgpui::Hsla) -> GlowKeyboard { GlowKeyboard {background:bg,custom_bg:true,..s} }
fn with_paused(s: GlowKeyboard, flag: bool) -> GlowKeyboard { GlowKeyboard {paused:flag,..s} }
fn with_height(s: GlowKeyboard, height: f32) -> GlowKeyboard { GlowKeyboard {height:max(1.0,height),..s} }
fn with_loading(s: GlowKeyboard, flag: bool) -> GlowKeyboard { GlowKeyboard {loading:flag,..s} }
fn with_empty(s: GlowKeyboard, flag: bool) -> GlowKeyboard { GlowKeyboard {empty:flag,..s} }
fn is_paused(s: const GlowKeyboard&) -> bool { s.paused }
fn is_loading(s: const GlowKeyboard&) -> bool { s.loading }
fn is_empty(s: const GlowKeyboard&) -> bool { s.empty }
fn set_loading(s: GlowKeyboard&, flag: bool) { s.loading = flag; }
fn set_empty(s: GlowKeyboard&, flag: bool) { s.empty = flag; }
fn emit(s: GlowKeyboard&, kind: GlowKeyboardEvent) {
    if s.events.len < 256 { s.events.push(kind); }
}
fn set_paused(s: GlowKeyboard&, flag: bool) {
    if s.paused != flag { s.paused = flag; s.emit(GlowKeyboardEvent.DemoPaused); }
}
fn value(s: const GlowKeyboard&) -> const u8[:] { s.manual_text[..] }
fn append_text(buf: u8[..4096]&, text: const u8[:]) {
    var n = min(4096-buf.len,text.len);
    while n > 0 && n < text.len && (text[n]&0xC0) == 0x80 { n -= 1; }
    buf.append(text[..n]);
}
fn set_value(s: GlowKeyboard&, v: const u8[:]) {
    s.idle_at = -1.0;
    s.manual_mode = true;
    s.manual_text.resize(0);
    append_text(s.manual_text,v);
}
fn restart(s: GlowKeyboard&, now: f64) {
    s.idle_at = -1.0;
    s.manual_mode = false;
    s.manual_text.resize(0);
    s.sticky_shift = false;
    s.demo_epoch = now;
    s.last_demo_step = -1;
}
fn resume_demo(s: GlowKeyboard&) {
    s.restart(kui_ui::now_secs());
    s.paused = false;
    s.emit(GlowKeyboardEvent.DemoPaused);
}
fn ensure_init(st: GlowKeyboard&, now: f64, zh: bool) {
    if st.keys.len == 0 {
        fill_keyboard_layout(st.keys);
        for _ in 0..st.keys.len { st.key_anims.push(KeyCapAnim {}); }
        st.demo_epoch = now;
    }
    if st.last_zh != zh {
        st.last_zh = zh;
        st.demo_epoch = now;
        st.last_demo_step = -1;
    }
}
fn find_key_idx(st: const GlowKeyboard&, kid: const u8[:]) -> i64 {
    for i in 0..st.keys.len { if st.keys[i].id_str == kid { return i; } }
    -1
}
fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}
fn prune(s: GlowKeyboard&, now: f64) {
    var count: i64 = 0;
    for i in 0..s.pulses.len {
        if now-s.pulses[i].born < 0.90 {
            s.pulses[count] = s.pulses[i];
            count += 1;
        }
    }
    s.pulses.resize(count);
}
fn light_key(s: GlowKeyboard&, idx: i64, now: f64, reduced: bool, auto: bool) {
    if idx < 0 { return; }
    let key = s.keys[idx];
    let x = 312.5+key.x+key.w*0.5;
    let speed: f32 = if auto {0.26} else {0.22};
    s.glow_x.duration(x,speed,reduced);
    s.glow_y.duration(440.0+key.y+key.h*0.5,speed,reduced);
    s.glow_energy.set(if auto {0.92} else {1.0},reduced);
    if reduced { return; }
    if s.pulses.len == 8 {
        for i in 0..7 { s.pulses[i] = s.pulses[i+1]; }
        s.pulses.resize(7);
    }
    s.pulses.push(WavePulse {u_x:x,born:now});
}
fn hold(s: GlowKeyboard&, idx: i64, now: f64, physical: bool, reduced: bool) {
    if idx < 0 { return; }
    let cap .= s.key_anims[idx];
    cap.until = now+0.105;
    cap.held = cap.held || physical;
    cap.press.set(1.0,reduced);
}
fn map_char(cp: u32) -> const u8[:], bool {
    if is_cjk_ideograph(cp) { return map_ascii_to_key(cjk_pinyin(cp)[0]); }
    if cp < 128 { return map_ascii_to_key(cp as u8); }
    let full: u32[15] = [0xff09,0xff01,0xff08,0x2014,0xff0c,0x3002,0xff1f,0xff1a,0xff1b,0x3010,0x3011,0x3001,0x201c,0x201d,0x3000];
    let keys = ")!(-,.?:;[]\\\"\" ";
    for i in 0..full.len { if cp == full[i] { return map_ascii_to_key(keys[i]); } }
    return "space",false;
}
fn symbol(ch: u8) -> u8 {
    let src = "`1234567890-=[]\\;',./";
    let dst = "~!@#$%^&*()_+{}|:\"<>?";
    for i in 0..src.len { if src[i] == ch { return dst[i]; } }
    ch
}
fn space(cp: u32) -> bool {
    (cp >= 9 && cp <= 13) || cp == 32 || cp == 0x85 || cp == 0xa0 || cp == 0x1680 ||
        (cp >= 0x2000 && cp <= 0x200a) || cp == 0x2028 || cp == 0x2029 || cp == 0x202f || cp == 0x205f || cp == 0x3000
}
fn submit(s: GlowKeyboard&, text: const u8[:], now: f64, manual: bool) {
    s.submit_at = now;
    var first: i64 = 0;
    var end = text.len;
    if manual {
        first = text.len;
        end = 0;
        var i: i64 = 0;
        while i < text.len {
            let cp, j = kui_ui::utf8_next(text,i);
            if !space(cp) { first = min(first,i); end = j; }
            i = j;
        }
    }
    s.submitted.resize(0);
    if !manual || end > first {
        append_text(s.submitted,text[first..end]);
        s.emit(GlowKeyboardEvent.Submit);
    }
}
fn manual_key(s: GlowKeyboard&, key: const u8[:], cp: u32, shift: bool, physical: bool, now: f64, reduced: bool) {
    s.idle_at = now+4.5;
    s.manual_mode = true;
    var idx = s.find_key_idx(key);
    var extra_shift = false;
    if key == "shift-l" || key == "shift-r" {
        if !physical { s.sticky_shift = !s.sticky_shift; }
    } else if key == "capslock" {
        s.caps_lock = !s.caps_lock;
    } else if key == "escape" {
        s.resume_demo();
    } else {
        let upper = shift || s.sticky_shift;
        s.sticky_shift = false;
        if key == "enter" {
            s.submit(s.manual_text[..],now,true);
            s.manual_text.resize(0);
            s.emit(GlowKeyboardEvent.Change);
        } else if key == "backspace" {
            var start: i64 = 0;
            var pos: i64 = 0;
            while pos < s.manual_text.len {
                start = pos;
                pos = kgpui::next_grapheme(s.manual_text[..],pos);
            }
            s.manual_text.resize(start);
            s.emit(GlowKeyboardEvent.Change);
        } else if key == "space" || cp == 32 {
            idx = s.find_key_idx("space");
            append_text(s.manual_text," ");
            s.emit(GlowKeyboardEvent.Change);
        } else if (cp >= 32 && (cp < 127 || cp >= 160)) || key.len == 1 {
            var ch = cp;
            if cp == 0 { ch = (if upper { symbol(key[0]) } else { key[0] }) as u32; }
            if ch >= 65 && ch <= 90 { ch += 32; }
            if ch >= 97 && ch <= 122 && upper != s.caps_lock { ch -= 32; }
            let kid, sh = map_char(ch);
            idx = s.find_key_idx(kid);
            extra_shift = sh || upper;
            var bytes: u8[..256] = [];
            kui::append_utf8(bytes,ch);
            append_text(s.manual_text,bytes[..]);
            s.emit(GlowKeyboardEvent.Change);
        }
    }
    s.hold(idx,now,physical,reduced);
    if extra_shift { s.hold(s.find_key_idx("shift-l"),now,physical,reduced); }
    s.light_key(idx,now,reduced,false);
}
fn canonical(key: const u8[:]) -> const u8[:] {
    if key == "Enter" || key == "Return" { return "enter"; }
    if key == "Backspace" { return "backspace"; }
    if key == "Shift" || key == "Left Shift" { return "shift-l"; }
    if key == "Right Shift" { return "shift-r"; }
    if key == "CapsLock" || key == "Caps Lock" { return "capslock"; }
    if key == "Tab" { return "tab"; }
    if key == "Escape" { return "escape"; }
    if key == "Left" { return "left"; }
    if key == "Right" { return "right"; }
    if key == "Up" { return "up"; }
    if key == "Down" { return "down"; }
    if key == "Space" || key == " " { return "space"; }
    key
}
fn input(st: GlowKeyboard&, ui: kui_ui::Ui&, base: u64, comp: u64, now: f64) {
    var hovered: i64 = -1;
    var pressed: i64 = -1;
    var mod_shift = false;
    var down = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 && !ev.cancelled {
            down = true;
            mod_shift = ev.shift;
        }
    }
    for i in 0..st.keys.len {
        let id = kui_ui::eid_index(base,100+i);
        if ui.is_hovered(id) { hovered = i; }
        if down && (ui.is_pressed(id) || ui.was_clicked(id)) { pressed = i; }
    }
    if st.hover_idx != hovered && st.manual_mode { st.idle_at = now+4.5; }
    st.hover_idx = hovered;
    if pressed >= 0 {
        ui.set_focus(base);
        st.manual_key(st.keys[pressed].id_str,0,mod_shift,false,now,ui.reduced_motion);
    } else if down && (ui.is_pressed(comp) || ui.was_clicked(comp)) {
        ui.set_focus(base);
        st.manual_mode = true;
        st.idle_at = now+4.5;
    }
    st.composer_hover.set(if ui.is_hovered(comp) {1.0} else {0.0},ui.reduced_motion);
    st.composer_press.set(if ui.is_pressed(comp) && ui.is_hovered(comp) {1.0} else {0.0},ui.reduced_motion);
    if !ui.is_focused(base) {
        for i in 0..st.key_anims.len { st.key_anims[i].held = false; }
        return;
    }
    var skip_space = false;
    for ev in ui.events {
        let key = canonical(ui.event_key_name(ev));
        match ev.kind {
            KeyUp => {
                if key.len == 0 {
                    for i in 0..st.key_anims.len { st.key_anims[i].held = false; }
                } else if key == "shift-l" || key == "shift-r" {
                    st.key_anims[st.find_key_idx("shift-l")].held = false;
                    st.key_anims[st.find_key_idx("shift-r")].held = false;
                } else {
                    var idx = st.find_key_idx(key);
                    if idx < 0 {
                        let code,_ = kui_ui::utf8_next(key,0);
                        let kid,_ = map_char(code);
                        idx = st.find_key_idx(kid);
                    }
                    if idx >= 0 { st.key_anims[idx].held = false; }
                    if st.manual_mode { st.idle_at = now+4.5; }
                }
            },
            KeyDown => {
                if !ev.ctrl && !ev.meta && key.len == 1 {
                    // SDL reports the scan key first and committed text separately.
                    let kid,_ = map_ascii_to_key(key[0]);
                    let idx = st.find_key_idx(kid);
                    if idx >= 0 { st.key_anims[idx].held = true; }
                } else if !ev.ctrl && !ev.meta && key.len > 1 && st.find_key_idx(key) >= 0 {
                    skip_space = key == "space";
                    st.manual_key(key,0,ev.shift,true,now,ui.reduced_motion);
                }
            },
            TextInput => {
                if ev.codepoint == 32 && skip_space { skip_space = false; continue; }
                skip_space = false;
                if ev.codepoint < 32 || ev.ctrl || ev.meta { continue; }
                let shifted = ev.shift || st.key_anims[st.find_key_idx("shift-l")].held || st.key_anims[st.find_key_idx("shift-r")].held;
                st.manual_key("",ev.codepoint,shifted,false,now,ui.reduced_motion);
                if key.len > 0 {
                    let kid,_ = map_char(ev.codepoint);
                    let i = st.find_key_idx(kid);
                    if i >= 0 { st.key_anims[i].held = true; }
                }
            },
            _ => {},
        }
    }
}

// The 160 × 92 texture has an 18 × 14 guard band for the two blur kernels.
fn unit(v: f32) -> f32 { min(1.0,max(0.0,v)) }
fn phase_sample(a: f32, b: f32, c: f32, sn: f32, cs: f32) -> f32 {
    let mean = (a+b+c)/3.0;
    mean+(a-mean)*cs+(b-c)*0.57735026*sn
}
fn crest(x: f32, y: const f32[:]) -> f32 {
    if x < 291.3 || x > 3155.8 { return 1e6; }
    if x <= 926.8 {
        let u = (x-291.3)/635.5;
        let v = 1.0-u;
        return v*v*v*y[1]+3.0*v*v*u*(y[1]+6.0)+3.0*v*u*u*y[0]+u*u*u*y[0];
    }
    if x <= 1230.8 { return y[0]; }
    if x <= 1510.8 { return y[0]+(y[4]-y[0])*(x-1230.8)/280.0; }
    if x <= 1898.8 { return y[4]; }
    if x <= 2189.3 { return y[4]+(y[3]-y[4])*(x-1898.8)/290.5; }
    if x <= 2493.8 { return y[3]; }
    y[3]+(y[2]-y[3])*(x-2493.8)/662.0
}

// One edge-clamped running sum per scanline, transposed for the vertical pass.
fn blur_rows(src: const f32[:], dst: f32[:], w: i64, h: i64, radius: i64) {
    let scale: f32 = 1.0/(2*radius+1);
    for y in 0..h {
        let start = y*w;
        var total = src[start]*(radius+1);
        for j in 1..radius+1 { total += src[start+j]; }
        for x in 0..w {
            dst[x*h+y] = total*scale;
            total += src[start+min(w-1,x+radius+1)]-src[start+max(0,x-radius)];
        }
    }
}
struct Plume { x: f32, age: f32, lift: f32, strength: f32 }
fn rasterize_floor(st: const GlowKeyboard&, dark: bool, bg: kgpui::Hsla, phase: f32, now: f64, pixels: u8[>..]&) {
    let theta = (phase+0.55)*TAU;
    let sn: f32 = if phase < 0.0 { 0.0 } else { sin(theta) };
    let cs: f32 = if phase < 0.0 { 1.0 } else { cos(theta) };
    var heights: f32[5] = [583.4,389.3,456.3,587.8,318.8];
    if phase >= 0.0 {
        heights[0] = 565.65+79.55*sin(theta-0.52);
        heights[1] = 291.70+109.60*sin(theta+2.25);
        heights[2] = 361.45+109.85*sin(theta-1.38);
        heights[3] = 565.40+79.60*sin(theta+3.10);
        heights[4] = 429.30+109.50*sin(theta+1.18);
    }
    let cx = phase_sample(0.0,-120.0,100.0,sn,cs);
    let cy = phase_sample(0.0,-20.0,12.0,sn,cs);
    let cw = phase_sample(1.0,1.05,0.98,sn,cs);
    let ch = phase_sample(1.0,1.08,0.96,sn,cs);
    let lx = phase_sample(0.0,-100.0,85.0,sn,cs);
    let ly = phase_sample(0.0,-10.0,10.0,sn,cs);
    let lw = phase_sample(1.0,1.03,0.98,sn,cs);
    let lh = phase_sample(1.0,1.00,0.94,sn,cs);
    let ratio: f32 = 3447.1/2904.96;
    var waves: Plume[..8] = [];
    for pulse in st.pulses {
        if now-pulse.born >= 0.85 { continue; }
        let age = unit(((now-pulse.born)/0.85) as f32);
        waves.push(Plume {x:pulse.u_x,age:age,lift:265.0*sin(age*PI)*(1.0-0.45*age),strength:pow(1.0-age,1.25 as f32)});
    }
    var top: f32[196] = [0.0;196];
    var light: f32[196] = [0.0;196];
    for x in 0..196 {
        let ux = ((x as f32)-17.5)*13.75;
        var lift: f32 = 0.0;
        for p in waves {
            let dx = (ux-p.x)/215.0;
            lift += p.lift*exp(-dx*dx);
        }
        top[x] = crest(1723.55+(ux-cx-1142.25)/cw,heights)-lift;
        light[x] = crest((1452.48+(ux-lx-1141.98)/lw)*ratio,heights)-0.85*lift;
    }
    let gain: f32 = if dark {0.28} else {0.82};
    let n: i64 = 196*120;
    var planes: f32[>..] = [];
    planes.resize(5*n,0.0);
    for y in 0..120 {
        let uy = ((y as f32)-13.5)*1200.0/92.0;
        let color_y = 1059.87+(uy-cy-1521.57)/ch;
        let light_y = (893.179+(uy-ly-1569.679)/lh)*ratio;
        let dc = 1200.0/92.0/ch;
        let dl = 1200.0/92.0/lh*ratio;
        let base = unit((1222.8-color_y)/dc+0.5);
        let glow = unit((1222.8-light_y)/dl+0.5);
        let t = unit((color_y-423.3)/471.0);
        let a = unit(t/0.302885);
        let b = unit((t-0.302885)/0.370192);
        let green = (119.0*(1.0-a)+115.0*b)/255.0;
        let blue = (a+2.0*b)/3.0;
        for x in 0..196 {
            let i = y*196+x;
            let coverage = unit((color_y-top[x])/dc+0.5)*base;
            planes[i] = (1.0-b)*coverage;
            planes[n+i] = green*coverage;
            planes[2*n+i] = blue*coverage;
            planes[3*n+i] = coverage;
            planes[4*n+i] = gain*glow*unit((light_y-light[x])/dl+0.5);
        }
        for p in waves {
            let dy = (uy-1040.0+520.0*p.age)/225.0;
            if abs(dy) >= 1.0 { continue; }
            let center = (p.x/13.75+17.5) as i64;
            for x in max(0,center-14)..min(196,center+15) {
                let dx = (((x as f32)-17.5)*13.75-p.x)/185.0;
                let f = (1.0-dx*dx-dy*dy)*p.strength;
                if f <= 0.0 { continue; }
                let i = y*196+x;
                let alpha = f*0.72;
                planes[i] = unit(planes[i]+alpha);
                planes[n+i] = unit(planes[n+i]+alpha*(0.57-0.25*p.age));
                planes[2*n+i] = unit(planes[2*n+i]+alpha*0.42);
                planes[3*n+i] = unit(planes[3*n+i]+alpha);
                planes[4*n+i] = unit(planes[4*n+i]+f*gain*0.85);
            }
        }
    }
    var tmp: f32[>..] = [];
    tmp.resize(n,0.0);
    for channel in 0..5 {
        let plane = planes[channel*n..(channel+1)*n];
        for _ in 0..3 {
            blur_rows(plane,tmp,196,120,if channel==4 {8} else {10});
            blur_rows(tmp,plane,120,196,if channel==4 {8} else {10});
        }
    }
    let bayer: f32[16] = [0.0,8.0,2.0,10.0,12.0,4.0,14.0,6.0,3.0,11.0,1.0,9.0,15.0,7.0,13.0,5.0];
    let rgb = kui_ui::to_u8_rgba(bg);
    pixels.resize(160*92*4,0);
    for y in 0..92 {
        for x in 0..160 {
            let i = (y+14)*196+x+18;
            let dst = (y*160+x)*4;
            let dither = bayer[(y&3)*4+(x&3)]/16.0;
            let mix_bg = 1.0-unit(planes[3*n+i]);
            for c in 0..3 {
                let val = (rgb[c] as f32)*mix_bg+(planes[c*n+i]+unit(planes[4*n+i]))*255.0;
                pixels[dst+c] = min(255.0,max(0.0,val+dither)) as u8;
            }
            pixels[dst+3] = 255;
        }
    }
}

// Replay just the current prefix. The same walk computes the loop length,
// without retaining a copy of the prompt after every keystroke.
struct Timeline {
    at: i64 = -1,
    hold_ms: i64 = 0,
    key: const u8[:] = "",
    shift: bool = false,
    text: u8[..4096] = [],
    total: i64 = 480,
    time: i64,
}
fn step(t: Timeline&, key: const u8[:], shift: bool, hold_ms: i64, duration_ms: i64) {
    if t.total <= t.time {
        t.at = t.total;
        t.hold_ms = hold_ms;
        t.key = key;
        t.shift = shift;
    }
    t.total += duration_ms;
}
fn walk(t: Timeline&, st: const GlowKeyboard&, zh: bool) {
    let count = if st.custom_prompts {st.prompts.len} else {3};
    for p in 0..count {
        let prompt = if st.custom_prompts {st.prompts[p]} else {default_glow_prompt(zh,p)};
        var typo: i64 = -1;
        var off: i64 = 0;
        var length: i64 = 0;
        var cjk = false;
        while off < prompt.len {
            let cp,next = kui_ui::utf8_next(prompt,off);
            if length >= 8 && typo < 0 && cp >= 97 && cp <= 122 && cp != 111 { typo = length; }
            if is_cjk_ideograph(cp) { cjk = true; }
            off = next;
            length += 1;
        }
        if p != 0 || cjk || length <= 14 { typo = -1; }
        off = 0;
        var i: i64 = 0;
        while off < prompt.len {
            let cp,next = kui_ui::utf8_next(prompt,off);
            if is_cjk_ideograph(cp) {
                let start = t.text.len;
                var last = off;
                var letters: i64 = 0;
                var part: i64 = 0;
                while part < 2 && last < prompt.len {
                    let han,end = kui_ui::utf8_next(prompt,last);
                    if !is_cjk_ideograph(han) { break; }
                    for ch in cjk_pinyin(han) {
                        letters += 1;
                        let dur = 62+(i+part*7+letters*13)%28;
                        let kid,sh = map_ascii_to_key(ch);
                        if t.total <= t.time && t.text.len < 4096 { t.text.push(ch); }
                        t.step(kid,sh,min(72,max(44,dur*3/4)),dur);
                    }
                    last = end;
                    part += 1;
                }
                if t.total <= t.time {
                    t.text.resize(start);
                    append_text(t.text,prompt[off..last]);
                }
                t.step("space",false,72,105);
                i += part;
                off = last;
                continue;
            }
            if i == typo {
                let n = t.text.len;
                if t.total <= t.time && n < 4096 { t.text.push('o'); }
                t.step("o",false,82,190);
                if t.total <= t.time { t.text.resize(n); }
                t.step("backspace",false,82,140);
            }
            let kid,sh = map_char(cp);
            let dur = (i*37+p*19)%54+68+(if cp == 32 || cp == 45 {42} else {0});
            if t.total <= t.time { append_text(t.text,prompt[off..next]); }
            t.step(kid,sh,min(84,max(48,dur*3/4)),dur);
            i += 1;
            off = next;
        }
        t.total += 560;
        t.step("enter",false,95,220);
        if t.total <= t.time { t.text.resize(0); }
        t.step("",false,0,640);
    }
    t.total = max(t.total,1000);
}
fn timeline(st: const GlowKeyboard&, zh: bool, time: i64) -> Timeline {
    var t = Timeline {time:time};
    t.walk(st,zh);
    if time >= t.total {
        t = Timeline {time:time%t.total};
        t.walk(st,zh);
    }
    t
}

// Rasterize the original 96-unit radial orb and its elliptical highlight at 64 px.
fn orb_el(ui: kui_ui::Ui&, side: f32) -> kui_ui::El {
    var pixels: u8[>..] = [];
    for y in 0..64 {
        let v = ((y as f32)+0.5)*1.5;
        for x in 0..64 {
            let u = ((x as f32)+0.5)*1.5-48.0;
            let dy = v-48.0;
            let gy = v-(2.0+92.0*0.14);
            let t = unit(sqrt(u*u+gy*gy)/(92.0*0.86));
            let a = unit(t/0.28);
            let b = unit((t-0.28)/0.72);
            let g = 179.0-60.0*a-77.0*b;
            let blue = 107.0*(1.0-a)+145.0*b;
            let ey = 2.0*(v-24.0);
            let spec = 0.34*unit((28.75-sqrt(u*u+ey*ey))/1.5);
            pixels.push(255);
            pixels.push((g+(255.0-g)*spec+0.5) as u8);
            pixels.push((blue+(255.0-blue)*spec+0.5) as u8);
            pixels.push((255.0*unit((46.75-sqrt(u*u+dy*dy))/1.5)+0.5) as u8);
        }
    }
    kui_ui::raster_el(ui,side,side,64,64,pixels)
}

fn render(st: GlowKeyboard&, ui: kui_ui::Ui&, available_width: f32 = 0.0) -> kui_ui::El {
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(st.id_str);
    let comp_eid = kui_ui::eid_child(base,"composer");
    st.ensure_init(now,ui.chinese);
    st.events.resize(0);
    let palette = kui::pro_palette();
    let stage_w = max(340.0,if available_width > 0.0 {available_width} else {ui.viewport_w});
    if st.loading {
        let alpha: f32 = if reduced {0.55} else {0.42+0.26*abs(sin(((now-st.demo_epoch) as f32)/1.4*TAU))};
        if !reduced { ui.request_animation_frame(); }
        let shimmer = palette.chip_hover.opacity(alpha);
        let height: f32 = if st.height > 0.0 {st.height} else {420.0};
        return kui_ui::div(ui).w(stage_w).h(height).rounded(8.0).bg(palette.card).border_1().border_color(palette.line)
            .flex_col().items_center().justify_center().gap(22.0)
            .child(kui::pro_skeleton_bar(ui,min(stage_w,320.0),46.0).rounded_full().bg(shimmer))
            .child(kui::pro_skeleton_bar(ui,min(stage_w,480.0),196.0).rounded(8.0).bg(shimmer));
    }
    if st.empty {
        return kui::pro_empty_state(ui,kui::ProIcon.Terminal,kui::tr(ui,"No prompts configured","暂无提示词序列"),
            kui::tr(ui,"Provide prompts or type directly to light up the glass keyboard.","添加演示提示词或直接输入即可点亮磨砂玻璃键盘。"));
    }
    st.prune(now);
    if reduced { st.pulses.resize(0); }
    st.input(ui,base,comp_eid,now);
    if st.idle_at >= 0.0 && now >= st.idle_at {
        st.idle_at = -1.0;
        if !st.paused && st.manual_mode {
            st.restart(now);
            st.glow_x.duration(1100.0,0.45,reduced);
            st.glow_y.duration(757.0,0.45,reduced);
            st.glow_energy.duration(0.58,0.45,reduced);
        }
    }
    let animate = !reduced && !st.paused;
    let elapsed = max(0.0,now-st.demo_epoch);
    let elapsed_ms = (elapsed*1000.0+0.000001) as i64;
    let hovered_key = st.hover_idx;
    var demo_text: u8[..4096] = [];
    var demo_key: const u8[:] = "";
    var demo_shift = false;
    if !st.manual_mode && animate {
        let event = st.timeline(ui.chinese,elapsed_ms);
        demo_text.append(event.text[..]);
        if event.time-event.at < event.hold_ms {
            demo_key = event.key;
            demo_shift = event.shift;
        }
        if st.last_demo_step != event.at {
            st.last_demo_step = event.at;
            if event.key.len > 0 { st.light_key(st.find_key_idx(event.key),now,false,true); }
            if event.key == "enter" { st.submit(demo_text[..],now,false); }
        }
    }
    if animate || st.pulses.len > 0 || (st.idle_at > now && !st.paused) { ui.request_animation_frame(); }
    // Update per-key press/hover springs & 2D backlight spring
    var any_down = false;
    for ki in 0..st.keys.len {
        let ks = st.keys[ki];
        let kid_u64 = kui_ui::eid_index(base, 100 + ki);
        let tap_active = now < st.key_anims[ki].until;
        if tap_active { ui.request_animation_frame(); }
        let mouse_down = ui.is_pressed(kid_u64);
        let auto_down = (demo_key.len > 0 && ks.id_str == demo_key) || (demo_shift && ks.id_str == "shift-l");
        let sticky_down = st.sticky_shift && ks.id_str == "shift-l";
        let is_down = tap_active || st.key_anims[ki].held || mouse_down || auto_down || sticky_down;
        if is_down { any_down = true; }
        st.key_anims[ki].press.set(if is_down { 1.0 } else { 0.0 }, reduced);
        st.key_anims[ki].hover.set(if hovered_key == ki { 1.0 } else { 0.0 }, reduced);
    }

    if !any_down {
        if hovered_key >= 0 {
            let hk = st.keys[hovered_key];
            st.glow_x.duration(312.5 + hk.x + hk.w * 0.5, 0.34, reduced);
            st.glow_y.duration(440.0 + hk.y + hk.h * 0.5, 0.34, reduced);
            st.glow_energy.duration(0.76, 0.30, reduced);
        } else {
            st.glow_energy.duration(0.54, 0.48, reduced);
        }
    }

    let cur_glow_ux = max(320.0, min(1880.0, slide_get(st.glow_x, ui)));
    let cur_glow_uy = max(455.0, min(1060.0, slide_get(st.glow_y, ui)));
    let cur_glow_e = max(0.0, min(1.2, slide_get(st.glow_energy, ui)));
    let comp_hov = max(0.0, min(1.0, slide_get(st.composer_hover, ui)));
    let comp_down = max(0.0, min(1.0, slide_get(st.composer_press, ui)));

    let sub_age = (now - st.submit_at) as f32;
    let submit_pulse: f32 = if sub_age >= 0.0 && sub_age < 0.52 && !reduced {
        let u_s = 1.0 - sub_age / 0.52;
        u_s * u_s
    } else {
        0.0
    };

    let u = stage_w/2200.0;
    let stage_h = if st.height > 0.0 {st.height} else {max(190.0,round(1200.0*u))};
    let t = (elapsed-floor(elapsed/600.0)*600.0) as f32;
    let stage_bg = if st.custom_bg {st.background} else if dark {kui_ui::rgb(0x111113)} else {kui_ui::rgb(0xfafafa)};
    let phase = if animate {t/6.0-floor(t/6.0)} else if st.pulses.len == 0 {-1.0} else {0.0};
    var pixels: u8[>..] = [];
    rasterize_floor(st,dark,stage_bg,phase,now,pixels);
    let floor_el = kui_ui::raster_el(ui,stage_w,stage_h,160,92,pixels).absolute().inset_0();

    // Floating AI Chat Input Capsule (`left=577u, top=224u, w=1046u, h=153u`)
    let comp_x = 577.0 * u;
    let comp_y = 224.0 * u;
    let comp_w = 1046.0 * u;
    let comp_h = max(34.0, 153.0 * u);
    let comp_r = comp_h * 0.5;
    let orb_side = max(20.0, 95.6 * u) * (1.0 + 0.06 * submit_pulse);

    let placeholder_str = if st.placeholder.len > 0 {st.placeholder} else {kui::tr(ui, "Ask AI anything...", "向 AI 提问任何事...")};
    let has_text = if st.manual_mode { st.manual_text.len > 0 } else { demo_text.len > 0 };
    let caret_on = reduced || (elapsed_ms/530%2) == 0;

    let input_bg = if dark {
        kgpui::hsla(240.0 / 360.0, 0.06, 0.10 + 0.02 * comp_hov, 0.88 + 0.05 * comp_hov)
    } else {
        kgpui::hsla(0.0, 0.0, 1.0, 0.91 + 0.06 * comp_hov)
    };
    let input_bdr = if submit_pulse > 0.05 {
        kui::pro_mix_color(
            if dark { kgpui::white().with_alpha(0.18) } else { kgpui::white() },
            kgpui::hsla(18.0 / 360.0, 1.0, 0.60, 0.85),
            submit_pulse,
        )
    } else if st.manual_mode && ui.is_focused(base) {
        kgpui::hsla(24.0/360.0,0.95,0.60,if dark {0.52} else {0.68})
    } else if dark { kgpui::white().with_alpha(0.14+0.08*comp_hov) } else { kgpui::white() };
    let prompt_fg = if dark { kui_ui::rgb(0xe4e4e7) } else { kui_ui::rgb(0x676767) };
    let placeholder_fg = if dark { kui_ui::rgb(0x737378) } else { kui_ui::rgb(0xafafaf) };
    let caret_c = if st.manual_mode && ui.is_focused(base) {
        kgpui::hsla(18.0 / 360.0, 0.95, 0.56, 0.82)
    } else if dark {
        kgpui::white().with_alpha(0.34)
    } else {
        kgpui::black().with_alpha(0.28)
    };

    // Orb and prompt share the same press translation.
    let orb = orb_el(ui,orb_side);

    let caret_el = kui_ui::div(ui)
        .w(max(1.5, 2.8 * u))
        .h(max(14.0, min(26.0, 56.0 * u)))
        .rounded_full()
        .bg(caret_c)
        .flex_none();

    var prompt_row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(if has_text {2.0} else {4.0}).overflow_hidden();
    if !has_text && caret_on {
        prompt_row = prompt_row.child(caret_el);
    }
    let prompt_fs = max(12.0, min(24.0, 46.0 * u));
    if st.manual_mode && st.manual_text.len > 0 {
        prompt_row = prompt_row.child(
            kui_ui::text_el(ui, st.manual_text[..])
                .text_size(prompt_fs).line_height(max(16.0,min(30.0,58.0*u)))
                .text_color(prompt_fg)
                .whitespace_nowrap()
                .flex_none()
        );
    } else if !st.manual_mode && demo_text.len > 0 {
        prompt_row = prompt_row.child(
            kui_ui::text_el(ui, demo_text[..])
                .text_size(prompt_fs).line_height(max(16.0,min(30.0,58.0*u)))
                .text_color(prompt_fg)
                .whitespace_nowrap()
                .flex_none()
        );
    } else {
        prompt_row = prompt_row.child(
            kui_ui::text_el(ui, placeholder_str)
                .text_size(prompt_fs).line_height(max(16.0,min(30.0,58.0*u)))
                .text_color(placeholder_fg)
                .whitespace_nowrap()
                .flex_none()
        );
    }
    if has_text && caret_on {
        prompt_row = prompt_row.child(
            kui_ui::div(ui)
                .w(max(1.5, 2.8 * u))
                .h(max(14.0, min(26.0, 56.0 * u)))
                .rounded_full()
                .bg(caret_c)
                .flex_none()
        );
    }

    let breathe_t: f32 = (if !animate { 0.82 } else { 0.78 + 0.22 * sin(t * (TAU / 4.0)) }) + 0.45 * submit_pulse;
    let halo_shift_x = max(-1.0, min(1.0, (cur_glow_ux - 1100.0) / 550.0)) * 22.0 * u;
    let comp_inset = comp_down * 1.8 * u;

    var composer_halo = kui_ui::div(ui).absolute().inset_0();
    for p in st.pulses {
        let age = (now-p.born) as f32;
        if age >= 0.44 { continue; }
        let decay = 1.0-age/0.44;
        let x = min(comp_x+comp_w-320.0*u,max(comp_x,(p.u_x-160.0)*u));
        composer_halo = composer_halo.child(kui_ui::div(ui).absolute().left(x).top(comp_y).w(320.0*u).h(comp_h).rounded_full()
            .shadow(kui_ui::box_shadow(kgpui::hsla(346.0/360.0,1.0,0.56,decay*decay*(if dark {0.52} else {0.68})),
                kui_ui::point(0.0,0.0),26.0*u,0.0)));
    }
    for side in 0..2 {
        let shift: f32 = if side == 0 {-18.0} else {18.0};
        let hue: f32 = if side == 0 {28.0} else {340.0};
        composer_halo = composer_halo.child(kui_ui::div(ui).absolute().left(comp_x).top(comp_y).w(comp_w).h(comp_h).rounded_full()
            .shadow(kui_ui::box_shadow(kgpui::hsla(hue/360.0,1.0,0.50,0.32*breathe_t),
                kui_ui::point(shift*u+halo_shift_x,2.0*u),(32.0+14.0*submit_pulse)*u,0.0)));
    }
    let composer_pill = kui_ui::div(ui)
        .id_u64(comp_eid)
        .role(kgpui::Role.Button)
        .aria_label(placeholder_str)
        .absolute()
        .left(comp_x + comp_inset)
        .top(comp_y + comp_inset * 0.8)
        .w(max(40.0, comp_w - 2.0 * comp_inset))
        .h(max(28.0, comp_h - 1.6 * comp_inset))
        .rounded(comp_r)
        .px_pad(max(8.0, 27.0 * u))
        .bg(input_bg)
        .border_1()
        .border_color(input_bdr)
        .shadow(kui_ui::box_shadow(
            kgpui::hsla(8.0/360.0,1.0,0.58,0.26*breathe_t),
            kui_ui::point(halo_shift_x * 0.5, 4.0 * u),
            (16.0 + 12.0 * submit_pulse) * u,
            0.0,
        ))
        .cursor_text()
        .flex_row()
        .items_center()
        .gap(max(8.0, 20.0 * u))
        .child(orb)
        .child(prompt_row);

    // Frosted Glass Mechanical Keyboard (`left=312.5u, top=440u, w=1575u, h=634u`)
    let board_x = 312.5 * u;
    let board_y = 440.0 * u;
    let board_w = 1575.0 * u;
    let board_h = 634.0 * u;
    let board_r = max(12.0, 52.0 * u);

    let board_bg = if dark { kgpui::hsla(240.0 / 360.0, 0.07, 0.06, 0.54) } else { kgpui::white().with_alpha(0.22) };
    let board_bdr = if dark { kgpui::white().with_alpha(0.09) } else { kgpui::white().with_alpha(0.58) };

    let key_rest_bg = if dark { kgpui::hsla(240.0 / 360.0, 0.05, 0.13, 0.86) } else { kgpui::white().with_alpha(0.74) };
    let key_hover_bg = if dark { kgpui::hsla(240.0 / 360.0, 0.06, 0.19, 0.92) } else { kgpui::white().with_alpha(0.88) };
    let key_down_bg = if dark { kgpui::hsla(240.0/360.0,0.06,0.26,0.98) } else { kgpui::hsla(240.0/360.0,0.10,0.84,0.98) };
    let key_rest_fg = if dark { kgpui::hsla(240.0 / 360.0, 0.20, 0.94, 0.60) } else { kgpui::hsla(240.0 / 360.0, 0.20, 0.10, 0.52) };
    let key_down_fg = if dark { kgpui::white().with_alpha(0.96) } else { kgpui::hsla(240.0/360.0,0.20,0.10,0.92) };
    let key_bdr = if dark { kgpui::white().with_alpha(0.08) } else { kgpui::white().with_alpha(0.65) };

    // 2D spring-driven warm ambient backlight beneath keycaps
    let glow_local_x = (cur_glow_ux - 312.5) * u;
    let glow_local_y = (cur_glow_uy - 440.0) * u;
    let glow_outer_r = max(48.0, 260.0 * u);
    let glow_alpha_scale = if reduced { 0.35 } else { cur_glow_e };

    var backlight = kui_ui::div(ui).absolute().inset_0().rounded(board_r).overflow_hidden();
    for layer in 0..3 {
        let radius = if layer == 2 {max(24.0,128.0*u)} else {glow_outer_r};
        var spot = kui_ui::div(ui).absolute().left(glow_local_x-radius).top(glow_local_y-radius*0.72)
            .w(radius*2.0).h(radius*1.44).rounded_full();
        if layer == 2 {
            spot = spot.bg(kgpui::hsla(28.0/360.0,1.0,0.62,(if dark {0.16} else {0.14})*glow_alpha_scale));
        } else {
            let color = if layer == 0 {
                kgpui::hsla(24.0/360.0,1.0,0.56,(if dark {0.36} else {0.30})*glow_alpha_scale)
            } else {kgpui::hsla(342.0/360.0,1.0,0.58,(if dark {0.28} else {0.24})*glow_alpha_scale)};
            let blur = if layer == 0 {max(18.0,76.0*u)} else {max(26.0,112.0*u)};
            spot = spot.shadow(kui_ui::box_shadow(color,kui_ui::point(0.0,0.0),blur,0.0));
        }
        backlight = backlight.child(spot);
    }

    var board_el = kui_ui::div(ui)
        .absolute()
        .left(board_x)
        .top(board_y)
        .w(board_w)
        .h(board_h)
        .rounded(board_r)
        .bg(board_bg)
        .border_1()
        .border_color(board_bdr)
        .shadow(kui_ui::box_shadow(
            kgpui::black().with_alpha(if dark { 0.45 } else { 0.06 }),
            kui_ui::point(0.0, 18.0 * u),
            36.0 * u,
            0.0,
        ))
        .child(backlight);

    for ki in 0..st.keys.len {
        let k = st.keys[ki];
        let kid_u64 = kui_ui::eid_index(base, 100 + ki);
        let hov_t = max(0.0, min(1.0, slide_get(st.key_anims[ki].hover, ui)));
        let down_t = max(0.0, min(1.0, slide_get(st.key_anims[ki].press, ui)));

        let press_shift_y: f32 = if reduced { 0.0 } else { 3.6 * u * down_t - 0.8 * u * hov_t * (1.0 - down_t) };
        let scale_inset: f32 = if reduced { 0.0 } else { 2.8 * u * down_t };

        var kr: f32 = 20.0 * u;
        match k.style {
            FKey => { kr = 14.0 * u; },
            TouchId => { kr = 14.0 * u; },
            HalfArrow => { kr = 11.0 * u; },
            _ => {},
        }
        if kr < 3.0 { kr = 3.0; }

        var fs: f32 = 40.0 * u;
        match k.style {
            Alpha => { fs = 40.0 * u; },
            Mod => { fs = 33.0 * u; },
            ModSmall => { fs = 26.0 * u; },
            Arrow => { fs = 26.0 * u; },
            FKey => { fs = 21.0 * u; },
            HalfArrow => { fs = 21.0 * u; },
            TouchId => { fs = 21.0 * u; },
        }
        if fs < 7.0 { fs = 7.0; }

        // Proximity illumination from 2D backlight spring
        let key_ux = 312.5 + k.x + k.w * 0.5;
        let key_uy = 440.0 + k.y + k.h * 0.5;
        let dx_g = (key_ux - cur_glow_ux) / 230.0;
        let dy_g = (key_uy - cur_glow_uy) / 170.0;
        let proximity = min(0.42, exp(-(dx_g * dx_g + dy_g * dy_g)) * cur_glow_e * 0.42);

        let base_face = kui::pro_mix_color(key_rest_bg, key_hover_bg, hov_t);
        let face_bg = kui::pro_mix_color(base_face, key_down_bg, down_t);
        let warm_rim = kgpui::hsla(18.0 / 360.0, 0.95, 0.62, 0.76);
        let bdr_col = kui::pro_mix_color(
            kui::pro_mix_color(key_bdr, warm_rim.opacity(0.45), hov_t * 0.6 + proximity),
            warm_rim,
            down_t,
        );
        let fg_col = kui::pro_mix_color(
            kui::pro_mix_color(key_rest_fg, key_down_fg, hov_t * 0.55),
            key_down_fg,
            down_t,
        );

        var key_div = kui_ui::div(ui)
            .id_u64(kid_u64)
            .role(kgpui::Role.Button)
            .aria_label(if k.legend.len > 0 { k.legend } else { k.id_str })
            .absolute()
            .left(k.x * u + scale_inset * 0.5)
            .top(k.y * u + press_shift_y + scale_inset * 0.5)
            .w(max(6.0, k.w * u - scale_inset))
            .h(max(6.0, k.h * u - scale_inset))
            .rounded(kr)
            .bg(face_bg)
            .border_1()
            .border_color(bdr_col)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center();

        if down_t > 0.08 || hov_t > 0.15 {
            let sh_a = min(0.52, (if dark { 0.42 } else { 0.34 }) * down_t + (if dark { 0.16 } else { 0.12 }) * hov_t * (1.0 - down_t));
            key_div = key_div.shadow(kui_ui::box_shadow(
                kgpui::hsla(18.0/360.0,0.96,0.58,sh_a),
                kui_ui::point(0.0, 2.0 * u),
                max(6.0, 18.0 * u),
                0.0,
            ));
        }

        // Caps Lock LED indicator dot (glows emerald when caps_lock is active!)
        if k.id_str == "capslock" {
            let led_c = if st.caps_lock {
                kui_ui::rgb(0x4ade80).with_alpha(0.95)
            } else { kui_ui::rgb(0x737378).with_alpha(0.25) };
            key_div = key_div.child(
                kui_ui::div(ui)
                    .size(max(3.0, 9.0 * u))
                    .rounded_full()
                    .bg(led_c)
                    .absolute()
                    .left(max(3.0, 14.0 * u))
                    .top(max(3.0, 12.0 * u))
            );
        }

        if k.icon_kind == 1 {
            key_div = key_div.child(kui_ui::div(ui).size(max(6.0,28.0*u)).rounded_full().border_1().border_color(fg_col.opacity(0.5)));
        } else if k.icon_kind > 0 {
            key_div = key_div.child(key_svg_icon(ui,k.icon_kind,max(8.0,fs*1.05),fg_col));
        } else if k.legend.len > 0 {
            key_div = key_div.child(kui_ui::text_el(ui, k.legend).text_size(fs).line_height(fs).text_color(fg_col).whitespace_nowrap());
        }

        board_el = board_el.child(key_div);
    }

    let a11y = if st.label.len > 0 {st.label} else {kui::tr(ui,
        "AI chat input above a glass keyboard and a moving color gradient",
        "悬浮在磨砂玻璃机械键盘与动态流光底幕上方的 AI 对话输入框")};
    kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).aria_label(a11y)
        .tab_index(0).focus_ring(palette.focus)
        .w(stage_w).h(stage_h).flex_none().rounded(8.0).overflow_hidden().relative().bg(stage_bg)
        .child(floor_el).child(composer_halo).child(composer_pill).child(board_el)
}

var previews: GlowKeyboard[24] = [GlowKeyboard {};24];
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if ui.begin_demo("glow-keyboard:preview") { st = new(); }
    st.render(ui)
}
