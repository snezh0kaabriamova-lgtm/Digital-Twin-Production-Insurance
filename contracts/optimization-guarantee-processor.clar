;; optimization-guarantee-processor
;; Digital Twin Production Insurance - Optimization Guarantee Processor Contract
;; Automated payouts when digital twin optimization fails to meet efficiency targets
;; Ensures digital twin optimization recommendations achieve specified performance improvements

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-INVALID-GUARANTEE (err u301))
(define-constant ERR-GUARANTEE-NOT-FOUND (err u302))
(define-constant ERR-INSUFFICIENT-FUNDS (err u303))
(define-constant ERR-GUARANTEE-EXPIRED (err u304))
(define-constant ERR-INVALID-METRICS (err u305))
(define-constant ERR-OPTIMIZATION-NOT-FOUND (err u306))
(define-constant ERR-PAYOUT-ALREADY-PROCESSED (err u307))
(define-constant ERR-TARGET-ALREADY-MET (err u308))
(define-constant MIN-EFFICIENCY-TARGET u50) ;; Minimum 50% efficiency improvement target
(define-constant MAX-EFFICIENCY-TARGET u200) ;; Maximum 200% efficiency improvement target
(define-constant MEASUREMENT_PERIOD u144) ;; Default 24 hours in blocks (10min blocks)

;; data vars
(define-data-var next-guarantee-id uint u1)
(define-data-var next-optimization-id uint u1)
(define-data-var contract-balance uint u0)
(define-data-var total-guarantees-created uint u0)
(define-data-var total-optimizations-processed uint u0)
(define-data-var total-payouts-made uint u0)
(define-data-var total-payout-amount uint u0)

;; data maps
(define-map optimization-guarantees
  uint
  {
    manufacturer: principal,
    premium-paid: uint,
    coverage-amount: uint,
    efficiency-target: uint, ;; Percentage improvement expected
    quality-target: uint, ;; Quality improvement expected
    output-target: uint, ;; Output improvement expected
    measurement-period: uint, ;; Blocks to measure performance
    start-block: uint,
    end-block: uint,
    is-active: bool,
    baseline-efficiency: uint,
    baseline-quality: uint,
    baseline-output: uint,
    current-efficiency: uint,
    current-quality: uint,
    current-output: uint,
    payout-processed: bool
  }
)

(define-map optimization-recommendations
  uint
  {
    guarantee-id: uint,
    recommendation-type: (string-ascii 50),
    parameter-adjustments: (string-ascii 200),
    expected-improvement: uint,
    implementation-cost: uint,
    implementation-date: uint,
    is-implemented: bool,
    measured-improvement: uint,
    success-rate: uint
  }
)

(define-map performance-metrics
  { guarantee-id: uint, measurement-id: uint }
  {
    efficiency-score: uint,
    quality-score: uint,
    output-rate: uint,
    energy-consumption: uint,
    waste-reduction: uint,
    measurement-timestamp: uint,
    is-validated: bool
  }
)

(define-map measurement-counters
  uint
  uint
)

(define-map optimization-counters
  uint
  uint
)

(define-map authorized-validators
  principal
  bool
)

(define-map target-achievements
  uint
  {
    efficiency-achieved: bool,
    quality-achieved: bool,
    output-achieved: bool,
    overall-success: bool
  }
)

;; public functions

