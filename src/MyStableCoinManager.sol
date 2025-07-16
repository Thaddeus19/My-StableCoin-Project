//SPDX-License-Identifier: MIT

pragma solidity 0.8.27;

import {IMyStableCoinManager} from "./interfaces/IMyStableCoinManager.sol";

/* @title: MyStablecoinManager
 * @author: ThaddeusCrypto
 *
 * The system maintain a 1 token == $1 peg.
 * No governance, no fee and only backed by WETH and WBTC.
 * Our Stablecoin should always be "overCollateralized". Never, the value of all collateral <= the dolar backed 
 * value of all the MST.
 *
 * @notice Este contrato se basa en gran medida en el sistema MakerDAO DSS (DAI).
 */

contract MyStablecoinManager is IMyStableCoinManager {

    //Errors
    error StablecoinManager_DepositZeroAmount();
    error StablecoinManager_TokenNotAllowed();
    error StablecoinManager_AddressZero();
    error StablecoinManager_LengthMismatch();

    mapping(address => bool) public tokenAllowed;
    mapping(address token => address priceFeed) public priceInfo;

    //modifier 
    function notZeroAmount(uint256 amount) private pure {
        if(amount == 0) {
            revert StablecoinManager_DepositZeroAmount();
        }
    }
    
    function isAllowToken(address token) private view {
        if(!tokenAllowed[token]){
            revert StablecoinManager_TokenNotAllowed();
        }
    }

    function isAddressZero(address token) private pure {
        if(token == address(0)){
            revert StablecoinManager_AddressZero();
        }   
    }

    constructor(address stablecoin, address[] memory tokens, address[] memory prices) {
        isAddressZero(stablecoin);
        uint256 tokensLength = tokens.length;

        if(tokensLength != prices.length){
            revert StablecoinManager_LengthMismatch();
        }

        for(uint i = 0; i < tokensLength;){
            tokenAllowed[tokens[i]] = true;
            priceInfo[tokens[i]] = prices[i];
            unchecked {
                ++i;
            }
        }
    }

    //External functions
    function depositCollateral(address token, uint256 amount) external {
        notZeroAmount(amount);
        isAllowToken(token);
    }

    function depositCollateralAndMint() external {}

    function redeemCollateralForMST() external {}

    function redeemCollateral() external {}

    function mintMST() external {}

    function burnMST() external {}

    function liquidate() external {}

    function getHealthFactor() external view {}
} 