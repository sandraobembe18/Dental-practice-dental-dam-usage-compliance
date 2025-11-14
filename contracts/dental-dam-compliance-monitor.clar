;; title: dental-dam-compliance-monitor
;; version: 1.0.0
;; summary: Infection control platform monitoring dental dam usage compliance
;; description: Track dam usage, monitor compliance, educate providers, document procedures, and ensure treatment standards

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-input (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-already-exists (err u104))

;; Minimum compliance threshold percentage (default 85%)
(define-constant default-compliance-threshold u85)

;; Data Variables
(define-data-var procedure-counter uint u0)
(define-data-var provider-counter uint u0)
(define-data-var training-session-counter uint u0)
(define-data-var compliance-threshold uint default-compliance-threshold)
(define-data-var contract-admin principal contract-owner)

;; Data Maps

;; Procedure records: tracks each dental procedure and dam usage
(define-map procedures
  { procedure-id: uint }
  {
    provider: principal,
    patient-id: (string-ascii 64),
    procedure-type: (string-ascii 100),
    dam-used: bool,
    justification: (string-ascii 256),
    procedure-date: uint,
    recorded-at: uint
  }
)

;; Provider profiles: tracks provider information and metrics
(define-map providers
  { provider: principal }
  {
    provider-id: uint,
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    total-procedures: uint,
    compliant-procedures: uint,
    training-completed: bool,
    competency-verified: bool,
    last-training-date: uint,
    registered-at: uint
  }
)

;; Training sessions: tracks educational activities
(define-map training-sessions
  { session-id: uint }
  {
    provider: principal,
    training-type: (string-ascii 100),
    completion-date: uint,
    score: uint,
    instructor: (string-ascii 100),
    recorded-at: uint
  }
)

;; Competency assessments: tracks provider skill evaluations
(define-map competency-assessments
  { provider: principal, assessment-date: uint }
  {
    evaluator: principal,
    assessment-score: uint,
    skills-verified: bool,
    notes: (string-ascii 256),
    next-assessment-due: uint
  }
)

;; Provider authorization map
(define-map authorized-providers
  { provider: principal }
  { authorized: bool }
)

;; Public Functions

;; Register a new provider
(define-public (register-provider (name (string-ascii 100)) (license-number (string-ascii 50)))
  (let
    (
      (provider-id (+ (var-get provider-counter) u1))
      (provider tx-sender)
    )
    (asserts! (is-none (map-get? providers { provider: provider })) err-already-exists)
    (map-set providers
      { provider: provider }
      {
        provider-id: provider-id,
        name: name,
        license-number: license-number,
        total-procedures: u0,
        compliant-procedures: u0,
        training-completed: false,
        competency-verified: false,
        last-training-date: u0,
        registered-at: block-height
      }
    )
    (map-set authorized-providers { provider: provider } { authorized: true })
    (var-set provider-counter provider-id)
    (ok provider-id)
  )
)

;; Record a dental procedure with dam usage status
(define-public (record-procedure
    (patient-id (string-ascii 64))
    (procedure-type (string-ascii 100))
    (dam-used bool)
    (justification (string-ascii 256))
  )
  (let
    (
      (procedure-id (+ (var-get procedure-counter) u1))
      (provider tx-sender)
      (provider-data (unwrap! (map-get? providers { provider: provider }) err-not-found))
      (new-total (+ (get total-procedures provider-data) u1))
      (new-compliant (if dam-used (+ (get compliant-procedures provider-data) u1) (get compliant-procedures provider-data)))
    )
    (asserts! (is-authorized provider) err-unauthorized)
    (map-set procedures
      { procedure-id: procedure-id }
      {
        provider: provider,
        patient-id: patient-id,
        procedure-type: procedure-type,
        dam-used: dam-used,
        justification: justification,
        procedure-date: block-height,
        recorded-at: block-height
      }
    )
    (map-set providers
      { provider: provider }
      (merge provider-data {
        total-procedures: new-total,
        compliant-procedures: new-compliant
      })
    )
    (var-set procedure-counter procedure-id)
    (ok procedure-id)
  )
)

