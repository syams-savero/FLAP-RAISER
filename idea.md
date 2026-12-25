# Idea: Flapraiser — Private Fundraising Launcher di atas Flap Pool Launch

> Status: draft ide untuk BNB Privacy Hackathon, track **Flap — Privacy-Powered Token Launches**.
> Working title: **Flapraiser** — *Private fundraising on Flap Pool Launch (unofficial)*.
> Target: BSC Testnet (chainId 97), Flap Pool Launch + Zama FHEVM testnet.

---

## 1. Ringkasan Ide

Flapraiser adalah **Launcher custom untuk Flap Pool Launch** yang mengumpulkan kontribusi peserta secara **privat**:

- Peserta membayar dengan `cUSDCMock` (ERC-7984 confidential token dari Zama).
- **Nominal kontribusi per wallet terenkripsi**; publik hanya melihat bahwa sebuah wallet ikut, bukan berapa.
- Setelah deadline, hanya **total agregat** yang di-decrypt publik untuk memutuskan apakah target tercapai dan untuk menjadi `poolQuote` saat launch Flap.
- Kalau target tercapai, Launcher memanggil `Flap Pool Launch Portal.launchTaxTokenV2` sehingga token langsung masuk DEX pool dan LP di-burn.
- Kalau target gagal, peserta bisa refund secara privat dalam `cUSDCMock`.
- Setelah token live, bagian token peserta diklaim dalam bentuk **ERC-7984 wrapper token** supaya alokasi per peserta tetap privat sampai user sendiri memilih unwrap ke token likuid.

Ini adalah **pilihan desain privasi** (private fundraising), bukan klaim bahwa Flap punya vulnerability. Track Flap secara eksplisit menyebut *"private fundraising"* sebagai salah satu arah eksplorasi.

---

## 2. Kenapa Ide Ini (Basis Data/Teks)

- Track Flap meminta: *"Combine Flap’s programmable token launch infrastructure with privacy technology."*
- Kriteria penilaian:
  1. **Flap Pool Launch integration** — integrasi nyata ke Pool Launch.
  2. **Privacy design** — jelaskan apa yang dilindungi dan bagaimana privasinya bekerja.
  3. **Originality and utility** — manfaat untuk issuer/participant.
  4. **Working prototype** — demo alur launch end-to-end.
- Docs Flap:
  - Pool Launch = token langsung masuk DEX pool dalam satu transaksi, LP di-burn, tanpa bonding curve.
  - Launcher memegang seluruh mekanisme (pricing, caps, contributions, claims); Portal tidak membaca state internal Launcher.
  - Contoh resmi `MintLauncher` membuka `contributions` dan event `Contributed(account, amount)` ke publik.
  - Mainnet beta mewajibkan LauncherFactory diaudit dan di-enable Flap; BSC Testnet tersedia untuk testing.
- Zama:
  - FHEVM tersedia di BSC Testnet.
  - Tersedia `USDCMock` (ERC-20) dan `cUSDCMock` (ERC-7984 wrapper) untuk testnet.
  - OpenZeppelin menyediakan `ERC7984ERC20Wrapper`, `confidentialTransfer`, `confidentialTransferAndCall`, `unwrap` dua tahap, dan ACL.
- Competitor gallery (berdasarkan ringkasan yang terlihat):
  - Ramai di **sealed-bid / commit-reveal / uniform-price auction**.
  - Ada yang fokus **FHE/fixed-deposit/tax vault** (FogLaunch, CloakFlap) dan **ZK/stealth** (Poodfun, 404launch).
  - Flapraiser membedakan diri dengan: **nominal kontribusi arbitrer terenkripsi + tidak ada fase reveal + klaim token privat ERC-7984 + selective disclosure**.

---

## 3. Cara Kerja (Flow End-to-End)

### Fase 0 — Creator membuat Launcher
1. Creator mengisi konfigurasi: nama token, symbol, metadata, total supply, porsi pool, porsi sale, porsi creator, target/min raise, deadline, salt (di-mine agar token address berakhiran `0x7777`).
2. Frontend memanggil:
   ```
   Portal.newLauncher{value: Portal.SALT_LOCK_FEE()}(factory, abi.encode(config))
   ```
3. Portal memanggil `factory.newLauncher(creator, data)`, factory mendeploy Launcher (beacon proxy deterministik), dan Launcher memanggil `Portal.lockSalt` dari dirinya sendiri.
4. Portal mencatat Launcher dan emit `FlapNewLauncherCreated`.

