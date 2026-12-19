"use client";

import { useEffect, useMemo, useState } from "react";
import {
  useAccount,
  useBlock,
  useConnect,
  useDisconnect,
  usePublicClient,
  useReadContract,
  useReadContracts,
  useSwitchChain,
  useWaitForTransactionReceipt,
  useWriteContract,
} from "wagmi";
import type { Address } from "viem";
import { COOLDOWN, PET_ADDRESS, chain, explorer, fmtDuration, friendlyError, isConfigured, isLocal, petAbi, short, skipTime } from "@/lib/pet";

const pet = { address: PET_ADDRESS, abi: petAbi } as const;
type Action = "feed" | "poison" | "bury";
type LogItem = { kind: "f" | "p" | "d"; who?: Address; tx?: string; text: string };

export default function Home() {
  if (!isConfigured) return <NotDeployed />;
  return <Game />;
}

function Game() {
  const { now, resync } = useNow();
  const { address, chainId, isConnected } = useAccount();
  const { switchChain } = useSwitchChain();

  const { data, refetch } = useReadContracts({
    contracts: [
      { ...pet, functionName: "status" },
      { ...pet, functionName: "svg" },
      { ...pet, functionName: "topFeeders" },
      { ...pet, functionName: "topPoisoners" },
      { ...pet, functionName: "name" },
      { ...pet, functionName: "gravestone" },
    ],
    query: { refetchInterval: 12_000 },
  });
  const status = data?.[0].result;
  const svg = data?.[1].result;
  const feeders = data?.[2].result;
  const poisoners = data?.[3].result;
  const petName = data?.[4].result;
  const grave = data?.[5].result;

  const { data: lastAction, refetch: refetchMine } = useReadContract({
    ...pet,
    functionName: "lastActionAt",
    args: [address ?? "0x0000000000000000000000000000000000000000"],
    query: { enabled: !!address },
  });

  const { writeContract, data: hash, isPending: signing, error: writeError, reset } = useWriteContract();
  const receipt = useWaitForTransactionReceipt({ hash });
  const [lastAct, setLastAct] = useState<Action | null>(null);
  const [leftAtFeed, setLeftAtFeed] = useState(0);
  const [shareText, setShareText] = useState<string | null>(null);

  const log = useActivity(() => {
    refetch();
    refetchMine();
  });

  useEffect(() => {
    if (!receipt.isSuccess) return;
    refetch();
    refetchMine();
    if (lastAct === "feed") {
      const t = new Date().toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
      const close = leftAtFeed > 0 && leftAtFeed < 6 * 3600;
      setShareText(
        `I kept The Last Pet alive at ${t}${close ? ` with ${fmtShort(leftAtFeed)} left on the clock` : ""}. ` +
          `If nobody feeds it for 24 hours, it dies for good.`,
      );
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [receipt.isSuccess]);

  const name = petName ?? "The pet";

  if (!status) {
    return (
      <main className="mood-calm">
        <Header />
        <p className="loading">Looking for the pet on the chain…</p>
      </main>
    );
  }

  const [, buried, deadline, bornAt, feeds, poisons, uniqueFeeders, uniquePoisoners, lastFeeder, closestCall] = status;
  const left = Number(deadline) - now;
  const starved = !buried && left <= 0;
  const dead = buried || starved;
  const cooldownLeft = lastAction ? Number(lastAction) + COOLDOWN - now : 0;
  const coolingDown = isConnected && cooldownLeft > 0;
  const wrongChain = isConnected && chainId !== chain.id;
  const busy = signing || receipt.isLoading;
  const age = (dead ? Number(deadline) : now) - Number(bornAt);

  const mood: Mood = dead ? "dead" : left < 3600 ? "critical" : left < 6 * 3600 ? "hungry" : left < 12 * 3600 ? "peckish" : "calm";

  const act = (fn: Action) => {
    reset();
    setShareText(null);
    setLastAct(fn);
    if (fn === "feed") setLeftAtFeed(left);
    writeContract({ ...pet, functionName: fn });
  };

  const done = receipt.isSuccess && hash;
  const doneText = lastAct === "feed" ? `Fed. ${name} has 24 hours again.` : lastAct === "poison" ? "Poisoned. One hour gone." : "Gravestone written. It stays on-chain forever.";

  return (
    <main className={`mood-${mood}`}>
      <Header>
        <WalletButton />
      </Header>

      <section className="vigil" aria-live="polite">
        <figure className="pet">
          <div className="glow" aria-hidden="true" />
          {svg && (
            // eslint-disable-next-line @next/next/no-img-element
            <img alt={dead ? `${name}'s gravestone, drawn by the contract` : `${name}, drawn by the contract from its own history`}
              src={`data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`} />
          )}
        </figure>

        {buried ? (
          <>
            <h1 className="epitaph">{name} is gone.</h1>
            <p className="caption">
              {grave && grave.cause === 2 ? (
                <>Poisoned by <Addr a={grave.killer} /> after {fmtAge(age)}. The last wallet to feed it was <Addr a={grave.lastFeeder} />.</>
              ) : (
                <>It starved after {fmtAge(age)}. The last wallet to feed it was <Addr a={lastFeeder} />.</>
              )}
            </p>
          </>
        ) : (
          <>
            <Clock seconds={Math.max(0, left)} />
            <p className="caption">
              {starved ? (
                <>{name} has starved. Nobody has written its gravestone yet.</>
              ) : (
                <>until {name} starves. Last fed by <Addr a={lastFeeder} />.</>
              )}
            </p>
          </>
        )}

        {!buried && (
          <div className="actions">
            {!isConnected ? (
              <ConnectPrompt name={name} starved={starved} />
            ) : wrongChain ? (
              <button className="act wide" onClick={() => switchChain({ chainId: chain.id })}>
                <b>Switch to {chain.name}</b>
                <span>{name} lives on {chain.name}</span>
              </button>
            ) : starved ? (
              <button className="act grave wide" disabled={busy} onClick={() => act("bury")}>
                <b>Write the gravestone</b>
                <span>Records how {name} died, for good</span>
              </button>
            ) : (
              <>
                <button className="act feed" disabled={busy || coolingDown} onClick={() => act("feed")}>
                  <b>Feed {name}</b>
                  <span>{coolingDown ? `Ready again in ${fmtShort(cooldownLeft)}` : "Back to 24 hours"}</span>
                </button>
                <button className="act poison" disabled={busy || coolingDown} onClick={() => act("poison")}>
                  <b>Poison {name}</b>
                  <span>{coolingDown ? `Ready again in ${fmtShort(cooldownLeft)}` : "One hour off the clock"}</span>
                </button>
              </>
            )}
          </div>
        )}

        <div className="feedback">
          {busy && <p className="note">{signing ? "Confirm it in your wallet." : "Sent. Waiting for the next block."}</p>}
          {writeError && <p className="note err">{friendlyError(writeError)}</p>}
          {done && !busy && (
            <p className={`note ok ok-${lastAct}`}>
              {doneText}{" "}
              {explorer && <a href={`${explorer}/tx/${hash}`} target="_blank" rel="noreferrer">View transaction</a>}
              {shareText && (
                <>
                  {" "}
                  <a target="_blank" rel="noreferrer"
                    href={`https://x.com/intent/post?text=${encodeURIComponent(shareText)}&url=${encodeURIComponent(typeof window !== "undefined" ? window.location.href : "")}`}>
                    Post that you kept it alive
                  </a>
                </>
              )}
            </p>
          )}
        </div>

        <p className="facts">
          {!buried && `${name} is ${fmtAge(age)} old. `}
          {feeds > 0 ? `${plural(uniqueFeeders, "wallet")} fed it ${plural(feeds, "time")}` : "Nobody has fed it yet"}
          {poisons > 0 ? ` and ${plural(uniquePoisoners, "wallet")} poisoned it ${plural(poisons, "time")}.` : ", and nobody has poisoned it."}
          {closestCall < 12n * 3600n && ` Its closest call was ${fmtShort(Number(closestCall))} from starving.`}
        </p>

        {isLocal && !buried && (
          <div className="devtools">
            <span>Local chain only. Skip ahead:</span>
            {[1, 6, 12, 24].map((h) => (
              <button key={h} onClick={async () => { await skipTime(h * 3600); resync(); refetch(); refetchMine(); }}>
                {h} h
              </button>
            ))}
          </div>
        )}
      </section>

      <section className="sides" aria-label="Leaderboards">
        <Side kind="keepers" title="Keepers" rows={feeders} total={feeds} wallets={uniqueFeeders} verb="feed" me={address}
          scale={Math.max(feeders?.[0]?.count ?? 0, poisoners?.[0]?.count ?? 0)} />
        <Side kind="poisoners" title="Poisoners" rows={poisoners} total={poisons} wallets={uniquePoisoners} verb="dose" me={address}
          scale={Math.max(feeders?.[0]?.count ?? 0, poisoners?.[0]?.count ?? 0)} />
      </section>

      <section className="lower">
        <div className="history">
          <h2>What happened</h2>
          {log.length === 0 ? (
            <p className="quiet">Nothing in the last few thousand blocks. New moves show up here as they land.</p>
          ) : (
            <ul>
              {log.slice(0, 12).map((l, i) => (
                <li key={i} className={`ev ev-${l.kind}`}>
                  {l.tx && explorer ? <a href={`${explorer}/tx/${l.tx}`} target="_blank" rel="noreferrer">{l.text}</a> : l.text}
                </li>
              ))}
            </ul>
          )}
        </div>
        <div className="rules">
          <h2>How it works</h2>
          <dl>
            <dt>Feed</dt>
            <dd>Sets the clock back to 24 hours and makes you the last wallet to feed it.</dd>
            <dt>Poison</dt>
            <dd>Takes an hour off. Land the dose that empties the clock and your address goes on the gravestone.</dd>
            <dt>Wait</dt>
            <dd>Each wallet can act once every 5 minutes.</dd>
            <dt>Death</dt>
            <dd>If the clock runs out, {name} dies. The contract has no owner and no revive function, so nobody can bring it back.</dd>
          </dl>
        </div>
      </section>

      <footer>
        {name} lives at{" "}
        {explorer ? <a href={`${explorer}/address/${PET_ADDRESS}`} target="_blank" rel="noreferrer">{PET_ADDRESS}</a> : PET_ADDRESS}{" "}
        on {isLocal ? "your local chain" : chain.name}.
      </footer>
    </main>
  );
}

type Mood = "calm" | "peckish" | "hungry" | "critical" | "dead";

const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? "" : "s"}`;

function fmtAge(seconds: number) {
  const d = Math.floor(seconds / 86400);
  const h = Math.floor((seconds % 86400) / 3600);
  if (d === 0) return h === 0 ? "less than an hour" : plural(h, "hour");
  return h === 0 ? plural(d, "day") : `${plural(d, "day")} and ${plural(h, "hour")}`;
}

/** 4 h 12 m, 3 m 05 s */
function fmtShort(seconds: number) {
  const s = Math.max(0, Math.floor(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  return h > 0 ? `${h}\u00a0h\u00a0${m}\u00a0m` : `${m}:${String(s % 60).padStart(2, "0")}`;
}

/** The countdown, one fixed-width cell per digit so it never jitters as it ticks. */
function Clock({ seconds }: { seconds: number }) {
  const text = fmtDuration(seconds);
  return (
    <p className="clock" role="timer" aria-label={`${Math.floor(seconds / 3600)} hours ${Math.floor((seconds % 3600) / 60)} minutes left`}>
      {text.split("").map((c, i) => (
        <span key={i} className={c === ":" ? "sep" : "dig"}>{c}</span>
      ))}
    </p>
  );
}

function ConnectPrompt({ name, starved }: { name: string; starved: boolean }) {
  const { connect, connectors } = useConnect();
  const injected = connectors.find((c) => c.id === "injected");
  const firstDev = connectors.find((c) => c.id.startsWith("dev-"));
  const target = isLocal ? firstDev : injected;
  return (
    <button className="act wide" onClick={() => target && connect({ connector: target })}>
      <b>{isLocal ? "Play as a dev wallet" : "Connect a wallet"}</b>
      <span>{starved ? "Then write its gravestone" : `Then choose: feed ${name} or poison it`}</span>
    </button>
  );
}

/** Seconds on the chain's clock, ticking locally. Corrects for a wrong system clock. */
function useNow() {
  const { data: block, refetch } = useBlock({ query: { refetchInterval: 60_000 } });
  const [offset, setOffset] = useState(0);
  const [wall, setWall] = useState(() => Math.floor(Date.now() / 1000));
  useEffect(() => {
    if (block) setOffset(Number(block.timestamp) - Math.floor(Date.now() / 1000));
  }, [block]);
  useEffect(() => {
    const id = setInterval(() => setWall(Math.floor(Date.now() / 1000)), 1000);
    return () => clearInterval(id);
  }, []);
  return { now: wall + offset, resync: refetch };
}

function WalletButton() {
  const { address, isConnected, connector } = useAccount();
  const { connect, connectors, isPending, error } = useConnect();
  const { disconnect } = useDisconnect();
  const injected = connectors.find((c) => c.id === "injected");
  const devs = connectors.filter((c) => c.id.startsWith("dev-"));

  return (
    <div className="wallet">
      {isLocal && (
        <select
          aria-label="Play as a local dev wallet"
          value={connector?.id.startsWith("dev-") ? connector.id : ""}
          onChange={(e) => {
            const c = devs.find((d) => d.id === e.target.value);
            if (c) connect({ connector: c });
          }}
        >
          <option value="" disabled>Choose a dev wallet</option>
          {devs.map((c, i) => (
            <option key={c.id} value={c.id}>Dev wallet {i + 1}</option>
          ))}
        </select>
      )}
      {isConnected ? (
        <button className="quiet-btn" onClick={() => disconnect()}>Disconnect {short(address)}</button>
      ) : (
        injected && (
          <button className="quiet-btn" disabled={isPending} onClick={() => connect({ connector: injected })}>
            {isPending ? "Connecting…" : "Connect wallet"}
          </button>
        )
      )}
      {error && <div className="wallet-err">{/provider not found/i.test(error.message) ? "No wallet extension found. Install MetaMask or Rabby." : friendlyError(error)}</div>}
    </div>
  );
}

/** Recent Fed / Poisoned / Died events: a short backfill, then new blocks as they land. */
function useActivity(onEvent: () => void) {
  const client = usePublicClient();
  const [items, setItems] = useState<LogItem[]>([]);

  const toItem = (l: { eventName: string; args: Record<string, unknown>; transactionHash: string | null }): LogItem => {
    const tx = l.transactionHash ?? undefined;
    if (l.eventName === "Fed") {
      const before = Number(l.args.secondsLeftBefore);
      return { kind: "f", tx, text: `${short(l.args.by as string)} fed it with ${fmtShort(before)} left` };
    }
    if (l.eventName === "Poisoned") return { kind: "p", tx, text: `${short(l.args.by as string)} poisoned it` };
    const how = Number(l.args.cause) === 2 ? `was poisoned by ${short(l.args.killer as string)}` : "starved";
    return { kind: "d", tx, text: `It ${how}. The gravestone names ${short(l.args.lastFeeder as string)} as its last feeder.` };
  };

  // Backfill recent history, then poll new blocks. Plain getLogs over small ranges works on
  // every public RPC; filter-based watchers silently miss events on some of them.
  useEffect(() => {
    if (!client) return;
    let stopped = false;
    let next: bigint | null = null;
    const tick = async () => {
      try {
        const latest = await client.getBlockNumber();
        const from = next ?? (latest > 5000n ? latest - 5000n : 0n);
        if (latest < from) return;
        const logs = await client.getContractEvents({ ...pet, fromBlock: from, toBlock: latest });
        next = latest + 1n;
        if (stopped || logs.length === 0) return;
        const fresh = [...logs].reverse().map((l) => toItem(l as never)); // newest first
        setItems((prev) => [...fresh, ...prev].slice(0, 40));
        onEvent();
      } catch {
        // RPC hiccup or a capped log range: try again on the next tick.
        if (next === null) next = await client.getBlockNumber().catch(() => null);
      }
    };
    tick();
    const id = setInterval(tick, 6000);
    return () => {
      stopped = true;
      clearInterval(id);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client]);

  return items;
}

function Header({ children }: { children?: React.ReactNode }) {
  return (
    <header className="top">
      <p className="brand">The Last Pet</p>
      {children}
    </header>
  );
}

function Addr({ a, you }: { a?: Address; you?: boolean }) {
  if (!a || /^0x0+$/.test(a)) return <>nobody</>;
  const label = <>{short(a)}{you && <span className="you"> (you)</span>}</>;
  if (!explorer) return <span className="addr">{label}</span>;
  return (
    <a className="addr" href={`${explorer}/address/${a}`} target="_blank" rel="noreferrer">
      {label}
    </a>
  );
}

function Side({ kind, title, rows, total, wallets, verb, me, scale }: {
  kind: "keepers" | "poisoners";
  title: string;
  rows?: readonly { who: Address; count: number }[];
  total: number;
  wallets: number;
  verb: string;
  me?: Address;
  scale: number;
}) {
  const list = useMemo(() => (rows ?? []).filter((r) => r.count > 0), [rows]);
  return (
    <div className={`side side-${kind}`}>
      <h2>{title}</h2>
      <p className="tally">{total === 0 ? "None yet." : `${plural(total, verb)} from ${plural(wallets, "wallet")}`}</p>
      {list.length > 0 && (
        <ol>
          {list.map((r) => {
            const mine = !!me && r.who.toLowerCase() === me.toLowerCase();
            return (
              <li key={r.who} className={mine ? "mine" : undefined}>
                <Addr a={r.who} you={mine} />
                <span className="bar" style={{ width: `${Math.max(6, (r.count / Math.max(scale, 1)) * 100)}%` }} aria-hidden="true" />
                <span className="count">{r.count}</span>
              </li>
            );
          })}
        </ol>
      )}
    </div>
  );
}

function NotDeployed() {
  return (
    <main className="mood-calm">
      <Header />
      <section className="vigil">
        <h1 className="epitaph">The egg hasn&rsquo;t hatched yet.</h1>
        <p className="caption">
          One pet for the whole internet, coming soon. Once it hatches, anyone can feed it or poison it, and if nobody
          feeds it for 24 hours it dies for good.
        </p>
        {/* For whoever runs this site: set NEXT_PUBLIC_PET_ADDRESS (see the README) and redeploy. */}
      </section>
    </main>
  );
}
