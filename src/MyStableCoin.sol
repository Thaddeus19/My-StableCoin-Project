//SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import {ERC20, ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/* @title: MyStablecoin
 * @author: ThaddeusCrypto
 * Collateral: ETH & BTC
 * Minting: Algoritmic
 * Stability: USD Peg
 */
contract MyStablecoin is ERC20Burnable, Ownable {
    
    error zeroAmount();
    error burnAmountExceedsBalance();
    error addressZero();

    constructor() ERC20("My MyStablecoin", "MST") Ownable(msg.sender) {}

    function mint(address _to,uint256 _amount) external onlyOwner returns (bool) {
        if (_to == address(0)) {
            revert addressZero();
        }

        if (_amount == 0) {
            revert zeroAmount();
        }

        _mint(_to,_amount);

        return true;
    }

    function burn(uint256 _amount) public override onlyOwner {
        if (_amount == 0) {
            revert zeroAmount();
        }

        uint256 balance = balanceOf(msg.sender);
        if (balance < _amount) {
            revert burnAmountExceedsBalance();
        }

        super.burn(_amount);
    }
}
