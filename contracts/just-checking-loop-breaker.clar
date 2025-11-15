;; title: just-checking-loop-breaker
;; summary: Models and limits repetitive "just checking" behaviour with cooldowns.
;; description: Each user has independent loop metrics and escalating cooldowns.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; CONSTANTS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-NOT-REGISTERED u200)
(define-constant ERR-ALREADY-REGISTERED u201)
(define-constant ERR-TOO-SOON u202)
(define-constant ERR-BAD-CONFIG u203)

(define-constant MIN-BASE-INTERVAL u1)      ;; at least one block between checks
(define-constant MAX-BASE-INTERVAL u1000)

(define-constant MIN-ESCALATION-THRESHOLD u1)
(define-constant MAX-ESCALATION-THRESHOLD u100)

(define-constant MIN-COOLDOWN-MULTIPLIER u1)
(define-constant MAX-COOLDOWN-MULTIPLIER u10)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; DATA STRUCTURES
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Global configuration that a future governance process could tune.
(define-data-var base-interval uint u5)
(define-data-var escalation-threshold uint u5)
(define-data-var cooldown-multiplier uint u2)

;; Logical time for evaluating cooldowns without relying on chain block height.
(define-data-var logical-time uint u0)

;; Per-user metrics.
(define-map loop-stats
  { user: principal }
  {
    last-check-height: (optional uint),
    accepted-count: uint,
    rejected-count: uint,
    current-streak: uint,
    cooldown-until: (optional uint)
  })

(define-map registered-loop-users
  { user: principal }
  { registered-at: uint })

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; PRIVATE HELPERS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-private (loop-registered? (who principal))
  (is-some (map-get? registered-loop-users { user: who })))

(define-private (tick-time)
  (begin
    (var-set logical-time (+ (var-get logical-time) u1))
    (var-get logical-time)))

(define-private (ensure-loop-registered (who principal))
  (if (loop-registered? who)
      (ok true)
      (err ERR-NOT-REGISTERED)))

(define-private (bounded (value uint) (min uint) (max uint))
  (if (< value min)
      min
      (if (> value max)
          max
          value)))

(define-private (effective-interval)
  (var-get base-interval))

(define-private (effective-threshold)
  (var-get escalation-threshold))

(define-private (effective-multiplier)
  (var-get cooldown-multiplier))

(define-private (load-stats (who principal))
  (default-to
    {
      last-check-height: none,
      accepted-count: u0,
      rejected-count: u0,
      current-streak: u0,
      cooldown-until: none
    }
    (map-get? loop-stats { user: who })))

(define-private (save-stats (who principal) (stats { last-check-height: (optional uint), accepted-count: uint, rejected-count: uint, current-streak: uint, cooldown-until: (optional uint) }))
  (begin
    (map-set loop-stats { user: who } stats)
    true))

(define-private (compute-next-cooldown (last-height (optional uint)) (streak uint))
  (let
    (
      (base (effective-interval))
      (threshold (effective-threshold))
      (mult (effective-multiplier))
      (anchor (default-to (var-get logical-time) last-height))
    )
    (if (<= streak threshold)
        (some (+ anchor base))
        (let (
          (extra (* (- streak threshold) mult))
        )
          (some (+ anchor (+ base extra)))))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; PUBLIC FUNCTIONS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (register-loop)
  (let ((caller tx-sender))
    (if (loop-registered? caller)
        (err ERR-ALREADY-REGISTERED)
        (begin
          (map-set registered-loop-users { user: caller } { registered-at: (var-get logical-time) })
          (map-set loop-stats
            { user: caller }
            {
              last-check-height: none,
              accepted-count: u0,
              rejected-count: u0,
              current-streak: u0,
              cooldown-until: none
            })
          (ok caller)))))

;; Attempt a check operation.
;; Returns a response indicating whether the check was accepted or rejected.
(define-public (attempt-check)
  (let ((caller tx-sender)
        (now (tick-time)))
    (try! (ensure-loop-registered caller))
    (let ((stats (load-stats caller)))
      (let ((cooldown (get cooldown-until stats))
            (last-height (get last-check-height stats)))
        (if (and (is-some cooldown)
                 (<= now (unwrap-panic cooldown)))
            ;; too soon, reject and increment rejected counter
            (let ((updated
                    {
                      last-check-height: last-height,
                      accepted-count: (get accepted-count stats),
                      rejected-count: (+ (get rejected-count stats) u1),
                      current-streak: u0,
                      cooldown-until: cooldown
                    }))
              (begin
                (save-stats caller updated)
                (err ERR-TOO-SOON)))
            ;; okay, accept and potentially escalate
            (let ((next-cooldown (compute-next-cooldown last-height (+ (get current-streak stats) u1)))
                  (updated
                    {
                      last-check-height: (some now),
                      accepted-count: (+ (get accepted-count stats) u1),
                      rejected-count: (get rejected-count stats),
                      current-streak: (+ (get current-streak stats) u1),
                      cooldown-until: next-cooldown
                    }))
              (begin
                (save-stats caller updated)
                (ok { accepted-at: now, cooldown-until: next-cooldown }))))))))

;; Intentional reset to break the loop and remove escalating cooldown.
(define-public (reset-loop)
  (let ((caller tx-sender))
    (begin
      (try! (ensure-loop-registered caller))
      (let ((stats (load-stats caller)))
        (let
          (
            (reset
              {
                last-check-height: (get last-check-height stats),
                accepted-count: (get accepted-count stats),
                rejected-count: (get rejected-count stats),
                current-streak: u0,
                cooldown-until: none
              })
          )
          (save-stats caller reset)
          (ok true))))))

;; Update global configuration with bounds checking.
(define-public (configure
  (new-base-interval uint)
  (new-threshold uint)
  (new-multiplier uint))
  (begin
    (if (or
          (< new-base-interval MIN-BASE-INTERVAL)
          (> new-base-interval MAX-BASE-INTERVAL)
          (< new-threshold MIN-ESCALATION-THRESHOLD)
          (> new-threshold MAX-ESCALATION-THRESHOLD)
          (< new-multiplier MIN-COOLDOWN-MULTIPLIER)
          (> new-multiplier MAX-COOLDOWN-MULTIPLIER))
        (err ERR-BAD-CONFIG)
        (begin
          (var-set base-interval new-base-interval)
          (var-set escalation-threshold new-threshold)
          (var-set cooldown-multiplier new-multiplier)
          (ok true)))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; READ-ONLY VIEWS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (get-config)
  {
    base-interval: (var-get base-interval),
    escalation-threshold: (var-get escalation-threshold),
    cooldown-multiplier: (var-get cooldown-multiplier)
  })

(define-read-only (get-loop-stats (who principal))
  (load-stats who))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; END OF CONTRACT
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
