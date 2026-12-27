(() => {
  const RPC_URL = "https://sepolia.base.org";
  const rpcPill = document.getElementById("rpc-status");
  const addrInput = document.getElementById("addr-input");
  const btnQuery = document.getElementById("btn-query");
  const ethBal = document.getElementById("eth-bal");
  const blockNum = document.getElementById("block-num");
  const codeStatus = document.getElementById("code-status");

  async function rpc(method, params = []) {
    const res = await fetch(RPC_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params })
    });
    const data = await res.json();
    return data.result;
  }

  async function queryAddress() {
    const addr = addrInput.value.trim();
    if (!/^0x[a-fA-F0-9]{40}$/.test(addr)) {
      ethBal.textContent = "Invalid 0x";
      return;
    }
    try {
      const [balHex, blkHex, codeHex] = await Promise.all([
        rpc("eth_getBalance", [addr, "latest"]),
        rpc("eth_blockNumber", []),
        rpc("eth_getCode", [addr, "latest"])
      ]);
      rpcPill.classList.add("online");
      rpcPill.innerHTML = '<span class="dot"></span> Base Sepolia: Online';
      const wei = BigInt(balHex || "0x0");
      const eth = Number(wei) / 1e18;
      ethBal.textContent = `${eth.toFixed(4)} ETH`;
      blockNum.textContent = String(parseInt(blkHex || "0x0", 16));
      codeStatus.textContent = codeHex && codeHex !== "0x" ? "Contract" : "EOA / Empty";
    } catch (err) {
      rpcPill.innerHTML = '<span class="dot"></span> Base Sepolia: Error';
    }
  }

  btnQuery.addEventListener("click", queryAddress);
  queryAddress();
})();
