;; title: environment-variable-excuse-generator
;; version: 1.0.0
;; summary: A smart contract that manages and tracks excuse templates for blaming missing .env files
;; description: Provides a registry of excuses with usage statistics and verification capabilities

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-max-length-exceeded (err u105))

;; Maximum allowed string lengths
(define-constant max-excuse-length u500)
(define-constant max-category-length u50)
(define-constant max-environment-length u50)

;; Data Variables
(define-data-var excuse-counter uint u0)
(define-data-var total-usage-count uint u0)
(define-data-var contract-paused bool false)

;; Data Maps
;; Main excuse storage with comprehensive metadata
(define-map excuses
  { excuse-id: uint }
  {
    excuse-text: (string-ascii 500),
    category: (string-ascii 50),
    severity-level: uint,
    created-by: principal,
    created-at: uint,
    usage-count: uint,
    is-active: bool,
    environment-type: (string-ascii 50)
  }
)

;; Track user submissions and permissions
(define-map user-excuse-count
  { user: principal }
  { count: uint, last-submitted: uint }
)

;; Category statistics tracking
(define-map category-stats
  { category: (string-ascii 50) }
  { total-excuses: uint, total-usage: uint }
)

;; Environment-specific tracking
(define-map environment-failures
  { environment: (string-ascii 50) }
  { failure-count: uint, last-failure: uint }
)

;; Authorized users who can mark excuses as inactive
(define-map authorized-moderators
  { moderator: principal }
  { authorized: bool }
)

;; Private Functions

;; Validate excuse text length
(define-private (is-valid-excuse-length (text (string-ascii 500)))
  (and (> (len text) u0) (<= (len text) max-excuse-length))
)

;; Validate category length
(define-private (is-valid-category (category (string-ascii 50)))
  (and (> (len category) u0) (<= (len category) max-category-length))
)

;; Validate environment type
(define-private (is-valid-environment (env (string-ascii 50)))
  (and (> (len env) u0) (<= (len env) max-environment-length))
)

;; Check if user is authorized moderator
(define-private (is-moderator (user principal))
  (default-to false (get authorized (map-get? authorized-moderators { moderator: user })))
)

;; Update category statistics
(define-private (update-category-stats (category (string-ascii 50)) (increment-usage bool))
  (let
    (
      (current-stats (default-to 
        { total-excuses: u0, total-usage: u0 }
        (map-get? category-stats { category: category })
      ))
    )
    (map-set category-stats
      { category: category }
      {
        total-excuses: (if increment-usage (get total-excuses current-stats) (+ (get total-excuses current-stats) u1)),
        total-usage: (if increment-usage (+ (get total-usage current-stats) u1) (get total-usage current-stats))
      }
    )
  )
)

;; Public Functions

;; Register a new excuse template
(define-public (register-excuse 
  (excuse-text (string-ascii 500))
  (category (string-ascii 50))
  (severity-level uint)
  (environment-type (string-ascii 50))
)
  (let
    (
      (new-id (+ (var-get excuse-counter) u1))
      (current-height stacks-block-height)
      (user-stats (default-to 
        { count: u0, last-submitted: u0 }
        (map-get? user-excuse-count { user: tx-sender })
      ))
    )
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (is-valid-excuse-length excuse-text) err-invalid-input)
    (asserts! (is-valid-category category) err-invalid-input)
    (asserts! (is-valid-environment environment-type) err-invalid-input)
    (asserts! (<= severity-level u10) err-invalid-input)
    
    (map-set excuses
      { excuse-id: new-id }
      {
        excuse-text: excuse-text,
        category: category,
        severity-level: severity-level,
        created-by: tx-sender,
        created-at: current-height,
        usage-count: u0,
        is-active: true,
        environment-type: environment-type
      }
    )
    
    (map-set user-excuse-count
      { user: tx-sender }
      { count: (+ (get count user-stats) u1), last-submitted: current-height }
    )
    
    (update-category-stats category false)
    (var-set excuse-counter new-id)
    (ok new-id)
  )
)

;; Increment usage count for an excuse
(define-public (use-excuse (excuse-id uint))
  (let
    (
      (excuse-data (unwrap! (map-get? excuses { excuse-id: excuse-id }) err-not-found))
    )
    (asserts! (get is-active excuse-data) err-invalid-input)
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    
    (map-set excuses
      { excuse-id: excuse-id }
      (merge excuse-data { usage-count: (+ (get usage-count excuse-data) u1) })
    )
    
    (update-category-stats (get category excuse-data) true)
    (var-set total-usage-count (+ (var-get total-usage-count) u1))
    (ok true)
  )
)

;; Record an environment failure
(define-public (record-environment-failure (environment (string-ascii 50)))
  (let
    (
      (current-failures (default-to
        { failure-count: u0, last-failure: u0 }
        (map-get? environment-failures { environment: environment })
      ))
    )
    (asserts! (is-valid-environment environment) err-invalid-input)
    (map-set environment-failures
      { environment: environment }
      {
        failure-count: (+ (get failure-count current-failures) u1),
        last-failure: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Authorize a moderator (owner only)
(define-public (add-moderator (new-moderator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-moderators
      { moderator: new-moderator }
      { authorized: true }
    )
    (ok true)
  )
)

;; Deactivate an excuse (moderators and owner only)
(define-public (deactivate-excuse (excuse-id uint))
  (let
    (
      (excuse-data (unwrap! (map-get? excuses { excuse-id: excuse-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-moderator tx-sender)) err-unauthorized)
    (map-set excuses
      { excuse-id: excuse-id }
      (merge excuse-data { is-active: false })
    )
    (ok true)
  )
)

;; Pause/unpause contract (owner only)
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; Read-only Functions

;; Get excuse by ID
(define-read-only (get-excuse (excuse-id uint))
  (map-get? excuses { excuse-id: excuse-id })
)

;; Get total registered excuses
(define-read-only (get-total-excuses)
  (ok (var-get excuse-counter))
)

;; Get total usage across all excuses
(define-read-only (get-total-usage)
  (ok (var-get total-usage-count))
)

;; Get user excuse statistics
(define-read-only (get-user-stats (user principal))
  (map-get? user-excuse-count { user: user })
)

;; Get category statistics
(define-read-only (get-category-stats (category (string-ascii 50)))
  (map-get? category-stats { category: category })
)

;; Get environment failure data
(define-read-only (get-environment-failures (environment (string-ascii 50)))
  (map-get? environment-failures { environment: environment })
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

;; Check if user is authorized moderator
(define-read-only (check-moderator (user principal))
  (ok (is-moderator user))
)

