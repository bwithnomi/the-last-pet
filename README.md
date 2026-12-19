# 🐣 The Last Pet

One creature lives on-chain, and the whole internet shares it. Anyone with a wallet can **feed** it or **poison** it, one transaction at a time. If nobody feeds it for 24 hours, it dies. Nobody can bring it back, and that includes you. The contract locks for good and writes a gravestone naming the wallet that fed it last, plus its killer if poison finished it off.

| alive | near-death (bandaged) | hungry | starved | poisoned |
|---|---|---|---|---|
| ![](docs/pet-alive.svg) | ![](docs/pet-scarred.svg) | ![](docs/pet-hungry.svg) | ![](docs/pet-dead.svg) | ![](docs/pet-poisoned.svg) |

Each image above was drawn by the contract itself (`svg()`), during the tests.

## Rules (all enforced on-chain)

| | |
|---|---|
| **Feed** | Resets the clock to a full 24h. Your wallet becomes "last fed by". |
| **Poison** | Takes 1h off the clock. If that dose empties the clock, the pet dies and your address goes on the gravestone as its killer. |
| **Cooldown** | 5 minutes per wallet, shared between feeding and poisoning. |
| **Starving** | When the clock hits zero the pet is dead. Nothing on-chain fires on its own, so the next `feed`, `poison` or `bury` call writes the gravestone. A `feed` sent after death buries it instead of feeding it, and the call still succeeds so the death is recorded. |
| **After death** | Every call reverts with `AlreadyDead()`. There is no owner, no admin, no upgrade and no revive. |

**What its look comes from:**
- **Colour:** how many different wallets have fed it
- **Leaves on its head:** one per feeder, up to 9
- **Size:** grows each day for its first 30 days
- **Green blotches:** one per poison, up to 12
- **Scar or bandage:** its closest call. A scar means someone fed it with under 1h left; a bandage means under 10 minutes.
- **Face:** happy above 12h, flat above 6h, droopy and pale below that

Both top-10 leaderboards (feeders and poisoners) are stored and sorted inside the contract, so you don't need an indexer.

## Layout

```
demo.sh      one-command local demo
deploy-testnet.sh  one-shot deploy to Base Sepolia / Sepolia
deployments/ public record of the live pet (written by the deploy)
contracts/   Foundry project: src/LastPet.sol, test/LastPet.t.sol, script/Deploy.s.sol
web/         Next.js 15 + wagmi + viem site (static, no backend); scripts/seed-local.mjs seeds a local pet
docs/        Sample portraits rendered by the contract
```

## 1. Contract

Install Foundry: <https://getfoundry.sh>

```bash
cd contracts
forge test -vv          # 12 tests; also writes sample SVGs to out/
```

Deploy to **Base Sepolia** with free faucet ETH, using `deploy-testnet.sh` from the project root:

```bash
./deploy-testnet.sh --dry-run          # simulate against the real network; spends nothing
PET_NAME="Blob" ./deploy-testnet.sh    # the real thing: one shot
```

The script signs with a Foundry keystore named `last-pet-deployer` (`~/.foundry/keystores/`). Its password is in `contracts/.deployer-password`, which git ignores. The wallet is for testnets only: never send real funds to it. To use your own wallet instead, run `cast wallet import mine --interactive`, then pass `DEPLOYER_ACCOUNT=mine DEPLOYER_PASSWORD_FILE=...`.

What the script does:
1. Checks the deployer's balance.
2. Deploys the contract.
3. Verifies the source on Sourcify (no API key needed).
4. Writes `deployments/base_sepolia.json`. Commit this file: it's the public record of which pet is the real one.
5. Points `web/.env.local` at the new pet.

It won't deploy twice to the same network.

The deploy costs about 0.00004 ETH on Base Sepolia, and each feed or poison costs far less, so one faucet drip covers both. Faucets that work today include the Coinbase Developer Platform, Alchemy, Chainstack and Chainlink faucets. Each one usually allows a claim every 24 hours.

The name is set at deploy time and can't be changed afterwards. Choose carefully, because you only get one go.

## 2. Website

```bash
cd web
cp .env.example .env.local      # set NEXT_PUBLIC_PET_ADDRESS to the deployed address
npm install
npm run dev                     # http://localhost:3000
```

The live site is at <https://the-last-pet.vercel.app>. It redeploys by itself whenever a push to `main` changes something in `web/`. If the repo is linked with `vercel link` (run from the repo root), `deploy-testnet.sh` also sets the pet's address on Vercel and redeploys it for you.

Deploying on Vercel Hobby yourself (free, for personal and non-commercial use only):
1. Push the repo to GitHub, import it in Vercel, and set **Root Directory** to `web`.
2. Add the environment variables `NEXT_PUBLIC_PET_ADDRESS` and `NEXT_PUBLIC_CHAIN=baseSepolia`. You can also set `NEXT_PUBLIC_RPC_URL` to an Alchemy or Infura free-tier URL if the public RPC rate-limits you.
3. Deploy.

The site connects only to injected wallets (MetaMask, Rabby, Coinbase extension…), so you don't need a WalletConnect project ID.

### Play it locally in one command

```bash
./demo.sh
```

This starts a local chain (anvil) and builds and deploys the contract. It then simulates a day of players feeding and poisoning the pet and opens the site at <http://localhost:3000>. You don't need a wallet extension: on the local chain you pick one of anvil's test accounts from the **Play as dev wallet** menu. The **skip ahead** buttons (+1h to +24h) move the chain's clock forward, so you can watch the pet get hungry, starve and get buried without waiting a day. Ctrl+C stops everything.

The dev wallet menu and time controls appear only when `NEXT_PUBLIC_CHAIN=local`. A testnet deploy gets the normal wallet button and nothing else.

## Notes

- **One shot.** Every deploy is a new pet at a new address. Publish the address you launch with, so everyone can see you didn't quietly redeploy over a dead one.
- **Sybil wallets.** Anyone can spin up 24 fresh wallets and poison it 24 times in a minute. That's part of the game: feeders can fight back the same way. If you want it harder to kill, raise `COOLDOWN` or lower `POISON_DAMAGE` before you deploy.
- **Testnet only.** Nothing here has been audited. Keep it on testnets, where the gas is free.
