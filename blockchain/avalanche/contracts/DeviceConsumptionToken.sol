// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.4.0
pragma solidity ^0.8.27;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
 
 /* Beschreibung */


“Owner defines how many tokens are minted and burned”
Use mint(...), batchMint(...) and ownerBurnFrom(...). (Holders can still burn their own via burn(...) / burnFrom(...).)

“Distribute tokens to different accounts”
Use batchTransfer(...) for per-recipient amounts or airdropEqual(...) for a fixed amount per address. These move tokens from the owner’s balance—so mint first (to owner) if needed.

Quick usage examples

Mint 1,000 to owner, then airdrop 10 each to 50 recipients:

mint(owner, 1000e18)

airdropEqual(recipients, 10e18)

Mint directly to recipients:

batchMint([addr1, addr2], [100e18, 250e18])

Burn 500 from a specific account:

ownerBurnFrom(user, 500e18)


contract DeviceConsumptionToken is ERC20, ERC20Burnable, Ownable, ERC20Permit {
    event BatchMint(address indexed by, address[] to, uint256[] amounts);
    event BatchTransfer(address indexed by, address[] to, uint256[] amounts);
    event OwnerBurn(address indexed by, address indexed from, uint256 amount);

    constructor(address initialOwner)
        ERC20("CO2 Certificat", "COO")
        Ownable(initialOwner)
        ERC20Permit("CO2 Certificat")
    {}

    /* =========================
                MINT
       ========================= */

    /// @notice Mint tokens to a single address.
    function mint(address to, uint256 amount) public onlyOwner {
        _mint(to, amount);
    }

    /// @notice Mint tokens to many addresses in one call.
    function batchMint(address[] calldata to, uint256[] calldata amounts) external onlyOwner {
        uint256 len = to.length;
        require(len == amounts.length, "Length mismatch");
        for (uint256 i = 0; i < len; i++) {
            _mint(to[i], amounts[i]);
        }
        emit BatchMint(msg.sender, to, amounts);
    }

    /* =========================
                BURN
       ========================= */

    /// @notice Owner can burn tokens from any address (e.g., for clawback of CO2 certificates).
    /// @dev Uses internal _burn, so no allowance is required.
    function ownerBurnFrom(address from, uint256 amount) external onlyOwner {
        _burn(from, amount);
        emit OwnerBurn(msg.sender, from, amount);
    }

    /* =========================
             DISTRIBUTE
       ========================= */

    /// @notice Distribute differing amounts from the owner's balance to many addresses.
    /// @dev Requires the owner to hold at least the sum of amounts.
    function batchTransfer(address[] calldata to, uint256[] calldata amounts) external onlyOwner {
        uint256 len = to.length;
        require(len == amounts.length, "Length mismatch");

        address sender = owner();
        for (uint256 i = 0; i < len; i++) {
            _transfer(sender, to[i], amounts[i]);
        }
        emit BatchTransfer(msg.sender, to, amounts);
    }

    /// @notice Distribute the same amount to each recipient from the owner's balance.
    function airdropEqual(address[] calldata to, uint256 amountEach) external onlyOwner {
        address sender = owner();
        for (uint256 i = 0; i < to.length; i++) {
            _transfer(sender, to[i], amountEach);
        }

        // Build a small amounts array for the event (optional clarity)
        uint256[] memory amounts = new uint256[](to.length);
        for (uint256 i = 0; i < to.length; i++) amounts[i] = amountEach;
        emit BatchTransfer(msg.sender, to, amounts);
    }
}