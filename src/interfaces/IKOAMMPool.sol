// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IKOAMMPool {
    function addLiquidity(uint256[] calldata amounts, address to, uint256 minShares, uint256 deadline)
        external
        returns (uint256 shares);

    function addOrbitLiquidity(
        uint256 tickIndex,
        uint256[] calldata maxAmounts,
        address to,
        uint256 minLiquidity,
        uint256 deadline
    ) external returns (uint256 liquidity, uint256[] memory amountsUsed);

    function removeLiquidity(uint256 shares, address to, uint256[] calldata minAmountsOut, uint256 deadline)
        external
        returns (uint256[] memory amountsOut);

    function removeOrbitLiquidity(
        uint256 tickIndex,
        uint256 liquidity,
        address to,
        uint256[] calldata minAmountsOut,
        uint256 deadline
    ) external returns (uint256[] memory amountsOut);

    function collectOrbitFees(uint256 tickIndex, address to) external returns (uint256[] memory feesOut);

    function swapExactIn(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 amountOutMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountOut);

    function swapExactInBasketOut(
        address tokenIn,
        address[] calldata tokenOut,
        uint256[] calldata bpsOut,
        uint256 amountIn,
        uint256[] calldata amountOutMin,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amountOut);

    function flashSwap(
        address tokenIn,
        address tokenOut,
        uint256 amountOut,
        uint256 maxAmountIn,
        address callback,
        bytes calldata data
    ) external returns (uint256 amountIn);

    function quoteSwapExactIn(address tokenIn, address tokenOut, uint256 amountIn)
        external
        view
        returns (uint256 amountOut, uint256 feeAmount);

    function quoteBasketOut(address tokenIn, address[] calldata tokenOut, uint256[] calldata bpsOut, uint256 amountIn)
        external
        view
        returns (uint256[] memory amountOut, uint256 feeAmount);

    function isQuarantined(address token) external view returns (bool);

    function getCap(address token) external view returns (uint256);

    function getImpliedPrice(address tokenA, address tokenB) external view returns (uint256);

    function getConsolidationState()
        external
        view
        returns (uint256 rInt, uint256 kBound, uint256 wBound, int24 kIntMinTick, int24 kBoundMaxTick);

    function configureOrbitTicks(uint256[] calldata rtList, uint256[] calldata kNormList, bool[] calldata boundaryList)
        external;

    function disableOrbitTicks() external;

    function orbitTickCount() external view returns (uint256);

    function getOrbitTick(uint256 tickIndex)
        external
        view
        returns (uint256 rt, uint256 kNorm, uint256 kAbs, uint256 wBoundary, bool boundary);

    function quoteOrbitLiquidity(uint256 tickIndex, uint256 liquidity)
        external
        view
        returns (uint256[] memory amounts, bool isBoundary);

    function quoteOrbitFees(uint256 tickIndex, address owner) external view returns (uint256[] memory feesOwed);
}
