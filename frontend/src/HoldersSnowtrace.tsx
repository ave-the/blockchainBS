// src/HoldersSnowtrace.tsx
import { useEffect, useMemo, useState } from "react";
import { BrowserProvider, Contract, formatUnits } from "ethers";

/** ==== INLINE CONFIG (edit these) ==== */
const CHAIN_ID = "43113"; // "43113" = Fuji, "43114" = Avalanche mainnet
const COO = "0xYOUR_COO_TOKEN_ON_FUJI"; // <-- set after deploy
// Snowtrace API base (no API key needed for basic paging)
const API_BASE =
  CHAIN_ID === "43113"
    ? "https://api-testnet.snowtrace.io/api"
    : "https://api.routescan.io/v2/network/mainnet/evm/43114/etherscan/api";
/** ==================================== */

// Optional: to compute % of supply
const ERC20_ABI = [
  "function decimals() view returns (uint8)",
  "function totalSupply() view returns (uint256)"
];

type HolderRow = { address: string; raw: string };

export default function HoldersSnowtrace() {
  const [rows, setRows] = useState<HolderRow[]>([]);
  const [loading, setLoading] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  const [decimals, setDecimals] = useState<number>(18);
  const [totalSupply, setTotalSupply] = useState<bigint | null>(null);

  const [provider, setProvider] = useState<BrowserProvider | null>(null);
  useEffect(() => {
    if ((window as any).ethereum) setProvider(new BrowserProvider((window as any).ethereum));
  }, []);

  const loadTokenMeta = useMemo(
    () => async () => {
      try {
        if (!COO || !provider) return;
        const signerOrProv = await provider.getSigner().catch(() => provider);
        const erc = new Contract(COO, ERC20_ABI, signerOrProv);
        const dec = await erc.decimals().catch(() => 18);
        setDecimals(Number(dec));
        const ts = await erc.totalSupply().catch(() => null);
        if (ts) setTotalSupply(ts as bigint);
      } catch { /* ignore */ }
    },
    [provider]
  );

  const fetchAll = async () => {
    try {
      if (!COO) {
        setErr("COO address not set.");
        return;
      }
      setErr(null);
      setLoading(true);

      const pageSize = 100;
      const acc: HolderRow[] = [];

      for (let page = 1; page <= 500; page++) {
        const url =
          `${API_BASE}?module=token&action=tokenholderlist` +
          `&contractaddress=${COO}&page=${page}&offset=${pageSize}`;

        const r = await fetch(url, { cache: "no-store" });
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        const j = await r.json();

        if (!j || j.status !== "1" || !Array.isArray(j.result) || j.result.length === 0) break;

        for (const it of j.result) {
          const addr =
            it.HolderAddress || it.TokenHolderAddress || it.address || it.holderAddress;
          const bal =
            it.TokenHolderQuantity || it.balance || it.Balance || it.tokenHolderQuantity || "0";
          if (addr) acc.push({ address: addr, raw: String(bal) });
        }

        if (j.result.length < pageSize) break;
        await new Promise(res => setTimeout(res, 250)); // gentle throttle
      }

      const cleaned = acc
        .filter(r => {
          try { return BigInt(r.raw) > 0n; } catch { return false; }
        })
        .sort((a, b) => {
          const A = BigInt(a.raw), B = BigInt(b.raw);
          return A === B ? 0 : A > B ? -1 : 1;
        });

      setRows(cleaned);
    } catch (e: any) {
      setErr(e?.message || String(e));
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => { fetchAll(); }, []);
  useEffect(() => { loadTokenMeta(); }, [loadTokenMeta]);

  const fmt = (raw: string) => {
    try { return formatUnits(BigInt(raw), decimals); } catch { return "0"; }
  };

  const pct = (raw: string) => {
    if (!totalSupply) return "";
    try {
      const num = Number(formatUnits(BigInt(raw), decimals));
      const den = Number(formatUnits(totalSupply, decimals));
      if (!den) return "";
      return ` (${(num * 100 / den).toFixed(4)}%)`;
    } catch { return ""; }
  };

  return (
    <div style={{ maxWidth: 1000, margin: "24px auto", padding: 16, border: "1px solid #444", borderRadius: 12 }}>
      <h2>COO Holders (Snowtrace API)</h2>
      <div style={{ fontSize: 12, opacity: 0.8, marginBottom: 8 }}>
        Chain: {CHAIN_ID} · Token: {COO}
      </div>

      <div style={{ display: "flex", gap: 8, alignItems: "center", marginBottom: 12 }}>
        <button onClick={fetchAll} disabled={loading}>{loading ? "Loading..." : "Refresh"}</button>
        {err && <span style={{ color: "tomato" }}>Error: {err}</span>}
        {!!totalSupply && (
          <span style={{ marginLeft: "auto", fontSize: 12, opacity: 0.8 }}>
            Total Supply: {formatUnits(totalSupply, decimals)}
          </span>
        )}
      </div>

      <div style={{ display: "grid", gridTemplateColumns: "70px 1fr 1fr", gap: 8 }}>
        <div><b>#</b></div>
        <div><b>Address</b></div>
        <div><b>Balance (COO)</b></div>

        {rows.map((r, i) => (
          <Row key={r.address} idx={i + 1} address={r.address} balance={`${fmt(r.raw)}${pct(r.raw)}`} />
        ))}

        {!loading && rows.length === 0 && (
          <div style={{ gridColumn: "1 / -1", marginTop: 8 }}>
            No holders found yet (or token not set).
          </div>
        )}
      </div>
    </div>
  );
}

function Row({ idx, address, balance }: { idx: number; address: string; balance: string }) {
  const short = `${address.slice(0, 6)}…${address.slice(-4)}`;
  return (
    <>
      <div>{idx}</div>
      <div title={address}>{short}</div>
      <div>{balance}</div>
    </>
  );
}
