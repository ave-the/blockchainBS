import { useEffect, useMemo, useState } from "react";
import { BrowserProvider, Contract, formatUnits, parseUnits } from "ethers";
import { SELL_POOL_ABI, ERC20_ABI } from "./sellPoolAbi";

const POOL = "0xYOUR_SELL_POOL_ADDRESS";
const COO  = "0xYOUR_COO_ADDRESS"; // 18 decimals

export default function SellPool() {
  const [provider, setProvider] = useState<BrowserProvider>();
  const [account, setAccount] = useState<string>();
  const [price, setPrice] = useState("0.5");    // AVAX per 1 COO (example)
  const [amount, setAmount] = useState("10");   // COO to sell
  const [buyAmount, setBuyAmount] = useState("1"); // COO to buy
  const [quote, setQuote] = useState<{cost:string,enough:boolean,available:string}|null>(null);
  const [asks, setAsks] = useState<any[]>([]);

  useEffect(() => {
    if ((window as any).ethereum) setProvider(new BrowserProvider((window as any).ethereum));
  }, []);

  const signerP = useMemo(async () => provider?.getSigner(), [provider]);

  const connect = async () => {
    if (!provider) return;
    const accs = await provider.send("eth_requestAccounts", []);
    setAccount(accs[0]);
  };

  const loadAsks = async () => {
    const s = await signerP; if (!s) return;
    const pool = new Contract(POOL, SELL_POOL_ABI, s);
    const lid: bigint = await pool.lastId();

    const items:any[] = [];
    for (let i = 1; i <= Number(lid); i++) {
      const a = await pool.asks(i);
      if (a.active && a.remaining > 0n) {
        items.push({ id:i, seller:a.seller, price:a.price, remaining:a.remaining });
      }
    }
    // sort cheapest first
    items.sort((a,b)=> (a.price < b.price ? -1 : a.price > b.price ? 1 : 0));
    setAsks(items);
  };

  const createAsk = async () => {
    const s = await signerP; if (!s || !account) return;
    const pool = new Contract(POOL, SELL_POOL_ABI, s);
    const coo  = new Contract(COO, ERC20_ABI, s);
    const amt  = parseUnits(amount, 18);
    const pWei = parseUnits(price, 18); // AVAX per 1e18 COO

    const allowance = await coo.allowance(account, POOL);
    if (allowance < amt) await (await coo.approve(POOL, amt)).wait();

    await (await pool.createAsk(pWei, amt)).wait();
    setAmount("0");
    await loadAsks();
  };

  const getQuote = async () => {
    const s = await signerP; if (!s) return;
    const pool = new Contract(POOL, SELL_POOL_ABI, s);
    const amt = parseUnits(buyAmount, 18);
    const [cost, enough, available] = await pool.quoteBuy(amt);
    setQuote({
      cost: formatUnits(cost, 18),
      enough,
      available: formatUnits(available, 18)
    });
  };

  const buyExact = async () => {
    const s = await signerP; if (!s) return;
    const pool = new Contract(POOL, SELL_POOL_ABI, s);
    const amt = parseUnits(buyAmount, 18);
    const [cost, enough] = await pool.quoteBuy(amt);
    if (!enough) {
      alert("Not enough COO available right now.");
      return;
    }
    await (await pool.buyExactTokens(amt, { value: cost })).wait();
    await loadAsks();
    await getQuote();
  };

  const cancelAsk = async (id:number) => {
    const s = await signerP; if (!s) return;
    const pool = new Contract(POOL, SELL_POOL_ABI, s);
    await (await pool.cancel(id)).wait();
    await loadAsks();
  };

  useEffect(() => { if (provider) loadAsks(); }, [provider]);

  return (
    <div style={{ maxWidth: 880, margin: "24px auto", padding: 16, border: "1px solid #444", borderRadius: 12 }}>
      <h2>COO Sell Pool (Fuji)</h2>
      {!account ? <button onClick={connect}>Connect Wallet</button> : <p>Account: {account}</p>}

      <div style={{ display: "grid", gap: 12, gridTemplateColumns: "1fr 1fr" }}>
        <div style={{ border: "1px solid #333", borderRadius: 8, padding: 12 }}>
          <h3>Create Sell Position</h3>
          <div>Price (AVAX / COO): <input value={price} onChange={e=>setPrice(e.target.value)} /></div>
          <div>Amount COO: <input value={amount} onChange={e=>setAmount(e.target.value)} /></div>
          <button onClick={createAsk}>Create Ask</button>
          <p style={{fontSize:12,opacity:.8}}>You’ll escrow COO into the pool at your fixed price.</p>
        </div>
        <div style={{ border: "1px solid #333", borderRadius: 8, padding: 12 }}>
          <h3>Buy COO (best price first)</h3>
          <div>Amount COO wanted: <input value={buyAmount} onChange={e=>setBuyAmount(e.target.value)} /></div>
          <div style={{display:"flex", gap:8, marginTop:8}}>
            <button onClick={getQuote}>Quote</button>
            <button onClick={buyExact}>Buy</button>
          </div>
          {quote && (
            <p style={{marginTop:8}}>
              Cost: <b>{quote.cost} AVAX</b> &nbsp;|&nbsp;
              Available: {quote.available} COO &nbsp;|&nbsp;
              {quote.enough ? "Enough liquidity" : "Not enough liquidity"}
            </p>
          )}
        </div>
      </div>

      <hr style={{ margin: "16px 0" }} />
      <h3>Open Positions</h3>
      <div style={{ display:"grid", gap:8 }}>
        {asks.map(a => (
          <div key={a.id} style={{ border:"1px solid #333", borderRadius:8, padding:10 }}>
            <div><b>ID:</b> {a.id} &nbsp; <b>Seller:</b> {a.seller}</div>
            <div><b>Price:</b> {formatUnits(a.price, 18)} AVAX / COO</div>
            <div><b>Remaining:</b> {formatUnits(a.remaining, 18)} COO</div>
            {account?.toLowerCase() === a.seller.toLowerCase() && (
              <button onClick={()=>cancelAsk(a.id)} style={{marginTop:6}}>Cancel</button>
            )}
          </div>
        ))}
        {asks.length === 0 && <p>No open positions.</p>}
      </div>
    </div>
  );
}
