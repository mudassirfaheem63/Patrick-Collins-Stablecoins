// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";

import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {
    DeployLiquidationDemo,
    LiquidationDemoWeth,
    LiquidationDemoPriceFeed
} from "../script/DeployLiquidationDemo.s.sol";
import {Liquidate} from "../script/Liquidate.s.sol";

/// @notice Proves the Sepolia liquidation demo flow locally:
/// deploy demo (mock feed $2,000, position HF 1.333)
/// -> crash mock price to $1,000 (HF 0.666)
/// -> run Liquidate.s.sol covering 1,200 DSC
/// -> debt 300 DSC, collateral 0.68 WETH, HF 1.133.
contract LiquidationDemoTest is Test {
    function testDemoCrashPriceThenLiquidate() public {
        (address deployer, uint256 deployerKey) = makeAddrAndKey("deployer");
        vm.setEnv("PRIVATE_KEY", vm.toString(deployerKey));

        // 1. Run the demo deploy script exactly as on Sepolia
        (
            LiquidationDemoWeth weth,
            LiquidationDemoPriceFeed priceFeed,
            DecentralizedStableCoin dsc,
            DSCEngine engine
        ) = new DeployLiquidationDemo().run();

        assertEq(engine.getCollateralBalanceOfUser(deployer, address(weth)), 2 ether);
        (uint256 debtBefore,) = engine.getAccountInformation(deployer);
        assertEq(debtBefore, 1500 ether);
        assertEq(dsc.balanceOf(deployer), 1500 ether);
        assertEq(engine.getHealthFactor(deployer), 1333333333333333333); // 1.333 at $2,000
        console2.log("Demo deployed: HF 1.333 at WETH $2,000");

        // 2. Crash the mock WETH price $2,000 -> $1,000
        priceFeed.updateAnswer(1000e8);
        assertEq(engine.getHealthFactor(deployer), 666666666666666666); // 0.666
        console2.log("Price crashed to $1,000: HF 0.666, liquidation possible");

        // 3. Run the liquidation script covering 1,200 DSC
        vm.setEnv("ENGINE_ADDRESS", vm.toString(address(engine)));
        vm.setEnv("COLLATERAL_TOKEN", vm.toString(address(weth)));
        vm.setEnv("USER_TO_LIQUIDATE", vm.toString(deployer));
        vm.setEnv("DEBT_TO_COVER", vm.toString(uint256(1200 ether)));

        new Liquidate().run();

        // 4. Debt 1,500 -> 300 DSC; seized 1.32 WETH (1.2 + 10% bonus);
        //    remaining collateral 0.68 WETH ($680); HF = 340/300 = 1.133
        (uint256 debtAfter,) = engine.getAccountInformation(deployer);
        assertEq(debtAfter, 300 ether);
        assertEq(engine.getCollateralBalanceOfUser(deployer, address(weth)), 0.68 ether);
        assertEq(engine.getHealthFactor(deployer), 1133333333333333333);
        assertEq(weth.balanceOf(deployer), 99.32 ether); // 100 - 2 deposited + 1.32 seized
        assertEq(dsc.balanceOf(deployer), 300 ether);
        console2.log("Liquidated: debt 300 DSC, collateral 0.68 WETH, HF 1.133");
    }
}
