;; Lane Segment Registry Contract
;; Map bike lanes with surface type, width, and protective features

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-width (err u103))
(define-constant err-invalid-coordinates (err u104))
(define-constant err-unauthorized (err u105))

;; Data Variables
(define-data-var segment-nonce uint u0)
(define-data-var total-segments uint u0)

;; Data Maps
(define-map lane-segments
  { segment-id: uint }
  {
    name: (string-ascii 100),
    surface-type: (string-ascii 50),
    width: uint,
    protective-features: (string-ascii 200),
    latitude: int,
    longitude: int,
    installation-date: uint,
    last-maintenance-date: uint,
    status: (string-ascii 20),
    created-by: principal,
    created-at: uint
  }
)

(define-map segment-maintenance-history
  { segment-id: uint, maintenance-id: uint }
  {
    maintenance-date: uint,
    work-performed: (string-ascii 500),
    performed-by: principal,
    cost: uint
  }
)

(define-map segment-maintenance-count
  { segment-id: uint }
  { count: uint }
)

(define-map authorized-maintainers
  { maintainer: principal }
  { authorized: bool }
)

;; Authorization functions
(define-public (authorize-maintainer (maintainer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-maintainers { maintainer: maintainer } { authorized: true }))
  )
)

(define-public (revoke-maintainer (maintainer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-maintainers { maintainer: maintainer } { authorized: false }))
  )
)

(define-read-only (is-authorized-maintainer (maintainer principal))
  (default-to false (get authorized (map-get? authorized-maintainers { maintainer: maintainer })))
)

;; Register new lane segment
(define-public (register-lane-segment
  (name (string-ascii 100))
  (surface-type (string-ascii 50))
  (width uint)
  (protective-features (string-ascii 200))
  (latitude int)
  (longitude int)
  (installation-date uint)
)
  (let
    (
      (segment-id (+ (var-get segment-nonce) u1))
    )
    (asserts! (> width u0) err-invalid-width)
    (asserts! (and (>= latitude (* -90 1000000)) (<= latitude (* 90 1000000))) err-invalid-coordinates)
    (asserts! (and (>= longitude (* -180 1000000)) (<= longitude (* 180 1000000))) err-invalid-coordinates)
    
    (map-set lane-segments
      { segment-id: segment-id }
      {
        name: name,
        surface-type: surface-type,
        width: width,
        protective-features: protective-features,
        latitude: latitude,
        longitude: longitude,
        installation-date: installation-date,
        last-maintenance-date: u0,
        status: "active",
        created-by: tx-sender,
        created-at: stacks-block-height
      }
    )
    
    (var-set segment-nonce segment-id)
    (var-set total-segments (+ (var-get total-segments) u1))
    (ok segment-id)
  )
)

;; Update lane segment
(define-public (update-lane-segment
  (segment-id uint)
  (surface-type (string-ascii 50))
  (width uint)
  (protective-features (string-ascii 200))
  (status (string-ascii 20))
)
  (let
    (
      (segment (unwrap! (map-get? lane-segments { segment-id: segment-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get created-by segment)) (is-authorized-maintainer tx-sender)) err-unauthorized)
    (asserts! (> width u0) err-invalid-width)
    
    (map-set lane-segments
      { segment-id: segment-id }
      (merge segment {
        surface-type: surface-type,
        width: width,
        protective-features: protective-features,
        status: status
      })
    )
    (ok true)
  )
)

;; Record maintenance
(define-public (record-maintenance
  (segment-id uint)
  (work-performed (string-ascii 500))
  (cost uint)
)
  (let
    (
      (segment (unwrap! (map-get? lane-segments { segment-id: segment-id }) err-not-found))
      (maintenance-count (default-to u0 (get count (map-get? segment-maintenance-count { segment-id: segment-id }))))
      (maintenance-id (+ maintenance-count u1))
    )
    (asserts! (is-authorized-maintainer tx-sender) err-unauthorized)
    
    (map-set segment-maintenance-history
      { segment-id: segment-id, maintenance-id: maintenance-id }
      {
        maintenance-date: stacks-block-height,
        work-performed: work-performed,
        performed-by: tx-sender,
        cost: cost
      }
    )
    
    (map-set segment-maintenance-count
      { segment-id: segment-id }
      { count: maintenance-id }
    )
    
    (map-set lane-segments
      { segment-id: segment-id }
      (merge segment { last-maintenance-date: stacks-block-height })
    )
    
    (ok maintenance-id)
  )
)

;; Read-only functions
(define-read-only (get-segment (segment-id uint))
  (map-get? lane-segments { segment-id: segment-id })
)

(define-read-only (get-maintenance-record (segment-id uint) (maintenance-id uint))
  (map-get? segment-maintenance-history { segment-id: segment-id, maintenance-id: maintenance-id })
)

(define-read-only (get-maintenance-count (segment-id uint))
  (default-to u0 (get count (map-get? segment-maintenance-count { segment-id: segment-id })))
)

(define-read-only (get-total-segments)
  (var-get total-segments)
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: lane-segment-registry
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

