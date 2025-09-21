;; predictive-maintenance-monitor
;; Digital Twin Production Insurance - Predictive Maintenance Monitor Contract
;; IoT sensor integration for equipment health monitoring and maintenance prediction
;; Provides insurance coverage for unexpected equipment failures not predicted by digital twin

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-POLICY (err u201))
(define-constant ERR-POLICY-NOT-FOUND (err u202))
(define-constant ERR-INSUFFICIENT-FUNDS (err u203))
(define-constant ERR-POLICY-EXPIRED (err u204))
(define-constant ERR-INVALID-SENSOR-DATA (err u205))
(define-constant ERR-EQUIPMENT-NOT-FOUND (err u206))
(define-constant ERR-PAYOUT-ALREADY-PROCESSED (err u207))
(define-constant ERR-MAINTENANCE-WINDOW-ACTIVE (err u208))
(define-constant MIN-SENSOR-THRESHOLD u10) ;; Minimum sensor reading threshold
(define-constant MAX-SENSOR-THRESHOLD u1000) ;; Maximum sensor reading threshold
(define-constant PREDICTION-ACCURACY-REQUIRED u80) ;; 80% accuracy required for predictions

;; data vars
(define-data-var next-policy-id uint u1)
(define-data-var next-equipment-id uint u1)
(define-data-var contract-balance uint u0)
(define-data-var total-policies-created uint u0)
(define-data-var total-equipment-monitored uint u0)
(define-data-var total-payouts-made uint u0)
(define-data-var total-payout-amount uint u0)

;; data maps
(define-map maintenance-policies
  uint
  {
    policyholder: principal,
    premium-paid: uint,
    coverage-amount: uint,
    equipment-id: uint,
    prediction-window: uint, ;; blocks for prediction accuracy assessment
    start-block: uint,
    end-block: uint,
    is-active: bool,
    total-predictions: uint,
    failed-predictions: uint,
    payout-processed: bool
  }
)

(define-map equipment-registry
  uint
  {
    equipment-type: (string-ascii 50),
    manufacturer: (string-ascii 50),
    install-date: uint,
    last-maintenance: uint,
    sensor-count: uint,
    is-monitored: bool,
    owner: principal
  }
)

(define-map sensor-readings
  { equipment-id: uint, sensor-id: uint, timestamp: uint }
  {
    temperature: uint,
    vibration: uint,
    pressure: uint,
    rpm: uint,
    voltage: uint,
    is-anomaly: bool
  }
)

(define-map maintenance-predictions
  { equipment-id: uint, prediction-id: uint }
  {
    predicted-failure-block: uint,
    confidence-level: uint,
    maintenance-type: (string-ascii 30),
    prediction-timestamp: uint,
    actual-failure-block: uint,
    is-validated: bool,
    was-accurate: bool
  }
)

(define-map prediction-counters
  uint
  uint
)

(define-map sensor-counters
  uint
  uint
)

(define-map authorized-sensors
  principal
  bool
)

(define-map maintenance-windows
  { equipment-id: uint, window-id: uint }
  {
    start-block: uint,
    end-block: uint,
    maintenance-type: (string-ascii 30),
    is-active: bool
  }
)

;; public functions

;; Register new equipment for monitoring
(define-public (register-equipment (equipment-type (string-ascii 50)) (manufacturer (string-ascii 50)) (sensor-count uint))
  (let
    (
      (equipment-id (var-get next-equipment-id))
    )
    (asserts! (> sensor-count u0) ERR-INVALID-SENSOR-DATA)
    (asserts! (<= sensor-count u20) ERR-INVALID-SENSOR-DATA) ;; Maximum 20 sensors per equipment
    
    (map-set equipment-registry equipment-id {
      equipment-type: equipment-type,
      manufacturer: manufacturer,
      install-date: stacks-block-height,
      last-maintenance: stacks-block-height,
      sensor-count: sensor-count,
      is-monitored: true,
      owner: tx-sender
    })
    
    (map-set sensor-counters equipment-id u0)
    
    (var-set next-equipment-id (+ equipment-id u1))
    (var-set total-equipment-monitored (+ (var-get total-equipment-monitored) u1))
    
    (ok equipment-id)
  )
)

