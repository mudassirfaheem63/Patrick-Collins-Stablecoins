Project 8 — Mukammal Guide (Shuru se Liquidation tak)
Ye sirf Project 8 (08-patrick-collins-stablecoin) ki guide hai:
classic Patrick Collins design, koi proxy nahi, koi upgrade nahi, koi
mint fee nahi. .env mein ENGINE_ADDRESS chalta hai.
Liquidation aakhri step hai — us se pehle ke saare steps (test, .env,
deploy, position, price crash, MetaMask) bhi yahan shaamil hain, sahi
order mein.
Health factor: HF = (collateralValueUSD × 50%) / debt. HF ≥ 1.0 safe,
HF < 1.0 par liquidation ho sakti hai, liquidator ko debt ke barabar
collateral + 10% bonus milta hai.

Hissa 1 — Tayyari (wallet, MetaMask, .env)
1.1 Wallet aur Sepolia ETH
Ek testnet-only wallet rakho (MetaMask). Us mein kuch Sepolia ETH
  hona chahiye gas ke liye (faucet se milta hai).
Private key sirf .env mein jayegi — chat mein, screenshot mein,
  GitHub par kabhi nahi.
1.2 MetaMask mein Sepolia network
MetaMask kholo, network list mein Sepolia select karo. Agar na dikhe
to Settings mein test networks on karo, ya manually add karo:
Field
Value
Network name
Sepolia
RPC URL
tumhari SEPOLIA_RPC_URL value (ya https://ethereum-sepolia-rpc.publicnode.com)
Chain ID
11155111
Currency symbol
ETH
Block explorer
https://sepolia.etherscan.io
Account wahi select rakho jiski private key .env mein hai, warna
balances 0 dikhenge.
1.3 .env file ke usool
Project folder mein cp .env.example .env, phir notepad .env.
Format KEY=value hai — = ke baad space bilkul nahi, quotes
   nahi. Space ho to bash address ko command samajh kar
   command not found deta hai aur value khaali reh jati hai.
   Galti ho jaye to ek command se theek ho jata hai:
   sed -i 's/= /=/g' .env
File ka naam bilkul .env ho, .env.txt nahi. Check: ls -la .env*,
   theek karo: mv .env.txt .env.
.env ek dafa mein poori nahi bharti. Pehle sirf PRIVATE_KEY aur
   SEPOLIA_RPC_URL bharte hain; baaki values deploy ke output se
   baad mein aati hain (neeche har project ki table hai).
Har naye terminal mein, aur .env edit karne ke baad har dafa:
   set -a; source .env; set +a
.env git-ignored hai. Commit kabhi mat karna.
1.4 PRIVATE_KEY aur SEPOLIA_RPC_URL kahan se milenge
PRIVATE_KEY: MetaMask → account menu → Account details → Show
  private key → password → copy, sirf .env mein paste karo. Format
  0x + 64 hex characters. Ya terminal mein cast wallet new se naya
  throwaway wallet banao aur usay faucet se fund karo.
SEPOLIA_RPC_URL: Alchemy/Infura/QuickNode par free app banao,
  network Ethereum Sepolia select karo, HTTPS endpoint copy karo.
  Ya public endpoint: https://ethereum-sepolia-rpc.publicnode.com
  (rate-limited hota hai, zyada kaam ho to apna provider URL behtar hai).
Wallet address (public) key se nikaalna:
  cast wallet address --private-key $PRIVATE_KEY
1.5 .env verify karo (deploy se pehle)
set -a; source .env; set +a
echo $SEPOLIA_RPC_URL
test -n "$PRIVATE_KEY" && echo "PRIVATE_KEY is set"
cast chain-id --rpc-url sepolia
cast balance $(cast wallet address --private-key $PRIVATE_KEY) --rpc-url sepolia --ether
Chain ID 11155111 aana chahiye. Agar error aaye ke sepolia file nahi
mili, matlab SEPOLIA_RPC_URL khaali hai.
1.6 Amounts wei mein hote hain
DSC, WETH, WBTC sab 18 decimals hain:
cast to-wei 1 ether        # 1000000000000000000
cast to-wei 500 ether      # 500000000000000000000
cast to-wei 1200 ether     # 1200000000000000000000


Hissa 2 — Project 8 ke steps (test se liquidation tak)
Step 2.1 — Install + build + test
cd /e/Stablecoin/08-patrick-collins-stablecoin
git init   # sirf zip se nikala ho to; git clone ke baad skip
forge install foundry-rs/forge-std@v1.17.0
forge install OpenZeppelin/openzeppelin-contracts@v4.5.0
forge install smartcontractkit/chainlink-brownie-contracts@0.6.1
forge build
forge test -vv --jobs 1
Expected: 9 passed. --jobs 1 zaroori hai warna do script tests
parallel chal kar ek dusre ki env values overwrite kar dete hain.
Step 2.2 — .env pehla hissa
cp .env.example .env
notepad .env
Sirf ye do lines bharo, baaki abhi khaali:
PRIVATE_KEY=0x...tumhari_testnet_private_key...
SEPOLIA_RPC_URL=https://ethereum-sepolia-rpc.publicnode.com
Phir Hissa 1.5 wali verify commands chalao.
Step 2.3 — Liquidation demo deploy (mock price feed)
set -a; source .env; set +a
forge script script/DeployLiquidationDemo.s.sol:DeployLiquidationDemo --rpc-url sepolia --broadcast
Ye deploy karta hai: mock WETH (100 tumhare wallet mein), mock price
feed $2,000 par, DSC, engine — aur position khol deta hai: 2 WETH
collateral, 1,500 DSC debt, HF 1.333. Printed addresses save kar lo.
Position khud check karo (printed addresses use karo):
export ENGINE_ADDRESS=0x...    # printed "DSCEngine:"
export USER=$(cast wallet address --private-key $PRIVATE_KEY)
cast call $ENGINE_ADDRESS "getHealthFactor(address)(uint256)" $USER --rpc-url sepolia
cast call $ENGINE_ADDRESS "getAccountInformation(address)(uint256,uint256)" $USER --rpc-url sepolia
HF 1333333333333333333 aana chahiye.
Step 2.4 — Price crash
export PRICE_FEED=0x...        # printed "Mock Price Feed:"
cast send $PRICE_FEED "updateAnswer(int256)" 100000000000 --rpc-url sepolia --private-key $PRIVATE_KEY
cast call $ENGINE_ADDRESS "getHealthFactor(address)(uint256)" $USER --rpc-url sepolia
Price $2,000 → $1,000, HF 666666666666666666 yani 0.666 aana
chahiye. Ab position liquidate ho sakti hai.
Step 2.5 — .env dusra hissa + liquidation
.env mein ye 4 lines printed values se bharo, space bilkul nahi:
ENGINE_ADDRESS=<printed DSCEngine>
COLLATERAL_TOKEN=<printed Mock WETH>
USER_TO_LIQUIDATE=<tumhara wallet address>
DEBT_TO_COVER=1200000000000000000000
set -a; source .env; set +a
forge script script/Liquidate.s.sol:Liquidate --rpc-url sepolia --broadcast --gas-estimate-multiplier 300
Expected: debt 1,500 → 300 DSC, collateral 2 → 0.68 WETH,
tumhein 1.32 WETH (1.2 + 10% bonus), HF 0.666 → 1.133,
ONCHAIN EXECUTION COMPLETE & SUCCESSFUL.
1,200 DSC is liye cover karte hain kyunki tum khud hi borrower aur
liquidator ho; 500 cover karne se HF 0.725 rehta aur engine revert kar
deta hai.
Step 2.6 — MetaMask mein tokens dekho (Project 8 demo)
Sepolia network + deployer account select karke **Tokens → Import
tokens** mein ek ek karke paste karo:
Token
Contract address
Symbol
Decimals
Expected balance
Mock WETH
0x13B322eBB6F7D80c9aA9Cb7b643A7C564C17D0F8
WETH
18
99.32
DSC
0x02cEb0ec0f34eBb76123B6b69fee308Bf3308809
DSC
18
300
Engine ka address (0xc7F211f7856c95e513c49e994ec17ddd8B56F3f4) token
ke tor par import mat karna, wo ERC-20 nahi hai. Fresh deploy karo
to printed addresses import karna, ye table wali nahi.
Step 2.7 — Main deploy (asal Chainlink feed) — liquidation se pehle ke steps
Demo ke ilawa asal flow ye hai. Deploy:
set -a; source .env; set +a
forge script script/DeployDSC.s.sol:DeployDSC --rpc-url sepolia --broadcast
export ENGINE_ADDRESS=0x...  # printed "DSCEngine:"
export WETH=0x...            # printed "WETH:"
export WBTC=0x...            # printed "WBTC:"
export DSC=0x...             # printed "DSC:"
export USER=$(cast wallet address --private-key $PRIVATE_KEY)
Position kholo (example: 10 WETH deposit, 5,000 DSC mint — pehle live
ETH price check karo, mint collateral value ke aadhe se safely kam rakho):
cast call 0x694AA1769357215DE4FAC081bf1f309aDC325306 "latestRoundData()(uint80,int256,uint256,uint256,uint80)" --rpc-url sepolia
cast send $WETH "approve(address,uint256)" $ENGINE_ADDRESS 10000000000000000000 --rpc-url sepolia --private-key $PRIVATE_KEY
cast send $ENGINE_ADDRESS "depositCollateralAndMintDsc(address,uint256,uint256)" $WETH 10000000000000000000 5000000000000000000000 --rpc-url sepolia --private-key $PRIVATE_KEY
cast call $ENGINE_ADDRESS "getHealthFactor(address)(uint256)" $USER --rpc-url sepolia
Burn / redeem (exit path):
cast send $DSC "approve(address,uint256)" $ENGINE_ADDRESS 1000000000000000000000 --rpc-url sepolia --private-key $PRIVATE_KEY
cast send $ENGINE_ADDRESS "burnDsc(uint256)" 1000000000000000000000 --rpc-url sepolia --private-key $PRIVATE_KEY
cast send $ENGINE_ADDRESS "redeemCollateral(address,uint256)" $WETH 1000000000000000000 --rpc-url sepolia --private-key $PRIVATE_KEY
Asal feed par liquidation tabhi hogi jab market price gir kar HF 1.0 se
neeche le jaye — tum price force nahi kar sakte. Jab HF < 1.0 ho, wahi
Step 2.5 wala tareeqa: .env mein ENGINE_ADDRESS, COLLATERAL_TOKEN,
USER_TO_LIQUIDATE, DEBT_TO_COVER bharo aur Liquidate.s.sol
--gas-estimate-multiplier 300 ke saath chalao. Liquidator ke paas
cover karne jitna DSC hona chahiye.
MetaMask: printed WETH/WBTC/DSC addresses import karo (symbol
WETH/WBTC/DSC, decimals sab 18 — mock WBTC bhi 18 hai).
.env kab kya bharta hai
Variable
Kab
Kahan se
PRIVATE_KEY
Shuru mein
MetaMask se (testnet wallet)
SEPOLIA_RPC_URL
Shuru mein
Provider app ya public endpoint
ENGINE_ADDRESS
Deploy ke baad
Printed DSCEngine:
COLLATERAL_TOKEN
Liquidation se pehle
Printed Mock WETH: / WETH:
USER_TO_LIQUIDATE
Liquidation se pehle
Borrower ka wallet address
DEBT_TO_COVER
Liquidation se pehle
Wei mein amount, demo mein 1200000000000000000000


Hissa 3 — Aam maslay aur unka hal
Masla
Wajah aur hal
source .env → No such file or directory
.env hai hi nahi ya .env.txt hai. ls -la .env*, phir cp .env.example .env karke bharo.
Address command not found
.env mein = ke baad space hai. sed -i 's/= /=/g' .env chalao, phir dobara source karo.
failed to retrieve chain ID ... \sepolia
SEPOLIA_RPC_URL khaali hai. .env bharo, source karo, cast chain-id --rpc-url sepolia = 11155111 verify karo.
Script purani/khaali values parh raha hai
.env edit ke baad terminal purani values rakhta hai. Har edit aur har naye terminal mein set -a; source .env; set +a.
HealthFactorOk revert
HF ≥ 1.0 hai, liquidation abhi nahi ho sakti. Demo mein pehle price crash karo.
Liquidator does not hold enough DSC
Wallet mein DEBT_TO_COVER jitna DSC nahi. Pehle DSC mint karo ya amount kam karo.
Simulation kamyab, on-chain OutOfGas
Gas estimate kam par gaya. --gas-estimate-multiplier 300 ke saath dobara chalao; kuch kharab nahi hua hota.
Ek test fail, akela pass
Parallel suites env values race karte hain. forge test -vv --jobs 1 chalao.
MetaMask mein balance 0
Ghalat network ya ghalat account select hai, ya token import nahi kiya. Sepolia + deployer account + sahi contract address check karo.
TransferFailed
Allowance ya balance kam hai. Pehle token approve karo engine/proxy ko.


Aakhri checklist — Project 8 fulfill kab kehlayega
forge test -vv --jobs 1 → 9 passed
Demo deploy, position HF 1.333
Price crash, HF 0.666
Liquidation: debt 300, collateral 0.68 WETH, HF 1.133, 1.32 WETH mila
MetaMask mein 99.32 WETH aur 300 DSC dikha
Is ke baad agla qadam: GitHub par repo push karna (.env kabhi commit
nahi karna — git status mein wo nazar nahi aana chahiye).