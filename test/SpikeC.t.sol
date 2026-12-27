// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {FHE, externalEuint64, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {MockConfidentialToken} from "./mocks/MockConfidentialToken.sol";
import {SpikeContribution} from "../src/spike/SpikeContribution.sol";

contract SpikeCTest is TestFhevm {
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

    function _contribute(address user, uint64 amount) internal {
        (externalEuint64 encryptedAmount, bytes memory inputProof) =
            encryptUint64(amount, address(token), user);
        vm.prank(user);
        token.confidentialTransferAndCall(address(receiver), encryptedAmount, inputProof, "");
    }

    function test_requestSettlementBeforeDeadlineReverts() public {
        vm.expectRevert(SpikeContribution.SettlementTooEarly.selector);
        receiver.requestSettlement();
    }

    function test_requestSettlementMarksRequestedAndEmitsHandle() public {
        vm.warp(receiver.deadline());
        receiver.requestSettlement();
        assertTrue(receiver.settlementRequested());
    }

    function test_requestSettlementOnlyOnce() public {
        vm.warp(receiver.deadline());
        receiver.requestSettlement();

        vm.expectRevert(SpikeContribution.AlreadyRequested.selector);
        receiver.requestSettlement();
    }

    function test_finalizeSettlementVerifiesProofAndStoresTotal() public {
        _mint(alice, 50);
        _mint(bob, 60);

        _contribute(alice, 40);
        _contribute(alice, 10);
        _contribute(bob, 60);

        vm.warp(receiver.deadline());
        receiver.requestSettlement();

        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(receiver.totalRaised());
        assertEq(clear, 110);

        receiver.finalizeSettlement(clear, proof);
        assertTrue(receiver.settled());
        assertEq(receiver.clearedTotal(), 110);
    }

    function test_finalizeSettlementReplayReverts() public {
        _mint(alice, 50);
        _mint(bob, 60);

        _contribute(alice, 40);
        _contribute(alice, 10);
        _contribute(bob, 60);

        vm.warp(receiver.deadline());
        receiver.requestSettlement();

        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(receiver.totalRaised());
        receiver.finalizeSettlement(clear, proof);

        vm.expectRevert(SpikeContribution.AlreadySettled.selector);
        receiver.finalizeSettlement(clear, proof);
    }

    function test_finalizeSettlementBeforeRequestReverts() public {
        vm.expectRevert(SpikeContribution.NotRequested.selector);
        receiver.finalizeSettlement(0, "");
    }

    function test_finalizeSettlementInvalidProofReverts() public {
        _mint(alice, 50);
        _contribute(alice, 40);

        vm.warp(receiver.deadline());
        receiver.requestSettlement();

        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(receiver.totalRaised());
        bytes memory badProof = proof;
        badProof[badProof.length - 1] ^= 0x01;

        vm.expectRevert();
        receiver.finalizeSettlement(clear, badProof);

        vm.expectRevert();
        receiver.finalizeSettlement(clear + 1, proof);
    }

    function test_requestSettlementWithEmptyTotal() public {
        vm.warp(receiver.deadline());
        receiver.requestSettlement();
        assertTrue(receiver.settlementRequested());

        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(receiver.totalRaised());
        assertEq(clear, 0);

        receiver.finalizeSettlement(clear, proof);
        assertTrue(receiver.settled());
        assertEq(receiver.clearedTotal(), 0);
    }

    function test_individualContributionStaysPrivate() public {
        _mint(alice, 50);
        _contribute(alice, 40);

        assertFalse(receiver.isContributionPubliclyDecryptable(alice));

        vm.warp(receiver.deadline());
        receiver.requestSettlement();

        assertTrue(receiver.isTotalRaisedPubliclyDecryptable());
        assertFalse(receiver.isContributionPubliclyDecryptable(alice));
    }
}