;; Create maintenance insurance policy for equipment
(define-public (create-maintenance-policy (equipment-id uint) (coverage-amount uint) (prediction-window uint) (duration-blocks uint))
  (let
    (
      (policy-id (var-get next-policy-id))
      (equipment (unwrap! (map-get? equipment-registry equipment-id) ERR-EQUIPMENT-NOT-FOUND))
      (premium (calculate-maintenance-premium coverage-amount prediction-window duration-blocks))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get owner equipment)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-monitored equipment) ERR-INVALID-POLICY)
    (asserts! (> coverage-amount u0) ERR-INVALID-POLICY)
    (asserts! (> prediction-window u0) ERR-INVALID-POLICY)
    (asserts! (> duration-blocks u0) ERR-INVALID-POLICY)
    (asserts! (>= (stx-get-balance tx-sender) premium) ERR-INSUFFICIENT-FUNDS)
    
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    (map-set maintenance-policies policy-id {
      policyholder: tx-sender,
      premium-paid: premium,
      coverage-amount: coverage-amount,
      equipment-id: equipment-id,
      prediction-window: prediction-window,
      start-block: current-block,
      end-block: (+ current-block duration-blocks),
      is-active: true,
      total-predictions: u0,
      failed-predictions: u0,
      payout-processed: false
    })
    
    (map-set prediction-counters equipment-id u0)
    
    (var-set next-policy-id (+ policy-id u1))
    (var-set contract-balance (+ (var-get contract-balance) premium))
    (var-set total-policies-created (+ (var-get total-policies-created) u1))
    
    (ok policy-id)
  )
)

