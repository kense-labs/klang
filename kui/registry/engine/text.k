// KUI GPU UI Engine — Text measurement, line wrapping, truncation, and UTF-8 decoding.
// Works identically in headless CPU mode, native GPU mode, and WebAssembly mode.
// Uses accurate proportional Inter/Latin advance tables + monospace FiraCode + full-width CJK.

namespace kui_ui;

import std;
import kgpui;
import .style;

// Decode next UTF-8 codepoint starting at `pos`. Returns (codepoint, next_pos).
fn utf8_next(s: const u8[:], pos: i64) -> u32, i64 {
    if pos >= s.len { return 0, pos; }
    let b0 = s[pos] as u32;
    if b0 < 0x80 { return b0, pos + 1; }
    if (b0 & 0xE0) == 0xC0 && pos + 1 < s.len {
        let b1 = s[pos + 1] as u32;
        return ((b0 & 0x1F) << 6) | (b1 & 0x3F), pos + 2;
    }
    if (b0 & 0xF0) == 0xE0 && pos + 2 < s.len {
        let b1 = s[pos + 1] as u32;
        let b2 = s[pos + 2] as u32;
        return ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F), pos + 3;
    }
    if (b0 & 0xF8) == 0xF0 && pos + 3 < s.len {
        let b1 = s[pos + 1] as u32;
        let b2 = s[pos + 2] as u32;
        let b3 = s[pos + 3] as u32;
        return ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F), pos + 4;
    }
    return 0xFFFD, pos + 1;
}

fn is_wide_codepoint(cp: u32) -> bool {
    (cp >= 0x2E80 && cp <= 0x9FFF) ||
    (cp >= 0xAC00 && cp <= 0xD7AF) ||
    (cp >= 0xF900 && cp <= 0xFAFF) ||
    (cp >= 0xFE30 && cp <= 0xFE6F) ||
    (cp >= 0xFF00 && cp <= 0xFF60) ||
    (cp >= 0x1F300 && cp <= 0x1FAFF) ||
    cp == 0x2014 || cp == 0x2018 || cp == 0x2019 || cp == 0x201C || cp == 0x201D
}

// Horizontal advances from the bundled KUI Preview Latin (Inter) fonts,
// U+0020 through U+007E in hmtx units. Keep the four faces separate.
let latin_regular: i32[95] = [
    576, 589, 954, 1297, 1314, 2011, 1319, 614, 747, 747, 1026, 1355,
    590, 942, 590, 738, 1292, 833, 1249, 1265, 1323, 1215, 1270, 1159,
    1267, 1270, 590, 618, 1355, 1355, 1355, 1047, 1978, 1413, 1340, 1496,
    1478, 1231, 1209, 1528, 1522, 550, 1169, 1376, 1158, 1850, 1543, 1566,
    1308, 1566, 1318, 1314, 1322, 1524, 1413, 2018, 1397, 1390, 1288, 747,
    738, 747, 965, 934, 661, 1150, 1254, 1170, 1254, 1194, 758, 1256,
    1211, 496, 496, 1124, 496, 1794, 1210, 1228, 1254, 1254, 771, 1081,
    670, 1211, 1151, 1676, 1118, 1151, 1131, 873, 681, 873, 1355,
];
let latin_medium: i32[95] = [
    546, 623, 1012, 1308, 1323, 2034, 1338, 641, 755, 755, 1066, 1367,
    621, 947, 621, 757, 1322, 850, 1262, 1284, 1344, 1235, 1290, 1170,
    1289, 1290, 621, 646, 1367, 1367, 1367, 1080, 2012, 1452, 1345, 1502,
    1478, 1235, 1207, 1531, 1525, 558, 1178, 1408, 1158, 1869, 1549, 1570,
    1314, 1574, 1327, 1323, 1337, 1516, 1452, 2054, 1435, 1426, 1312, 755,
    757, 755, 976, 948, 690, 1163, 1266, 1182, 1266, 1203, 777, 1269,
    1232, 516, 516, 1145, 516, 1819, 1232, 1237, 1266, 1266, 792, 1103,
    697, 1232, 1177, 1698, 1141, 1178, 1145, 902, 708, 902, 1367,
];
let latin_semibold: i32[95] = [
    516, 658, 1071, 1318, 1332, 2057, 1357, 667, 764, 764, 1105, 1378,
    653, 953, 653, 776, 1351, 866, 1276, 1303, 1364, 1254, 1310, 1180,
    1311, 1310, 653, 674, 1378, 1378, 1378, 1113, 2046, 1490, 1350, 1509,
    1479, 1240, 1204, 1534, 1527, 567, 1187, 1440, 1158, 1889, 1555, 1574,
    1321, 1583, 1336, 1332, 1352, 1507, 1490, 2089, 1474, 1461, 1336, 764,
    776, 764, 986, 961, 719, 1176, 1278, 1193, 1278, 1211, 796, 1281,
    1254, 536, 536, 1166, 536, 1844, 1253, 1247, 1278, 1278, 813, 1125,
    723, 1254, 1202, 1719, 1165, 1205, 1159, 931, 735, 931, 1378,
];
let latin_bold: i32[95] = [
    485, 692, 1129, 1329, 1341, 2080, 1376, 694, 772, 772, 1145, 1390,
    684, 958, 684, 795, 1381, 883, 1289, 1322, 1385, 1274, 1330, 1191,
    1333, 1330, 684, 702, 1390, 1390, 1390, 1146, 2081, 1529, 1355, 1515,
    1479, 1244, 1202, 1537, 1530, 575, 1197, 1473, 1158, 1908, 1561, 1578,
    1327, 1591, 1345, 1341, 1367, 1499, 1529, 2125, 1512, 1497, 1360, 772,
    795, 772, 997, 975, 748, 1189, 1291, 1205, 1291, 1220, 815, 1294,
    1275, 555, 555, 1188, 555, 1869, 1275, 1256, 1291, 1291, 834, 1147,
    750, 1275, 1228, 1741, 1188, 1233, 1173, 960, 761, 960, 1390,
];

