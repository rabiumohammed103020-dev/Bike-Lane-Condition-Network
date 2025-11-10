;; Condition Oracle Contract
;; Aggregate pothole, debris, and hazard reports from riders and sensors

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-severity (err u202))
(define-constant err-already-verified (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-invalid-report (err u205))

;; Data Variables
(define-data-var report-nonce uint u0)
(define-data-var total-reports uint u0)
(define-data-var total-verified-reports uint u0)

;; Data Maps
(define-map hazard-reports
  { report-id: uint }
  {
    segment-id: uint,
    hazard-type: (string-ascii 50),
    severity: uint,
    latitude: int,
    longitude: int,
    description: (string-ascii 500),
    reporter: principal,
    reported-at: uint,
    verified: bool,
    verified-by: (optional principal),
    verified-at: uint,
    status: (string-ascii 20)
  }
)

(define-map segment-hazard-count
  { segment-id: uint }
  { count: uint, severe-count: uint }
)

(define-map reporter-stats
  { reporter: principal }
  { total-reports: uint, verified-reports: uint, reputation-score: uint }
)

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

;; Submit hazard report
(define-public (submit-hazard-report
  (segment-id uint)
  (hazard-type (string-ascii 50))
  (severity uint)
  (latitude int)
  (longitude int)
  (description (string-ascii 500))
)
  (let
    (
      (report-id (+ (var-get report-nonce) u1))
      (reporter-info (default-to 
        { total-reports: u0, verified-reports: u0, reputation-score: u0 }
        (map-get? reporter-stats { reporter: tx-sender })
      ))
      (segment-count (default-to
        { count: u0, severe-count: u0 }
        (map-get? segment-hazard-count { segment-id: segment-id })
      ))
    )
    (asserts! (and (>= severity u1) (<= severity u10)) err-invalid-severity)
    (asserts! (and (>= latitude (* -90 1000000)) (<= latitude (* 90 1000000))) err-invalid-report)
    (asserts! (and (>= longitude (* -180 1000000)) (<= longitude (* 180 1000000))) err-invalid-report)
    
    (map-set hazard-reports
      { report-id: report-id }
      {
        segment-id: segment-id,
        hazard-type: hazard-type,
        severity: severity,
        latitude: latitude,
        longitude: longitude,
        description: description,
        reporter: tx-sender,
        reported-at: stacks-block-height,
        verified: false,
        verified-by: none,
        verified-at: u0,
        status: "pending"
      }
    )
    
    (map-set reporter-stats
      { reporter: tx-sender }
      (merge reporter-info { total-reports: (+ (get total-reports reporter-info) u1) })
    )
    
    (map-set segment-hazard-count
      { segment-id: segment-id }
      {
        count: (+ (get count segment-count) u1),
        severe-count: (if (>= severity u7) (+ (get severe-count segment-count) u1) (get severe-count segment-count))
      }
    )
    
    (var-set report-nonce report-id)
    (var-set total-reports (+ (var-get total-reports) u1))
    (ok report-id)
  )
)

;; Verify hazard report
(define-public (verify-report (report-id uint))
  (let
    (
      (report (unwrap! (map-get? hazard-reports { report-id: report-id }) err-not-found))
      (reporter-info (unwrap! (map-get? reporter-stats { reporter: (get reporter report) }) err-not-found))
    )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    (asserts! (not (get verified report)) err-already-verified)
    
    (map-set hazard-reports
      { report-id: report-id }
      (merge report {
        verified: true,
        verified-by: (some tx-sender),
        verified-at: stacks-block-height,
        status: "verified"
      })
    )
    
    (map-set reporter-stats
      { reporter: (get reporter report) }
      (merge reporter-info {
        verified-reports: (+ (get verified-reports reporter-info) u1),
        reputation-score: (+ (get reputation-score reporter-info) u10)
      })
    )
    
    (var-set total-verified-reports (+ (var-get total-verified-reports) u1))
    (ok true)
  )
)

;; Update report status
(define-public (update-report-status (report-id uint) (new-status (string-ascii 20)))
  (let
    (
      (report (unwrap! (map-get? hazard-reports { report-id: report-id }) err-not-found))
    )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    
    (map-set hazard-reports
      { report-id: report-id }
      (merge report { status: new-status })
    )
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-report (report-id uint))
  (map-get? hazard-reports { report-id: report-id })
)

(define-read-only (get-segment-hazard-count (segment-id uint))
  (map-get? segment-hazard-count { segment-id: segment-id })
)

(define-read-only (get-reporter-stats (reporter principal))
  (map-get? reporter-stats { reporter: reporter })
)

(define-read-only (get-total-reports)
  (var-get total-reports)
)

(define-read-only (get-total-verified-reports)
  (var-get total-verified-reports)
)

(define-read-only (calculate-segment-risk-score (segment-id uint))
  (let
    (
      (hazard-count (default-to { count: u0, severe-count: u0 } (map-get? segment-hazard-count { segment-id: segment-id })))
    )
    (+ (* (get count hazard-count) u1) (* (get severe-count hazard-count) u5))
  )
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: condition-oracle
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

