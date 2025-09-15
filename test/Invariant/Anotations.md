# What are our invariant?
1. Total Supply of MST should be less than the total value of collateral.
2. No user with debt (totalMinted > 0) has healthFactor < 1e18, and user without debt (totalMinted == 0) has healthFactor = type(uint256).max.
3. The totalSupply of MyStableCoin must be equal to the total sum of `stablecoinAmountMinted[user]` for all users.
4. When a user pays their debt (MST burn), the `totalSupply` of the token must decrease in accordance with the amount that was burned, and the internal tracking (`stablecoinAmountMinted[user]`) must reflect that change.