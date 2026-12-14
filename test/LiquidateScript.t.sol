// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";

import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {Liquidate} from "../script/Liquidate.s.sol";
import {MockCollateralToken, MockPriceFeed} from "./mocks/Mocks.sol";

/// @notice Proves the runnable liquidation process (script/Liquidate.s.sol)
/// works end to end: unhealthy position -> script checks HF -> approves
/// DSC -> liquidates -> liquidator receives collateral + 10% bonus.
contract LiquidateScriptTest is Test {
    DSCEngine private engine;
    DecentralizedStableCoin private dsc;
    MockCollateralToken private weth;
    MockPriceFeed private ethUsdPriceFeed;

    address private USER = makeAddr("user");

    function testLiquidateScriptRunsTheWholeProcess() public {
        (address liquidator, uint256 liquidatorKey) = makeAddrAndKey("liquidator");

        weth = new MockCollateralToken("Wrapped Ether", "WETH");
        ethUsdPriceFeed = new MockPriceFeed(8, 2000e8); // ETH $2,000
        dsc = new DecentralizedStableCoin();

        address[] memory tokens = new address[](1);
        tokens[0] = address(weth);
        address[] memory feeds = new address[](1);
        feeds[0] = address(ethUsdPriceFeed);
        engine = new DSCEngine(tokens, feeds, address(dsc));
        dsc.transferOwnership(address(engine));

        // Borrower: 2 WETH ($4,000), 1,500 DSC debt, HF 1.333
        weth.mint(USER, 100 ether);
        vm.startPrank(USER);
        weth.approve(address(engine), 2 ether);
        engine.depositCollateralAndMintDsc(address(weth), 2 ether, 1500 ether);
        vm.stopPrank();

        // Liquidator: 1 WETH ($2,000), 500 DSC minted to repay with
        weth.mint(liquidator, 100 ether);
        vm.startPrank(liquidator);
        weth.approve(address(engine), 1 ether);
        engine.depositCollateralAndMintDsc(address(weth), 1 ether, 500 ether);
        vm.stopPrank();

        // ETH crashes to $1,000 -> borrower HF 0.666, liquidation possible
        ethUsdPriceFeed.updateAnswer(1000e8);
        assertLt(engine.getHealthFactor(USER), 1e18);

        // Run the actual script, exactly as on Sepolia (via .env values)
        vm.setEnv("PRIVATE_KEY", vm.toString(liquidatorKey));
        vm.setEnv("ENGINE_ADDRESS", vm.toString(address(engine)));
        vm.setEnv("COLLATERAL_TOKEN", vm.toString(address(weth)));
        vm.setEnv("USER_TO_LIQUIDATE", vm.toString(USER));
        vm.setEnv("DEBT_TO_COVER", vm.toString(uint256(500 ether)));

        uint256 liquidatorWethBefore = weth.balanceOf(liquidator);
        new Liquidate().run();

        // Borrower debt 1,500 -> 1,000 DSC; liquidator got 0.55 WETH
        (uint256 debtAfter,) = engine.getAccountInformation(USER);
        assertEq(debtAfter, 1000 ether);
        assertEq(weth.balanceOf(liquidator), liquidatorWethBefore + 0.55 ether);
        console2.log("Liquidate script: borrower debt now 1,000 DSC, liquidator received 0.55 WETH");
    }
}
