//SPDX-License-Identifier: MIT

pragma solidity 0.8.27;

import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {SafeERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {AggregatorV3Interface} from "@chainlink/interfaces/feeds/AggregatorV3Interface.sol";
import {IMyStableCoinManager} from "./interfaces/IMyStableCoinManager.sol";
import {FixedPointMathLib} from "@solady/utils/FixedPointMathLib.sol";
import {MyStablecoin} from "./MyStableCoin.sol";
import {IToken} from "./interfaces/IToken.sol";

/* @title: MyStablecoinManager
 * @author: ThaddeusCrypto
 *
 * The system maintain a 1 token == $1 peg.
 * No governance, no fee and only backed by WETH and WBTC.
 * Our Stablecoin should always be "overCollateralized". Never, the value of all collateral <= the dolar backed 
 * value of all the MST.
 *
 * @notice This contract is for study purposes only. Don't use in production without first auditing it.
 */

contract MyStablecoinManager is IMyStableCoinManager, ReentrancyGuardTransient {
    using SafeERC20 for IERC20;

    //Errors
    error StablecoinManager_ZeroAmount();
    error StablecoinManager_OnlyOneAmount();
    error StablecoinManager_TokenNotAllowed();
    error StablecoinManager_AddressZero();
    error StablecoinManager_LengthMismatch();
    error StablecoinManager_BreakHealthFactor(uint256 userHealthFactor);
    error StablecoinManager_MintFail();
    error StablecoinManager_HealthFactorOK();
    error StablecoinManager_HealthFactorStillBroken();
    error StablecoinManager_InvalidPriceOracle();
    error StablecoinManager_MoreThanCollateral();
    error StablecoinManager_NoDebt();
    error StablecoinManager_InsufficientCollateral();
    error StablecoinManager_StalePrice(address token, uint256 updatedAt);
    error StablecoinManager_FailedTransferETH();

    struct LiquidationsParams {
        uint256 usdToRepay;
        uint256 bonusUSD;
        uint256 totalUSDRequired;
        uint256 usdRecovered;
        address token;
        uint256 userCollateral;
        uint256 collateralInUSD;
        uint256 remainingUSD;
        uint256 redeemUSD;
        uint256 redeemAmount;
    }

    struct TokenInfo {
        uint8 decimals;
        bool status;
    }

    mapping(uint256 id => address token) private tokenList;
    mapping(address token => TokenInfo) public tokenAllowed;
    mapping(address token => address priceFeed) public priceInfo;
    mapping(address userWallet => mapping(address token => uint256 amount)) public collateralDeposited;
    mapping(address userWallet => uint256 amountMinted) public stablecoinAmountMinted;
    
    uint256 private immutable tokenCount;

    MyStablecoin public immutable myStablecoin;
    ///@dev This is because the priceFeed of the two tokens we are going to use have 8 decimal places,
    //so we need this setting for the calculations.
    uint256 private constant PRICE_PRECISION = 1e10;
    uint256 private constant PRECISION = 1e18;
    ///@dev 150% overcollateralized
    uint256 private constant THRESHOLD = 150;
    uint256 private constant LIQUIDATION_PRECISION = 100;
    uint256 private constant MIN_HEALTHFACTOR = 1e18; //1e18 = 1 HEALTHFACTOR
    ///@dev 10% bonus
    uint256 private constant LIQUIDATION_BONUS = 10;
    uint256 private constant MAX_PRICE_DELAY = 1 hours;
    address private constant ETH_ADDRESS = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    //modifier
    function notZeroDeposit(uint256 tokenAmount, uint256 nativeAmount) private pure {
        if (tokenAmount == 0 && nativeAmount == 0) {
            revert StablecoinManager_ZeroAmount();
        }

        if (tokenAmount != 0 && nativeAmount != 0) {
            revert StablecoinManager_OnlyOneAmount();
        }
    }

    function notZeroAmount(uint256 tokenAmount) private pure {
        if (tokenAmount == 0) {
            revert StablecoinManager_ZeroAmount();
        }
    }

    function isAllowToken(address token) private view {
        if (!tokenAllowed[token].status) {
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

            if (tokens[i] == ETH_ADDRESS) {
                tokenAllowed[tokens[i]].decimals = 18;
            } else {
                tokenAllowed[tokens[i]].decimals = IToken(tokens[i]).decimals();
            }

            tokenAllowed[tokens[i]].status = true;
            priceInfo[tokens[i]] = prices[i];

            unchecked {
                ++tokenCount;
                ++i;
            }
        }
        myStablecoin = MyStablecoin(stablecoin);
    }

    //External functions
    function depositCollateral(address token, uint256 amount) public payable nonReentrant {
        notZeroDeposit(amount, msg.value);
        isAllowToken(token);

        if (token != ETH_ADDRESS) {
            uint8 decimals = tokenAllowed[token].decimals;
            uint256 normalizedAmount = amount * (10 ** (18 - decimals));
            collateralDeposited[msg.sender][token] += normalizedAmount;
            IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
            emit CollateralDeposited(msg.sender, token, amount);
        } else {
            collateralDeposited[msg.sender][token] += msg.value;
            emit CollateralDeposited(msg.sender, token, msg.value);
        }
    }

    function depositCollateralAndMint(address collateralToken, uint256 collateralAmount, uint256 amountToMint)
        external
        payable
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

        if (collateralDeposited[msg.sender][token] < amount) {
            revert StablecoinManager_MoreThanCollateral();
        }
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
    
    /*  $200 Collateral
        100 MST
        (USDCollateral * LIQUIDATION_PRECISION) / THRESHOLD;
        200 * 100 / 150 = 133.33333333
        healthFactor = (collateraladjustment * PRECISION) / totalMSTMInted;
        collateraladjustment = 200 * 0.6666666667 = 133.33333334;
        healthFactor = (133.33333334) / 100 = 1.333

        healthFactor = 133333333340000000000 * 1e18 / 100e18 = 1.333333333e18
        1.333333333e18 < 1 false
        -----------
        $200 Collateral
        50 MST
        (USDCollateral * LIQUIDATION_PRECISION) / THRESHOLD;
        200 * 100 / 150 = 133.33333333
        healthFactor = (collateraladjustment * PRECISION) / totalMSTMInted;
        collateraladjustment = 200 * 0.6666666667 = 133.33333334;
        healthFactor = (133.33333334) / 50 = 2.6666666668

        healthFactor = 133333333340000000000 * 1e18 / 50e18 = 2.666666666e18
        2.666666666e18 < 1 false
        -----------------------------
        $200 Collateral
        0 MST
        (USDCollateral * LIQUIDATION_PRECISION) / THRESHOLD;
        200 * 100 / 150 = 133.33333333
        healthFactor = (collateraladjustment * PRECISION) / totalMSTMInted;
        collateraladjustment = 200 * 0.6666666667 = 133.33333334;
        healthFactor = (133.33333334) / 0 = error

        healthFactor = 133333333340000000000 * 1e18 / 0 = error
        error < 1 false revert

        Intentionally don't call verifyHealthFactor(msg.sender) inside burnMST.
        Burning debt is always allowed, even when the user is undercollateralized.
        Health factor is only validated in functions that release collateral.
        The updated verifyHealthFactor no longer reverts when totalMSTMInted == 0,
        since burning debt effectively reduces the user’s obligation and improves their position.
     */

    function burnMST(uint256 amountToBurn) public nonReentrant {
        notZeroAmount(amountToBurn);

        _burnMST(msg.sender, msg.sender, amountToBurn);
    }

    /* tokenAmountFromDebtpaid = (USDAmount * 1e18 / (uint256(price)));
       bonusAmount = (tokenAmountFromDebtpaid * LIQUIDATION_BONUS) / LIQUIDATION_PRECISION;
       totalCollateralForLiquidator = tokenAmountFromDebtpaid + bonusAmount;

    Scenario #1
    - Opening price: 2000e18
    - Collateral: 0.1 ETH
    - Collateral in USD: 200
    - Price drops to: 1480e18
    - Collateral in USD: 148

    Liquidation calculation:
    - USDAmount = 100 USD
    - tokenAmountFromDebtPaid = (100e18 * 1e18) / 1480e18 = 6.75676e16 (0.06756756756756757)
    - bonusAmount = (6.75676e16 * 10) / 100 = 6.75676e15 (0.00675676)
    - totalCollateralForLiquidator = 6.75676e16 + 6.75676e15 = 7.432436e16 (0.07432436)
    - 7.432436e16 > 1e17 → false (no overflow)
    - userRemainingCollateral = 2.567564e16 (0.02567564)

    Scenario #2 — Black Swan Event (43.1% ETH price drop)
    - Opening price: 2000e18
    - Collateral: 0.1 ETH
    - Collateral in USD: 200
    - Price drops to: 1138e18
    - Collateral in USD: 113.80

    Liquidation calculation:
    - USDAmount = 100 USD
    - tokenAmountFromDebtPaid = (100e18 * 1e18) / 1138e18 = 8.7872e16 (0.087872)
    - bonusAmount = (8.7872e16 * 10) / 100 = 8.7872e15 (0.0087872)
    - totalCollateralForLiquidator = 8.7872e16 + 8.7872e15 = 9.66592e16 (0.0966592)
    - 9.66592e16 > 1e17 → false (no overflow)
    - userRemainingCollateral = 3.3408e15 (0.0033408)

    The following scenario demonstrates the risk of using highly volatile cryptocurrencies or tokens — especially shitcoins — as collateral.

    Scenario with Worldcoin (WLD)
    - Opening price: 1.65e18 (1.65)
    - Collateral: 121.2121 WLD
    - Collateral in USD: 200
    - Price drops to: 8.9e17 (0.89 → 46.06% drop in 14 days)
    - Collateral in USD: 107.87

    Liquidation calculation:
    - USDAmount = 100 USD
    - tokenAmountFromDebtPaid = (100e18 * 1e18) / 8.9e17 = 1.1235955e20 (112.35955 WLD)
    - bonusAmount = (1.1235955e20 * 10) / 100 = 1.1235955e19 (11.235955 WLD)
    - totalCollateralForLiquidator = 1.1235955e20 + 1.1235955e19 = 1.23595505e20 (123.595505 WLD)
    - 1.23595505e20 > 1.212121e20 → true → liquidation function reverts (not enough collateral to pay liquidator)
    - userRemainingCollateral = 0
    */
    ///@dev The total liquidation vs. close factor system is used because:
    ///1) The position is closed 100%, leaving no residual debt.
    ///2) The system doesn't run the risk of a “half-bankrupt” user continuing to have debt.

    function liquidate(address user) external nonReentrant {

        uint256 totalMSTMInted = stablecoinAmountMinted[user];

        if (totalMSTMInted == 0) revert StablecoinManager_NoDebt();

        uint256 startHealthFactor = _healthFactor(user, totalMSTMInted);
        if (startHealthFactor >= MIN_HEALTHFACTOR) {
            revert StablecoinManager_HealthFactorOK();
        }

        LiquidationsParams memory liquidationsParams;

        liquidationsParams.usdToRepay = totalMSTMInted;

        liquidationsParams.bonusUSD =
            FixedPointMathLib.mulDiv(liquidationsParams.usdToRepay, LIQUIDATION_BONUS, LIQUIDATION_PRECISION);

        liquidationsParams.totalUSDRequired = liquidationsParams.usdToRepay + liquidationsParams.bonusUSD;

        uint256 i = 0;

        while (tokenList[i] != address(0) && liquidationsParams.usdRecovered < liquidationsParams.totalUSDRequired) {
            liquidationsParams.token = tokenList[i];
            liquidationsParams.userCollateral = collateralDeposited[user][liquidationsParams.token];

            if (liquidationsParams.userCollateral == 0) {
                unchecked {
                    ++i;
                }
                continue;
            }

            liquidationsParams.collateralInUSD =
                getUSDValue(liquidationsParams.token, liquidationsParams.userCollateral);

            liquidationsParams.remainingUSD = liquidationsParams.totalUSDRequired - liquidationsParams.usdRecovered;

            liquidationsParams.redeemUSD = liquidationsParams.collateralInUSD > liquidationsParams.remainingUSD
                ? liquidationsParams.remainingUSD
                : liquidationsParams.collateralInUSD;

            liquidationsParams.redeemAmount =
                getTokenAmountFromUSD(liquidationsParams.token, liquidationsParams.redeemUSD);

            _redeemCollateral(liquidationsParams.token, user, msg.sender, liquidationsParams.redeemAmount);

            liquidationsParams.usdRecovered += liquidationsParams.redeemUSD;

            unchecked {
                ++i;
            }
        }

        if (liquidationsParams.usdRecovered < liquidationsParams.totalUSDRequired) {
            revert StablecoinManager_InsufficientCollateral();
        }

        _burnMST(msg.sender, user, liquidationsParams.usdToRepay);
      
        verifyHealthFactor(msg.sender);
    }

    //View Functions
    function getHealthFactor(address user) external view returns (uint256 healthFactor) {
        uint256 totalMSTMInted = stablecoinAmountMinted[user];

        if (totalMSTMInted == 0) return type(uint256).max; //User has no debt, nothing to verify

        healthFactor = _healthFactor(user, totalMSTMInted);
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

    ///@param amount The amount in WEI. 1 USD = 1e18;
    ///@notice To prevent manipulation, add a validation to verify that updatedAt doesn't exceed the maximum update time we tolerate.
    ///@notice For example, if updatedAt was more than 5 minutes ago, revert the function or return 0 as the value.
    ///@dev Chainlink Oracle returns price in 1e8, so we scale it to 1e18 using PRICE_PRECISION = 1e10
    function getUSDValue(address collateralToken, uint256 amount) public view returns (uint256) {
        (, int256 price,, uint256 updatedAt,) = AggregatorV3Interface(priceInfo[collateralToken]).latestRoundData();
   
        if (price <= 0) return 0;

        if (block.timestamp - updatedAt > MAX_PRICE_DELAY) {
            revert StablecoinManager_StalePrice(collateralToken, updatedAt);
        }

        return FixedPointMathLib.mulWad((uint256(price) * PRICE_PRECISION), amount);
    }

    ///@param USDAmount The USD Amount in WEI. 1 USD = 1e18;
    ///@notice To prevent manipulation, add a validation to verify that updatedAt doesn't exceed the maximum update time we tolerate.
    ///@notice For example, if updatedAt was more than 5 minutes ago, revert the function or return 0 as the value.
    ///@dev Chainlink Oracle returns price in 1e8, so we scale it to 1e18 using PRICE_PRECISION = 1e10
    function getTokenAmountFromUSD(address collateralToken, uint256 USDAmount) public view returns (uint256) {
        (, int256 price,, uint256 updatedAt,) = AggregatorV3Interface(priceInfo[collateralToken]).latestRoundData();

        if (price <= 0) {
            revert StablecoinManager_InvalidPriceOracle();
        }

        if (block.timestamp - updatedAt > MAX_PRICE_DELAY) {
            revert StablecoinManager_StalePrice(collateralToken, updatedAt);
        }

        return FixedPointMathLib.divWad(USDAmount, (uint256(price) * PRICE_PRECISION));
    }

     function getCollateralTokens() public view returns (address[] memory) {
       address[] memory tokens = new address[](tokenCount);

        for (uint256 i = 0; i < tokenCount;) {
            tokens[i] = tokenList[i];

            unchecked{
                ++i;
            }
        }

        return tokens;
    }

    //Internal & Private Functions
    function verifyHealthFactor(address user) private view {
        uint256 totalMSTMInted = stablecoinAmountMinted[user];
        if (totalMSTMInted == 0) return; //User has no debt, nothing to verify

        uint256 healthFactor = _healthFactor(user, totalMSTMInted);
       
        if (healthFactor < MIN_HEALTHFACTOR) {
            revert StablecoinManager_BreakHealthFactor(healthFactor);
        }
    }

    ///@notice If a user healthFactor goes below 1, they can be liquidated.
    function _healthFactor(address user, uint256 totalMSTMInted) private view returns (uint256 healthFactor) {
        uint256 USDCollateral = getCollateralInUSD(user);
       
        uint256 ratio = FixedPointMathLib.divWad(LIQUIDATION_PRECISION, THRESHOLD);
        
        uint256 collateraladjustment = FixedPointMathLib.mulWad(USDCollateral, ratio);
       
        healthFactor = FixedPointMathLib.divWad(collateraladjustment, totalMSTMInted);
    }

    function _redeemCollateral(address token, address user, address receiver, uint256 amount) private {
        collateralDeposited[user][token] -= amount;

        if (token != ETH_ADDRESS) {
            uint8 decimals = tokenAllowed[token].decimals;
            uint256 factor = 10 ** (18 - decimals);
            uint256 normalizedAmount = amount / factor;

            IERC20(token).safeTransfer(receiver, normalizedAmount);
            emit RedeemCollateral(user, receiver, token, normalizedAmount);
        } else {
            sendEther(receiver, amount);
            emit RedeemCollateral(user, receiver, token, amount);
        }
    }

    function _burnMST(address payingUser, address onBehalfOf, uint256 amountToBurn) private {
        stablecoinAmountMinted[onBehalfOf] -= amountToBurn;

        IERC20(address(myStablecoin)).safeTransferFrom(payingUser, address(this), amountToBurn);

        myStablecoin.burn(amountToBurn);
    }

    function sendEther(address recipient, uint256 amount) private {
        (bool success,) = payable(recipient).call{value: amount}("");
        if (!success) {
            revert StablecoinManager_FailedTransferETH();
        }
    }
}
