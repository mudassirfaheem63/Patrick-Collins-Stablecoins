// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";

import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {MockCollateralToken, MockPriceFeed} from "./mocks/Mocks.sol";

/// @notice Project 8: collateral-backed stablecoin (Patrick Collins style).
/// Deposit collateral -> engine values it with a Chainlink price feed ->
/// mint DSC (1 DSC targets $1) -> a price drop lowers the health factor ->
/// below 1.0 the position can be liquidated.
contract DSCEngineTest is Test {
    DSCEngine private engine;
    DecentralizedStableCoin private dsc;

    MockCollateralToken private weth;
    MockCollateralToken private wbtc;
    MockPriceFeed private ethUsdPriceFeed;
    MockPriceFeed private btcUsdPriceFeed;

    address private USER = makeAddr("user");
    address private LIQUIDATOR = makeAddr("liquidator");

    uint256 private constant STARTING_ERC20_BALANCE = 100 ether;
    int256 private constant ETH_PRICE = 2000e8; // $2,000, 8 feed decimals
    int256 private constant BTC_PRICE = 30000e8; // $30,000

    function setUp() public {
        weth = new MockCollateralToken("Wrapped Ether", "WETH");
        wbtc = new MockCollateralToken("Wrapped Bitcoin", "WBTC");

        ethUsdPriceFeed = new MockPriceFeed(8, ETH_PRICE);
        btcUsdPriceFeed = new MockPriceFeed(8, BTC_PRICE);

        dsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](2);
        tokenAddresses[0] = address(weth);
        tokenAddresses[1] = address(wbtc);

        address[] memory priceFeedAddresses = new address[](2);
        priceFeedAddresses[0] = address(ethUsdPriceFeed);
        priceFeedAddresses[1] = address(btcUsdPriceFeed);

        engine = new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));

        // Only the engine may mint/burn DSC
        dsc.transferOwnership(address(engine));

        weth.mint(USER, STARTING_ERC20_BALANCE);
        wbtc.mint(USER, STARTING_ERC20_BALANCE);
        weth.mint(LIQUIDATOR, STARTING_ERC20_BALANCE);
    }

    // ======================================
    // PRICE FEED VALUATION
    // ======================================

    function testCollateralIsValuedByPriceFeed() public view {
        // 1 WETH at $2,000 = $2,000 of collateral value
        assertEq(engine.getUsdValue(address(weth), 1 ether), 2000e18);
        // 1 WBTC at $30,000 = $30,000
        assertEq(engine.getUsdValue(address(wbtc), 1 ether), 30000e18);
        // And back: $2,000 buys exactly 1 WETH at this price
        assertEq(engine.getTokenAmountFromUsd(address(weth), 2000e18), 1 ether);
    }

    // ======================================
    // DEPOSIT + MINT
    // ======================================

    function testDepositCollateralAndMintDsc() public {
        vm.startPrank(USER);
        weth.approve(address(engine), 10 ether);
        engine.depositCollateralAndMintDsc(address(weth), 10 ether, 5000 ether);
        vm.stopPrank();

        // 10 WETH * $2,000 = $20,000 collateral backing 5,000 DSC of debt
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = engine.getAccountInformation(USER);
        assertEq(totalDscMinted, 5000 ether);
        assertEq(collateralValueInUsd, 20000e18);
        assertEq(dsc.balanceOf(USER), 5000 ether);

        // Health factor = (collateral * 50% threshold) / debt
        //               = ($20,000 * 0.5) / $5,000 = 2.0  -> safe
        assertEq(engine.getHealthFactor(USER), 2e18);
        console2.log("Deposited 10 WETH ($20,000), minted 5,000 DSC, health factor 2.0");
    }

    function testRevertIfMintBreaksHealthFactor() public {
        // 1 WETH = $2,000 collateral. Minting 2,000 DSC would give
        // HF = ($2,000 * 0.5) / $2,000 = 0.5 < 1.0, so it must revert.
        vm.startPrank(USER);
        weth.approve(address(engine), 1 ether);
        engine.depositCollateral(address(weth), 1 ether);

        vm.expectRevert(
            abi.encodeWithSelector(DSCEngine.DSCEngine__BreaksHealthFactor.selector, 0.5e18)
        );
        engine.mintDsc(2000 ether);
        vm.stopPrank();
    }

    function testRevertIfDepositAmountIsZero() public {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.depositCollateral(address(weth), 0);
        vm.stopPrank();
    }

    function testRevertIfTokenIsNotAllowed() public {
        MockCollateralToken unsupported = new MockCollateralToken("Unsupported", "BAD");
        vm.startPrank(USER);
        vm.expectRevert(
            abi.encodeWithSelector(DSCEngine.DSCEngine__TokenNotAllowed.selector, address(unsupported))
        );
        engine.depositCollateral(address(unsupported), 1 ether);
        vm.stopPrank();
    }

    // ======================================
    // THE MAIN SCENARIO: PRICE DROP -> HEALTH FACTOR -> LIQUIDATION
    // ======================================

    function testPriceDropLowersHealthFactorAndEnablesLiquidation() public {
        // 1. Borrower deposits 2 WETH ($4,000) and mints 1,500 DSC.
        //    HF = ($4,000 * 0.5) / $1,500 = 1.333... -> safe, cannot liquidate.
        vm.startPrank(USER);
        weth.approve(address(engine), 2 ether);
        engine.depositCollateralAndMintDsc(address(weth), 2 ether, 1500 ether);
        vm.stopPrank();

        uint256 hfBefore = engine.getHealthFactor(USER);
        assertEq(hfBefore, 1333333333333333333); // 1.333...
        console2.log("ETH $2,000: borrower HF =", hfBefore);

        // 2. Liquidator opens their own position so they hold DSC to repay with:
        //    1 WETH ($2,000) deposited, 500 DSC minted.
        vm.startPrank(LIQUIDATOR);
        weth.approve(address(engine), 1 ether);
        engine.depositCollateralAndMintDsc(address(weth), 1 ether, 500 ether);
        dsc.approve(address(engine), 500 ether);

        // 3. Liquidation is NOT possible while HF >= 1.0
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorOk.selector);
        engine.liquidate(address(weth), USER, 500 ether);
        vm.stopPrank();
        console2.log("Liquidation before the price drop reverts: health factor is OK");

        // 4. ETH price crashes $2,000 -> $1,000.
        //    Borrower collateral is now worth $2,000.
        //    HF = ($2,000 * 0.5) / $1,500 = 0.666... < 1.0 -> liquidatable.
        ethUsdPriceFeed.updateAnswer(1000e8);

        uint256 hfAfterDrop = engine.getHealthFactor(USER);
        assertEq(hfAfterDrop, 666666666666666666); // 0.666...
        assertLt(hfAfterDrop, engine.getMinHealthFactor());
        console2.log("ETH $1,000: borrower HF =", hfAfterDrop, "-> liquidation possible");

        // 5. Liquidator repays 500 DSC of the borrower's debt and receives
        //    $500 worth of WETH (0.5) + 10% bonus (0.05) = 0.55 WETH.
        uint256 liquidatorWethBefore = weth.balanceOf(LIQUIDATOR);
        vm.prank(LIQUIDATOR);
        engine.liquidate(address(weth), USER, 500 ether);

        assertEq(weth.balanceOf(LIQUIDATOR), liquidatorWethBefore + 0.55 ether);

        // 6. Borrower now owes 1,000 DSC against 1.45 WETH ($1,450):
        //    HF = ($1,450 * 0.5) / $1,000 = 0.725 -> improved, still below 1.
        (uint256 remainingDebt,) = engine.getAccountInformation(USER);
        assertEq(remainingDebt, 1000 ether);
        assertEq(engine.getCollateralBalanceOfUser(USER, address(weth)), 1.45 ether);
        assertEq(engine.getHealthFactor(USER), 0.725e18);
        console2.log("After liquidation: debt 1,000 DSC, collateral 1.45 WETH, HF 0.725");
    }

    // ======================================
    // BURN + REDEEM (closing a position)
    // ======================================

    function testBurnDscAndRedeemCollateral() public {
        vm.startPrank(USER);
        weth.approve(address(engine), 10 ether);
        engine.depositCollateralAndMintDsc(address(weth), 10 ether, 1000 ether);

        dsc.approve(address(engine), 1000 ether);
        engine.redeemCollateralForDsc(address(weth), 10 ether, 1000 ether);
        vm.stopPrank();

        (uint256 totalDscMinted, uint256 collateralValueInUsd) = engine.getAccountInformation(USER);
        assertEq(totalDscMinted, 0);
        assertEq(collateralValueInUsd, 0);
        assertEq(weth.balanceOf(USER), STARTING_ERC20_BALANCE);
        assertEq(dsc.balanceOf(USER), 0);
    }
}
