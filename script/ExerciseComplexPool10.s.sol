// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract ExerciseComplexPool10 is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        KOAMMPool pool = KOAMMPool(vm.envOr("KOAMM_POOL", address(0xf063B81781DD20d637613FdA7BDFD4b0a372E06E)));
        address token0 = vm.envOr("POOL_TOKEN_0", address(0x0FA59843bc2A43F5eeDf18c7DcD74d60792aB65d));
        address token1 = vm.envOr("POOL_TOKEN_1", address(0x4f46E3De8A28C72b836c9B0AF8B277565dc5d09E));
        address token2 = vm.envOr("POOL_TOKEN_2", address(0x786dF81514AB4865ff88C596D4B26c16582D8A26));
        address flashBorrower = vm.envOr("FLASH_BORROWER", address(0xA970d056a4EfB173373322eFaA5836a1A139A89d));

        uint256 approveAmount0 = vm.envOr("EX10_APPROVE_TOKEN0", uint256(2e18));
        uint256 approveAmount1 = vm.envOr("EX10_APPROVE_TOKEN1", uint256(1e18));
        uint256 approveAmount2 = vm.envOr("EX10_APPROVE_TOKEN2", uint256(1));
        uint256 bondAmount = vm.envOr("EX10_BOND_AMOUNT", uint256(1e18));
        uint256 flashOut = vm.envOr("EX10_FLASH_OUT_TOKEN2", uint256(100));
        uint256 flashMaxIn = vm.envOr("EX10_FLASH_MAX_IN_TOKEN0", uint256(1e18));
        uint256 add0 = vm.envOr("EX10_ADD_LIQ_0", uint256(1e15));
        uint256 add1 = vm.envOr("EX10_ADD_LIQ_1", uint256(1));
        uint256 add2 = vm.envOr("EX10_ADD_LIQ_2", uint256(1));
        uint256 slashAmount = vm.envOr("EX10_SLASH_AMOUNT", uint256(12_345));
        uint256 deadline = block.timestamp + vm.envOr("EX10_DEADLINE_WINDOW", uint256(1 hours));

        uint256[] memory addAmounts = new uint256[](3);
        addAmounts[0] = add0;
        addAmounts[1] = add1;
        addAmounts[2] = add2;

        uint256 nextRInt = pool.rInt() + 1;

        vm.startBroadcast(deployerPrivateKey);

        // 1) Approve token0 for bond flow.
        MockERC20(token0).approve(address(pool), approveAmount0);
        // 2) Approve token1.
        MockERC20(token1).approve(address(pool), approveAmount1);
        // 3) Approve token2.
        MockERC20(token2).approve(address(pool), approveAmount2);
        // 4) Deposit insurance bond (also refreshes cap).
        pool.depositInsuranceBond(token0, bondAmount);
        // 5) Flash swap via existing borrower helper.
        pool.flashSwap(token0, token2, flashOut, flashMaxIn, flashBorrower, "");
        // 6) Add tri-token liquidity.
        pool.addLiquidity(addAmounts, deployer, 1, deadline);
        // 7) Slash a tiny amount from bond to exercise insurance path.
        pool.slashBond(token0, slashAmount, deployer, false);
        // 8) Adjust consolidation state.
        pool.setConsolidationState(nextRInt, 0, 0, 0, 0);
        // 9-10) Toggle quarantine warning then recover.
        pool.setQuarantineState(token2, 1);
        pool.setQuarantineState(token2, 0);

        vm.stopBroadcast();

        console2.log("pool", address(pool));
        console2.log("flashBorrower", flashBorrower);
        console2.log("txCount", uint256(10));
    }
}