;; Create optimization guarantee for manufacturing process
(define-public (create-optimization-guarantee 
    (coverage-amount uint) 
    (efficiency-target uint) 
    (quality-target uint) 
    (output-target uint) 
    (measurement-period uint) 
    (duration-blocks uint))
  (let
    (
      (guarantee-id (var-get next-guarantee-id))
      (premium (calculate-optimization-premium coverage-amount efficiency-target quality-target output-target duration-blocks))
      (current-block stacks-block-height)
    )
    (asserts! (and (>= efficiency-target MIN-EFFICIENCY-TARGET) (<= efficiency-target MAX-EFFICIENCY-TARGET)) ERR-INVALID-GUARANTEE)
    (asserts! (and (>= quality-target u100) (<= quality-target u200)) ERR-INVALID-GUARANTEE) ;; 100-200% quality target
    (asserts! (and (>= output-target u100) (<= output-target u300)) ERR-INVALID-GUARANTEE) ;; 100-300% output target
    (asserts! (> coverage-amount u0) ERR-INVALID-GUARANTEE)
    (asserts! (> measurement-period u0) ERR-INVALID-GUARANTEE)
    (asserts! (> duration-blocks u0) ERR-INVALID-GUARANTEE)
    (asserts! (>= (stx-get-balance tx-sender) premium) ERR-INSUFFICIENT-FUNDS)
    
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    (map-set optimization-guarantees guarantee-id {
      manufacturer: tx-sender,
      premium-paid: premium,
      coverage-amount: coverage-amount,
      efficiency-target: efficiency-target,
      quality-target: quality-target,
      output-target: output-target,
      measurement-period: measurement-period,
      start-block: current-block,
      end-block: (+ current-block duration-blocks),
      is-active: true,
      baseline-efficiency: u0,
      baseline-quality: u0,
      baseline-output: u0,
      current-efficiency: u0,
      current-quality: u0,
      current-output: u0,
      payout-processed: false
    })
    
    (map-set measurement-counters guarantee-id u0)
    (map-set optimization-counters guarantee-id u0)
    
    (map-set target-achievements guarantee-id {
      efficiency-achieved: false,
      quality-achieved: false,
      output-achieved: false,
      overall-success: false
    })
    
    (var-set next-guarantee-id (+ guarantee-id u1))
    (var-set contract-balance (+ (var-get contract-balance) premium))
    (var-set total-guarantees-created (+ (var-get total-guarantees-created) u1))
    
    (ok guarantee-id)
  )
)

;; Set baseline performance metrics
(define-public (set-baseline-metrics (guarantee-id uint) (efficiency uint) (quality uint) (output uint))
  (let
    (
      (guarantee (unwrap! (map-get? optimization-guarantees guarantee-id) ERR-GUARANTEE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get manufacturer guarantee)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active guarantee) ERR-INVALID-GUARANTEE)
    (asserts! (is-eq (get baseline-efficiency guarantee) u0) ERR-INVALID-METRICS) ;; Can only set baseline once
    (asserts! (and (> efficiency u0) (> quality u0) (> output u0)) ERR-INVALID-METRICS)
    
    (map-set optimization-guarantees guarantee-id
      (merge guarantee {
        baseline-efficiency: efficiency,
        baseline-quality: quality,
        baseline-output: output
      })
    )
    
    (ok true)
  )
)

;; Submit optimization recommendation
(define-public (submit-optimization-recommendation 
    (guarantee-id uint) 
    (recommendation-type (string-ascii 50)) 
    (parameter-adjustments (string-ascii 200)) 
    (expected-improvement uint) 
    (implementation-cost uint))
  (let
    (
      (guarantee (unwrap! (map-get? optimization-guarantees guarantee-id) ERR-GUARANTEE-NOT-FOUND))
      (optimization-count (default-to u0 (map-get? optimization-counters guarantee-id)))
      (new-optimization-id (+ optimization-count u1))
    )
    (asserts! (is-eq tx-sender (get manufacturer guarantee)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active guarantee) ERR-INVALID-GUARANTEE)
    (asserts! (<= stacks-block-height (get end-block guarantee)) ERR-GUARANTEE-EXPIRED)
    (asserts! (> expected-improvement u0) ERR-INVALID-METRICS)
    
    (map-set optimization-recommendations new-optimization-id {
      guarantee-id: guarantee-id,
      recommendation-type: recommendation-type,
      parameter-adjustments: parameter-adjustments,
      expected-improvement: expected-improvement,
      implementation-cost: implementation-cost,
      implementation-date: stacks-block-height,
      is-implemented: false,
      measured-improvement: u0,
      success-rate: u0
    })
    
    (map-set optimization-counters guarantee-id new-optimization-id)
    (var-set total-optimizations-processed (+ (var-get total-optimizations-processed) u1))
    
    (ok new-optimization-id)
  )
)

