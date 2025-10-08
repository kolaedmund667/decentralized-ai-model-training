;; Reward Allocation Contract for Decentralized AI Model Training Platform
;; This contract manages token distribution and rewards based on contribution metrics
;; with sophisticated algorithms for fair compensation and incentive alignment.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-INSUFFICIENT-FUNDS (err u201))
(define-constant ERR-INVALID-AMOUNT (err u202))
(define-constant ERR-USER-NOT-FOUND (err u203))
(define-constant ERR-REWARD-ALREADY-CLAIMED (err u204))
(define-constant ERR-INVALID-PERIOD (err u205))
(define-constant ERR-REWARD-POOL-EMPTY (err u206))
(define-constant ERR-CONTRIBUTION-NOT-VERIFIED (err u207))
(define-constant ERR-INVALID-MULTIPLIER (err u208))
(define-constant ERR-DISTRIBUTION-NOT-ACTIVE (err u209))
(define-constant ERR-GOVERNANCE-COOLDOWN (err u210))

;; Reward calculation constants
(define-constant BASE-REWARD-MULTIPLIER u100)
(define-constant QUALITY-BONUS-MULTIPLIER u150)
(define-constant REPUTATION-MULTIPLIER u120)
(define-constant EARLY-CONTRIBUTOR-BONUS u110)
(define-constant COMPUTE-REWARD-RATE u50) ;; tokens per compute hour
(define-constant DATA-REWARD-BASE u1000) ;; base tokens per data contribution
(define-constant MIN-QUALITY-FOR-BONUS u70)
(define-constant MAX-REWARD-PER-CONTRIBUTION u10000)
(define-constant GOVERNANCE-COOLDOWN-PERIOD u1008) ;; ~1 week in blocks

;; Distribution periods and rates
(define-constant DISTRIBUTION-PERIOD u144) ;; ~24 hours in blocks
(define-constant TOTAL-SUPPLY u100000000) ;; 100M tokens
(define-constant CONTRIBUTOR-SHARE u70) ;; 70% to contributors
(define-constant DEVELOPMENT-SHARE u15) ;; 15% for development
(define-constant GOVERNANCE-SHARE u10) ;; 10% for governance
(define-constant RESERVE-SHARE u5)  ;; 5% reserve

;; Data Variables
(define-data-var total-reward-pool uint u70000000) ;; 70M tokens for contributors
(define-data-var current-distribution-period uint u1)
(define-data-var distribution-active bool true)
(define-data-var total-distributed-rewards uint u0)
(define-data-var reward-rate-adjustment uint u100) ;; Percentage adjustment
(define-data-var governance-last-update uint u0)
(define-data-var development-fund uint u15000000) ;; 15M tokens
(define-data-var governance-fund uint u10000000) ;; 10M tokens
(define-data-var reserve-fund uint u5000000) ;; 5M tokens

;; Data Maps
;; Reward calculations for each contribution
(define-map contribution-rewards
  { contribution-id: uint }
  {
    base-reward: uint,
    quality-bonus: uint,
    reputation-bonus: uint,
    time-bonus: uint,
    total-reward: uint,
    calculated-at: uint,
    claimed: bool,
    claim-deadline: uint
  }
)

;; User reward summaries by period
(define-map user-period-rewards
  { user: principal, period: uint }
  {
    total-contributions: uint,
    data-contributions: uint,
    compute-contributions: uint,
    total-rewards: uint,
    quality-average: uint,
    reputation-at-period: uint,
    rewards-claimed: uint,
    last-claim: uint
  }
)

;; Global reward pool tracking by period
(define-map period-reward-pools
  { period: uint }
  {
    total-allocated: uint,
    total-claimed: uint,
    contributors-count: uint,
    average-reward: uint,
    distribution-completed: bool,
    period-start: uint,
    period-end: uint
  }
)

;; Staking rewards for token holders
(define-map staking-positions
  { user: principal }
  {
    staked-amount: uint,
    stake-start: uint,
    rewards-earned: uint,
    last-claim: uint,
    lock-period: uint,
    multiplier: uint
  }
)

