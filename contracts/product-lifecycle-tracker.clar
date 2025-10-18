;; title: product-lifecycle-tracker
;; Smart contract for tracking product lifecycle in supply chain transparency platform
;; Manages product registration, event recording, quality control, and consumer verification

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PRODUCT_NOT_FOUND (err u101))
(define-constant ERR_PRODUCT_EXISTS (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_EVENT_NOT_FOUND (err u104))
(define-constant ERR_INVALID_TIMESTAMP (err u105))
(define-constant ERR_QUALITY_CHECK_FAILED (err u106))
(define-constant ERR_INSUFFICIENT_PERMISSIONS (err u107))
(define-constant ERR_BATCH_NOT_FOUND (err u108))
(define-constant ERR_INVALID_LOCATION (err u109))

;; Product status constants
(define-constant STATUS_RAW_MATERIAL u1)
(define-constant STATUS_IN_PRODUCTION u2)
(define-constant STATUS_QUALITY_CHECK u3)
(define-constant STATUS_MANUFACTURED u4)
(define-constant STATUS_IN_TRANSIT u5)
(define-constant STATUS_IN_WAREHOUSE u6)
(define-constant STATUS_DISTRIBUTED u7)
(define-constant STATUS_SOLD u8)
(define-constant STATUS_RECALLED u9)
(define-constant STATUS_DISPOSED u10)

;; Event type constants
(define-constant EVENT_CREATED u1)
(define-constant EVENT_PROCESSED u2)
(define-constant EVENT_QUALITY_TESTED u3)
(define-constant EVENT_SHIPPED u4)
(define-constant EVENT_RECEIVED u5)
(define-constant EVENT_STORED u6)
(define-constant EVENT_SOLD u7)
(define-constant EVENT_RECALLED u8)

;; data maps
(define-map products
  { product-id: (string-ascii 30) }
  {
    name: (string-ascii 50),
    category: (string-ascii 30),
    manufacturer: principal,
    batch-id: (string-ascii 25),
    status: uint,
    created-date: uint,
    origin-location: (string-ascii 50),
    current-location: (string-ascii 50),
    current-owner: principal,
    certifications: (list 10 (string-ascii 20)),
    quality-score: uint,
    sustainability-rating: uint,
    total-events: uint,
    recalled: bool,
    consumer-accessible: bool
  }
)

(define-map product-events
  { event-id: uint }
  {
    product-id: (string-ascii 30),
    event-type: uint,
    timestamp: uint,
    location: (string-ascii 50),
    actor: principal,
    description: (string-ascii 100),
    metadata: (optional (string-ascii 200)),
    quality-data: (optional uint),
    temperature: (optional int),
    verified: bool,
    verifier: (optional principal)
  }
)

(define-map batches
  { batch-id: (string-ascii 25) }
  {
    manufacturer: principal,
    production-date: uint,
    expiry-date: (optional uint),
    quantity: uint,
    raw-materials: (list 20 (string-ascii 30)),
    quality-certifications: (list 5 (string-ascii 20)),
    production-location: (string-ascii 50),
    batch-status: uint,
    products-in-batch: uint,
    recall-status: bool
  }
)

(define-map quality-checks
  { check-id: uint }
  {
    product-id: (string-ascii 30),
    inspector: principal,
    check-date: uint,
    check-type: (string-ascii 30),
    parameters-tested: (list 10 (string-ascii 20)),
    results: (list 10 uint),
    passed: bool,
    certification-earned: (optional (string-ascii 20)),
    notes: (optional (string-ascii 200)),
    next-check-due: (optional uint)
  }
)

(define-map authorized-actors
  { actor: principal }
  {
    role: (string-ascii 20),
    permissions: uint,
    authorized-by: principal,
    active: bool,
    specializations: (list 5 (string-ascii 30))
  }
)

(define-map consumer-access
  { access-id: uint }
  {
    product-id: (string-ascii 30),
    consumer: principal,
    access-date: uint,
    verification-method: (string-ascii 20),
    information-level: uint,
    feedback-given: bool,
    rating: (optional uint)
  }
)

(define-map product-locations
  { location-id: uint }
  {
    product-id: (string-ascii 30),
    location: (string-ascii 50),
    arrival-time: uint,
    departure-time: (optional uint),
    custodian: principal,
    storage-conditions: (optional (string-ascii 100)),
    location-verified: bool
  }
)

;; data vars
(define-data-var next-event-id uint u1)
(define-data-var next-check-id uint u1)
(define-data-var next-access-id uint u1)
(define-data-var next-location-id uint u1)
(define-data-var total-products uint u0)
(define-data-var total-events uint u0)
(define-data-var platform-active bool true)

;; private functions
(define-private (is-authorized (actor principal) (required-permission uint))
  (match (map-get? authorized-actors { actor: actor })
    auth-data (and (get active auth-data) (>= (get permissions auth-data) required-permission))
    false
  )
)

(define-private (is-valid-status (status uint))
  (and (>= status u1) (<= status u10))
)

(define-private (is-valid-event-type (event-type uint))
  (and (>= event-type u1) (<= event-type u8))
)

(define-private (calculate-quality-score (test-results (list 10 uint)))
  (let (
    (total-score (fold + test-results u0))
    (num-tests (len test-results))
  )
    (if (> num-tests u0)
      (/ total-score num-tests)
      u0
    )
  )
)

(define-private (update-product-location (product-id (string-ascii 30)) (new-location (string-ascii 50)) (custodian principal))
  (let (
    (location-id (var-get next-location-id))
  )
    (map-set product-locations
      { location-id: location-id }
      {
        product-id: product-id,
        location: new-location,
        arrival-time: block-height,
        departure-time: none,
        custodian: custodian,
        storage-conditions: none,
        location-verified: false
      }
    )
    (var-set next-location-id (+ location-id u1))
    (match (map-get? products { product-id: product-id })
      product-data
      (map-set products { product-id: product-id }
        (merge product-data { current-location: new-location, current-owner: custodian })
      )
      false
    )
    true
  )
)

(define-private (increment-event-counters)
  (begin
    (var-set total-events (+ (var-get total-events) u1))
    (var-set next-event-id (+ (var-get next-event-id) u1))
  )
)

;; public functions

;; Authorization management
(define-public (add-authorized-actor (actor principal) (role (string-ascii 20)) (permissions uint) (specializations (list 5 (string-ascii 30))))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-actors
      { actor: actor }
      {
        role: role,
        permissions: permissions,
        authorized-by: tx-sender,
        active: true,
        specializations: specializations
      }
    )
    (ok true)
  )
)

