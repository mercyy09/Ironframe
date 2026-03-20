;; ironframe-dao.clar
;; Ironframe: Bitcoin-Secured DAO Framework
;; Governance proposals are anchored to Bitcoin burn-block-height,
;; inheriting Bitcoin's finality for tamper-evident decision making.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-MEMBER            (err u101))
(define-constant ERR-PROPOSAL-NOT-FOUND   (err u102))
(define-constant ERR-ALREADY-VOTED        (err u103))
(define-constant ERR-VOTING-CLOSED        (err u104))
(define-constant ERR-VOTING-ACTIVE        (err u105))
(define-constant ERR-QUORUM-NOT-MET       (err u106))
(define-constant ERR-PROPOSAL-FAILED      (err u107))
(define-constant ERR-ALREADY-EXECUTED     (err u108))
(define-constant ERR-TIMELOCK-NOT-MET     (err u109))
(define-constant ERR-INSUFFICIENT-BALANCE (err u110))
(define-constant ERR-INVALID-AMOUNT       (err u111))
(define-constant ERR-ZERO-VOTES           (err u112))

;; ============================================================
;; GOVERNANCE PARAMETERS (adjustable by owner)
;; ============================================================

;; ~1 day in Bitcoin blocks (144 blocks/day)
(define-data-var voting-period uint u144)

;; ~2 days in Bitcoin blocks - timelock before execution
(define-data-var timelock-period uint u288)

;; Minimum total votes (yes + no) for a proposal to be valid
(define-data-var quorum-threshold uint u100000000) ;; 100 STX in micro-STX

;; Minimum STX to stake to become a member
(define-data-var min-membership-stake uint u10000000) ;; 10 STX in micro-STX