;; Governance voting weights based on contributions
(define-map governance-weights
  { user: principal }
  {
    voting-power: uint,
    contributions-weight: uint,
    stake-weight: uint,
    reputation-weight: uint,
    last-updated: uint
  }
)

;; Reward distribution history for transparency
(define-map distribution-history
  { period: uint, user: principal }
  {
    rewards-allocated: uint,
    rewards-claimed: uint,
    contribution-count: uint,
    quality-score: uint,
    distribution-timestamp: uint
  }
)

;; Public Functions

;; Calculate rewards for a specific contribution
(define-public (calculate-contribution-reward (contribution-id uint) (contributor principal) (contribution-type (string-ascii 20)) (quality-score uint) (data-size uint) (compute-hours uint))
  (let (
    (current-block burn-block-height)
    (current-period (var-get current-distribution-period))
  )
    (asserts! (var-get distribution-active) ERR-DISTRIBUTION-NOT-ACTIVE)
    (asserts! (>= quality-score u1) ERR-INVALID-AMOUNT)
    
    (let (
      (base-reward (calculate-base-reward contribution-type data-size compute-hours))
      (quality-bonus (calculate-quality-bonus base-reward quality-score))
      (reputation-bonus (calculate-reputation-bonus base-reward contributor))
      (time-bonus (calculate-time-bonus base-reward contributor))
      (total-reward (+ base-reward quality-bonus reputation-bonus time-bonus))
      (capped-reward (if (> total-reward MAX-REWARD-PER-CONTRIBUTION) MAX-REWARD-PER-CONTRIBUTION total-reward))
    )
      ;; Store reward calculation
      (map-set contribution-rewards
        { contribution-id: contribution-id }
        {
          base-reward: base-reward,
          quality-bonus: quality-bonus,
          reputation-bonus: reputation-bonus,
          time-bonus: time-bonus,
          total-reward: capped-reward,
          calculated-at: current-block,
          claimed: false,
          claim-deadline: (+ current-block DISTRIBUTION-PERIOD)
        }
      )
      
      ;; Update period tracking
      (update-user-period-rewards contributor current-period capped-reward quality-score)
      
      (ok capped-reward)
    )
  )
)

;; Claim rewards for a specific contribution
(define-public (claim-contribution-reward (contribution-id uint))
  (let (
    (claimer tx-sender)
    (current-block burn-block-height)
    (reward-data (unwrap! (map-get? contribution-rewards { contribution-id: contribution-id }) ERR-USER-NOT-FOUND))
  )
    (asserts! (var-get distribution-active) ERR-DISTRIBUTION-NOT-ACTIVE)
    (asserts! (not (get claimed reward-data)) ERR-REWARD-ALREADY-CLAIMED)
    (asserts! (<= current-block (get claim-deadline reward-data)) ERR-INVALID-PERIOD)
    (asserts! (> (var-get total-reward-pool) (get total-reward reward-data)) ERR-INSUFFICIENT-FUNDS)
    
    ;; Mark as claimed
    (map-set contribution-rewards
      { contribution-id: contribution-id }
      (merge reward-data { claimed: true })
    )
    
    ;; Update pool and distributed amounts
    (var-set total-reward-pool (- (var-get total-reward-pool) (get total-reward reward-data)))
    (var-set total-distributed-rewards (+ (var-get total-distributed-rewards) (get total-reward reward-data)))
    
    ;; Transfer tokens (in a real implementation, this would be a token transfer)
    (ok (get total-reward reward-data))
  )
)