;; Submit IoT sensor readings
(define-public (submit-sensor-data (equipment-id uint) (sensor-id uint) (temperature uint) (vibration uint) (pressure uint) (rpm uint) (voltage uint))
  (let
    (
      (equipment (unwrap! (map-get? equipment-registry equipment-id) ERR-EQUIPMENT-NOT-FOUND))
      (timestamp stacks-block-height)
      (is-anomaly (detect-anomaly temperature vibration pressure rpm voltage))
    )
    (asserts! (default-to false (map-get? authorized-sensors tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-monitored equipment) ERR-INVALID-SENSOR-DATA)
    (asserts! (<= sensor-id (get sensor-count equipment)) ERR-INVALID-SENSOR-DATA)
    
    (map-set sensor-readings
      { equipment-id: equipment-id, sensor-id: sensor-id, timestamp: timestamp }
      {
        temperature: temperature,
        vibration: vibration,
        pressure: pressure,
        rpm: rpm,
        voltage: voltage,
        is-anomaly: is-anomaly
      }
    )
    
    ;; Update sensor counter
    (let
      ((current-count (default-to u0 (map-get? sensor-counters equipment-id))))
      (map-set sensor-counters equipment-id (+ current-count u1))
    )
    
    (ok { sensor-id: sensor-id, anomaly-detected: is-anomaly })
  )
)

;; Submit maintenance prediction
(define-public (submit-maintenance-prediction (equipment-id uint) (predicted-failure-block uint) (confidence-level uint) (maintenance-type (string-ascii 30)))
  (let
    (
      (equipment (unwrap! (map-get? equipment-registry equipment-id) ERR-EQUIPMENT-NOT-FOUND))
      (prediction-count (default-to u0 (map-get? prediction-counters equipment-id)))
      (new-prediction-id (+ prediction-count u1))
    )
    (asserts! (is-eq tx-sender (get owner equipment)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-monitored equipment) ERR-INVALID-POLICY)
    (asserts! (> predicted-failure-block stacks-block-height) ERR-INVALID-SENSOR-DATA)
    (asserts! (and (>= confidence-level u50) (<= confidence-level u100)) ERR-INVALID-SENSOR-DATA)
    
    (map-set maintenance-predictions
      { equipment-id: equipment-id, prediction-id: new-prediction-id }
      {
        predicted-failure-block: predicted-failure-block,
        confidence-level: confidence-level,
        maintenance-type: maintenance-type,
        prediction-timestamp: stacks-block-height,
        actual-failure-block: u0,
        is-validated: false,
        was-accurate: false
      }
    )
    
    (map-set prediction-counters equipment-id new-prediction-id)
    
    (ok new-prediction-id)
  )
)

;; Validate maintenance prediction accuracy
(define-public (validate-maintenance-outcome (equipment-id uint) (prediction-id uint) (actual-failure-block uint))
  (let
    (
      (prediction-key { equipment-id: equipment-id, prediction-id: prediction-id })
      (prediction (unwrap! (map-get? maintenance-predictions prediction-key) ERR-INVALID-SENSOR-DATA))
      (equipment (unwrap! (map-get? equipment-registry equipment-id) ERR-EQUIPMENT-NOT-FOUND))
      (prediction-accuracy (calculate-prediction-accuracy (get predicted-failure-block prediction) actual-failure-block (get confidence-level prediction)))
      (was-accurate (>= prediction-accuracy PREDICTION-ACCURACY-REQUIRED))
    )
    (asserts! (is-eq tx-sender (get owner equipment)) ERR-NOT-AUTHORIZED)
    (asserts! (not (get is-validated prediction)) ERR-INVALID-SENSOR-DATA)
    (asserts! (> actual-failure-block (get prediction-timestamp prediction)) ERR-INVALID-SENSOR-DATA)
    
    (map-set maintenance-predictions prediction-key
      (merge prediction {
        actual-failure-block: actual-failure-block,
        is-validated: true,
        was-accurate: was-accurate
      })
    )
    
    ;; Update policy statistics and check for payout eligibility
    (let ((policy-update (update-policy-after-validation equipment-id was-accurate)))
      (ok { accuracy: prediction-accuracy, was-accurate: was-accurate }))
  )
)

;; Claim payout for failed predictions
(define-public (claim-maintenance-payout (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? maintenance-policies policy-id) ERR-POLICY-NOT-FOUND))
      (failure-rate (if (> (get total-predictions policy) u0)
                     (/ (* (get failed-predictions policy) u100) (get total-predictions policy))
                     u0))
    )
    (asserts! (is-eq tx-sender (get policyholder policy)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active policy) ERR-INVALID-POLICY)
    (asserts! (not (get payout-processed policy)) ERR-PAYOUT-ALREADY-PROCESSED)
    (asserts! (> (get total-predictions policy) u5) ERR-INVALID-POLICY) ;; Minimum predictions for claim
    (asserts! (>= failure-rate u20) ERR-INVALID-POLICY) ;; 20% failure rate threshold
    
    (let
      (
        (payout-amount (calculate-payout-amount (get coverage-amount policy) failure-rate))
      )
      (asserts! (>= (var-get contract-balance) payout-amount) ERR-INSUFFICIENT-FUNDS)
      
      (try! (as-contract (stx-transfer? payout-amount tx-sender (get policyholder policy))))
      
      (map-set maintenance-policies policy-id (merge policy { payout-processed: true, is-active: false }))
      
      (var-set contract-balance (- (var-get contract-balance) payout-amount))
      (var-set total-payouts-made (+ (var-get total-payouts-made) u1))
      (var-set total-payout-amount (+ (var-get total-payout-amount) payout-amount))
      
      (ok payout-amount)
    )
  )
)

;; Add authorized sensor
(define-public (add-sensor (sensor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-sensors sensor true)
    (ok true)
  )
)

;; Remove authorized sensor
(define-public (remove-sensor (sensor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-delete authorized-sensors sensor)
    (ok true)
  )
)

;; read only functions

;; Get maintenance policy details
(define-read-only (get-maintenance-policy (policy-id uint))
  (map-get? maintenance-policies policy-id)
)

