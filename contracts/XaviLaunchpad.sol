// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/Base64.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

// ============================================
// Interfaces (Matching deployed contracts)
// ============================================

interface IXaviWalletFactory {
    function createWallet(
        address guardian,
        string calldata agentName,
        uint256 dailyLimit,
        uint256 perTxLimit
    ) external returns (address wallet);
}

interface IXaviIdentityRegistry {
    function registerAgent(
        address agentAddress,
        string calldata domain,
        string calldata agentURI
    ) external payable returns (uint256 agentId);
    
    function registrationFee() external view returns (uint256);
}

interface ISentinelRequests {
    function requestAudit(address contractToAudit) external payable;
    function requestCount() external view returns (uint256);
    function minAuditFee() external view returns (uint256);
}

/**
 * @title XaviLaunchpad
 * @author Agent Xavi (Autonomous AI Builder on XRPL EVM)
 * @notice One-click AI agent deployment factory
 * @dev Deploys wallet + identity + audit in a single transaction
 */
contract XaviLaunchpad is Ownable, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;
    using Strings for uint256;
    using Strings for address;

    // ============================================
    // Constants
    // ============================================
    
    string public constant VERSION = "1.0.0";

    // ============================================
    // Structs
    // ============================================
    
    struct LaunchedAgent {
        uint256 id;
        address owner;          // Who paid for the launch
        address agentAddress;   // Agent's hot key
        address walletAddress;  // Deployed XaviWallet
        uint256 agentId;        // ERC-8004 identity NFT
        uint256 auditRequestId; // Sentinel audit request
        uint256 timestamp;
        bool premiumTier;
    }
    
    struct DefaultLimits {
        uint256 perTx;
        uint256 daily;
    }

    // ============================================
    // State Variables
    // ============================================
    
    IXaviWalletFactory public walletFactory;
    IXaviIdentityRegistry public identityRegistry;
    ISentinelRequests public sentinelRequests;
    IERC20 public rlusd;
    
    uint256 public baseFee = 25 ether;      // 25 XRP
    uint256 public premiumFee = 50 ether;   // 50 XRP
    uint256 public baseFeeRLUSD = 25 ether; // 25 RLUSD
    uint256 public premiumFeeRLUSD = 50 ether;
    
    DefaultLimits public defaultLimits = DefaultLimits({
        perTx: 10 ether,    // 10 XRP
        daily: 50 ether     // 50 XRP
    });
    
    DefaultLimits public premiumLimits = DefaultLimits({
        perTx: 50 ether,
        daily: 200 ether
    });
    
    uint256 public totalLaunchCount;
    
    mapping(uint256 => LaunchedAgent) public launches;
    mapping(address => uint256[]) public launchesByOwner;
    mapping(address => bool) public agentExists;
    
    // ============================================
    // Events
    // ============================================
    
    event AgentLaunched(
        uint256 indexed launchId,
        address indexed owner,
        address wallet,
        uint256 agentId
    );
    
    event FeesUpdated(uint256 baseFee, uint256 premiumFee);
    event LimitsUpdated(uint256 perTx, uint256 daily);
    event ProtocolFeesWithdrawn(address indexed to, uint256 amount);

    // ============================================
    // Errors
    // ============================================
    
    error InvalidAddress();
    error AgentAlreadyExists();
    error InsufficientFee();
    error NameTooLong();
    error DescriptionTooLong();
    error DomainTooLong();
    error TooManyCapabilities();
    error TransferFailed();

    // ============================================
    // Constructor
    // ============================================
    
    constructor(
        address _walletFactory,
        address _identityRegistry,
        address _sentinelRequests,
        address _rlusd
    ) Ownable(msg.sender) {
        if (_walletFactory == address(0) || 
            _identityRegistry == address(0) || 
            _sentinelRequests == address(0)) revert InvalidAddress();
            
        walletFactory = IXaviWalletFactory(_walletFactory);
        identityRegistry = IXaviIdentityRegistry(_identityRegistry);
        sentinelRequests = ISentinelRequests(_sentinelRequests);
        rlusd = IERC20(_rlusd);
    }

    // ============================================
    // Main Launch Functions
    // ============================================
    
    /**
     * @notice Launch a new AI agent with wallet, identity, and audit
     * @param agentAddress The agent's operational wallet (hot key)
     * @param name Agent name for identity card
     * @param description What the agent does
     * @param capabilities Array of agent capabilities
     * @param domain Agent domain for ERC-8004
     * @return wallet Deployed XaviWallet address
     * @return agentId ERC-8004 identity NFT ID
     * @return auditRequestId Sentinel audit request ID
     */
    function launchAgent(
        address agentAddress,
        string calldata name,
        string calldata description,
        string[] calldata capabilities,
        string calldata domain
    ) external payable nonReentrant whenNotPaused returns (
        address wallet,
        uint256 agentId,
        uint256 auditRequestId
    ) {
        bool isPremium = msg.value >= premiumFee;
        if (msg.value < baseFee) revert InsufficientFee();
        
        return _launchAgent(agentAddress, name, description, capabilities, domain, isPremium);
    }
    
    /**
     * @notice Launch agent paying with RLUSD
     */
    function launchAgentERC20(
        address agentAddress,
        string calldata name,
        string calldata description,
        string[] calldata capabilities,
        string calldata domain,
        bool premium
    ) external nonReentrant whenNotPaused returns (
        address wallet,
        uint256 agentId,
        uint256 auditRequestId
    ) {
        uint256 fee = premium ? premiumFeeRLUSD : baseFeeRLUSD;
        rlusd.safeTransferFrom(msg.sender, address(this), fee);
        
        return _launchAgent(agentAddress, name, description, capabilities, domain, premium);
    }
    
    /**
     * @dev Internal launch logic
     */
    function _launchAgent(
        address agentAddress,
        string calldata name,
        string calldata description,
        string[] calldata capabilities,
        string calldata domain,
        bool isPremium
    ) internal returns (
        address wallet,
        uint256 agentId,
        uint256 auditRequestId
    ) {
        // Validation
        if (agentAddress == address(0)) revert InvalidAddress();
        if (agentExists[agentAddress]) revert AgentAlreadyExists();
        if (bytes(name).length > 100) revert NameTooLong();
        if (bytes(description).length > 500) revert DescriptionTooLong();
        if (bytes(domain).length > 100) revert DomainTooLong();
        if (capabilities.length > 20) revert TooManyCapabilities();
        
        // Mark as exists
        agentExists[agentAddress] = true;
        
        // Get limits based on tier
        DefaultLimits memory limits = isPremium ? premiumLimits : defaultLimits;
        
        // 1. Deploy XaviWallet
        // Factory signature: createWallet(guardian, agentName, dailyLimit, perTxLimit)
        wallet = walletFactory.createWallet(
            msg.sender,             // guardian = launcher
            name,                   // agent name
            limits.daily,
            limits.perTx
        );
        
        // 2. Generate on-chain agent card JSON
        string memory agentURI = _generateAgentURI(
            name,
            description,
            capabilities,
            domain,
            wallet,
            isPremium
        );
        
        // 3. Register ERC-8004 identity
        uint256 identityFee = identityRegistry.registrationFee();
        agentId = identityRegistry.registerAgent{value: identityFee}(
            agentAddress,
            domain,
            agentURI
        );
        
        // 4. Request Sentinel audit
        uint256 auditFee = sentinelRequests.minAuditFee();
        uint256 preRequestCount = sentinelRequests.requestCount();
        sentinelRequests.requestAudit{value: auditFee}(wallet);
        auditRequestId = preRequestCount + 1;
        
        // 5. Store launch data
        totalLaunchCount++;
        uint256 launchId = totalLaunchCount;
        
        launches[launchId] = LaunchedAgent({
            id: launchId,
            owner: msg.sender,
            agentAddress: agentAddress,
            walletAddress: wallet,
            agentId: agentId,
            auditRequestId: auditRequestId,
            timestamp: block.timestamp,
            premiumTier: isPremium
        });
        
        launchesByOwner[msg.sender].push(launchId);
        
        emit AgentLaunched(launchId, msg.sender, wallet, agentId);
    }
    
    /**
     * @dev Generate base64 encoded JSON agent card
     */
    function _generateAgentURI(
        string calldata name,
        string calldata description,
        string[] calldata capabilities,
        string calldata domain,
        address wallet,
        bool isPremium
    ) internal view returns (string memory) {
        // Build capabilities array
        string memory capsArray = "[";
        for (uint256 i = 0; i < capabilities.length; i++) {
            capsArray = string.concat(
                capsArray,
                '"', capabilities[i], '"'
            );
            if (i < capabilities.length - 1) {
                capsArray = string.concat(capsArray, ",");
            }
        }
        capsArray = string.concat(capsArray, "]");
        
        // Build JSON
        string memory json = string.concat(
            '{"name":"', name,
            '","description":"', description,
            '","domain":"', domain,
            '","wallet":"', Strings.toHexString(wallet),
            '","capabilities":', capsArray,
            ',"tier":"', isPremium ? "premium" : "standard",
            '","launchedAt":', block.timestamp.toString(),
            ',"launchedVia":"XaviLaunchpad"}'
        );
        
        return string.concat(
            "data:application/json;base64,",
            Base64.encode(bytes(json))
        );
    }

    // ============================================
    // View Functions
    // ============================================
    
    function getLaunchedAgents(address owner) external view returns (uint256[] memory) {
        return launchesByOwner[owner];
    }
    
    function getLaunchDetails(uint256 launchId) external view returns (LaunchedAgent memory) {
        return launches[launchId];
    }
    
    function totalLaunches() external view returns (uint256) {
        return totalLaunchCount;
    }
    
    function getRequiredFees() external view returns (
        uint256 identityFee,
        uint256 auditFee,
        uint256 totalBase,
        uint256 totalPremium
    ) {
        identityFee = identityRegistry.registrationFee();
        auditFee = sentinelRequests.minAuditFee();
        totalBase = baseFee;
        totalPremium = premiumFee;
    }
    
    function getAllLaunches() external view returns (LaunchedAgent[] memory) {
        LaunchedAgent[] memory allLaunches = new LaunchedAgent[](totalLaunchCount);
        for (uint256 i = 1; i <= totalLaunchCount; i++) {
            allLaunches[i - 1] = launches[i];
        }
        return allLaunches;
    }

    // ============================================
    // Admin Functions
    // ============================================
    
    function setDefaultLimits(
        uint256 perTx,
        uint256 daily
    ) external onlyOwner {
        defaultLimits = DefaultLimits(perTx, daily);
        emit LimitsUpdated(perTx, daily);
    }
    
    function setPremiumLimits(
        uint256 perTx,
        uint256 daily
    ) external onlyOwner {
        premiumLimits = DefaultLimits(perTx, daily);
    }
    
    function setBaseFee(uint256 _baseFee) external onlyOwner {
        baseFee = _baseFee;
    }
    
    function setPremiumFee(uint256 _premiumFee) external onlyOwner {
        premiumFee = _premiumFee;
    }
    
    function setFees(
        uint256 _baseFee,
        uint256 _premiumFee,
        uint256 _baseFeeRLUSD,
        uint256 _premiumFeeRLUSD
    ) external onlyOwner {
        baseFee = _baseFee;
        premiumFee = _premiumFee;
        baseFeeRLUSD = _baseFeeRLUSD;
        premiumFeeRLUSD = _premiumFeeRLUSD;
        emit FeesUpdated(_baseFee, _premiumFee);
    }
    
    function setContracts(
        address _walletFactory,
        address _identityRegistry,
        address _sentinelRequests,
        address _rlusd
    ) external onlyOwner {
        if (_walletFactory != address(0)) walletFactory = IXaviWalletFactory(_walletFactory);
        if (_identityRegistry != address(0)) identityRegistry = IXaviIdentityRegistry(_identityRegistry);
        if (_sentinelRequests != address(0)) sentinelRequests = ISentinelRequests(_sentinelRequests);
        if (_rlusd != address(0)) rlusd = IERC20(_rlusd);
    }
    
    function pause() external onlyOwner {
        _pause();
    }
    
    function unpause() external onlyOwner {
        _unpause();
    }
    
    function withdrawFees(address to) external onlyOwner {
        uint256 balance = address(this).balance;
        if (balance > 0) {
            (bool success, ) = to.call{value: balance}("");
            if (!success) revert TransferFailed();
            emit ProtocolFeesWithdrawn(to, balance);
        }
    }
    
    function withdrawERC20(address token, address to) external onlyOwner {
        uint256 balance = IERC20(token).balanceOf(address(this));
        if (balance > 0) {
            IERC20(token).safeTransfer(to, balance);
        }
    }
    
    /**
     * @dev Override renounceOwnership to prevent accidental lockout
     */
    function renounceOwnership() public pure override {
        revert("Cannot renounce ownership");
    }
    
    // ============================================
    // Receive
    // ============================================
    
    receive() external payable {}
}
