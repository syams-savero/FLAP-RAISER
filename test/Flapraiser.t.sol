// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {FHE, externalEuint64, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {MockConfidentialToken} from "./mocks/MockConfidentialToken.sol";
import {FlapraiserFactory} from "../src/FlapraiserFactory.sol";
import {FlapraiserLauncher, LaunchConfig} from "../src/FlapraiserLauncher.sol";
import {IPortalTypes, IPortal} from "src/flap/IPortal.sol";
import {Distribution} from "src/flap/Distribution.sol";
import {IStrategy} from "src/flap/IStrategy.sol";
import {LauncherRecord} from "src/flap/ILauncher.sol";

contract MockERC20 {
    string public name;
    string public symbol;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory n, string memory s) {
        name = n;
        symbol = s;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        if (allowance[from][msg.sender] != type(uint256).max) {
            allowance[from][msg.sender] -= amount;
        }
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract MockSwapper {
    receive() external payable {}

    function swap(uint64 amount) external returns (uint256) {
        uint256 out = amount;
        payable(msg.sender).transfer(out);
        return out;
    }
}

contract MockPortal {
    uint256 public saltFee;

    function setSaltFee(uint256 fee) external {
        saltFee = fee;
    }

    function SALT_LOCK_FEE() external view returns (uint256) {
        return saltFee;
    }

    function lockSalt(bytes32, uint8) external payable {}

    function newLauncher(address factory, bytes calldata data) external payable returns (address) {
        return IFactory(factory).newLauncher{value: msg.value}(msg.sender, data);
    }

    function launchTaxTokenV2(
        IPortalTypes.CreateTaxTokenParams calldata p,
        Distribution calldata dist,
        IPortalTypes.CreatorBuyParams calldata
    ) external payable returns (address token, address pool) {
        token = address(new MockERC20("FlapToken", "FLAP"));
        pool = address(0xBEEF);
        MockERC20(token).mint(address(this), dist.amount);
        MockERC20(token).approve(msg.sender, dist.amount);
        IStrategy(msg.sender).initializeDistribution(token, dist.amount, "", bytes32(0));
        return (token, pool);
    }

    function getLauncher(address) external view returns (LauncherRecord memory) {
        return LauncherRecord({launcherFactory: address(0)});
    }
}

interface IFactory {
    function newLauncher(address creator, bytes calldata data) external payable returns (address);
}

contract FlapraiserTest is TestFhevm {
    MockPortal internal portal;
    MockSwapper internal swapper;
    FlapraiserFactory internal factory;
    MockConfidentialToken internal ctoken;

    address internal alice;
    address internal bob;

    function setUp() public override {
        super.setUp();
        portal = new MockPortal();
        swapper = new MockSwapper();
        vm.deal(address(swapper), 1 ether);

        factory = new FlapraiserFactory(address(portal), address(this));
        ctoken = new MockConfidentialToken();

        alice = vm.createWallet("alice").addr;
        bob = vm.createWallet("bob").addr;
    }

    function _config() internal view returns (LaunchConfig memory) {
        return LaunchConfig({
            name: "Flapraiser",
            symbol: "FLAPR",
            meta: "ipfs://meta",
            salt: bytes32(uint256(1)),
            totalSupply: 1_000_000 ether,
            poolToken: 500_000 ether,
            saleReserve: 250_000 ether,
            creatorShare: 250_000 ether,
            minRaise: 110,
            saleDuration: 1 days,
            confidentialToken: address(ctoken),
            swapper: address(swapper)
        });
    }

    function _createLauncher() internal returns (FlapraiserLauncher) {
        bytes memory data = abi.encode(_config());
        address l = portal.newLauncher{value: 0}(address(factory), data);
        return FlapraiserLauncher(payable(l));
    }

    function _mint(address user, uint64 amount) internal {
        (externalEuint64 encryptedAmount, bytes memory inputProof) =
            encryptUint64(amount, address(ctoken), user);
        vm.prank(user);
        ctoken.mint(user, encryptedAmount, inputProof);
    }

    function _contributeTo(FlapraiserLauncher launcher, address user, uint64 amount) internal {
        (externalEuint64 encryptedAmount, bytes memory inputProof) =
            encryptUint64(amount, address(ctoken), user);
        vm.prank(user);
        ctoken.confidentialTransferAndCall(address(launcher), encryptedAmount, inputProof, "");
    }

    function test_createLauncherAndContribute() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _mint(bob, 60);

        _contributeTo(launcher, alice, 40);
        _contributeTo(launcher, alice, 10);
        _contributeTo(launcher, bob, 60);

        assertEq(plaintextOf(launcher.contributionOf(alice)), 50);
        assertEq(plaintextOf(launcher.totalRaised()), 110);
    }

    function test_settlementAndLaunchSuccess() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _mint(bob, 60);
        _contributeTo(launcher, alice, 40);
        _contributeTo(launcher, alice, 10);
        _contributeTo(launcher, bob, 60);

        vm.warp(block.timestamp + 1 days);
        launcher.requestSettlement();
        assertTrue(launcher.settlementRequested());

        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(launcher.totalRaised());
        assertEq(clear, 110);
        launcher.finalizeSettlement(clear, proof);
        assertTrue(launcher.settled());

        launcher.launch();
        assertTrue(launcher.launched());
    }

    function test_settlementReplayReverts() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _contributeTo(launcher, alice, 40);

        vm.warp(block.timestamp + 1 days);
        launcher.requestSettlement();
        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(launcher.totalRaised());
        launcher.finalizeSettlement(clear, proof);

        vm.expectRevert(FlapraiserLauncher.AlreadySettled.selector);
        launcher.finalizeSettlement(clear, proof);
    }

    function test_launchTargetNotMetReverts() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _contributeTo(launcher, alice, 40);

        vm.warp(block.timestamp + 1 days);
        launcher.requestSettlement();
        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(launcher.totalRaised());
        launcher.finalizeSettlement(clear, proof);

        vm.expectRevert(FlapraiserLauncher.TargetNotMet.selector);
        launcher.launch();
    }

    function test_requestSettlementBeforeDeadlineReverts() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _contributeTo(launcher, alice, 40);

        vm.expectRevert(FlapraiserLauncher.SettlementTooEarly.selector);
        launcher.requestSettlement();
    }

    function test_finalizeSettlementInvalidProofReverts() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _contributeTo(launcher, alice, 40);

        vm.warp(block.timestamp + 1 days);
        launcher.requestSettlement();
        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(launcher.totalRaised());

        bytes memory badProof = proof;
        badProof[badProof.length - 1] ^= 0x01;
        vm.expectRevert();
        launcher.finalizeSettlement(clear, badProof);

        vm.expectRevert();
        launcher.finalizeSettlement(clear + 1, proof);
    }

    function test_contributionHandleNotAliasedWithTotal() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _contributeTo(launcher, alice, 40);

        assertTrue(
            launcher.contributionHandle(alice) != launcher.totalRaisedHandle()
        );
    }

    function test_initializeDistributionOnlyPortal() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _contributeTo(launcher, alice, 40);

        vm.warp(block.timestamp + 1 days);
        launcher.requestSettlement();
        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(launcher.totalRaised());
        launcher.finalizeSettlement(clear, proof);

        // swapper returns BNB; launch to enter launching? initializeDistribution only during launch.
        // Direct call must revert.
        vm.expectRevert();
        launcher.initializeDistribution(address(0x1234), 1, "", bytes32(0));
    }

    function test_launchedTokenAndPool() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _mint(bob, 60);
        _contributeTo(launcher, alice, 40);
        _contributeTo(launcher, alice, 10);
        _contributeTo(launcher, bob, 60);

        vm.warp(block.timestamp + 1 days);
        launcher.requestSettlement();
        (uint64 clear, bytes memory proof) = decryptPublicWithSignatures(launcher.totalRaised());
        launcher.finalizeSettlement(clear, proof);

        launcher.launch();
        assertTrue(launcher.launched());
        assertTrue(launcher.token() != address(0));
    }

    function test_contributionStaysPrivateAfterSettlement() public {
        FlapraiserLauncher launcher = _createLauncher();
        _mint(alice, 50);
        _contributeTo(launcher, alice, 40);

        assertFalse(launcher.isContributionPubliclyDecryptable(alice));

        vm.warp(block.timestamp + 1 days);
        launcher.requestSettlement();

        assertTrue(launcher.isTotalRaisedPubliclyDecryptable());
        assertFalse(launcher.isContributionPubliclyDecryptable(alice));
    }
}
