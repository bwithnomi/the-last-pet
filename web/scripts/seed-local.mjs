// Local play-test: deploys The Last Pet to a local node (anvil on 127.0.0.1:8545)
// and has a few wallets feed and poison it, so the site has something to show.
//
//   node scripts/seed-local.mjs ../contracts/out/LastPet.sol/LastPet.json [--name Blob] [--write-env]
//
// --write-env writes web/.env.local pointing the site at the new pet.
// Uses the node's built-in unlocked dev accounts. Never point this at a real network.
import { createPublicClient, createWalletClient, http } from "viem";
import { foundry } from "viem/chains";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const artifactPath = args.find((a) => !a.startsWith("--") && args[args.indexOf(a) - 1] !== "--name");
if (!artifactPath) {
  console.error("usage: node scripts/seed-local.mjs <LastPet.json> [--name Blob] [--write-env]");
  process.exit(1);
}
const name = args.includes("--name") ? args[args.indexOf("--name") + 1] : "Blob";

const art = JSON.parse(fs.readFileSync(artifactPath, "utf8"));
const bytecode = typeof art.bytecode === "string" ? art.bytecode : art.bytecode.object; // hardhat or foundry
const abi = art.abi;

const pub = createPublicClient({ chain: foundry, transport: http() });
const accounts = await pub.request({ method: "eth_accounts" });
if (accounts.length < 10) throw new Error("Expected a local dev node with 10 unlocked accounts (anvil).");
const wallet = (i) => createWalletClient({ chain: foundry, transport: http(), account: accounts[i] });
const send = async (i, functionName) =>
  pub.waitForTransactionReceipt({ hash: await wallet(i).writeContract({ address: pet, abi, functionName }) });
const skip = async (s) => {
  await pub.request({ method: "evm_increaseTime", params: [s] });
  await pub.request({ method: "evm_mine", params: [] });
};

const { contractAddress: pet } = await pub.waitForTransactionReceipt({
  hash: await wallet(0).deployContract({ abi, bytecode, args: [name] }),
});

// A day in the life: a crowd shows up to feed it, a couple of trolls poison it,
// then everyone goes to bed and it gets hungry.
for (const i of [1, 2, 3, 4, 5, 6]) await send(i, "feed");
await skip(5 * 60);
for (const i of [2, 3]) await send(i, "feed");
await skip(5 * 60);
await send(2, "feed");
for (const i of [7, 8]) await send(i, "poison");
await skip(19 * 3600);
await send(1, "feed");
await skip(5 * 60);
for (const i of [7, 8, 9]) await send(i, "poison");
await skip(16 * 3600); // about 5 hours left: hungry, droopy and pale

console.log(`Deployed "${name}" at ${pet} and seeded it.`);

if (args.includes("--write-env")) {
  const here = path.dirname(fileURLToPath(import.meta.url));
  const envFile = path.join(here, "..", ".env.local");
  fs.writeFileSync(envFile, `NEXT_PUBLIC_CHAIN=local\nNEXT_PUBLIC_PET_ADDRESS=${pet}\n`);
  console.log(`Wrote ${path.relative(process.cwd(), envFile)}`);
} else {
  console.log(`Put this in web/.env.local:\nNEXT_PUBLIC_CHAIN=local\nNEXT_PUBLIC_PET_ADDRESS=${pet}`);
}
