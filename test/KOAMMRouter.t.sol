// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";
import {KOAMMRouter} from "../src/KOAMMRouter.sol";
import {InsuranceVault} from "../src/InsuranceVault.sol";
import {OrbitalMath} from "../src/coprocessors/OrbitalMath.sol";
import {TickEngine} from "../src/coprocessors/TickEngine.sol";
import {BasketSolver} from "../src/coprocessors/BasketSolver.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract KOAMMRouterTest is Test {
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    MockERC20 internal token0;
    MockERC20 internal token1;
    MockERC20 internal token2;

    OrbitalMath internal math;
    TickEngine internal tick;
    BasketSolver internal basket;
    InsuranceVault internal vault;
    KOAMMRouter internal router;
    KOAMMPool internal pool01;
    KOAMMPool internal pool12;

    function setUp() external {
        token0 = new MockERC20("USD0", "USD0", 18);
        token1 = new MockERC20("USD1", "USD1", 18);
        token2 = new MockERC20("USD2", "USD2", 18);

        math = new OrbitalMath();
        tick = new TickEngine();
        basket = new BasketSolver();
        vault = new InsuranceVault(address(this));
        router = new KOAMMRouter();

        pool01 = _deployPool(address(token0), address(token1));
        pool12 = _deployPool(address(token1), address(token2));

        _mintAndApprovePool(alice, 2_000_000e18);
        _mintAndApprovePool(bob, 200_000e18);

        vm.startPrank(alice);
        uint256[] memory amounts01 = new uint256[](2);
        amounts01[0] = 1_000_000e18;
        amounts01[1] = 1_000_000e18;
        pool01.addLiquidity(amounts01, alice, 1, block.timestamp + 1 days);

        uint256[] memory amounts12 = new uint256[](2);
        amounts12[0] = 1_000_000e18;
        amounts12[1] = 1_000_000e18;
        pool12.addLiquidity(amounts12, alice, 1, block.timestamp + 1 days);
        vm.stopPrank();

        vm.startPrank(bob);
        token0.approve(address(router), type(uint256).max);
        vm.stopPrank();
    }

    function testSwapExactInMultiHop() external {
        address[] memory pools = new address[](2);
        pools[0] = address(pool01);
        pools[1] = address(pool12);

        address[] memory path = new address[](3);
        path[0] = address(token0);
        path[1] = address(token1);
        path[2] = address(token2);

        uint256 beforeOut = token2.balanceOf(bob);

        vm.prank(bob);
        uint256 amountOut = router.swapExactInMultiHop(pools, path, 1_000e18, 1, bob, block.timestamp + 1 days);

        assertGt(amountOut, 0);
        assertEq(token2.balanceOf(bob), beforeOut + amountOut);
        assertEq(token0.balanceOf(address(router)), 0);
        assertEq(token1.balanceOf(address(router)), 0);
        assertEq(token2.balanceOf(address(router)), 0);
    }

    function testQuoteExactInMultiHopMatchesSequentialQuotes() external view {
        address[] memory pools = new address[](2);
        pools[0] = address(pool01);
        pools[1] = address(pool12);

        address[] memory path = new address[](3);
        path[0] = address(token0);
        path[1] = address(token1);
        path[2] = address(token2);

        uint256 amountIn = 1_000e18;
        (uint256[] memory amountOutByHop, uint256[] memory feeAmountByHop) =
            router.quoteExactInMultiHop(pools, path, amountIn);

        (uint256 hop1Out, uint256 hop1Fee) = pool01.quoteSwapExactIn(address(token0), address(token1), amountIn);
        (uint256 hop2Out, uint256 hop2Fee) = pool12.quoteSwapExactIn(address(token1), address(token2), hop1Out);

        assertEq(amountOutByHop.length, 2);
        assertEq(feeAmountByHop.length, 2);
        assertEq(amountOutByHop[0], hop1Out);
        assertEq(amountOutByHop[1], hop2Out);
        assertEq(feeAmountByHop[0], hop1Fee);
        assertEq(feeAmountByHop[1], hop2Fee);
    }

    function testSwapExactInMultiHopRejectsBadPath() external {
        address[] memory pools = new address[](1);
        pools[0] = address(pool01);

        address[] memory path = new address[](1);
        path[0] = address(token0);

        vm.prank(bob);
        vm.expectRevert(KOAMMRouter.InvalidPath.selector);
        router.swapExactInMultiHop(pools, path, 1e18, 1, bob, block.timestamp + 1 days);
    }

    function _deployPool(address tokenA, address tokenB) internal returns (KOAMMPool pool) {
        address[] memory tokens = new address[](2);
        tokens[0] = tokenA;
        tokens[1] = tokenB;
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
    }

    function _mintAndApprovePool(address user, uint256 amount) internal {
        token0.mint(user, amount);
        token1.mint(user, amount);
        token2.mint(user, amount);

        vm.startPrank(user);
        token0.approve(address(pool01), type(uint256).max);
        token1.approve(address(pool01), type(uint256).max);
        token1.approve(address(pool12), type(uint256).max);
        token2.approve(address(pool12), type(uint256).max);
        vm.stopPrank();
    }

    function _sort(address[] memory arr) internal pure {
        if (arr[0] > arr[1]) {
            (arr[0], arr[1]) = (arr[1], arr[0]);
        }
    }
}
