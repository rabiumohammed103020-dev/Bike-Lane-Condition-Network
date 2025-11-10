;; Safety Inspection Bounties Contract
;; Rewards for geotagged reports with photo or video evidence

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u500))
(define-constant err-not-found (err u501))
(define-constant err-invalid-bounty (err u502))
(define-constant err-already-claimed (err u503))
(define-constant err-insufficient-funds (err u504))
(define-constant err-unauthorized (err u505))
(define-constant err-invalid-quality (err u506))

;; Bounty amounts
(define-constant base-bounty u1000000)
(define-constant photo-bonus u500000)
(define-constant video-bonus u1000000)
(define-constant high-quality-bonus u500000)

;; Data Variables
(define-data-var bounty-nonce uint u0)
(define-data-var submission-nonce uint u0)
(define-data-var total-bounties-posted uint u0)
(define-data-var total-bounties-claimed uint u0)
(define-data-var bounty-pool uint u0)

;; Data Maps
(define-map bounties
  { bounty-id: uint }
  {
    segment-id: uint,
    title: (string-ascii 200),
    description: (string-ascii 500),
    reward-amount: uint,
    created-by: principal,
    created-at: uint,
    status: (string-ascii 20),
    claimed-by: (optional principal),
    claimed-at: uint
  }
)

(define-map submissions
  { submission-id: uint }
  {
    bounty-id: uint,
    submitter: principal,
    segment-id: uint,
    latitude: int,
    longitude: int,
    evidence-hash: (string-ascii 64),
    evidence-type: (string-ascii 20),
    description: (string-ascii 1000),
    quality-score: uint,
    submitted-at: uint,
    reviewed: bool,
    approved: bool,
    reviewer: (optional principal),
    reviewed-at: uint
  }
)

(define-map inspector-reputation
  { inspector: principal }
  {
    total-submissions: uint,
    approved-submissions: uint,
    total-earned: uint,
    reputation-score: uint
  }
)

(define-map authorized-reviewers
  { reviewer: principal }
  { authorized: bool }
)

;; Authorization functions
(define-public (authorize-reviewer (reviewer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-reviewers { reviewer: reviewer } { authorized: true }))
  )
)

(define-public (revoke-reviewer (reviewer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-reviewers { reviewer: reviewer } { authorized: false }))
  )
)

(define-read-only (is-authorized-reviewer (reviewer principal))
  (default-to false (get authorized (map-get? authorized-reviewers { reviewer: reviewer })))
)

;; Post bounty
(define-public (post-bounty
  (segment-id uint)
  (title (string-ascii 200))
  (description (string-ascii 500))
  (reward-amount uint)
)
  (let
    (
      (bounty-id (+ (var-get bounty-nonce) u1))
    )
    (asserts! (> reward-amount u0) err-invalid-bounty)
    
    (map-set bounties
      { bounty-id: bounty-id }
      {
        segment-id: segment-id,
        title: title,
        description: description,
        reward-amount: reward-amount,
        created-by: tx-sender,
        created-at: stacks-block-height,
        status: "open",
        claimed-by: none,
        claimed-at: u0
      }
    )
    
    (var-set bounty-nonce bounty-id)
    (var-set total-bounties-posted (+ (var-get total-bounties-posted) u1))
    (var-set bounty-pool (+ (var-get bounty-pool) reward-amount))
    (ok bounty-id)
  )
)

