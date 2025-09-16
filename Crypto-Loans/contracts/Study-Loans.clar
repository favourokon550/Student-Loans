;; Student Loan Management Smart Contract
;; Decentralized platform for managing student educational loans with automated
;; application processing, approval workflows, secure fund disbursement, and
;; comprehensive repayment tracking with compound interest calculations and collateral management

;; Error handling constants for various contract operations
(define-constant ERR-ACCESS-DENIED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-INVALID-DURATION (err u102))
(define-constant ERR-APPLICATION-NOT-FOUND (err u103))
(define-constant ERR-ALREADY-PROCESSED (err u104))
(define-constant ERR-NOT-READY-FOR-DISBURSEMENT (err u105))
(define-constant ERR-INSUFFICIENT-FUNDS (err u106))
(define-constant ERR-FUNDS-ALREADY-RELEASED (err u107))
(define-constant ERR-LOAN-COMPLETED (err u108))
(define-constant ERR-INVALID-RATE (err u109))
(define-constant ERR-INVALID-ADDRESS (err u110))
(define-constant ERR-INVALID-ID (err u111))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u112))
(define-constant ERR-COLLATERAL-LOCKED (err u113))
(define-constant ERR-NO-COLLATERAL (err u114))

;; Contract state variables
(define-data-var platform-administrator principal tx-sender)
(define-data-var loan-counter uint u1)
(define-data-var base-interest-rate uint u800) ;; 8% in basis points
(define-data-var collateral-discount-rate uint u200) ;; 2% discount for collateralized loans

;; Core data structure for tracking student loan applications and their lifecycle
(define-map student-loan-records
  { loan-id: uint }
  {
    borrower-address: principal,
    loan-principal-amount: uint,
    interest-rate-bps: uint,
    repayment-duration-months: uint,
    current-status: (string-ascii 20),
    disbursement-block-height: uint,
    grace-period-end-block: uint,
    cumulative-payments: uint,
    last-payment-block: uint,
    last-compound-block: uint,
    accrued-interest: uint,
    collateral-amount: uint,
    is-collateralized: bool
  }
)

;; Collateral tracking for each loan
(define-map loan-collateral
  { loan-id: uint }
  {
    collateral-stx-amount: uint,
    collateral-locked: bool,
    collateral-release-eligible: bool
  }
)

;; Public function to retrieve the next available loan identifier
(define-read-only (get-next-loan-id)
  (var-get loan-counter)
)

;; Public function to fetch complete loan record by ID
(define-read-only (fetch-loan-record (loan-id uint))
  (map-get? student-loan-records { loan-id: loan-id })
)

;; Public function to fetch collateral information
(define-read-only (fetch-collateral-info (loan-id uint))
  (map-get? loan-collateral { loan-id: loan-id })
)

;; Public function to verify administrative privileges
(define-read-only (check-admin-privileges)
  (is-eq tx-sender (var-get platform-administrator))
)

;; Public function to get current platform administrator
(define-read-only (get-platform-admin)
  (var-get platform-administrator)
)

;; Public function to get current interest rates
(define-read-only (get-interest-rates)
  {
    base-rate: (var-get base-interest-rate),
    collateral-discount: (var-get collateral-discount-rate)
  }
)

