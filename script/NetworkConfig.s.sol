//SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Script} from "forge-std/Script.sol";
import {MockV3Aggregator} from "../test/Mocks/MockV3Aggregator.sol";
import {ERC20Mock} from "../test/Mocks/ERC20Mock.sol";

struct NetworkConfigData {
    address token1;
    address token2;
    address token1PriceFeed;
    address token2PriceFeed;
}

contract NetworkConfig is Script {
    mapping(bytes32 network => NetworkConfigData) public networkconfig;

    uint8 public constant DECIMALS = 8;
    int256 public constant TOKEN1_INITIAL_PRICE = 2000e8;
    int256 public constant TOKEN2_INITIAL_PRICE = 5000e8;
    address constant ETHER_ADDRESS = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;
    constructor() {
        //0xe1f58df0b51f34f4835aba989f0aa2f2e66218cab53207bafd3dbf37270bd39a = sepolia
        /* networkconfig[0xe1f58df0b51f34f4835aba989f0aa2f2e66218cab53207bafd3dbf37270bd39a].token1 =
            0xdd13E55209Fd76AfE204dBda4007C227904f0a81; //WETH */
        networkconfig[0xe1f58df0b51f34f4835aba989f0aa2f2e66218cab53207bafd3dbf37270bd39a].token1 =
            ETHER_ADDRESS; //ETH
        networkconfig[0xe1f58df0b51f34f4835aba989f0aa2f2e66218cab53207bafd3dbf37270bd39a].token2 =
            0x29f2D40B0605204364af54EC677bD022dA425d03; //WBTC Aave
        networkconfig[0xe1f58df0b51f34f4835aba989f0aa2f2e66218cab53207bafd3dbf37270bd39a].token1PriceFeed =
            0x694AA1769357215DE4FAC081bf1f309aDC325306; //ETH/USD
        networkconfig[0xe1f58df0b51f34f4835aba989f0aa2f2e66218cab53207bafd3dbf37270bd39a].token2PriceFeed =
            0x1b44F3514812d835EB1BDB0acB33d3fA3351Ee43; //BTC/USD
    }

    function getNetworkConfig(bytes32 networkHash) public view returns (NetworkConfigData memory config) {
        config = networkconfig[networkHash];
    }

    function getMockNetworkConfig() public returns (NetworkConfigData memory config) {
        vm.startBroadcast();

        MockV3Aggregator token1PriceFeed = new MockV3Aggregator(DECIMALS, TOKEN1_INITIAL_PRICE, "ETH/USD");
        //ERC20Mock token1Mock = new ERC20Mock("WETH", "WETH", 20e18, 0);

        MockV3Aggregator token2PriceFeed = new MockV3Aggregator(DECIMALS, TOKEN2_INITIAL_PRICE, "WBTC/USD");
        ERC20Mock token2Mock = new ERC20Mock("WBTC", "WBTC", 5e8, DECIMALS);

        vm.stopBroadcast();
        config.token1PriceFeed = address(token1PriceFeed);
        config.token2PriceFeed = address(token2PriceFeed);
        config.token1 = ETHER_ADDRESS;
        config.token2 = address(token2Mock);
    }

    function getHash(string memory name) public pure returns (bytes32 nameHash) {
        nameHash = keccak256(abi.encodePacked(name));
    }
}
