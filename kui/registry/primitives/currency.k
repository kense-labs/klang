// Compact currency formatting for monetary readouts.
// Exact 1:1 port of KUI registry/src/primitives/currency.rs.

namespace kui;

import std;
import math;

fn currency_digits(code: const u8[:]) -> i64 {
    if code == "BIF" || code == "CLP" || code == "DJF" || code == "GNF" ||
       code == "ISK" || code == "JPY" || code == "KMF" || code == "KRW" ||
       code == "PYG" || code == "RWF" || code == "UGX" || code == "UYI" ||
       code == "VND" || code == "VUV" || code == "XAF" || code == "XOF" || code == "XPF" {
        return 0;
    }
    if code == "BHD" || code == "IQD" || code == "JOD" || code == "KWD" ||
       code == "LYD" || code == "OMR" || code == "TND" {
        return 3;
    }
    if code == "CLF" || code == "UYW" { return 4; }
    2
}

fn currency_symbol(code: const u8[:], locale: const u8[:]) -> const u8[:] {
    if code == "USD" {
        if locale == "en-US" { return "$"; }
        return "US$";
    }
    if code == "EUR" { return "€"; }
    if code == "GBP" { return "£"; }
    if code == "JPY" { return "¥"; }
    if code == "CNY" { return "CN¥"; }
    if code == "CAD" {
        if locale == "en-CA" { return "$"; }
        return "CA$";
    }
    if code == "AUD" {
        if locale == "en-AU" { return "$"; }
        return "A$";
    }
    code
}

fn format_money(value: f64, currency: const u8[:], locale: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    if !is_finite(value) {
        out.append("—");
        return out;
    }
    let digits = currency_digits(currency);
    let sym = currency_symbol(currency, locale);

    let is_fr = starts_with(locale, "fr");
    let is_eu = starts_with(locale, "de") || starts_with(locale, "es") ||
                starts_with(locale, "it") || starts_with(locale, "pt");
    let suffix = is_fr || is_eu;
    let dec: u8 = if suffix { ',' } else { '.' };

    let neg = value < 0.0;
    let a = abs(value);
    var scale: f64 = 1.0;
    for _ in 0..digits { scale *= 10.0; }
    let rounded = round(a * scale) as i64;
    let iscale = scale as i64;
    let whole_val = if digits > 0 { rounded / iscale } else { rounded };
    let frac_val = if digits > 0 { rounded % iscale } else { 0 };

    let whole_str = str(whole_val);
    var grouped: u8[>..] = [];
    for i in 0..whole_str.len {
        if i > 0 && ((whole_str.len - i) % 3) == 0 {
            if is_fr { grouped.append("\xE2\x80\xAF"); }
            else if is_eu { grouped.push('.'); }
            else { grouped.push(','); }
        }
        grouped.push(whole_str[i]);
    }
    if digits > 0 {
        grouped.push(dec);
        let fstr = str(frac_val);
        for _ in fstr.len..digits { grouped.push('0'); }
        grouped.append(fstr);
    }

    if neg { out.push('-'); }
    if suffix {
        out.append(grouped);
        out.append("\xC2\xA0");
        out.append(sym);
    } else if sym.len == 3 && sym[0] >= 'A' && sym[0] <= 'Z' && sym[1] >= 'A' && sym[1] <= 'Z' && sym[2] >= 'A' && sym[2] <= 'Z' {
        out.append(sym);
        out.append("\xC2\xA0");
        out.append(grouped);
    } else {
        out.append(sym);
        out.append(grouped);
    }
    return out;
}
