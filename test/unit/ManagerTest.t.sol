// SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Test, console} from "forge-std/Test.sol";
import {DeployStablecoinScript} from "../../script/DeployStablecoin.s.sol";
import {MyStablecoin} from "../../src/MyStableCoin.sol";
import {MyStablecoinManager} from "../../src/MyStableCoinManager.sol";
import {NetworkConfigData} from "../../script/NetworkConfig.s.sol";
import { AggregatorV3Interface } from "@chainlink/interfaces/feeds/AggregatorV3Interface.sol";

contract ManagerTest is Test {
    
    MyStablecoin public myStablecoin;
    MyStablecoinManager public manager;
    DeployStablecoinScript private deployer;
    NetworkConfigData private networkConfigData;
    AggregatorV3Interface ethUSDPriceFeed;
    address weth;
    AggregatorV3Interface btcUSDPriceFeed;
    address wbtc;

    function setUp() public {
        deployer = new DeployStablecoinScript();

        (myStablecoin, manager, networkConfigData) = deployer.run();

        ethUSDPriceFeed = AggregatorV3Interface(networkConfigData.token1PriceFeed);
        weth = networkConfigData.token1;
        btcUSDPriceFeed = AggregatorV3Interface(networkConfigData.token2PriceFeed);
        wbtc = networkConfigData.token2;
    }

    function test_getUSDValue() public {}
}
