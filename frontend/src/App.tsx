import { useState } from "react";
import SellPool from "./SellPool";
import Auction from "./Auction";
import HoldersSnowtrace from "./HoldersSnowtrace";

export default function App() {
  const [tab, setTab] = useState<"pool"|"auction"|"holders">("pool");
  return (
    <div style={{ padding: 16 }}>
      <div style={{ display:"flex", gap:8, marginBottom:12 }}>
        <button onClick={()=>setTab("pool")}    disabled={tab==="pool"}>Sell Pool</button>
        <button onClick={()=>setTab("auction")} disabled={tab==="auction"}>Auctions</button>
        <button onClick={()=>setTab("holders")} disabled={tab==="holders"}>Holders</button>
      </div>
      {tab === "pool" ? <SellPool /> : tab === "auction" ? <Auction /> : <HoldersSnowtrace />}
    </div>
  );
}
