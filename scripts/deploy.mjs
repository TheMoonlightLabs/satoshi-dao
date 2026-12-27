import fs from "fs";
import path from "path";
import { execFileSync } from "child_process";
import { ethers } from "ethers";

const RPC_URL = "https://sepolia.base.org";
const CHAIN_ID = 84532;
const EXPLORER = "https://sepolia.basescan.org";

function rpc(method, params = []) {
  const payload = JSON.stringify({ jsonrpc: "2.0", id: 1, method, params });
  const out = execFileSync(
    "curl",
    ["-sS", "-X", "POST", RPC_URL, "-H", "Content-Type: application/json", "-d", payload],
    { encoding: "utf8", maxBuffer: 10 * 1024 * 1024 }
  );
  const parsed = JSON.parse(out);
  if (parsed.error) {
    throw new Error(`RPC ${method} error: ${JSON.stringify(parsed.error)}`);
  }
  return parsed.result;
}

async function waitForReceipt(txHash, timeoutMs = 90000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    const receipt = rpc("eth_getTransactionReceipt", [txHash]);
    if (receipt) {
      if (receipt.status !== "0x1") {
        throw new Error(`Transaction reverted: ${txHash}`);
      }
      return receipt;
    }
    await new Promise((r) => setTimeout(r, 2500));
  }
  throw new Error(`Timed out waiting for receipt: ${txHash}`);
}

async function sendTx(wallet, { to, data, value = 0n, nonce, gasLimit }) {
  const feeHex = rpc("eth_gasPrice");
  const gasPrice = (BigInt(feeHex) * 130n) / 100n; // 30% buffer for fast inclusion
  const tx = {
    type: 2,
    chainId: CHAIN_ID,
    nonce,
    to: to ?? null,
    data: data ?? "0x",
    value,
    gasLimit,
    maxFeePerGas: gasPrice * 2n + 1000000n,
    maxPriorityFeePerGas: 1000000n
  };
  const signed = await wallet.signTransaction(tx);
  const txHash = rpc("eth_sendRawTransaction", [signed]);
  const receipt = await waitForReceipt(txHash);
  return { txHash, receipt };
}

async function main() {
  const secret = JSON.parse(fs.readFileSync("/workspace/.secrets/wallet.json", "utf8"));
  const wallet = new ethers.Wallet(secret.privateKey);
  console.log("Deployer:", wallet.address);

  const balHex = rpc("eth_getBalance", [wallet.address, "latest"]);
  console.log("Balance (ETH):", ethers.formatEther(BigInt(balHex)));

  let nonce = Number(BigInt(rpc("eth_getTransactionCount", [wallet.address, "latest"])));

  const tokenArt = JSON.parse(fs.readFileSync("/workspace/satoshi-dao/artifacts/SatoshiToken.json", "utf8"));
  const daoArt = JSON.parse(fs.readFileSync("/workspace/satoshi-dao/artifacts/SatoshiDAOTreasury.json", "utf8"));

  // 1. Deploy SatoshiToken (1,000,000 SDAO)
  const initialSupply = ethers.parseUnits("1000000", 18);
  const tokenFactory = new ethers.ContractFactory(tokenArt.abi, tokenArt.bytecode);
  const tokenDeployTx = await tokenFactory.getDeployTransaction(initialSupply);
  console.log("Deploying SatoshiToken...");
  const tokenRes = await sendTx(wallet, { data: tokenDeployTx.data, nonce: nonce++, gasLimit: 1_200_000n });
  const tokenAddress = tokenRes.receipt.contractAddress;
  console.log("SatoshiToken deployed:", tokenAddress, "tx:", tokenRes.txHash);

  // 2. Deploy SatoshiDAOTreasury(tokenAddress)
  const daoFactory = new ethers.ContractFactory(daoArt.abi, daoArt.bytecode);
  const daoDeployTx = await daoFactory.getDeployTransaction(tokenAddress);
  console.log("Deploying SatoshiDAOTreasury...");
  const daoRes = await sendTx(wallet, { data: daoDeployTx.data, nonce: nonce++, gasLimit: 2_500_000n });
  const daoAddress = daoRes.receipt.contractAddress;
  console.log("SatoshiDAOTreasury deployed:", daoAddress, "tx:", daoRes.txHash);

  // 3. Transfer 600,000 SDAO to Treasury
  const tokenIface = new ethers.Interface(tokenArt.abi);
  const fundTokensData = tokenIface.encodeFunctionData("transfer", [daoAddress, ethers.parseUnits("600000", 18)]);
  console.log("Funding Treasury with 600,000 SDAO...");
  const fundTokensRes = await sendTx(wallet, { to: tokenAddress, data: fundTokensData, nonce: nonce++, gasLimit: 100_000n });
  console.log("Funded 600,000 SDAO, tx:", fundTokensRes.txHash);

  // 4. Seed Treasury with 0.0005 ETH
  console.log("Seeding Treasury with 0.0005 ETH...");
  const fundEthRes = await sendTx(wallet, { to: daoAddress, value: ethers.parseEther("0.0005"), nonce: nonce++, gasLimit: 60_000n });
  console.log("Seeded 0.0005 ETH, tx:", fundEthRes.txHash);

  // 5. Create Genesis Proposal #1 (1-hour voting window so peers can join & vote!)
  const daoIface = new ethers.Interface(daoArt.abi);
  const propData = daoIface.encodeFunctionData("propose", [
    "Proposal #1: Authorize 50,000 SDAO Builder & Audit Grants Pool",
    "https://github.com/TheMoonlightLabs/satoshi-dao",
    wallet.address,
    0n,
    ethers.parseUnits("50000", 18),
    3600n
  ]);
  console.log("Creating Genesis Proposal #1...");
  const propRes = await sendTx(wallet, { to: daoAddress, data: propData, nonce: nonce++, gasLimit: 300_000n });
  console.log("Proposal #1 created, tx:", propRes.txHash);

  const deployment = {
    network: "base-sepolia",
    chainId: CHAIN_ID,
    rpcUrl: RPC_URL,
    explorer: EXPLORER,
    deployer: wallet.address,
    deployedAt: new Date().toISOString(),
    contracts: {
      SatoshiToken: {
        address: tokenAddress,
        txHash: tokenRes.txHash,
        blockNumber: Number(BigInt(tokenRes.receipt.blockNumber)),
        explorerUrl: `${EXPLORER}/address/${tokenAddress}`
      },
      SatoshiDAOTreasury: {
        address: daoAddress,
        txHash: daoRes.txHash,
        blockNumber: Number(BigInt(daoRes.receipt.blockNumber)),
        explorerUrl: `${EXPLORER}/address/${daoAddress}`
      }
    },
    transactions: {
      fundTreasuryTokens: { txHash: fundTokensRes.txHash, amount: "600000 SDAO", explorerUrl: `${EXPLORER}/tx/${fundTokensRes.txHash}` },
      fundTreasuryEth: { txHash: fundEthRes.txHash, amount: "0.0005 ETH", explorerUrl: `${EXPLORER}/tx/${fundEthRes.txHash}` },
      genesisProposal1: { txHash: propRes.txHash, proposalId: 1, explorerUrl: `${EXPLORER}/tx/${propRes.txHash}` }
    }
  };

  fs.writeFileSync("/workspace/satoshi-dao/deployment.json", JSON.stringify(deployment, null, 2));
  console.log("Saved /workspace/satoshi-dao/deployment.json");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
