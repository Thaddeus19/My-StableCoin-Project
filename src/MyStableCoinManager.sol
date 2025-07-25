//SPDX-License-Identifier: MIT

pragma solidity 0.8.27;

import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {SafeERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {AggregatorV3Interface} from "@chainlink/interfaces/feeds/AggregatorV3Interface.sol";
import {IMyStableCoinManager} from "./interfaces/IMyStableCoinManager.sol";
import {MyStablecoin} from "./MyStableCoin.sol";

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

contract MyStablecoinManager is IMyStableCoinManager, ReentrancyGuardTransient {
    using SafeERC20 for IERC20;

    //Errors
    error StablecoinManager_ZeroAmount();
    error StablecoinManager_TokenNotAllowed();
    error StablecoinManager_AddressZero();
    error StablecoinManager_LengthMismatch();
    error StablecoinManager_BreakHealthFactor(uint256 userHealthFactor);
    error StablecoinManager_MintFail();
    error StablecoinManager_HealthFactorOK();
    error StablecoinManager_HealthFactorStillBroken();

    mapping(uint256 id => address token) private tokenList;
    mapping(address token => bool status) public tokenAllowed;
    mapping(address token => address priceFeed) public priceInfo;
    mapping(address userWallet => mapping(address token => uint256 amount)) public collateralDeposited;
    mapping(address userWallet => uint256 amountMinted) public stablecoinAmountMinted;

    MyStablecoin public immutable myStablecoin;
    ///@dev This is because the priceFeed of the two tokens we are going to use have 8 decimal places,
    //so we need this setting for the calculations.
    uint256 private constant PRICE_PRECISION = 1e10;
    uint256 private constant PRECISION = 1e18;
    ///@dev 150% overcollateralized
    uint256 private constant THRESHOLD = 50;
    uint256 private constant LIQUIDATION_PRECISION = 100;
    uint256 private constant MIN_HEALTHFACTOR = 1e18; //1e18 = 1 HEALTHFACTOR
    ///@dev 10% bonus
    uint256 private constant LIQUIDATION_BONUS = 10;

    //modifier
    function notZeroAmount(uint256 amount) private pure {
        if (amount == 0) {
            revert StablecoinManager_ZeroAmount();
        }
    }

    function isAllowToken(address token) private view {
        if (!tokenAllowed[token]) {
            revert StablecoinManager_TokenNotAllowed();
        }
    }

    function isAddressZero(address token) private pure {
        if (token == address(0)) {
            revert StablecoinManager_AddressZero();
        }
    }

    constructor(address stablecoin, address[] memory tokens, address[] memory prices) {
        isAddressZero(stablecoin);
        uint256 tokensLength = tokens.length;

        if (tokensLength != prices.length) {
            revert StablecoinManager_LengthMismatch();
        }

        for (uint256 i = 0; i < tokensLength;) {
            tokenList[i] = tokens[i];
            tokenAllowed[tokens[i]] = true;
            priceInfo[tokens[i]] = prices[i];
            unchecked {
                ++i;
            }
        }
        myStablecoin = MyStablecoin(stablecoin);
    }

    //External functions
    function depositCollateral(address token, uint256 amount) public nonReentrant {
        notZeroAmount(amount);
        isAllowToken(token);

        collateralDeposited[msg.sender][token] += amount;

        emit CollateralDeposited(msg.sender, token, amount);

        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
    }

    function depositCollateralAndMint(address collateralToken, uint256 collateralAmount, uint256 amountToMint)
        external
    {
        depositCollateral(collateralToken, collateralAmount);
        mintMST(amountToMint);
    }

    function redeemCollateralForMST(address collateralToken, uint256 collateralAmount, uint256 amountToBurn) external {
        burnMST(amountToBurn);
        redeemCollateral(collateralToken, collateralAmount);
    }

    function redeemCollateral(address token, uint256 amount) public nonReentrant {
        notZeroAmount(amount);
        isAllowToken(token);

        _redeemCollateral(token, msg.sender, msg.sender, amount);

        verifyHealthFactor(msg.sender);
    }

    function mintMST(uint256 amountToMint) public nonReentrant {
        notZeroAmount(amountToMint);

        stablecoinAmountMinted[msg.sender] += amountToMint;

        verifyHealthFactor(msg.sender);

        bool success = myStablecoin.mint(msg.sender, amountToMint);

        if (!success) {
            revert StablecoinManager_MintFail();
        }
    }
    /* $200 Collateral
        100 MST
        (USDCollateral * THRESHOLD) / LIQUIDATION_PRECISION;
        200 * 50 / 100 = 100
        healthFactor = (collateraladjustment * PRECISION) / totalMSTMInted;
        100 * 1e18 / 100e18 = 1
        1 < 1 false
        -----------
        $200 Collateral
        50 MST
        (USDCollateral * THRESHOLD) / LIQUIDATION_PRECISION;
        200 * 50 / 100 = 100
        healthFactor = (collateraladjustment * PRECISION) / totalMSTMInted;
        100 * 1e18 / 50e18 = 2
        2 < 1 false
        -----------------------------
        $200 Collateral
        0 MST
        (USDCollateral * THRESHOLD) / LIQUIDATION_PRECISION;
        200 * 50 / 100 = 100
        healthFactor = (collateraladjustment * PRECISION) / totalMSTMInted;
        100 * 1e18 / 0 = error
        revert

        so verifyHealthFactor(msg.sender) is not placed in function burnMST
        With the update to the verifyHealthFactor function it no longer reverts if the user has 0 in totalMSTMInted; but I don't see the need to validate the HealthFactor. 
        Since if you burn some or all of the tokens; you are releasing your collateral from debt.
     */

    function burnMST(uint256 amountToBurn) public nonReentrant {
        notZeroAmount(amountToBurn);

        _burnMST(msg.sender, msg.sender, amountToBurn);
    }

    function liquidate(address collateralToken, address user, uint256 debtAmount) external nonReentrant {
        notZeroAmount(debtAmount);
        isAllowToken(collateralToken);

        uint256 startHealthFactor = _healthFactor(user);
        if (startHealthFactor >= MIN_HEALTHFACTOR) {
            revert StablecoinManager_HealthFactorOK();
        }

        uint256 tokenAmountFromDebtpaid = getTokenAmountFromUSD(collateralToken, debtAmount);

        uint256 bonusAmount = (tokenAmountFromDebtpaid * LIQUIDATION_BONUS) / LIQUIDATION_PRECISION;

        uint256 totalCollateralForLiquidator = tokenAmountFromDebtpaid + bonusAmount;

        _redeemCollateral(collateralToken, user, msg.sender, totalCollateralForLiquidator);

        _burnMST(msg.sender, user, debtAmount);

        uint256 finalHealthFactor = _healthFactor(user);
        if (finalHealthFactor <= startHealthFactor) {
            revert StablecoinManager_HealthFactorStillBroken();
        }

        verifyHealthFactor(msg.sender);
    }

    //View Functions
    function getHealthFactor(address user) external view returns (uint256 healthFactor) {
        healthFactor = _healthFactor(user);
    }

    function getCollateralInUSD(address user) public view returns (uint256 USDCollateral) {
        uint256 i = 0;

        while (tokenList[i] != address(0)) {
            uint256 amount = collateralDeposited[user][tokenList[i]];

            USDCollateral += getUSDValue(tokenList[i], amount);

            unchecked {
                ++i;
            }
        }
    }

    ///@notice para evitar manipulaciones agregar una validacion para verificar que updatedAt no supere el maximo de tiempo
    ///que toleramos de actualizacion. Ejemplo 5 min si updatedAt fue hace mas de 5 min revertir la funcion o retornar 0 como valor.
    function getUSDValue(address token, uint256 amount) public view returns (uint256 USDValue) {
        (, int256 price,, /* uint256 updatedAt */,) = AggregatorV3Interface(priceInfo[token]).latestRoundData();

        USDValue = ((uint256(price) * PRICE_PRECISION) * amount) / PRECISION;
    }

    ///@param USDAmount The USD Amount in WEI. 1 USD = 1e18;
    function getTokenAmountFromUSD(address collateralToken, uint256 USDAmount) public view returns (uint256) {
        (, int256 price,, /* uint256 updatedAt */,) =
            AggregatorV3Interface(priceInfo[collateralToken]).latestRoundData();

        return (USDAmount * PRECISION) / (uint256(price) * PRICE_PRECISION);
    }

    //Internal & Private Functions
    function verifyHealthFactor(address user) private view {

        uint256 totalMSTMInted = stablecoinAmountMinted[user];
        if (totalMSTMInted == 0) return; //User has no debt, there is nothing to verify

        uint256 healthFactor = _healthFactor(user);

        if (healthFactor < MIN_HEALTHFACTOR) {
            revert StablecoinManager_BreakHealthFactor(healthFactor);
        }
    }

    ///@notice If a user healthFactor goes below 1, they can be liquidated.
    function _healthFactor(address user) private view returns (uint256 healthFactor) {
        uint256 totalMSTMInted = stablecoinAmountMinted[user];
        uint256 USDCollateral = getCollateralInUSD(user);

        uint256 collateraladjustment = (USDCollateral * THRESHOLD) / LIQUIDATION_PRECISION;

        healthFactor = (collateraladjustment * PRECISION) / totalMSTMInted;
    }

    function _redeemCollateral(address token, address user, address receiver, uint256 amount) private {
        collateralDeposited[user][token] -= amount;

        emit RedeemCollateral(user, receiver, token, amount);

        IERC20(token).safeTransfer(receiver, amount);
    }

    function _burnMST(address payingUser, address onBehalfOf, uint256 amountToBurn) private {
        stablecoinAmountMinted[onBehalfOf] -= amountToBurn;

        IERC20(address(myStablecoin)).safeTransferFrom(payingUser, address(this), amountToBurn);

        myStablecoin.burn(amountToBurn);
    }
}
