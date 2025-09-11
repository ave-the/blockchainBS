export const AUCTION_ABI = [
  "function lastId() view returns (uint256)",
  "function auctions(uint256) view returns (uint256 id,uint256 amountCoo,uint256 startPrice,uint256 highestBid,address highestBidder,uint64 endTime,bool active)",
  "function startAuction(uint256 amountCoo,uint256 startPrice,uint64 durationSec) returns (uint256)",
  "function bid(uint256 id) payable",
  "function finalize(uint256 id)",
  "function cancel(uint256 id)",
  "function withdraw(uint256 id)",
  "function timeLeft(uint256 id) view returns (uint256)"
];

export const ERC20_ABI = [
  "function approve(address spender,uint256 value) returns (bool)",
  "function allowance(address owner,address spender) view returns (uint256)",
  "function decimals() view returns (uint8)",
  "function balanceOf(address) view returns (uint256)"
];