;; Incremental proposal counter
(define-data-var proposal-count uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Core proposal data anchored to Bitcoin burn height
(define-map proposals
  { proposal-id: uint }
  {
    proposer:           principal,
    title:              (string-ascii 100),
    description:        (string-utf8 500),
    amount:             uint,
    recipient:          principal,
    btc-anchor-height:  uint,
    start-burn-height:  uint,
    end-burn-height:    uint,
    execute-after:      uint,
    yes-votes:          uint,
    no-votes:           uint,
    executed:           bool,
    cancelled:          bool,
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { support: bool, weight: uint }
)

(define-map member-stakes
  { member: principal }
  { staked: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (get-member-stake (member principal))
  (default-to u0 (get staked (map-get? member-stakes { member: member })))
)

(define-private (proposal-exists (proposal-id uint))
  (is-some (map-get? proposals { proposal-id: proposal-id }))
)

(define-private (voting-open? (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (and
        (>= burn-block-height (get start-burn-height proposal))
        (<= burn-block-height (get end-burn-height proposal))
        (not (get cancelled proposal))
      )
    false
  )
)

(define-private (voting-closed? (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal (> burn-block-height (get end-burn-height proposal))
    false
  )
)

;; ============================================================
;; MEMBERSHIP
;; ============================================================

(define-public (stake-membership (amount uint))
  (let
    (
      (current-stake (get-member-stake tx-sender))
      (new-stake     (+ current-stake amount))
    )
    (asserts! (>= amount (var-get min-membership-stake)) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set member-stakes
      { member: tx-sender }
      { staked: new-stake }
    )
    (ok new-stake)
  )
)

(define-public (unstake-membership)
  (let
    (
      (stake (get-member-stake tx-sender))
    )
    (asserts! (> stake u0) ERR-INSUFFICIENT-BALANCE)
    (map-delete member-stakes { member: tx-sender })
    (as-contract (stx-transfer? stake tx-sender (unwrap-panic (get-contract-address))))
  )
)

;; ============================================================
;; PROPOSAL LIFECYCLE
;; ============================================================

(define-public (create-proposal
    (title        (string-ascii 100))
    (description  (string-utf8 500))
    (amount       uint)
    (recipient    principal)
  )
  (let
    (
      (stake         (get-member-stake tx-sender))
      (pid           (+ (var-get proposal-count) u1))
      (anchor-height burn-block-height)
      (start-height  burn-block-height)
      (end-height    (+ burn-block-height (var-get voting-period)))
      (execute-at    (+ burn-block-height (var-get voting-period) (var-get timelock-period)))
    )
    (asserts! (>= stake (var-get min-membership-stake)) ERR-NOT-MEMBER)

    (map-set proposals
      { proposal-id: pid }
      {
        proposer:          tx-sender,
        title:             title,
        description:       description,
        amount:            amount,
        recipient:         recipient,
        btc-anchor-height: anchor-height,
        start-burn-height: start-height,
        end-burn-height:   end-height,
        execute-after:     execute-at,
        yes-votes:         u0,
        no-votes:          u0,
        executed:          false,
        cancelled:         false,
      }
    )
    (var-set proposal-count pid)
    (print {
      event:             "proposal-created",
      proposal-id:       pid,
      proposer:          tx-sender,
      btc-anchor-height: anchor-height,
    })
    (ok pid)
  )
)

(define-public (vote (proposal-id uint) (support bool))
  (let
    (
      (weight    (get-member-stake tx-sender))
      (proposal  (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (> weight u0) ERR-NOT-MEMBER)
    (asserts! (voting-open? proposal-id) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR-ALREADY-VOTED)

    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { support: support, weight: weight }
    )

    (if support
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { yes-votes: (+ (get yes-votes proposal) weight) })
      )
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { no-votes: (+ (get no-votes proposal) weight) })
      )
    )

    (print {
      event:       "vote-cast",
      proposal-id: proposal-id,
      voter:       tx-sender,
      support:     support,
      weight:      weight,
    })
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal    (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
    )
    (asserts! (not (get executed proposal))  ERR-ALREADY-EXECUTED)
    (asserts! (not (get cancelled proposal)) ERR-PROPOSAL-FAILED)
    (asserts! (voting-closed? proposal-id)   ERR-VOTING-ACTIVE)
    (asserts! (>= burn-block-height (get execute-after proposal)) ERR-TIMELOCK-NOT-MET)
    (asserts! (>= total-votes (var-get quorum-threshold))         ERR-QUORUM-NOT-MET)
    (asserts! (> (get yes-votes proposal) (get no-votes proposal)) ERR-PROPOSAL-FAILED)

    (map-set proposals { proposal-id: proposal-id }
      (merge proposal { executed: true })
    )

    (if (> (get amount proposal) u0)
      (as-contract (stx-transfer? (get amount proposal) tx-sender (get recipient proposal)))
      (ok true)
    )
  )
)

(define-public (cancel-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get proposer proposal)) ERR-NOT-AUTHORIZED)
    (asserts! (not (get executed proposal))             ERR-ALREADY-EXECUTED)
    (asserts! (voting-open? proposal-id)               ERR-VOTING-CLOSED)

    (map-set proposals { proposal-id: proposal-id }
      (merge proposal { cancelled: true })
    )
    (print { event: "proposal-cancelled", proposal-id: proposal-id })
    (ok true)
  )
)

;; ============================================================
;; ADMIN
;; ============================================================

(define-public (set-voting-period (blocks uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> blocks u0) ERR-INVALID-AMOUNT)
    (var-set voting-period blocks)
    (ok blocks)
  )
)

(define-public (set-timelock-period (blocks uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> blocks u0) ERR-INVALID-AMOUNT)
    (var-set timelock-period blocks)
    (ok blocks)
  )
)

(define-public (set-quorum-threshold (threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> threshold u0) ERR-INVALID-AMOUNT)
    (var-set quorum-threshold threshold)
    (ok threshold)
  )
)

;; ============================================================
;; READ-ONLY GETTERS
;; ============================================================

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-stake (member principal))
  (get-member-stake member)
)

(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

(define-read-only (get-governance-params)
  {
    voting-period:        (var-get voting-period),
    timelock-period:      (var-get timelock-period),
    quorum-threshold:     (var-get quorum-threshold),
    min-membership-stake: (var-get min-membership-stake),
    current-btc-height:   burn-block-height,
  }
)

(define-read-only (is-proposal-passing (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (and
        (> (get yes-votes proposal) (get no-votes proposal))
        (>= (+ (get yes-votes proposal) (get no-votes proposal)) (var-get quorum-threshold))
      )
    false
  )
)

(define-private (get-contract-address)
  (some (as-contract tx-sender))
)