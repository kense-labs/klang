#!/usr/bin/env python3
"""GA-1 live container integration test for K's pure-K database & middleware drivers.

Exercises real PostgreSQL 16 (SCRAM-SHA-256 + optional TLS 1.3), MySQL 8.4,
Redis 7, and Kafka/Redpanda containers configured via environment variables:
  GA1_PG_HOST, GA1_PG_PORT, GA1_PG_USER, GA1_PG_PASS, GA1_PG_DB, GA1_PG_CA_DER
  GA1_MYSQL_HOST, GA1_MYSQL_PORT, GA1_MYSQL_USER, GA1_MYSQL_PASS, GA1_MYSQL_DB
  GA1_REDIS_HOST, GA1_REDIS_PORT
  GA1_KAFKA_HOST, GA1_KAFKA_PORT
"""

from __future__ import annotations

import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def wait_tcp(host: str, port: int, timeout_s: float = 30.0) -> None:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        try:
            with socket.create_connection((host, port), timeout=1.0):
                return
        except OSError:
            time.sleep(0.25)
    raise RuntimeError(f"timed out waiting for {host}:{port}")


K_DRIVER_SMOKE = r"""
import std;
import os;
import context;
import sql;
import net.pg;
import net.mysql;
import net.resp;
import net.redis;
import net.kafka;

fn env_or(name: const u8[:], defv: const u8[:], out: u8[>..]&) {
    out.clear();
    if !env(name, out) || out.len == 0 {
        out.clear();
        out.append(defv);
    }
}

fn parse_i32_dec(s: const u8[:], fallback: i32) -> i32 {
    if s.len == 0 { return fallback; }
    var acc: i64 = 0;
    for c in s {
        if c < '0' || c > '9' { return fallback; }
        acc = acc * 10 + (c - '0');
    }
    return acc as! i32;
}

fn test_live_pg(ctx: context::Context&) {
    var host: u8[>..] = []; env_or("GA1_PG_HOST", "", host);
    if host.len == 0 { return; }
    var ps:   u8[>..] = []; env_or("GA1_PG_PORT", "5432", ps);
    var user: u8[>..] = []; env_or("GA1_PG_USER", "postgres", user);
    var pass: u8[>..] = []; env_or("GA1_PG_PASS", "kense_ga1_pw", pass);
    var db:   u8[>..] = []; env_or("GA1_PG_DB", "kense_ga1", db);
    var ca_p: u8[>..] = []; env_or("GA1_PG_CA_DER", "", ca_p);
    let port = parse_i32_dec(ps[..], 5432);

    var cli = pg::Client { .. };
    var ok = false;
    if ca_p.len > 0 {
        var ca_der: u8[>..] = [];
        assert(read_file(ca_p[..], ca_der) && ca_der.len > 0);
        ok = pg::connect_scram_tls(cli, host[..], port, user[..], pass[..], db[..],
                                   "kense_ga1_nonce_01", ca_der[..], 10000);
    } else {
        ok = pg::connect_scram(cli, host[..], port, user[..], pass[..], db[..],
                               "kense_ga1_nonce_01", 10000);
    }
    assert(ok && pg::is_connected(cli));

    var rows = pg::ResultRows { .. };
    var empty_p = sql::Params { .. };
    assert(pg::query_ctx(cli, ctx, "CREATE TABLE IF NOT EXISTS ga1_kv (k TEXT PRIMARY KEY, v INT)", empty_p, rows));
    var tx = sql::TxState { .. };
    assert(pg::begin_tx(cli, ctx, tx));
    var p = sql::Params { .. };
    let _ = sql::text_val(p, "alpha");
    let _ = sql::int_val(p, 42);
    assert(pg::query_ctx(cli, ctx, "INSERT INTO ga1_kv(k, v) VALUES ($1, $2) ON CONFLICT (k) DO UPDATE SET v = EXCLUDED.v", p, rows));
    assert(pg::commit_tx(cli, ctx, tx));

    var qp = sql::Params { .. };
    let _ = sql::text_val(qp, "alpha");
    assert(pg::query_ctx(cli, ctx, "SELECT v FROM ga1_kv WHERE k = $1", qp, rows));
    assert(pg::rows_count(rows) == 1);
    var is_null = false;
    var val: u8[>..] = [];
    assert(pg::row_field(rows, 0, 0, is_null, val) && !is_null && val[..] == "42");
    pg::close(cli);
    print("ga1_live_pg: ok");
}

fn test_live_mysql(ctx: context::Context&) {
    var host: u8[>..] = []; env_or("GA1_MYSQL_HOST", "", host);
    if host.len == 0 { return; }
    var ps:   u8[>..] = []; env_or("GA1_MYSQL_PORT", "3306", ps);
    var user: u8[>..] = []; env_or("GA1_MYSQL_USER", "root", user);
    var pass: u8[>..] = []; env_or("GA1_MYSQL_PASS", "kense_ga1_pw", pass);
    var db:   u8[>..] = []; env_or("GA1_MYSQL_DB", "kense_ga1", db);
    var ca_p: u8[>..] = []; env_or("GA1_MYSQL_CA_DER", "", ca_p);
    let port = parse_i32_dec(ps[..], 3306);

    var cli = mysql::Client { .. };
    if ca_p.len > 0 {
        var ca_der: u8[>..] = [];
        assert(read_file(ca_p[..], ca_der) && ca_der.len > 0);
        assert(mysql::connect_tls(cli, host[..], port, user[..], pass[..], db[..], ca_der[..], 10000));
    } else {
        assert(mysql::connect(cli, host[..], port, user[..], pass[..], db[..], 10000));
    }
    assert(mysql::ping(cli));
    var p = sql::Params { .. };
    let _ = sql::int_val(p, 7);
    var rep: u8[>..] = [];
    assert(mysql::query_ctx(cli, ctx, "DO ?", p, rep) && rep[0] == mysql::PKT_OK);
    mysql::close(cli);
    print("ga1_live_mysql: ok");
}

fn test_live_redis(ctx: context::Context&) {
    var host: u8[>..] = []; env_or("GA1_REDIS_HOST", "", host);
    if host.len == 0 { return; }
    var ps:   u8[>..] = []; env_or("GA1_REDIS_PORT", "6379", ps);
    var ca_p: u8[>..] = []; env_or("GA1_REDIS_CA_DER", "", ca_p);
    let port = parse_i32_dec(ps[..], 6379);

    var cli = redis::Client { .. };
    if ca_p.len > 0 {
        var ca_der: u8[>..] = [];
        assert(read_file(ca_p[..], ca_der) && ca_der.len > 0);
        assert(redis::connect_tls(cli, host[..], port, ca_der[..], 10000));
    } else {
        assert(redis::connect(cli, host[..], port, 10000));
    }
    assert(redis::ping(cli));
    assert(redis::set(cli, "kense:ga1:key", "enterprise"));
    var found = false;
    var val: u8[>..] = [];
    assert(redis::get(cli, "kense:ga1:key", found, val) && found && val[..] == "enterprise");
    var wire: u8[>..] = [];
    var args: const u8[:][2] = ["INCR", "kense:ga1:ctr"];
    resp::encode_cmd(args[..], wire);
    var f = resp::RespFrame { .. };
    assert(redis::exec_ctx(cli, ctx, wire[..], f, val) && f.kind == resp::RESP_INT && f.int_val >= 1);
    redis::close(cli);
    print("ga1_live_redis: ok");
}

fn test_live_kafka(ctx: context::Context&) {
    var host: u8[>..] = []; env_or("GA1_KAFKA_HOST", "", host);
    if host.len == 0 { return; }
    var ps: u8[>..] = []; env_or("GA1_KAFKA_PORT", "9092", ps);
    let port = parse_i32_dec(ps[..], 9092);

    var cli = kafka::Client { .. };
    assert(kafka::connect(cli, host[..], port, 10000));
    var body: u8[>..] = [];
    assert(kafka::api_versions_ctx(cli, ctx, "klang-ga1", body) && body.len >= 2);
    var mbody: u8[>..] = [];
    assert(kafka::metadata_ctx(cli, ctx, "klang-ga1", "ga1-topic", mbody) && mbody.len >= 4);
    kafka::close(cli);
    print("ga1_live_kafka: ok");
}

fn main() {
    var bg = context::Context { .. };
    context::background(bg);
    var ctx = context::Context { .. };
    context::with_timeout(bg, 15000, ctx);
    test_live_pg(ctx);
    test_live_mysql(ctx);
    test_live_redis(ctx);
    test_live_kafka(ctx);
    context::free_ctx(ctx);
    context::free_ctx(bg);
}
"""


