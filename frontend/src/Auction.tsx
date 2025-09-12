import { useEffect, useMemo, useState } from "react";
import { BrowserProvider, Contract, formatUnits, parseUnits } from "ethers";
import { AUCTION_ABI, ERC20_ABI } from "./auctionAbi";

const AUCTION = "0xYOUR_AUCTION_ADDRESS";
const COO     = "0xYOUR_COO_ADDRESS";
const OWNER   = "0xOWNER_ADDRESS";

export default function Auction() {
  const [provider, setProvider] = useState<BrowserProvider>();
  const [account, setAccount] = useState<string>();
  const [auctions, setAuctions] = useState<any[]>([]);

  const [amount, setAmount] = useState("50");
  const [startPrice, setStartPrice] = useState("1");
  const [duration, setDuration] = useState("3600");

  useEffect(() => {
    if ((window as any).ethereum) setProvider(new BrowserProvider((window as any).ethereum));
  }, []);

  const signerP = useMemo(async () => provider?.getSigner(), [provider]);

  const connect = async () => {
    if (!provider) return;
    const accs = await provider.send("eth_requestAccounts", []);
    setAccount(accs[0]);
  };

  const refresh = async () => {
    const s = await signerP; if (!s) return;
    const auct = new Contract(AUCTION, AUCTION_ABI, s);
    const lid: bigint = await auct.lastId();
    const rows:any[] = [];
    const now = Math.floor(Date.now()/1000);
    for (let i = Number(lid); i >= 1 && rows.length < 50; i--) {
      const a = await auct.auctions(i);
      if (a.active || Number(a.endTime) + 24*3600 > now) {
        rows.push({ id:a.id, amountCoo:a.amountCoo, startPrice:a.startPrice, highestBid:a.highestBid,
          highestBidder:a.highestBidder, endTime:a.endTime, active:a.active });
      }
    }
    setAuctions(rows);
  };

  // API call to backend
  const notifyBackend = async (auctionId: number) => {
    try {
      await fetch("/api/auctionCreated", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ id: auctionId, creator: account })
      });
    } catch (err) {
      console.error("API call failed:", err);
    }
  };

  const startAuction = async () => {
    const s = await signerP; if (!s || !account) return;
    const auct = new Contract(AUCTION, AUCTION_ABI, s);
    const coo  = new Contract(COO, ERC20_ABI, s);
    const amt = parseUnits(amount, 18);
    const sp  = parseUnits(startPrice, 18);

    const allowance = await coo.allowance(account, AUCTION);
    if (allowance < amt) await (await coo.approve(AUCTION, amt)).wait();

    const tx = await auct.startAuction(amt, sp, BigInt(parseInt(duration)));
    await tx.wait();

    const lid: bigint = await auct.lastId();
    await notifyBackend(Number(lid));

    await refresh();
  };

  const placeBid = async (id:number, bidAvaxStr:string) => {
    const s = await signerP; if (!s) return;
    const auct = new Contract(AUCTION, AUCTION_ABI, s);
    const v = parseUnits(bidAvaxStr || "0", 18);
    await (await auct.bid(id, { value: v })).wait();
    await refresh();
  };

  const finalize = async (id:number) => {
    const s = await signerP; if (!s) return;
    const auct = new Contract(AUCTION, AUCTION_ABI, s);
    await (await auct.finalize(id)).wait();
    await refresh();
  };

  const cancel = async (id:number) => {
    const s = await signerP; if (!s) return;
    const auct = new Contract(AUCTION, AUCTION_ABI, s);
    await (await auct.cancel(id)).wait();
    await refresh();
  };

  const withdraw = async (id:number) => {
    const s = await signerP; if (!s) return;
    const auct = new Contract(AUCTION, AUCTION_ABI, s);
    await (await auct.withdraw(id)).wait();
    await refresh();
  };

  useEffect(() => { if (provider) refresh(); }, [provider]);

  return (
    <div style={{ maxWidth: 900, margin: "24px auto", padding: 16, border: "1px solid #444", borderRadius: 12 }}>
      <h2>COO Auctions (Fuji)</h2>
      {!account ? <button onClick={connect}>Connect Wallet</button> : <p>Account: {account}</p>}

      <div style={{ border: "1px solid #333", borderRadius: 8, padding: 12, marginTop: 12 }}>
        <h3>Start Auction (Owner only)</h3>
        <div>Amount COO (lot): <input value={amount} onChange={e=>setAmount(e.target.value)} /></div>
        <div>Starting Price (AVAX): <input value={startPrice} onChange={e=>setStartPrice(e.target.value)} /></div>
        <div>Duration (seconds): <input value={duration} onChange={e=>setDuration(e.target.value)} /></div>
        <button onClick={startAuction} disabled={!!OWNER && account?.toLowerCase() !== OWNER.toLowerCase()}>
          Start Auction
        </button>
        {OWNER && account && account.toLowerCase() !== OWNER.toLowerCase() && (
          <p style={{fontSize:12,opacity:.8}}>Only owner {OWNER} can start auctions.</p>
        )}
      </div>

      <hr style={{ margin: "16px 0" }} />

      <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
        <b>Active & recent auctions</b>
        <button onClick={refresh}>Refresh</button>
      </div>

      <div style={{ display: "grid", gap: 10, marginTop: 10 }}>
        {auctions.map((a:any) => {
          const endsIn = Math.max(0, Number(a.endTime) - Math.floor(Date.now()/1000));
          return (
            <div key={a.id} style={{ border:"1px solid #333", borderRadius:8, padding:10 }}>
              <div><b>ID:</b> {String(a.id)}</div>
              <div><b>Amount COO:</b> {formatUnits(a.amountCoo, 18)}</div>
              <div><b>Start Price:</b> {formatUnits(a.startPrice, 18)} AVAX</div>
              <div><b>Highest Bid:</b> {formatUnits(a.highestBid, 18)} AVAX</div>
              <div><b>Highest Bidder:</b> {a.highestBidder}</div>
              <div><b>Ends In:</b> {endsIn}s {a.active ? "" : "(inactive)"}</div>

              <div style={{ display:"flex", gap:8, marginTop:8, flexWrap:"wrap" }}>
                <BidInline onBid={(amt)=>placeBid(Number(a.id), amt)} />
                <button onClick={() => withdraw(Number(a.id))}>Withdraw (if outbid)</button>
                <button onClick={() => finalize(Number(a.id))}>Finalize (after end)</button>
                {account?.toLowerCase() === OWNER.toLowerCase() && a.highestBid === 0n && a.active && (
                  <button onClick={() => cancel(Number(a.id))}>Cancel (no bids)</button>
                )}
              </div>
            </div>
          );
        })}
        {auctions.length === 0 && <p>No auctions yet.</p>}
      </div>
    </div>
  );
}

function BidInline({ onBid }: { onBid: (amountAvaxStr: string) => void }) {
  const [val, setVal] = useState("");
  return (
    <div style={{ display:"flex", alignItems:"center", gap:6 }}>
      <input placeholder="Your bid (AVAX)" value={val} onChange={e=>setVal(e.target.value)} />
      <button onClick={()=>onBid(val || "0")}>Bid</button>
    </div>
  );
}
