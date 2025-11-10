;; Repair Prioritization Queue Contract
;; Auto-generate work orders ranked by usage and hazard severity

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-invalid-priority (err u302))
(define-constant err-unauthorized (err u303))
(define-constant err-invalid-status (err u304))

;; Data Variables
(define-data-var work-order-nonce uint u0)
(define-data-var total-work-orders uint u0)
(define-data-var pending-work-orders uint u0)
(define-data-var completed-work-orders uint u0)

;; Data Maps
(define-map work-orders
  { order-id: uint }
  {
    segment-id: uint,
    title: (string-ascii 200),
    description: (string-ascii 1000),
    priority-score: uint,
    hazard-severity: uint,
    usage-factor: uint,
    estimated-cost: uint,
    status: (string-ascii 20),
    created-by: principal,
    created-at: uint,
    assigned-to: (optional principal),
    assigned-at: uint,
    completed-at: uint,
    completion-notes: (string-ascii 500)
  }
)

(define-map segment-work-order-count
  { segment-id: uint }
  { total: uint, pending: uint, completed: uint }
)

(define-map contractor-stats
  { contractor: principal }
  { assigned: uint, completed: uint, avg-completion-time: uint }
)

(define-map authorized-coordinators
  { coordinator: principal }
  { authorized: bool }
)

;; Authorization functions
(define-public (authorize-coordinator (coordinator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-coordinators { coordinator: coordinator } { authorized: true }))
  )
)

(define-public (revoke-coordinator (coordinator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-coordinators { coordinator: coordinator } { authorized: false }))
  )
)

(define-read-only (is-authorized-coordinator (coordinator principal))
  (default-to false (get authorized (map-get? authorized-coordinators { coordinator: coordinator })))
)

;; Create work order
(define-public (create-work-order
  (segment-id uint)
  (title (string-ascii 200))
  (description (string-ascii 1000))
  (hazard-severity uint)
  (usage-factor uint)
  (estimated-cost uint)
)
  (let
    (
      (order-id (+ (var-get work-order-nonce) u1))
      (priority-score (calculate-priority hazard-severity usage-factor))
      (segment-count (default-to
        { total: u0, pending: u0, completed: u0 }
        (map-get? segment-work-order-count { segment-id: segment-id })
      ))
    )
    (asserts! (and (>= hazard-severity u1) (<= hazard-severity u10)) err-invalid-priority)
    (asserts! (and (>= usage-factor u1) (<= usage-factor u10)) err-invalid-priority)
    
    (map-set work-orders
      { order-id: order-id }
      {
        segment-id: segment-id,
        title: title,
        description: description,
        priority-score: priority-score,
        hazard-severity: hazard-severity,
        usage-factor: usage-factor,
        estimated-cost: estimated-cost,
        status: "pending",
        created-by: tx-sender,
        created-at: stacks-block-height,
        assigned-to: none,
        assigned-at: u0,
        completed-at: u0,
        completion-notes: ""
      }
    )
    
    (map-set segment-work-order-count
      { segment-id: segment-id }
      {
        total: (+ (get total segment-count) u1),
        pending: (+ (get pending segment-count) u1),
        completed: (get completed segment-count)
      }
    )
    
    (var-set work-order-nonce order-id)
    (var-set total-work-orders (+ (var-get total-work-orders) u1))
    (var-set pending-work-orders (+ (var-get pending-work-orders) u1))
    (ok order-id)
  )
)

;; Assign work order
(define-public (assign-work-order (order-id uint) (contractor principal))
  (let
    (
      (order (unwrap! (map-get? work-orders { order-id: order-id }) err-not-found))
      (contractor-info (default-to
        { assigned: u0, completed: u0, avg-completion-time: u0 }
        (map-get? contractor-stats { contractor: contractor })
      ))
    )
    (asserts! (is-authorized-coordinator tx-sender) err-unauthorized)
    (asserts! (is-eq (get status order) "pending") err-invalid-status)
    
    (map-set work-orders
      { order-id: order-id }
      (merge order {
        status: "assigned",
        assigned-to: (some contractor),
        assigned-at: stacks-block-height
      })
    )
    
    (map-set contractor-stats
      { contractor: contractor }
      (merge contractor-info { assigned: (+ (get assigned contractor-info) u1) })
    )
    
    (ok true)
  )
)

;; Complete work order
(define-public (complete-work-order (order-id uint) (completion-notes (string-ascii 500)))
  (let
    (
      (order (unwrap! (map-get? work-orders { order-id: order-id }) err-not-found))
      (contractor (unwrap! (get assigned-to order) err-unauthorized))
      (contractor-info (unwrap! (map-get? contractor-stats { contractor: contractor }) err-not-found))
      (segment-count (unwrap! (map-get? segment-work-order-count { segment-id: (get segment-id order) }) err-not-found))
      (completion-time (- stacks-block-height (get assigned-at order)))
    )
    (asserts! (is-eq tx-sender contractor) err-unauthorized)
    (asserts! (is-eq (get status order) "assigned") err-invalid-status)
    
    (map-set work-orders
      { order-id: order-id }
      (merge order {
        status: "completed",
        completed-at: stacks-block-height,
        completion-notes: completion-notes
      })
    )
    
    (map-set contractor-stats
      { contractor: contractor }
      {
        assigned: (get assigned contractor-info),
        completed: (+ (get completed contractor-info) u1),
        avg-completion-time: (/ (+ (* (get avg-completion-time contractor-info) (get completed contractor-info)) completion-time)
                                  (+ (get completed contractor-info) u1))
      }
    )
    
    (map-set segment-work-order-count
      { segment-id: (get segment-id order) }
      {
        total: (get total segment-count),
        pending: (- (get pending segment-count) u1),
        completed: (+ (get completed segment-count) u1)
      }
    )
    
    (var-set pending-work-orders (- (var-get pending-work-orders) u1))
    (var-set completed-work-orders (+ (var-get completed-work-orders) u1))
    (ok true)
  )
)

;; Helper function to calculate priority
(define-private (calculate-priority (hazard-severity uint) (usage-factor uint))
  (+ (* hazard-severity u3) (* usage-factor u2))
)

;; Read-only functions
(define-read-only (get-work-order (order-id uint))
  (map-get? work-orders { order-id: order-id })
)

(define-read-only (get-segment-work-orders (segment-id uint))
  (map-get? segment-work-order-count { segment-id: segment-id })
)

(define-read-only (get-contractor-stats (contractor principal))
  (map-get? contractor-stats { contractor: contractor })
)

(define-read-only (get-total-work-orders)
  (var-get total-work-orders)
)

(define-read-only (get-pending-work-orders)
  (var-get pending-work-orders)
)

(define-read-only (get-completed-work-orders)
  (var-get completed-work-orders)
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: repair-prioritization-queue
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

