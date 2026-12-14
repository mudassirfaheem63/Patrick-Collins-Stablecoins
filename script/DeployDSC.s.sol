// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";

// ======================================
// MOCK COLLATERAL TOKEN (testnet only)
// ======================================

contract DeployMockToken is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

// ======================================
// DEPLOY: classic Patrick Collins DSC
// No proxy, no upgrade, no mint fee.
// ======================================

contract DeployDSC is Script {
    // Chainlink Sepolia price feeds
    address private constant ETH_USD_FEED = 0x694AA1769357215DE4FAC081bf1f309aDC325306;
    address private constant BTC_USD_FEED = 0x1b44F3514812d835EB1BDB0acB33d3fA3351Ee43;

    uint256 private constant STARTING_WETH = 100 ether;
    uint256 private constant STARTING_WBTC = 10 ether;

    function run()
        external
        returns (
            DeployMockToken weth,
            DeployMockToken wbtc,
            DecentralizedStableCoin dsc,
            DSCEngine engine
        )
    {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        // 1. Mock collateral tokens (testnet stand-ins for WETH / WBTC)
        weth = new DeployMockToken("Wrapped Ether", "WETH");
        wbtc = new DeployMockToken("Wrapped Bitcoin", "WBTC");

        // 2. Give the deployer test collateral to play with
        weth.mint(deployer, STARTING_WETH);
        wbtc.mint(deployer, STARTING_WBTC);

        // 3. Collateral tokens and their Chainlink USD price feeds
        address[] memory tokenAddresses = new address[](2);
        tokenAddresses[0] = address(weth);
        tokenAddresses[1] = address(wbtc);

        address[] memory priceFeedAddresses = new address[](2);
        priceFeedAddresses[0] = ETH_USD_FEED;
        priceFeedAddresses[1] = BTC_USD_FEED;

        // 4. The stablecoin itself (1 DSC targets $1)
        dsc = new DecentralizedStableCoin();

        // 5. The engine: deposit collateral, value it via the feeds, mint DSC
        engine = new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));

        // 6. Only the engine may mint/burn DSC
        dsc.transferOwnership(address(engine));

        vm.stopBroadcast();

        console2.log("WETH:", address(weth));
        console2.log("WBTC:", address(wbtc));
        console2.log("DSC:", address(dsc));
        console2.log("DSCEngine:", address(engine));

        return (weth, wbtc, dsc, engine);
    }
}
