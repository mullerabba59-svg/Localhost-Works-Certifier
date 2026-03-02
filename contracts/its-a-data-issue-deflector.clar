;; title: its-a-data-issue-deflector
;; version: 1.0.0
;; summary: Redirects all bug reports to the database team
;; description: Implements a sophisticated ticket routing system that automatically categorizes issues and delegates responsibility

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-status (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-input (err u204))
(define-constant err-ticket-closed (err u205))
(define-constant err-already-assigned (err u206))

;; Maximum string lengths
(define-constant max-title-length u200)
(define-constant max-description-length u1000)
(define-constant max-team-name-length u50)
(define-constant max-priority-length u20)

;; Ticket status constants
(define-constant status-open u1)
(define-constant status-deflected u2)
(define-constant status-investigating u3)
(define-constant status-resolved u4)
(define-constant status-wont-fix u5)

;; Data Variables
(define-data-var ticket-counter uint u0)
(define-data-var total-deflections uint u0)
(define-data-var contract-active bool true)
(define-data-var default-target-team (string-ascii 50) "database-team")

;; Data Maps

;; Bug report tickets with full metadata
(define-map bug-tickets
  { ticket-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 1000),
    reported-by: principal,
    reported-at: uint,
    priority: (string-ascii 20),
    status: uint,
    assigned-team: (string-ascii 50),
    deflection-reason: (string-ascii 500),
    resolution-notes: (optional (string-ascii 500)),
    last-updated: uint
  }
)

;; Team statistics and performance tracking
(define-map team-stats
  { team-name: (string-ascii 50) }
  {
    total-tickets-assigned: uint,
    tickets-resolved: uint,
    tickets-wont-fix: uint,
    average-resolution-time: uint
  }
)

;; User report tracking
(define-map user-reports
  { reporter: principal }
  {
    total-reports: uint,
    open-reports: uint,
    last-report-time: uint
  }
)

;; Authorized team members who can update ticket status
(define-map authorized-team-members
  { member: principal, team: (string-ascii 50) }
  { authorized: bool }
)

;; Deflection templates for common issues
(define-map deflection-templates
  { template-id: uint }
  {
    reason: (string-ascii 500),
    target-team: (string-ascii 50),
    usage-count: uint
  }
)

;; Priority level tracking
(define-map priority-queue
  { priority-level: (string-ascii 20) }
  { ticket-count: uint, oldest-ticket-id: (optional uint) }
)

;; Private Functions

;; Validate title length
(define-private (is-valid-title (title (string-ascii 200)))
  (and (> (len title) u0) (<= (len title) max-title-length))
)

;; Validate description length
(define-private (is-valid-description (desc (string-ascii 1000)))
  (and (> (len desc) u0) (<= (len desc) max-description-length))
)

;; Validate team name
(define-private (is-valid-team-name (team (string-ascii 50)))
  (and (> (len team) u0) (<= (len team) max-team-name-length))
)

;; Validate priority
(define-private (is-valid-priority (priority (string-ascii 20)))
  (and (> (len priority) u0) (<= (len priority) max-priority-length))
)

;; Check if status is valid
(define-private (is-valid-status (status uint))
  (and (>= status u1) (<= status u5))
)

;; Check if user is team member
(define-private (is-team-member (user principal) (team (string-ascii 50)))
  (default-to false 
    (get authorized (map-get? authorized-team-members { member: user, team: team }))
  )
)

;; Update team statistics
(define-private (update-team-stats (team (string-ascii 50)) (increment-assigned bool) (increment-resolved bool) (increment-wont-fix bool))
  (let
    (
      (current-stats (default-to
        { total-tickets-assigned: u0, tickets-resolved: u0, tickets-wont-fix: u0, average-resolution-time: u0 }
        (map-get? team-stats { team-name: team })
      ))
    )
    (map-set team-stats
      { team-name: team }
      {
        total-tickets-assigned: (if increment-assigned (+ (get total-tickets-assigned current-stats) u1) (get total-tickets-assigned current-stats)),
        tickets-resolved: (if increment-resolved (+ (get tickets-resolved current-stats) u1) (get tickets-resolved current-stats)),
        tickets-wont-fix: (if increment-wont-fix (+ (get tickets-wont-fix current-stats) u1) (get tickets-wont-fix current-stats)),
        average-resolution-time: (get average-resolution-time current-stats)
      }
    )
  )
)

;; Update user report statistics
(define-private (update-user-stats (user principal) (increment-open bool))
  (let
    (
      (current-stats (default-to
        { total-reports: u0, open-reports: u0, last-report-time: u0 }
        (map-get? user-reports { reporter: user })
      ))
    )
    (map-set user-reports
      { reporter: user }
      {
        total-reports: (+ (get total-reports current-stats) u1),
        open-reports: (if increment-open (+ (get open-reports current-stats) u1) (get open-reports current-stats)),
        last-report-time: stacks-block-height
      }
    )
  )
)

;; Public Functions

