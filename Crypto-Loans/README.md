# Student Loan Management Smart Contract

A decentralized platform for managing student educational loans built on the Stacks blockchain. This smart contract provides automated application processing, approval workflows, secure fund disbursement, and comprehensive repayment tracking with compound interest calculations and collateral management.

## Features

- **Automated Loan Application Processing**: Students can submit loan applications with customizable terms
- **Multi-tier Approval System**: Administrative approval workflow for loan applications
- **Collateral Support**: Optional collateralized loans with reduced interest rates
- **Compound Interest Calculation**: Real-time interest accrual based on outstanding principal
- **Secure Fund Management**: Automated disbursement and repayment processing
- **Grace Period Management**: Built-in grace periods for loan repayment
- **Comprehensive Tracking**: Complete loan lifecycle monitoring and reporting

## Contract Architecture

### Core Data Structures

**Student Loan Records**
- Loan ID and borrower information
- Principal amount and interest rate
- Repayment duration and current status
- Payment history and accrued interest
- Collateral information and status

**Collateral Management**
- STX collateral amounts and lock status
- Release eligibility tracking
- 150% minimum collateral ratio requirement

### Interest Rate System

- **Base Interest Rate**: 8% annual (800 basis points)
- **Collateral Discount**: 2% reduction for collateralized loans
- **Dynamic Compounding**: Interest compounds based on block height progression
- **Administrative Controls**: Platform admin can adjust rates within limits

## Functions Overview

### Public Read-Only Functions

```clarity
(get-next-loan-id) → uint
(fetch-loan-record (loan-id uint)) → loan-record-option
(fetch-collateral-info (loan-id uint)) → collateral-info-option
(check-admin-privileges) → bool
(get-platform-admin) → principal
(get-interest-rates) → rates-info
(compute-loan-balance (loan-id uint)) → uint
(get-detailed-loan-info (loan-id uint)) → detailed-info
(verify-borrower-ownership (loan-id uint) (borrower principal)) → bool
(get-borrower-loans (borrower principal)) → (list uint)
```

### Administrative Functions

```clarity
(update-platform-administrator (new-admin principal)) → response
(update-interest-rates (base-rate uint) (discount uint)) → response
(approve-student-loan (loan-id uint)) → response
(release-loan-funds (loan-id uint)) → response
```

### Borrower Functions

```clarity
(create-loan-application (amount uint) (duration uint) (collateral bool) (collateral-amount uint)) → response
(post-collateral (loan-id uint)) → response
(make-loan-payment (loan-id uint) (amount uint)) → response
(release-collateral (loan-id uint)) → response
```

## Usage Guide

### For Students (Borrowers)

**1. Creating a Loan Application**
```clarity
(contract-call? .student-loan-contract create-loan-application u100000 u24 true u150000)
```
- Amount: Loan principal in microSTX
- Duration: Repayment period in months (1-240)
- Collateral: Whether to provide collateral
- Collateral Amount: STX amount for collateral (minimum 150% of loan)

**2. Posting Collateral**
```clarity
(contract-call? .student-loan-contract post-collateral u1)
```
- Must be called after loan approval and before disbursement
- Transfers specified STX amount to contract as collateral

**3. Making Payments**
```clarity
(contract-call? .student-loan-contract make-loan-payment u1 u5000)
```
- Payments automatically apply to accrued interest first, then principal
- Interest compounds based on time elapsed since last compounding

**4. Releasing Collateral**
```clarity
(contract-call? .student-loan-contract release-collateral u1)
```
- Available only after loan is fully repaid
- Returns collateral STX to borrower

### For Administrators

**1. Approving Loans**
```clarity
(contract-call? .student-loan-contract approve-student-loan u1)
```

**2. Releasing Funds**
```clarity
(contract-call? .student-loan-contract release-loan-funds u1)
```

**3. Updating Interest Rates**
```clarity
(contract-call? .student-loan-contract update-interest-rates u900 u250)
```
- Base rate in basis points (max 2000 = 20%)
- Collateral discount in basis points (max 500 = 5%)

## Loan Status Lifecycle

1. **PENDING**: Initial application submitted
2. **APPROVED**: Application approved by administrator
3. **DISBURSED**: Funds released to borrower, repayment period begins
4. **PAID**: Loan fully repaid, collateral eligible for release

## Interest Calculation

The contract uses compound interest with the following formula:
- Daily Rate = (Interest Rate in BPS) / (10,000 × 365)
- New Interest = (Outstanding Principal × Daily Rate × Days Elapsed)
- Total Owed = Outstanding Principal + Accrued Interest

Interest compounds automatically when:
- Making payments
- Checking loan balance
- Retrieving detailed loan information

## Collateral Management

### Requirements
- Minimum 150% collateral ratio (loan amount × 1.5)
- Collateral must be posted after approval, before disbursement
- Borrower must have sufficient STX balance

### Benefits
- Reduced interest rate (2% discount from base rate)
- Collateral returned upon full loan repayment

### Process
1. Apply with collateral option enabled
2. Get loan approved by administrator
3. Post collateral using `post-collateral` function
4. Administrator releases loan funds
5. Make payments as scheduled
6. Release collateral after full repayment

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| 100 | ERR-ACCESS-DENIED | Insufficient privileges for operation |
| 101 | ERR-INVALID-AMOUNT | Invalid loan or payment amount |
| 102 | ERR-INVALID-DURATION | Invalid repayment duration |
| 103 | ERR-APPLICATION-NOT-FOUND | Loan ID does not exist |
| 104 | ERR-ALREADY-PROCESSED | Loan already processed |
| 105 | ERR-NOT-READY-FOR-DISBURSEMENT | Prerequisites not met |
| 106 | ERR-INSUFFICIENT-FUNDS | Insufficient contract or user funds |
| 107 | ERR-FUNDS-ALREADY-RELEASED | Operation already completed |
| 108 | ERR-LOAN-COMPLETED | Loan already paid off |
| 109 | ERR-INVALID-RATE | Interest rate outside allowed range |
| 110 | ERR-INVALID-ADDRESS | Invalid principal address |
| 111 | ERR-INVALID-ID | Invalid loan ID |
| 112 | ERR-INSUFFICIENT-COLLATERAL | Collateral below minimum requirement |
| 113 | ERR-COLLATERAL-LOCKED | Collateral already locked |
| 114 | ERR-NO-COLLATERAL | No collateral associated with loan |

## Security Features

- **Access Control**: Administrative functions restricted to platform administrator
- **Input Validation**: Comprehensive parameter validation for all functions
- **Overflow Protection**: Safe arithmetic operations throughout
- **State Management**: Atomic updates to prevent inconsistent states
- **Collateral Protection**: Locked collateral cannot be withdrawn until loan completion

## Deployment Considerations

### Prerequisites
- Stacks blockchain testnet or mainnet access
- Sufficient STX for contract deployment
- Administrative wallet for contract management

### Configuration
1. Deploy contract with initial administrator
2. Set appropriate interest rates for market conditions
3. Fund contract with STX for loan disbursements
4. Establish operational procedures for loan approval

### Operational Requirements
- Regular monitoring of loan applications
- Timely processing of approvals and disbursements
- Adequate contract funding for pending disbursements
- Interest rate adjustments based on market conditions

## Limitations

- **Loan Tracking**: Current implementation tracks up to 5 loans per borrower efficiently
- **Interest Rate Bounds**: Base rate capped at 20%, discount capped at 5%
- **Repayment Period**: Maximum 240 months (20 years)
- **Manual Approval**: Requires administrative intervention for loan approval