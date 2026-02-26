// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MockERC20} from "./MockERC20.sol";

interface IReentryTarget {
    function swapExactIn(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 amountOutMin,
        address to,
        uint256 deadline
    ) external returns (uint256);
}

contract MaliciousReentrantToken is MockERC20 {
    address public targetPool;
    address public targetTokenOut;
    bool public armed;

    constructor(string memory name_, string memory symbol_, uint8 decimals_) MockERC20(name_, symbol_, decimals_) {}

    function configureReentry(address pool, address tokenOut, bool enable) external {
        targetPool = pool;
        targetTokenOut = tokenOut;
        armed = enable;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - value;
        }

        if (armed && to == targetPool) {
            armed = false;
            // Re-entry attempt should fail if pool has nonReentrant protection.
            IReentryTarget(targetPool).swapExactIn(address(this), targetTokenOut, 1, 0, from, block.timestamp + 1);
        }

        _transfer(from, to, value);
        return true;
    }
}