fn char_advance_ratio(cp: u32, family: FontFamily, weight: FontWeight) -> f32 {
    if cp == 0x200D || cp == 0xFE0F || (cp >= 0x0300 && cp <= 0x036F) { return 0.0; }
    if is_wide_codepoint(cp) { return 1.0; }
    if family == FontFamily.Mono { return 0.6; }
    if cp >= 32 && cp <= 126 {
        let i = cp - 32;
        let advance = match weight {
            Regular => latin_regular[i],
            Medium => latin_medium[i],
            SemiBold => latin_semibold[i],
            Bold => latin_bold[i],
        };
        return advance / 2048.0;
    }
    if cp == 0x00B7 { return 0.28; }
    if cp == 0x2026 || cp == 0x2013 { return 0.92; }
    if cp >= 0x2190 && cp <= 0x27BF { return 1.0; }
    0.63
}

fn measure_text_width(
    text: const u8[:],
    size: f32,
    family: FontFamily = FontFamily.Sans,
    weight: FontWeight = FontWeight.Regular,
) -> f32 {
    var total: f32 = 0.0;
    var best: f32 = 0.0;
    var i: i64 = 0;
    while i < text.len {
        let cp, nxt = utf8_next(text, i);
        i = nxt;
        if cp == '\n' {
            if total > best { best = total; }
            total = 0.0;
            continue;
        }
        total += char_advance_ratio(cp, family, weight) * size;
    }
    if total > best { best = total; }
    best
}

struct TextBounds {
    width: f32,
    height: f32,
    lines: i32,
}

fn measure_text_wrapped(
    text: const u8[:],
    max_width: f32,
    size: f32,
    line_height: f32,
    family: FontFamily,
    weight: FontWeight,
    nowrap: bool,
) -> TextBounds {
    let lh = if line_height > 0.0 { line_height } else { size * 1.4 };
    if text.len == 0 { return TextBounds { width: 0.0, height: lh, lines: 1 }; }
    if nowrap || max_width <= 0.0 || max_width >= 900000.0 {
        var line_count: i32 = 1;
        for b in text { if b == '\n' { line_count += 1; } }
        let w = measure_text_width(text, size, family, weight);
        return TextBounds { width: w, height: line_count * lh, lines: line_count };
    }
    var lines: i32 = 1;
    var cur_w: f32 = 0.0;
    var max_w: f32 = 0.0;
    var i: i64 = 0;
    while i < text.len {
        let cp, nxt = utf8_next(text, i);
        i = nxt;
        if cp == '\n' {
            if cur_w > max_w { max_w = cur_w; }
            cur_w = 0.0;
            lines += 1;
            continue;
        }
        let cw = char_advance_ratio(cp, family, weight) * size;
        if cur_w > 0.0 && cur_w + cw > max_width {
            if cur_w > max_w { max_w = cur_w; }
            cur_w = cw;
            lines += 1;
        } else {
            cur_w += cw;
        }
    }
    if cur_w > max_w { max_w = cur_w; }
    TextBounds { width: max_w, height: lines * lh, lines: lines }
}
