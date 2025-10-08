;; Contribution Contract for Decentralized AI Model Training Platform
;; This contract manages user contributions including data and computational resources
;; with comprehensive tracking, verification, and reputation systems.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-INVALID-CONTRIBUTION (err u101))
(define-constant ERR-USER-NOT-FOUND (err u102))
(define-constant ERR-CONTRIBUTION-EXISTS (err u103))
(define-constant ERR-INSUFFICIENT-STAKE (err u104))
(define-constant ERR-INVALID-QUALITY-SCORE (err u105))
(define-constant ERR-CONTRIBUTION-NOT-FOUND (err u106))
(define-constant ERR-ALREADY-VERIFIED (err u107))
(define-constant ERR-VERIFICATION-EXPIRED (err u108))

(define-constant MIN-QUALITY-SCORE u1)
(define-constant MAX-QUALITY-SCORE u100)
(define-constant MIN-STAKE-AMOUNT u1000)
(define-constant VERIFICATION-WINDOW u144) ;; ~24 hours in blocks
(define-constant REPUTATION-DECAY-FACTOR u95) ;; 5% decay per period

;; Data Variables
(define-data-var total-contributions uint u0)
(define-data-var total-contributors uint u0)
(define-data-var contract-active bool true)
(define-data-var minimum-contribution-size uint u1)
(define-data-var verification-threshold uint u3)
(define-data-var governance-token principal 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; Data Maps
;; User registration and profile information
(define-map contributors
  { user: principal }
  {
    registered-at: uint,
    total-data-contributions: uint,
    total-compute-contributions: uint,
    reputation-score: uint,
    stake-amount: uint,
    is-verified: bool,
    last-activity: uint
  }
)

;; Individual contribution records
(define-map contributions
  { contribution-id: uint }
  {
    contributor: principal,
    contribution-type: (string-ascii 20), ;; "data" or "compute"
    data-hash: (optional (buff 32)),
    compute-hours: (optional uint),
    gpu-count: (optional uint),
    cpu-cores: (optional uint),
    quality-score: uint,
    submitted-at: uint,
    verified: bool,
    verification-count: uint,
    verification-deadline: uint,
    metadata: (string-ascii 256)
  }
)

;; Verification tracking for contributions
(define-map verifications
  { contribution-id: uint, verifier: principal }
  {
    verified-at: uint,
    quality-assessment: uint,
    verification-stake: uint,
    verification-valid: bool
  }
)

;; Contributor reputation history
(define-map reputation-history
  { user: principal, period: uint }
  {
    period-contributions: uint,
    quality-average: uint,
    reputation-change: int,
    updated-at: uint
  }
)

;; Contribution statistics by type
(define-map contribution-stats
  { stat-type: (string-ascii 20) }
  {
    count: uint,
    total-size: uint,
    average-quality: uint,
    last-updated: uint
  }
)

;; Public Functions

;; Register a new contributor
(define-public (register-contributor (stake-amount uint))
  (let (
    (user tx-sender)
    (current-block burn-block-height)
  )
    (asserts! (> stake-amount MIN-STAKE-AMOUNT) ERR-INSUFFICIENT-STAKE)
    (asserts! (is-none (map-get? contributors { user: user })) ERR-USER-NOT-FOUND)
    
    ;; Register contributor with initial values
    (map-set contributors
      { user: user }
      {
        registered-at: current-block,
        total-data-contributions: u0,
        total-compute-contributions: u0,
        reputation-score: u50, ;; Start with neutral reputation
        stake-amount: stake-amount,
        is-verified: false,
        last-activity: current-block
      }
    )
    
    ;; Update total contributors count
    (var-set total-contributors (+ (var-get total-contributors) u1))
    
    (ok user)
  )
)

;; Submit a data contribution
(define-public (submit-data-contribution 
  (data-hash (buff 32)) 
  (data-size uint) 
  (metadata (string-ascii 256))
)
  (let (
    (contributor tx-sender)
    (contribution-id (+ (var-get total-contributions) u1))
    (current-block burn-block-height)
    (contributor-data (unwrap! (map-get? contributors { user: contributor }) ERR-USER-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (>= data-size (var-get minimum-contribution-size)) ERR-INVALID-CONTRIBUTION)
    
    ;; Create contribution record
    (map-set contributions
      { contribution-id: contribution-id }
      {
        contributor: contributor,
        contribution-type: "data",
        data-hash: (some data-hash),
        compute-hours: none,
        gpu-count: none,
        cpu-cores: none,
        quality-score: u50, ;; Initial neutral score
        submitted-at: current-block,
        verified: false,
        verification-count: u0,
        verification-deadline: (+ current-block VERIFICATION-WINDOW),
        metadata: metadata
      }
    )
    
    ;; Update contributor stats
    (map-set contributors
      { user: contributor }
      (merge contributor-data {
        total-data-contributions: (+ (get total-data-contributions contributor-data) u1),
        last-activity: current-block
      })
    )
    
    ;; Update global stats
    (var-set total-contributions contribution-id)
    (update-contribution-stats "data" data-size)
    
    (ok contribution-id)
  )
)

;; Submit a compute contribution
(define-public (submit-compute-contribution 
  (compute-hours uint) 
  (gpu-count uint) 
  (cpu-cores uint) 
  (metadata (string-ascii 256))
)
  (let (
    (contributor tx-sender)
    (contribution-id (+ (var-get total-contributions) u1))
    (current-block burn-block-height)
    (contributor-data (unwrap! (map-get? contributors { user: contributor }) ERR-USER-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (> compute-hours u0) ERR-INVALID-CONTRIBUTION)
    
    ;; Create contribution record
    (map-set contributions
      { contribution-id: contribution-id }
      {
        contributor: contributor,
        contribution-type: "compute",
        data-hash: none,
        compute-hours: (some compute-hours),
        gpu-count: (some gpu-count),
        cpu-cores: (some cpu-cores),
        quality-score: u50, ;; Initial neutral score
        submitted-at: current-block,
        verified: false,
        verification-count: u0,
        verification-deadline: (+ current-block VERIFICATION-WINDOW),
        metadata: metadata
      }
    )
    
    ;; Update contributor stats
    (map-set contributors
      { user: contributor }
      (merge contributor-data {
        total-compute-contributions: (+ (get total-compute-contributions contributor-data) u1),
        last-activity: current-block
      })
    )
    
    ;; Update global stats
    (var-set total-contributions contribution-id)
    (update-contribution-stats "compute" compute-hours)
    
    (ok contribution-id)
  )
)

;; Verify a contribution
(define-public (verify-contribution (contribution-id uint) (quality-score uint) (stake-amount uint))
  (let (
    (verifier tx-sender)
    (current-block burn-block-height)
    (contribution (unwrap! (map-get? contributions { contribution-id: contribution-id }) ERR-CONTRIBUTION-NOT-FOUND))
    (verifier-data (unwrap! (map-get? contributors { user: verifier }) ERR-USER-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (not (is-eq verifier (get contributor contribution))) ERR-UNAUTHORIZED)
    (asserts! (and (>= quality-score MIN-QUALITY-SCORE) (<= quality-score MAX-QUALITY-SCORE)) ERR-INVALID-QUALITY-SCORE)
    (asserts! (<= current-block (get verification-deadline contribution)) ERR-VERIFICATION-EXPIRED)
    (asserts! (is-none (map-get? verifications { contribution-id: contribution-id, verifier: verifier })) ERR-ALREADY-VERIFIED)
    (asserts! (>= stake-amount MIN-STAKE-AMOUNT) ERR-INSUFFICIENT-STAKE)
    
    ;; Record verification
    (map-set verifications
      { contribution-id: contribution-id, verifier: verifier }
      {
        verified-at: current-block,
        quality-assessment: quality-score,
        verification-stake: stake-amount,
        verification-valid: true
      }
    )
    
    ;; Update contribution verification count
    (let (
      (new-verification-count (+ (get verification-count contribution) u1))
      (should-mark-verified (>= new-verification-count (var-get verification-threshold)))
    )
      (map-set contributions
        { contribution-id: contribution-id }
        (merge contribution {
          verification-count: new-verification-count,
          verified: should-mark-verified,
          quality-score: (if should-mark-verified quality-score (get quality-score contribution))
        })
      )
      
      ;; Update contributor reputation if verified
      (if should-mark-verified
        (begin
          (update-contributor-reputation (get contributor contribution) quality-score)
          (ok { verified: true, new-quality-score: quality-score })
        )
        (ok { verified: false, new-quality-score: (get quality-score contribution) })
      )
    )
  )
)

;; Read-Only Functions

;; Get contributor information
(define-read-only (get-contributor (user principal))
  (map-get? contributors { user: user })
)

;; Get contribution details
(define-read-only (get-contribution (contribution-id uint))
  (map-get? contributions { contribution-id: contribution-id })
)

;; Get verification details
(define-read-only (get-verification (contribution-id uint) (verifier principal))
  (map-get? verifications { contribution-id: contribution-id, verifier: verifier })
)

;; Get contribution statistics
(define-read-only (get-contribution-stats (stat-type (string-ascii 20)))
  (map-get? contribution-stats { stat-type: stat-type })
)

;; Get total platform statistics
(define-read-only (get-platform-stats)
  {
    total-contributions: (var-get total-contributions),
    total-contributors: (var-get total-contributors),
    contract-active: (var-get contract-active),
    minimum-contribution-size: (var-get minimum-contribution-size),
    verification-threshold: (var-get verification-threshold)
  }
)

;; Check if contribution is verified
(define-read-only (is-contribution-verified (contribution-id uint))
  (match (map-get? contributions { contribution-id: contribution-id })
    contribution (ok (get verified contribution))
    ERR-CONTRIBUTION-NOT-FOUND
  )
)

;; Get contributor reputation score
(define-read-only (get-reputation-score (user principal))
  (match (map-get? contributors { user: user })
    contributor (ok (get reputation-score contributor))
    ERR-USER-NOT-FOUND
  )
)

;; Private Functions

;; Update contribution statistics
(define-private (update-contribution-stats (stat-type (string-ascii 20)) (size uint))
  (let (
    (current-stats (default-to 
      { count: u0, total-size: u0, average-quality: u50, last-updated: u0 }
      (map-get? contribution-stats { stat-type: stat-type })
    ))
  )
    (map-set contribution-stats
      { stat-type: stat-type }
      {
        count: (+ (get count current-stats) u1),
        total-size: (+ (get total-size current-stats) size),
        average-quality: (get average-quality current-stats), ;; Updated separately
        last-updated: burn-block-height
      }
    )
  )
)

;; Update contributor reputation based on quality score
(define-private (update-contributor-reputation (user principal) (quality-score uint))
  (let (
    (contributor (unwrap-panic (map-get? contributors { user: user })))
    (current-reputation (get reputation-score contributor))
    (reputation-adjustment (if (> quality-score u50)
      (/ (* (- quality-score u50) u2) u10) ;; Positive adjustment
      (/ (* (- u50 quality-score) u2) u10)  ;; Negative adjustment
    ))
    (new-reputation (if (> quality-score u50)
      (+ current-reputation reputation-adjustment)
      (- current-reputation reputation-adjustment)
    ))
  )
    (map-set contributors
      { user: user }
      (merge contributor {
        reputation-score: (if (> new-reputation u100) u100 new-reputation)
      })
    )
  )
)

