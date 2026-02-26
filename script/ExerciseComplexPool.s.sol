// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";
import {InsuranceVault} from "../src/InsuranceVault.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {FlashBorrower} from "../src/mocks/FlashBorrower.sol";

contract ExerciseComplexPool is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        KOAMMPool pool = KOAMMPool(vm.envOr("KOAMM_POOL", address(0xf063B81781DD20d637613FdA7BDFD4b0a372E06E)));
        address token0 = vm.envOr("POOL_TOKEN_0", address(0x0FA59843bc2A43F5eeDf18c7DcD74d60792aB65d));
        address token1 = vm.envOr("POOL_TOKEN_1", address(0x4f46E3De8A28C72b836c9B0AF8B277565dc5d09E));
        address token2 = vm.envOr("POOL_TOKEN_2", address(0x786dF81514AB4865ff88C596D4B26c16582D8A26));

        uint256 approveAmount = vm.envOr("EXERCISE_APPROVE_AMOUNT", uint256(2_000_000e18));
        uint256 bondAmount = vm.envOr("EXERCISE_BOND_AMOUNT", uint256(5_000e18));
        uint256 slashAmount = vm.envOr("EXERCISE_SLASH_AMOUNT", uint256(1));
        uint256 add0 = vm.envOr("EXERCISE_ADD_LIQ_0", uint256(50e18));
        uint256 add1 = vm.envOr("EXERCISE_ADD_LIQ_1", uint256(40e18));
        uint256 add2 = vm.envOr("EXERCISE_ADD_LIQ_2", uint256(30e18));
        uint256 flashAmountOut = vm.envOr("EXERCISE_FLASH_AMOUNT_OUT", uint256(2e15)); // 0.002 token1
        uint256 flashMaxAmountIn = vm.envOr("EXERCISE_FLASH_MAX_IN", uint256(5e18));
        uint256 deadline = block.timestamp + vm.envOr("EXERCISE_DEADLINE_WINDOW", uint256(1 hours));

        uint256[] memory addAmounts = _arr3(add0, add1, add2);
        InsuranceVault vault = InsuranceVault(address(pool.insuranceVault()));

        vm.startBroadcast(deployerPrivateKey);

        // 1-3) ERC20 approvals for all pool tokens.
        MockERC20(token0).approve(address(pool), approveAmount);
        MockERC20(token1).approve(address(pool), approveAmount);
        MockERC20(token2).approve(address(pool), approveAmount);

        // 4-10) Owner risk/governance controls.
        pool.setFeeParams(4e15, 25e15, 95e15);
        pool.setDeviationThresholds(4e16, 15e16, 2e16);
        pool.setTokenCap(token0, 3_000_000e18);
        pool.setTokenCap(token1, 3_000_000e18);
        pool.setReserveFloor(token0, 1);
        pool.setReserveFloor(token1, 1);
        pool.setReserveFloor(token2, 1);

        // 11) Allow pool as slasher on InsuranceVault.
        vault.setSlasher(address(pool), true);

        // 12) Insurance bond deposit through pool path.
        pool.depositInsuranceBond(token0, bondAmount);

        // 13) Add liquidity.
        pool.addLiquidity(addAmounts, deployer, 1, deadline);

        // 14-16) Flash swap flow with callback borrower.
        FlashBorrower borrower = new FlashBorrower(deployer);
        MockERC20(token0).transfer(address(borrower), flashMaxAmountIn);
        pool.flashSwap(token0, token1, flashAmountOut, flashMaxAmountIn, address(borrower), "");

        // 17) Exercise slashing path through pool.
        pool.slashBond(token0, slashAmount, deployer, false);

        // 18-19) Quarantine warning and recovery.
        pool.setQuarantineState(token2, 1);
        pool.setQuarantineState(token2, 0);

        // 20) Partial liquidity removal.
        uint256 lpBalance = pool.balanceOf(0, deployer);
        uint256 sharesToBurn = lpBalance / 10;
        uint256[] memory minOut = _arr3(0, 0, 0);
        pool.removeLiquidity(sharesToBurn, deployer, minOut, deadline);

        vm.stopBroadcast();

        console2.log("pool", address(pool));
        console2.log("token0", token0);
        console2.log("token1", token1);
        console2.log("token2", token2);
        console2.log("flashBorrower", address(borrower));
        console2.log("lpBurned", sharesToBurn);
        console2.log("txCount", uint256(20));
    }

    function _arr3(uint256 a, uint256 b, uint256 c) internal pure returns (uint256[] memory values) {
        values = new uint256[](3);
        values[0] = a;
        values[1] = b;
        values[2] = c;
    }
}