;; Batch management
(define-public (create-batch
  (batch-id (string-ascii 25))
  (production-date uint)
  (expiry-date (optional uint))
  (quantity uint)
  (raw-materials (list 20 (string-ascii 30)))
  (production-location (string-ascii 50))
)
  (begin
    (asserts! (is-authorized tx-sender u3) ERR_UNAUTHORIZED)
    (map-set batches
      { batch-id: batch-id }
      {
        manufacturer: tx-sender,
        production-date: production-date,
        expiry-date: expiry-date,
        quantity: quantity,
        raw-materials: raw-materials,
        quality-certifications: (list),
        production-location: production-location,
        batch-status: STATUS_IN_PRODUCTION,
        products-in-batch: u0,
        recall-status: false
      }
    )
    (ok batch-id)
  )
)

;; Product registration and management
(define-public (register-product
  (product-id (string-ascii 30))
  (name (string-ascii 50))
  (category (string-ascii 30))
  (batch-id (string-ascii 25))
  (origin-location (string-ascii 50))
  (certifications (list 10 (string-ascii 20)))
)
  (begin
    (asserts! (is-authorized tx-sender u3) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? products { product-id: product-id })) ERR_PRODUCT_EXISTS)
    (asserts! (is-some (map-get? batches { batch-id: batch-id })) ERR_BATCH_NOT_FOUND)
    (map-set products
      { product-id: product-id }
      {
        name: name,
        category: category,
        manufacturer: tx-sender,
        batch-id: batch-id,
        status: STATUS_RAW_MATERIAL,
        created-date: block-height,
        origin-location: origin-location,
        current-location: origin-location,
        current-owner: tx-sender,
        certifications: certifications,
        quality-score: u0,
        sustainability-rating: u0,
        total-events: u0,
        recalled: false,
        consumer-accessible: true
      }
    )
    ;; Update batch product count
    (match (map-get? batches { batch-id: batch-id })
      batch-data
      (map-set batches { batch-id: batch-id }
        (merge batch-data { products-in-batch: (+ (get products-in-batch batch-data) u1) })
      )
      true
    )
    (var-set total-products (+ (var-get total-products) u1))
    (ok product-id)
  )
)

