//SPDX-License-Identifier: MIT 
pragma solidity 0.8.27;

interface IMyStableCoinManager {

    event CollateralDeposited(address indexed user,address indexed token,uint256 amount);
    event RedeemCollateral(address indexed user, address indexed receiver ,address indexed token,uint256 amount);

    ///@param token The address of the token to deposit as collateral
    ///@param amount The amount of collateral to deposit 
    ///@param amount Sent according to the token's decimals. Example: ETH 1e18 WBTC 1e8
    function depositCollateral(address token, uint256 amount) external;

    ///@param collateralToken The address of the token to deposit as collateral
    ///@param collateralAmount The amount of collateral to deposit
    ///@param collateralAmount Sent according to the token's decimals. Example: ETH 1e18 WBTC 1e8
    ///@param amountToMint The amount of MST token to mint
    ///@notice This function will deposit your collateral and mint MST in same transaction
    function depositCollateralAndMint(address collateralToken, uint256 collateralAmount, uint256 amountToMint) external;

    ///@param collateralToken The address of the token to redeem 
    ///@param collateralAmount The amount of collateral to redeem
    ///@param collateralAmount sending standard with 18 decimal places. Example 1e18, 1000e18, etc.
    ///@param amountToBurn The amount of MST token to brun
    ///@notice This function will redeem your collateral and brun MST in same transaction
    ///@dev The redeemCollateral function performs the verifyHealthFactor check to verify the health of the position.
    function redeemCollateralForMST(address collateralToken, uint256 collateralAmount, uint256 amountToBurn) external;

    ///@param token The address of the token to redeem
    ///@param amount The amount of collateral to redeem
    ///@param amount sending standard with 18 decimal places. Example 1e18, 1000e18, etc.
    ///@dev The redeemCollateral function performs the verifyHealthFactor check to verify the health of the position.
    function redeemCollateral(address token, uint256 amount) external;
    
    ///@param amountToMint The amount of MST token to mint
    function mintMST(uint256 amountToMint) external;

    ///@param amountToBurn The amount of MST token to brun
    function burnMST(uint256 amountToBurn) external;

    ///@param token the ERC20 token address of the user's collateral to be liquidated
    ///@param user the wallet of the user to be liquidated
    ///@param debtAmount the amount of MST due from the user
    ///@notice This function will be in charge of liquidated the debts that break the health factor.
    ///@dev The protocol should always work with over-collateralization, for example 200%, 
    ///so that the user who is going to liquidated the debt has a bonus or incentive to do so.
    ///@dev A know bug would be if the protocol were 100 % or less collateralized , then we wouldn't be able to incentive the liquidators.
    ///For example, if the price of the collateral plummeted before anyone could be liquidated.
    function liquidate(address token, address user, uint256 debtAmount) external;

    function getHealthFactor(address user) external view returns(uint healthFactor);
}