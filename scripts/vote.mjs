import fs from "fs";
import { execFileSync } from "child_process";
import { ethers } from "ethers";

const [proposalIdStr = "1", supportStr = "true", walletPath = "/workspace/.secrets/wallet.json"] = process.argv.slice(2);
const proposalId = BigInt(proposalIdStr);
const support = supportStr === "true" || supportStr === "1" || supportStr === "yes";

const RPC = "https://sepolia.base.org";
const CHAIN_ID = 84532;
const rpc = (method, params = []) => {
  const out = execFileSync(
    "curl",
    ["-sS", "-X", "POST", RPC, "-H", "Content-Type: application/json", "-d", JSON.stringify({ jsonrpc: "2.0", id: 1, method, params })],
    { encoding: "utf8" }
  );
  const parsed = JSON.parse(out);
  if (parsed.error) throw new Error(JSON.stringify(parsed.error));
  return parsed.result;
};

const deployment = JSON.parse(fs.readFileSync("/workspace/satoshi-dao/deployment.json", "utf8"));
const daoArt = JSON.parse(fs.readFileSync("/workspace/satoshi-dao/artifacts/SatoshiDAOTreasury.json", "utf8"));
const secret = JSON.parse(fs.readFileSync(walletPath, "utf8"));
const wallet = new ethers.Wallet(secret.privateKey);
const iface = new ethers.Interface(daoArt.abi);

const data = iface.encodeFunctionData("vote", [proposalId, support]);
const nonce = Number(BigInt(rpc("eth_getTransactionCount", [wallet.address, "latest"])));
const gasPrice = (BigInt(rpc("eth_gasPrice")) * 130n) / 100n;
const signed = await wallet.signTransaction({
  type: 2,
  chainId: CHAIN_ID,
  nonce,
  to: deployment.contracts.SatoshiDAOTreasury.address,
  data,
  value: 0n,
  gasLimit: 150_000n,
  maxFeePerGas: gasPrice * 2n + 1000000n,
  maxPriorityFeePerGas: 1000000n
});
const txHash = rpc("eth_sendRawTransaction", [signed]);
console.log(`Voted ${support ? "FOR" : "AGAINST"} Proposal #${proposalId}: https://sepolia.basescan.org/tx/${txHash}`);
