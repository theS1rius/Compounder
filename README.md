# Compounder Staking (Sui Move)

A minimal time-locked staking pool with admin-funded rewards. This is a simplified example for learning/testing. Production use requires vaulting principal coins inside the pool (not implemented here) and thorough audits.

## Features
- Stake any Coin<T> and receive a Position NFT.
- Configurable reward rate (bps/sec), early-claim/unstake penalty, min lock duration.
- Claim rewards; early claims incur a penalty that stays in the pool.
- Unstake returns principal (simulated by paying from pool reserve — for demo only).

## Build and test

Prerequisites:
- Sui CLI installed and on PATH.
- Git (for dependency fetch).

Commands:

```powershell
# From repo root
Set-Location "c:\Project\Sui\Compounder\contracts\staking"

# Fetch deps and build
sui move build

# Optional: Run unit tests (none yet)
sui move test
```

## Publish

```powershell
# Replace 0xYOUR with your address; store it in Move.toml or pass via --gas-budget when publishing
$ADDR = (sui client active-address)

sui client publish --gas-budget 100000000
```

After publishing, replace the `compounder` address in `Move.toml` with the published address if needed.

## Security notes
- This sample does not custody principal Coin<T>; it only tracks amounts. Do not use in production.
- Aborts: 0 unauthorized withdraw, 1 zero stake, 2 not owner, 3 not admin.
- Integer math uses u64 and bps; consider saturation and checked math for safety.