;; Submit evidence for bounty
(define-public (submit-evidence
  (bounty-id uint)
  (segment-id uint)
  (latitude int)
  (longitude int)
  (evidence-hash (string-ascii 64))
  (evidence-type (string-ascii 20))
  (description (string-ascii 1000))
)
  (let
    (
      (submission-id (+ (var-get submission-nonce) u1))
      (bounty (unwrap! (map-get? bounties { bounty-id: bounty-id }) err-not-found))
      (inspector-stats (default-to
        { total-submissions: u0, approved-submissions: u0, total-earned: u0, reputation-score: u0 }
        (map-get? inspector-reputation { inspector: tx-sender })
      ))
    )
    (asserts! (is-eq (get status bounty) "open") err-already-claimed)
    (asserts! (and (>= latitude (* -90 1000000)) (<= latitude (* 90 1000000))) err-invalid-bounty)
    (asserts! (and (>= longitude (* -180 1000000)) (<= longitude (* 180 1000000))) err-invalid-bounty)
    
    (map-set submissions
      { submission-id: submission-id }
      {
        bounty-id: bounty-id,
        submitter: tx-sender,
        segment-id: segment-id,
        latitude: latitude,
        longitude: longitude,
        evidence-hash: evidence-hash,
        evidence-type: evidence-type,
        description: description,
        quality-score: u0,
        submitted-at: stacks-block-height,
        reviewed: false,
        approved: false,
        reviewer: none,
        reviewed-at: u0
      }
    )
    
    (map-set inspector-reputation
      { inspector: tx-sender }
      (merge inspector-stats { total-submissions: (+ (get total-submissions inspector-stats) u1) })
    )
    
    (var-set submission-nonce submission-id)
    (ok submission-id)
  )
)

;; Review and approve submission
(define-public (review-submission (submission-id uint) (approved bool) (quality-score uint))
  (let
    (
      (submission (unwrap! (map-get? submissions { submission-id: submission-id }) err-not-found))
      (bounty (unwrap! (map-get? bounties { bounty-id: (get bounty-id submission) }) err-not-found))
      (inspector-stats (unwrap! (map-get? inspector-reputation { inspector: (get submitter submission) }) err-not-found))
      (reward (calculate-reward (get reward-amount bounty) (get evidence-type submission) quality-score))
    )
    (asserts! (is-authorized-reviewer tx-sender) err-unauthorized)
    (asserts! (not (get reviewed submission)) err-already-claimed)
    (asserts! (and (>= quality-score u1) (<= quality-score u10)) err-invalid-quality)
    
    (map-set submissions
      { submission-id: submission-id }
      (merge submission {
        reviewed: true,
        approved: approved,
        quality-score: quality-score,
        reviewer: (some tx-sender),
        reviewed-at: stacks-block-height
      })
    )
    
    (if approved
      (begin
        (map-set bounties
          { bounty-id: (get bounty-id submission) }
          (merge bounty {
            status: "claimed",
            claimed-by: (some (get submitter submission)),
            claimed-at: stacks-block-height
          })
        )
        
        (map-set inspector-reputation
          { inspector: (get submitter submission) }
          {
            total-submissions: (get total-submissions inspector-stats),
            approved-submissions: (+ (get approved-submissions inspector-stats) u1),
            total-earned: (+ (get total-earned inspector-stats) reward),
            reputation-score: (+ (get reputation-score inspector-stats) quality-score)
          }
        )
        
        (var-set total-bounties-claimed (+ (var-get total-bounties-claimed) u1))
        (var-set bounty-pool (- (var-get bounty-pool) reward))
        (ok true)
      )
      (ok true)
    )
  )
)

;; Calculate reward based on evidence type and quality
(define-private (calculate-reward (base-amount uint) (evidence-type (string-ascii 20)) (quality-score uint))
  (let
    (
      (type-bonus (if (is-eq evidence-type "video")
                     video-bonus
                     (if (is-eq evidence-type "photo")
                        photo-bonus
                        u0)))
      (quality-bonus (if (>= quality-score u8) high-quality-bonus u0))
    )
    (+ base-amount type-bonus quality-bonus)
  )
)

;; Fund bounty pool
(define-public (fund-pool (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-bounty)
    (var-set bounty-pool (+ (var-get bounty-pool) amount))
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-bounty (bounty-id uint))
  (map-get? bounties { bounty-id: bounty-id })
)

(define-read-only (get-submission (submission-id uint))
  (map-get? submissions { submission-id: submission-id })
)

(define-read-only (get-inspector-reputation (inspector principal))
  (map-get? inspector-reputation { inspector: inspector })
)

(define-read-only (get-total-bounties-posted)
  (var-get total-bounties-posted)
)

(define-read-only (get-total-bounties-claimed)
  (var-get total-bounties-claimed)
)

(define-read-only (get-bounty-pool)
  (var-get bounty-pool)
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: safety-inspection-bounties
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