### Fase 1 — Kontribusi privat
1. User wrap `USDCMock` → `cUSDCMock` (ERC-7984 wrapper).
2. User memanggil `cUSDCMock.confidentialTransferAndCall(launcher, encryptedAmount, inputProof, data)`.
3. Callback `onConfidentialTransferReceived(...)` di Launcher:
   - mencatat `contributions[from] = FHE.add(contributions[from], amount)`;
   - mencatat `totalRaised = FHE.add(totalRaised, amount)`;
   - memberi ACL: `FHE.allowThis(...)`, `FHE.allow(contributions[from], from)`;
   - emit event partisipasi **tanpa nominal**.
4. Nominal tetap terenkripsi; publik hanya melihat alamat peserta dan waktu transaksi.

### Fase 2 — Settlement
1. Setelah deadline, siapa pun memanggil `requestSettlement()` → `FHE.makePubliclyDecryptable(totalRaised)`.
2. Frontend/SDK melakukan **public decrypt** handle total → mendapat `(totalRaisedClear, decryptionProof)`.
3. Siapa pun memanggil `finalizeSettlement(totalRaisedClear, proof)`:
   - verifikasi `FHE.checkSignatures(...)`;
   - replay-protected (hanya sekali);
   - jika total < minRaise → status gagal, refund privat dibuka;
   - jika total >= minRaise → mulai unwrap `cUSDCMock` ke `USDCMock` (dua tahap: `unwrap` request → public decrypt handle unwrap → `finalizeUnwrap`).

### Fase 3 — Launch ke Flap Pool Launch
1. Setelah `USDCMock` masuk ke Launcher, panggil `launch()`:
   - parameter `poolQuote = totalRaised` (atau hasil swap jika quote mode native BNB);
   - supply dibagi: `poolToken` (misal 50%) masuk pool; `saleReserve` (misal 40%) untuk peserta; `creatorShare` (misal 10%) untuk creator;
   - `Distribution`: `EXPLICIT`, `strategy = Launcher`, amount = `saleReserve + creatorShare`;
   - set `LaunchExtensionHelper.encodeCreator(creator)`.
2. Portal membuat tax token, seed pool, burn LP, dan memanggil `initializeDistribution` ke Launcher.
3. Launcher menerima supply non-pool. Creator share ditransfer ke creator; sale reserve di-wrap ke `ConfidentialFlapToken` (ERC-7984 wrapper).
4. Token live di DEX.

### Fase 4 — Klaim token privat
1. Peserta memanggil `claimPrivate()`.
2. Launcher menghitung alokasi terenkripsi:
   ```
   units = FHE.mulDiv(contributions[msg.sender], reserveUnits, totalRaisedClear)
   ```
3. Launcher mengirim confidential wrapper token ke peserta via `confidentialTransfer`.
4. Peserta dapat:
   - user-decrypt saldo sendiri;
   - hold/transfer secara confidential;
   - unwrap ke Flap token likuid kapan pun (dua tahap; nominal menjadi publik saat unwrap).

### Fase 5 — Refund privat (jika gagal)
1. `claimRefund()` memanggil `cUSDCMock.confidentialTransfer` untuk mengembalikan kontribusi terenkripsi peserta.
2. Nominal refund tidak terlihat publik.

### Fase 6 — Selective disclosure (opsional, pembeda)
1. Peserta bisa memanggil `grantDisclosure(auditor)`.
2. Launcher memanggil `FHE.allow(contributions[msg.sender], auditor)`.
3. Auditor dapat user-decrypt handle kontribusi peserta tersebut.
4. Batasan: ACL grant tidak bisa dicabut dari handle lama; dokumentasikan.

---

## 4. Fitur

### MVP (wajib)
- **Create Launcher privat** lewat Flap Portal + factory custom.
- **Private contribute** dengan `cUSDCMock` + Zama FHE (via `confidentialTransferAndCall`).
- **Encrypted accounting**: per-user contribution + totalRaised.
- **Aggregate-only settlement**: public decrypt hanya total; verifikasi proof + anti-replay.
- **Refund privat** saat raise gagal.
- **Launch otomatis/manual ke Flap** via `launchTaxTokenV2` setelah settlement sukses.
- **Private claim** token via ERC-7984 wrapper; user bisa unwrap nantinya.
- **Creator share** dan **sale reserve** distribution yang jelas.
- **Frontend**: create launch, contribute, status, settlement, refund, claim, unwrap.
- **Dokumentasi**: README, PRIVACY.md, PROOF.md, SUBMISSION.md.
- **Testing**: unit test FHEVM + fork test Flap + live testnet E2E.

### Fitur pendukung / nice-to-have
- Selective disclosure untuk auditor (ACL).
- UI “what is private” / privacy matrix.
- Encrypted balance viewer untuk peserta.
- Script mine salt (0x7777) dan script deployment.
- Metadata IPFS untuk token.
- Label status: Open / Awaiting settlement / Failed / Launched.
- Link explorer untuk tx dan token.

