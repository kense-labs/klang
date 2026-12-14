// File upload metadata & human-readable byte formatting for Dropzone / FileDropzone / AvatarUpload.
// Exact 1:1 port of KUI registry/src/primitives/form_files.rs.

namespace kui;

import std;

struct PickedFile {
    name: const u8[:],
    mime: const u8[:],
    bytes: i64,
    progress: f32 = 1.0,
}

fn format_file_size(bytes: i64) -> u8[>..] {
    var out: u8[>..] = [];
    if bytes < 1024 {
        format(out, bytes, " B");
    } else if bytes < 1024 * 1024 {
        format(out, bytes / 1024, " KB");
    } else {
        let mb10 = (bytes * 10) / (1024 * 1024);
        format(out, mb10 / 10, ".", mb10 % 10, " MB");
    }
    return out;
}
