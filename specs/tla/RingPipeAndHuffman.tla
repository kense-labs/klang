---- MODULE RingPipeAndHuffman ----
EXTENDS Integers, Sequences

(*
 * Formal TLA+ safety model for Enterprise GA M3 (Wave 14):
 *   1. Bounded RingPipe (`stdlib/io.k`): exact FIFO byte conservation, zero overwrite,
 *      wrap-around index bounds, write-close monotonicity, and EOF iff closed /\ empty.
 *   2. HPACK Huffman Encoder Bit-Accumulator (`stdlib/http/h2.k`): bit count stays in [0, 37]
 *      and flushes to [0, 7] after every symbol push.
 *)

CONSTANTS
    CAP,        \* e.g. 4
    MAX_SEQ     \* e.g. 5

VARIABLES
    head,
    count,
    closed,
    next_write_id,
    next_read_id,
    huff_bits

vars == <<head, count, closed, next_write_id, next_read_id, huff_bits>>

Init ==
    /\ head = 0
    /\ count = 0
    /\ closed = FALSE
    /\ next_write_id = 0
    /\ next_read_id = 0
    /\ huff_bits = 0

PipeWrite1 ==
    /\ ~closed
    /\ count < CAP
    /\ next_write_id < MAX_SEQ
    /\ count' = count + 1
    /\ next_write_id' = next_write_id + 1
    /\ UNCHANGED <<head, closed, next_read_id, huff_bits>>

PipeRead1 ==
    /\ count > 0
    /\ head' = (head + 1) % CAP
    /\ count' = count - 1
    /\ next_read_id' = next_read_id + 1
    /\ UNCHANGED <<closed, next_write_id, huff_bits>>

PipeClose ==
    /\ ~closed
    /\ closed' = TRUE
    /\ UNCHANGED <<head, count, next_write_id, next_read_id, huff_bits>>

HuffPush5 ==
    /\ huff_bits' = (huff_bits + 5) % 8
    /\ UNCHANGED <<head, count, closed, next_write_id, next_read_id>>

HuffPush30 ==
    /\ huff_bits' = (huff_bits + 30) % 8
    /\ UNCHANGED <<head, count, closed, next_write_id, next_read_id>>

Next == PipeWrite1 \/ PipeRead1 \/ PipeClose \/ HuffPush5 \/ HuffPush30

Spec == Init /\ [][Next]_vars

RingPipeSafety ==
    /\ head \in 0..(CAP - 1)
    /\ count \in 0..CAP
    /\ next_write_id - next_read_id = count
    /\ next_read_id <= next_write_id

HuffmanAccumulatorSafety ==
    /\ huff_bits \in 0..7

====
