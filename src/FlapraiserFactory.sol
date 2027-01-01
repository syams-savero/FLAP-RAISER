// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {LibClone} from "solady/utils/LibClone.sol";
import {UpgradeableBeacon} from "solady/utils/UpgradeableBeacon.sol";
import {LauncherFactoryBase} from "src/flap/LauncherFactoryBase.sol";
import {FlapraiserLauncher, LaunchConfig} from "./FlapraiserLauncher.sol";
import {LauncherDataSchema, FieldDescriptor} from "src/flap/IVaultSchemas.sol";

contract FlapraiserFactory is LauncherFactoryBase {
    address public immutable hub;
    address public immutable guardian;
    address public immutable beacon;

    event FlapraiserLauncherCreated(address indexed factory, address indexed launcher, address indexed creator, bytes32 launchSalt);
    event FlapLauncherImplementationUpgraded(address implementation);

    error ZeroAddress();

    constructor(address hub_, address guardian_) {
        if (hub_ == address(0) || guardian_ == address(0)) revert ZeroAddress();
        hub = hub_;
        guardian = guardian_;

        FlapraiserLauncher impl = new FlapraiserLauncher();
        beacon = address(new UpgradeableBeacon(address(this), address(impl)));
    }

    function _getHub() internal view override returns (address) {
        return hub;
    }

    function _getGuardian() internal view override returns (address) {
        return guardian;
    }

    function _newLauncher(address creator, bytes calldata data) internal override returns (address launcher) {
        LaunchConfig memory config = abi.decode(data, (LaunchConfig));

        launcher = LibClone.deployDeterministicERC1967BeaconProxy(beacon, config.salt);
        FlapraiserLauncher(payable(launcher)).initialize{value: msg.value}(hub, creator, config);

        emit FlapraiserLauncherCreated(address(this), launcher, creator, config.salt);
    }

    function upgradeVaultImplementation(address newImplementation) external override onlyGuardian {
        UpgradeableBeacon(beacon).upgradeTo(newImplementation);
        emit FlapLauncherImplementationUpgraded(newImplementation);
    }

    function launcherDataSchema() external pure override returns (LauncherDataSchema memory schema) {
        schema.description = "Private fundraising launch: encrypted cUSDC contributions, public settlement, Flap launch.";
        schema.isArray = false;

        FieldDescriptor[] memory fields = new FieldDescriptor[](12);
        fields[0] = FieldDescriptor({name: "name", fieldType: "string", description: "Token name", decimals: 0});
        fields[1] = FieldDescriptor({name: "symbol", fieldType: "string", description: "Token symbol", decimals: 0});
        fields[2] = FieldDescriptor({name: "meta", fieldType: "string", description: "Metadata URI", decimals: 0});
        fields[3] = FieldDescriptor({name: "salt", fieldType: "bytes32", description: "CREATE2 salt", decimals: 0});
        fields[4] = FieldDescriptor({name: "totalSupply", fieldType: "uint256", description: "Total supply", decimals: 18});
        fields[5] = FieldDescriptor({name: "poolToken", fieldType: "uint256", description: "Pool token amount", decimals: 18});
        fields[6] = FieldDescriptor({name: "saleReserve", fieldType: "uint256", description: "Sale reserve", decimals: 18});
        fields[7] = FieldDescriptor({name: "creatorShare", fieldType: "uint256", description: "Creator share", decimals: 18});
        fields[8] = FieldDescriptor({name: "minRaise", fieldType: "uint256", description: "Minimum raise in cUSDC", decimals: 6});
        fields[9] = FieldDescriptor({name: "saleDuration", fieldType: "uint256", description: "Sale duration seconds", decimals: 0});
        fields[10] = FieldDescriptor({name: "confidentialToken", fieldType: "address", description: "cUSDCMock address", decimals: 0});
        fields[11] = FieldDescriptor({name: "swapper", fieldType: "address", description: "Quote swapper (optional)", decimals: 0});
        schema.fields = fields;
    }
}