### Stretch (hanya setelah MVP)
- Observer access untuk confidential claim balance.
- Stealth address / fresh-address flow untuk anonymitas identitas.
- Encrypted per-wallet cap / anti-sybil berbasis data terenkripsi.
- Over-subscription handling lebih canggih (pro-rata + refund excess).
- Flap Vault untuk private tax/reward distribution.
- Indexer ringan untuk daftar participant.

### Non-goals
- Mainnet deployment / audit factory untuk mainnet beta.
- Zama mainnet di BNB (belum tersedia untuk hackathon).
- Mengklaim “fully anonymous” atau “no data leak”.
- Bonding curve, tax vault kompleks, graph wallet/sybil.
- Bikin primitif kripto/token sendiri.

---

## 5. Arsitektur Teknis

```
Browser (Next.js + wagmi/viem + Zama SDK)
   ├─ BSC Testnet RPC
   ├─ Zama relayer (encrypt input, user decrypt, public decrypt)
   └─ Contracts:
        ├─ Flap Pool Launch Portal (0x000042108465206185A077Edc3F3fd2b49060000)
        ├─ FlapraiserFactory (LauncherFactoryBase + beacon proxy)
        ├─ FlapraiserLauncher (LauncherBase + IStrategy + IERC7984Receiver + FHE)
        ├─ cUSDCMock / USDCMock (Zama testnet mocks)
        └─ ConfidentialFlapToken (ERC7984ERC20Wrapper untuk token hasil launch)
```

### Komponen kontrak
- **`FlapraiserFactory`**
  - `LauncherFactoryBase`, deploy beacon proxy deterministik, `launcherDataSchema`, Guardian-only upgrade.
- **`FlapraiserLauncher`**
  - `LauncherBase`, `Initializable`, `IStrategy`, `IERC7984Receiver`, config FHEVM.
  - State: `hub`, `creator`, `launchSalt`, `totalRaised` (euint64), `contributions` mapping, flags settlement/launch/refund/claim, `token`, `pool`, `confidentialToken`.
  - Fungsi: `initialize`, callback contribution, `requestSettlement`, `finalizeSettlement`, `launch`, `initializeDistribution`, `claimRefund`, `claimPrivate`, `grantDisclosure`, `description`.
- **`ConfidentialFlapToken`**
  - Wrapper tipis di atas `ERC7984ERC20Wrapper` untuk token 18 desimal → wrapper 6 desimal (rate `1e12`).
- **Base Flap**
  - Copy `src/flap/*` dari `flap-sh/FlapPoolLaunchVaultExample`: `LauncherBase`, `LauncherFactoryBase`, `IPortal`, `Distribution`, `IStrategy`, `LauncherHelper`, `LaunchExtensionHelper`, `IVaultSchemas`.

### Angka contoh
- `USDCMock` / `cUSDCMock`: 6 desimal.
- Token Flap: 18 desimal.
- `totalSupply = 1_000_000e18`
- `poolToken = 500_000e18` (50%)
- `saleReserve = 400_000e18` (40%)
- `creatorShare = 100_000e18` (10%)
- `minRaise = 2_000e6` (USDCMock)
- `reserveUnits = saleReserve / 1e12 = 4e11` (unit wrapper 6 desimal, aman di `euint64`)

---

## 6. Privacy Model & Threat Model

### Publik vs privat

| Data | Status |
|---|---|
| Alamat participant, waktu transaksi | Publik (blockchain) |
| Nominal kontribusi per wallet | **Terenkripsi** (hanya user + kontrak via ACL) |
| Total raised selama sale | **Terenkripsi** |
| Total raised saat settlement | **Publik** (dibuka untuk `poolQuote` Flap) |
| Alokasi klaim per user | **Terenkripsi** di wrapper sampai user unwrap |
| Alamat creator, Launcher, token, pool | Publik (Flap Portal/event) |
| Wrap/unwrap amount ke ERC-20 | Publik saat user wrap/unwrap |
| Trade dan holder token setelah launch | Publik (DEX/token) |

### Trust assumptions
- Zama KMS/relayer/coprocessor untuk enkripsi, decryption proof, dan ACL.
- Flap Portal untuk pembuatan token/pool dan validasi launch.
- Mock token `USDCMock` / `cUSDCMock` di testnet.
- Tidak ada jaminan anonimitas identitas; alamat dan timing tetap publik.

