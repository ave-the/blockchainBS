// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title CO2TradingMarket
 * @dev Orderbook-basierter Handelsplatz für registrierte Organisationen
 */
contract CO2TradingMarket is Ownable {
    IERC20 public immutable co2Token;

    uint256 public offerIdCounter;

    struct Offer {
        address seller;
        uint256 amount;
        uint256 pricePerTokenWei; // Preis pro Token in Wei
        bool active;
    }

    mapping(uint256 => Offer) public offers;
    mapping(address => bool) public registeredOrgs;

    event OrgRegistered(address org);
    event OfferCreated(uint256 offerId, address indexed seller, uint256 amount, uint256 price);
    event OfferAccepted(uint256 offerId, address indexed buyer);

    constructor(address _tokenAddress, address owner_) Ownable(owner_) {
        co2Token = IERC20(_tokenAddress);
    }

    /* =============================
                Access
    ============================= */

    function registerOrg(address org) external onlyOwner {
        registeredOrgs[org] = true;
        emit OrgRegistered(org);
    }

    modifier onlyRegisteredOrg() {
        require(registeredOrgs[msg.sender], "Not registered");
        registerOrg(org1);
        registerOrg(org2);
    }

    /* =============================
                Trading
    ============================= */

    function createOffer(uint256 amount, uint256 pricePerTokenWei) external onlyRegisteredOrg {
        require(amount > 0, "Amount = 0");
        require(pricePerTokenWei > 0, "Price = 0");

        // Token muss vorher via approve() freigegeben werden
        require(co2Token.transferFrom(msg.sender, address(this), amount), "Transfer failed");

        offers[++offerIdCounter] = Offer({
            seller: msg.sender,
            amount: amount,
            pricePerTokenWei: pricePerTokenWei,
            active: true
        });

        emit OfferCreated(offerIdCounter, msg.sender, amount, pricePerTokenWei);
    }

    function acceptOffer(uint256 offerId) external payable onlyRegisteredOrg {
        Offer storage offer = offers[offerId];
        require(offer.active, "Offer inactive");

        uint256 totalPrice = offer.amount * offer.pricePerTokenWei;
        require(msg.value == totalPrice, "Wrong ETH sent");

        offer.active = false;

        // ETH an den Verkäufer
        payable(offer.seller).transfer(msg.value);

        // Token an den Käufer
        require(co2Token.transfer(msg.sender, offer.amount), "Token transfer failed");

        emit OfferAccepted(offerId, msg.sender);
    }

    /* =============================
                Admin
    ============================= */

    function withdrawStuckEther() external onlyOwner {
        payable(owner()).transfer(address(this).balance);
    }
}
