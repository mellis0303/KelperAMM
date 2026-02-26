// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IInsuranceVault {
    event BondDeposited(address indexed token, address indexed payer, uint256 amount);
    event BondSlashed(address indexed token, address indexed recipient, uint256 amount, bool injectToPool);

    function depositInsuranceBond(address token, uint256 amount) external;

    function slashBond(address token, uint256 lossAmount, address recipient, bool injectToPool) external;

    function bondOf(address token) external view returns (uint256);
}
