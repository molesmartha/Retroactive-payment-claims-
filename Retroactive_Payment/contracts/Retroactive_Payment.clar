;; Retroactive Payment Claims Contract
;; Allows users to submit claims for retroactive payments with admin approval

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-claimed (err u102))
(define-constant err-already-approved (err u103))
(define-constant err-already-rejected (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-invalid-amount (err u106))
(define-constant err-unauthorized (err u107))

;; Data Variables
(define-data-var claim-counter uint u0)
(define-data-var total-pool uint u0)
(define-data-var sequence-counter uint u0)

;; Claim status types
(define-constant status-pending u0)
(define-constant status-approved u1)
(define-constant status-rejected u2)
(define-constant status-paid u3)

;; Data Maps
(define-map claims
  { claim-id: uint }
  {
    claimant: principal,
    amount: uint,
    reason: (string-ascii 256),
    status: uint,
    submitted-at: uint,
    reviewed-by: (optional principal),
    reviewed-at: (optional uint)
  }
)

(define-map user-claims
  { user: principal }
  { claim-ids: (list 100 uint) }
)

(define-map approvers
  { approver: principal }
  { is-active: bool }
)

;; Authorization Functions
(define-read-only (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-read-only (is-approver (user principal))
  (default-to false (get is-active (map-get? approvers { approver: user })))
)

;; Admin Functions
(define-public (add-approver (approver principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set approvers { approver: approver } { is-active: true }))
  )
)

(define-public (remove-approver (approver principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set approvers { approver: approver } { is-active: false }))
  )
)

(define-public (fund-pool (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set total-pool (+ (var-get total-pool) amount))
    (ok amount)
  )
)

;; Claim Submission
(define-public (submit-claim (amount uint) (reason (string-ascii 256)))
  (let
    (
      (claim-id (+ (var-get claim-counter) u1))
      (current-seq (+ (var-get sequence-counter) u1))
    )
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Create claim
    (map-set claims
      { claim-id: claim-id }
      {
        claimant: tx-sender,
        amount: amount,
        reason: reason,
        status: status-pending,
        submitted-at: current-seq,
        reviewed-by: none,
        reviewed-at: none
      }
    )
    
    ;; Update user's claim list
    (let
      (
        (user-claim-list (default-to { claim-ids: (list) } 
                          (map-get? user-claims { user: tx-sender })))
      )
      (map-set user-claims
        { user: tx-sender }
        { claim-ids: (unwrap-panic (as-max-len? 
                      (append (get claim-ids user-claim-list) claim-id) u100)) }
      )
    )
    
    ;; Increment counters
    (var-set claim-counter claim-id)
    (var-set sequence-counter current-seq)
    (ok claim-id)
  )
)

;; Claim Review
(define-public (approve-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? claims { claim-id: claim-id }) err-not-found))
      (current-seq (+ (var-get sequence-counter) u1))
    )
    (asserts! (is-approver tx-sender) err-unauthorized)
    (asserts! (is-eq (get status claim) status-pending) err-already-approved)
    
    (map-set claims
      { claim-id: claim-id }
      (merge claim {
        status: status-approved,
        reviewed-by: (some tx-sender),
        reviewed-at: (some current-seq)
      })
    )
    (var-set sequence-counter current-seq)
    (ok true)
  )
)

(define-public (reject-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? claims { claim-id: claim-id }) err-not-found))
      (current-seq (+ (var-get sequence-counter) u1))
    )
    (asserts! (is-approver tx-sender) err-unauthorized)
    (asserts! (is-eq (get status claim) status-pending) err-already-rejected)
    
    (map-set claims
      { claim-id: claim-id }
      (merge claim {
        status: status-rejected,
        reviewed-by: (some tx-sender),
        reviewed-at: (some current-seq)
      })
    )
    (var-set sequence-counter current-seq)
    (ok true)
  )
)

;; Payment Processing
(define-public (process-payment (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? claims { claim-id: claim-id }) err-not-found))
    )
    (asserts! (is-approver tx-sender) err-unauthorized)
    (asserts! (is-eq (get status claim) status-approved) err-unauthorized)
    (asserts! (>= (var-get total-pool) (get amount claim)) err-insufficient-balance)
    
    ;; Transfer payment
    (try! (as-contract (stx-transfer? (get amount claim) tx-sender (get claimant claim))))
    
    ;; Update claim status
    (map-set claims
      { claim-id: claim-id }
      (merge claim { status: status-paid })
    )
    
    ;; Update pool
    (var-set total-pool (- (var-get total-pool) (get amount claim)))
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

(define-read-only (get-user-claims (user principal))
  (map-get? user-claims { user: user })
)

(define-read-only (get-pool-balance)
  (ok (var-get total-pool))
)

(define-read-only (get-claim-counter)
  (ok (var-get claim-counter))
)

;; Initialize contract owner as first approver
(map-set approvers { approver: contract-owner } { is-active: true })