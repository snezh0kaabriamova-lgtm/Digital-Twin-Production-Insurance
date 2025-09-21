;; simulation-accuracy-validator
;; Digital Twin Production Insurance - Simulation Accuracy Validator Contract
;; Real-time comparison between digital twin predictions and actual manufacturing outcomes
;; Automatically triggers payouts when prediction accuracy falls below insured thresholds

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-POLICY (err u101))
(define-constant ERR-POLICY-NOT-FOUND (err u102))
(define-constant ERR-INSUFFICIENT-FUNDS (err u103))
(define-constant ERR-POLICY-EXPIRED (err u104))
(define-constant ERR-INVALID-PREDICTION (err u105))
(define-constant ERR-INVALID-OUTCOME (err u106))
(define-constant ERR-PAYOUT-ALREADY-PROCESSED (err u107))
(define-constant MIN-ACCURACY-THRESHOLD u50) ;; 50% minimum accuracy threshold
(define-constant MAX-ACCURACY-THRESHOLD u100) ;; 100% maximum accuracy threshold
(define-constant PAYOUT-MULTIPLIER u10000) ;; For decimal precision

;; data vars
(define-data-var next-policy-id uint u1)
(define-data-var contract-balance uint u0)
(define-data-var total-policies-created uint u0)
(define-data-var total-payouts-made uint u0)
(define-data-var total-payout-amount uint u0)

;; data maps
(define-map policies
  uint
  {
    policyholder: principal,
    premium-paid: uint,
    coverage-amount: uint,
    accuracy-threshold: uint,
    start-block: uint,
    end-block: uint,
    is-active: bool,
    total-predictions: uint,
    correct-predictions: uint,
    payout-processed: bool
  }
)

(define-map predictions
  { policy-id: uint, prediction-id: uint }
  {
    predicted-value: uint,
    actual-value: uint,
    timestamp: uint,
    is-validated: bool,
    accuracy-percentage: uint
  }
)

(define-map prediction-counters
  uint
  uint
)

(define-map policy-balances
  uint
  uint
)

(define-map authorized-oracles
  principal
  bool
)

;; public functions

;; Create a new insurance policy for simulation accuracy
(define-public (create-policy (coverage-amount uint) (accuracy-threshold uint) (duration-blocks uint))
  (let
    (
      (policy-id (var-get next-policy-id))
      (premium (calculate-premium coverage-amount accuracy-threshold duration-blocks))
      (current-block stacks-block-height)
    )
    (asserts! (and (>= accuracy-threshold MIN-ACCURACY-THRESHOLD) (<= accuracy-threshold MAX-ACCURACY-THRESHOLD)) ERR-INVALID-POLICY)
    (asserts! (> coverage-amount u0) ERR-INVALID-POLICY)
    (asserts! (> duration-blocks u0) ERR-INVALID-POLICY)
    (asserts! (>= (stx-get-balance tx-sender) premium) ERR-INSUFFICIENT-FUNDS)
    
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    (map-set policies policy-id {
      policyholder: tx-sender,
      premium-paid: premium,
      coverage-amount: coverage-amount,
      accuracy-threshold: accuracy-threshold,
      start-block: current-block,
      end-block: (+ current-block duration-blocks),
      is-active: true,
      total-predictions: u0,
      correct-predictions: u0,
      payout-processed: false
    })
    
    (map-set policy-balances policy-id premium)
    (map-set prediction-counters policy-id u0)
    
    (var-set next-policy-id (+ policy-id u1))
    (var-set contract-balance (+ (var-get contract-balance) premium))
    (var-set total-policies-created (+ (var-get total-policies-created) u1))
    
    (ok policy-id)
  )
)

;; Submit a prediction for validation
(define-public (submit-prediction (policy-id uint) (predicted-value uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) ERR-POLICY-NOT-FOUND))
      (prediction-count (default-to u0 (map-get? prediction-counters policy-id)))
      (new-prediction-id (+ prediction-count u1))
    )
    (asserts! (is-eq tx-sender (get policyholder policy)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active policy) ERR-INVALID-POLICY)
    (asserts! (<= stacks-block-height (get end-block policy)) ERR-POLICY-EXPIRED)
    (asserts! (> predicted-value u0) ERR-INVALID-PREDICTION)
    
    (map-set predictions
      { policy-id: policy-id, prediction-id: new-prediction-id }
      {
        predicted-value: predicted-value,
        actual-value: u0,
        timestamp: stacks-block-height,
        is-validated: false,
        accuracy-percentage: u0
      }
    )
    
    (map-set prediction-counters policy-id new-prediction-id)
    
    (ok new-prediction-id)
  )
)