;; Get equipment details
(define-read-only (get-equipment (equipment-id uint))
  (map-get? equipment-registry equipment-id)
)

;; Get sensor reading
(define-read-only (get-sensor-reading (equipment-id uint) (sensor-id uint) (timestamp uint))
  (map-get? sensor-readings { equipment-id: equipment-id, sensor-id: sensor-id, timestamp: timestamp })
)

;; Get maintenance prediction
(define-read-only (get-maintenance-prediction (equipment-id uint) (prediction-id uint))
  (map-get? maintenance-predictions { equipment-id: equipment-id, prediction-id: prediction-id })
)

;; Get contract statistics
(define-read-only (get-maintenance-contract-stats)
  {
    total-policies: (var-get total-policies-created),
    total-equipment: (var-get total-equipment-monitored),
    total-payouts: (var-get total-payouts-made),
    total-payout-amount: (var-get total-payout-amount),
    contract-balance: (var-get contract-balance)
  }
)

;; Check if sensor is authorized
(define-read-only (is-sensor-authorized (sensor principal))
  (default-to false (map-get? authorized-sensors sensor))
)

;; Calculate maintenance premium
(define-read-only (calculate-maintenance-premium (coverage-amount uint) (prediction-window uint) (duration-blocks uint))
  (let
    (
      (base-premium (/ coverage-amount u8)) ;; 12.5% of coverage as base
      (window-multiplier (/ prediction-window u100)) ;; Prediction window factor
      (duration-multiplier (/ duration-blocks u2000)) ;; Duration factor
    )
    (+ base-premium (+ window-multiplier duration-multiplier))
  )
)

;; private functions

;; Detect sensor anomaly based on readings
(define-private (detect-anomaly (temperature uint) (vibration uint) (pressure uint) (rpm uint) (voltage uint))
  (or
    (or (> temperature u80) (< temperature u10)) ;; Temperature anomaly
    (> vibration u50) ;; High vibration
    (or (> pressure u200) (< pressure u20)) ;; Pressure anomaly
    (or (> rpm u3000) (< rpm u100)) ;; RPM anomaly
    (or (> voltage u250) (< voltage u200)) ;; Voltage anomaly
  )
)

;; Calculate prediction accuracy
(define-private (calculate-prediction-accuracy (predicted-block uint) (actual-block uint) (confidence uint))
  (let
    (
      (block-difference (if (> predicted-block actual-block) (- predicted-block actual-block) (- actual-block predicted-block)))
      (tolerance (/ predicted-block u20)) ;; 5% tolerance
    )
    (if (<= block-difference tolerance)
      confidence ;; Within tolerance, return confidence level
      (if (<= block-difference (* tolerance u2))
        (/ confidence u2) ;; Within 2x tolerance, half confidence
        u0 ;; Outside tolerance, zero accuracy
      )
    )
  )
)

;; Update policy after validation
(define-private (update-policy-after-validation (equipment-id uint) (was-accurate bool))
  (let
    (
      ;; Find active policy for this equipment
      (policy-id u1) ;; Simplified - in real implementation would search for active policy
    )
    (match (map-get? maintenance-policies policy-id)
      policy
      (let
        (
          (updated-policy (merge policy {
            total-predictions: (+ (get total-predictions policy) u1),
            failed-predictions: (if was-accurate (get failed-predictions policy) (+ (get failed-predictions policy) u1))
          }))
        )
        (map-set maintenance-policies policy-id updated-policy)
        (ok true)
      )
      (ok false)
    )
  )
)

;; Calculate payout amount based on failure rate
(define-private (calculate-payout-amount (coverage-amount uint) (failure-rate uint))
  (let
    (
      (base-payout (/ coverage-amount u2)) ;; 50% base payout
      (bonus-payout (/ (* coverage-amount failure-rate) u200)) ;; Additional based on failure rate
    )
    (+ base-payout bonus-payout)
  )
)

