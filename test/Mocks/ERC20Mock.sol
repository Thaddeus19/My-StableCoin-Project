// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract ERC20Mock is ERC20 {

    uint8 private decimal;
    constructor(string memory _name, string memory _symbol, uint amount, uint8 _decimals) ERC20(_name, _symbol) {
        if(_decimals != 0){
            decimal = _decimals;
        }else {
            decimal = 18;
        }
        _mint(msg.sender, amount);
    }

    function mint(address account, uint256 amount) external {
        _mint(account, amount);
    }

    function burn(address account, uint256 amount) external {
        _burn(account, amount);
    }

    function decimals() public view override returns (uint8){
        return decimal;
    }
}
