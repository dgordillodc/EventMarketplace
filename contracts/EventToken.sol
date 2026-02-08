// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity 0.8.28;

/**
 * =============================================================================
 * @title EventToken (EVTK) - Loyalty Token for Event Ecosystem
 * =============================================================================
 * 
 * @author David Gordillo
 * @notice A utility ERC-20 token designed for the event management ecosystem.
 *         Implements staking with tier-based discounts and deflationary mechanics.
 * 
 * @dev This contract extends the standard ERC-20 with:
 *      - Staking system with multiple lock periods and multipliers
 *      - Four-tier loyalty system (Bronze â†’ Silver â†’ Gold â†’ Platinum)
 *      - Deflationary burn mechanism on transfers
 *      - Emergency pause functionality
 *      - Integration ready for EventTicketHub
 * 
 * @custom:version 1.0.0
 * @custom:security-contact david.gordillo@example.com
 * 
 * =============================================================================
 * ECOSYSTEM INTEGRATION:
 * =============================================================================
 * 
 * This token is Part 2 of a complete event ecosystem:
 *   - EventTicketHub (ticket management system)
 *   - EventToken (loyalty token with staking)
 * 
 * Holders who stake EVTK tokens receive discounts when purchasing tickets
 * through EventTicketHub, creating a complete on-chain loyalty program.
 * 
 * =============================================================================
 */

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

