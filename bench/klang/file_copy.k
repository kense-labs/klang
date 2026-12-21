import std;
import os;

fn copy_chunks(from: const u8[:], to: const u8[:], width: i64, reopen: bool) -> i64 {
    let fd = os_reader::open(from);
    if fd == 0 { exit(2); }
    defer os_reader::close(fd);
    var writer: u64 = 0;
    if reopen {
        if !write_file(to, "") { exit(2); }
    } else {
        writer = os_writer::open(to);
        if writer == 0 { exit(2); }
    }
    var data: u8[>..] = [];
    var total: i64 = 0;
    loop {
        data.clear();
        let count = os_reader::read(fd, data, width);
        if count < 0 { exit(2); }
        if count == 0 {
            if writer != 0 && !os_writer::close(writer) { exit(2); }
            return total;
        }
        let written = if reopen { append_file(to, data[..]) } else { os_writer::write(writer, data[..]) };
        if !written { exit(2); }
        total += count;
    }
}

fn main() {
    let argv = args();
    if argv.len < 3 || argv.len > 5 { exit(2); }
    if argv.len >= 4 {
        let width, ok = parse_int(argv[3]);
        if !ok || width <= 0 { exit(2); }
        print(copy_chunks(argv[1], argv[2], width, argv.len == 5));
        return;
    }
    var data: u8[>..] = [];
    if !read_file(argv[1], data) || !write_file(argv[2], data[..]) { exit(2); }
    print(data.len);
}
