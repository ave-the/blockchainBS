// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title COO English Auction (owner starts, anyone can bid; AVAX bids for a COO lot)
/// @notice Starting price is the minimum opening bid for the whole lot.
/// @dev COO assumed 18 decimals. Bids in AVAX (wei).
contract AuctionC is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct Auction {
        uint256 id;
        uint256 amountCoo;        // total COO in this lot (18 decimals)
        uint256 startPrice;       // min opening bid (wei)
        uint256 highestBid;       // current bid (wei)
        address payable highestBidder;
        uint64  endTime;          // unix seconds
        bool    active;
    }

    IERC20 public immutable coo;
    uint256 public lastId;

    mapping(uint256 => Auction) public auctions;
    // Pull payment refunds for outbid bidders: auctionId => bidder => amount
    mapping(uint256 => mapping(address => uint256)) public pendingReturns;

    event AuctionStarted(uint256 indexed id, uint256 amountCoo, uint256 startPrice, uint64 endTime);
    event BidPlaced(uint256 indexed id, address indexed bidder, uint256 amount);
    event Withdrawn(uint256 indexed id, address indexed bidder, uint256 amount);
    event Finalized(uint256 indexed id, address winner, uint256 highestBid);
    event Cancelled(uint256 indexed id);

    constructor(address initialOwner, address _tokenAddress) Ownable(initialOwner) {
        coo = IERC20(_tokenAddress);
    }

    /// @notice Owner starts an auction and escrows the COO lot into the contract.
    /// @param amountCoo  Total COO to sell (18 decimals)
    /// @param startPrice Minimum opening bid (wei)
    /// @param durationSec Auction duration in seconds (e.g., 1 hour = 3600)
    function startAuction(uint256 amountCoo, uint256 startPrice, uint64 durationSec)
        external
        onlyOwner
        nonReentrant
        returns (uint256 id)
    {
        require(amountCoo > 0, "amount=0");
        require(durationSec >= 60, "duration too short");

        // Pull COO from owner into escrow
        coo.safeTransferFrom(msg.sender, address(this), amountCoo);

        id = ++lastId;
        auctions[id] = Auction({
            id: id,
            amountCoo: amountCoo,
            startPrice: startPrice,
            highestBid: 0,
            highestBidder: payable(address(0)),
            endTime: uint64(block.timestamp) + durationSec,
            active: true
        });

        emit AuctionStarted(id, amountCoo, startPrice, auctions[id].endTime);
    }

    /// @notice Place a bid in AVAX. Must be greater than current highest (and >= startPrice if first bid).
    function bid(uint256 id) external payable nonReentrant {
        Auction storage a = auctions[id];
        require(a.active, "inactive");
        require(block.timestamp < a.endTime, "ended");

        uint256 min = a.highestBid == 0 ? a.startPrice : (a.highestBid + 1); // > highest; simple 1 wei tick
        require(msg.value >= min, "bid too low");

        if (a.highestBidder != address(0)) {
            // Store refund for previous highest bidder (pull pattern)
            pendingReturns[id][a.highestBidder] += a.highestBid;
        }

        a.highestBid = msg.value;
        a.highestBidder = payable(msg.sender);

        emit BidPlaced(id, msg.sender, msg.value);
    }

    /// @notice Withdraw your outbid funds for a given auction.
    function withdraw(uint256 id) external nonReentrant {
        uint256 amt = pendingReturns[id][msg.sender];
        require(amt > 0, "nothing to withdraw");
        pendingReturns[id][msg.sender] = 0;
        (bool ok, ) = payable(msg.sender).call{value: amt}("");
        require(ok, "withdraw failed");
        emit Withdrawn(id, msg.sender, amt);
    }

    /// @notice Finalize after the auction ends. Anyone can call.
    /// - If there is a winner: send COO to winner, AVAX to owner.
    /// - If no bids: return COO to owner.
    function finalize(uint256 id) external nonReentrant {
        Auction storage a = auctions[id];
        require(a.active, "inactive");
        require(block.timestamp >= a.endTime, "not ended");

        a.active = false;

        if (a.highestBidder == address(0)) {
            // No bids → return COO to owner
            coo.safeTransfer(owner(), a.amountCoo);
            emit Finalized(id, address(0), 0);
            return;
        }

        // Transfer COO to winner
        coo.safeTransfer(a.highestBidder, a.amountCoo);
        // Pay owner
        (bool ok, ) = payable(owner()).call{value: a.highestBid}("");
        require(ok, "owner payout failed");

        emit Finalized(id, a.highestBidder, a.highestBid);
    }

    /// @notice Owner can cancel BEFORE any bids arrive; returns COO to owner.
    function cancel(uint256 id) external onlyOwner nonReentrant {
        Auction storage a = auctions[id];
        require(a.active, "inactive");
        require(a.highestBidder == address(0), "already has bids");
        a.active = false;
        coo.safeTransfer(owner(), a.amountCoo);
        emit Cancelled(id);
    }

    // helper views
    function isActive(uint256 id) external view returns (bool) { return auctions[id].active; }
    function timeLeft(uint256 id) external view returns (uint256) {
        Auction storage a = auctions[id];
        if (!a.active || block.timestamp >= a.endTime) return 0;
        return a.endTime - block.timestamp;
    }

    receive() external payable {}
}