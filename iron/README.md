# Ironframe 

**Bitcoin-Secured DAO Framework on Stacks**

Ironframe is a modular, on-chain DAO toolkit that anchors every governance decision to the Bitcoin blockchain via Stacks' Proof of Transfer (PoX). Proposals, votes, and executions are gated by Bitcoin `burn-block-height`, meaning your DAO inherits Bitcoin's finality — tamper-evident governance by design.

---

## Why Ironframe?

Most DAO frameworks settle for Ethereum-style finality. Ironframe is different:

| Feature | Ironframe | Typical DAO |
|---|---|---|
| Finality Layer | Bitcoin (via PoX) | L1 chain only |
| Execution Gate | Bitcoin burn-block-height | Block timestamp |
| Language | Clarity (decidable) | Solidity |
| Timelock Enforcement | Bitcoin-native | Contract timer |
| Reentrancy Risk | None (Clarity) | Requires guards |

---

## Architecture
```
ironframe/
├── contracts/
│   ├── ironframe-dao.clar        # Core governance
│   └── ironframe-treasury.clar  # DAO treasury
├── tests/
│   └── ironframe-dao_test.ts
└── Clarinet.toml
```

## How Proposals Work
```
Create Proposal
    │
    ├── btc-anchor-height = burn-block-height  ← Bitcoin finality stamp
    │
    ▼
Voting Period (default: 144 BTC blocks ≈ 1 day)
    │
    ▼
Voting Closes
    │
    ├── Quorum met? Yes votes > No votes?
    │
    ▼
Timelock Period (default: 288 BTC blocks ≈ 2 days)
    │
    ▼
Execute Proposal → Treasury Disbursement
```

---

## Getting Started

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) v1.7+
- Deno (for tests)

### Installation
```bash
git clone https://github.com/mercyy09/Ironframe.git
cd ironframe
clarinet check
clarinet integrate
```

### Console Walkthrough
```clarity
;; Stake membership (10 STX minimum)
(contract-call? .ironframe-dao stake-membership u10000000)

;; Create a proposal
(contract-call? .ironframe-dao create-proposal
  "Fund Q1 Hackathon"
  u"Send 50 STX to the hackathon multisig"
  u50000000
  'ST2JHG361ZXG51QTKY2NQCVBPPRRE2KZB1HR05NNC
)

;; Vote yes on proposal 1
(contract-call? .ironframe-dao vote u1 true)

;; After voting + timelock, execute
(contract-call? .ironframe-dao execute-proposal u1)
```

---

## Governance Parameters

| Parameter | Default | Description |
|---|---|---|
| `voting-period` | 144 blocks | ~1 day in Bitcoin blocks |
| `timelock-period` | 288 blocks | ~2 days before execution |
| `quorum-threshold` | 100,000,000 μSTX | Minimum total vote weight |
| `min-membership-stake` | 10,000,000 μSTX | Minimum stake to join (10 STX) |

---

## Roadmap

- [ ] Delegated voting
- [ ] Quadratic voting option
- [ ] SIP-010 token support for governance weight
- [ ] Frontend dashboard (Next.js + Stacks.js)
- [ ] Multi-sig integration