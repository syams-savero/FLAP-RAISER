// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {externalEuint32} from "encrypted-types/EncryptedTypes.sol";
import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {FheSmoke} from "../src/FheSmoke.sol";

contract FheSmokeTest is TestFhevm {
    FheSmoke internal smoke;
    address internal alice = makeAddr("alice");

    function setUp() public override {
        super.setUp();
        smoke = new FheSmoke();
    }

    function test_increment() public {
        (externalEuint32 v, bytes memory proof) = encryptUint32(5, address(smoke), alice);

        vm.prank(alice);
        smoke.increment(v, proof);

        assertEq(decryptPublic(smoke.getCount()), 5);
    }
}
