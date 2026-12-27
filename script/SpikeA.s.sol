// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console2} from "forge-std/Script.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {IPortal} from "src/flap/IPortal.sol";
import {MintLauncherFactory} from "src/spike/MintLauncherFactory.sol";
import {MintConfig} from "src/spike/MintLauncher.sol";

contract SpikeA is Script {
    address internal constant TOKEN_IMPL = 0x7777c57ff7dc441c1715b2e36fa581c48B782222;

    function run() external {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(pk);
        address portal = vm.envAddress("FLAP_POOL_PORTAL");
        IPortal hub = IPortal(portal);
        uint256 fee = hub.SALT_LOCK_FEE();

        bytes32 salt;
        uint256 counter;
        while (true) {
            salt = keccak256(abi.encodePacked("flapraiser-spike-a", counter));
            address predicted = Clones.predictDeterministicAddress(TOKEN_IMPL, salt, portal);
            if (uint16(uint160(predicted)) == 0x7777) break;
            counter++;
        }

        MintConfig memory cfg = MintConfig({
            name: "Spike Token",
            symbol: "SPIKE",
            meta: "spike",
            salt: salt,
            targetRaise: 1 ether,
            saleDuration: 1 days
        });

        vm.startBroadcast(pk);
        MintLauncherFactory factory = new MintLauncherFactory(portal, deployer);
        address launcher = hub.newLauncher{value: fee}(address(factory), abi.encode(cfg));
        vm.stopBroadcast();

        console2.log("factory", address(factory));
        console2.log("launcher", launcher);
        console2.log("fee", fee);
        console2.log("salt");
        console2.logBytes32(salt);
    }
}
