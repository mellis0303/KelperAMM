// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IKOAMMFlashCallback} from "../interfaces/IKOAMMFlashCallback.sol";
import {IERC20Minimal} from "../interfaces/IERC20Minimal.sol";

contract FlashBorrower is IKOAMMFlashCallback {
    address public immutable owner;

    constructor(address owner_) {
        owner = owner_;
    }

    function pullToken(address token, uint256 amount) external {
        IERC20Minimal(token).transfer(owner, amount);
    }

    function koammFlashCallback(address tokenIn, uint256 amountIn, uint256 feeAmount, bytes calldata)
        external
        override
    {
        IERC20Minimal(tokenIn).transfer(msg.sender, amountIn + feeAmount);
    }
}
