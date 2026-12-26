// Wave 35: Extended @derive(Eq, Json, SqlRow, Debug, Hash) + fails×refinement SMT — spec §7.18
import std;
import json;
import sql;

enum OrderStatus { Pending, Active, Closed }

@derive(Eq, Json, Debug, Hash)
struct Address {
    @JsonName("zipCode")
    zip_code: i32      = 0,
    city:     u8[..32] = "",
}

@derive(Eq, Json, Debug, Hash)
root struct OrderRecord {
    id:     i64          = 0,
    status: OrderStatus  = .Pending,
    weight: f64          = 0.0,
    scores: i32[3]       = [0, 0, 0],
    tags:   i64[>..]     = [],
    ship:   Address      = Address { .. },
}

@derive(Eq, SqlRow, Debug, Hash)
struct OrderRow {
    @Column("order_id")
    id:     i64         = 0,
    status: OrderStatus = .Pending,
    note:   u8[..32]    = "",
}

type Port = u16 where self >= 1 && self <= 65000;
enum ParseErr { OutOfRange }

fn parse_port(n: i64) -> Port fails { ParseErr } {
    if n < 1 || n > 65000 {
        fail ParseErr.OutOfRange;
    }
    return n as! u16;
}

fn test_derive_ext() {
    var o1 = OrderRecord {
        id:     42,
        status: .Active,
        weight: 3.5,
        scores: [10, 20, 30],
        tags:   [100, 200],
        ship:   Address { zip_code: 94107, city: "SF" },
    };
    var o2 = OrderRecord { .. };

    // JSON roundtrip including nested struct, enum, fixed array, growable array
    var js: u8[>..] = [];
    assert(OrderRecord_to_json(o1, js));
    assert(OrderRecord_from_json(js[..], o2));
    assert(OrderRecord_eq(o1, o2));

    // Hash equality & sensitivity
    let h1 = OrderRecord_hash(o1);
    let h2 = OrderRecord_hash(o2);
    assert(h1 == h2);
    o2.status = .Closed;
    assert(!OrderRecord_eq(o1, o2));
    assert(OrderRecord_hash(o2) != h1);

    // -0.0 and +0.0 hash identically
    var z1 = OrderRecord { weight: 0.0, .. };
    var z2 = OrderRecord { weight: -0.0, .. };
    assert(OrderRecord_eq(z1, z2));
    assert(OrderRecord_hash(z1) == OrderRecord_hash(z2));

    // Debug formatter
    var dbg: u8[>..] = [];
    assert(OrderRecord_fmt(o1, dbg));
    assert(dbg[..] == "OrderRecord { id: 42, status: Active, weight: 3.5, scores: [10, 20, 30], tags: [100, 200], ship: Address { zip_code: 94107, city: \"SF\" } }");

    // SqlRow with fieldless enum
    var row = sql::Row { .. };
    sql::row_add_int(row, "order_id", 77);
    sql::row_add_text(row, "status", "Closed");
    sql::row_add_text(row, "note", "ok");
    var out_row = OrderRow { .. };
    assert(OrderRow_from_row(row, out_row));
    assert(out_row.id == 77 && out_row.status == .Closed && out_row.note[..] == "ok");

    // Refined return type on `fails` function
    let p = parse_port(8080) catch |_e| { 0 as u16 };
    assert(p == 8080);
    let bad = parse_port(70000) catch |_e| { 0 as u16 };
    assert(bad == 0);
}

fn main() {
    test_derive_ext();
    print("stdlib_wave35_derive_ext_test ok");
}
