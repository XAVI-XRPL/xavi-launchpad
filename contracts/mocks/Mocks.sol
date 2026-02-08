// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockWalletFactory {
    uint256 public walletCount;
    mapping(uint256 => address) public wallets;
    
    function createWallet(
        address guardian,
        string calldata agentName,
        uint256 dailyLimit,
        uint256 perTxLimit
    ) external returns (address wallet) {
        walletCount++;
        // Return a deterministic address based on count
        wallet = address(uint160(uint256(keccak256(abi.encodePacked(walletCount, guardian, agentName)))));
        wallets[walletCount] = wallet;
        return wallet;
    }
}

contract MockIdentityRegistry {
    uint256 public agentCount;
    uint256 public registrationFee = 0.5 ether;
    
    mapping(uint256 => address) public agents;
    
    function registerAgent(
        address agentAddress,
        string calldata domain,
        string calldata agentURI
    ) external payable returns (uint256 agentId) {
        require(msg.value >= registrationFee, "Insufficient fee");
        agentCount++;
        agents[agentCount] = agentAddress;
        return agentCount;
    }
}

contract MockSentinelRequests {
    uint256 public requestCount;
    uint256 public minAuditFee = 0.1 ether;
    
    mapping(uint256 => address) public audits;
    
    function requestAudit(address contractToAudit) external payable {
        require(msg.value >= minAuditFee, "Insufficient fee");
        requestCount++;
        audits[requestCount] = contractToAudit;
    }
}

contract MockRLUSD is ERC20 {
    constructor() ERC20("Test RLUSD", "RLUSD") {
        _mint(msg.sender, 1000000 * 10**18);
    }
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}
