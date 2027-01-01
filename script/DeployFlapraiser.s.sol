// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script} from "forge-std/Script.sol";
import {FlapraiserFactory} from "../src/FlapraiserFactory.sol";

contract DeployFlapraiser is Script {
    function run() external {
        address hub = vm.envAddress("FLAP_POOL_PORTAL");
        address guardian = vm.envAddress("GUARDIAN");
        vm.startBroadcast();
        FlapraiserFactory factory = new FlapraiserFactory(hub, guardian);
        vm.stopBroadcast();
    }
}
