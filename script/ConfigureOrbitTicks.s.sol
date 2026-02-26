// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";

contract ConfigureOrbitTicks is Script {
    error InvalidTickCount();

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        KOAMMPool pool = KOAMMPool(vm.envAddress("KOAMM_POOL"));

        uint256 tickCount = vm.envUint("ORBIT_TICK_COUNT");
        if (tickCount == 0 || tickCount > 64) revert InvalidTickCount();

        uint256[] memory rtList = new uint256[](tickCount);
        uint256[] memory kNormList = new uint256[](tickCount);
        bool[] memory boundaryList = new bool[](tickCount);

        for (uint256 i = 0; i < tickCount; ++i) {
            string memory index = vm.toString(i);
            rtList[i] = vm.envUint(string.concat("ORBIT_TICK_RT_", index));
            kNormList[i] = vm.envUint(string.concat("ORBIT_TICK_KNORM_", index));
            boundaryList[i] = vm.envUint(string.concat("ORBIT_TICK_BOUNDARY_", index)) != 0;

            console2.log("orbitTickIndex", i);
            console2.log("rt", rtList[i]);
            console2.log("kNorm", kNormList[i]);
            console2.log("boundary", boundaryList[i] ? 1 : 0);
        }

        vm.startBroadcast(deployerPrivateKey);
        pool.configureOrbitTicks(rtList, kNormList, boundaryList);
        vm.stopBroadcast();
    }
}
