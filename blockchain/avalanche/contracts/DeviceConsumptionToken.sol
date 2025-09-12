// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.4.0
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title CO2 Certificate Token with Advanced Distribution Logic
 * @dev ERC20 Token that represents CO2 emission rights with sophisticated distribution
 * mechanisms based on previous year's performance.
 */
contract DeviceConsumptionToken is ERC20, ERC20Burnable, Ownable, ERC20Permit {
    event BatchMint(address indexed by, address[] to, uint256[] amounts);
    event BatchTransfer(address indexed by, address[] to, uint256[] amounts);
    event OwnerBurn(address indexed by, address indexed from, uint256 amount);
    event EmissionsReported(address indexed company, uint256 emissions, uint256 tokensBurned);
    event NewFiscalYear(uint256 year, uint256 totalSupply);
    event TokensAuctioned(address indexed buyer, uint256 amount, uint256 price);
    event TokensTraded(address indexed from, address indexed to, uint256 amount);
    // New event for batch emissions reporting
    event BatchEmissionsReported(address indexed by, uint256 totalRecords, uint256 totalTokensBurned);

    // Oracle address that can report emissions data
    address public oracleAddress;
    
    // Mapping to track company performance (surplus from previous year)
    mapping(address => uint256) public surpluses;
    
    // Mapping to track last emission report per company
    mapping(address => uint256) public lastReportedEmissions;
    
    // Current annual total supply
    uint256 public annualTotalSupply;
    
    // Initial annual total supply
    uint256 public constant INITIAL_TOTAL_SUPPLY = 3000 * 10**18;
    
    // Current fiscal year (1 = first year)
    uint256 public fiscalYear = 1;
    
    // Timestamp when the contract was deployed
    uint256 public immutable deploymentTime;
    
    // Duration of a fiscal year in seconds (1 year = 365 days)
    uint256 public constant FISCAL_YEAR_DURATION = 365 days;
    
    // Fixed price for token auctions (in wei)
    uint256 public fixedTokenPrice = 0.01 ether;
    
    // Address where auction funds are sent
    address payable public treasury;
    
    // Track which companies have received their allocation for the current year
    mapping(uint256 => mapping(address => bool)) public hasReceivedAnnualAllocation;

    // Structure for emission records
    struct EmissionRecord {
        string id;
        uint256 emissions;
        uint256 year;
    }

    constructor(address initialOwner, address _oracleAddress, address payable _treasury)
        ERC20("CO2 Certificat", "COO")
        Ownable(initialOwner)
        ERC20Permit("CO2 Certificat")
    {
        oracleAddress = _oracleAddress;
        treasury = _treasury;
        annualTotalSupply = INITIAL_TOTAL_SUPPLY;
        deploymentTime = block.timestamp;
    }

    /* =========================
         FISCAL YEAR MANAGEMENT
       ========================= */

    /// @notice Check if a new fiscal year should start
    function checkAndUpdateFiscalYear() public {
        uint256 yearsPassed = (block.timestamp - deploymentTime) / FISCAL_YEAR_DURATION;
        
        if (yearsPassed >= fiscalYear) {
            // We're in a new fiscal year
            fiscalYear = yearsPassed + 1;
            
            // Reduce total supply by 10% each year
            annualTotalSupply = (annualTotalSupply * 90) / 100;
            
            emit NewFiscalYear(fiscalYear, annualTotalSupply);
        }
    }

    /* =========================
         TOKEN DISTRIBUTION LOGIC
       ========================= */

    /// @notice Distribute tokens according to the new rules (60% to positive companies, 30% auction, 10% trading)
    function distributeAnnualTokens(address[] calldata positiveCompanies) external onlyOwner {
        checkAndUpdateFiscalYear();
        
        require(fiscalYear > 1, "First year uses initial distribution");
        
        uint256 totalToDistribute = annualTotalSupply;
        uint256 forPositiveCompanies = (totalToDistribute * 60) / 100;
        uint256 forAuction = (totalToDistribute * 30) / 100;
        uint256 forTrading = totalToDistribute - forPositiveCompanies - forAuction; // 10%
        
        // Distribute 60% to positive companies (proportional to their surplus)
        _distributeToPositiveCompanies(positiveCompanies, forPositiveCompanies);
        
        // Mint 30% for auction (kept in contract)
        _mint(address(this), forAuction);
        
        // Mint 10% for trading (to owner for further distribution)
        _mint(owner(), forTrading);
    }

    /// @notice Internal function to distribute tokens to positive companies
 function _distributeToPositiveCompanies(address[] calldata companies, uint256 totalAmount) internal {
    // Filter nur Firmen mit echtem (positivem) Surplus
    uint256 totalPositiveSurplus = 0;
    uint256 eligibleCount = 0;

    // Zuerst berechne Gesamtsurplus der nur CO₂-positiven Firmen
    for (uint256 i = 0; i < companies.length; i++) {
        uint256 s = surpluses[companies[i]];
        if (s > 0) {
            totalPositiveSurplus += s;
            eligibleCount++;
        }
    }

    require(eligibleCount > 0, "No positive-surplus companies found");
    require(totalPositiveSurplus > 0, "Total positive surplus is zero");

    // Dann verteile an nur diese Firmen anteilig
    for (uint256 i = 0; i < companies.length; i++) {
        uint256 s = surpluses[companies[i]];
        if (s > 0) {
            uint256 companyShare = (totalAmount * s) / totalPositiveSurplus;
            _mint(companies[i], companyShare);
            hasReceivedAnnualAllocation[fiscalYear][companies[i]] = true;
        }
    }
}


    /// @notice Purchase tokens at fixed price (30% allocation)
    function purchaseTokens(uint256 amount) external payable {
        require(amount > 0, "Amount must be positive");
        uint256 totalCost = amount * fixedTokenPrice;
        require(msg.value >= totalCost, "Insufficient payment");
        
        // Transfer tokens from contract to buyer
        _transfer(address(this), msg.sender, amount);
        
        // Send funds to treasury
        (bool sent, ) = treasury.call{value: totalCost}("");
        require(sent, "Failed to send Ether to treasury");
        
        // Refund excess payment
        if (msg.value > totalCost) {
            payable(msg.sender).transfer(msg.value - totalCost);
        }
        
        emit TokensAuctioned(msg.sender, amount, fixedTokenPrice);
    }

    /* =========================
         EMISSIONS PROCESSING
       ========================= */

    /// @notice Process a list of emission records
    /// @dev This function can only be called by the oracle address
    /// @param records Array of EmissionRecord structs containing emission data
    function processEmissionRecords(EmissionRecord[] calldata records) external {
        require(msg.sender == oracleAddress, "Only oracle can process emission records");
        require(records.length > 0, "No records provided");
        
        uint256 totalTokensBurned = 0;
        
        for (uint256 i = 0; i < records.length; i++) {
            // Convert string ID to address (simplified approach)
            // In a real implementation, you'd need a mapping from ID to address
            address company = _idToAddress(records[i].id);
            
            uint256 emissions = records[i].emissions;
            uint256 tokensToBurn = emissions * 10**18;
            uint256 currentBalance = balanceOf(company);
            
            lastReportedEmissions[company] = emissions;
            
            if (tokensToBurn <= currentBalance) {
                // Company has surplus
                _burn(company, tokensToBurn);
                surpluses[company] = currentBalance - tokensToBurn;
                totalTokensBurned += tokensToBurn;
                emit EmissionsReported(company, emissions, tokensToBurn);
            } else {
                // Company has deficit - burn all and set surplus to 0
                _burn(company, currentBalance);
                surpluses[company] = 0;
                totalTokensBurned += currentBalance;
                emit EmissionsReported(company, emissions, currentBalance);
            }
        }
        
        emit BatchEmissionsReported(msg.sender, records.length, totalTokensBurned);
    }

    /// @notice Helper function to convert string ID to address
    /// @dev This is a simplified implementation. In a real scenario, you'd need
    /// a proper mapping system to associate IDs with addresses
    function _idToAddress(string memory id) internal pure returns (address) {
        // Convert string to bytes and hash it to create a deterministic address
        bytes32 hash = keccak256(abi.encodePacked(id));
        
        // Convert hash to address (take last 20 bytes)
        return address(uint160(uint256(hash)));
    }

    /// @notice Report emissions and update company surplus (single record)
    function reportEmissions(address company, uint256 emissions) external {
        require(msg.sender == oracleAddress, "Only oracle can report emissions");
        
        uint256 tokensToBurn = emissions * 10**18;
        uint256 currentBalance = balanceOf(company);
        
        lastReportedEmissions[company] = emissions;
        
        if (tokensToBurn <= currentBalance) {
            // Company has surplus
            _burn(company, tokensToBurn);
            surpluses[company] = currentBalance - tokensToBurn;
            emit EmissionsReported(company, emissions, tokensToBurn);
        } else {
            // Company has deficit - burn all and set surplus to 0
            _burn(company, currentBalance);
            surpluses[company] = 0;
            emit EmissionsReported(company, emissions, currentBalance);
        }
    }

    /* =========================
                MINT
       ========================= */

    /// @notice Initial mint for first year
    function initialMint(address[] calldata companies) external onlyOwner {
        require(fiscalYear == 1, "Only for first year");
        
        uint256 amountPerCompany = annualTotalSupply / companies.length;
        uint256[] memory amounts = new uint256[](companies.length);
        
        for (uint256 i = 0; i < companies.length; i++) {
            amounts[i] = amountPerCompany;
            _mint(companies[i], amountPerCompany);
            hasReceivedAnnualAllocation[fiscalYear][companies[i]] = true;
        }
        
        emit BatchMint(msg.sender, companies, amounts);
    }

    /// @notice Regular mint function
    function mint(address to, uint256 amount) public onlyOwner {
        _mint(to, amount);
    }

    /// @notice Batch mint function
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

    /// @notice Owner can burn tokens from any address
    function ownerBurnFrom(address from, uint256 amount) external onlyOwner {
        _burn(from, amount);
        emit OwnerBurn(msg.sender, from, amount);
    }

    /* =========================
             DISTRIBUTE
       ========================= */

    /// @notice Distribute differing amounts from the owner's balance
    function batchTransfer(address[] calldata to, uint256[] calldata amounts) external onlyOwner {
        uint256 len = to.length;
        require(len == amounts.length, "Length mismatch");

        address sender = owner();
        for (uint256 i = 0; i < len; i++) {
            _transfer(sender, to[i], amounts[i]);
        }
        emit BatchTransfer(msg.sender, to, amounts);
    }

    /// @notice Distribute the same amount to each recipient
    function airdropEqual(address[] calldata to, uint256 amountEach) external onlyOwner {
        address sender = owner();
        for (uint256 i = 0; i < to.length; i++) {
            _transfer(sender, to[i], amountEach);
        }

        uint256[] memory amounts = new uint256[](to.length);
        for (uint256 i = 0; i < to.length; i++) amounts[i] = amountEach;
        emit BatchTransfer(msg.sender, to, amounts);
    }

    /* =========================
             GETTERS & SETTERS
       ========================= */

    /// @notice Get company's current surplus
    function getSurplus(address company) external view returns (uint256) {
        return surpluses[company];
    }

    /// @notice Update oracle address
    function setOracleAddress(address newOracle) external onlyOwner {
        oracleAddress = newOracle;
    }

    /// @notice Update fixed token price
    function setFixedTokenPrice(uint256 newPrice) external onlyOwner {
        fixedTokenPrice = newPrice;
    }

    /// @notice Update treasury address
    function setTreasury(address payable newTreasury) external onlyOwner {
        treasury = newTreasury;
    }

    /// @notice Manual fiscal year advance (for testing)
    function manualAdvanceFiscalYear() external onlyOwner {
        fiscalYear++;
        annualTotalSupply = (annualTotalSupply * 90) / 100;
        emit NewFiscalYear(fiscalYear, annualTotalSupply);
    }

    /// @notice Check if a company has received allocation for current year
    function hasAllocation(address company) external view returns (bool) {
        return hasReceivedAnnualAllocation[fiscalYear][company];
    }
}