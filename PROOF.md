# Proof & Spike Log

## Phase 2 — Spike A (BSC Testnet)

Date: 2026-12-26
Network: BSC Testnet (chainId 97)
Portal: `0x000042108465206185A077Edc3F3fd2b49060000`
RPC used: `https://bsc-testnet-rpc.publicnode.com`

### Portal version

```bash
cast call 0x000042108465206185A077Edc3F3fd2b49060000 "version()(string)" --rpc-url https://bsc-testnet-rpc.publicnode.com
```

Result:

```text
"v1.3.0"
```

### SALT_LOCK_FEE

```bash
cast call 0x000042108465206185A077Edc3F3fd2b49060000 "SALT_LOCK_FEE()(uint256)" --rpc-url https://bsc-testnet-rpc.publicnode.com
```

Result:

```text
5000000000000000
```

`5000000000000000 wei = 0.005 BNB` on BSC Testnet.

### Quote token configuration

`launchQuoteConfig(uint8,address)` for kind `0`:

- USDCMock (`0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc`) → `false`, `0`
- Native BNB (`address(0)`) → `true`, `600000000000000000000` ($600 quote price)

Conclusion: on the tested BSC Testnet Portal, `USDCMock` is **not enabled** as a quote token. Native BNB is enabled. The implementation needs a fallback path (swap to BNB) or Flap must enable USDCMock for the quote pair.

### Feature flags / factory check

```bash
cast call 0x000042108465206185A077Edc3F3fd2b49060000 "featureFlags()(uint256)" --rpc-url https://bsc-testnet-rpc.publicnode.com
cast call 0x000042108465206185A077Edc3F3fd2b49060000 "launcherFactoryMultiplier(address)(bool,uint16)" 0x0000000000000000000000000000000000000001 --rpc-url https://bsc-testnet-rpc.publicnode.com
```

Results:

```text
0
false
10000
```

`featureFlags() == 0` (creation not paused). A random/unregistered factory returns `enabled = false`, multiplier `10000`.

### Spike A deployment result (success)

- Factory deployed: `0xA6959eC99556Ec64052a6Ca9121bE6bF0E884e83`
  - tx: `0xbd44e4316e36c43c799f7c38fe692c2cecf1cf9c1b85274f6f8d85e858addb11`
  - block: `150907552`
- Beacon: `0x2c2E8FA851C07dcb5f5e2e02CFBD78a3D93f757B`
- MintLauncher implementation: `0x4FC2871Dc963106046A82569753b9C0F7631391a`
- Launcher created through Portal: `0x7e8454Dc8ab09C29C7d9A3d14a1A2d0691E4E8cc`
  - tx: `0x74a25076de45e5a6a5db8072b1488a7d642d34e6b12dcda9eda65deee8eb8023`
  - block: `150908257`
  - `getLauncher(launcher)` returns factory `0xA6959eC99556Ec64052a6Ca9121bE6bF0E884e83`
- Salt: `0x4130566a039d5f8c8e9bf1928e74605dee5b0b994be739c0a935e3e008c231a3`
- Factory enabled flag on Portal: `false`, multiplier `10000`
- `featureFlags()`: `0`

Conclusion: on BSC Testnet, `Portal.newLauncher` succeeded even though the factory's `enabled` flag was `false` while creation was not paused. Mainnet beta still requires an audited and enabled factory per Flap docs.

### Open items

- [x] Deploy minimal LauncherFactory to BSC Testnet and call `Portal.newLauncher`.
- [x] Confirm whether factory enablement is required on BSC Testnet.
- [ ] Continue Spike B (local mock pass; real cUSDCMock testnet check pending).
- [x] Continue Spike C (local mock pass; testnet pending).
- [ ] Continue Spike D (Flap launch + wrapper compatibility).

## Phase 2 — Spike B (local FHEVM mock)

Implemented:
- `src/spike/SpikeContribution.sol`
  - `onConfidentialTransferReceived` only accepts the configured token.
  - Adds encrypted amount to per-user contribution and encrypted `totalRaised`.
  - Grants `FHE.allowThis` and user-specific `FHE.allow`.
- `test/mocks/MockConfidentialToken.sol` for local ERC-7984 testing.
- `test/SpikeB.t.sol`:
  - Alice contributes 40 + 10, Bob contributes 60.
  - Alice decrypts own contribution = 50; Bob decrypts own = 60.
  - Encrypted total = 110 (verified in test stack).
  - Non-token callback caller reverts with `OnlyToken`.

### Verification

```bash
forge test --match-contract SpikeBTest -vv
```

Result: 2 tests passed.

Note: local mock test proves callback + ACL + FHE accounting. Real `cUSDCMock`/`USDCMock` BSC Testnet flow remains to be tested with the deployer wallet.

## Phase 2 — Spike C (local FHEVM mock)

Implemented:
- `src/spike/SpikeContribution.sol`
  - Added `deadline`, `settlementRequested`, `settled`, `clearedTotal`.
  - `requestSettlement()` only after deadline, only once, calls `FHE.makePubliclyDecryptable(_totalRaised)`.
  - `finalizeSettlement(clearTotal, decryptionProof)` verifies with `FHE.checkSignatures` and stores total.
  - Replay protection via `settled`.
- `test/SpikeB.t.sol` updated for new constructor (deadline).
- `test/SpikeC.t.sol`:
  - request before deadline reverts `SettlementTooEarly`.
  - request marks requested.
  - request only once.
  - finalize verifies proof and stores total (110).
  - finalize replay reverts `AlreadySettled`.
  - finalize before request reverts `NotRequested`.
  - invalid proof / wrong total reverts.
  - empty total (zero handle initialized) settles to 0.
  - individual contribution remains non-publicly-decryptable before and after settlement.
  - single-contributor handle aliasing between contribution and total was caught and fixed by separating FHE add operand order; covered by ACL privacy test.

### Verification

```bash
forge build
forge test --match-contract SpikeBTest -vv
forge test --match-contract SpikeCTest -vv
```

Result: compile success; SpikeBTest 2 passed; SpikeCTest 9 passed.

## Phase 3 — Walking Skeleton (local FHEVM mock)

Implemented:
- `src/FlapraiserFactory.sol` (beacon factory, schema).
- `src/FlapraiserLauncher.sol` (confidential contributions, settlement, launch branch).
- `test/Flapraiser.t.sol` (12 tests pass).
- `script/DeployFlapraiser.s.sol`.

### Verification

```bash
forge build
forge test --match-contract FlapraiserTest -vv
```

Result: compile success; FlapraiserTest 12 passed.

Note: local mock now includes cUSDC unwrap (wrapper) + swapper (transferFrom USDC, send BNB). Still mock swapper with fixed rate; testnet E2E and real Portal launch pending. Do not treat as working testnet prototype.
