// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";

// ======================================
// MOCK WETH (testnet only)
// ======================================

contract LiquidationDemoWeth is ERC20 {
    constructor() ERC20("Wrapped Ether", "WETH") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

// ======================================
// MOCK PRICE FEED — the whole point of this demo.
// The real Chainlink feed price cannot be changed by you.
// This feed's price CAN: call updateAnswer() to crash WETH
// from $2,000 to $1,000 and make the position liquidatable.
// ======================================

contract LiquidationDemoPriceFeed {
    uint8 public constant decimals = 8;
    int256 private s_answer;

    constructor(int256 initialAnswer) {
        s_answer = initialAnswer;
    }

    function latestRoundData()
        external
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        return (1, s_answer, block.timestamp, block.timestamp, 1);
    }

    /// @notice Change the WETH price. Example crash to $1,000: updateAnswer(1000e8)
    function updateAnswer(int256 newAnswer) external {
        s_answer = newAnswer;
    }
}

// ======================================
// LIQUIDATION DEMO SETUP (Sepolia)
// Classic Patrick Collins engine: no proxy, no upgrade, no mint fee.
// 1. Mock WETH + mock price feed at $2,000
// 2. DSC + DSCEngine
// 3. Open borrower position: deposit 2 WETH, mint 1,500 DSC (HF 1.333)
// After this script: crash the price, then run Liquidate.s.sol.
// ======================================

contract DeployLiquidationDemo is Script {
    int256 private constant STARTING_ETH_PRICE = 2000e8; // $2,000

    function run()
        external
        returns (
            LiquidationDemoWeth weth,
            LiquidationDemoPriceFeed priceFeed,
            DecentralizedStableCoin dsc,
            DSCEngine engine
        )
    {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        // 1. Mock WETH + mock price feed ($2,000)
        weth = new LiquidationDemoWeth();
        priceFeed = new LiquidationDemoPriceFeed(STARTING_ETH_PRICE);
        weth.mint(deployer, 100 ether);

        // 2. DSC + classic engine (only the engine may mint/burn DSC)
        dsc = new DecentralizedStableCoin();

        address[] memory tokens = new address[](1);
        tokens[0] = address(weth);
        address[] memory feeds = new address[](1);
        feeds[0] = address(priceFeed);

        engine = new DSCEngine(tokens, feeds, address(dsc));
        dsc.transferOwnership(address(engine));

        // 3. Open borrower position: 2 WETH ($4,000 collateral),
        //    1,500 DSC debt, HF = (4000 * 50%) / 1500 = 1.333
        weth.approve(address(engine), 2 ether);
        engine.depositCollateralAndMintDsc(address(weth), 2 ether, 1500 ether);

        vm.stopBroadcast();

        console2.log("=== Liquidation demo deployed (Project 8) ===");
        console2.log("Mock WETH:", address(weth));
        console2.log("Mock Price Feed:", address(priceFeed));
        console2.log("DSC:", address(dsc));
        console2.log("DSCEngine:", address(engine));
        console2.log("Position: 2 WETH collateral, 1500 DSC debt, WETH price $2000, HF 1.333");
        console2.log("");
        console2.log("STEP 1 - crash WETH price $2000 -> $1000 (HF 1.333 -> 0.666):");
        console2.log("  cast send <PRICE_FEED> \"updateAnswer(int256)\" 100000000000 --rpc-url sepolia --private-key $PRIVATE_KEY");
        console2.log("");
        console2.log("STEP 2 - put these in .env, then run script/Liquidate.s.sol:");
        console2.log("  ENGINE_ADDRESS=", address(engine));
        console2.log("  COLLATERAL_TOKEN=", address(weth));
        console2.log("  USER_TO_LIQUIDATE=", deployer);
        console2.log("  DEBT_TO_COVER=1200000000000000000000  (1200 DSC)");
        console2.log("");
        console2.log("Why 1200 DSC? You are liquidating your own position, and the");
        console2.log("engine checks the liquidator's HF at the end. Covering 1200 of");
        console2.log("1500 DSC leaves 300 DSC debt against 0.68 WETH ($680), HF 1.133,");
        console2.log("so the check passes. Covering only 500 would leave HF 0.725 and revert.");

        return (weth, priceFeed, dsc, engine);
    }
}