;; Claim all available rewards for a user in a period
(define-public (claim-period-rewards (period uint))
  (let (
    (claimer tx-sender)
    (current-block burn-block-height)
    (user-rewards (unwrap! (map-get? user-period-rewards { user: claimer, period: period }) ERR-USER-NOT-FOUND))
    (unclaimed-rewards (- (get total-rewards user-rewards) (get rewards-claimed user-rewards)))
  )
    (asserts! (var-get distribution-active) ERR-DISTRIBUTION-NOT-ACTIVE)
    (asserts! (> unclaimed-rewards u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (var-get total-reward-pool) unclaimed-rewards) ERR-INSUFFICIENT-FUNDS)
    
    ;; Update user period rewards
    (map-set user-period-rewards
      { user: claimer, period: period }
      (merge user-rewards {
        rewards-claimed: (get total-rewards user-rewards),
        last-claim: current-block
      })
    )
    
    ;; Update global tracking
    (var-set total-reward-pool (- (var-get total-reward-pool) unclaimed-rewards))
    (var-set total-distributed-rewards (+ (var-get total-distributed-rewards) unclaimed-rewards))
    
    (ok unclaimed-rewards)
  )
)

;; Stake tokens for additional rewards
(define-public (stake-tokens (amount uint) (lock-period uint))
  (let (
    (staker tx-sender)
    (current-block burn-block-height)
    (multiplier (calculate-stake-multiplier lock-period))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= multiplier u100) ERR-INVALID-MULTIPLIER)
    
    ;; Create or update staking position
    (map-set staking-positions
      { user: staker }
      {
        staked-amount: amount,
        stake-start: current-block,
        rewards-earned: u0,
        last-claim: current-block,
        lock-period: lock-period,
        multiplier: multiplier
      }
    )
    
    ;; Update governance weights
    (update-governance-weights staker)
    
    (ok amount)
  )
)

