//SPDX-License-Identifier: MIT 
pragma solidity 0.8.27;

interface IMyStableCoinManager {

    ///@param token The address of the token to deposit as collateral
    ///@param amount The amount of collateral to deposit
    function depositCollateral(address token, uint256 amount) external;

    function depositCollateralAndMint() external;

    function redeemCollateralForMST() external;

    function redeemCollateral() external;

    function mintMST() external;

    function burnMST() external;

    function liquidate() external;

    function getHealthFactor() external view;
}