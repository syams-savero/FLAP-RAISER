// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @notice Testnet-only swapper for Flapraiser: converts USDCMock (6 decimals) to BNB at a fixed rate.
/// @dev Not audited. Holds BNB liquidity and sends BNB from its own balance. Replace with a real DEX router for production.
contract FlapraiserSwapper {
    using SafeERC20 for IERC20;

    address public immutable usdc;
    uint256 public immutable rate; // BNB wei per 1 USDC unit

    constructor(address usdc_, uint256 rate_) {
        usdc = usdc_;
        rate = rate_;
    }

    receive() external payable {}

    function swap(uint256 usdcAmount) external returns (uint256 bnbOut) {
        IERC20(usdc).safeTransferFrom(msg.sender, address(this), usdcAmount);
        bnbOut = usdcAmount * rate;
        require(address(this).balance >= bnbOut, "insufficient BNB");
        (bool ok,) = payable(msg.sender).call{value: bnbOut}("");
        require(ok, "BNB transfer failed");
    }
}