def main() -> int:
    k_exe = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "build" / "k").resolve()
    if not k_exe.is_file():
        print(f"ERROR: k compiler not found at {k_exe}", file=sys.stderr)
        return 1

    targets = [
        ("GA1_PG_HOST", "GA1_PG_PORT", 5432),
        ("GA1_MYSQL_HOST", "GA1_MYSQL_PORT", 3306),
        ("GA1_REDIS_HOST", "GA1_REDIS_PORT", 6379),
        ("GA1_KAFKA_HOST", "GA1_KAFKA_PORT", 9092),
    ]
    active = 0
    for h_env, p_env, default_port in targets:
        host = os.environ.get(h_env, "").strip()
        if host:
            port = int(os.environ.get(p_env, str(default_port)))
            wait_tcp(host, port)
            active += 1

    with tempfile.TemporaryDirectory(prefix="klang_ga1_") as td:
        src = Path(td) / "ga1_live.k"
        exe = Path(td) / ("ga1_live.exe" if os.name == "nt" else "ga1_live")
        src.write_text(K_DRIVER_SMOKE, encoding="utf-8")
        subprocess.run(
            [str(k_exe), "build", "--stdlib", str(ROOT / "stdlib"), "-o", str(exe), str(src)],
            check=True,
        )
        if active == 0:
            # No live containers configured: verify compile + dry run succeeds cleanly
            subprocess.run([str(exe)], check=True)
            print("ga1_live_containers.py: compiled & dry-run ok (no GA1_*_HOST containers configured)")
            return 0
        res = subprocess.run([str(exe)], check=True, text=True, capture_output=True)
        print(res.stdout.strip())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
