// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {KOAMMPool} from "../src/KOAMMPool.sol";
import {InsuranceVault} from "../src/InsuranceVault.sol";
import {OrbitalMath} from "../src/coprocessors/OrbitalMath.sol";
import {TickEngine} from "../src/coprocessors/TickEngine.sol";
import {BasketSolver} from "../src/coprocessors/BasketSolver.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {FeeOnTransferToken} from "../src/mocks/FeeOnTransferToken.sol";
import {MaliciousReentrantToken} from "../src/mocks/MaliciousReentrantToken.sol";

contract SecurityPathsTest is Test {
    function testFeeOnTransferInputHandledByBalanceDiff() external {
        FeeOnTransferToken inToken = new FeeOnTransferToken("FEE", "FEE", 18, 100, address(this));
        MockERC20 outToken = new MockERC20("USD", "USD", 18);

        OrbitalMath math = new OrbitalMath();
        TickEngine tick = new TickEngine();
        BasketSolver basket = new BasketSolver();
        InsuranceVault vault = new InsuranceVault(address(this));

        address[] memory tokens = new address[](2);
        tokens[0] = address(inToken);
        tokens[1] = address(outToken);
        _sort(tokens);

        KOAMMPool pool = new KOAMMPool(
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
            0,
            3e15,
            1e16,
            5e16
        );

        inToken.mint(address(this), 2_000_000e18);
        outToken.mint(address(this), 2_000_000e18);

        inToken.approve(address(pool), type(uint256).max);
        outToken.approve(address(pool), type(uint256).max);

        uint256[] memory liq = new uint256[](2);
        liq[0] = 1_000_000e18;
        liq[1] = 1_000_000e18;
        pool.addLiquidity(liq, address(this), 1, block.timestamp + 1 days);

        inToken.mint(address(0xBEEF), 100_000e18);
        vm.startPrank(address(0xBEEF));
        inToken.approve(address(pool), type(uint256).max);
        uint256 out = pool.swapExactIn(
            address(inToken), address(outToken), 1_000e18, 1, address(0xBEEF), block.timestamp + 1 days
        );
        vm.stopPrank();

        assertGt(out, 0);
    }

    function testReentrancyBlocked() external {
        MaliciousReentrantToken mal = new MaliciousReentrantToken("MAL", "MAL", 18);
        MockERC20 other = new MockERC20("OTH", "OTH", 18);

        OrbitalMath math = new OrbitalMath();
        TickEngine tick = new TickEngine();
        BasketSolver basket = new BasketSolver();
        InsuranceVault vault = new InsuranceVault(address(this));

        address[] memory tokens = new address[](2);
        tokens[0] = address(mal);
        tokens[1] = address(other);
        _sort(tokens);

        KOAMMPool pool = new KOAMMPool(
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
            0,
            3e15,
            1e16,
            5e16
        );

        mal.mint(address(this), 2_000_000e18);
        other.mint(address(this), 2_000_000e18);

        mal.approve(address(pool), type(uint256).max);
        other.approve(address(pool), type(uint256).max);

        uint256[] memory liq = new uint256[](2);
        liq[0] = 1_000_000e18;
        liq[1] = 1_000_000e18;
        pool.addLiquidity(liq, address(this), 1, block.timestamp + 1 days);

        address attacker = address(0xBAD);
        mal.mint(attacker, 10_000e18);

        vm.startPrank(attacker);
        mal.approve(address(pool), type(uint256).max);
        mal.configureReentry(address(pool), address(other), true);

        vm.expectRevert();
        pool.swapExactIn(address(mal), address(other), 100e18, 1, attacker, block.timestamp + 1 days);

        vm.stopPrank();
    }

    function _sort(address[] memory arr) internal pure {
        if (arr[0] > arr[1]) {
            (arr[0], arr[1]) = (arr[1], arr[0]);
        }
    }
}
