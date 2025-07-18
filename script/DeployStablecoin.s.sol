// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {MyStablecoin} from "../src/MyStableCoin.sol";
import {MyStablecoinManager} from "../src/MyStableCoinManager.sol";
import { NetworkConfig, NetworkConfigData } from "./NetworkConfig.s.sol";

contract DeployStablecoinScript is Script {

    address[] public tokens;
    address[] public priceFeeds;

    uint256 public deployerKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80; //Anvil Account

    function setUp() public {}

    function run() public returns (MyStablecoin myStablecoin, MyStablecoinManager manager, NetworkConfigData memory networkConfigData ) {
        NetworkConfig config = new NetworkConfig();

        networkConfigData = config.getMockNetworkConfig();

        tokens = [networkConfigData.token1,networkConfigData.token2];
        priceFeeds = [networkConfigData.token1PriceFeed, networkConfigData.token2PriceFeed];

        vm.startBroadcast(deployerKey);

        myStablecoin = new MyStablecoin();

        manager = new MyStablecoinManager(address(myStablecoin), tokens, priceFeeds);

        myStablecoin.transferOwnership(address(manager));

        vm.stopBroadcast();

        return(myStablecoin, manager, networkConfigData);
    }
}
