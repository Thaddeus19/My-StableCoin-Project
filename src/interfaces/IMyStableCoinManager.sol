//SPDX-License-Identifier: MIT 
pragma solidity 0.8.27;

interface IMyStableCoinManager {

    event CollateralDeposited(address indexed user,address indexed token,uint256 amount);

    ///@param token The address of the token to deposit as collateral
    ///@param amount The amount of collateral to deposit
    function depositCollateral(address token, uint256 amount) external;

    function depositCollateralAndMint() external;

    function redeemCollateralForMST() external;

    function redeemCollateral() external;
    
    ///@param amountToMint The amount of MST token to mint
    function mintMST(uint256 amountToMint) external;

    function burnMST() external;

    function liquidate() external;

    function getHealthFactor(address user) external view returns(uint healthFactor);
}