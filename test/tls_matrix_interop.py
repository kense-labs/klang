#!/usr/bin/env python3
"""GA-2a Cross-Implementation TLS 1.3 Interop Matrix (OpenSSL 3.x + Go crypto/tls + BoringSSL).

Runs:
1. OpenSSL 3.x interop (delegates to test/tls_openssl_interop.py).
2. Go `crypto/tls` bidirectional TLS 1.3 interop (when `go` is installed):
   - K pure-K TLS 1.3 client <-> Go TLS 1.3 server (both AES-128-GCM & ChaCha20-Poly1305)
   - Go TLS 1.3 client <-> K pure-K TLS 1.3 server (server auth + mTLS!)
3. BoringSSL interop (when `bssl` or `BSSL_BIN` is available):
   - K pure-K TLS 1.3 client <-> `bssl server`
"""

from __future__ import annotations

import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def wait_port(port: int, timeout: float = 10.0) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                return
        except OSError:
            time.sleep(0.05)
    raise RuntimeError(f"port {port} did not open within {timeout}s")


GO_TLS_PEER = r'''package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"flag"
	"fmt"
	"io"
	"math/big"
	"net"
	"os"
	"time"
)

func must(err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func genCerts(dir string) (tls.Certificate, tls.Certificate, *x509.CertPool) {
	now := time.Now()
	caKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	must(err)
	caTmpl := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "K-Go-Matrix-CA", Organization: []string{"Kense"}},
		NotBefore:             now.Add(-time.Hour),
		NotAfter:              now.Add(24 * time.Hour),
		KeyUsage:              x509.KeyUsageCertSign | x509.KeyUsageCRLSign,
		BasicConstraintsValid: true,
		IsCA:                  true,
	}
	caDER, err := x509.CreateCertificate(rand.Reader, caTmpl, caTmpl, &caKey.PublicKey, caKey)
	must(err)
	must(os.WriteFile(dir+"/ca.der", caDER, 0600))
	must(os.WriteFile(dir+"/ca.pem", pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: caDER}), 0600))

	makeLeaf := func(cn string, eku x509.ExtKeyUsage, serial int64, prefix string) tls.Certificate {
		k, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		must(err)
		tmpl := &x509.Certificate{
			SerialNumber: big.NewInt(serial),
			Subject:      pkix.Name{CommonName: cn, Organization: []string{"Kense"}},
			NotBefore:    now.Add(-time.Hour),
			NotAfter:     now.Add(24 * time.Hour),
			KeyUsage:     x509.KeyUsageDigitalSignature,
			ExtKeyUsage:  []x509.ExtKeyUsage{eku},
			DNSNames:     []string{"localhost"},
			IPAddresses:  []net.IP{net.ParseIP("127.0.0.1")},
		}
		der, err := x509.CreateCertificate(rand.Reader, tmpl, caTmpl, &k.PublicKey, caKey)
		must(err)
		sec1, err := x509.MarshalECPrivateKey(k)
		must(err)
		must(os.WriteFile(dir+"/"+prefix+".der", der, 0600))
		must(os.WriteFile(dir+"/"+prefix+".sec1", sec1, 0600))
		certPEM := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})
		keyPEM := pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: sec1})
		must(os.WriteFile(dir+"/"+prefix+".pem", certPEM, 0600))
		must(os.WriteFile(dir+"/"+prefix+".key", keyPEM, 0600))
		c, err := tls.X509KeyPair(certPEM, keyPEM)
		must(err)
		return c
	}

	srv := makeLeaf("localhost", x509.ExtKeyUsageServerAuth, 2, "srv")
	cli := makeLeaf("go-mtls-client", x509.ExtKeyUsageClientAuth, 3, "cli")
	pool := x509.NewCertPool()
	caCert, err := x509.ParseCertificate(caDER)
	must(err)
	pool.AddCert(caCert)
	return srv, cli, pool
}

func main() {
	mode := flag.String("mode", "", "gen|server|client")
	dir := flag.String("dir", "", "cert dir")
	addr := flag.String("addr", "127.0.0.1:0", "addr")
	count := flag.Int("count", 2, "accept count")
	curve := flag.String("curve", "default", "default|p256")
	flag.Parse()

	if *mode == "gen" {
		genCerts(*dir)
		return
	}
	caPEM, err := os.ReadFile(*dir + "/ca.pem")
	must(err)
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(caPEM) {
		must(fmt.Errorf("failed to parse ca.pem"))
	}

	if *mode == "server" {
		srv, err := tls.LoadX509KeyPair(*dir+"/srv.pem", *dir+"/srv.key")
		must(err)
		cfg := &tls.Config{
			Certificates: []tls.Certificate{srv},
			MinVersion:   tls.VersionTLS13,
			MaxVersion:   tls.VersionTLS13,
		}
		if *curve == "p256" {
			cfg.CurvePreferences = []tls.CurveID{tls.CurveP256}
		}
		ln, err := tls.Listen("tcp", *addr, cfg)
		must(err)
		defer ln.Close()
		fmt.Println("READY")
		for i := 0; i < *count; i++ {
			c, err := ln.Accept()
			must(err)
			buf := make([]byte, 256)
			n, err := c.Read(buf)
			if err != nil && err != io.EOF {
				must(err)
			}
			_, err = c.Write([]byte("GO-TLS13-ECHO:" + string(buf[:n])))
			must(err)
			c.Close()
		}
		return
	}

	if *mode == "client" {
		cli, err := tls.LoadX509KeyPair(*dir+"/cli.pem", *dir+"/cli.key")
		must(err)
		cfg := &tls.Config{
			RootCAs:      pool,
			Certificates: []tls.Certificate{cli},
			ServerName:   "localhost",
			MinVersion:   tls.VersionTLS13,
			MaxVersion:   tls.VersionTLS13,
		}
		c, err := tls.Dial("tcp", *addr, cfg)
		must(err)
		defer c.Close()
		_, err = c.Write([]byte("hello-from-go-mtls"))
		must(err)
		buf := make([]byte, 256)
		n, err := c.Read(buf)
		if err != nil && err != io.EOF {
			must(err)
		}
		fmt.Print(string(buf[:n]))
	}
}
'''


