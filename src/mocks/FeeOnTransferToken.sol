// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MockERC20} from "./MockERC20.sol";

contract FeeOnTransferToken is MockERC20 {
    uint256 public immutable feeBps;
    address public immutable feeCollector;

    constructor(string memory name_, string memory symbol_, uint8 decimals_, uint256 feeBps_, address feeCollector_)
        MockERC20(name_, symbol_, decimals_)
    {
        feeBps = feeBps_;
        feeCollector = feeCollector_;
    }

    function _transfer(address from, address to, uint256 value) internal override {
        uint256 fee = (value * feeBps) / 10_000;
        uint256 net = value - fee;

        balanceOf[from] -= value;
        balanceOf[to] += net;
        if (fee > 0) {
            balanceOf[feeCollector] += fee;
            emit Transfer(from, feeCollector, fee);
        }
        emit Transfer(from, to, net);
    }
}