;; Validate prediction outcome (oracle function)
(define-public (validate-prediction (policy-id uint) (prediction-id uint) (actual-value uint))
  (let
    (
      (prediction-key { policy-id: policy-id, prediction-id: prediction-id })
      (prediction (unwrap! (map-get? predictions prediction-key) ERR-INVALID-PREDICTION))
      (policy (unwrap! (map-get? policies policy-id) ERR-POLICY-NOT-FOUND))
      (accuracy (calculate-accuracy (get predicted-value prediction) actual-value))
      (is-correct (>= accuracy (get accuracy-threshold policy)))
    )
    (asserts! (default-to false (map-get? authorized-oracles tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (not (get is-validated prediction)) ERR-INVALID-PREDICTION)
    (asserts! (> actual-value u0) ERR-INVALID-OUTCOME)
    
    (map-set predictions prediction-key
      (merge prediction {
        actual-value: actual-value,
        is-validated: true,
        accuracy-percentage: accuracy
      })
    )
    
    (let
      (
        (updated-policy (merge policy {
          total-predictions: (+ (get total-predictions policy) u1),
          correct-predictions: (if is-correct (+ (get correct-predictions policy) u1) (get correct-predictions policy))
        }))
      )
      (map-set policies policy-id updated-policy)
      
      ;; Check if policy should trigger payout
      (let ((payout-check (check-and-process-payout policy-id updated-policy)))
        (ok { accuracy: accuracy, is-correct: is-correct }))
    )
  )
)

;; Process payout if accuracy falls below threshold
(define-public (claim-payout (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) ERR-POLICY-NOT-FOUND))
      (current-accuracy (if (> (get total-predictions policy) u0)
                         (/ (* (get correct-predictions policy) u100) (get total-predictions policy))
                         u100))
    )
    (asserts! (is-eq tx-sender (get policyholder policy)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active policy) ERR-INVALID-POLICY)
    (asserts! (not (get payout-processed policy)) ERR-PAYOUT-ALREADY-PROCESSED)
    (asserts! (> (get total-predictions policy) u0) ERR-INVALID-POLICY)
    (asserts! (< current-accuracy (get accuracy-threshold policy)) ERR-INVALID-POLICY)
    
    (let
      (
        (payout-amount (get coverage-amount policy))
        (available-balance (default-to u0 (map-get? policy-balances policy-id)))
      )
      (asserts! (>= available-balance payout-amount) ERR-INSUFFICIENT-FUNDS)
      
      (try! (as-contract (stx-transfer? payout-amount tx-sender (get policyholder policy))))
      
      (map-set policies policy-id (merge policy { payout-processed: true, is-active: false }))
      (map-set policy-balances policy-id (- available-balance payout-amount))
      
      (var-set contract-balance (- (var-get contract-balance) payout-amount))
      (var-set total-payouts-made (+ (var-get total-payouts-made) u1))
      (var-set total-payout-amount (+ (var-get total-payout-amount) payout-amount))
      
      (ok payout-amount)
    )
  )
)

;; Add authorized oracle
(define-public (add-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-oracles oracle true)
    (ok true)
  )
)

;; Remove authorized oracle
(define-public (remove-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-delete authorized-oracles oracle)
    (ok true)
  )
)

;; read only functions

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? policies policy-id)
)

;; Get prediction details
(define-read-only (get-prediction (policy-id uint) (prediction-id uint))
  (map-get? predictions { policy-id: policy-id, prediction-id: prediction-id })
)

;; Get policy accuracy
(define-read-only (get-policy-accuracy (policy-id uint))
  (match (map-get? policies policy-id)
    policy
    (if (> (get total-predictions policy) u0)
      (ok (/ (* (get correct-predictions policy) u100) (get total-predictions policy)))
      (ok u100)
    )
    ERR-POLICY-NOT-FOUND
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-policies: (var-get total-policies-created),
    total-payouts: (var-get total-payouts-made),
    total-payout-amount: (var-get total-payout-amount),
    contract-balance: (var-get contract-balance)
  }
)

;; Check if oracle is authorized
(define-read-only (is-oracle-authorized (oracle principal))
  (default-to false (map-get? authorized-oracles oracle))
)

;; Calculate premium based on coverage and risk factors
(define-read-only (calculate-premium (coverage-amount uint) (accuracy-threshold uint) (duration-blocks uint))
  (let
    (
      (base-premium (/ coverage-amount u10)) ;; 10% of coverage as base
      (risk-multiplier (/ (- MAX-ACCURACY-THRESHOLD accuracy-threshold) u10)) ;; Higher threshold = lower risk
      (duration-multiplier (/ duration-blocks u1000)) ;; Duration factor
    )
    (+ base-premium (+ risk-multiplier duration-multiplier))
  )
)

;; private functions

;; Calculate accuracy percentage between predicted and actual values
(define-private (calculate-accuracy (predicted uint) (actual uint))
  (let
    (
      (difference (if (> predicted actual) (- predicted actual) (- actual predicted)))
      (max-value (if (> predicted actual) predicted actual))
    )
    (if (is-eq max-value u0)
      u100
      (- u100 (/ (* difference u100) max-value))
    )
  )
)

;; Check if policy should trigger payout and process if needed
(define-private (check-and-process-payout (policy-id uint) (policy { policyholder: principal, premium-paid: uint, coverage-amount: uint, accuracy-threshold: uint, start-block: uint, end-block: uint, is-active: bool, total-predictions: uint, correct-predictions: uint, payout-processed: bool }))
  (let
    (
      (current-accuracy (if (> (get total-predictions policy) u0)
                         (/ (* (get correct-predictions policy) u100) (get total-predictions policy))
                         u100))
    )
    (if (and (get is-active policy) 
             (not (get payout-processed policy))
             (>= (get total-predictions policy) u10) ;; Minimum predictions for statistical significance
             (< current-accuracy (get accuracy-threshold policy)))
      (ok true) ;; Payout eligible, but manual claim required
      (ok false)
    )
  )
)

