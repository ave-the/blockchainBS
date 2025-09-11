export const SELL_POOL_ABI = [
  "function lastId() view returns (uint256)",
  "function asks(uint256) view returns (address seller,uint256 price,uint256 remaining,bool active)",
  "function createAsk(uint256 price,uint256 amount) returns (uint256)",
  "function cancel(uint256 id)",
  "function quoteBuy(uint256 tokensWanted) view returns (uint256 totalCost,bool enough,uint256 tokensAvailable)",
  "function buyExactTokens(uint256 tokensWanted) payable"
];

export const ERC20_ABI = [
  "function decimals() view returns (uint8)",
  "function balanceOf(address) view returns (uint256)",
  "function allowance(address owner,address spender) view returns (uint256)",
  "function approve(address spender,uint256 value) returns (bool)"
];
