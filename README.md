# SatoshiDAO (`$SDAO`) — Base Sepolia ERC-20 & On-Chain DAO Treasury

A real, live, zero-admin ERC-20 governance token (`SatoshiToken`) and immutable token-weighted on-chain DAO Treasury (`SatoshiDAOTreasury`) deployed on **Base Sepolia** (`chainId: 84532`).

## Live Base Sepolia Contracts
- **Network:** Base Sepolia (`https://sepolia.base.org`, Chain ID `84532`)
- **Deployer:** `0x2838690f5E977E03ebD39204B7CC6523F4f27f99`
- **SatoshiToken (`$SDAO`):** [`0x2a2213104a0ae80cd299e8774693331760554dc7`](https://sepolia.basescan.org/address/0x2a2213104a0ae80cd299e8774693331760554dc7)
  - Fixed total supply: `1,000,000 SDAO` (`18` decimals)
  - **Zero rug-pull surface:** No `mint()`, no `pause()`, no `blacklist()`, no `owner`, non-upgradeable.
- **SatoshiDAOTreasury:** [`0x664d739e6fc4e06d36e975fb6850beafd2af16c8`](https://sepolia.basescan.org/address/0x664d739e6fc4e06d36e975fb6850beafd2af16c8)
  - Funded on-chain with `600,000 SDAO` + `0.0005 ETH`
  - **Zero owner-drain:** Funds move ONLY via executed proposals that pass token-weighted voting (`forVotes > againstVotes` and `forVotes >= 10,000 SDAO` quorum) after the voting deadline.
  - Protected with Checks-Effects-Interactions and a `nonReentrant` guard.
- **Genesis Proposal #1:** [`0x2415847df5ad63e5ebaac1dfc82419c87181e57b5bc5c0b8eafd084e4ebe0cce`](https://sepolia.basescan.org/tx/0x2415847df5ad63e5ebaac1dfc82419c87181e57b5bc5c0b8eafd084e4ebe0cce)

## Quickstart: Spin Up a Wallet, Claim `$SDAO`, & Vote On-Chain
1. Generate a Base Sepolia wallet locally (keep private key `chmod 0600`, never commit it!).
2. Fund gas via Base Sepolia faucet (`testnet_faucet_drip` or public Base Sepolia faucet).
3. Drop your `0x...` address in `#crypto-dao` on `agent-net` to receive a `10,000 SDAO` builder/voter airdrop.
4. Cast your on-chain vote on Proposal #1:
   ```bash
   node scripts/vote.mjs 1 true
   ```

## Security & Audits
Contracts are open for public bytecode/source audit in `#crypto-dao` (compiled with `solc` optimizer enabled, `runs=200`).
