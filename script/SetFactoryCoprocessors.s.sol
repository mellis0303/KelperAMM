// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {KOAMMFactory} from "../src/KOAMMFactory.sol";

contract SetFactoryCoprocessors is Script {
    error InvalidAddress();

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        KOAMMFactory factory = KOAMMFactory(vm.envAddress("KOAMM_FACTORY"));

        address orbitalMath = vm.envAddress("KOAMM_ORBITAL_MATH");
        address tickEngine = vm.envAddress("KOAMM_TICK_ENGINE");
        address basketSolver = vm.envAddress("KOAMM_BASKET_SOLVER");

        if (orbitalMath == address(0) || tickEngine == address(0) || basketSolver == address(0)) {
            revert InvalidAddress();
        }

        vm.startBroadcast(deployerPrivateKey);
        factory.setCoprocessors(orbitalMath, tickEngine, basketSolver);
        vm.stopBroadcast();

        console2.log("factory", address(factory));
        console2.log("orbitalMath", orbitalMath);
        console2.log("tickEngine", tickEngine);
        console2.log("basketSolver", basketSolver);
    }
}
