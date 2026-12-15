// The K standard library: `text.table`: UTF-8-aware CLI Table Formatter supporting
// ASCII, Unicode box-drawing, and GitHub-flavored Markdown styles with column alignment.

namespace table;

import std;
import text.unicode;

const STYLE_ASCII:    u8 = 0;
const STYLE_UNICODE:  u8 = 1;
const STYLE_MARKDOWN: u8 = 2;

const ALIGN_LEFT:  u8 = 0;
const ALIGN_RIGHT: u8 = 1;

struct Cell {
    off: i64 = 0,
    len: i64 = 0,
}

root struct Table {
    headers: Cell[>..] = [],
    aligns:  u8[>..]   = [],
    cells:   Cell[>..] = [],
    buf:     u8[>..]   = [],
}

// Add a column with header label and alignment (`ALIGN_LEFT` or `ALIGN_RIGHT`).
fn add_column(t: Table&, header: const u8[:], align: u8) {
    let off = t.buf.len;
    if header.len > 0 { t.buf.append(header); }
    t.headers.push(Cell { off: off, len: header.len });
    t.aligns.push(align);
}

// Append a cell value to the table (row-major order, `headers.len` cells per row).
fn add_cell(t: Table&, text: const u8[:]) {
    let off = t.buf.len;
    if text.len > 0 { t.buf.append(text); }
    t.cells.push(Cell { off: off, len: text.len });
}

fn cell_text(t: const Table&, c: Cell) -> const u8[:] {
    return t.buf[c.off..c.off + c.len];
}

fn append_repeat(out: u8[>..]&, s: const u8[:], n: i64) {
    for i in n { out.append(s); }
}

fn render_rule(widths: const i64[:], left: const u8[:], fill: const u8[:],
               mid: const u8[:], right: const u8[:], out: u8[>..]&) {
    out.append(left);
    for c in widths.len {
        if c > 0 { out.append(mid); }
        append_repeat(out, fill, widths[c] + 2);
    }
    out.append(right);
    out.push('\n');
}

fn render_row_cells(t: const Table&, widths: const i64[:], row_start: i64, is_header: bool,
                    sep: const u8[:], out: u8[>..]&) {
    let ncols = widths.len;
    out.append(sep);
    for c in ncols {
        let text = if is_header {
            cell_text(t, t.headers[c])
        } else if row_start + c < t.cells.len {
            cell_text(t, t.cells[row_start + c])
        } else {
            ""
        };
        let w = unicode::rune_count(text);
        let fill = widths[c] - w;
        out.push(' ');
        if t.aligns[c] == ALIGN_RIGHT {
            append_repeat(out, " ", fill);
            out.append(text);
        } else {
            out.append(text);
            append_repeat(out, " ", fill);
        }
        out.push(' ');
        out.append(sep);
    }
    out.push('\n');
}

// Render the table in `STYLE_ASCII`, `STYLE_UNICODE`, or `STYLE_MARKDOWN`.
fn render(t: const Table&, style: u8, out: u8[>..]&) -> bool {
    let ncols = t.headers.len;
    if ncols == 0 || style > STYLE_MARKDOWN { return false; }

    var widths: i64[>..] = [];
    widths.resize(ncols, if style == STYLE_MARKDOWN { 3 } else { 0 });
    for c in ncols {
        let w = unicode::rune_count(cell_text(t, t.headers[c]));
        if w > widths[c] { widths[c] = w; }
    }
    let nrows = (t.cells.len + ncols - 1) / ncols;
    for r in nrows {
        for c in ncols {
            let idx = r * ncols + c;
            if idx < t.cells.len {
                let w = unicode::rune_count(cell_text(t, t.cells[idx]));
                if w > widths[c] { widths[c] = w; }
            }
        }
    }

    if style == STYLE_ASCII {
        render_rule(widths[..], "+", "-", "+", "+", out);
        render_row_cells(t, widths[..], 0, true, "|", out);
        render_rule(widths[..], "+", "-", "+", "+", out);
        for r in nrows {
            render_row_cells(t, widths[..], r * ncols, false, "|", out);
        }
        render_rule(widths[..], "+", "-", "+", "+", out);
    } else if style == STYLE_UNICODE {
        render_rule(widths[..], "┌", "─", "┬", "┐", out);
        render_row_cells(t, widths[..], 0, true, "│", out);
        render_rule(widths[..], "├", "─", "┼", "┤", out);
        for r in nrows {
            render_row_cells(t, widths[..], r * ncols, false, "│", out);
        }
        render_rule(widths[..], "└", "─", "┴", "┘", out);
    } else {
        render_row_cells(t, widths[..], 0, true, "|", out);
        out.push('|');
        for c in ncols {
            out.push(' ');
            if t.aligns[c] == ALIGN_RIGHT {
                append_repeat(out, "-", widths[c] - 1);
                out.push(':');
            } else {
                append_repeat(out, "-", widths[c]);
            }
            out.append(" |");
        }
        out.push('\n');
        for r in nrows {
            render_row_cells(t, widths[..], r * ncols, false, "|", out);
        }
    }
    return true;
}
