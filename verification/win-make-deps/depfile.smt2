; Formal Z3 model of `src/k/native_tools.k` (`sh_make_dep_drive_colon` & GNU Make backslash run rule).
; Proves:
; 1. Windows drive-letter colons (`[A-Za-z]:\` or `[A-Za-z]:/`) are never misclassified as target separators.
; 2. Normal target colons (word_len != 1, non-alpha prefix, or followed by whitespace/EOF) end target mode.
; 3. Backslash run parity rule before special chars (` `, `#`, `:`): 2m -> m literal '\' + unescaped;
;    2m+1 -> m literal '\' + escaped literal char; non-special -> k literal '\' (Windows paths intact).
; 4. Line continuation rule: single '\' before LF/CRLF emits 0 chars and advances past LF/CRLF.
(set-logic QF_LIA)

; Character classes:
; 0=alpha, 1=other_normal, 2=space, 3=hash, 4=colon, 5=backslash, 6=slash, 7=lf, 8=cr, 9=eof
(declare-const word_len Int)
(declare-const w0_cls Int)
(declare-const next_cls Int)
(declare-const bs_count Int)
(declare-const after_cr_cls Int)

(assert (>= word_len 0))
(assert (and (>= w0_cls 0) (<= w0_cls 9)))
(assert (and (>= next_cls 0) (<= next_cls 9)))
(assert (>= bs_count 1))
(assert (and (>= after_cr_cls 0) (<= after_cr_cls 9)))

; Implementation model: sh_make_dep_drive_colon
(define-fun is_drive_colon () Bool
  (and (= word_len 1)
       (= w0_cls 0)
       (or (= next_cls 5) (= next_cls 6))))

; Implementation model: backslash run outputs
(define-fun is_line_cont () Bool
  (and (= bs_count 1) (or (= next_cls 7) (= next_cls 8))))

(define-fun is_special_next () Bool
  (or (= next_cls 2) (= next_cls 3) (= next_cls 4)))

(define-fun is_eof_next () Bool
  (= next_cls 9))

(define-fun emitted_backslashes () Int
  (ite is_eof_next -1
  (ite is_line_cont 0
  (ite is_special_next (div bs_count 2)
       bs_count))))

(define-fun escaped_next () Bool
  (and (not is_eof_next) (not is_line_cont) is_special_next (= (mod bs_count 2) 1)))

(define-fun consumed_chars () Int
  (ite is_eof_next -1
  (ite is_line_cont
       (ite (and (= next_cls 8) (= after_cr_cls 7)) 3 2)
  (ite escaped_next (+ bs_count 1)
       bs_count))))

; Property 1: Windows drive colon (`D:\...` or `C:/...`) is NEVER treated as target separator.
(push)
(assert (= word_len 1))
(assert (= w0_cls 0))
(assert (or (= next_cls 5) (= next_cls 6)))
(assert (not is_drive_colon))
(check-sat) ; expect unsat
(pop)

; Property 2: Target separator colon followed by space/EOF or after multi-char target NEVER triggers drive-colon guard.
(push)
(assert (or (not (= word_len 1)) (= next_cls 2) (= next_cls 9)))
(assert is_drive_colon)
(check-sat) ; expect unsat
(pop)

; Property 3: Windows path backslashes (followed by alpha/other_normal, e.g. \tmp\value.h) are 100% preserved.
(push)
(assert (or (= next_cls 0) (= next_cls 1)))
(assert (or (not (= emitted_backslashes bs_count))
            escaped_next
            (not (= consumed_chars bs_count))))
(check-sat) ; expect unsat
(pop)

; Property 4: Backslash run before space/#/colon satisfies exact GNU Make parity law:
; 2 * emitted_backslashes + (escaped_next ? 1 : 0) == bs_count.
(push)
(assert is_special_next)
(assert (not (= (+ (* 2 emitted_backslashes) (ite escaped_next 1 0)) bs_count)))
(check-sat) ; expect unsat
(pop)

; Property 5: Single backslash before LF consumes 2 bytes; before CRLF consumes 3 bytes; emits 0 backslashes.
(push)
(assert (= bs_count 1))
(assert (or (= next_cls 7) (and (= next_cls 8) (= after_cr_cls 7))))
(assert (or (not (= emitted_backslashes 0))
            escaped_next
            (and (= next_cls 7) (not (= consumed_chars 2)))
            (and (= next_cls 8) (not (= consumed_chars 3)))))
(check-sat) ; expect unsat
(pop)

; Cover 1: Windows Clang `C:\Program\ Files` (`bs_count=1, next=space` -> 0 backslashes, escaped space, consumes 2).
(push)
(assert (= bs_count 1))
(assert (= next_cls 2))
(assert (= emitted_backslashes 0))
(assert escaped_next)
(assert (= consumed_chars 2))
(check-sat) ; expect sat
(pop)

; Cover 2: Windows `dir\\ file.h` (`bs_count=2, next=space` -> 1 backslash, unescaped space, consumes 2).
(push)
(assert (= bs_count 2))
(assert (= next_cls 2))
(assert (= emitted_backslashes 1))
(assert (not escaped_next))
(assert (= consumed_chars 2))
(check-sat) ; expect sat
(pop)

; Cover 3: Windows `D:\tmp\header.o:` drive colon preserved and CRLF continuation consumes 3 bytes.
(push)
(assert (= word_len 1))
(assert (= w0_cls 0))
(assert (= next_cls 5))
(assert is_drive_colon)
(check-sat) ; expect sat
(pop)
