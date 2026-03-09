// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";
import {InsuranceVault} from "../src/InsuranceVault.sol";
import {OrbitalMath} from "../src/coprocessors/OrbitalMath.sol";
import {TickEngine} from "../src/coprocessors/TickEngine.sol";
import {BasketSolver} from "../src/coprocessors/BasketSolver.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract KOAMMOrbitalTest is Test {
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);
    address internal charlie = address(0xCA11);

    MockERC20 internal token0;
    MockERC20 internal token1;
    MockERC20 internal token2;

    OrbitalMath internal math;
    TickEngine internal tick;
    BasketSolver internal basket;
    InsuranceVault internal vault;
    KOAMMPool internal pool;

    function setUp() external {
        token0 = new MockERC20("USD0", "USD0", 18);
        token1 = new MockERC20("USD1", "USD1", 18);
        token2 = new MockERC20("USD2", "USD2", 18);

        math = new OrbitalMath();
        tick = new TickEngine();
        basket = new BasketSolver();
        vault = new InsuranceVault(address(this));

        address[] memory tokens = new address[](3);
        tokens[0] = address(token0);
        tokens[1] = address(token1);
        tokens[2] = address(token2);
        _sort(tokens);

        pool = new KOAMMPool(
            address(this),
            tokens,
            address(math),
            address(tick),
            address(basket),
            address(vault),
            0,
            0,
            0,
            2_000_000e18,
            5e17,
            3e15,
            2e16,
            8e16
        );

        _mintAndApprove(alice, 2_000_000e18);
        _mintAndApprove(bob, 2_000_000e18);
        _mintAndApprove(charlie, 2_000_000e18);

        _configureEmptyOrbitTicks();
    }

    function testOrbitLiquidityMintQuoteAndBurn() external {
        (uint256[] memory quoteAmounts, bool boundary) = pool.quoteOrbitLiquidity(0, 100_000e18);
        assertFalse(boundary);
        assertEq(quoteAmounts.length, 3);
        assertGt(quoteAmounts[0], 0);

        uint256[] memory maxAmounts = _uniformAmounts(500_000e18);
        vm.prank(alice);
        (uint256 liquidity, uint256[] memory amountsUsed) =
            pool.addOrbitLiquidity(0, maxAmounts, alice, 1, block.timestamp + 1 days);

        assertGt(liquidity, 0);
        assertGt(amountsUsed[0], 0);
        assertEq(pool.balanceOf(pool.orbitPositionId(0), alice), liquidity);

        uint256[] memory minAmounts = new uint256[](3);
        vm.prank(alice);
        uint256[] memory amountsOut =
            pool.removeOrbitLiquidity(0, liquidity / 2, alice, minAmounts, block.timestamp + 1 days);

        assertGt(amountsOut[0], 0);
        assertEq(pool.balanceOf(pool.orbitPositionId(0), alice), liquidity - (liquidity / 2));
    }

    function testOrbitSwapCrossingUpdatesTickStateAndFees() external {
        _seedThreeOrbitTicks();

        uint256 rIntBefore = pool.rInt();
        (,,,, bool tick0BoundaryBefore) = pool.getOrbitTick(0);
        assertFalse(tick0BoundaryBefore);

        vm.prank(alice);
        pool.swapExactIn(address(token0), address(token1), 100e18, 1, alice, block.timestamp + 1 days);

        uint256[] memory tick0FeesAfterFirst = pool.quoteOrbitFees(0, alice);
        uint256 tick0FeeSumAfterFirst = _sum(tick0FeesAfterFirst);
        assertGt(tick0FeeSumAfterFirst, 0);

        vm.prank(alice);
        uint256 out = pool.swapExactIn(address(token0), address(token1), 300_000e18, 1, alice, block.timestamp + 1 days);
        assertGt(out, 0);

        (,,,, bool tick0BoundaryAfter) = pool.getOrbitTick(0);
        assertTrue(tick0BoundaryAfter);
        assertLt(pool.rInt(), rIntBefore);

        uint256[] memory tick0FeesAfterCross = pool.quoteOrbitFees(0, alice);
        uint256[] memory tick1FeesAfterCross = pool.quoteOrbitFees(1, bob);
        uint256 tick0FeeSumAfterCross = _sum(tick0FeesAfterCross);
        uint256 tick1FeeSumAfterCross = _sum(tick1FeesAfterCross);
        assertGt(tick0FeeSumAfterCross, tick0FeeSumAfterFirst);
        assertGt(tick1FeeSumAfterCross, 0);

        vm.prank(alice);
        pool.swapExactIn(address(token0), address(token1), 25_000e18, 1, alice, block.timestamp + 1 days);

        uint256[] memory tick0FeesAfterPostCross = pool.quoteOrbitFees(0, alice);
        uint256[] memory tick1FeesAfterPostCross = pool.quoteOrbitFees(1, bob);
        assertEq(_sum(tick0FeesAfterPostCross), tick0FeeSumAfterCross);
        assertGt(_sum(tick1FeesAfterPostCross), tick1FeeSumAfterCross);
    }

    function testOrbitPositionTransferSettlesFees() external {
        _seedThreeOrbitTicks();

        vm.prank(alice);
        pool.swapExactIn(address(token0), address(token1), 100e18, 1, alice, block.timestamp + 1 days);

        uint256 id = pool.orbitPositionId(0);
        uint256[] memory feesBeforeTransfer = pool.quoteOrbitFees(0, alice);
        uint256 feeSumBeforeTransfer = _sum(feesBeforeTransfer);
        assertGt(feeSumBeforeTransfer, 0);

        uint256 aliceLiquidity = pool.balanceOf(id, alice);
        vm.prank(alice);
        pool.transfer(bob, id, aliceLiquidity / 2);

        uint256[] memory bobFeesBeforeSwap = pool.quoteOrbitFees(0, bob);
        assertEq(_sum(bobFeesBeforeSwap), 0);

        vm.prank(alice);
        pool.swapExactIn(address(token0), address(token1), 100e18, 1, alice, block.timestamp + 1 days);

        uint256[] memory aliceFeesAfterTransfer = pool.quoteOrbitFees(0, alice);
        uint256[] memory bobFeesAfterTransfer = pool.quoteOrbitFees(0, bob);
        assertGe(_sum(aliceFeesAfterTransfer), feeSumBeforeTransfer);
        assertGt(_sum(bobFeesAfterTransfer), 0);
    }

    function testDisableOrbitTicksRequiresNoLiquidity() external {
        _seedSingleOrbitTick(alice, 0);

        vm.expectRevert(KOAMMPool.OrbitLiquidityOutstanding.selector);
        pool.disableOrbitTicks();
    }

    function _seedThreeOrbitTicks() internal {
        _seedSingleOrbitTick(alice, 0);
        _seedSingleOrbitTick(bob, 1);
        _seedSingleOrbitTick(charlie, 2);
    }

    function _seedSingleOrbitTick(address provider, uint256 tickIndex) internal {
        uint256[] memory maxAmounts = _uniformAmounts(500_000e18);
        vm.prank(provider);
        (uint256 liquidity,) = pool.addOrbitLiquidity(tickIndex, maxAmounts, provider, 1, block.timestamp + 1 days);
        assertGt(liquidity, 0);
    }

    function _configureEmptyOrbitTicks() internal {
        uint256 sqrtN = _sqrt(3e36);
        uint256 kMin = sqrtN - 1e18;

        uint256[] memory rt = new uint256[](3);
        uint256[] memory kNorm = new uint256[](3);
        kNorm[0] = kMin + 5e15;
        kNorm[1] = kMin + 1e16;
        kNorm[2] = kMin + 15e15;

        bool[] memory boundary = new bool[](3);
        pool.configureOrbitTicks(rt, kNorm, boundary);
    }

    function _uniformAmounts(uint256 amount) internal pure returns (uint256[] memory amounts) {
        amounts = new uint256[](3);
        amounts[0] = amount;
        amounts[1] = amount;
        amounts[2] = amount;
    }

    function _sum(uint256[] memory values) internal pure returns (uint256 total) {
        for (uint256 i = 0; i < values.length; ++i) {
            total += values[i];
        }
    }

    function _mintAndApprove(address user, uint256 amount) internal {
        token0.mint(user, amount);
        token1.mint(user, amount);
        token2.mint(user, amount);

        vm.startPrank(user);
        token0.approve(address(pool), type(uint256).max);
        token1.approve(address(pool), type(uint256).max);
        token2.approve(address(pool), type(uint256).max);
        vm.stopPrank();
    }

    function _sqrt(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
        return y;
    }

    function _sort(address[] memory arr) internal pure {
        uint256 len = arr.length;
        for (uint256 i = 1; i < len; ++i) {
            address key = arr[i];
            uint256 j = i;
            while (j > 0 && arr[j - 1] > key) {
                arr[j] = arr[j - 1];
                --j;
            }
            arr[j] = key;
        }
    }
}
