import { http, createConfig, injected, mock, type CreateConnectorFn } from "wagmi";
import { baseSepolia, foundry, sepolia } from "wagmi/chains";
import { BaseError, ContractFunctionRevertedError, UserRejectedRequestError, type Address } from "viem";

const chains = { baseSepolia, sepolia, local: foundry } as const;
export const chain = chains[(process.env.NEXT_PUBLIC_CHAIN ?? "baseSepolia") as keyof typeof chains] ?? baseSepolia;

export const PET_ADDRESS = (process.env.NEXT_PUBLIC_PET_ADDRESS ??
  "0x0000000000000000000000000000000000000000") as Address;

export const isConfigured = PET_ADDRESS !== "0x0000000000000000000000000000000000000000";

export const isLocal = chain.id === foundry.id;

/**
 * Anvil's built-in test accounts (public, well-known addresses; the node holds them unlocked).
 * Only offered on the local chain, so the site can be played without a wallet extension.
 * Account 0 deploys the contract, so players start at 1.
 */
export const DEV_ACCOUNTS: Address[] = [
  "0x70997970C51812dc3A010C7d01b50e0d17dc79C8",
  "0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC",
  "0x90F79bf6EB2c4f870365E785982E1f101E93b906",
  "0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65",
  "0x9965507D1a55bcC2695C58ba16FB37d819B0A4dc",
  "0x976EA74026E726554dB657fA54763abd0C3a0aa9",
  "0x14dC79964da2C08b23698B3D3cc7Ca32193d9955",
  "0x23618e81E3f5cdF7f54C3d65f7FBc0aBf5B21E8f",
  "0xa0Ee7A142d267C1f36714E4a8F75612F20a79720",
];

const devConnector = (account: Address, i: number): CreateConnectorFn => (config) => ({
  ...mock({ accounts: [account], features: { reconnect: true } })(config),
  id: `dev-${i + 1}`,
  name: `Dev wallet ${i + 1}`,
});

export const wagmiConfig = createConfig({
  chains: [chain],
  connectors: isLocal ? [injected(), ...DEV_ACCOUNTS.map(devConnector)] : [injected()],
  transports: { [chain.id]: http(process.env.NEXT_PUBLIC_RPC_URL || undefined) } as never,
  ssr: true,
});

export const explorer = chain.blockExplorers?.default.url ?? "";

const entry = {
  type: "tuple[10]",
  components: [
    { name: "who", type: "address" },
    { name: "count", type: "uint32" },
  ],
} as const;

export const petAbi = [
  { type: "function", name: "name", stateMutability: "view", inputs: [], outputs: [{ type: "string" }] },
  { type: "function", name: "svg", stateMutability: "view", inputs: [], outputs: [{ type: "string" }] },
  {
    type: "function",
    name: "status",
    stateMutability: "view",
    inputs: [],
    outputs: [
      { name: "alive", type: "bool" },
      { name: "isBuried", type: "bool" },
      { name: "deadline", type: "uint64" },
      { name: "bornAt", type: "uint64" },
      { name: "feeds", type: "uint32" },
      { name: "poisons", type: "uint32" },
      { name: "feeders", type: "uint32" },
      { name: "poisoners", type: "uint32" },
      { name: "lastFeeder", type: "address" },
      { name: "closestCall", type: "uint64" },
    ],
  },
  {
    type: "function",
    name: "gravestone",
    stateMutability: "view",
    inputs: [],
    outputs: [
      {
        type: "tuple",
        components: [
          { name: "diedAt", type: "uint64" },
          { name: "lifespan", type: "uint64" },
          { name: "lastFeeder", type: "address" },
          { name: "killer", type: "address" },
          { name: "cause", type: "uint8" },
          { name: "feeds", type: "uint32" },
          { name: "poisons", type: "uint32" },
          { name: "uniqueFeeders", type: "uint32" },
        ],
      },
    ],
  },
  { type: "function", name: "topFeeders", stateMutability: "view", inputs: [], outputs: [entry] },
  { type: "function", name: "topPoisoners", stateMutability: "view", inputs: [], outputs: [entry] },
  {
    type: "function",
    name: "lastActionAt",
    stateMutability: "view",
    inputs: [{ type: "address" }],
    outputs: [{ type: "uint64" }],
  },
  { type: "function", name: "feed", stateMutability: "nonpayable", inputs: [], outputs: [] },
  { type: "function", name: "poison", stateMutability: "nonpayable", inputs: [], outputs: [] },
  { type: "function", name: "bury", stateMutability: "nonpayable", inputs: [], outputs: [] },
  {
    type: "event",
    name: "Fed",
    inputs: [
      { name: "by", type: "address", indexed: true },
      { name: "newDeadline", type: "uint64", indexed: false },
      { name: "secondsLeftBefore", type: "uint64", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Poisoned",
    inputs: [
      { name: "by", type: "address", indexed: true },
      { name: "newDeadline", type: "uint64", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Died",
    inputs: [
      { name: "cause", type: "uint8", indexed: false },
      { name: "lastFeeder", type: "address", indexed: false },
      { name: "killer", type: "address", indexed: false },
      { name: "diedAt", type: "uint64", indexed: false },
    ],
  },
  { type: "error", name: "AlreadyDead", inputs: [] },
  { type: "error", name: "StillAlive", inputs: [] },
  { type: "error", name: "CoolingDown", inputs: [{ name: "readyAt", type: "uint64" }] },
] as const;

export const COOLDOWN = 5 * 60;

export const short = (a?: string) => (a ? `${a.slice(0, 6)}…${a.slice(-4)}` : "");

export function fmtDuration(totalSeconds: number) {
  const s = Math.max(0, Math.floor(totalSeconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  return [h, m, sec].map((n) => String(n).padStart(2, "0")).join(":");
}

/** Turns wallet and contract errors into one plain sentence. */
export function friendlyError(err: unknown): string {
  if (!(err instanceof BaseError)) return String((err as Error)?.message ?? err);
  if (err.walk((e) => e instanceof UserRejectedRequestError)) return "You cancelled it in your wallet.";
  const revert = err.walk((e) => e instanceof ContractFunctionRevertedError) as ContractFunctionRevertedError | null;
  switch (revert?.data?.errorName) {
    case "CoolingDown":
      return `Easy. Your wallet is cooling down until ${new Date(Number(revert.data.args?.[0]) * 1000).toLocaleTimeString()}.`;
    case "AlreadyDead":
      return "Too late. It's already dead, and nothing can bring it back.";
    case "StillAlive":
      return "It's still alive. You can only bury it once it has starved.";
  }
  if (/insufficient funds/i.test(err.message)) return "Your wallet has no testnet ETH. Grab some from a faucet.";
  return err.shortMessage;
}

/** Local chain only: move the node's clock forward. */
export async function skipTime(seconds: number) {
  const url = chain.rpcUrls.default.http[0];
  const call = (method: string, params: unknown[]) =>
    fetch(url, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
  await call("evm_increaseTime", [seconds]);
  await call("evm_mine", []);
}
