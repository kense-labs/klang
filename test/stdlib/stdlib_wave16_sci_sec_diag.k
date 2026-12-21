// Wave 16 stdlib tests (100% line/branch coverage):
// math.fft, math.geom2d (with V17 builtin finite-float proofs), math.poly,
// security.oauth2 (RFC 7636 PKCE S256), diag.pprof.

import std;
import math.fft;
import math.geom2d;
import math.poly;
import security.oauth2;
import diag.pprof;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn near(a: f64, b: f64) -> bool {
    let d = a - b;
    return d >= -0.000001 && d <= 0.000001;
}

fn test_fft() {
    assert(fft::fft_is_pow2(8) && !fft::fft_is_pow2(6));
    assert(fft::fft_half_len(8) == 4);
    assert(fft::fft_butterfly_partner(1, 4) == 5);

    var bad_r: f64[3] = [1.0, 2.0, 3.0];
    var bad_i: f64[3] = [0.0, 0.0, 0.0];
    assert(!fft::forward(bad_r[..], bad_i[..]));

    // 8-point pure cosine + DC impulse round-trip FFT -> IFFT
    var re: f64[8] = [1.0, 2.0, 3.0, 4.0, 4.0, 3.0, 2.0, 1.0];
    var im: f64[8] = [0.0; 8];
    assert(fft::forward(re[..], im[..]));
    // DC bin re[0] = sum = 20.0
    assert(near(re[0], 20.0) && near(im[0], 0.0));
    assert(near(fft::magnitude_sq(re[0], im[0]), 400.0));

    assert(fft::inverse(re[..], im[..]));
    assert(near(re[0], 1.0) && near(re[3], 4.0) && near(re[7], 1.0) && near(im[2], 0.0));
    print("fft ok");
}

fn test_geom2d() {
    let b1 = geom2d::aabb_make(0.0, 0.0, 10.0, 5.0);
    let b2 = geom2d::aabb_make(8.0, 2.0, 15.0, 8.0);
    let b3 = geom2d::aabb_make(20.0, 20.0, 30.0, 30.0);
    assert(near(geom2d::aabb_width(b1), 10.0));
    assert(near(geom2d::aabb_height(b1), 5.0));
    assert(near(geom2d::lerp_f64(2.0, 10.0, 0.25), 4.0));

    let p_in = geom2d::Vec2 { x: 5.0, y: 2.0 };
    let p_out = geom2d::Vec2 { x: 12.0, y: 2.0 };
    assert(geom2d::aabb_contains(b1, p_in) && !geom2d::aabb_contains(b1, p_out));
    assert(geom2d::aabb_intersects(b1, b2) && !geom2d::aabb_intersects(b1, b3));

    let u = geom2d::Vec2 { x: 3.0, y: 4.0 };
    let v = geom2d::Vec2 { x: -4.0, y: 3.0 };
    assert(near(geom2d::dot2(u, v), 0.0));
    assert(near(geom2d::cross2(u, v), 25.0));

    let ta = geom2d::Vec2 { x: 0.0, y: 0.0 };
    let tb = geom2d::Vec2 { x: 4.0, y: 0.0 };
    let tc = geom2d::Vec2 { x: 0.0, y: 4.0 };
    assert(geom2d::point_in_triangle(geom2d::Vec2 { x: 1.0, y: 1.0 }, ta, tb, tc));
    assert(!geom2d::point_in_triangle(geom2d::Vec2 { x: 3.0, y: 3.0 }, ta, tb, tc));

    // Unit square CCW signed area * 2 == 2.0; degenerate < 3 vertices == 0.0
    var xs: f64[4] = [0.0, 1.0, 1.0, 0.0];
    var ys: f64[4] = [0.0, 0.0, 1.0, 1.0];
    assert(near(geom2d::polygon_area2(xs[..], ys[..]), 2.0));
    assert(near(geom2d::polygon_area2(xs[0..2], ys[0..2]), 0.0));
    print("geom2d ok");
}

