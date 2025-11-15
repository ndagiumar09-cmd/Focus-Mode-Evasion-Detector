;; title: alt-tab-reflex-index
;; summary: Scores muscle memory for distraction shortcuts by tracking switch events.
;; description: Self-contained contract that records focus-preserving and distraction-leaning
;;              context switches per user and derives a reflex index.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; CONSTANTS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-NOT-REGISTERED u100)
(define-constant ERR-ALREADY-REGISTERED u101)
(define-constant ERR-BAD-WEIGHT u102)

;; Weight range for distraction intensity; kept simple and bounded.
(define-constant MIN-WEIGHT u0)
(define-constant MAX-WEIGHT u10)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; DATA STRUCTURES
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Per-user statistics for switch behaviour.
(define-data-var total-switches uint u0)
(define-data-var total-distraction-weight uint u0)

;; Simple logical time used to anchor sessions and events without relying on
;; chain-specific block height functions.
(define-data-var logical-time uint u0)

;; Each principal maintains their own session statistics.
(define-map user-stats
  { user: principal }
  {
    total: uint,
    distraction-weight: uint,
    last-switch-height: (optional uint),
    last-session-anchor: (optional uint)
  })

;; Registration map to ensure explicit opt-in.
(define-map registered-users
  { user: principal }
  { registered-at: uint })

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; INTERNAL HELPERS (PRIVATE)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-private (is-registered (who principal))
  (is-some (map-get? registered-users { user: who })))

(define-private (assert-registered (who principal))
  (if (is-registered who)
      (ok true)
      (err ERR-NOT-REGISTERED)))

(define-private (clamp-weight (weight uint))
  (if (< weight MIN-WEIGHT)
      MIN-WEIGHT
      (if (> weight MAX-WEIGHT)
          MAX-WEIGHT
          weight)))

;; Advances the logical clock and returns the new value.
(define-private (tick-time)
  (begin
    (var-set logical-time (+ (var-get logical-time) u1))
    (var-get logical-time)))

(define-private (update-global-counters (delta-total uint) (delta-weight uint))
  (begin
    (var-set total-switches (+ (var-get total-switches) delta-total))
    (var-set total-distraction-weight (+ (var-get total-distraction-weight) delta-weight))
    true))

(define-private (load-user-stats (who principal))
  (default-to
    {
      total: u0,
      distraction-weight: u0,
      last-switch-height: none,
      last-session-anchor: none
    }
    (map-get? user-stats { user: who })))

(define-private (save-user-stats (who principal)
  (stats { total: uint, distraction-weight: uint, last-switch-height: (optional uint), last-session-anchor: (optional uint) }))
  (begin
    (map-set user-stats { user: who } stats)
    true))

(define-private (update-user-stats
  (who principal)
  (delta-total uint)
  (delta-weight uint)
  (anchor? (optional uint))
  (at-time uint))
  (let
    (
      (stats (load-user-stats who))
      (next-anchor (if (is-some anchor?) anchor? (get last-session-anchor stats)))
    )
    (save-user-stats
      who
      {
        total: (+ (get total stats) delta-total),
        distraction-weight: (+ (get distraction-weight stats) delta-weight),
        last-switch-height: (some at-time),
        last-session-anchor: next-anchor
      })))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; PUBLIC FUNCTIONS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; A user must explicitly register before recording any events.
(define-public (register)
  (let ((caller tx-sender))
    (if (is-registered caller)
        (err ERR-ALREADY-REGISTERED)
        (let ((now (tick-time)))
          (map-set registered-users { user: caller } { registered-at: now })
          (map-set user-stats
            { user: caller }
            {
              total: u0,
              distraction-weight: u0,
              last-switch-height: none,
              last-session-anchor: (some now)
            })
          (ok caller)))))

;; Record a switch event with an associated distraction weight.
;;
;; - weight u0 represents a neutral / work-preserving switch.
;; - higher weights (up to MAX-WEIGHT) represent more distraction-like switches.
(define-public (record-switch (weight uint) (anchor-session bool))
  (let ((caller tx-sender)
        (now (tick-time)))
    (begin
      (try! (assert-registered caller))
      (let ((clamped (clamp-weight weight)))
        (update-global-counters u1 clamped)
        (update-user-stats
          caller
          u1
          clamped
          (if anchor-session (some now) none)
          now)
        (ok { user: caller, weight: clamped, at-time: now })))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; READ-ONLY VIEWS
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Returns global statistics across all users.
(define-read-only (get-global-stats)
  {
    total-switches: (var-get total-switches),
    total-distraction-weight: (var-get total-distraction-weight)
  })

;; Returns per-user statistics.
(define-read-only (get-user-stats (who principal))
  (default-to
    {
      total: u0,
      distraction-weight: u0,
      last-switch-height: none,
      last-session-anchor: none
    }
    (map-get? user-stats { user: who })))

;; Derive a reflex index for a user.
;; The formula is intentionally simple:
;;   index = floor( (distraction-weight * 100) / max(total, 1) )
;;
;; This yields a uint from 0 to roughly MAX-WEIGHT * 100.
(define-read-only (get-reflex-index (who principal))
  (let
    (
      (stats (get-user-stats who))
      (total (get total stats))
      (weight (get distraction-weight stats))
      (denominator (if (> total u0) total u1))
    )
    (/ (* weight u100) denominator)))

;; Provide a combined snapshot convenient for dashboards.
(define-read-only (get-user-snapshot (who principal))
  (let ((stats (get-user-stats who)))
    {
      total: (get total stats),
      distraction-weight: (get distraction-weight stats),
      last-switch-height: (get last-switch-height stats),
      last-session-anchor: (get last-session-anchor stats),
      reflex-index: (get-reflex-index who)
    }))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; END OF CONTRACT
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
