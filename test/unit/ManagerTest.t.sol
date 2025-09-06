// SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import { Test, console } from "forge-std/Test.sol";
import { DeployStablecoinScript } from "../../script/DeployStablecoin.s.sol";
import { MyStablecoin} from "../../src/MyStableCoin.sol";
import { MyStablecoinManager, IMyStableCoinManager } from "../../src/MyStableCoinManager.sol";
import { NetworkConfigData } from "../../script/NetworkConfig.s.sol";
import { AggregatorV3Interface } from "@chainlink/interfaces/feeds/AggregatorV3Interface.sol";
import { ERC20Mock } from "../Mocks/ERC20Mock.sol";
import { IERC20Errors } from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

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

    uint256 public constant ETH_BALANCE = 10 ether;
    uint256 public constant WBTC_BALANCE = 5e8; //5 WBTC

    function setUp() public {
        deployer = new DeployStablecoinScript();

        (myStablecoin, manager, networkConfigData) = deployer.run();

        ethUSDPriceFeed = AggregatorV3Interface(networkConfigData.token1PriceFeed);
        ETH_ADDRESS = networkConfigData.token1;
        btcUSDPriceFeed = AggregatorV3Interface(networkConfigData.token2PriceFeed);
        wbtc = networkConfigData.token2;

        vm.deal(alice, ETH_BALANCE);
        ERC20Mock(wbtc).mint(alice, WBTC_BALANCE);
    }

    function test_constructor_initialized() public view {
       address priceFeed1 = manager.priceInfo(ETH_ADDRESS);
       address priceFeed2 = manager.priceInfo(wbtc);
       (, bool status1) = manager.tokenAllowed(ETH_ADDRESS);
       (, bool status2) = manager.tokenAllowed(wbtc);
       assertEq(status1, true);
       assertEq(status2, true);
       assertEq(address(manager.myStablecoin()),address(myStablecoin));
       assertEq(address(ethUSDPriceFeed),address(priceFeed1));
       assertEq(address(btcUSDPriceFeed),address(priceFeed2));
    }


    function test_fail_constructor_initialized_LengthMismatch() public {
        address[] memory tokens = new address[](2);
        address[] memory priceFeeds = new address[](1);
     
        tokens[0] = networkConfigData.token1;
        tokens[1] = networkConfigData.token2;
        priceFeeds[0] = networkConfigData.token2PriceFeed;

        vm.expectRevert(MyStablecoinManager.StablecoinManager_LengthMismatch.selector);
        new MyStablecoinManager(address(myStablecoin),tokens,priceFeeds);
    }

    function test_fail_initialize_constructor_is_zero_address() public {
        address[] memory tokens = new address[](2);
        address[] memory priceFeeds = new address[](2);
     
        tokens[0] = networkConfigData.token1;
        tokens[1] = networkConfigData.token2;
        priceFeeds[0] = networkConfigData.token2PriceFeed;
        priceFeeds[1] = networkConfigData.token2PriceFeed;

        vm.expectRevert(MyStablecoinManager.StablecoinManager_AddressZero.selector);
        new MyStablecoinManager(address(0),tokens,priceFeeds);
    }

    function test_getUSDValue() public view {
        uint256 ethAmount = 5e18;
        uint256 expectedUsdValue = 10000e18;
        uint256 actualUSDValue = manager.getUSDValue(ETH_ADDRESS, ethAmount);

        assertEq(expectedUsdValue,actualUSDValue);
    }

    function test_getTokenAmount_FromUSD() public view {
        uint256 usdAmount = 100e18;
        uint256 expectedTokenAmount = 0.05 ether;
        uint256 actualUSDAmount = manager.getTokenAmountFromUSD(ETH_ADDRESS, usdAmount);

        assertEq(actualUSDAmount,expectedTokenAmount);
    }

    function test_fail_depositZeroCollateral() public {
        vm.startPrank(alice);

        vm.expectRevert(MyStablecoinManager.StablecoinManager_ZeroAmount.selector);
        manager.depositCollateral(ETH_ADDRESS,0);

        vm.stopPrank();
    }

    function test_fail_depositInvalidCollateralToken() public {
        vm.startPrank(alice);
        uint256 collateralAmount = 10 ether;

        vm.expectRevert(MyStablecoinManager.StablecoinManager_TokenNotAllowed.selector);
        manager.depositCollateral(address(0x8525),collateralAmount);

        vm.stopPrank();
    }

    function test_fail_depositCollateralTokenNotApproved() public {
        vm.startPrank(alice);
        uint256 collateralAmount = 10 ether;

        vm.expectRevert(
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientAllowance.selector,
                address(manager),
                0,
                collateralAmount
            )
        );
        manager.depositCollateral(wbtc,collateralAmount);

        vm.stopPrank();
    }

    function test_deposit_collateral() public {
        uint256 collateralAmount = 10 ether;

        vm.startPrank(alice);

        uint256 totalMintedBefore = manager.stablecoinAmountMinted(alice);
        uint256 collateralBefore = manager.collateralDeposited(alice,ETH_ADDRESS);
        uint256 USDCollateralBefore = manager.getCollateralInUSD(alice);
        
        vm.expectEmit(true, false, false, true); 
        emit IMyStableCoinManager.CollateralDeposited(alice, ETH_ADDRESS ,collateralAmount);
        manager.depositCollateral{value: collateralAmount}(ETH_ADDRESS, 0);

        uint256 totalMintedAfter = manager.stablecoinAmountMinted(alice);
        uint256 collateralAfter = manager.collateralDeposited(alice,ETH_ADDRESS);
        uint256 USDCollateralAfter = manager.getCollateralInUSD(alice);

        assertEq(totalMintedBefore,totalMintedAfter);
        assertGt(collateralAfter,collateralBefore);
        assertGt(USDCollateralAfter,USDCollateralBefore);
        assertEq(collateralAfter,collateralAmount);
        assertEq(USDCollateralAfter,20000e18);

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

        assertEq(totalMintedAfter,amountToMint);
        assertEq(myStablecoin.balanceOf(alice),amountToMint);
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
            abi.encodeWithSelector(
                MyStablecoinManager.StablecoinManager_BreakHealthFactor.selector,
                770712909441233139
            )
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
        uint256 collateralBefore = manager.collateralDeposited(alice,ETH_ADDRESS) + manager.collateralDeposited(alice,wbtc);
        uint256 USDCollateralBefore = manager.getCollateralInUSD(alice);
        
        manager.depositCollateral(wbtc, WBTC_Collateral);
        manager.depositCollateralAndMint{value: collateralAmount}(ETH_ADDRESS, 0,amountToMint);

        uint256 totalMintedAfter = manager.stablecoinAmountMinted(alice);
        uint256 collateralAfter = manager.collateralDeposited(alice,ETH_ADDRESS) + manager.collateralDeposited(alice,wbtc);
        uint256 USDCollateralAfter = manager.getCollateralInUSD(alice);

        assertEq(totalMintedBefore,0);
        assertEq(totalMintedAfter,amountToMint);
        assertEq(myStablecoin.balanceOf(alice),totalMintedAfter);

        assertGt(collateralAfter,collateralBefore);
        assertGt(USDCollateralAfter,USDCollateralBefore);

        assertEq(collateralAfter, (collateralAmount + (WBTC_Collateral * 1e10)));
        assertEq(USDCollateralAfter,20500e18);

        vm.stopPrank();
    }

    function approveAmountCollateral(uint collateralAmount) private {
        vm.startPrank(alice);
        ERC20Mock(wbtc).approve(address(manager), collateralAmount);
        vm.stopPrank();
    }
}
