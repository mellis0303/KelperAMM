// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IKOAMMPool} from "./interfaces/IKOAMMPool.sol";
import {IERC20Minimal} from "./interfaces/IERC20Minimal.sol";
import {SafeTransferLib} from "./libraries/SafeTransferLib.sol";

/// @title KOAMMRouter
/// @notice Periphery router for swap convenience, basket routing, and multicall batching.
contract KOAMMRouter {
    using SafeTransferLib for IERC20Minimal;

    error DeadlineExpired();
    error ApproveFailed();

    function swapExactIn(
        address pool,
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 amountOutMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountOut) {
        if (block.timestamp > deadline) revert DeadlineExpired();

        IERC20Minimal(tokenIn).safeTransferFrom(msg.sender, address(this), amountIn);
        _forceApprove(tokenIn, pool, amountIn);

        amountOut = IKOAMMPool(pool).swapExactIn(tokenIn, tokenOut, amountIn, amountOutMin, to, deadline);
    }

    function swapExactInBasketOut(
        address pool,
        address tokenIn,
        address[] calldata tokenOut,
        uint256[] calldata bpsOut,
        uint256 amountIn,
        uint256[] calldata amountOutMin,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amountOut) {
        if (block.timestamp > deadline) revert DeadlineExpired();

        IERC20Minimal(tokenIn).safeTransferFrom(msg.sender, address(this), amountIn);
        _forceApprove(tokenIn, pool, amountIn);

        amountOut =
            IKOAMMPool(pool).swapExactInBasketOut(tokenIn, tokenOut, bpsOut, amountIn, amountOutMin, to, deadline);
    }

    function flashSwap(
        address pool,
        address tokenIn,
        address tokenOut,
        uint256 amountOut,
        uint256 maxAmountIn,
        address callback,
        bytes calldata data
    ) external returns (uint256 amountIn) {
        amountIn = IKOAMMPool(pool).flashSwap(tokenIn, tokenOut, amountOut, maxAmountIn, callback, data);
    }

    function quoteSwapExactIn(address pool, address tokenIn, address tokenOut, uint256 amountIn)
        external
        view
        returns (uint256 amountOut, uint256 feeAmount)
    {
        return IKOAMMPool(pool).quoteSwapExactIn(tokenIn, tokenOut, amountIn);
    }

    function quoteBasketOut(
        address pool,
        address tokenIn,
        address[] calldata tokenOut,
        uint256[] calldata bpsOut,
        uint256 amountIn
    ) external view returns (uint256[] memory amountOut, uint256 feeAmount) {
        return IKOAMMPool(pool).quoteBasketOut(tokenIn, tokenOut, bpsOut, amountIn);
    }

    function multicall(bytes[] calldata data) external returns (bytes[] memory results) {
        uint256 len = data.length;
        results = new bytes[](len);

        for (uint256 i = 0; i < len; ++i) {
            (bool success, bytes memory ret) = address(this).delegatecall(data[i]);
            if (!success) {
                assembly {
                    revert(add(ret, 0x20), mload(ret))
                }
            }
            results[i] = ret;
        }
    }

    function _forceApprove(address token, address spender, uint256 amount) internal {
        (bool success,) = token.call(abi.encodeWithSelector(IERC20Minimal.approve.selector, spender, 0));
        if (!success) revert ApproveFailed();
        (success,) = token.call(abi.encodeWithSelector(IERC20Minimal.approve.selector, spender, amount));
        if (!success) revert ApproveFailed();
    }
}
