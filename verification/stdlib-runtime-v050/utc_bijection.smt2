; Exact Z3 LIA formal proof of the Howard Hinnant O(1) UTC civil calendar
; bijection implemented in stdlib/time.k (unix_to_utc <-> utc_to_unix)
; across the full RFC 3339 4-digit year range:
;   0000-01-01T00:00:00Z (-62167219200) .. 9999-12-31T23:59:59Z (253402300799).
(set-logic QF_LIA)

(declare-const sec Int)
(assert (and (<= (- 62167219200) sec) (<= sec 253402300799)))

; Euclidean division by 86400 (matches stdlib/time.k negative-rem adjustment)
(define-fun days () Int (div sec 86400))
(define-fun rem () Int (mod sec 86400))
(define-fun wd () Int (mod (+ days 4) 7))

; Forward: days -> (y, m, d)
(define-fun z () Int (+ days 719468))
(define-fun era () Int (div z 146097))
(define-fun doe () Int (- z (* era 146097)))
(define-fun yoe () Int (div (+ (- doe (div doe 1460)) (- (div doe 36524) (div doe 146096))) 365))
(define-fun y0 () Int (+ yoe (* era 400)))
(define-fun doy () Int (- doe (+ (* 365 yoe) (- (div yoe 4) (div yoe 100)))))
(define-fun mp () Int (div (+ (* 5 doy) 2) 153))
(define-fun day () Int (+ (- doy (div (+ (* 153 mp) 2) 5)) 1))
(define-fun month () Int (+ mp (ite (< mp 10) 3 (- 9))))
(define-fun year () Int (+ y0 (ite (<= month 2) 1 0)))

(define-fun hour () Int (div rem 3600))
(define-fun minute () Int (div (mod rem 3600) 60))
(define-fun second () Int (mod rem 60))

(define-fun is_leap ((yr Int)) Bool
  (and (= (mod yr 4) 0) (or (not (= (mod yr 100) 0)) (= (mod yr 400) 0))))

(define-fun dim ((yr Int) (mo Int)) Int
  (ite (= mo 2) (ite (is_leap yr) 29 28)
  (ite (or (= mo 4) (= mo 6) (= mo 9) (= mo 11)) 30 31)))

; Inverse: (year, month, day, hour, minute, second) -> back
(define-fun yb () Int (- year (ite (<= month 2) 1 0)))
(define-fun erab () Int (div yb 400))
(define-fun yoeb () Int (- yb (* erab 400)))
(define-fun doyb () Int (- (+ (div (+ (* 153 (+ month (ite (> month 2) (- 3) 9))) 2) 5) day) 1))
(define-fun doeb () Int (+ (* yoeb 365) (div yoeb 4) (- (div yoeb 100)) doyb))
(define-fun daysb () Int (- (+ (* erab 146097) doeb) 719468))
(define-fun back () Int (+ (* daysb 86400) (* hour 3600) (* minute 60) second))

; Proof 1: Valid calendar & clock ranges for ALL timestamps in years 0000..9999
(push)
(assert (not (and
  (<= 0 year) (<= year 9999)
  (<= 1 month) (<= month 12)
  (<= 1 day) (<= day (dim year month))
  (<= 0 hour) (< hour 24)
  (<= 0 minute) (< minute 60)
  (<= 0 second) (< second 60)
  (<= 0 wd) (< wd 7))))
(check-sat) ; expected: unsat
(pop)

; Proof 2: Exact bijection utc_to_unix(unix_to_utc(sec)) == sec for ALL sec in [0000..9999]
(push)
(assert (not (= back sec)))
(check-sat) ; expected: unsat
(pop)

; Cover check 1: 2000-02-29T00:00:00Z (leap century)
(push)
(assert (= sec 951782400))
(assert (and (= year 2000) (= month 2) (= day 29) (= wd 2)))
(check-sat) ; expected: sat
(pop)

; Cover check 2: 2100-03-01T00:00:00Z (non-leap century after 2100-02-28)
(push)
(assert (= sec 4107542400))
(assert (and (= year 2100) (= month 3) (= day 1) (= wd 1)))
(check-sat) ; expected: sat
(pop)
