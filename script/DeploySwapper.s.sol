// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script} from "forge-std/Script.sol";
import {FlapraiserSwapper} from "../src/FlapraiserSwapper.sol";

contract DeploySwapper is Script {
    function run() external {
        address usdc = vm.envAddress("USDC_MOCK");
        uint256 rate = vm.envUint("SWAPPER_RATE");
        vm.startBroadcast();
        FlapraiserSwapper swapper = new FlapraiserSwapper(usdc, rate);
        vm.stopBroadcast();
    }
}
