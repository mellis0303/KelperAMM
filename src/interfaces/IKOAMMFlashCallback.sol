// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IKOAMMFlashCallback {
    function koammFlashCallback(address tokenIn, uint256 amountIn, uint256 feeAmount, bytes calldata data) external;
}