;; Administrative function to start new distribution period
(define-public (start-new-period)
  (let (
    (current-block burn-block-height)
    (current-period (var-get current-distribution-period))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    ;; Complete current period
    (finalize-period current-period)
    
    ;; Start new period
    (var-set current-distribution-period (+ current-period u1))
    
    ;; Initialize new period pool
    (map-set period-reward-pools
      { period: (+ current-period u1) }
      {
        total-allocated: u0,
        total-claimed: u0,
        contributors-count: u0,
        average-reward: u0,
        distribution-completed: false,
        period-start: current-block,
        period-end: (+ current-block DISTRIBUTION-PERIOD)
      }
    )
    
    (ok (+ current-period u1))
  )
)

;; Read-Only Functions

;; Get contribution reward details
(define-read-only (get-contribution-reward (contribution-id uint))
  (map-get? contribution-rewards { contribution-id: contribution-id })
)

;; Get user rewards for a specific period
(define-read-only (get-user-period-rewards (user principal) (period uint))
  (map-get? user-period-rewards { user: user, period: period })
)

;; Get period reward pool information
(define-read-only (get-period-reward-pool (period uint))
  (map-get? period-reward-pools { period: period })
)

;; Get user staking position
(define-read-only (get-staking-position (user principal))
  (map-get? staking-positions { user: user })
)

;; Get governance voting weights
(define-read-only (get-governance-weights (user principal))
  (map-get? governance-weights { user: user })
)

;; Get platform reward statistics
(define-read-only (get-platform-reward-stats)
  {
    total-reward-pool: (var-get total-reward-pool),
    current-period: (var-get current-distribution-period),
    distribution-active: (var-get distribution-active),
    total-distributed: (var-get total-distributed-rewards),
    reward-rate-adjustment: (var-get reward-rate-adjustment),
    development-fund: (var-get development-fund),
    governance-fund: (var-get governance-fund),
    reserve-fund: (var-get reserve-fund)
  }
)

;; Calculate potential reward for contribution parameters
(define-read-only (estimate-contribution-reward (contributor principal) (contribution-type (string-ascii 20)) (quality-score uint) (data-size uint) (compute-hours uint))
  (let (
    (base-reward (calculate-base-reward contribution-type data-size compute-hours))
    (quality-bonus (calculate-quality-bonus base-reward quality-score))
    (reputation-bonus (calculate-reputation-bonus base-reward contributor))
    (time-bonus (calculate-time-bonus base-reward contributor))
    (total-reward (+ base-reward quality-bonus reputation-bonus time-bonus))
  )
    {
      base-reward: base-reward,
      quality-bonus: quality-bonus,
      reputation-bonus: reputation-bonus,
      time-bonus: time-bonus,
      estimated-total: (if (> total-reward MAX-REWARD-PER-CONTRIBUTION) MAX-REWARD-PER-CONTRIBUTION total-reward)
    }
  )
)

;; Private Functions

;; Calculate base reward based on contribution type and size
(define-private (calculate-base-reward (contribution-type (string-ascii 20)) (data-size uint) (compute-hours uint))
  (if (is-eq contribution-type "data")
    (+ DATA-REWARD-BASE (* data-size u10)) ;; Base + size multiplier
    (* compute-hours COMPUTE-REWARD-RATE) ;; Hours * rate
  )
)

;; Calculate quality bonus based on quality score
(define-private (calculate-quality-bonus (base-reward uint) (quality-score uint))
  (if (>= quality-score MIN-QUALITY-FOR-BONUS)
    (* base-reward (/ (* quality-score QUALITY-BONUS-MULTIPLIER) (* u100 u100)))
    u0
  )
)

;; Calculate reputation bonus (placeholder - would integrate with contribution contract)
(define-private (calculate-reputation-bonus (base-reward uint) (contributor principal))
  ;; Simplified calculation - in real implementation would call contribution contract
  (* base-reward (/ REPUTATION-MULTIPLIER u100))
)

;; Calculate time bonus for early contributors
(define-private (calculate-time-bonus (base-reward uint) (contributor principal))
  ;; Simplified - would check contributor registration time
  (* base-reward (/ EARLY-CONTRIBUTOR-BONUS u100))
)

;; Calculate staking multiplier based on lock period
(define-private (calculate-stake-multiplier (lock-period uint))
  (+ u100 (/ lock-period u144)) ;; 1% bonus per day locked
)

;; Update user period rewards tracking
(define-private (update-user-period-rewards (user principal) (period uint) (reward-amount uint) (quality-score uint))
  (let (
    (current-data (default-to
      {
        total-contributions: u0,
        data-contributions: u0,
        compute-contributions: u0,
        total-rewards: u0,
        quality-average: u0,
        reputation-at-period: u50,
        rewards-claimed: u0,
        last-claim: u0
      }
      (map-get? user-period-rewards { user: user, period: period })
    ))
  )
    (map-set user-period-rewards
      { user: user, period: period }
      {
        total-contributions: (+ (get total-contributions current-data) u1),
        data-contributions: (get data-contributions current-data),
        compute-contributions: (get compute-contributions current-data),
        total-rewards: (+ (get total-rewards current-data) reward-amount),
        quality-average: (/ (+ (* (get quality-average current-data) (get total-contributions current-data)) quality-score) (+ (get total-contributions current-data) u1)),
        reputation-at-period: (get reputation-at-period current-data),
        rewards-claimed: (get rewards-claimed current-data),
        last-claim: (get last-claim current-data)
      }
    )
  )
)

;; Update governance weights based on contributions and stake
(define-private (update-governance-weights (user principal))
  (let (
    (current-block burn-block-height)
    (stake-data (map-get? staking-positions { user: user }))
    (stake-weight (match stake-data position (get staked-amount position) u0))
  )
    (map-set governance-weights
      { user: user }
      {
        voting-power: (+ stake-weight u100), ;; Simplified calculation
        contributions-weight: u100, ;; Would integrate with contribution contract
        stake-weight: stake-weight,
        reputation-weight: u50, ;; Would get from contribution contract
        last-updated: current-block
      }
    )
  )
)

;; Finalize rewards for a completed period
(define-private (finalize-period (period uint))
  (let (
    (period-data (unwrap-panic (map-get? period-reward-pools { period: period })))
  )
    (map-set period-reward-pools
      { period: period }
      (merge period-data {
        distribution-completed: true,
        period-end: burn-block-height
      })
    )
  )
)