contract EventToken is ERC20, ERC20Burnable, Ownable, Pausable {

    // =========================================================================
    //                              CUSTOM ERRORS
    // =========================================================================
    
    /// @notice Thrown when attempting to stake zero tokens
    error InvalidAmount();
    
    /// @notice Thrown when user has insufficient balance for operation
    error InsufficientBalance();
    
    /// @notice Thrown when trying to unstake before lock period ends
    /// @param unlockTime The timestamp when tokens can be unstaked
    error StakingLocked(uint256 unlockTime);
    
    /// @notice Thrown when user has no active stake
    error NoActiveStake();
    
    /// @notice Thrown when user already has an active stake
    error AlreadyStaked();
    
    /// @notice Thrown when a zero address is provided
    error ZeroAddress();
    
    /// @notice Thrown when address is blacklisted
    error AddressBlacklisted();
    
    /// @notice Thrown when burn rate exceeds maximum allowed (10%)
    error BurnRateTooHigh();

    // =========================================================================
    //                                ENUMS
    // =========================================================================

    /**
     * @notice User loyalty tiers based on staking points
     * @dev Points are calculated as: stakedAmount Ã— lockMultiplier
     * 
     * Tier Thresholds:
     *   - Bronze:   0 - 99 points      â†’ 0% discount
     *   - Silver:   100 - 499 points   â†’ 5% discount
     *   - Gold:     500 - 999 points   â†’ 10% discount
     *   - Platinum: 1000+ points       â†’ 20% discount
     */
    enum Tier {
        Bronze,     // 0 - Default tier, no discount
        Silver,     // 1 - 5% discount on tickets
        Gold,       // 2 - 10% discount on tickets
        Platinum    // 3 - 20% discount on tickets (VIP)
    }

    /**
     * @notice Lock period options for staking
     * @dev Longer locks provide higher point multipliers
     * 
     * Lock Periods and Multipliers:
     *   - Flexible:  7 days   â†’ 1.0x multiplier (100)
     *   - Standard:  30 days  â†’ 1.5x multiplier (150)
     *   - Committed: 90 days  â†’ 2.0x multiplier (200)
     */
    enum LockType {
        Flexible,   // 0 - 7 days lock, 1.0x multiplier
        Standard,   // 1 - 30 days lock, 1.5x multiplier
        Committed   // 2 - 90 days lock, 2.0x multiplier
    }

    // =========================================================================
    //                               STRUCTS
    // =========================================================================

    /**
     * @notice Information about a user's stake
     * @dev Stored in the stakes mapping, one per address
     * 
     * @param amount Number of tokens staked
     * @param unlockTime Timestamp when tokens can be withdrawn
     * @param lockType Type of lock period chosen
     * @param points Calculated points (amount Ã— multiplier / 100)
     * @param stakeTime Timestamp when stake was created
     */
    struct StakeInfo {
        uint256 amount;         // Tokens staked
        uint256 unlockTime;     // When can unstake
        LockType lockType;      // Lock period chosen
        uint256 points;         // Points for tier calculation
        uint256 stakeTime;      // When staked
    }

    // =========================================================================
    //                           STATE VARIABLES
    // =========================================================================

    // --- Constants ---
    
    /// @notice Initial token supply: 1 million tokens
    uint256 public constant INITIAL_SUPPLY = 1_000_000 * 1e18;
    
    /// @notice Maximum burn rate allowed: 10% (1000 basis points)
    uint256 public constant MAX_BURN_RATE = 1000;
    
    /// @notice Base for percentage calculations (100% = 10000)
    uint256 public constant PERCENTAGE_BASE = 10000;

    // --- Lock Periods ---
    
    /// @notice Lock period for Flexible: 7 days
    uint256 public constant FLEXIBLE_LOCK = 7 days;
    
    /// @notice Lock period for Standard: 30 days
    uint256 public constant STANDARD_LOCK = 30 days;
    
    /// @notice Lock period for Committed: 90 days
    uint256 public constant COMMITTED_LOCK = 90 days;

    // --- Multipliers (basis points, 100 = 1.0x) ---
    
    /// @notice Multiplier for Flexible lock: 1.0x
    uint256 public constant FLEXIBLE_MULTIPLIER = 100;
    
    /// @notice Multiplier for Standard lock: 1.5x
    uint256 public constant STANDARD_MULTIPLIER = 150;
    
    /// @notice Multiplier for Committed lock: 2.0x
    uint256 public constant COMMITTED_MULTIPLIER = 200;

    // --- Tier Thresholds (in points, considering 18 decimals) ---
    
    /// @notice Points needed for Silver tier
    uint256 public silverThreshold = 100 * 1e18;
    
    /// @notice Points needed for Gold tier
    uint256 public goldThreshold = 500 * 1e18;
    
    /// @notice Points needed for Platinum tier
    uint256 public platinumThreshold = 1000 * 1e18;

    // --- Tier Discounts (basis points) ---
    
    /// @notice Discount for Bronze tier: 0%
    uint256 public constant BRONZE_DISCOUNT = 0;
    
    /// @notice Discount for Silver tier: 5%
    uint256 public constant SILVER_DISCOUNT = 500;
    
    /// @notice Discount for Gold tier: 10%
    uint256 public constant GOLD_DISCOUNT = 1000;
    
    /// @notice Discount for Platinum tier: 20%
    uint256 public constant PLATINUM_DISCOUNT = 2000;

    // --- Configurable Parameters ---
    
    /// @notice Current burn rate on transfers (basis points)
    uint256 public burnRate = 100; // 1% default

    // --- Statistics ---
    
    /// @notice Total tokens currently staked across all users
    uint256 public totalStaked;
    
    /// @notice Total tokens burned since contract deployment
    uint256 public totalBurned;
    
    /// @notice Total number of unique stakers
    uint256 public totalStakers;

    // =========================================================================
    //                              MAPPINGS
    // =========================================================================

    /// @notice Stake information for each user
    /// @dev Usage: stakes[userAddress] returns StakeInfo
    mapping(address => StakeInfo) public stakes;

    /// @notice Blacklisted addresses that cannot transfer or stake
    /// @dev Usage: blacklist[address] returns true if blacklisted
    mapping(address => bool) public blacklist;

    /// @notice Addresses excluded from burn fee (e.g., pools, contracts)
    /// @dev Usage: excludedFromBurn[address] returns true if excluded
    mapping(address => bool) public excludedFromBurn;

    /// @notice Approved EventTicketHub contracts that can query discounts
    /// @dev Usage: approvedEventContracts[address] returns true if approved
    mapping(address => bool) public approvedEventContracts;

    // =========================================================================
    //                               EVENTS
    // =========================================================================

    /**
     * @notice Emitted when a user stakes tokens
     * @param user Address of the staker
     * @param amount Amount of tokens staked
     * @param lockType Type of lock period chosen
     * @param unlockTime Timestamp when tokens can be unstaked
     * @param points Points earned from this stake
     */
    event Staked(
        address indexed user,
        uint256 amount,
        LockType lockType,
        uint256 unlockTime,
        uint256 points
    );

    /**
     * @notice Emitted when a user unstakes tokens
     * @param user Address of the unstaker
     * @param amount Amount of tokens returned
     */
    event Unstaked(
        address indexed user,
        uint256 amount
    );

    /**
     * @notice Emitted when a user's tier changes
     * @param user Address of the user
     * @param oldTier Previous tier
     * @param newTier New tier
     */
    event TierChanged(
        address indexed user,
        Tier oldTier,
        Tier newTier
    );

    /**
     * @notice Emitted when tokens are burned during transfer
     * @param from Address tokens were burned from
     * @param amount Amount of tokens burned
     */
    event TokensBurned(
        address indexed from,
        uint256 amount
    );

    /**
     * @notice Emitted when burn rate is updated
     * @param oldRate Previous burn rate
     * @param newRate New burn rate
     */
    event BurnRateUpdated(
        uint256 oldRate,
        uint256 newRate
    );

    /**
     * @notice Emitted when an address is added to blacklist
     * @param account Address that was blacklisted
     */
    event AddedToBlacklist(address indexed account);

    /**
     * @notice Emitted when an address is removed from blacklist
     * @param account Address that was removed from blacklist
     */
    event RemovedFromBlacklist(address indexed account);

    /**
     * @notice Emitted when tier thresholds are updated
     * @param silver New silver threshold
     * @param gold New gold threshold
     * @param platinum New platinum threshold
     */
    event ThresholdsUpdated(
        uint256 silver,
        uint256 gold,
        uint256 platinum
    );

    // =========================================================================
    //                              MODIFIERS
    // =========================================================================

    /**
     * @notice Ensures the address is not blacklisted
     * @param account_ Address to check
     */
    modifier notBlacklisted(address account_) {
        if (blacklist[account_]) revert AddressBlacklisted();
        _;
    }

    /**
     * @notice Ensures the amount is greater than zero
     * @param amount_ Amount to validate
     */
    modifier validAmount(uint256 amount_) {
        if (amount_ == 0) revert InvalidAmount();
        _;
    }

    /**
     * @notice Ensures the address is not zero
     * @param address_ Address to validate
     */
    modifier notZeroAddress(address address_) {
        if (address_ == address(0)) revert ZeroAddress();
        _;
    }

    // =========================================================================
    //                             CONSTRUCTOR
    // =========================================================================

    /**
     * @notice Deploys the EventToken contract
     * @dev Mints initial supply to deployer and sets up initial configuration
     * 
     * Initial Setup:
     *   - Mints 1,000,000 EVTK to deployer
     *   - Excludes owner from burn fees
     *   - Sets default burn rate to 1%
     */
    constructor() 
        ERC20("EventToken", "EVTK") 
        Ownable(msg.sender) 
    {
        _mint(msg.sender, INITIAL_SUPPLY);
        excludedFromBurn[msg.sender] = true;
        excludedFromBurn[address(this)] = true;
    }

    // =========================================================================
    //                          STAKING FUNCTIONS
    // =========================================================================

    /**
     * @notice Stake tokens to earn points and unlock tier benefits
     * @dev Transfers tokens to contract and records stake info
     * 
     * @param amount_ Amount of tokens to stake (must be > 0)
     * @param lockType_ Lock period type (Flexible, Standard, or Committed)
     * 
     * Requirements:
     *   - Caller must not be blacklisted
     *   - Amount must be greater than 0
     *   - Caller must have sufficient balance
     *   - Caller must not have an existing active stake
     * 
     * Emits:
     *   - {Staked} event with stake details
     *   - {TierChanged} event if tier changes
     * 
     * Example:
     *   stake(500 * 1e18, LockType.Standard)
     *   â†’ Stakes 500 EVTK for 30 days
     *   â†’ Earns 750 points (500 Ã— 1.5)
     *   â†’ Unlocks Gold tier (10% discount)
     */
    function stake(uint256 amount_, LockType lockType_) 
        external 
        whenNotPaused 
        notBlacklisted(msg.sender) 
        validAmount(amount_) 
    {
        if (balanceOf(msg.sender) < amount_) revert InsufficientBalance();
        if (stakes[msg.sender].amount > 0) revert AlreadyStaked();

        // Calculate lock period and multiplier
        uint256 lockPeriod = _getLockPeriod(lockType_);
        uint256 multiplier = _getMultiplier(lockType_);
        
        // Calculate points: amount Ã— multiplier / 100
        uint256 points = (amount_ * multiplier) / 100;
        
        // Get current tier before stake
        Tier oldTier = getTierOf(msg.sender);
        
        // Transfer tokens to contract
        _transfer(msg.sender, address(this), amount_);
        
        // Record stake info
        stakes[msg.sender] = StakeInfo({
            amount: amount_,
            unlockTime: block.timestamp + lockPeriod,
            lockType: lockType_,
            points: points,
            stakeTime: block.timestamp
        });
        
        // Update statistics
        totalStaked += amount_;
        totalStakers += 1;
        
        // Check for tier change
        Tier newTier = getTierOf(msg.sender);
        if (newTier != oldTier) {
            emit TierChanged(msg.sender, oldTier, newTier);
        }
        
        emit Staked(msg.sender, amount_, lockType_, block.timestamp + lockPeriod, points);
    }

    /**
     * @notice Unstake tokens after lock period ends
     * @dev Returns staked tokens to user and resets stake info
     * 
     * Requirements:
     *   - Caller must not be blacklisted
     *   - Caller must have an active stake
     *   - Lock period must have ended
     * 
     * Emits:
     *   - {Unstaked} event with amount returned
     *   - {TierChanged} event (tier will drop to Bronze)
     */
    function unstake() 
        external 
        whenNotPaused 
        notBlacklisted(msg.sender) 
    {
        StakeInfo storage userStake = stakes[msg.sender];
        
        if (userStake.amount == 0) revert NoActiveStake();
        if (block.timestamp < userStake.unlockTime) {
            revert StakingLocked(userStake.unlockTime);
        }
        
        uint256 amount = userStake.amount;
        Tier oldTier = getTierOf(msg.sender);
        
        // Reset stake info
        delete stakes[msg.sender];
        
        // Update statistics
        totalStaked -= amount;
        totalStakers -= 1;
        
        // Return tokens to user
        _transfer(address(this), msg.sender, amount);
        
        // Emit tier change (will be Bronze after unstaking)
        Tier newTier = getTierOf(msg.sender);
        if (newTier != oldTier) {
            emit TierChanged(msg.sender, oldTier, newTier);
        }
        
        emit Unstaked(msg.sender, amount);
    }

    // =========================================================================
    //                         TRANSFER OVERRIDE
    // =========================================================================

    /**
     * @notice Override transfer to implement burn mechanism
     * @dev Burns a percentage of tokens on each transfer (deflationary)
     * 
     * @param to_ Recipient address
     * @param amount_ Amount to transfer
     * @return bool True if transfer succeeded
     * 
     * Burn Logic:
     *   - If sender OR recipient is excluded: no burn
     *   - Otherwise: burn = amount Ã— burnRate / 10000
     *   - Recipient receives: amount - burn
     */
    function transfer(address to_, uint256 amount_) 
        public 
        virtual 
        override 
        whenNotPaused
        notBlacklisted(msg.sender)
        notBlacklisted(to_)
        notZeroAddress(to_)
        returns (bool) 
    {
        return _transferWithBurn(msg.sender, to_, amount_);
    }

    /**
     * @notice Override transferFrom to implement burn mechanism
     * @dev Burns a percentage of tokens on each transfer (deflationary)
     * 
     * @param from_ Sender address
     * @param to_ Recipient address
     * @param amount_ Amount to transfer
     * @return bool True if transfer succeeded
     */
    function transferFrom(address from_, address to_, uint256 amount_) 
        public 
        virtual 
        override 
        whenNotPaused
        notBlacklisted(from_)
        notBlacklisted(to_)
        notZeroAddress(to_)
        returns (bool) 
    {
        address spender = msg.sender;
        _spendAllowance(from_, spender, amount_);
        return _transferWithBurn(from_, to_, amount_);
    }

    /**
     * @notice Internal function to handle transfer with burn
     * @dev Calculates burn amount and executes transfer
     * 
     * @param from_ Sender address
     * @param to_ Recipient address
     * @param amount_ Amount to transfer
     * @return bool True if successful
     */
    function _transferWithBurn(address from_, address to_, uint256 amount_) 
        internal 
        returns (bool) 
    {
        // Check if burn should be applied
        if (excludedFromBurn[from_] || excludedFromBurn[to_] || burnRate == 0) {
            _transfer(from_, to_, amount_);
            return true;
        }
        
        // Calculate burn amount
        uint256 burnAmount = (amount_ * burnRate) / PERCENTAGE_BASE;
        uint256 transferAmount = amount_ - burnAmount;
        
        // Execute burn and transfer
        if (burnAmount > 0) {
            _burn(from_, burnAmount);
            totalBurned += burnAmount;
            emit TokensBurned(from_, burnAmount);
        }
        
        _transfer(from_, to_, transferAmount);
        return true;
    }

    // =========================================================================
    //                           VIEW FUNCTIONS
    // =========================================================================

    /**
     * @notice Get the current tier of an address
     * @param account_ Address to check
     * @return Tier Current tier (Bronze, Silver, Gold, or Platinum)
     */
    function getTierOf(address account_) public view returns (Tier) {
        uint256 points = stakes[account_].points;
        
        if (points >= platinumThreshold) return Tier.Platinum;
        if (points >= goldThreshold) return Tier.Gold;
        if (points >= silverThreshold) return Tier.Silver;
        return Tier.Bronze;
    }

    /**
     * @notice Get the discount percentage for an address
     * @dev Returns discount in basis points (500 = 5%)
     * @param account_ Address to check
     * @return uint256 Discount in basis points
     */
    function getDiscountOf(address account_) public view returns (uint256) {
        Tier tier = getTierOf(account_);
        
        if (tier == Tier.Platinum) return PLATINUM_DISCOUNT;
        if (tier == Tier.Gold) return GOLD_DISCOUNT;
        if (tier == Tier.Silver) return SILVER_DISCOUNT;
        return BRONZE_DISCOUNT;
    }

    /**
     * @notice Get complete stake information for an address
     * @param account_ Address to query
     * @return amount Tokens staked
     * @return unlockTime When tokens can be unstaked
     * @return lockType Type of lock period
     * @return points Points earned
     * @return tier Current tier
     * @return discount Current discount (basis points)
     */
    function getStakeInfo(address account_) 
        external 
        view 
        returns (
            uint256 amount,
            uint256 unlockTime,
            LockType lockType,
            uint256 points,
            Tier tier,
            uint256 discount
        ) 
    {
        StakeInfo memory info = stakes[account_];
        return (
            info.amount,
            info.unlockTime,
            info.lockType,
            info.points,
            getTierOf(account_),
            getDiscountOf(account_)
        );
    }

    /**
     * @notice Check if an address can unstake
     * @param account_ Address to check
     * @return bool True if can unstake
     */
    function canUnstake(address account_) external view returns (bool) {
        StakeInfo memory info = stakes[account_];
        return info.amount > 0 && block.timestamp >= info.unlockTime;
    }

    /**
     * @notice Get time remaining until unstake is available
     * @param account_ Address to check
     * @return uint256 Seconds until unlock (0 if already unlocked or no stake)
     */
    function timeUntilUnlock(address account_) external view returns (uint256) {
        StakeInfo memory info = stakes[account_];
        if (info.amount == 0 || block.timestamp >= info.unlockTime) {
            return 0;
        }
        return info.unlockTime - block.timestamp;
    }

    /**
     * @notice Get platform statistics
     * @return _totalStaked Total tokens staked
     * @return _totalBurned Total tokens burned
     * @return _totalStakers Number of active stakers
     * @return _circulatingSupply Current circulating supply
     */
    function getStats() 
        external 
        view 
        returns (
            uint256 _totalStaked,
            uint256 _totalBurned,
            uint256 _totalStakers,
            uint256 _circulatingSupply
        ) 
    {
        return (
            totalStaked,
            totalBurned,
            totalStakers,
            totalSupply()
        );
    }

    // =========================================================================
    //                          ADMIN FUNCTIONS
    // =========================================================================

    /**
     * @notice Update the burn rate for transfers
     * @dev Only owner can call. Rate is in basis points (100 = 1%)
     * @param newRate_ New burn rate (max 1000 = 10%)
     */
    function setBurnRate(uint256 newRate_) external onlyOwner {
        if (newRate_ > MAX_BURN_RATE) revert BurnRateTooHigh();
        
        uint256 oldRate = burnRate;
        burnRate = newRate_;
        
        emit BurnRateUpdated(oldRate, newRate_);
    }

    /**
     * @notice Update tier thresholds
     * @dev Only owner can call. Thresholds must be in ascending order
     * @param silver_ New silver threshold
     * @param gold_ New gold threshold
     * @param platinum_ New platinum threshold
     */
    function setTierThresholds(
        uint256 silver_,
        uint256 gold_,
        uint256 platinum_
    ) external onlyOwner {
        require(silver_ < gold_ && gold_ < platinum_, "Invalid thresholds");
        
        silverThreshold = silver_;
        goldThreshold = gold_;
        platinumThreshold = platinum_;
        
        emit ThresholdsUpdated(silver_, gold_, platinum_);
    }

    /**
     * @notice Add an address to the blacklist
     * @dev Only owner can call. Blacklisted addresses cannot transfer or stake
     * @param account_ Address to blacklist
     */
    function addToBlacklist(address account_) 
        external 
        onlyOwner 
        notZeroAddress(account_) 
    {
        blacklist[account_] = true;
        emit AddedToBlacklist(account_);
    }

    /**
     * @notice Remove an address from the blacklist
     * @dev Only owner can call
     * @param account_ Address to remove from blacklist
     */
    function removeFromBlacklist(address account_) 
        external 
        onlyOwner 
        notZeroAddress(account_) 
    {
        blacklist[account_] = false;
        emit RemovedFromBlacklist(account_);
    }

    /**
     * @notice Exclude an address from burn fees
     * @dev Only owner can call. Useful for pools and contracts
     * @param account_ Address to exclude
     */
    function excludeFromBurn(address account_) 
        external 
        onlyOwner 
        notZeroAddress(account_) 
    {
        excludedFromBurn[account_] = true;
    }

    /**
     * @notice Include an address in burn fees
     * @dev Only owner can call
     * @param account_ Address to include
     */
    function includeInBurn(address account_) 
        external 
        onlyOwner 
        notZeroAddress(account_) 
    {
        excludedFromBurn[account_] = false;
    }

    /**
     * @notice Approve an EventTicketHub contract
     * @dev Only owner can call. Approved contracts can query discounts
     * @param contract_ Contract address to approve
     */
    function approveEventContract(address contract_) 
        external 
        onlyOwner 
        notZeroAddress(contract_) 
    {
        approvedEventContracts[contract_] = true;
    }

    /**
     * @notice Revoke approval for an EventTicketHub contract
     * @dev Only owner can call
     * @param contract_ Contract address to revoke
     */
    function revokeEventContract(address contract_) 
        external 
        onlyOwner 
        notZeroAddress(contract_) 
    {
        approvedEventContracts[contract_] = false;
    }

    /**
     * @notice Pause all token operations
     * @dev Only owner can call. Use in emergencies
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause token operations
     * @dev Only owner can call
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    // =========================================================================
    //                        INTERNAL HELPERS
    // =========================================================================

    /**
     * @notice Get lock period duration for a lock type
     * @param lockType_ Lock type to query
     * @return uint256 Lock period in seconds
     */
    function _getLockPeriod(LockType lockType_) internal pure returns (uint256) {
        if (lockType_ == LockType.Flexible) return FLEXIBLE_LOCK;
        if (lockType_ == LockType.Standard) return STANDARD_LOCK;
        return COMMITTED_LOCK;
    }

    /**
     * @notice Get point multiplier for a lock type
     * @param lockType_ Lock type to query
     * @return uint256 Multiplier in basis points (100 = 1.0x)
     */
    function _getMultiplier(LockType lockType_) internal pure returns (uint256) {
        if (lockType_ == LockType.Flexible) return FLEXIBLE_MULTIPLIER;
        if (lockType_ == LockType.Standard) return STANDARD_MULTIPLIER;
        return COMMITTED_MULTIPLIER;
    }
}