;; Administrative function to transfer platform control to new administrator
(define-public (update-platform-administrator (new-admin-address principal))
  (begin
    (asserts! (not (is-eq new-admin-address 'SP000000000000000000002Q6VF78)) ERR-INVALID-ADDRESS)
    (asserts! (check-admin-privileges) ERR-ACCESS-DENIED)
    (ok (var-set platform-administrator new-admin-address))
  )
)

;; Administrative function to update interest rates
(define-public (update-interest-rates (new-base-rate uint) (new-collateral-discount uint))
  (begin
    (asserts! (check-admin-privileges) ERR-ACCESS-DENIED)
    (asserts! (<= new-base-rate u2000) ERR-INVALID-RATE) ;; Max 20%
    (asserts! (<= new-collateral-discount u500) ERR-INVALID-RATE) ;; Max 5% discount
    (var-set base-interest-rate new-base-rate)
    (var-set collateral-discount-rate new-collateral-discount)
    (ok true)
  )
)

;; Core function for students to submit new loan applications
(define-public (create-loan-application 
    (principal-amount uint) 
    (duration-in-months uint)
    (with-collateral bool)
    (collateral-amount uint))
  (let
    (
      (current-loan-id (var-get loan-counter))
      (base-rate (var-get base-interest-rate))
      (discount (var-get collateral-discount-rate))
      (effective-rate (if with-collateral (- base-rate discount) base-rate))
    )
    (asserts! (> principal-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (and (> duration-in-months u0) (<= duration-in-months u240)) ERR-INVALID-DURATION)
    
    ;; If collateral is requested, validate collateral amount
    (if with-collateral
      (begin
        (asserts! (>= collateral-amount (/ (* principal-amount u150) u100)) ERR-INSUFFICIENT-COLLATERAL) ;; 150% collateral ratio
        (asserts! (>= (stx-get-balance tx-sender) collateral-amount) ERR-INSUFFICIENT-FUNDS)
      )
      true
    )
    
    (map-set student-loan-records
      { loan-id: current-loan-id }
      {
        borrower-address: tx-sender,
        loan-principal-amount: principal-amount,
        interest-rate-bps: effective-rate,
        repayment-duration-months: duration-in-months,
        current-status: "PENDING",
        disbursement-block-height: u0,
        grace-period-end-block: u0,
        cumulative-payments: u0,
        last-payment-block: u0,
        last-compound-block: u0,
        accrued-interest: u0,
        collateral-amount: collateral-amount,
        is-collateralized: with-collateral
      }
    )

    ;; Set up collateral tracking if applicable
    (if with-collateral
      (map-set loan-collateral
        { loan-id: current-loan-id }
        {
          collateral-stx-amount: collateral-amount,
          collateral-locked: false,
          collateral-release-eligible: false
        }
      )
      true
    )
    
    (var-set loan-counter (+ current-loan-id u1))
    (ok current-loan-id)
  )
)

;; Function to post collateral for approved loans
(define-public (post-collateral (loan-id uint))
  (begin
    (asserts! (> loan-id u0) ERR-INVALID-ID)
    (asserts! (< loan-id (var-get loan-counter)) ERR-INVALID-ID)
    
    (let
      (
        (loan-record (unwrap! (map-get? student-loan-records { loan-id: loan-id }) ERR-APPLICATION-NOT-FOUND))
        (collateral-info (unwrap! (map-get? loan-collateral { loan-id: loan-id }) ERR-NO-COLLATERAL))
      )
      (asserts! (is-eq tx-sender (get borrower-address loan-record)) ERR-ACCESS-DENIED)
      (asserts! (get is-collateralized loan-record) ERR-NO-COLLATERAL)
      (asserts! (not (get collateral-locked collateral-info)) ERR-COLLATERAL-LOCKED)
      (asserts! (is-eq (get current-status loan-record) "APPROVED") ERR-NOT-READY-FOR-DISBURSEMENT)
      
      ;; Transfer collateral to contract
      (try! (stx-transfer? (get collateral-stx-amount collateral-info) tx-sender (as-contract tx-sender)))
      
      ;; Update collateral status
      (map-set loan-collateral
        { loan-id: loan-id }
        (merge collateral-info { collateral-locked: true })
      )
      
      (ok true)
    )
  )
)

;; Administrative function to approve pending loan applications
(define-public (approve-student-loan (loan-id uint))
  (begin
    (asserts! (> loan-id u0) ERR-INVALID-ID)
    (asserts! (< loan-id (var-get loan-counter)) ERR-INVALID-ID)
    
    (let
      (
        (loan-record (unwrap! (map-get? student-loan-records { loan-id: loan-id }) ERR-APPLICATION-NOT-FOUND))
      )
      (asserts! (check-admin-privileges) ERR-ACCESS-DENIED)
      (asserts! (is-eq (get current-status loan-record) "PENDING") ERR-ALREADY-PROCESSED)
      
      (map-set student-loan-records
        { loan-id: loan-id }
        (merge loan-record { current-status: "APPROVED" })
      )
      
      (ok true)
    )
  )
)

;; Administrative function to disburse funds for approved loans
(define-public (release-loan-funds (loan-id uint))
  (begin
    (asserts! (> loan-id u0) ERR-INVALID-ID)
    (asserts! (< loan-id (var-get loan-counter)) ERR-INVALID-ID)
    
    (let
      (
        (loan-record (unwrap! (map-get? student-loan-records { loan-id: loan-id }) ERR-APPLICATION-NOT-FOUND))
      )
      (asserts! (check-admin-privileges) ERR-ACCESS-DENIED)
      (asserts! (is-eq (get current-status loan-record) "APPROVED") ERR-NOT-READY-FOR-DISBURSEMENT)
      (asserts! (>= (stx-get-balance (as-contract tx-sender)) (get loan-principal-amount loan-record)) ERR-INSUFFICIENT-FUNDS)
      
      ;; If collateralized, ensure collateral is posted
      (if (get is-collateralized loan-record)
        (let
          (
            (collateral-info (unwrap! (map-get? loan-collateral { loan-id: loan-id }) ERR-NO-COLLATERAL))
          )
          (asserts! (get collateral-locked collateral-info) ERR-INSUFFICIENT-COLLATERAL)
          true
        )
        true
      )
      
      (let
        (
          (grace-period-blocks (+ block-height (* u144 u180)))
        )
        (try! (as-contract (stx-transfer? (get loan-principal-amount loan-record) tx-sender (get borrower-address loan-record))))
        
        (map-set student-loan-records
          { loan-id: loan-id }
          (merge loan-record {
            current-status: "DISBURSED",
            disbursement-block-height: block-height,
            grace-period-end-block: grace-period-blocks,
            last-compound-block: block-height
          })
        )
        
        (ok true)
      )
    )
  )
)

;; Internal function to compound interest for a loan
(define-private (compound-loan-interest (loan-record { borrower-address: principal, loan-principal-amount: uint, interest-rate-bps: uint, repayment-duration-months: uint, current-status: (string-ascii 20), disbursement-block-height: uint, grace-period-end-block: uint, cumulative-payments: uint, last-payment-block: uint, last-compound-block: uint, accrued-interest: uint, collateral-amount: uint, is-collateralized: bool }))
  (let
    (
      (current-block block-height)
      (last-compound (get last-compound-block loan-record))
      (blocks-since-compound (if (> last-compound u0) (- current-block last-compound) u0))
      (outstanding-principal (- (get loan-principal-amount loan-record) (get cumulative-payments loan-record)))
      (current-accrued (get accrued-interest loan-record))
    )
    (if (and (> blocks-since-compound u0) (> outstanding-principal u0))
      (let
        (
          (daily-rate (/ (get interest-rate-bps loan-record) (* u10000 u365)))
          (days-elapsed (/ blocks-since-compound u144))
          (new-interest (/ (* outstanding-principal daily-rate days-elapsed) u1))
          (total-accrued (+ current-accrued new-interest))
        )
        (merge loan-record {
          accrued-interest: total-accrued,
          last-compound-block: current-block
        })
      )
      loan-record
    )
  )
)

;; Function for borrowers to make loan repayments
(define-public (make-loan-payment (loan-id uint) (payment-amount uint))
  (begin
    (asserts! (> loan-id u0) ERR-INVALID-ID)
    (asserts! (< loan-id (var-get loan-counter)) ERR-INVALID-ID)
    (asserts! (> payment-amount u0) ERR-INVALID-AMOUNT)
    
    (let
      (
        (loan-record (unwrap! (map-get? student-loan-records { loan-id: loan-id }) ERR-APPLICATION-NOT-FOUND))
      )
      (asserts! (is-eq tx-sender (get borrower-address loan-record)) ERR-ACCESS-DENIED)
      (asserts! (is-eq (get current-status loan-record) "DISBURSED") ERR-NOT-READY-FOR-DISBURSEMENT)
      
      (let
        (
          ;; Compound interest before payment
          (updated-loan-record (compound-loan-interest loan-record))
          (total-owed (+ (- (get loan-principal-amount updated-loan-record) (get cumulative-payments updated-loan-record)) (get accrued-interest updated-loan-record)))
          (new-payment-total (+ (get cumulative-payments updated-loan-record) payment-amount))
          (remaining-interest (if (>= payment-amount (get accrued-interest updated-loan-record)) u0 (- (get accrued-interest updated-loan-record) payment-amount)))
          (principal-payment (if (> payment-amount (get accrued-interest updated-loan-record)) (- payment-amount (get accrued-interest updated-loan-record)) u0))
          (new-cumulative-principal (+ (get cumulative-payments updated-loan-record) principal-payment))
          (loan-fully-paid (>= new-cumulative-principal (get loan-principal-amount updated-loan-record)))
          (new-loan-status (if loan-fully-paid "PAID" "DISBURSED"))
        )
        (try! (stx-transfer? payment-amount tx-sender (as-contract tx-sender)))
        
        (map-set student-loan-records
          { loan-id: loan-id }
          (merge updated-loan-record {
            cumulative-payments: new-cumulative-principal,
            last-payment-block: block-height,
            current-status: new-loan-status,
            accrued-interest: remaining-interest
          })
        )
        
        ;; If loan is fully paid and collateralized, mark collateral for release
        (if (and loan-fully-paid (get is-collateralized updated-loan-record))
          (let
            (
              (collateral-info (unwrap! (map-get? loan-collateral { loan-id: loan-id }) ERR-NO-COLLATERAL))
            )
            (map-set loan-collateral
              { loan-id: loan-id }
              (merge collateral-info { collateral-release-eligible: true })
            )
            (ok true)
          )
          (ok true)
        )
      )
    )
  )
)

;; Function to release collateral after loan completion
(define-public (release-collateral (loan-id uint))
  (begin
    (asserts! (> loan-id u0) ERR-INVALID-ID)
    (asserts! (< loan-id (var-get loan-counter)) ERR-INVALID-ID)
    
    (let
      (
        (loan-record (unwrap! (map-get? student-loan-records { loan-id: loan-id }) ERR-APPLICATION-NOT-FOUND))
        (collateral-info (unwrap! (map-get? loan-collateral { loan-id: loan-id }) ERR-NO-COLLATERAL))
      )
      (asserts! (is-eq tx-sender (get borrower-address loan-record)) ERR-ACCESS-DENIED)
      (asserts! (is-eq (get current-status loan-record) "PAID") ERR-LOAN-COMPLETED)
      (asserts! (get collateral-release-eligible collateral-info) ERR-NOT-READY-FOR-DISBURSEMENT)
      
      ;; Transfer collateral back to borrower
      (try! (as-contract (stx-transfer? (get collateral-stx-amount collateral-info) tx-sender (get borrower-address loan-record))))
      
      ;; Update collateral status
      (map-set loan-collateral
        { loan-id: loan-id }
        (merge collateral-info { 
          collateral-locked: false,
          collateral-release-eligible: false
        })
      )
      
      (ok true)
    )
  )
)

;; Read-only function to calculate current outstanding balance with compound interest
(define-read-only (compute-loan-balance (loan-id uint))
  (let
    (
      (loan-record (unwrap! (map-get? student-loan-records { loan-id: loan-id }) ERR-APPLICATION-NOT-FOUND))
      (funds-release-block (get disbursement-block-height loan-record))
    )
    (if (is-eq funds-release-block u0)
      (ok (get loan-principal-amount loan-record))
      (let
        (
          (updated-record (compound-loan-interest loan-record))
          (outstanding-principal (- (get loan-principal-amount updated-record) (get cumulative-payments updated-record)))
          (total-owed (+ outstanding-principal (get accrued-interest updated-record)))
        )
        (ok total-owed)
      )
    )
  )
)

;; Read-only function to get detailed loan information including compound interest
(define-read-only (get-detailed-loan-info (loan-id uint))
  (let
    (
      (loan-record (unwrap! (map-get? student-loan-records { loan-id: loan-id }) ERR-APPLICATION-NOT-FOUND))
      (collateral-info (map-get? loan-collateral { loan-id: loan-id }))
    )
    (let
      (
        (updated-record (compound-loan-interest loan-record))
        (outstanding-principal (- (get loan-principal-amount updated-record) (get cumulative-payments updated-record)))
        (total-owed (+ outstanding-principal (get accrued-interest updated-record)))
      )
      (ok {
        loan-details: updated-record,
        collateral-info: collateral-info,
        outstanding-principal: outstanding-principal,
        accrued-interest: (get accrued-interest updated-record),
        total-amount-owed: total-owed
      })
    )
  )
)

;; Utility function to verify loan ownership
(define-read-only (verify-borrower-ownership (loan-id uint) (borrower-candidate principal))
  (let
    (
      (loan-record (map-get? student-loan-records { loan-id: loan-id }))
    )
    (if (is-some loan-record)
      (is-eq (get borrower-address (unwrap-panic loan-record)) borrower-candidate)
      false
    )
  )
)

;; Function to retrieve all loan IDs associated with a specific borrower
(define-read-only (get-borrower-loans (borrower-principal principal))
  (let
    (
      (loan-check-1 (if (verify-borrower-ownership u1 borrower-principal) (some u1) none))
      (loan-check-2 (if (verify-borrower-ownership u2 borrower-principal) (some u2) none))
      (loan-check-3 (if (verify-borrower-ownership u3 borrower-principal) (some u3) none))
      (loan-check-4 (if (verify-borrower-ownership u4 borrower-principal) (some u4) none))
      (loan-check-5 (if (verify-borrower-ownership u5 borrower-principal) (some u5) none))
      (base-list (list))
    )
    (let
      (
        (list-after-1 (if (is-some loan-check-1) (append base-list (unwrap-panic loan-check-1)) base-list))
      )
      (let
        (
          (list-after-2 (if (is-some loan-check-2) (append list-after-1 (unwrap-panic loan-check-2)) list-after-1))
        )
        (let
          (
            (list-after-3 (if (is-some loan-check-3) (append list-after-2 (unwrap-panic loan-check-3)) list-after-2))
          )
          (let
            (
              (list-after-4 (if (is-some loan-check-4) (append list-after-3 (unwrap-panic loan-check-4)) list-after-3))
            )
            (let
              (
                (final-loan-list (if (is-some loan-check-5) (append list-after-4 (unwrap-panic loan-check-5)) list-after-4))
              )
              final-loan-list
            )
          )
        )
      )
    )
  )
)