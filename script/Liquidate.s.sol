// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";

/// @notice The liquidation process, runnable against a deployed engine.
///
/// When is liquidation possible?
///   A borrower's health factor HF = (collateralValueUSD * 50%) / debt.
///   If the collateral price drops and HF falls below 1.0, ANYONE can
///   liquidate: repay part of the borrower's DSC debt and receive the
///   equivalent collateral + a 10% bonus.
///
/// Before running, the liquidator (PRIVATE_KEY account) must already hold
/// at least DEBT_TO_COVER DSC — e.g. by depositing their own collateral
/// and minting DSC first. This script checks that and stops with a clear
/// message instead of failing halfway.
///
/// Required .env values:
///   PRIVATE_KEY        liquidator's key (never share it)
///   ENGINE_ADDRESS     deployed DSCEngine
///   COLLATERAL_TOKEN   collateral to seize (e.g. the WETH address)
///   USER_TO_LIQUIDATE  borrower whose health factor is below 1.0
///   DEBT_TO_COVER      DSC amount to repay, in wei (500 DSC = 500000000000000000000)
///
/// Run:
///   set -a; source .env; set +a
///   forge script script/Liquidate.s.sol:Liquidate --rpc-url sepolia --broadcast --gas-estimate-multiplier 300
contract Liquidate is Script {
    function run() external {
        uint256 liquidatorPrivateKey = vm.envUint("PRIVATE_KEY");
        address liquidator = vm.addr(liquidatorPrivateKey);
        DSCEngine engine = DSCEngine(vm.envAddress("ENGINE_ADDRESS"));
        address collateralToken = vm.envAddress("COLLATERAL_TOKEN");
        address userToLiquidate = vm.envAddress("USER_TO_LIQUIDATE");
        uint256 debtToCover = vm.envUint("DEBT_TO_COVER");

        DecentralizedStableCoin dsc = DecentralizedStableCoin(engine.getDsc());

        // 1. Check the position first — liquidation only works below HF 1.0
        uint256 healthFactorBefore = engine.getHealthFactor(userToLiquidate);
        (uint256 debtBefore, uint256 collateralValueBefore) =
            engine.getAccountInformation(userToLiquidate);
        console2.log("Borrower debt (DSC wei):", debtBefore);
        console2.log("Borrower collateral value (USD wei):", collateralValueBefore);
        console2.log("Borrower health factor (1e18 = 1.0):", healthFactorBefore);
        require(
            healthFactorBefore < engine.getMinHealthFactor(),
            "Health factor is OK (>= 1.0): this position cannot be liquidated yet"
        );
        require(debtToCover > 0 && debtToCover <= debtBefore, "DEBT_TO_COVER must be > 0 and <= borrower debt");

        // 2. The liquidator pays the borrower's debt in DSC, so they need DSC
        require(
            dsc.balanceOf(liquidator) >= debtToCover,
            "Liquidator does not hold enough DSC: mint DSC against your own collateral first"
        );

        uint256 liquidatorCollateralBefore = IERC20(collateralToken).balanceOf(liquidator);

        // 3. Approve the engine to burn your DSC, then liquidate.
        //    You receive debtToCover worth of collateral + 10% bonus.
        vm.startBroadcast(liquidatorPrivateKey);
        dsc.approve(address(engine), debtToCover);
        engine.liquidate(collateralToken, userToLiquidate, debtToCover);
        vm.stopBroadcast();

        // 4. Show the result
        (uint256 debtAfter,) = engine.getAccountInformation(userToLiquidate);
        console2.log("Liquidated. Borrower debt now (DSC wei):", debtAfter);
        console2.log("Borrower health factor now:", engine.getHealthFactor(userToLiquidate));
        console2.log(
            "Collateral received by liquidator (incl. 10% bonus):",
            IERC20(collateralToken).balanceOf(liquidator) - liquidatorCollateralBefore
        );
    }
}