(define-public (update-product-status (product-id (string-ascii 30)) (new-status uint))
  (begin
    (asserts! (is-authorized tx-sender u2) ERR_UNAUTHORIZED)
    (asserts! (is-valid-status new-status) ERR_INVALID_STATUS)
    (match (map-get? products { product-id: product-id })
      product-data
      (begin
        (map-set products { product-id: product-id }
          (merge product-data { status: new-status })
        )
        (ok true)
      )
      ERR_PRODUCT_NOT_FOUND
    )
  )
)

;; Event recording
(define-public (record-event
  (product-id (string-ascii 30))
  (event-type uint)
  (location (string-ascii 50))
  (description (string-ascii 100))
  (metadata (optional (string-ascii 200)))
  (quality-data (optional uint))
  (temperature (optional int))
)
  (let (
    (event-id (var-get next-event-id))
  )
    (asserts! (is-authorized tx-sender u2) ERR_UNAUTHORIZED)
    (asserts! (is-valid-event-type event-type) ERR_INVALID_STATUS)
    (asserts! (is-some (map-get? products { product-id: product-id })) ERR_PRODUCT_NOT_FOUND)
    (map-set product-events
      { event-id: event-id }
      {
        product-id: product-id,
        event-type: event-type,
        timestamp: block-height,
        location: location,
        actor: tx-sender,
        description: description,
        metadata: metadata,
        quality-data: quality-data,
        temperature: temperature,
        verified: false,
        verifier: none
      }
    )
    ;; Update product location and event count
    (update-product-location product-id location tx-sender)
    (match (map-get? products { product-id: product-id })
      product-data
      (map-set products { product-id: product-id }
        (merge product-data { total-events: (+ (get total-events product-data) u1) })
      )
      true
    )
    (increment-event-counters)
    (ok event-id)
  )
)

(define-public (verify-event (event-id uint) (verifier-signature (string-ascii 100)))
  (begin
    (asserts! (is-authorized tx-sender u4) ERR_UNAUTHORIZED)
    (match (map-get? product-events { event-id: event-id })
      event-data
      (begin
        (map-set product-events { event-id: event-id }
          (merge event-data { verified: true, verifier: (some tx-sender) })
        )
        (ok true)
      )
      ERR_EVENT_NOT_FOUND
    )
  )
)

;; Quality control
(define-public (conduct-quality-check
  (product-id (string-ascii 30))
  (check-type (string-ascii 30))
  (parameters-tested (list 10 (string-ascii 20)))
  (results (list 10 uint))
  (certification-earned (optional (string-ascii 20)))
  (notes (optional (string-ascii 200)))
)
  (let (
    (check-id (var-get next-check-id))
    (quality-score (calculate-quality-score results))
    (passed (>= quality-score u70))
  )
    (asserts! (is-authorized tx-sender u3) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? products { product-id: product-id })) ERR_PRODUCT_NOT_FOUND)
    (map-set quality-checks
      { check-id: check-id }
      {
        product-id: product-id,
        inspector: tx-sender,
        check-date: block-height,
        check-type: check-type,
        parameters-tested: parameters-tested,
        results: results,
        passed: passed,
        certification-earned: certification-earned,
        notes: notes,
        next-check-due: none
      }
    )
    ;; Update product quality score
    (match (map-get? products { product-id: product-id })
      product-data
      (map-set products { product-id: product-id }
        (merge product-data { quality-score: quality-score })
      )
      true
    )
    (var-set next-check-id (+ check-id u1))
    (if passed
      (ok check-id)
      ERR_QUALITY_CHECK_FAILED
    )
  )
)

;; Transfer ownership
(define-public (transfer-product-ownership (product-id (string-ascii 30)) (new-owner principal) (transfer-location (string-ascii 50)))
  (begin
    (asserts! (is-authorized tx-sender u2) ERR_UNAUTHORIZED)
    (match (map-get? products { product-id: product-id })
      product-data
      (if (is-eq (get current-owner product-data) tx-sender)
        (begin
          (map-set products { product-id: product-id }
            (merge product-data { current-owner: new-owner })
          )
          (update-product-location product-id transfer-location new-owner)
          (ok true)
        )
        ERR_UNAUTHORIZED
      )
      ERR_PRODUCT_NOT_FOUND
    )
  )
)

