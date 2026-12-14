// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// ======================================
// MOCK COLLATERAL TOKEN (test-only WETH / WBTC stand-in)
// ======================================

contract MockCollateralToken is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

// ======================================
// MOCK CHAINLINK PRICE FEED (test-only)
// Same interface the engine reads: decimals() + latestRoundData().
// updateAnswer() lets a test crash the price on purpose.
// ======================================

contract MockPriceFeed {
    uint8 private immutable i_decimals;
    int256 private s_answer;

    constructor(uint8 decimals_, int256 initialAnswer) {
        i_decimals = decimals_;
        s_answer = initialAnswer;
    }

    function decimals() external view returns (uint8) {
        return i_decimals;
    }

    function latestRoundData()
        external
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        return (1, s_answer, block.timestamp, block.timestamp, 1);
    }

    function updateAnswer(int256 newAnswer) external {
        s_answer = newAnswer;
    }
}
