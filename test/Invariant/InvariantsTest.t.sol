///SPDX-License-Identifier: MIT 
pragma solidity 0.8.27;

import {Test, console} from "forge-std/Test.sol";
import { StdInvariant } from "forge-std/StdInvariant.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { DeployStablecoinScript } from "../../script/DeployStablecoin.s.sol";
import { NetworkConfigData } from "../../script/NetworkConfig.s.sol";
import { MyStablecoinManager } from "../../src/MyStableCoinManager.sol";
import { MyStablecoin } from "../../src/MyStableCoin.sol";

contract InvariantTest is StdInvariant, Test {

    /* DeployStablecoinScript deployer;
    MyStablecoinManager manager;
    MyStablecoin MyStableCoin;
    NetworkConfigData networkConfigData;
    address wbtc = networkConfigData.token2;

    function setUp() external {
        deployer = new DeployStablecoinScript();
        (MyStableCoin, manager, networkConfigData) = deployer.run();
        targetContract(address(manager));
    }

    function invariant_protocol_should_have_more_collateral_value_than_total_supply() public view {
        uint256 stablecoinTotalSupply = MyStableCoin.totalSupply();

        uint256 totalCollateralWBTC = IERC20(wbtc).balanceOf(address(manager));
        uint256 totalCollateralETH = address(manager).balance;

        uint256 totalCollateralWBTCInUSD = manager.getUSDValue(wbtc,totalCollateralWBTC);
        uint256 totalCollateralETHInUSD;

        assertGt((totalCollateralWBTC + totalCollateralETH),stablecoinTotalSupply);
    } */
}

