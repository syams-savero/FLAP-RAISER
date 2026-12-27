# Privacy Model & Threat Model

Flapraiser is a private fundraising launcher built on top of Flap Pool Launch. This document describes what stays private, what is public, who can decrypt data, and the known limitations of the prototype.

## 1. Scope

The privacy model covers the prototype flow:

1. A creator deploys a Flapraiser Launcher through the Flap Pool Launch Portal.
2. Participants contribute using `cUSDCMock` (ERC-7984 confidential token).
3. Contribution amounts are tracked with Zama FHEVM encrypted values.
4. At settlement, only the aggregate total is publicly decrypted.
5. If the target is met, the Launcher calls Flap `Portal.launchTaxTokenV2`.
6. Participants claim allocations as confidential wrapper tokens and may unwrap later.

This prototype is intended for **BSC Testnet** only.

## 2. Public vs Private Data

| Data | Status | Notes |
|---|---|---|
| Participant wallet address | Public | Visible on-chain |
| Transaction timestamp | Public | Visible on-chain |
| That a wallet interacted with the Launcher | Public | Visible from transaction/event metadata |
| Contribution amount per wallet | **Encrypted** | FHE ciphertext; ACL-controlled |
| Total raised during the sale | **Encrypted** | Decrypted publicly only at settlement |
| Total raised at settlement | **Public** | Required as `poolQuote` for Flap Pool Launch |
| Per-user claim allocation | **Encrypted** | Held as ERC-7984 confidential wrapper balance until unwrap |
| Creator, Launcher, token, pool addresses | Public | Required by Flap Portal / on-chain state |
| Token parameters, pool, tax configuration | Public | Required by Flap Portal / on-chain state |
| Wrap (`USDCMock` → `cUSDCMock`) amount | Public | Standard ERC-20 transfer |
| Unwrap (`cUSDCMock` → `USDCMock`) amount | Public | Public decryption + ERC-20 transfer |
| Post-launch trading and holder data | Public | DEX/token on-chain data |

## 3. Who Can Decrypt What

- **Participant:** can decrypt their own contribution amount and confidential wrapper balance.
- **Launcher contract:** has ACL permission to compute on encrypted handles.
- **Anyone:** can decrypt the aggregate `totalRaised` only after settlement is requested and the KMS proof is verified.
- **Auditor / issuer:** can decrypt a participant's contribution only if that participant explicitly grants disclosure access.
- **Not automatically granted:** the creator does not automatically get access to individual contribution amounts.

## 4. Trust Assumptions

- **Zama Protocol:** FHEVM, KMS, gateway/relayer, and ACL are trusted for ciphertext confidentiality and decryption proofs. The KMS uses threshold MPC; per Zama documentation, the KMS currently uses 13 MPC nodes with a threshold model and an honest-majority assumption.
- **Flap Pool Launch Portal:** trusted for token creation, pool seeding, LP burn, and launch validation.
- **OpenZeppelin ERC-7984:** trusted as the confidential token/ wrapper standard implementation.
- **Testnet mocks:** `USDCMock` and `cUSDCMock` are testnet mock tokens; this is not a production asset deployment.
- **BSC Testnet:** used for prototype validation only.

## 5. Threat Model (OWASP Four Questions)

### 5.1 What are we working on?

Data flows:
- User wraps `USDCMock` → `cUSDCMock`.
- User transfers `cUSDCMock` to the Launcher via `confidentialTransferAndCall`.
- Launcher updates encrypted `contributions[user]` and `totalRaised`.
- After deadline, `totalRaised` is made publicly decryptable.
- Settlement proof is verified on-chain.
- On success, Launcher launches through Flap Portal and distributes supply.
- Participants claim confidential wrapper tokens.

### 5.2 What can go wrong?

Security and privacy threats considered:
- Unauthorized callers invoking Launcher, callback, distribution, or upgrade functions.
- Passing another user's encrypted handle to leak information.
- Public decryption of individual contributions instead of only the aggregate.
- Replay of a valid decryption proof.
- Double claim, double refund, or double launch.
- Overflow/underflow in encrypted accounting.
- HCU/gas exhaustion or denial of service.
- Linking/identifying participants through public addresses, timing, wrap amounts, or post-launch trading.
- Data disclosure through logs/events containing amounts.
- Dependency or wrapper incompatibility with Flap tax tokens.

### 5.3 What are we going to do about it?

Planned controls:
- Use `FHE.allowThis` for stored handles and `FHE.allow` only to authorized users.
- Use `FHE.allowTransient` when passing handles to token contracts.
- Check `FHE.isSenderAllowed` when accepting encrypted handles from callers.
- Never make individual contribution handles publicly decryptable.
- Only make `totalRaised` publicly decryptable after the deadline.
- Verify public decryption with `FHE.checkSignatures` and enforce replay protection.
- Use `FHE.select` instead of branching on encrypted comparisons.
- Restrict callbacks to the confidential token contract.
- Restrict `initializeDistribution` to the Portal.
- Use one-time state flags and checks-effects-interactions.
- Avoid emitting amounts in events; emit only addresses and status changes.
- Add adversarial tests for unauthorized access, replay, double actions, and HCU.
- Document known leaks and avoid claiming full anonymity.

### 5.4 Did we do a good enough job?

Validation planned:
- Foundry `TestFhevm` unit tests.
- Flap Portal fork tests.
- Negative tests for ACL, replay, and double actions.
- HCU measurement.
- Manual BSC Testnet end-to-end proof.

This is a prototype; it is not a substitute for a professional security audit.

## 6. Known Limitations and Leakage

Flapraiser provides **amount privacy**, not full anonymity.

- Participant wallet addresses are public.
- Transaction timing is public.
- Wrapping `USDCMock` into `cUSDCMock` is public, so amount/timing correlation is possible.
- Unwrapping `cUSDCMock` into `USDCMock` reveals the unwrapped amount.
- The aggregate raised amount becomes public at settlement because Flap requires a public `poolQuote`.
- Post-launch trading and holder data are public.
- ACL grants on existing handles cannot be revoked; selective disclosure should be treated as persistent for that handle.
- Zama KMS/relayer trust and testnet mock token behavior are external dependencies.
- ERC-7984 wrapper compatibility with Flap tax tokens must be tested before claiming support.

## 7. Out of Scope

- Full anonymity or unlinkability.
- Mainnet deployment or audited production contracts.
- Hiding token metadata, creator identity, or post-launch trading.
- Protection against chain-analysis of unrelated wallet activity.

## 8. References

- Flap Pool Launch docs: https://docs.flap.sh/en/flap/v2/developers/pool-launch/build-on-pool-launch
- Zama ACL: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/acl
- Zama Encrypted Inputs: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/inputs
- Zama Public Decryption: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/public-decryption
- Zama Error Handling: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/logics/error_handling
- Zama KMS: https://docs.zama.org/protocol/protocol/overview/kms
- OpenZeppelin ERC-7984: https://docs.openzeppelin.com/confidential-contracts/api/token
- Zama Confidential Wrapper: https://docs.zama.org/protocol/tokens/confidential-wrapper
- OWASP Threat Modeling: https://cheatsheetseries.owasp.org/cheatsheets/Threat_Modeling_Cheat_Sheet.html