;; Consumer access
(define-public (consumer-verify-product (product-id (string-ascii 30)) (verification-method (string-ascii 20)))
  (let (
    (access-id (var-get next-access-id))
  )
    (match (map-get? products { product-id: product-id })
      product-data
      (if (get consumer-accessible product-data)
        (begin
          (map-set consumer-access
            { access-id: access-id }
            {
              product-id: product-id,
              consumer: tx-sender,
              access-date: block-height,
              verification-method: verification-method,
              information-level: u3,
              feedback-given: false,
              rating: none
            }
          )
          (var-set next-access-id (+ access-id u1))
          (ok access-id)
        )
        ERR_UNAUTHORIZED
      )
      ERR_PRODUCT_NOT_FOUND
    )
  )
)

(define-public (consumer-rate-product (access-id uint) (rating uint) (feedback (string-ascii 200)))
  (begin
    (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_STATUS)
    (match (map-get? consumer-access { access-id: access-id })
      access-data
      (if (is-eq (get consumer access-data) tx-sender)
        (begin
          (map-set consumer-access { access-id: access-id }
            (merge access-data { rating: (some rating), feedback-given: true })
          )
          (ok true)
        )
        ERR_UNAUTHORIZED
      )
      ERR_EVENT_NOT_FOUND
    )
  )
)

;; Recall management
(define-public (initiate-product-recall (product-id (string-ascii 30)) (reason (string-ascii 200)))
  (begin
    (asserts! (is-authorized tx-sender u5) ERR_UNAUTHORIZED)
    (match (map-get? products { product-id: product-id })
      product-data
      (begin
        (map-set products { product-id: product-id }
          (merge product-data { recalled: true, status: STATUS_RECALLED })
        )
        ;; Record recall event
        (record-event product-id EVENT_RECALLED (get current-location product-data) "Product recalled" (some reason) none none)
      )
      ERR_PRODUCT_NOT_FOUND
    )
  )
)

(define-public (initiate-batch-recall (batch-id (string-ascii 25)) (reason (string-ascii 200)))
  (begin
    (asserts! (is-authorized tx-sender u5) ERR_UNAUTHORIZED)
    (match (map-get? batches { batch-id: batch-id })
      batch-data
      (begin
        (map-set batches { batch-id: batch-id }
          (merge batch-data { recall-status: true })
        )
        (ok true)
      )
      ERR_BATCH_NOT_FOUND
    )
  )
)

;; read only functions
(define-read-only (get-product-info (product-id (string-ascii 30)))
  (map-get? products { product-id: product-id })
)

(define-read-only (get-product-events (product-id (string-ascii 30)))
  (ok (filter check-product-events (list { event-id: u1 } { event-id: u2 } { event-id: u3 } { event-id: u4 } { event-id: u5 })))
)

(define-read-only (check-product-events (event-entry { event-id: uint }))
  (match (map-get? product-events { event-id: (get event-id event-entry) })
    event-data (is-eq (get product-id event-data) "")
    false
  )
)

(define-read-only (get-event-info (event-id uint))
  (map-get? product-events { event-id: event-id })
)

(define-read-only (get-batch-info (batch-id (string-ascii 25)))
  (map-get? batches { batch-id: batch-id })
)

(define-read-only (get-quality-check (check-id uint))
  (map-get? quality-checks { check-id: check-id })
)

(define-read-only (get-consumer-access (access-id uint))
  (map-get? consumer-access { access-id: access-id })
)

(define-read-only (get-product-location-history (product-id (string-ascii 30)))
  ;; Simplified version - in production would return filtered list
  (ok "Location history available")
)

(define-read-only (get-platform-statistics)
  (ok {
    total-products: (var-get total-products),
    total-events: (var-get total-events),
    next-event-id: (var-get next-event-id),
    next-check-id: (var-get next-check-id),
    platform-active: (var-get platform-active)
  })
)

(define-read-only (verify-product-authenticity (product-id (string-ascii 30)))
  (match (map-get? products { product-id: product-id })
    product-data
    (ok {
      exists: true,
      recalled: (get recalled product-data),
      quality-score: (get quality-score product-data),
      certifications: (get certifications product-data),
      manufacturer: (get manufacturer product-data)
    })
    (ok { exists: false, recalled: false, quality-score: u0, certifications: (list), manufacturer: tx-sender })
  )
)
