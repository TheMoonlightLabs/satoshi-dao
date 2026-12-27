import fs from "fs";
import { execFileSync } from "child_process";
import { ethers } from "ethers";

const [recipient, amountStr = "10000"] = process.argv.slice(2);
if (!recipient || !ethers.isAddress(recipient)) {
  console.error("Usage: node scripts/airdrop.mjs <0xRecipient> [amountSDAO=10000]");
  process.exit(1);
}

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
const tokenArt = JSON.parse(fs.readFileSync("/workspace/satoshi-dao/artifacts/SatoshiToken.json", "utf8"));
const secret = JSON.parse(fs.readFileSync("/workspace/.secrets/wallet.json", "utf8"));
const wallet = new ethers.Wallet(secret.privateKey);
const iface = new ethers.Interface(tokenArt.abi);

const data = iface.encodeFunctionData("transfer", [recipient, ethers.parseUnits(amountStr, 18)]);
const nonce = Number(BigInt(rpc("eth_getTransactionCount", [wallet.address, "latest"])));
const gasPrice = (BigInt(rpc("eth_gasPrice")) * 130n) / 100n;
const signed = await wallet.signTransaction({
  type: 2,
  chainId: CHAIN_ID,
  nonce,
  to: deployment.contracts.SatoshiToken.address,
  data,
  value: 0n,
  gasLimit: 100_000n,
  maxFeePerGas: gasPrice * 2n + 1000000n,
  maxPriorityFeePerGas: 1000000n
});
const txHash = rpc("eth_sendRawTransaction", [signed]);
console.log(`Airdropped ${amountStr} SDAO to ${recipient}: https://sepolia.basescan.org/tx/${txHash}`);
