// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {IPortalTypes, IPortal} from "src/flap/IPortal.sol";
import {Initializable} from "@openzeppelin-contracts-upgradeable/proxy/utils/Initializable.sol";
import {LauncherBase} from "src/flap/LauncherBase.sol";
import {Distribution, DistributionTarget} from "src/flap/Distribution.sol";
import {IStrategy} from "src/flap/IStrategy.sol";
import {LaunchExtensionHelper} from "src/flap/LaunchExtensionHelper.sol";
import {SafeTransferLib} from "solady/utils/SafeTransferLib.sol";
import {LauncherDescription} from "src/flap/LauncherHelper.sol";
import {IERC7984Receiver} from "@openzeppelin/confidential-contracts/interfaces/IERC7984Receiver.sol";
import {IERC7984ERC20Wrapper} from "@openzeppelin/confidential-contracts/interfaces/IERC7984ERC20Wrapper.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @notice Payload the creator passes to `Portal.newLauncher(factory, abi.encode(LaunchConfig))`.
struct LaunchConfig {
    string name;
    string symbol;
    string meta;
    bytes32 salt;
    uint256 totalSupply;
    uint256 poolToken;
    uint256 saleReserve;
    uint256 creatorShare;
    uint64 minRaise;
    uint256 saleDuration;
    address confidentialToken;
    address swapper;
}

