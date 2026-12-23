// Hosted Cordis application API. Deploy the optional host library under
// lib/ in the program's resource directory.
namespace cordis;

struct Host { token: u64 }
struct TcpSocket { token: u64 }
struct StreamReader { token: u64 }
struct StreamTask { token: u64 }
struct ReadResult { status: i32, error: i32, count: u32 }
struct StreamStats { submitted: u64, queued: u32, reading: u32 }

extern "lib/k_cordis_application" {
    fn open(manifest: const u8[:], lock: const u8[:]) -> own Host = "k_cordis_app_open_v1";
    fn select(borrow host: Host, provider: const u8[:], lock: const u8[:]) -> i32 = "k_cordis_app_select_v1";
    fn close(host: own Host) = "k_cordis_app_close_v1";
    fn valid(borrow host: Host) -> i32 = "k_cordis_app_ready_v1";

    // The text functions return the required length and write only a
    // complete result. A zero-length output can query the length.
    fn error_json(out: u8[:]) -> i64 = "k_cordis_app_error_v1";
    fn active_graph(borrow host: Host, out: u8[:]) -> i64 = "k_cordis_app_graph_v1";
    fn active_provider(borrow host: Host, out: u8[:]) -> i64 = "k_cordis_app_provider_v1";
    fn stream_provider(borrow reader: StreamReader, out: u8[:]) -> i64 = "k_cordis_app_reader_provider_v1";

    // Adopt consumes the native socket on either outcome. A zero token is
    // a failed open, adopt or pump. The matching close/discard accepts it.
    fn adopt_tcp(borrow host: Host, socket: own TcpSocket, capacity: u32) -> own StreamReader = "k_cordis_app_adopt_v1";
    fn pump(borrow reader: StreamReader) -> own StreamTask = "k_cordis_app_pump_v1";
    fn valid(borrow reader: StreamReader) -> i32 = "k_cordis_app_reader_ready_v1";
    fn valid(borrow task: StreamTask) -> i32 = "k_cordis_app_task_ready_v1";
    fn take(borrow reader: StreamReader, out: u8[:]) -> ReadResult = "k_cordis_app_take_v1";
    fn stats(borrow reader: StreamReader) -> StreamStats = "k_cordis_app_stats_v1";
    fn close_reader(reader: own StreamReader) = "k_cordis_app_close_reader_v1";
    fn discard_task(task: own StreamTask) = "k_cordis_app_discard_task_v1";
}
