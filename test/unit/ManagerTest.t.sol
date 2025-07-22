// SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Test, console} from "forge-std/Test.sol";
import {DeployStablecoinScript} from "../../script/DeployStablecoin.s.sol";
import {MyStablecoin} from "../../src/MyStableCoin.sol";
import {MyStablecoinManager} from "../../src/MyStableCoinManager.sol";
import {NetworkConfigData} from "../../script/NetworkConfig.s.sol";
import { AggregatorV3Interface } from "@chainlink/interfaces/feeds/AggregatorV3Interface.sol";
import { ERC20Mock } from "../Mocks/ERC20Mock.sol";

contract ManagerTest is Test {
    
    MyStablecoin public myStablecoin;
    MyStablecoinManager public manager;
    DeployStablecoinScript private deployer;
    NetworkConfigData private networkConfigData;
    AggregatorV3Interface ethUSDPriceFeed;
    address weth;
    AggregatorV3Interface btcUSDPriceFeed;
    address wbtc;

    address alice = makeAddr("alice");

    uint256 public constant WETH_BALANCE = 10 ether;
    uint256 public constant WBTC_BALANCE = 5e8; //5 WBTC

    function setUp() public {
        deployer = new DeployStablecoinScript();

        (myStablecoin, manager, networkConfigData) = deployer.run();

        ethUSDPriceFeed = AggregatorV3Interface(networkConfigData.token1PriceFeed);
        weth = networkConfigData.token1;
        btcUSDPriceFeed = AggregatorV3Interface(networkConfigData.token2PriceFeed);
        wbtc = networkConfigData.token2;

        ERC20Mock(weth).mint(alice, WETH_BALANCE);
        ERC20Mock(wbtc).mint(alice, WBTC_BALANCE);
    }

    function test_getUSDValue() public view {
        uint256 ethAmount = 5e18;
        uint256 expectedUsdValue = 10000e18;
        uint256 actualUSDValue = manager.getUSDValue(weth, ethAmount);

        assertEq(expectedUsdValue,actualUSDValue);
    }

    function test_fail_depositZeroCollateral() public {
        vm.startPrank(alice);
       /*  uint256 collateralAmount = 10 ether;
        ERC20Mock(weth).approve(address(manager), collateralAmount); */

        vm.expectRevert(MyStablecoinManager.StablecoinManager_DepositZeroAmount.selector);
        manager.depositCollateral(weth,0);

        vm.stopPrank();
    }
}
