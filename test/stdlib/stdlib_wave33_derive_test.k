// Wave 33: Closed, Verifiable Built-in `@derive(Eq, Json, SqlRow)`
import std;
import json;
import sql;

@derive(Eq)
struct Point {
    x: i32 = 0,
    y: i32 = 0,
}

@derive(Eq, Json, SqlRow)
root struct OrderRecord {
    @JsonName("orderId")
    @Column("order_id")
    id: i64 = 0,
    @JsonName("customerName")
    @Column("customer_name")
    customer: u8[..64] = "",
    note:  u8[>..] = [],
    total: f64     = 0.0,
    paid:  bool    = false,
    count: i32     = 0,
}

@derive(Eq)
struct Segment {
    a: Point = Point { .. },
    b: Point = Point { .. },
}

fn main() {
    // 1. @derive(Eq) on scalars and nested structs
    let p1 = Point { x: 3, y: 4 };
    let p2 = Point { x: 3, y: 4 };
    let p3 = Point { x: 3, y: 5 };
    assert(Point_eq(p1, p2));
    assert(!Point_eq(p1, p3));
    let s1 = Segment { a: p1, b: p3 };
    let s2 = Segment { a: p2, b: p3 };
    let s3 = Segment { a: p1, b: p2 };
    assert(Segment_eq(s1, s2));
    assert(!Segment_eq(s1, s3));

    // 2. @derive(Json) roundtrip honoring `@JsonName("orderId")` / `@JsonName("customerName")`
    var o1 = OrderRecord { id: 42, customer: "Ada \"L\"", total: 199.5, paid: true, count: 3, .. };
    o1.note.append("priority");
    var js: u8[>..] = [];
    assert(OrderRecord_to_json(o1, js));
    assert(find(js[..], "\"orderId\":42") >= 0);
    assert(find(js[..], "\"customerName\":\"Ada \\\"L\\\"\"") >= 0);

    var o2 = OrderRecord { .. };
    assert(OrderRecord_from_json(js[..], o2));
    assert(OrderRecord_eq(o1, o2));

    // Missing field fails closed
    assert(!OrderRecord_from_json("{\"orderId\":1}", o2));
    assert(!OrderRecord_from_json("{bad json", o2));

    // 3. @derive(SqlRow) hydration honoring `@Column("order_id")` / `@Column("customer_name")`
    assert(sql::sql_valid_col_idx(0, 3));
    assert(!sql::sql_valid_col_idx(3, 3));
    var row = sql::Row { .. };
    sql::row_add_int(row, "order_id", 77);
    sql::row_add_text(row, "customer_name", "Grace");
    sql::row_add_text(row, "note", "rush");
    sql::row_add_float(row, "total", 88.25);
    sql::row_add_bool(row, "paid", true);
    sql::row_add_int(row, "count", 5);

    var o3 = OrderRecord { .. };
    assert(OrderRecord_from_row(row, o3));
    assert(o3.id == 77 && o3.customer[..] == "Grace" && o3.note[..] == "rush" && o3.paid && o3.count == 5);

    // Int-to-float coercion & reset / missing column checks
    sql::row_reset(row);
    sql::row_add_int(row, "order_id", 1);
    var fv: f64 = 0.0;
    assert(sql::row_get_float(row, "order_id", fv) && fv == 1.0);
    assert(!OrderRecord_from_row(row, o3));

    print("stdlib_wave33_derive_test ok");
}
