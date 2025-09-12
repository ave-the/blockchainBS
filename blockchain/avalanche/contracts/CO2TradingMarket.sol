// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title COO Sell Pool (only asks): Sellers escrow COO at a fixed price; buyers get best price first.
/// @notice Price is AVAX (wei) per 1e18 COO. Assumes COO has 18 decimals.
contract Co2TradingMarket is ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct Ask {
        address payable seller;
        uint256 price;      // AVAX per 1e18 COO (wei)
        uint256 remaining;  // COO remaining (18 decimals)
        bool active;
    }

    constructor (address _token){
        coo = IERC20(_token);
    }

    IERC20 public immutable coo;
    uint256 public lastId;
    mapping(uint256 => Ask) public asks;

    event AskCreated(uint256 indexed id, address indexed seller, uint256 price, uint256 amount);
    event AskFilled(uint256 indexed id, address indexed buyer, uint256 tokenAmount, uint256 avaxPaid);
    event AskCancelled(uint256 indexed id, uint256 tokenReturned);

    /// @notice Create a sell position ("ask"): escrow amount COO at fixed price.
    /// @param price AVAX per 1e18 COO (wei)
    /// @param amount COO amount (18 decimals)
    function createAsk(uint256 price, uint256 amount) external nonReentrant returns (uint256 id) {
        require(price > 0, "price=0");
        require(amount > 0, "amount=0");

        // Pull COO into escrow
        coo.safeTransferFrom(msg.sender, address(this), amount);

        id = ++lastId;
        asks[id] = Ask({
            seller: payable(msg.sender),
            price: price,
            remaining: amount,
            active: true
        });

        emit AskCreated(id, msg.sender, price, amount);
    }

    /// @notice Cancel your own ask; returns remaining COO.
    function cancel(uint256 id) external nonReentrant {
        Ask storage a = asks[id];
        require(a.active, "inactive");
        require(a.seller == msg.sender, "not seller");

        a.active = false;
        uint256 rem = a.remaining;
        a.remaining = 0;
        if (rem > 0) coo.safeTransfer(msg.sender, rem);

        emit AskCancelled(id, rem);
    }

    /// @notice View quote: total AVAX to buy exactly tokensWanted COO, best-price-first.
    /// @return totalCost total AVAX required
    /// @return enough whether full amount can be filled
    /// @return tokensAvailable how many COO are actually available (<= tokensWanted)
    function quoteBuy(uint256 tokensWanted) external view returns (uint256 totalCost, bool enough, uint256 tokensAvailable) {
        (totalCost, tokensAvailable) = _simulateFill(tokensWanted);
        enough = (tokensAvailable == tokensWanted);
    }

    /// @notice Buy exactly tokensWanted COO, paying the sum over the cheapest asks.
    /// Reverts if not enough liquidity or wrong AVAX sent.
    function buyExactTokens(uint256 tokensWanted) external payable nonReentrant {
        require(tokensWanted > 0, "amount=0");

        (uint256 totalCost, uint256 canFill) = _simulateFill(tokensWanted);
        require(canFill == tokensWanted, "not enough liquidity");
        require(msg.value == totalCost, "wrong AVAX sent");

        uint256 remainingToFill = tokensWanted;
        while (remainingToFill > 0) {
            uint256 id = _cheapestActiveAskId();
            // should exist because _simulateFill succeeded
            Ask storage a = asks[id];

            uint256 take = a.remaining < remainingToFill ? a.remaining : remainingToFill;
            uint256 pay = (take * a.price) / 1e18;

            a.remaining -= take;
            if (a.remaining == 0) a.active = false;

            // Transfer COO to buyer
            coo.safeTransfer(msg.sender, take);
            // Pay seller
            (bool ok, ) = a.seller.call{ value: pay }("");
            require(ok, "AVAX xfer fail");

            emit AskFilled(id, msg.sender, take, pay);

            remainingToFill -= take;
        }
    }

    // ---------------- internal helpers ----------------

    function _simulateFill(uint256 tokensWanted) internal view returns (uint256 totalCost, uint256 tokensFilled) {
        uint256 remaining = tokensWanted;
        // We repeatedly pick the cheapest active ask (O(n^2) worst-case; fine for small N).
        // For production scale, index by price or keep a heap/skip list off-chain.
        // This is a view calc, so gas here doesn't matter.
        bool[] memory used = new bool[](lastId + 1);

        while (remaining > 0) {
            (uint256 id, Ask memory best) = _cheapestActiveAskView(used);
            if (id == 0) break; // no more liquidity

            uint256 take = best.remaining < remaining ? best.remaining : remaining;
            totalCost += (take * best.price) / 1e18;
            tokensFilled += take;
            remaining -= take;
            used[id] = true; // mark consumed so we don't pick it again in this simulation
        }
    }

    function _cheapestActiveAskView(bool[] memory used) internal view returns (uint256 id, Ask memory best) {
        uint256 bestPrice = type(uint256).max;
        for (uint256 i = 1; i <= lastId; i++) {
            if (used[i]) continue;
            Ask storage a = asks[i];
            if (a.active && a.remaining > 0 && a.price < bestPrice) {
                bestPrice = a.price;
                id = i;
                best = a;
            }
        }
        // if none found, id stays 0
    }

    function _cheapestActiveAskId() internal view returns (uint256 id) {
        uint256 bestPrice = type(uint256).max;
        for (uint256 i = 1; i <= lastId; i++) {
            Ask storage a = asks[i];
            if (a.active && a.remaining > 0 && a.price < bestPrice) {
                bestPrice = a.price;
                id = i;
            }
        }
    }

    receive() external payable {}
}