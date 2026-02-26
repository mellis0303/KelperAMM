// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {KOAMMFactory} from "../src/KOAMMFactory.sol";

contract SetFactoryMinBonds is Script {
    error InvalidPolicyCount();

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        KOAMMFactory factory = KOAMMFactory(vm.envAddress("KOAMM_FACTORY"));

        uint256 policyCount = vm.envUint("MIN_BOND_POLICY_COUNT");
        if (policyCount > 8) revert InvalidPolicyCount();

        vm.startBroadcast(deployerPrivateKey);
        for (uint256 i = 0; i < policyCount; ++i) {
            address token = vm.envAddress(_tokenKey(i));
            uint256 minBond = vm.envUint(_amountKey(i));
            factory.setMinBond(token, minBond);
            console2.log("setMinBond", token, minBond);
        }
        vm.stopBroadcast();
    }

    function _tokenKey(uint256 i) internal pure returns (string memory) {
        if (i == 0) return "MIN_BOND_TOKEN_0";
        if (i == 1) return "MIN_BOND_TOKEN_1";
        if (i == 2) return "MIN_BOND_TOKEN_2";
        if (i == 3) return "MIN_BOND_TOKEN_3";
        if (i == 4) return "MIN_BOND_TOKEN_4";
        if (i == 5) return "MIN_BOND_TOKEN_5";
        if (i == 6) return "MIN_BOND_TOKEN_6";
        if (i == 7) return "MIN_BOND_TOKEN_7";
        revert InvalidPolicyCount();
    }

    function _amountKey(uint256 i) internal pure returns (string memory) {
        if (i == 0) return "MIN_BOND_AMOUNT_0";
        if (i == 1) return "MIN_BOND_AMOUNT_1";
        if (i == 2) return "MIN_BOND_AMOUNT_2";
        if (i == 3) return "MIN_BOND_AMOUNT_3";
        if (i == 4) return "MIN_BOND_AMOUNT_4";
        if (i == 5) return "MIN_BOND_AMOUNT_5";
        if (i == 6) return "MIN_BOND_AMOUNT_6";
        if (i == 7) return "MIN_BOND_AMOUNT_7";
        revert InvalidPolicyCount();
    }
}
