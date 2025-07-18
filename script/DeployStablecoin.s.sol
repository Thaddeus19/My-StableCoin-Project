// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {MyStablecoin} from "../src/MyStableCoin.sol";
import {MyStablecoinManager} from "../src/MyStableCoinManager.sol";
import {NetworkConfig} from "./NetworkConfig.s.sol";

contract DeployStablecoinScript is Script {

    address[] public tokens;
    address[] public priceFeeds;

    uint256 deployerKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80; //Anvil Account

    function setUp() public {}

    function run() public returns (MyStablecoin myStableCoin, MyStablecoinManager manager) {
        NetworkConfig config = new NetworkConfig();

        NetworkConfig.NetworkConfigData memory networkConfigData = config.getMockNetworkConfig();

        tokens = [networkConfigData.token1,networkConfigData.token2];
        priceFeeds = [networkConfigData.token1PriceFeed, networkConfigData.token2PriceFeed];

        vm.startBroadcast(deployerKey);

        myStableCoin = new MyStablecoin();

        manager = new MyStablecoinManager(address(myStableCoin), tokens, priceFeeds);

        myStableCoin.transferOwnership(address(manager));

        vm.stopBroadcast();

        return(myStableCoin, manager);
    }
}
