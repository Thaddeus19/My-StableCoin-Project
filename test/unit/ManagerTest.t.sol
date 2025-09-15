// SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Test, console} from "forge-std/Test.sol";
import {DeployStablecoinScript} from "../../script/DeployStablecoin.s.sol";
import {MyStablecoin} from "../../src/MyStableCoin.sol";
import {MyStablecoinManager, IMyStableCoinManager} from "../../src/MyStableCoinManager.sol";
import {NetworkConfigData} from "../../script/NetworkConfig.s.sol";
import {AggregatorV3Interface} from "@chainlink/interfaces/feeds/AggregatorV3Interface.sol";
import {ERC20Mock} from "../Mocks/ERC20Mock.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import { FixedPointMathLib } from "@solady/utils/FixedPointMathLib.sol";

interface AggregatorInterface{
    function updateAnswer(int256 _answer) external;
    function updateRoundData(uint80 _roundId, int256 _answer, uint256 _timestamp, uint256 _startedAt) external;
}

contract ManagerTest is Test {
    //Mint event
    event Transfer(address indexed from, address indexed to, uint256 value);

    MyStablecoin public myStablecoin;
    MyStablecoinManager public manager;
    DeployStablecoinScript private deployer;
    NetworkConfigData private networkConfigData;
    AggregatorV3Interface ethUSDPriceFeed;
    address ETH_ADDRESS;
    AggregatorV3Interface btcUSDPriceFeed;
    address wbtc;

    address alice = makeAddr("alice");
    address liquidator = makeAddr("liquidator");

    uint256 public constant ETH_BALANCE = 10 ether;
    uint256 public constant WBTC_BALANCE = 5e8; //5 WBTC
    uint256 public constant MST_BALANCE = 20000e18; //20K MST

    function setUp() public {
        deployer = new DeployStablecoinScript();

        (myStablecoin, manager, networkConfigData) = deployer.run();

        ethUSDPriceFeed = AggregatorV3Interface(networkConfigData.token1PriceFeed);
        ETH_ADDRESS = networkConfigData.token1;
        btcUSDPriceFeed = AggregatorV3Interface(networkConfigData.token2PriceFeed);
        wbtc = networkConfigData.token2;

        vm.deal(alice, ETH_BALANCE);
        ERC20Mock(wbtc).mint(alice, WBTC_BALANCE);

        deal(address(myStablecoin),liquidator, MST_BALANCE);
    }

    function test_constructor_initialized() public view {
        address priceFeed1 = manager.priceInfo(ETH_ADDRESS);
        address priceFeed2 = manager.priceInfo(wbtc);
        (, bool status1) = manager.tokenAllowed(ETH_ADDRESS);
        (, bool status2) = manager.tokenAllowed(wbtc);
        assertEq(status1, true);
        assertEq(status2, true);
        assertEq(address(manager.myStablecoin()), address(myStablecoin));
        assertEq(address(ethUSDPriceFeed), address(priceFeed1));
        assertEq(address(btcUSDPriceFeed), address(priceFeed2));
    }

    function test_fail_constructor_initialized_LengthMismatch() public {
        address[] memory tokens = new address[](2);
        address[] memory priceFeeds = new address[](1);

        tokens[0] = networkConfigData.token1;
        tokens[1] = networkConfigData.token2;
        priceFeeds[0] = networkConfigData.token2PriceFeed;

        vm.expectRevert(MyStablecoinManager.StablecoinManager_LengthMismatch.selector);
        new MyStablecoinManager(address(myStablecoin), tokens, priceFeeds);
    }

    function test_fail_initialize_constructor_is_zero_address() public {
        address[] memory tokens = new address[](2);
        address[] memory priceFeeds = new address[](2);

        tokens[0] = networkConfigData.token1;
        tokens[1] = networkConfigData.token2;
        priceFeeds[0] = networkConfigData.token2PriceFeed;
        priceFeeds[1] = networkConfigData.token2PriceFeed;

        vm.expectRevert(MyStablecoinManager.StablecoinManager_AddressZero.selector);
        new MyStablecoinManager(address(0), tokens, priceFeeds);
    }

    function test_getUSDValue() public view {
        uint256 ethAmount = 5e18;
        uint256 expectedUsdValue = 10000e18;
        uint256 actualUSDValue = manager.getUSDValue(ETH_ADDRESS, ethAmount);

        assertEq(expectedUsdValue, actualUSDValue);
    }

    function test_getTokenAmount_FromUSD() public view {
        uint256 usdAmount = 100e18;
        uint256 expectedTokenAmount = 0.05 ether;
        uint256 actualUSDAmount = manager.getTokenAmountFromUSD(ETH_ADDRESS, usdAmount);

        assertEq(actualUSDAmount, expectedTokenAmount);
    }

    function test_fail_depositZeroCollateral() public {
        vm.startPrank(alice);

        vm.expectRevert(MyStablecoinManager.StablecoinManager_ZeroAmount.selector);
        manager.depositCollateral(ETH_ADDRESS, 0);

        vm.stopPrank();
    }

    function test_fail_depositInvalidCollateralToken() public {
        vm.startPrank(alice);
        uint256 collateralAmount = 10 ether;

        vm.expectRevert(MyStablecoinManager.StablecoinManager_TokenNotAllowed.selector);
        manager.depositCollateral(address(0x8525), collateralAmount);

        vm.stopPrank();
    }

    function test_fail_depositCollateralTokenNotApproved() public {
        vm.startPrank(alice);
        uint256 collateralAmount = 10 ether;

        vm.expectRevert(
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientAllowance.selector, address(manager), 0, collateralAmount
            )
        );
        manager.depositCollateral(wbtc, collateralAmount);

        vm.stopPrank();
    }

    function test_fail_depositCollateral_Both_Tokens() public {
        vm.startPrank(alice);
        uint256 ETHcollateralAmount = 10 ether;
        uint256 WBTCcollateralAmount = 5e7;

        vm.expectRevert(MyStablecoinManager.StablecoinManager_OnlyOneAmount.selector);
        manager.depositCollateral{value: ETHcollateralAmount}(wbtc, WBTCcollateralAmount);

        vm.stopPrank();
    }

    function test_deposit_collateral() public {
        uint256 collateralAmount = 10 ether;

        vm.startPrank(alice);

        uint256 totalMintedBefore = manager.stablecoinAmountMinted(alice);
        uint256 collateralBefore = manager.collateralDeposited(alice, ETH_ADDRESS);
        uint256 USDCollateralBefore = manager.getCollateralInUSD(alice);

        vm.expectEmit(true, false, false, true);
        emit IMyStableCoinManager.CollateralDeposited(alice, ETH_ADDRESS, collateralAmount);
        manager.depositCollateral{value: collateralAmount}(ETH_ADDRESS, 0);

        uint256 totalMintedAfter = manager.stablecoinAmountMinted(alice);
        uint256 collateralAfter = manager.collateralDeposited(alice, ETH_ADDRESS);
        uint256 USDCollateralAfter = manager.getCollateralInUSD(alice);

        assertEq(totalMintedBefore, totalMintedAfter);
        assertGt(collateralAfter, collateralBefore);
        assertGt(USDCollateralAfter, USDCollateralBefore);
        assertEq(collateralAfter, collateralAmount);
        assertEq(USDCollateralAfter, 20000e18);

        vm.stopPrank();
    }

    function test_deposit_collateralToken() public {
        uint256 collateralAmount = 5e7;
        approveAmountCollateral(collateralAmount);

        vm.startPrank(alice);

        uint256 totalMintedBefore = manager.stablecoinAmountMinted(alice);
        uint256 collateralBefore = manager.collateralDeposited(alice, wbtc);
        uint256 USDCollateralBefore = manager.getCollateralInUSD(alice);

        vm.expectEmit(true, false, false, true);
        emit IMyStableCoinManager.CollateralDeposited(alice, wbtc, collateralAmount);
        manager.depositCollateral(wbtc, collateralAmount);

        uint256 totalMintedAfter = manager.stablecoinAmountMinted(alice);
        uint256 collateralAfter = manager.collateralDeposited(alice, wbtc);
        uint256 USDCollateralAfter = manager.getCollateralInUSD(alice);

        assertEq(totalMintedBefore, totalMintedAfter);
        assertGt(collateralAfter, collateralBefore);
        assertGt(USDCollateralAfter, USDCollateralBefore);
        assertEq(collateralAfter, (collateralAmount * 1e10));
        assertEq(USDCollateralAfter, 2500e18);

        vm.stopPrank();
    }

    function test_mint_MST() public {
        test_deposit_collateral();

        vm.startPrank(alice);

        uint256 amountToMint = 5000e18;

        vm.expectEmit(true, false, false, true);
        emit Transfer(address(0), alice, amountToMint);
        manager.mintMST(amountToMint);

        uint256 totalMintedAfter = manager.stablecoinAmountMinted(alice);

        assertEq(totalMintedAfter, amountToMint);
        assertEq(myStablecoin.balanceOf(alice), amountToMint);
        assertGt(manager.getHealthFactor(alice), 1e18);

        vm.stopPrank();
    }

    function test_fail_mint_MST_zero_amount() public {
        test_deposit_collateral();

        vm.startPrank(alice);

        vm.expectRevert(MyStablecoinManager.StablecoinManager_ZeroAmount.selector);
        manager.mintMST(0);

        vm.stopPrank();
    }

    function test_fail_mint_MST_health_factor() public {
        test_deposit_collateral();

        vm.startPrank(alice);

        uint256 amountToMint = 17300e18;

        vm.expectRevert(
            abi.encodeWithSelector(MyStablecoinManager.StablecoinManager_BreakHealthFactor.selector, 770712909441233139)
        );

        manager.mintMST(amountToMint);

        vm.stopPrank();
    }

    function test_deposit_collateral_and_mint_MST() public {
        uint256 collateralAmount = 10 ether;
        uint256 WBTC_Collateral = 1e7; // 0.1 WBTC
        approveAmountCollateral(WBTC_Collateral);
        uint256 amountToMint = 10000e18;

        vm.startPrank(alice);

        uint256 totalMintedBefore = manager.stablecoinAmountMinted(alice);
        uint256 collateralBefore =
            manager.collateralDeposited(alice, ETH_ADDRESS) + manager.collateralDeposited(alice, wbtc);
        uint256 USDCollateralBefore = manager.getCollateralInUSD(alice);

        manager.depositCollateral(wbtc, WBTC_Collateral);
        manager.depositCollateralAndMint{value: collateralAmount}(ETH_ADDRESS, 0, amountToMint);

        uint256 totalMintedAfter = manager.stablecoinAmountMinted(alice);
        uint256 collateralAfter =
            manager.collateralDeposited(alice, ETH_ADDRESS) + manager.collateralDeposited(alice, wbtc);
        uint256 USDCollateralAfter = manager.getCollateralInUSD(alice);

        assertEq(totalMintedBefore, 0);
        assertEq(totalMintedAfter, amountToMint);
        assertEq(myStablecoin.balanceOf(alice), totalMintedAfter);

        assertGt(collateralAfter, collateralBefore);
        assertGt(USDCollateralAfter, USDCollateralBefore);

        assertEq(collateralAfter, (collateralAmount + (WBTC_Collateral * 1e10)));
        assertEq(USDCollateralAfter, 20500e18);

        vm.stopPrank();
    }

    function test_redeemCollateralETH() public {
        test_deposit_collateral();

        uint256 collateralAmount = 10 ether;

        vm.startPrank(alice);

        uint256 ethBalanceBefore = address(alice).balance;
        assertEq(ethBalanceBefore, 0);

        uint256 ethCollateralbefore = manager.collateralDeposited(alice, ETH_ADDRESS);
        assertEq(ethCollateralbefore, collateralAmount);

        vm.expectEmit(true, false, false, true);
        emit IMyStableCoinManager.RedeemCollateral(alice, alice, ETH_ADDRESS, collateralAmount);
        manager.redeemCollateral(ETH_ADDRESS, collateralAmount);

        assertEq(manager.collateralDeposited(alice, ETH_ADDRESS), 0);
        assertEq(address(alice).balance, collateralAmount);
    }

    function test_redeemCollateralToken() public {
        test_deposit_collateralToken();

        uint256 collateralAmount = 5e7;
        uint256 normalizedCollateralAmount = (collateralAmount * 1e10);
        vm.startPrank(alice);

        uint256 tokenBalanceBefore = ERC20Mock(wbtc).balanceOf(alice);
        assertEq(tokenBalanceBefore, (WBTC_BALANCE - collateralAmount));

        uint256 tokenCollateralbefore = manager.collateralDeposited(alice, wbtc);
        assertEq(tokenCollateralbefore, normalizedCollateralAmount);

        vm.expectEmit(true, false, false, true);
        emit IMyStableCoinManager.RedeemCollateral(alice, alice, wbtc, collateralAmount);
        manager.redeemCollateral(wbtc, normalizedCollateralAmount);

        assertEq(manager.collateralDeposited(alice, wbtc), 0);
        assertEq(ERC20Mock(wbtc).balanceOf(alice), (tokenBalanceBefore + collateralAmount));
    }

    function test_redeem_collateral_without_burn_MST() public {
        test_deposit_collateral_and_mint_MST();

        vm.startPrank(alice);

        uint256 collateralAmount = 10 ether;
        uint256 WBTC_Collateral = 1e7; // 0.1 WBTC
        uint256 normalizedWBTCCollateralAmount = (WBTC_Collateral * 1e10);
        uint256 MSTAmount = 10000e18;

        vm.expectEmit(true, false, false, true);
        emit IMyStableCoinManager.RedeemCollateral(alice, alice, wbtc, WBTC_Collateral);
        manager.redeemCollateral(wbtc, normalizedWBTCCollateralAmount);

        assertEq(manager.collateralDeposited(alice, wbtc), 0);
        assertEq(manager.collateralDeposited(alice, ETH_ADDRESS), collateralAmount);
        assertEq(myStablecoin.balanceOf(alice), MSTAmount);
    }

    function test_burn_MST() public {
        test_mint_MST();

        vm.startPrank(alice);

        uint256 amountToBurn = 5000e18;

        myStablecoin.approve(address(manager), amountToBurn);

        vm.expectEmit(true, false, false, true);
        emit Transfer(address(manager), address(0), amountToBurn);
        manager.burnMST(amountToBurn);

        uint256 totalMintedAfter = manager.stablecoinAmountMinted(alice);

        assertEq(totalMintedAfter, 0);
        assertEq(myStablecoin.balanceOf(alice), 0);
        assertEq(manager.getHealthFactor(alice), type(uint256).max);

        vm.stopPrank();
    }

    function test_redeem_collateralToken_and_burn_MST() public {
        test_deposit_collateral_and_mint_MST();

        vm.startPrank(alice);

        uint256 collateralAmount = 10 ether;
        uint256 WBTC_Collateral = 1e7; // 0.1 WBTC
        uint256 normalizedWBTCCollateralAmount = (WBTC_Collateral * 1e10);
        uint256 mintedAmount = 10000e18;
        uint256 MSTAmount = 5000e18;
        myStablecoin.approve(address(manager), MSTAmount);

        vm.expectEmit(true, false, false, true);
        emit IMyStableCoinManager.RedeemCollateral(alice, alice, wbtc, WBTC_Collateral);
        manager.redeemCollateralForMST(wbtc, normalizedWBTCCollateralAmount, MSTAmount);

        assertEq(manager.collateralDeposited(alice, wbtc), 0);
        assertEq(manager.collateralDeposited(alice, ETH_ADDRESS), collateralAmount);
        assertEq(myStablecoin.balanceOf(alice), (mintedAmount - MSTAmount));
    }

    function test_fail_redeem_collateral() public {
        test_deposit_collateral_and_mint_MST();

        vm.startPrank(alice);

        uint256 amountToMint = 3000e18;
        manager.mintMST(amountToMint);

        uint256 collateralAmount = 10 ether;
        uint256 MSTAmount = 13000e18;
        assertEq(myStablecoin.balanceOf(alice), MSTAmount);
        vm.expectRevert(
            abi.encodeWithSelector(MyStablecoinManager.StablecoinManager_BreakHealthFactor.selector, 538461538461538461)
        );
        manager.redeemCollateral(ETH_ADDRESS, (collateralAmount / 2));
    }

    function test_fail_redeem_More_Than_Collateral() public {
        uint256 collateralAmount = 5e7;
        vm.startPrank(alice);
        vm.expectRevert(MyStablecoinManager.StablecoinManager_MoreThanCollateral.selector);
        manager.redeemCollateral(wbtc, (collateralAmount * 1e7));
        vm.stopPrank();
    }

    function test_liquidation_position() public {
        test_deposit_collateral_and_mint_MST();
        uint256 ETH_collateral = 10 ether;
        uint256 WBTC_Collateral = 1e7; // 0.1 WBTC
        uint256 MST_debt = 10000e18;
        int256 newanswer = 1450e8;
        AggregatorInterface(address(ethUSDPriceFeed)).updateAnswer(newanswer);

        vm.startPrank(liquidator);
        myStablecoin.approve(address(manager), MST_debt);
        
        assertLt(manager.getHealthFactor(alice), 1e18);
        uint totalUSDLiquidationReward = getLiquidationReward(MST_debt);
        uint liquidatorETHBalanceBefore = address(liquidator).balance;

        manager.liquidate(alice);

        assertEq(manager.stablecoinAmountMinted(alice),0);
        assertLt(manager.collateralDeposited(alice, ETH_ADDRESS), ETH_collateral);
        assertEq(manager.collateralDeposited(alice, wbtc),(WBTC_Collateral * 1e10));
        assertLt(liquidatorETHBalanceBefore, address(liquidator).balance);
        assertEq(liquidatorETHBalanceBefore, (address(liquidator).balance - manager.getTokenAmountFromUSD(ETH_ADDRESS,totalUSDLiquidationReward)));
        vm.stopPrank();
    }

    function test_Liquidation_Insufficient_Collateral() public {
        test_deposit_collateral();
        uint256 collateralAmount = 10 ether;
        uint256 MST_debt = 13333e18;
        vm.prank(alice);
        manager.mintMST(MST_debt);

        int256 newanswer = 1450e8;
        AggregatorInterface(address(ethUSDPriceFeed)).updateAnswer(newanswer);

        vm.startPrank(liquidator);
        myStablecoin.approve(address(manager), MST_debt);
        
        assertLt(manager.getHealthFactor(alice), 1e18);
        assertEq(manager.collateralDeposited(alice,ETH_ADDRESS), collateralAmount);
        assertEq(manager.collateralDeposited(alice,wbtc), 0);

        vm.expectRevert(MyStablecoinManager.StablecoinManager_InsufficientCollateral.selector);
        manager.liquidate(alice);
    }

    function test_Liquidation_Only_One_Collateral() public {
        test_deposit_collateral();
        uint256 collateralAmount = 10 ether;
        uint256 MST_debt = 10000e18;
        vm.prank(alice);
        manager.mintMST(MST_debt);

        int256 newanswer = 1450e8;
        AggregatorInterface(address(ethUSDPriceFeed)).updateAnswer(newanswer);

        vm.startPrank(liquidator);
        myStablecoin.approve(address(manager), MST_debt);
        
        uint256 ETHCollateralBefore = manager.collateralDeposited(alice,ETH_ADDRESS);
        assertLt(manager.getHealthFactor(alice), 1e18);
        assertEq(ETHCollateralBefore, collateralAmount);
        assertEq(manager.collateralDeposited(alice,wbtc), 0);

        uint liquidatorETHBalanceBefore = address(liquidator).balance; 
        manager.liquidate(alice);

        assertLt(manager.collateralDeposited(alice,ETH_ADDRESS), ETHCollateralBefore);
        assertEq(manager.collateralDeposited(alice,wbtc), 0);
        assertGt(address(liquidator).balance, liquidatorETHBalanceBefore);
    }

    function test_fail_liquidation_position_not_liquidable() public {
        test_deposit_collateral_and_mint_MST();
        uint256 MST_debt = 10000e18;

        vm.startPrank(liquidator);
        
        myStablecoin.approve(address(manager), MST_debt);

        vm.expectRevert(MyStablecoinManager.StablecoinManager_HealthFactorOK.selector);
        manager.liquidate(alice);
        vm.stopPrank();
    }

    function test_fail_liquidation_User_Without_Debt() public {
        test_deposit_collateral();
        uint256 MST_debt = 10000e18;

        vm.startPrank(liquidator);
        
        myStablecoin.approve(address(manager), MST_debt);
        
        vm.expectRevert(MyStablecoinManager.StablecoinManager_NoDebt.selector);
        manager.liquidate(alice);
        vm.stopPrank();
    }

    function test_Oracle_Stale_Price() public {
        (uint80 roundId, int256 answer, uint256 startedAt, , ) = ethUSDPriceFeed.latestRoundData();
        uint256 timestamp = 1725835056;
        AggregatorInterface(address(ethUSDPriceFeed)).updateRoundData(roundId, answer, timestamp, startedAt);
        uint256 amount = 1000e18;
        vm.warp(1757349657);
        vm.expectRevert(
            abi.encodeWithSelector(MyStablecoinManager.StablecoinManager_StalePrice.selector, ETH_ADDRESS,timestamp));
        manager.getUSDValue(ETH_ADDRESS,amount);

        vm.expectRevert(
            abi.encodeWithSelector(MyStablecoinManager.StablecoinManager_StalePrice.selector, ETH_ADDRESS,timestamp));
        manager.getTokenAmountFromUSD(ETH_ADDRESS,amount);
    }   

    function test_Oracle_Invalid_Price() public {
        (uint80 roundId,, uint256 startedAt, uint256 updatedAt, ) = ethUSDPriceFeed.latestRoundData();
       
        AggregatorInterface(address(ethUSDPriceFeed)).updateRoundData(roundId, 0, updatedAt, startedAt);
        uint256 amount = 1000e18;
        vm.warp(1757349657);
        vm.expectRevert(MyStablecoinManager.StablecoinManager_InvalidPriceOracle.selector);
        manager.getTokenAmountFromUSD(ETH_ADDRESS,amount);
    }   

    function approveAmountCollateral(uint256 collateralAmount) private {
        vm.startPrank(alice);
        ERC20Mock(wbtc).approve(address(manager), collateralAmount);
        vm.stopPrank();
    }

    function getLiquidationReward(uint debt) internal pure returns(uint256 totalUSDLiquidationReward) {
        
        uint256 bonusUSD =
            FixedPointMathLib.mulDiv(debt, 10, 100);

        totalUSDLiquidationReward = debt + bonusUSD;
    }

}