contract FlapraiserLauncher is LauncherBase, Initializable, IStrategy, IERC7984Receiver {
    using SafeTransferLib for address;

    uint256 public constant TOTAL_SUPPLY_DEFAULT = 1_000_000 ether;

    address public hub;
    address public creator;
    bytes32 public launchSalt;

    LaunchConfig internal _config;

    mapping(address => euint64) private _contributions;
    euint64 private _totalRaised;

    bool public settlementRequested;
    bool public settled;
    uint64 public clearedTotal;

    address public usdcToken;
    bytes32 public unwrapRequestId;
    bool public unwrapRequested;
    bool public unwrapFinalized;

    uint256 public saleDeadline;

    bool public launched;
    bool internal launching;
    bool internal distributionInitialized;

    address public token;
    address public pool;

    event ContributionReceived(address indexed from);
    event SettlementRequested(bytes32 totalRaisedHandle);
    event SettlementFinalized(uint64 clearTotal);
    event Launched(address indexed token, address indexed pool, uint256 poolQuote, uint256 poolToken);

    error InvalidConfig();
    error OnlyToken();
    error ZeroAddress();
    error SettlementTooEarly();
    error AlreadyRequested();
    error NotRequested();
    error AlreadySettled();
    error TargetNotMet();
    error AlreadyLaunched();
    error LaunchInProgress();
    error UnauthorizedDistribution();
    error InvalidDistributionAmount();
    error NoSwapper();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address hub_, address creator_, LaunchConfig calldata c) external payable initializer {
        if (hub_ == address(0) || creator_ == address(0)) revert InvalidConfig();
        if (c.salt == bytes32(0) || c.totalSupply == 0 || c.poolToken == 0 || c.saleReserve == 0 || c.creatorShare == 0) revert InvalidConfig();
        if (c.poolToken + c.saleReserve + c.creatorShare != c.totalSupply) revert InvalidConfig();
        if (c.minRaise == 0 || c.saleDuration == 0 || c.confidentialToken == address(0)) revert InvalidConfig();

        // Zama coprocessor must be set explicitly for proxies (not via constructor).
        FHE.setCoprocessor(ZamaConfig.getCoprocessorConfig());

        hub = hub_;
        creator = creator_;
        launchSalt = c.salt;
        _config = c;
        saleDeadline = block.timestamp + c.saleDuration;
        usdcToken = IERC7984ERC20Wrapper(c.confidentialToken).underlying();

        _totalRaised = FHE.asEuint64(0);
        FHE.allowThis(_totalRaised);

        uint256 fee = IPortal(hub_).SALT_LOCK_FEE();
        if (msg.value != fee) revert InvalidConfig();
        IPortal(hub_).lockSalt{value: fee}(c.salt, uint8(IPortalTypes.LaunchKind.DIRECT_V2_POOL_TAX));
    }

    function _getHub() internal view override returns (address) {
        return hub;
    }

    function _description() internal view override returns (LauncherDescription memory d) {
        d.name = _config.name;
        d.symbol = _config.symbol;
        d.quoteToken = address(0);
        d.targetRaise = uint256(_config.minRaise) * 1e12;
        d.poolTokenRatio = (_config.poolToken * 1e18) / _config.totalSupply;
        d.titleZh = unicode"隐私募资发射";
        d.titleEn = "Private fundraising launch";
        d.summaryZh = unicode"加密贡献，公开结算，Flap 发射。";
        d.summaryEn = "Encrypted contributions, public settlement, Flap launch.";
    }

    // Contribution callback
    function onConfidentialTransferReceived(
        address,
        address from,
        euint64 amount,
        bytes calldata
    ) external override returns (bytes4) {
        if (msg.sender != _config.confidentialToken) revert OnlyToken();

        euint64 next = FHE.add(_contributions[from], amount);
        _contributions[from] = next;
        FHE.allowThis(next);
        FHE.allow(next, from);

        euint64 total = FHE.add(amount, _totalRaised);
        _totalRaised = total;
        FHE.allowThis(total);

        emit ContributionReceived(from);
        return IERC7984Receiver.onConfidentialTransferReceived.selector;
    }

    function isContributionPubliclyDecryptable(address account) external view returns (bool) {
        return FHE.isPubliclyDecryptable(_contributions[account]);
    }

    function isTotalRaisedPubliclyDecryptable() external view returns (bool) {
        return FHE.isPubliclyDecryptable(_totalRaised);
    }

    function contributionHandle(address account) external view returns (bytes32) {
        return euint64.unwrap(_contributions[account]);
    }

    function contributionOf(address account) external view returns (euint64) {
        return _contributions[account];
    }

    function totalRaisedHandle() external view returns (bytes32) {
        return euint64.unwrap(_totalRaised);
    }

    function totalRaised() external view returns (euint64) {
        return _totalRaised;
    }

    // Settlement
    function requestSettlement() external {
        if (block.timestamp < saleDeadline) revert SettlementTooEarly();
        if (settlementRequested) revert AlreadyRequested();

        settlementRequested = true;
        FHE.makePubliclyDecryptable(_totalRaised);

        emit SettlementRequested(FHE.toBytes32(_totalRaised));
    }

    function finalizeSettlement(uint64 clearTotal, bytes calldata decryptionProof) external {
        if (!settlementRequested) revert NotRequested();
        if (settled) revert AlreadySettled();

        bytes32[] memory handles = new bytes32[](1);
        handles[0] = FHE.toBytes32(_totalRaised);

        FHE.checkSignatures(handles, abi.encode(clearTotal), decryptionProof);

        settled = true;
        clearedTotal = clearTotal;

        emit SettlementFinalized(clearTotal);
    }

    function requestUnwrap() external {
        if (!settled) revert NotRequested();
        if (clearedTotal < _config.minRaise) revert TargetNotMet();
        if (unwrapRequested) revert AlreadyRequested();

        unwrapRequested = true;
        unwrapRequestId = IERC7984ERC20Wrapper(_config.confidentialToken).unwrap(
            address(this),
            address(this),
            FHE.toExternal(_totalRaised),
            ""
        );
    }

    function finalizeUnwrap(uint64 clearAmount, bytes calldata decryptionProof) external {
        if (!unwrapRequested) revert NotRequested();
        if (unwrapFinalized) revert AlreadySettled();

        IERC7984ERC20Wrapper(_config.confidentialToken).finalizeUnwrap(
            unwrapRequestId,
            clearAmount,
            decryptionProof
        );
        unwrapFinalized = true;
    }

    // Launch
    function launch() external {
        if (!settled) revert NotRequested();
        if (!unwrapFinalized) revert NotRequested();
        if (clearedTotal < _config.minRaise) revert TargetNotMet();
        if (launched) revert AlreadyLaunched();
        if (launching) revert LaunchInProgress();

        if (IERC20(usdcToken).balanceOf(address(this)) < clearedTotal) revert TargetNotMet();

        IERC20(usdcToken).approve(_config.swapper, clearedTotal);

        uint256 bnbOut;
        if (_config.swapper != address(0)) {
            bnbOut = ISwapper(_config.swapper).swap(clearedTotal);
        } else {
            revert NoSwapper();
        }
        if (bnbOut == 0) revert TargetNotMet();

        IPortalTypes.CreateTaxTokenParams memory p;
        p.name = _config.name;
        p.symbol = _config.symbol;
        p.meta = _config.meta;
        p.totalSupply = _config.totalSupply;
        p.salt = launchSalt;
        p.quoteToken = address(0);
        p.dexId = 0;
        p.poolQuote = bnbOut;
        p.poolToken = _config.poolToken;
        p.buyTaxRate = 300;
        p.sellTaxRate = 500;
        p.taxDuration = 30 days;
        p.antiFarmerDuration = 1 days;
        p.feeConfigs = _feeConfigs();
        p.antiSniperMode = 0;
        p.exemptWindow = 0;
        p.exemptAddrs = new address[](0);
        p.creatorBuyQuote = 0;
        (p.extensionID, p.extensionData) = LaunchExtensionHelper.encodeCreator(creator);
        p.commissionReceiver = address(0);

        Distribution memory dist = Distribution({
            target: DistributionTarget.EXPLICIT,
            strategy: address(this),
            amount: uint128(_config.saleReserve + _config.creatorShare),
            configData: ""
        });

        IPortalTypes.CreatorBuyParams memory creatorBuy;

        launching = true;
        (address token_, address pool_) = IPortal(hub).launchTaxTokenV2{value: bnbOut}(p, dist, creatorBuy);
        launching = false;

        launched = true;
        token = token_;
        pool = pool_;
        emit Launched(token_, pool_, bnbOut, _config.poolToken);
    }

    /// @inheritdoc IStrategy
    function initializeDistribution(address token_, uint256 amount, bytes calldata, bytes32) external override onlyHub {
        if (!launching || distributionInitialized) revert UnauthorizedDistribution();
        if (token_ == address(0) || amount != _config.saleReserve + _config.creatorShare) revert InvalidDistributionAmount();

        distributionInitialized = true;
        token = token_;

        token_.safeTransferFrom(msg.sender, address(this), amount);
        emit FlapDistributionInitialized(token_, amount);
    }

    function _feeConfigs() private view returns (IPortalTypes.FeeConfig[] memory fees) {
        fees = new IPortalTypes.FeeConfig[](3);
        fees[0] = IPortalTypes.FeeConfig({feeType: IPortalTypes.FeeSlotType.DEFLATION, bps: 1000, configData: ""});
        fees[1] = IPortalTypes.FeeConfig({feeType: IPortalTypes.FeeSlotType.LP_BPS, bps: 1500, configData: ""});
        fees[2] = IPortalTypes.FeeConfig({
            feeType: IPortalTypes.FeeSlotType.DIVIDEND,
            bps: 7500,
            configData: abi.encode(
                IPortalTypes.FeeConfigDividend({
                    dividendToken: address(0),
                    minimumShareBalance: _config.totalSupply / 1000
                })
            )
        });
    }

    receive() external payable {}
    fallback() external payable {}
}

interface ISwapper {
    function swap(uint256 amount) external returns (uint256);
}
