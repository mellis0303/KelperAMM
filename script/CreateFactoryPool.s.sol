// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {KOAMMFactory} from "../src/KOAMMFactory.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";

contract CreateFactoryPool is Script {
    error InvalidTokenCount();

    function run() external returns (address pool) {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        KOAMMFactory factory = KOAMMFactory(vm.envAddress("KOAMM_FACTORY"));

        uint256 tokenCount = vm.envUint("POOL_TOKEN_COUNT");
        if (tokenCount < 2 || tokenCount > 8) revert InvalidTokenCount();

        address[] memory tokens = _readTokens(tokenCount);
        address owner = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);
        pool = address(
            new KOAMMPool(
                owner,
                tokens,
                factory.orbitalMath(),
                factory.tickEngine(),
                factory.basketSolver(),
                address(factory.insuranceVault()),
                vm.envUint("POOL_INITIAL_R_INT"),
                vm.envUint("POOL_INITIAL_K_BOUND"),
                vm.envUint("POOL_INITIAL_W_BOUND"),
                vm.envUint("POOL_BASE_CAP_WAD"),
                vm.envUint("POOL_BETA_WAD"),
                vm.envUint("POOL_F0_WAD"),
                vm.envUint("POOL_F1_WAD"),
                vm.envUint("POOL_F2_WAD")
            )
        );
        bytes32 key = factory.registerPool(pool, tokens);
        vm.stopBroadcast();

        console2.log("factory", address(factory));
        console2.log("pool", pool);
        console2.logBytes32(key);
    }

    function _readTokens(uint256 tokenCount) internal view returns (address[] memory tokens) {
        tokens = new address[](tokenCount);

        for (uint256 i = 0; i < tokenCount; ++i) {
            tokens[i] = vm.envAddress(_tokenEnvKey(i));
        }
    }

    function _tokenEnvKey(uint256 index) internal pure returns (string memory) {
        if (index == 0) return "POOL_TOKEN_0";
        if (index == 1) return "POOL_TOKEN_1";
        if (index == 2) return "POOL_TOKEN_2";
        if (index == 3) return "POOL_TOKEN_3";
        if (index == 4) return "POOL_TOKEN_4";
        if (index == 5) return "POOL_TOKEN_5";
        if (index == 6) return "POOL_TOKEN_6";
        if (index == 7) return "POOL_TOKEN_7";
        revert InvalidTokenCount();
    }
}
