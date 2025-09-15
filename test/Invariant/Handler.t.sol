///SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {Test, console} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {DeployStablecoinScript} from "../../script/DeployStablecoin.s.sol";
import {NetworkConfigData} from "../../script/NetworkConfig.s.sol";
import {MyStablecoinManager} from "../../src/MyStableCoinManager.sol";
import {MyStablecoin} from "../../src/MyStableCoin.sol";
import {ERC20Mock} from "../Mocks/ERC20Mock.sol";
import {FixedPointMathLib} from "@solady/utils/FixedPointMathLib.sol";

contract Handler is Test {
    MyStablecoinManager public manager;
    MyStablecoin public myStablecoin;
    ERC20Mock wbtc;
    address ETH_ADDRESS;

    address[] public userCollateralDeposited;
    mapping(address => bool) public hasDeposited;
    address[] public usersWithDebt;
    mapping(address => bool) public isUserWithDebt;

    uint256 MAX_DEPOSIT = type(uint96).max;

    constructor(MyStablecoinManager _manager, MyStablecoin _myStablecoin) {
        manager = _manager;
        myStablecoin = _myStablecoin;
        address[] memory collatarels = manager.getCollateralTokens();
        ETH_ADDRESS = collatarels[0];
        wbtc = ERC20Mock(collatarels[1]);
    }

    function depositCollateral(uint256 collateralAddress, uint256 collateralAmount) public {
       
        (ERC20Mock tokenCollateral, address ethCollateral) = getCollateralAddress(collateralAddress);

        collateralAmount = bound(collateralAmount, 1, MAX_DEPOSIT);

        vm.startPrank(msg.sender);
        if (address(tokenCollateral) == address(0)) {
            deal(msg.sender, collateralAmount);
            manager.depositCollateral{value: collateralAmount}(ethCollateral, 0);
        } else {
            ERC20Mock(wbtc).mint(msg.sender, collateralAmount);
            wbtc.approve(address(manager), collateralAmount);
            manager.depositCollateral(address(tokenCollateral), collateralAmount);
        }
        vm.stopPrank();
        if (!hasDeposited[msg.sender]) {
            hasDeposited[msg.sender] = true;
            userCollateralDeposited.push(msg.sender);
        }
    }

    function redeemCollateral(uint256 collateralAddress, uint256 calllerAddress, uint256 collateralAmount) public {
        
        (ERC20Mock tokenCollateral, address ethCollateral) = getCollateralAddress(collateralAddress);

        uint256 callersLength = userCollateralDeposited.length;
        if (callersLength == 0) {
            return;
        }

        address caller = userCollateralDeposited[calllerAddress % callersLength];

        vm.startPrank(caller);
        if (address(tokenCollateral) == address(0)) {
            uint256 maxEthCollateralToRedeem = manager.collateralDeposited(msg.sender, ethCollateral);

            if (maxEthCollateralToRedeem == 0) {
                vm.stopPrank();
                return;
            }

            collateralAmount = bound(collateralAmount, 1, maxEthCollateralToRedeem);

            manager.redeemCollateral(ethCollateral, collateralAmount);
        } else {
            uint256 maxTokenCollateralToRedeem = manager.collateralDeposited(msg.sender, address(tokenCollateral));

            if (maxTokenCollateralToRedeem == 0) {
                vm.stopPrank();
                return;
            }

            collateralAmount = bound(collateralAmount, 1, maxTokenCollateralToRedeem);

            manager.redeemCollateral(address(tokenCollateral), collateralAmount);
        }
        vm.stopPrank();
    }

    function mintMST(uint256 callerAddress, uint256 amountToMint) public {
       
        uint256 callersLength = userCollateralDeposited.length;
        if (callersLength == 0) {
            return;
        }

        address caller = userCollateralDeposited[callerAddress % callersLength];

        uint256 collateralAmountUSD = manager.getCollateralInUSD(caller);
        if (collateralAmountUSD == 0) return;

        uint256 maxMintAmount = maxMint(collateralAmountUSD);

        // ⚠️ Protect against edge case: bound with max < 1 token
        if (maxMintAmount < 1e18) return;

        amountToMint = bound(amountToMint, 1e18, maxMintAmount);

        if (amountToMint == 0) {
            return;
        }

        vm.prank(caller);
        manager.mintMST(amountToMint);

        if (manager.stablecoinAmountMinted(caller) > 0 && !isUserWithDebt[caller]) {
            isUserWithDebt[caller] = true;
            usersWithDebt.push(caller);
        }
    }

    function burnMST(uint256 callerAddress, uint256 amountToBurn) public {

        uint256 callersLength = usersWithDebt.length;
        if (callersLength == 0) {
            return;
        }

        for (uint256 i = 0; i < callersLength;) {
            address caller = usersWithDebt[(callerAddress + i) % callersLength];

            uint256 maxAmountToBurn = manager.stablecoinAmountMinted(caller);

            if (maxAmountToBurn > 0) {
                amountToBurn = bound(amountToBurn, 1e18, maxAmountToBurn);

                vm.startPrank(caller);
                myStablecoin.approve(address(manager),amountToBurn);
                manager.burnMST(amountToBurn);
                vm.stopPrank();
            }

            unchecked {
                ++i;
            }
        }
    }

    function managerStatus() external view {
        console.log("ETH total deposited", address(manager).balance);
        console.log("Wbtc total deposited", wbtc.balanceOf(address(manager)));
        console.log("Total supply of DSC", myStablecoin.totalSupply());
    }

    function getCollateralAddress(uint256 collateralAddress)
        private
        view
        returns (ERC20Mock tokenCollateral, address ethCollateral)
    {
        if (collateralAddress % 2 == 0) {
            return (ERC20Mock(address(0)), ETH_ADDRESS);
        } else {
            return (ERC20Mock(wbtc), address(0));
        }
    }

    function getUserCollateralDepositedLength() public view returns (uint256) {
        return userCollateralDeposited.length;
    }

    function maxMint(uint256 collateralAmountUSD) private pure returns (uint256 maxMintAmount) {
        uint256 ratio = FixedPointMathLib.divWad(100, 150);

        maxMintAmount = FixedPointMathLib.mulWad(collateralAmountUSD, ratio);
    }
}