;; Submit performance measurements after optimization
(define-public (submit-performance-metrics 
    (guarantee-id uint) 
    (efficiency-score uint) 
    (quality-score uint) 
    (output-rate uint) 
    (energy-consumption uint) 
    (waste-reduction uint))
  (let
    (
      (guarantee (unwrap! (map-get? optimization-guarantees guarantee-id) ERR-GUARANTEE-NOT-FOUND))
      (measurement-count (default-to u0 (map-get? measurement-counters guarantee-id)))
      (new-measurement-id (+ measurement-count u1))
    )
    (asserts! (default-to false (map-get? authorized-validators tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active guarantee) ERR-INVALID-GUARANTEE)
    (asserts! (> (get baseline-efficiency guarantee) u0) ERR-INVALID-METRICS) ;; Baseline must be set
    
    (map-set performance-metrics
      { guarantee-id: guarantee-id, measurement-id: new-measurement-id }
      {
        efficiency-score: efficiency-score,
        quality-score: quality-score,
        output-rate: output-rate,
        energy-consumption: energy-consumption,
        waste-reduction: waste-reduction,
        measurement-timestamp: stacks-block-height,
        is-validated: true
      }
    )
    
    (map-set measurement-counters guarantee-id new-measurement-id)
    
    ;; Update current performance in guarantee
    (map-set optimization-guarantees guarantee-id
      (merge guarantee {
        current-efficiency: efficiency-score,
        current-quality: quality-score,
        current-output: output-rate
      })
    )
    
    ;; Check if targets are achieved
    (try! (evaluate-target-achievement guarantee-id))
    
    (ok new-measurement-id)
  )
)

;; Claim payout if optimization targets are not met
(define-public (claim-optimization-payout (guarantee-id uint))
  (let
    (
      (guarantee (unwrap! (map-get? optimization-guarantees guarantee-id) ERR-GUARANTEE-NOT-FOUND))
      (achievements (unwrap! (map-get? target-achievements guarantee-id) ERR-GUARANTEE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get manufacturer guarantee)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active guarantee) ERR-INVALID-GUARANTEE)
    (asserts! (not (get payout-processed guarantee)) ERR-PAYOUT-ALREADY-PROCESSED)
    (asserts! (> (get current-efficiency guarantee) u0) ERR-INVALID-METRICS) ;; Must have measurements
    (asserts! (>= stacks-block-height (+ (get start-block guarantee) (get measurement-period guarantee))) ERR-GUARANTEE-EXPIRED)
    (asserts! (not (get overall-success achievements)) ERR-TARGET-ALREADY-MET)
    
    (let
      (
        (payout-amount (calculate-optimization-payout 
                        (get coverage-amount guarantee) 
                        (get efficiency-target guarantee) (get current-efficiency guarantee) (get baseline-efficiency guarantee)
                        (get quality-target guarantee) (get current-quality guarantee) (get baseline-quality guarantee)
                        (get output-target guarantee) (get current-output guarantee) (get baseline-output guarantee)))
      )
      (asserts! (>= (var-get contract-balance) payout-amount) ERR-INSUFFICIENT-FUNDS)
      
      (try! (as-contract (stx-transfer? payout-amount tx-sender (get manufacturer guarantee))))
      
      (map-set optimization-guarantees guarantee-id (merge guarantee { payout-processed: true, is-active: false }))
      
      (var-set contract-balance (- (var-get contract-balance) payout-amount))
      (var-set total-payouts-made (+ (var-get total-payouts-made) u1))
      (var-set total-payout-amount (+ (var-get total-payout-amount) payout-amount))
      
      (ok payout-amount)
    )
  )
)

;; Add authorized validator
(define-public (add-validator (validator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-validators validator true)
    (ok true)
  )
)

;; Remove authorized validator
(define-public (remove-validator (validator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-delete authorized-validators validator)
    (ok true)
  )
)

;; read only functions

;; Get optimization guarantee details
(define-read-only (get-optimization-guarantee (guarantee-id uint))
  (map-get? optimization-guarantees guarantee-id)
)

;; Get optimization recommendation
(define-read-only (get-optimization-recommendation (optimization-id uint))
  (map-get? optimization-recommendations optimization-id)
)

;; Get performance metrics
(define-read-only (get-performance-metrics (guarantee-id uint) (measurement-id uint))
  (map-get? performance-metrics { guarantee-id: guarantee-id, measurement-id: measurement-id })
)

;; Get target achievements
(define-read-only (get-target-achievements (guarantee-id uint))
  (map-get? target-achievements guarantee-id)
)

;; Get contract statistics
(define-read-only (get-optimization-contract-stats)
  {
    total-guarantees: (var-get total-guarantees-created),
    total-optimizations: (var-get total-optimizations-processed),
    total-payouts: (var-get total-payouts-made),
    total-payout-amount: (var-get total-payout-amount),
    contract-balance: (var-get contract-balance)
  }
)

;; Check if validator is authorized
(define-read-only (is-validator-authorized (validator principal))
  (default-to false (map-get? authorized-validators validator))
)

;; Calculate optimization premium
(define-read-only (calculate-optimization-premium 
    (coverage-amount uint) 
    (efficiency-target uint) 
    (quality-target uint) 
    (output-target uint) 
    (duration-blocks uint))
  (let
    (
      (base-premium (/ coverage-amount u6)) ;; ~16.7% of coverage as base
      (efficiency-risk (/ (- efficiency-target u50) u20)) ;; Higher targets = higher risk
      (quality-risk (/ (- quality-target u100) u50)) ;; Quality risk factor
      (output-risk (/ (- output-target u100) u100)) ;; Output risk factor
      (duration-multiplier (/ duration-blocks u1500)) ;; Duration factor
    )
    (+ base-premium (+ efficiency-risk (+ quality-risk (+ output-risk duration-multiplier))))
  )
)

;; private functions

;; Evaluate if optimization targets are achieved
(define-private (evaluate-target-achievement (guarantee-id uint))
  (let
    (
      (guarantee (unwrap! (map-get? optimization-guarantees guarantee-id) ERR-GUARANTEE-NOT-FOUND))
      (efficiency-improvement (if (> (get baseline-efficiency guarantee) u0)
                              (/ (* (- (get current-efficiency guarantee) (get baseline-efficiency guarantee)) u100) (get baseline-efficiency guarantee))
                              u0))
      (quality-improvement (if (> (get baseline-quality guarantee) u0)
                          (/ (* (get current-quality guarantee) u100) (get baseline-quality guarantee))
                          u0))
      (output-improvement (if (> (get baseline-output guarantee) u0)
                         (/ (* (get current-output guarantee) u100) (get baseline-output guarantee))
                         u0))
      (efficiency-achieved (>= efficiency-improvement (get efficiency-target guarantee)))
      (quality-achieved (>= quality-improvement (get quality-target guarantee)))
      (output-achieved (>= output-improvement (get output-target guarantee)))
      (overall-success (and efficiency-achieved (and quality-achieved output-achieved)))
    )
    (map-set target-achievements guarantee-id {
      efficiency-achieved: efficiency-achieved,
      quality-achieved: quality-achieved,
      output-achieved: output-achieved,
      overall-success: overall-success
    })
    (ok overall-success)
  )
)

;; Calculate payout amount based on target failures
(define-private (calculate-optimization-payout 
    (coverage-amount uint)
    (efficiency-target uint) (current-efficiency uint) (baseline-efficiency uint)
    (quality-target uint) (current-quality uint) (baseline-quality uint)
    (output-target uint) (current-output uint) (baseline-output uint))
  (let
    (
      (efficiency-shortfall (calculate-shortfall efficiency-target current-efficiency baseline-efficiency))
      (quality-shortfall (calculate-shortfall quality-target current-quality baseline-quality))
      (output-shortfall (calculate-shortfall output-target current-output baseline-output))
      (total-shortfall (+ efficiency-shortfall (+ quality-shortfall output-shortfall)))
      (shortfall-percentage (/ total-shortfall u3)) ;; Average of three metrics
    )
    (/ (* coverage-amount shortfall-percentage) u100)
  )
)

;; Calculate shortfall percentage for a specific metric
(define-private (calculate-shortfall (target uint) (current uint) (baseline uint))
  (if (and (> baseline u0) (> target u0))
    (let
      (
        (actual-improvement (if (> current baseline)
                            (/ (* (- current baseline) u100) baseline)
                            u0))
        (shortfall (if (> target actual-improvement) (- target actual-improvement) u0))
      )
      (/ (* shortfall u100) target) ;; Percentage of target not achieved
    )
    u0
  )
)