### Batasan yang harus ditulis jujur
- Nominal wrap/unwrap ERC-20 terlihat publik; timing wrap → contribute bisa mengaitkan nominal.
- Total settlement terbuka karena dibutuhkan Flap.
- ACL grant tidak bisa dicabut dari handle lama.
- Kompatibilitas token Flap (tax token) dengan ERC-7984 wrapper **belum terbukti**; wajib dites di fork (wrapper OZ tidak mendukung fee-on-transfer/deflationary/rebasing).
- Flap mainnet beta butuh factory diaudit & di-enable; prototype di testnet.

---

## 7. Best Practice Keamanan (Checklist)

- **Threat model dulu**: tulis aset, aktor, data publik/privat, trust boundary.
- **Ikuti aturan Flap**: factory `onlyHub`, Launcher lock salt sendiri, `msg.value` exact, launch sekali, `encodeCreator` hanya Launcher, upgrade Guardian-only, `initializeDistribution` once.
- **ACL Zama**:
  - `FHE.allowThis` untuk setiap handle yang disimpan;
  - `FHE.allow` hanya ke user berhak;
  - `FHE.allowTransient` saat passing handle ke token;
  - cek `FHE.isSenderAllowed` untuk handle dari pemanggil;
  - jangan `makePubliclyDecryptable` untuk kontribusi individu;
  - gunakan `FHE.select` + encrypted error code, bukan `require` pada kondisi terenkripsi;
  - ukur HCU.
- **Decryption proof**: `FHE.checkSignatures` + flag replay-protected.
- **Solidity**: CEI + `nonReentrant`, jangan `tx.origin`, safe transfer library, batasi dana/testnet, cek overflow, one-time flags.
- **Testing**: `TestFhevm` lokal, fork test Portal asli, test unauthorized/wrong proof/double claim/refund/launch, ukur HCU, verifikasi kontrak di explorer.
- **Jangan bikin dari nol**: pakai Flap base + OpenZeppelin ERC-7984 + Zama testnet.

---

## 8. Yang Masih Perlu Divalidasi (Open Questions)

1. Apakah factory custom bisa `Portal.newLauncher` langsung di BSC Testnet, atau harus di-enable Flap?
2. Apakah `USDCMock` enabled sebagai quote token di Portal testnet (`launchQuoteConfig`)?
3. Apakah callback `confidentialTransferAndCall` memberi ACL yang cukup untuk Launcher?
4. Apakah token Flap (tax token) kompatibel dengan `ERC7984ERC20Wrapper`? Cek di fork.
5. Bagaimana stabilitas relayer/KMS Zama testnet untuk demo public decrypt?
6. Berapa HCU/gas nyata untuk flow contribution, settlement, claim?

---

## 9. Deliverable Submission

- Repo publik: kontrak, test, script, frontend, README, dokumentasi.
- App website live di BSC Testnet (Vercel/Netlify).
- X post/thread: problem, cara kerja, demo, tx proof, apa yang privat vs publik.
- Video pitch: problem → demo end-to-end → privacy design → integrasi Flap → batasan.
- `PRIVACY.md` + `PROOF.md` berisi tx hash dan contract addresses.
- Mapping ke 4 kriteria Flap.

---

## 10. Referensi

- Flap Pool Launch Basic Mechanism: https://docs.flap.sh/en/flap/v2/developers/pool-launch/basic-and-mechanism
- Flap Build on Pool Launch: https://docs.flap.sh/en/flap/v2/developers/pool-launch/build-on-pool-launch
- Flap Deployed Addresses: https://docs.flap.sh/en/flap/v2/developers/deployed-contract-addresses
- Flap Example Repo: https://github.com/flap-sh/FlapPoolLaunchVaultExample
- Zama Chains & RPC: https://docs.zama.org/protocol/solidity-guides/foundry/reference/chains-and-rpc
- Zama Foundry Quickstart: https://docs.zama.org/protocol/solidity-guides/foundry/quickstart
- Zama ACL: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/acl
- Zama Encrypted Inputs: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/inputs
- Zama Public Decryption: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/public-decryption
- Zama Types: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/types
- Zama Error Handling: https://docs.zama.org/protocol/solidity-guides/confidential-smart-contracts/logics/error_handling
- OpenZeppelin ERC-7984: https://docs.openzeppelin.com/confidential-contracts/api/token
- Zama Confidential Wrapper: https://docs.zama.org/protocol/tokens/confidential-wrapper
- Zama KMS: https://docs.zama.org/protocol/protocol/overview/kms
- Solidity Security Considerations: https://docs.soliditylang.org/en/latest/security-considerations.html
- HackQuest BNB Privacy Hackathon: https://www.hackquest.io/hackathons/BNB-Privacy-Hackathon
