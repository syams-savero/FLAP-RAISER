// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaMultiChainConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC7984Receiver} from "@openzeppelin/confidential-contracts/interfaces/IERC7984Receiver.sol";

contract SpikeContribution is ZamaMultiChainConfig, IERC7984Receiver {
    address public immutable token;
    uint64 public immutable deadline;

    mapping(address => euint64) private _contributions;
    euint64 private _totalRaised;

    bool public settlementRequested;
    bool public settled;
    uint64 public clearedTotal;

    event ContributionReceived(address indexed from);
    event SettlementRequested(bytes32 totalRaisedHandle);
    event SettlementFinalized(uint64 clearTotal);

    error OnlyToken();
    error ZeroAddress();
    error SettlementTooEarly();
    error AlreadyRequested();
    error NotRequested();
    error AlreadySettled();

    constructor(address token_, uint64 deadline_) {
        if (token_ == address(0)) revert ZeroAddress();
        token = token_;
        deadline = deadline_;
        _totalRaised = FHE.asEuint64(0);
        FHE.allowThis(_totalRaised);
    }

    function onConfidentialTransferReceived(
        address,
        address from,
        euint64 amount,
        bytes calldata
    ) external override returns (bytes4) {
        if (msg.sender != token) revert OnlyToken();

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

    function contributionOf(address account) external view returns (euint64) {
        return _contributions[account];
    }

    function totalRaised() external view returns (euint64) {
        return _totalRaised;
    }

    function isContributionPubliclyDecryptable(address account) external view returns (bool) {
        return FHE.isPubliclyDecryptable(_contributions[account]);
    }

    function isTotalRaisedPubliclyDecryptable() external view returns (bool) {
        return FHE.isPubliclyDecryptable(_totalRaised);
    }

    function requestSettlement() external {
        if (block.timestamp < deadline) revert SettlementTooEarly();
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
}