;; Submit a new bug report
(define-public (submit-bug-report
  (title (string-ascii 200))
  (description (string-ascii 1000))
  (priority (string-ascii 20))
)
  (let
    (
      (new-ticket-id (+ (var-get ticket-counter) u1))
      (default-reason "This appears to be a data-related issue. Routing to database team for investigation.")
    )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-valid-title title) err-invalid-input)
    (asserts! (is-valid-description description) err-invalid-input)
    (asserts! (is-valid-priority priority) err-invalid-input)
    
    (map-set bug-tickets
      { ticket-id: new-ticket-id }
      {
        title: title,
        description: description,
        reported-by: tx-sender,
        reported-at: stacks-block-height,
        priority: priority,
        status: status-open,
        assigned-team: (var-get default-target-team),
        deflection-reason: default-reason,
        resolution-notes: none,
        last-updated: stacks-block-height
      }
    )
    
    (update-team-stats (var-get default-target-team) true false false)
    (update-user-stats tx-sender true)
    (var-set ticket-counter new-ticket-id)
    (ok new-ticket-id)
  )
)

;; Deflect ticket to specific team
(define-public (deflect-to-team
  (ticket-id uint)
  (target-team (string-ascii 50))
  (reason (string-ascii 500))
)
  (let
    (
      (ticket-data (unwrap! (map-get? bug-tickets { ticket-id: ticket-id }) err-not-found))
    )
    (asserts! (is-valid-team-name target-team) err-invalid-input)
    (asserts! (or (is-eq tx-sender contract-owner) 
                  (is-team-member tx-sender (get assigned-team ticket-data))) 
              err-unauthorized)
    (asserts! (not (is-eq (get status ticket-data) status-resolved)) err-ticket-closed)
    
    (map-set bug-tickets
      { ticket-id: ticket-id }
      (merge ticket-data {
        assigned-team: target-team,
        deflection-reason: reason,
        status: status-deflected,
        last-updated: stacks-block-height
      })
    )
    
    (update-team-stats target-team true false false)
    (var-set total-deflections (+ (var-get total-deflections) u1))
    (ok true)
  )
)

;; Update ticket status
(define-public (update-ticket-status
  (ticket-id uint)
  (new-status uint)
  (resolution-notes (optional (string-ascii 500)))
)
  (let
    (
      (ticket-data (unwrap! (map-get? bug-tickets { ticket-id: ticket-id }) err-not-found))
    )
    (asserts! (is-valid-status new-status) err-invalid-status)
    (asserts! (or (is-eq tx-sender contract-owner)
                  (is-team-member tx-sender (get assigned-team ticket-data)))
              err-unauthorized)
    
    (map-set bug-tickets
      { ticket-id: ticket-id }
      (merge ticket-data {
        status: new-status,
        resolution-notes: resolution-notes,
        last-updated: stacks-block-height
      })
    )
    
    (if (is-eq new-status status-resolved)
      (update-team-stats (get assigned-team ticket-data) false true false)
      true
    )
    
    (if (is-eq new-status status-wont-fix)
      (update-team-stats (get assigned-team ticket-data) false false true)
      true
    )
    
    (ok true)
  )
)

;; Authorize team member (owner only)
(define-public (authorize-team-member
  (member principal)
  (team (string-ascii 50))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-team-name team) err-invalid-input)
    (map-set authorized-team-members
      { member: member, team: team }
      { authorized: true }
    )
    (ok true)
  )
)

;; Set default target team (owner only)
(define-public (set-default-team (team-name (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-team-name team-name) err-invalid-input)
    (var-set default-target-team team-name)
    (ok true)
  )
)

;; Toggle contract active status (owner only)
(define-public (set-contract-active (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-active active)
    (ok true)
  )
)

;; Add deflection template
(define-public (add-deflection-template
  (template-id uint)
  (reason (string-ascii 500))
  (target-team (string-ascii 50))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-team-name target-team) err-invalid-input)
    (map-set deflection-templates
      { template-id: template-id }
      { reason: reason, target-team: target-team, usage-count: u0 }
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get ticket by ID
(define-read-only (get-ticket (ticket-id uint))
  (map-get? bug-tickets { ticket-id: ticket-id })
)

;; Get total tickets count
(define-read-only (get-total-tickets)
  (ok (var-get ticket-counter))
)

;; Get total deflections
(define-read-only (get-total-deflections)
  (ok (var-get total-deflections))
)

;; Get team statistics
(define-read-only (get-team-stats (team-name (string-ascii 50)))
  (map-get? team-stats { team-name: team-name })
)

;; Get user report statistics
(define-read-only (get-user-reports (reporter principal))
  (map-get? user-reports { reporter: reporter })
)

;; Get deflection template
(define-read-only (get-deflection-template (template-id uint))
  (map-get? deflection-templates { template-id: template-id })
)

;; Check if contract is active
(define-read-only (is-contract-active)
  (ok (var-get contract-active))
)

;; Get default target team
(define-read-only (get-default-team)
  (ok (var-get default-target-team))
)

;; Verify team member authorization
(define-read-only (check-team-member (member principal) (team (string-ascii 50)))
  (ok (is-team-member member team))
)

