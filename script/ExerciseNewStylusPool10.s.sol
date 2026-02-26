// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {FlashBorrower} from "../src/mocks/FlashBorrower.sol";

contract ExerciseNewStylusPool10 is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        KOAMMPool pool = KOAMMPool(vm.envAddress("KOAMM_POOL"));
        address token0 = vm.envAddress("POOL_TOKEN_0");
        address token1 = vm.envAddress("POOL_TOKEN_1");
        address token2 = vm.envAddress("POOL_TOKEN_2");

        uint256 mintEach = vm.envOr("NEW10_MINT_EACH", uint256(1_000_000e18));
        uint256 approveAmount = vm.envOr("NEW10_APPROVE_AMOUNT", uint256(1_000_000e18));
        uint256 add0 = vm.envOr("NEW10_ADD_LIQ_0", uint256(200e18));
        uint256 add1 = vm.envOr("NEW10_ADD_LIQ_1", uint256(200e18));
        uint256 add2 = vm.envOr("NEW10_ADD_LIQ_2", uint256(200e18));
        uint256 swap01 = vm.envOr("NEW10_SWAP_01_IN", uint256(5e18));
        uint256 basketIn = vm.envOr("NEW10_BASKET_IN", uint256(3e18));
        uint256 flashBorrowerFunding = vm.envOr("NEW10_FLASH_FUND", uint256(20e18));
        uint256 flashOut = vm.envOr("NEW10_FLASH_OUT", uint256(1e14));
        uint256 flashMaxIn = vm.envOr("NEW10_FLASH_MAX_IN", uint256(5e18));
        uint256 deadline = block.timestamp + vm.envOr("NEW10_DEADLINE_WINDOW", uint256(2 hours));

        uint256[] memory addAmounts = new uint256[](3);
        addAmounts[0] = add0;
        addAmounts[1] = add1;
        addAmounts[2] = add2;

        address[] memory basketOut = new address[](2);
        basketOut[0] = token0;
        basketOut[1] = token2;

        uint256[] memory basketBps = new uint256[](2);
        basketBps[0] = 6000;
        basketBps[1] = 4000;

        uint256[] memory basketMinOut = new uint256[](2);
        basketMinOut[0] = 0;
        basketMinOut[1] = 0;

        uint256[] memory minOut3 = new uint256[](3);
        minOut3[0] = 0;
        minOut3[1] = 0;
        minOut3[2] = 0;

        vm.startBroadcast(deployerPrivateKey);

        // Setup funding and approvals.
        MockERC20(token0).mint(deployer, mintEach);
        MockERC20(token1).mint(deployer, mintEach);
        MockERC20(token2).mint(deployer, mintEach);
        MockERC20(token0).approve(address(pool), approveAmount);
        MockERC20(token1).approve(address(pool), approveAmount);
        MockERC20(token2).approve(address(pool), approveAmount);

        FlashBorrower borrower = new FlashBorrower(deployer);
        MockERC20(token0).mint(address(borrower), flashBorrowerFunding);

        // 10 pool transactions.
        pool.setFeeParams(4e15, 22e15, 90e15); // 1
        pool.setDeviationThresholds(5e16, 16e16, 2e16); // 2
        pool.setReserveFloor(token0, 1); // 3
        pool.setReserveFloor(token1, 1); // 4
        pool.setReserveFloor(token2, 1); // 5
        pool.addLiquidity(addAmounts, deployer, 1, deadline); // 6
        pool.swapExactIn(token0, token1, swap01, 0, deployer, deadline); // 7
        pool.swapExactInBasketOut(token1, basketOut, basketBps, basketIn, basketMinOut, deployer, deadline); // 8
        pool.flashSwap(token0, token1, flashOut, flashMaxIn, address(borrower), ""); // 9

        uint256 lpBalance = pool.balanceOf(0, deployer);
        uint256 burnShares = lpBalance / 20;
        if (burnShares == 0) burnShares = 1;
        pool.removeLiquidity(burnShares, deployer, minOut3, deadline); // 10

        vm.stopBroadcast();

        console2.log("pool", address(pool));
        console2.log("token0", token0);
        console2.log("token1", token1);
        console2.log("token2", token2);
        console2.log("flashBorrower", address(borrower));
        console2.log("burnShares", burnShares);
        console2.log("poolTxCount", uint256(10));
    }
}
