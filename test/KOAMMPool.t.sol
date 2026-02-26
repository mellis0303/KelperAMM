// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";
import {InsuranceVault} from "../src/InsuranceVault.sol";
import {OrbitalMath} from "../src/coprocessors/OrbitalMath.sol";
import {TickEngine} from "../src/coprocessors/TickEngine.sol";
import {BasketSolver} from "../src/coprocessors/BasketSolver.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {FlashBorrower} from "../src/mocks/FlashBorrower.sol";

contract KOAMMPoolTest is Test {
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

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
        _mintAndApprove(bob, 200_000e18);

        vm.startPrank(alice);
        uint256[] memory amounts = new uint256[](3);
        amounts[0] = 1_000_000e18;
        amounts[1] = 1_000_000e18;
        amounts[2] = 1_000_000e18;
        pool.addLiquidity(amounts, alice, 1, block.timestamp + 1 days);
        vm.stopPrank();
    }

    function testSwapAndInvariant() external {
        vm.startPrank(bob);
        uint256 out = pool.swapExactIn(address(token0), address(token1), 10_000e18, 1, bob, block.timestamp + 1 days);
        vm.stopPrank();

        assertGt(out, 0);
        assertGt(pool.sumX(), 0);
        assertGt(pool.sumX2(), 0);
    }

    function testCapPreSolveRefund() external {
        uint256 reserve = pool.x(0);
        uint256 capNative = reserve + 50e18;
        pool.setTokenCap(address(token0), capNative);

        uint256 beforeBal = token0.balanceOf(bob);

        vm.prank(bob);
        pool.swapExactIn(address(token0), address(token1), 100e18, 1, bob, block.timestamp + 1 days);

        uint256 afterBal = token0.balanceOf(bob);
        assertApproxEqAbs(beforeBal - afterBal, 50e18, 2e18);
    }

    function testQuarantineBlocksInflowAllowsOutflow() external {
        pool.setQuarantineState(address(token0), 2);

        vm.prank(bob);
        vm.expectRevert();
        pool.swapExactIn(address(token0), address(token1), 1e18, 1, bob, block.timestamp + 1 days);

        vm.prank(bob);
        uint256 out = pool.swapExactIn(address(token1), address(token0), 1e18, 1, bob, block.timestamp + 1 days);
        assertGt(out, 0);
    }

    function testBasketSwap() external {
        address[] memory outs = new address[](2);
        outs[0] = address(token1);
        outs[1] = address(token2);

        uint256[] memory bps = new uint256[](2);
        bps[0] = 6000;
        bps[1] = 4000;

        uint256[] memory mins = new uint256[](2);
        mins[0] = 1;
        mins[1] = 1;

        vm.prank(bob);
        uint256[] memory amounts =
            pool.swapExactInBasketOut(address(token0), outs, bps, 5_000e18, mins, bob, block.timestamp + 1 days);

        assertEq(amounts.length, 2);
        assertGt(amounts[0], 0);
        assertGt(amounts[1], 0);
    }

    function testFlashSwap() external {
        FlashBorrower borrower = new FlashBorrower(address(this));
        token0.mint(address(borrower), 10_000e18);

        uint256 before = token1.balanceOf(address(borrower));
        pool.flashSwap(address(token0), address(token1), 100e18, 1_000e18, address(borrower), "");
        uint256 afterBal = token1.balanceOf(address(borrower));

        assertEq(afterBal - before, 100e18);
    }

    function testQuoteFunctions() external {
        (uint256 out, uint256 feeAmt) = pool.quoteSwapExactIn(address(token0), address(token1), 100e18);
        assertGt(out, 0);
        assertGt(feeAmt, 0);

        address[] memory outs = new address[](2);
        outs[0] = address(token1);
        outs[1] = address(token2);

        uint256[] memory bps = new uint256[](2);
        bps[0] = 5_000;
        bps[1] = 5_000;

        (uint256[] memory basketOut, uint256 basketFee) = pool.quoteBasketOut(address(token0), outs, bps, 100e18);
        assertEq(basketOut.length, 2);
        assertGt(basketOut[0], 0);
        assertGt(basketOut[1], 0);
        assertGt(basketFee, 0);
    }

    function testFuzzSwapInvariant(uint96 amountIn, uint8 tokenInSeed, uint8 tokenOutSeed) external {
        vm.assume(amountIn > 1e12);

        uint16 i = uint16(tokenInSeed % 3);
        uint16 j = uint16(tokenOutSeed % 3);
        vm.assume(i != j);

        address tokenIn = i == 0 ? address(token0) : i == 1 ? address(token1) : address(token2);
        address tokenOut = j == 0 ? address(token0) : j == 1 ? address(token1) : address(token2);

        uint256 grossIn = uint256(amountIn) * 1e12;

        vm.startPrank(bob);
        try pool.swapExactIn(tokenIn, tokenOut, grossIn, 1, bob, block.timestamp + 1 days) {
            assertGt(pool.sumX(), 0);
            assertGt(pool.sumX2(), 0);
        } catch {
            // Some random swaps may exceed local reserve floor or cap; revert is acceptable for fuzz.
        }
        vm.stopPrank();
    }

    function testMultiTickInteriorToBoundaryCrossing() external {
        _configureMultiTick();

        uint256 rIntBefore = pool.rInt();
        (,,,, bool tick0BoundaryBefore) = pool.getOrbitTick(0);
        assertFalse(tick0BoundaryBefore);

        vm.prank(bob);
        uint256 out = pool.swapExactIn(address(token0), address(token1), 120_000e18, 1, bob, block.timestamp + 1 days);

        assertGt(out, 0);
        (,,,, bool tick0BoundaryAfter) = pool.getOrbitTick(0);
        assertTrue(tick0BoundaryAfter);
        assertLt(pool.rInt(), rIntBefore);
    }

    function testDisableOrbitTicksRestoresSingleSphere() external {
        _configureMultiTick();
        assertTrue(pool.multiTickEnabled());
        assertEq(pool.orbitTickCount(), 3);

        pool.disableOrbitTicks();
        assertFalse(pool.multiTickEnabled());
        assertEq(pool.orbitTickCount(), 0);
        assertGt(pool.rInt(), 0);

        vm.prank(bob);
        uint256 out = pool.swapExactIn(address(token0), address(token1), 10_000e18, 1, bob, block.timestamp + 1 days);
        assertGt(out, 0);
    }

    function testMultiTickQuoteDoesNotMutateTickState() external {
        _configureMultiTick();
        (,,,, bool beforeBoundary) = pool.getOrbitTick(0);

        pool.quoteSwapExactIn(address(token0), address(token1), 1_000e18);

        (,,,, bool afterBoundary) = pool.getOrbitTick(0);
        assertEq(afterBoundary, beforeBoundary);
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

    function _configureMultiTick() internal {
        uint256 alpha = _alphaNorm(pool.sumX(), 3);
        uint256 delta = alpha / 1_000_000;
        if (delta == 0) delta = 1;

        uint256[] memory rt = new uint256[](3);
        rt[0] = 2_500_000e18;
        rt[1] = 2_000_000e18;
        rt[2] = 1_500_000e18;

        uint256[] memory kNorm = new uint256[](3);
        kNorm[0] = alpha + delta;
        kNorm[1] = alpha + (2 * delta);
        kNorm[2] = alpha + (3 * delta);

        bool[] memory boundary = new bool[](3);
        boundary[0] = false;
        boundary[1] = false;
        boundary[2] = false;

        pool.configureOrbitTicks(rt, kNorm, boundary);
    }

    function _alphaNorm(uint256 sumX, uint16 n_) internal pure returns (uint256) {
        uint256 sqrtN = _sqrt(uint256(n_) * 1e18);
        return (sumX * 1e18) / sqrtN;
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
