// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ERC6909
/// @notice Minimal multi-token balances used for KOAMM LP positions.
abstract contract ERC6909 {
    error InsufficientBalance();
    error InsufficientAllowance();

    event Transfer(address indexed caller, address indexed from, address indexed to, uint256 id, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 indexed id, uint256 amount);
    event OperatorSet(address indexed owner, address indexed operator, bool approved);

    mapping(uint256 => mapping(address => uint256)) public balanceOf;
    mapping(uint256 => mapping(address => uint256)) private _totalSupply;
    mapping(address => mapping(address => bool)) public isOperator;
    mapping(uint256 => mapping(address => mapping(address => uint256))) public allowance;

    function setOperator(address operator, bool approved) external {
        isOperator[msg.sender][operator] = approved;
        emit OperatorSet(msg.sender, operator, approved);
    }

    function approve(address spender, uint256 id, uint256 amount) external returns (bool) {
        allowance[id][msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, id, amount);
        return true;
    }

    function transfer(address to, uint256 id, uint256 amount) external returns (bool) {
        _transfer(msg.sender, msg.sender, to, id, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 id, uint256 amount) external returns (bool) {
        _transfer(msg.sender, from, to, id, amount);
        return true;
    }

    function _transfer(address caller, address from, address to, uint256 id, uint256 amount) internal {
        _beforeTokenTransfer(caller, from, to, id, amount);

        if (caller != from && !isOperator[from][caller]) {
            uint256 allowed = allowance[id][from][caller];
            if (allowed < amount) revert InsufficientAllowance();
            if (allowed != type(uint256).max) {
                allowance[id][from][caller] = allowed - amount;
            }
        }

        uint256 fromBalance = balanceOf[id][from];
        if (fromBalance < amount) revert InsufficientBalance();

        unchecked {
            balanceOf[id][from] = fromBalance - amount;
            balanceOf[id][to] += amount;
        }

        emit Transfer(caller, from, to, id, amount);
        _afterTokenTransfer(caller, from, to, id, amount);
    }

    function _mint(address to, uint256 id, uint256 amount) internal {
        _beforeTokenTransfer(msg.sender, address(0), to, id, amount);
        _totalSupply[id][address(0)] += amount;
        balanceOf[id][to] += amount;
        emit Transfer(msg.sender, address(0), to, id, amount);
        _afterTokenTransfer(msg.sender, address(0), to, id, amount);
    }

    function _burn(address from, uint256 id, uint256 amount) internal {
        _beforeTokenTransfer(msg.sender, from, address(0), id, amount);
        uint256 fromBalance = balanceOf[id][from];
        if (fromBalance < amount) revert InsufficientBalance();

        unchecked {
            balanceOf[id][from] = fromBalance - amount;
            _totalSupply[id][address(0)] -= amount;
        }

        emit Transfer(msg.sender, from, address(0), id, amount);
        _afterTokenTransfer(msg.sender, from, address(0), id, amount);
    }

    function totalSupply(uint256 id) public view returns (uint256) {
        return _totalSupply[id][address(0)];
    }

    function _beforeTokenTransfer(address caller, address from, address to, uint256 id, uint256 amount)
        internal
        virtual
    {}

    function _afterTokenTransfer(address caller, address from, address to, uint256 id, uint256 amount)
        internal
        virtual
    {}
}
