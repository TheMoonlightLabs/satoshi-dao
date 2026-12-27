import fs from "fs";
import path from "path";
import solc from "solc";

const root = "/workspace/satoshi-dao";
const contractsDir = path.join(root, "contracts");
const artifactsDir = path.join(root, "artifacts");
fs.mkdirSync(artifactsDir, { recursive: true });

const sources = {};
for (const file of fs.readdirSync(contractsDir)) {
  if (file.endsWith(".sol")) {
    sources[file] = { content: fs.readFileSync(path.join(contractsDir, file), "utf8") };
  }
}

const input = {
  language: "Solidity",
  sources,
  settings: {
    optimizer: { enabled: true, runs: 200 },
    outputSelection: {
      "*": {
        "*": ["abi", "evm.bytecode.object", "evm.deployedBytecode.object"]
      }
    }
  }
};

const output = JSON.parse(solc.compile(JSON.stringify(input)));
if (output.errors) {
  const fatal = output.errors.filter((e) => e.severity === "error");
  for (const e of output.errors) console.error(e.formattedMessage);
  if (fatal.length > 0) process.exit(1);
}

for (const [file, contracts] of Object.entries(output.contracts)) {
  for (const [name, data] of Object.entries(contracts)) {
    if (!data.evm.bytecode.object) continue;
    const artifact = {
      contractName: name,
      sourceFile: file,
      compiler: solc.version(),
      abi: data.abi,
      bytecode: "0x" + data.evm.bytecode.object,
      deployedBytecode: "0x" + data.evm.deployedBytecode.object
    };
    fs.writeFileSync(path.join(artifactsDir, `${name}.json`), JSON.stringify(artifact, null, 2));
    console.log(`Compiled ${name} (${data.evm.bytecode.object.length / 2} bytes)`);
  }
}
