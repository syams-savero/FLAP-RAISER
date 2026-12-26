# Flapraiser

Private fundraising launcher built on top of **Flap Pool Launch**.

Flapraiser lets a token creator raise initial liquidity through a custom Flap Pool Launch Launcher while keeping contribution amounts confidential per wallet.

## Overview

- Contributors join with confidential `cUSDCMock` (ERC-7984).
- Contribution amounts stay encrypted per wallet.
- Only the aggregate total is publicly decrypted at settlement.
- If the target is met, the Launcher calls Flap `Portal.launchTaxTokenV2`.
- The token is created and seeded into a DEX pool in one transaction, and LP is burned.
- Participants claim their allocation as confidential wrapper tokens and may unwrap later.

## Privacy Model

- **Private:** individual contribution amounts and private claim allocations.
- **Public:** participant addresses, transaction timing, total raised at settlement, token parameters, pool data, and post-launch trading.

Flapraiser does **not** claim full anonymity. Wallet activity, timing, and wrap/unwrap amounts may still be observable on-chain.

## Stack

- Foundry + Solidity 0.8.27
- Flap Pool Launch (`Portal`, `LauncherBase`, `LauncherFactoryBase`)
- Zama FHEVM (BSC Testnet)
- OpenZeppelin confidential contracts (ERC-7984 wrapper)
- Next.js + wagmi/viem + Zama SDK (frontend)

## Development

```bash
forge build
forge test
```

Environment variables are documented in `.env.example`.

## Flap Pool Launch References

- Pool Launch Portal (BNB Chain & BSC Testnet): `0x000042108465206185A077Edc3F3fd2b49060000`
- FlapDirectTaxToken implementation: `0x7777c57ff7dc441c1715b2e36fa581c48B782222`

## Security

- Uses Flap base contracts and OpenZeppelin primitives.
- Privacy is implemented with Zama FHE and ERC-7984 confidential tokens.
- Contribution amounts are not publicly decryptable.
- Only the aggregate total is publicly decrypted at settlement, with on-chain proof verification.
- Known limitations are documented in the project documentation.

## License

MIT