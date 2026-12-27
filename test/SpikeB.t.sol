// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {externalEuint64, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {MockConfidentialToken} from "./mocks/MockConfidentialToken.sol";
import {SpikeContribution} from "../src/spike/SpikeContribution.sol";

contract SpikeBTest is TestFhevm {
    MockConfidentialToken internal token;
    SpikeContribution internal receiver;

    address internal alice;
    address internal bob;

    function setUp() public override {
        super.setUp();
        token = new MockConfidentialToken();
        receiver = new SpikeContribution(address(token), uint64(block.timestamp + 1 days));

        alice = vm.createWallet("alice").addr;
        bob = vm.createWallet("bob").addr;
    }

    function _mint(address user, uint64 amount) internal {
        (externalEuint64 encryptedAmount, bytes memory inputProof) =
            encryptUint64(amount, address(token), user);
        vm.prank(user);
        token.mint(user, encryptedAmount, inputProof);
    }

    function test_privateContributionUpdatesEncryptedState() public {
        _mint(alice, 50);
        _mint(bob, 60);

        (externalEuint64 aliceEncrypted, bytes memory aliceProof) =
            encryptUint64(40, address(token), alice);
        vm.prank(alice);
        token.confidentialTransferAndCall(address(receiver), aliceEncrypted, aliceProof, "");

        (externalEuint64 aliceEncrypted2, bytes memory aliceProof2) =
            encryptUint64(10, address(token), alice);
        vm.prank(alice);
        token.confidentialTransferAndCall(address(receiver), aliceEncrypted2, aliceProof2, "");

        (externalEuint64 bobEncrypted, bytes memory bobProof) =
            encryptUint64(60, address(token), bob);
        vm.prank(bob);
        token.confidentialTransferAndCall(address(receiver), bobEncrypted, bobProof, "");

        assertEq(decrypt(receiver.contributionOf(alice), address(receiver), "alice"), 50);
        assertEq(decrypt(receiver.contributionOf(bob), address(receiver), "bob"), 60);
        assertEq(plaintextOf(receiver.totalRaised()), 110);
    }

    function test_callbackRejectsNonToken() public {
        vm.expectRevert(SpikeContribution.OnlyToken.selector);
        receiver.onConfidentialTransferReceived(address(0), alice, euint64.wrap(bytes32(0)), "");
    }
}
