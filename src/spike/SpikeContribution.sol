// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaMultiChainConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC7984Receiver} from "@openzeppelin/confidential-contracts/interfaces/IERC7984Receiver.sol";

contract SpikeContribution is ZamaMultiChainConfig, IERC7984Receiver {
    address public immutable token;

    mapping(address => euint64) private _contributions;
    euint64 private _totalRaised;

    event ContributionReceived(address indexed from);

    error OnlyToken();
    error ZeroAddress();

    constructor(address token_) {
        if (token_ == address(0)) revert ZeroAddress();
        token = token_;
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

        euint64 total = FHE.add(_totalRaised, amount);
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
}