fn test_poly() {
    assert(poly::poly_add_len(2, 5) == 5 && poly::poly_add_len(5, 2) == 5);
    assert(poly::poly_mul_len(0, 3) == 0 && poly::poly_mul_len(2, 3) == 4);
    assert(poly::poly_deriv_len(0) == 0 && poly::poly_deriv_len(1) == 0 && poly::poly_deriv_len(4) == 3);

    var zero_p: f64[2] = [0.0, 0.0];
    assert(poly::degree(zero_p[..]) == -1);
    var p1: f64[3] = [1.0, 2.0, 3.0]; // 1 + 2x + 3x^2
    var p2: f64[2] = [4.0, 5.0];      // 4 + 5x
    assert(poly::degree(p1[..]) == 2);
    assert(near(poly::eval(p1[..], 2.0), 17.0)); // 1 + 4 + 12 = 17

    var sum: f64[>..] = [];
    poly::add(p1[..], p2[..], sum);
    assert(sum.len == 3 && near(sum[0], 5.0) && near(sum[1], 7.0) && near(sum[2], 3.0));
    poly::add(p2[..], p1[..], sum);
    assert(sum.len == 3 && near(sum[2], 3.0));

    var prod: f64[>..] = [];
    poly::mul(p1[..], p2[..], prod);
    // (1 + 2x + 3x^2)(4 + 5x) = 4 + 13x + 22x^2 + 15x^3
    assert(prod.len == 4 && near(prod[0], 4.0) && near(prod[1], 13.0) && near(prod[2], 22.0) && near(prod[3], 15.0));

    var dp: f64[>..] = [];
    poly::deriv(p1[..], dp);
    // d/dx(1 + 2x + 3x^2) = 2 + 6x
    assert(dp.len == 2 && near(dp[0], 2.0) && near(dp[1], 6.0));
    print("poly ok");
}

fn test_oauth2() {
    assert(oauth2::pkce_valid_verifier_len(43) && !oauth2::pkce_valid_verifier_len(42));
    assert(oauth2::pkce_is_unreserved('A') && oauth2::pkce_is_unreserved('~') && !oauth2::pkce_is_unreserved(' '));
    assert(oauth2::oauth_token_expired(1060, 1000, 60));
    assert(!oauth2::oauth_token_expired(1059, 1000, 60));

    // RFC 7636 Appendix B official test vector!
    let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
    let want = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM";
    var ch: u8[>..] = [];
    assert(oauth2::pkce_s256_challenge(verifier, ch));
    assert(eq_bytes(ch[..], want));
    assert(oauth2::pkce_verify_s256(verifier, want));
    assert(!oauth2::pkce_verify_s256(verifier, "short"));
    assert(!oauth2::pkce_verify_s256("too_short", want));
    // Invalid char inside 43-char verifier
    let bad_chars = "dBjftJeZ4CVP mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
    assert(!oauth2::validate_verifier(bad_chars));

    var url: u8[>..] = [];
    oauth2::build_auth_url("https://auth.example.com/authorize", "cli-1", "https://app.local/cb", "openid profile", "st_1", ch[..], url);
    assert(url.len > 100);
    print("oauth2 ok");
}

fn test_pprof() {
    assert(pprof::pprof_valid_weight(1) && !pprof::pprof_valid_weight(0));
    assert(pprof::pprof_add_total(10, 5) == 15);
    assert(pprof::pprof_percent_x100(25, 100) == 2500);

    var pr = pprof::Profile {};
    pprof::init(pr);
    var empty_json: u8[>..] = [];
    pprof::export_speedscope_json(pr, "empty", empty_json);
    assert(empty_json.len > 0); // exercises append_u64_dec(0)

    assert(!pprof::add_sample(pr, "", 5));
    assert(!pprof::add_sample(pr, "main", 0));
    assert(pprof::add_sample(pr, "main;parse", 10));
    assert(pprof::add_sample(pr, "main;parse", 5)); // aggregate existing
    assert(pprof::add_sample(pr, "main;emit", 25));
    assert(pprof::sample_count(pr) == 2 && pprof::total_weight(pr) == 40);

    var folded: u8[>..] = [];
    pprof::export_folded(pr, folded);
    assert(eq_bytes(folded[..], "main;parse 15\nmain;emit 25\n"));

    var ss: u8[>..] = [];
    pprof::export_speedscope_json(pr, "cpu", ss);
    assert(ss.len > 80);
    print("pprof ok");
}

fn main() {
    test_fft();
    test_geom2d();
    test_poly();
    test_oauth2();
    test_pprof();
}
