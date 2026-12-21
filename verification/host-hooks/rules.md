# Host byte buffer callbacks

Match const and writable byte pointer signatures. Preserve nonempty buffer addresses and lengths. Empty input must retain zero length without indexing the slice. Do not consume a DAP read larger than its buffer. Exercise actual compiler callbacks under sanitizers.
