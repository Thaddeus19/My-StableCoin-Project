///SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Test, console} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {DeployStablecoinScript} from "../../script/DeployStablecoin.s.sol";
import {NetworkConfigData} from "../../script/NetworkConfig.s.sol";
import {MyStablecoinManager} from "../../src/MyStableCoinManager.sol";
import {MyStablecoin} from "../../src/MyStableCoin.sol";
import {ERC20Mock} from "../Mocks/ERC20Mock.sol";
import {Handler} from "./Handler.t.sol";

contract InvariantsTest is StdInvariant, Test {
    DeployStablecoinScript deployer;
    MyStablecoinManager manager;
    MyStablecoin MyStableCoin;
    NetworkConfigData networkConfigData;
    ERC20Mock wbtc = ERC20Mock(networkConfigData.token2);
    address ETH_ADDRESS = networkConfigData.token1;
    Handler handler;

    function setUp() external {
        deployer = new DeployStablecoinScript();
        (MyStableCoin, manager, networkConfigData) = deployer.run();
        ETH_ADDRESS = networkConfigData.token1;
        wbtc = ERC20Mock(networkConfigData.token2);

        handler = new Handler(manager, MyStableCoin);
        targetContract(address(handler));

        bytes4[] memory selectors = new bytes4[](4);

        selectors[0] = handler.depositCollateral.selector;
        selectors[1] = handler.redeemCollateral.selector;
        selectors[2] = handler.mintMST.selector;
        selectors[3] = handler.burnMST.selector;

        FuzzSelector memory handlerTargetedSelector = FuzzSelector({addr: address(handler), selectors: selectors});

        targetSelector(handlerTargetedSelector);
    }

    function invariant_protocol_should_have_more_collateral_value_than_total_supply() public view {
        uint256 stablecoinTotalSupply = MyStableCoin.totalSupply();

        uint256 totalCollateralWBTC = (wbtc.balanceOf(address(manager)) * 1e10); //Decimal adjust because wbtc has 8 decimals.

        uint256 totalCollateralETH = address(manager).balance;

        uint256 totalCollateralWBTCInUSD = manager.getUSDValue(address(wbtc), totalCollateralWBTC);
        uint256 totalCollateralETHInUSD = manager.getUSDValue(ETH_ADDRESS, totalCollateralETH);

        console.log("wethValue: %s", totalCollateralETHInUSD);
        console.log("wbtcValue: %s", totalCollateralWBTCInUSD);
        console.log("stablecoinTotalSupply: %s", stablecoinTotalSupply);

        assertGe((totalCollateralWBTCInUSD + totalCollateralETHInUSD), stablecoinTotalSupply);
    }

    ///@notice Designing a user-specific invariant focused on the healthFactor is a very powerful way to detect individual imbalances,
    ///@notice even when the overall system appears healthy.
    ///@notice For each user who has minted MST (they have debt), their healthFactor must be greater than or equal to 1e18.
    function invariant_all_users_have_valid_health_factor() public view {
        uint256 usersLength = handler.getUserCollateralDepositedLength();

        for (uint256 i = 0; i < usersLength;) {
            address user = handler.userCollateralDeposited(i);

            uint256 totalMinted = manager.stablecoinAmountMinted(user);

            uint256 healthFactor = manager.getHealthFactor(user);

            if (totalMinted == 0) {
                assertEq(healthFactor, type(uint256).max);
                console.log("User", user, "has max healthFactor:", healthFactor);
                unchecked {
                    ++i;
                }
                continue;
            }

            assertGe(healthFactor, 1e18);

            if (healthFactor < 1e18) {
                console.log("User", user, "has low healthFactor:", healthFactor);
                assertGe(healthFactor, 1e18); 
            }

            unchecked {
                ++i;
            }
        }
    }

    function invariant_total_minted_and_burn_equals_token_supply() public view {
        uint256 usersLength = handler.getUserCollateralDepositedLength();
        uint256 totalTrackedMinted;

        for (uint256 i = 0; i < usersLength;) {
            address user = handler.userCollateralDeposited(i);
            totalTrackedMinted += manager.stablecoinAmountMinted(user);

            unchecked {
                ++i;
            }
        }

        uint256 actualTokenSupply = MyStableCoin.totalSupply();

        if (totalTrackedMinted != actualTokenSupply) {
            console.log("Tracked:", totalTrackedMinted);
            console.log("Actual :", actualTokenSupply);
            assertEq(totalTrackedMinted, actualTokenSupply);
        } else {
            assertEq(totalTrackedMinted, actualTokenSupply, "Mismatch: minted vs token supply");
        }
    }

    function invariant_managerStatus() public view {
        handler.managerStatus();
    }

    receive() external payable {}
    fallback() external payable {}
}
