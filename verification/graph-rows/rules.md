# FIFO row batches

Only fetch rows for queued vertices in the current layer. Cached CSR boundaries must equal scalar reads. A full batch and the scalar remainder visit every row exactly once and in order, including empty rows. Queue appends cannot affect unread rows or move the layer boundary. Preserve the edge sequence, discovery order, queue and distance sum.