;; Update provider training status
(define-public (complete-training
    (training-type (string-ascii 100))
    (score uint)
    (instructor (string-ascii 100))
  )
  (let
    (
      (session-id (+ (var-get training-session-counter) u1))
      (provider tx-sender)
      (provider-data (unwrap! (map-get? providers { provider: provider }) err-not-found))
    )
    (asserts! (is-authorized provider) err-unauthorized)
    (asserts! (<= score u100) err-invalid-input)
    (map-set training-sessions
      { session-id: session-id }
      {
        provider: provider,
        training-type: training-type,
        completion-date: block-height,
        score: score,
        instructor: instructor,
        recorded-at: block-height
      }
    )
    (map-set providers
      { provider: provider }
      (merge provider-data {
        training-completed: true,
        last-training-date: block-height
      })
    )
    (var-set training-session-counter session-id)
    (ok session-id)
  )
)

;; Assess provider competency
(define-public (assess-competency
    (provider-to-assess principal)
    (assessment-score uint)
    (skills-verified bool)
    (notes (string-ascii 256))
    (next-due uint)
  )
  (let
    (
      (evaluator tx-sender)
      (provider-data (unwrap! (map-get? providers { provider: provider-to-assess }) err-not-found))
    )
    (asserts! (is-eq evaluator (var-get contract-admin)) err-owner-only)
    (asserts! (<= assessment-score u100) err-invalid-input)
    (map-set competency-assessments
      { provider: provider-to-assess, assessment-date: block-height }
      {
        evaluator: evaluator,
        assessment-score: assessment-score,
        skills-verified: skills-verified,
        notes: notes,
        next-assessment-due: next-due
      }
    )
    (map-set providers
      { provider: provider-to-assess }
      (merge provider-data { competency-verified: skills-verified })
    )
    (ok true)
  )
)

;; Set compliance threshold (admin only)
(define-public (set-compliance-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (and (> new-threshold u0) (<= new-threshold u100)) err-invalid-input)
    (var-set compliance-threshold new-threshold)
    (ok true)
  )
)

;; Update contract admin
(define-public (update-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; Read-Only Functions

;; Get procedure record by ID
(define-read-only (get-procedure (procedure-id uint))
  (map-get? procedures { procedure-id: procedure-id })
)

;; Get provider profile
(define-read-only (get-provider (provider principal))
  (map-get? providers { provider: provider })
)

;; Get training session details
(define-read-only (get-training-session (session-id uint))
  (map-get? training-sessions { session-id: session-id })
)

;; Get competency assessment
(define-read-only (get-competency-assessment (provider principal) (assessment-date uint))
  (map-get? competency-assessments { provider: provider, assessment-date: assessment-date })
)

;; Calculate provider compliance rate (percentage)
(define-read-only (get-provider-compliance-rate (provider principal))
  (match (map-get? providers { provider: provider })
    provider-data
      (let
        (
          (total (get total-procedures provider-data))
          (compliant (get compliant-procedures provider-data))
        )
        (if (is-eq total u0)
          (ok u0)
          (ok (/ (* compliant u100) total))
        )
      )
    err-not-found
  )
)

;; Check if provider meets compliance threshold
(define-read-only (is-provider-compliant (provider principal))
  (match (get-provider-compliance-rate provider)
    rate (ok (>= rate (var-get compliance-threshold)))
    error (err error)
  )
)

;; Get current compliance threshold
(define-read-only (get-compliance-threshold)
  (ok (var-get compliance-threshold))
)

;; Get total procedure count
(define-read-only (get-total-procedures)
  (ok (var-get procedure-counter))
)

;; Get total provider count
(define-read-only (get-total-providers)
  (ok (var-get provider-counter))
)

;; Get contract admin
(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)

;; Private Functions

;; Check if provider is authorized
(define-private (is-authorized (provider principal))
  (default-to false (get authorized (map-get? authorized-providers { provider: provider })))
)