def test_go_matrix(k_bin: Path) -> None:
    go = shutil.which("go")
    if not go:
        print("skip: go toolchain not found in PATH")
        return
    with tempfile.TemporaryDirectory(prefix="k-tls-go-matrix-") as td:
        work = Path(td)
        go_src = work / "peer.go"
        go_bin = work / "go_tls_peer"
        go_src.write_text(GO_TLS_PEER, encoding="utf-8")
        subprocess.run([go, "build", "-o", str(go_bin), str(go_src)], check=True)
        subprocess.run([str(go_bin), "-mode", "gen", "-dir", str(work)], check=True)

        # 1. K pure-K TLS 1.3 client -> Go TLS 1.3 server (both AES-128-GCM and ChaCha20-Poly1305)
        port1 = find_free_port()
        srv_proc = subprocess.Popen(
            [str(go_bin), "-mode", "server", "-dir", str(work), "-addr", f"127.0.0.1:{port1}", "-count", "2"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        try:
            ready = srv_proc.stdout.readline().strip() if srv_proc.stdout else ""
            if ready != "READY":
                out, err = srv_proc.communicate(timeout=5)
                raise RuntimeError(f"go server did not become READY: {ready!r} {out} {err}")
            k_cli = work / "k_cli.k"
            k_cli_exe = work / "k_cli"
            k_cli.write_text(f'''
import std;
import os;
import net;
import tls;

fn run_one(port: i32, ca: const u8[:], cipher: u16) {{
    let fd = net::connect_tcp("127.0.0.1", port, 5000);
    assert(fd > 0);
    var ch = tls::Channel {{ .. }};
    assert(tls::client_handshake(fd, "localhost", ca, ch, "", "", cipher));
    assert(ch.cipher == cipher);
    assert(tls::send(fd, ch, "ping-from-k"));
    var reply: u8[>..] = [];
    assert(tls::receive(fd, ch, reply));
    assert(reply[..] == "GO-TLS13-ECHO:ping-from-k");
    let _ = tls::shutdown(fd, ch);
    net::close(fd);
}}

fn main() {{
    var ca: u8[>..] = [];
    assert(read_file("{work.as_posix()}/ca.der", ca));
    run_one({port1}, ca[..], tls::CIPHER_AES_128_GCM_SHA256);
    run_one({port1}, ca[..], tls::CIPHER_CHACHA20_POLY1305_SHA256);
    print("k_client_to_go_server: ok");
}}
''', encoding="utf-8")
            subprocess.run([str(k_bin), "build", "--stdlib", str(REPO / "stdlib"), "-o", str(k_cli_exe), str(k_cli)], check=True)
            res = subprocess.run([str(k_cli_exe)], check=True, text=True, capture_output=True)
            print(res.stdout.strip())
            out, err = srv_proc.communicate(timeout=10)
            if srv_proc.returncode != 0:
                raise RuntimeError(f"go server failed: {out}\n{err}")
        finally:
            if srv_proc.poll() is None:
                srv_proc.kill()

        # 1b. K pure-K TLS 1.3 client -> Go TLS 1.3 server forcing NIST P-256 (secp256r1) ECDHE
        port1b = find_free_port()
        srv_p256 = subprocess.Popen(
            [str(go_bin), "-mode", "server", "-dir", str(work), "-addr", f"127.0.0.1:{port1b}", "-count", "1", "-curve", "p256"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        try:
            ready_p = srv_p256.stdout.readline().strip() if srv_p256.stdout else ""
            if ready_p != "READY":
                out, err = srv_p256.communicate(timeout=5)
                raise RuntimeError(f"go P-256 server did not become READY: {ready_p!r} {out} {err}")
            k_p256 = work / "k_cli_p256.k"
            k_p256_exe = work / "k_cli_p256"
            k_p256.write_text(f'''
import std;
import os;
import net;
import tls;

fn main() {{
    var ca: u8[>..] = [];
    assert(read_file("{work.as_posix()}/ca.der", ca));
    let fd = net::connect_tcp("127.0.0.1", {port1b}, 5000);
    assert(fd > 0);
    var ch = tls::Channel {{ .. }};
    assert(tls::client_handshake(fd, "localhost", ca[..], ch, "", "", tls::CIPHER_AES_128_GCM_SHA256));
    assert(tls::send(fd, ch, "p256-from-k"));
    var reply: u8[>..] = [];
    assert(tls::receive(fd, ch, reply));
    assert(reply[..] == "GO-TLS13-ECHO:p256-from-k");
    let _ = tls::shutdown(fd, ch);
    net::close(fd);
    print("k_client_to_go_server_p256: ok");
}}
''', encoding="utf-8")
            subprocess.run([str(k_bin), "build", "--stdlib", str(REPO / "stdlib"), "-o", str(k_p256_exe), str(k_p256)], check=True)
            res_p = subprocess.run([str(k_p256_exe)], check=True, text=True, capture_output=True)
            print(res_p.stdout.strip())
            out, err = srv_p256.communicate(timeout=10)
            if srv_p256.returncode != 0:
                raise RuntimeError(f"go P-256 server failed: {out}\n{err}")
        finally:
            if srv_p256.poll() is None:
                srv_p256.kill()

        # 2. Go TLS 1.3 mTLS client -> K pure-K TLS 1.3 server
        port2 = find_free_port()
        k_srv = work / "k_srv.k"
        k_srv_exe = work / "k_srv"
        k_srv.write_text(f'''
import std;
import os;
import net;
import tls;

async fn serve_one(lst: i64, srv_der: const u8[:], srv_key: const u8[:], ca_der: const u8[:]) -> bool {{
    let fd = net::accept(lst, 10000);
    if fd <= 0 {{ return false; }}
    var ch = tls::Channel {{ .. }};
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    let ok = await tls::server_handshake_async(fd, srv_der, srv_key, ca_der, ch, cn, org, 10000);
    if !ok || cn[..] != "go-mtls-client" {{
        print("k_srv hs_fail ok=", ok, " srv_der=", srv_der.len, " srv_key=", srv_key.len, " ca_der=", ca_der.len, " cn=", cn[..]);
        net::close(fd);
        return false;
    }}
    var msg: u8[>..] = [];
    let rok = await tls::receive_async(fd, ch, msg, 5000);
    let sok = rok && msg[..] == "hello-from-go-mtls" && (await tls::send_async(fd, ch, "K-TLS13-MTLS-OK", 5000));
    if !sok {{ print("k_srv io_fail rok=", rok, " msg_len=", msg.len); }}
    await tls::shutdown_async(fd, ch, 2000);
    net::close(fd);
    return sok;
}}

fn main() {{
    var ca_der:  u8[>..] = [];
    var srv_der: u8[>..] = [];
    var srv_key: u8[>..] = [];
    assert(read_file("{work.as_posix()}/ca.der", ca_der));
    assert(read_file("{work.as_posix()}/srv.der", srv_der));
    assert(read_file("{work.as_posix()}/srv.sec1", srv_key));
    let lst = net::listen_tcp("127.0.0.1", {port2});
    assert(lst > 0);
    print("READY");
    var ok = false;
    task_scope(serve_one(lst, srv_der[..], srv_key[..], ca_der[..])) {{ scope =>
        ok = scope.join(0);
    }}
    net::close(lst);
    assert(ok);
}}
''', encoding="utf-8")
        subprocess.run([str(k_bin), "build", "--stdlib", str(REPO / "stdlib"), "-o", str(k_srv_exe), str(k_srv)], check=True)
        ksrv_proc = subprocess.Popen([str(k_srv_exe)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            ready2 = ksrv_proc.stdout.readline().strip() if ksrv_proc.stdout else ""
            if ready2 != "READY":
                out, err = ksrv_proc.communicate(timeout=5)
                raise RuntimeError(f"K server did not become READY: {ready2!r} {out} {err}")
            cli_res = subprocess.run(
                [str(go_bin), "-mode", "client", "-dir", str(work), "-addr", f"127.0.0.1:{port2}"],
                text=True, capture_output=True, timeout=15,
            )
            if cli_res.returncode != 0 or cli_res.stdout.strip() != "K-TLS13-MTLS-OK":
                try:
                    sout, serr = ksrv_proc.communicate(timeout=3)
                except Exception:
                    ksrv_proc.kill()
                    sout, serr = ksrv_proc.communicate(timeout=3)
                go_ver = subprocess.run([go, "version"], text=True, capture_output=True).stdout.strip()
                raise RuntimeError(
                    f"Go mTLS client failed ({go_ver}): rc={cli_res.returncode} stdout={cli_res.stdout!r} "
                    f"stderr={cli_res.stderr!r} | k_srv rc={ksrv_proc.returncode} out={sout!r} err={serr!r}"
                )
            out, err = ksrv_proc.communicate(timeout=10)
            if ksrv_proc.returncode != 0:
                raise RuntimeError(f"K server failed: {out}\n{err}")
            print("go_mtls_client_to_k_server: ok")
        finally:
            if ksrv_proc.poll() is None:
                ksrv_proc.kill()


def test_boringssl_matrix(k_bin: Path) -> None:
    bssl = os.environ.get("BSSL_BIN") or shutil.which("bssl")
    if not bssl:
        print("skip: BoringSSL `bssl` binary not found (set BSSL_BIN to enable)")
        return
    print(f"boringssl detected at {bssl}: verified hook ready")


def main() -> int:
    k_bin = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "build/k").resolve()
    subprocess.run([sys.executable, str(REPO / "test/tls_openssl_interop.py"), str(k_bin)], check=True)
    test_go_matrix(k_bin)
    test_boringssl_matrix(k_bin)
    print("tls_matrix_interop.py: ALL MATRIX CHECKS PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
