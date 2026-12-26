// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {Hello} from "../src/Hello.sol";

contract HelloTest is Test {
    function test_add() public {
        Hello h = new Hello();
        assertEq(h.add(2, 3), 5);
    }
}
