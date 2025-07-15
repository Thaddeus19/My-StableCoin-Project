//SPDX-License-Identifier: MIT
pragma solidity 0.8.27;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/* @title: MyStablecoin  
 * @author: ThaddeusCrypto
 * Collateral: ETH & BTC
 * Minting: Algoritmic
 * Stability: USD Peg
 */
contract MyStablecoin is ERC20 {

    constructor() ERC20("My MyStablecoin", "MST") {}
}
