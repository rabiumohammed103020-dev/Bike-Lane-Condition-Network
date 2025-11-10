;; Mobility Credit System Contract
;; Issue credits for documented trips that reduce vehicle emissions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-insufficient-balance (err u401))
(define-constant err-invalid-amount (err u402))
(define-constant err-invalid-trip (err u403))
(define-constant err-not-found (err u404))
(define-constant err-unauthorized (err u405))

;; Emission reduction factors (grams CO2 per km)
(define-constant car-emissions-per-km u120)
(define-constant credit-multiplier u10)

;; Data Variables
(define-data-var trip-nonce uint u0)
(define-data-var total-trips uint u0)
(define-data-var total-credits-issued uint u0)
(define-data-var total-emissions-saved uint u0)

;; Data Maps
(define-map user-credits
  { user: principal }
  { balance: uint, earned: uint, redeemed: uint }
)

(define-map trip-records
  { trip-id: uint }
  {
    user: principal,
    distance: uint,
    duration: uint,
    start-segment: uint,
    end-segment: uint,
    timestamp: uint,
    credits-earned: uint,
    emissions-saved: uint,
    verified: bool
  }
)

(define-map user-trip-count
  { user: principal }
  { count: uint }
)

(define-map reward-redemptions
  { redemption-id: uint }
  {
    user: principal,
    credits-spent: uint,
    reward-type: (string-ascii 100),
    timestamp: uint
  }
)

(define-data-var redemption-nonce uint u0)

(define-map authorized-verifiers
  { verifier: principal }
  { authorized: bool }
)

;; Authorization functions
(define-public (authorize-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-verifiers { verifier: verifier } { authorized: true }))
  )
)

(define-public (revoke-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-verifiers { verifier: verifier } { authorized: false }))
  )
)

(define-read-only (is-authorized-verifier (verifier principal))
  (default-to false (get authorized (map-get? authorized-verifiers { verifier: verifier })))
)

;; Record trip and issue credits
(define-public (record-trip
  (distance uint)
  (duration uint)
  (start-segment uint)
  (end-segment uint)
)
  (let
    (
      (trip-id (+ (var-get trip-nonce) u1))
      (emissions-saved (/ (* distance car-emissions-per-km) u1000))
      (credits-earned (/ (* emissions-saved credit-multiplier) u100))
      (user-balance (default-to
        { balance: u0, earned: u0, redeemed: u0 }
        (map-get? user-credits { user: tx-sender })
      ))
      (trip-count (default-to u0 (get count (map-get? user-trip-count { user: tx-sender }))))
    )
    (asserts! (> distance u0) err-invalid-trip)
    (asserts! (> duration u0) err-invalid-trip)
    
    (map-set trip-records
      { trip-id: trip-id }
      {
        user: tx-sender,
        distance: distance,
        duration: duration,
        start-segment: start-segment,
        end-segment: end-segment,
        timestamp: stacks-block-height,
        credits-earned: credits-earned,
        emissions-saved: emissions-saved,
        verified: false
      }
    )
    
    (map-set user-credits
      { user: tx-sender }
      {
        balance: (+ (get balance user-balance) credits-earned),
        earned: (+ (get earned user-balance) credits-earned),
        redeemed: (get redeemed user-balance)
      }
    )
    
    (map-set user-trip-count
      { user: tx-sender }
      { count: (+ trip-count u1) }
    )
    
    (var-set trip-nonce trip-id)
    (var-set total-trips (+ (var-get total-trips) u1))
    (var-set total-credits-issued (+ (var-get total-credits-issued) credits-earned))
    (var-set total-emissions-saved (+ (var-get total-emissions-saved) emissions-saved))
    (ok trip-id)
  )
)

;; Verify trip
(define-public (verify-trip (trip-id uint))
  (let
    (
      (trip (unwrap! (map-get? trip-records { trip-id: trip-id }) err-not-found))
    )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    
    (map-set trip-records
      { trip-id: trip-id }
      (merge trip { verified: true })
    )
    (ok true)
  )
)

;; Redeem credits
(define-public (redeem-credits
  (amount uint)
  (reward-type (string-ascii 100))
)
  (let
    (
      (redemption-id (+ (var-get redemption-nonce) u1))
      (user-balance (unwrap! (map-get? user-credits { user: tx-sender }) err-not-found))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (get balance user-balance) amount) err-insufficient-balance)
    
    (map-set user-credits
      { user: tx-sender }
      {
        balance: (- (get balance user-balance) amount),
        earned: (get earned user-balance),
        redeemed: (+ (get redeemed user-balance) amount)
      }
    )
    
    (map-set reward-redemptions
      { redemption-id: redemption-id }
      {
        user: tx-sender,
        credits-spent: amount,
        reward-type: reward-type,
        timestamp: stacks-block-height
      }
    )
    
    (var-set redemption-nonce redemption-id)
    (ok redemption-id)
  )
)

;; Transfer credits
(define-public (transfer-credits (recipient principal) (amount uint))
  (let
    (
      (sender-balance (unwrap! (map-get? user-credits { user: tx-sender }) err-not-found))
      (recipient-balance (default-to
        { balance: u0, earned: u0, redeemed: u0 }
        (map-get? user-credits { user: recipient })
      ))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (get balance sender-balance) amount) err-insufficient-balance)
    
    (map-set user-credits
      { user: tx-sender }
      (merge sender-balance { balance: (- (get balance sender-balance) amount) })
    )
    
    (map-set user-credits
      { user: recipient }
      (merge recipient-balance { balance: (+ (get balance recipient-balance) amount) })
    )
    
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-user-credits (user principal))
  (map-get? user-credits { user: user })
)

(define-read-only (get-trip-record (trip-id uint))
  (map-get? trip-records { trip-id: trip-id })
)

(define-read-only (get-user-trip-count (user principal))
  (default-to u0 (get count (map-get? user-trip-count { user: user })))
)

(define-read-only (get-redemption (redemption-id uint))
  (map-get? reward-redemptions { redemption-id: redemption-id })
)

(define-read-only (get-total-trips)
  (var-get total-trips)
)

(define-read-only (get-total-credits-issued)
  (var-get total-credits-issued)
)

(define-read-only (get-total-emissions-saved)
  (var-get total-emissions-saved)
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: mobility-credit-system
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

