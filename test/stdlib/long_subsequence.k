// runtime-debug: compare both directions against every candidate position.
import std;
fn check(text: u8[:], needle: u8[:]) {
    var first = -1;
    var last = -1;
    for i in text.len - needle.len + 1 {
        if text[i..i + needle.len] == needle {
            if first < 0 { first = i; }
            last = i;
        }
    }
    assert(find(text, needle) == first && rfind(text, needle) == last);
}
fn main() {
    var text: u8[401] = ['a'; 401];
    var needle: u8[159] = ['a'; 159];
    for period in 1..10 {
        for i in text.len { text[i] = (i % period) as u8; }
        for n in [63, 64, 65, 96, 159] {
            let sub = needle[..n];
            sub.move_from(text[..n]);
            check(text[..], sub);
            sub[n / 2] = 255;
            check(text[..], sub);
            text[143..143 + n].move_from(sub);
            check(text[..], sub);
            text[143 + n / 2] = ((143 + n / 2) % period) as u8;
        }
    }
    var source: u8[401] = ['a'; 401];
    var pattern: u8[80] = ['a'; 80];
    pattern[40] = 'z';
    source[141] = 'z';
    source[221] = 'z';
    let parts = split(source[..], pattern[..]);
    assert(parts.len == 3);
    assert(parts[0].len == 101 && parts[1].len == 0 && parts[2].len == 140);
    var j = 0;
    each_split(source[..], pattern[..]) {
        assert(it == parts[j]);
        j++;
    };
    assert(j == 3);
    var out: u8[>..] = [];
    format_replaced(out, source[..], pattern[..], "#");
    assert(out.len == 243 && out[101] == '#' && out[102] == '#');
    print("ok");
}
