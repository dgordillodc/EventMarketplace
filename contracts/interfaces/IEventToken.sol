// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity 0.8.28;

/**
 * @title IEventToken - Loyalty Token Interface
 * @author David Gordillo
 * @notice Interface for interacting with the EventToken (ERC-20) contract
 * @dev Defines functions required for EventMarketplace to:
 *      - Query loyalty tier discounts
 *      - Verify user's tier
 *      - Query staking information
 */
interface IEventToken {

    // =========================================================================
    //                               ENUMS
    // =========================================================================

    /**
     * @notice Loyalty tiers in the staking system
     */
    enum Tier {
        Bronze,     // 0 - No discount (0%)
        Silver,     // 1 - 5% discount
        Gold,       // 2 - 10% discount
        Platinum    // 3 - 20% discount
    }

    /**
     * @notice Lock periods for staking
     */
    enum LockType {
        Flexible,   // 0 - 7 days, 1.0x multiplier
        Standard,   // 1 - 30 days, 1.5x multiplier
        Committed   // 2 - 90 days, 2.0x multiplier
    }

    // =========================================================================
    //                       DISCOUNT FUNCTIONS
    // =========================================================================

    /**
     * @notice Gets user's discount in basis points
     * @dev Returns: 0 (Bronze), 500 (Silver), 1000 (Gold), 2000 (Platinum)
     * @param account_ User's address
     * @return uint256 Discount in basis points
     */
    function getDiscountOf(address account_) external view returns (uint256);

    /**
     * @notice Gets user's loyalty tier
     * @param account_ User's address
     * @return Tier Current loyalty tier
     */
    function getTierOf(address account_) external view returns (Tier);

    // =========================================================================
    //                        QUERY FUNCTIONS
    // =========================================================================

    /**
     * @notice Gets complete staking information for a user
     * @param account_ User's address
     * @return amount Tokens staked
     * @return unlockTime Unlock timestamp
     * @return lockType Type of lock period
     * @return points Accumulated points
     * @return tier Current loyalty tier
     * @return discount Discount in basis points
     */
    function getStakeInfo(address account_) external view returns (
        uint256 amount,
        uint256 unlockTime,
        LockType lockType,
        uint256 points,
        Tier tier,
        uint256 discount
    );

    /**
     * @notice Gets user's token balance
     * @param account_ User's address
     * @return uint256 Balance in wei
     */
    function balanceOf(address account_) external view returns (uint256);

    /**
     * @notice Gets total token supply
     * @return uint256 Total supply in wei
     */
    function totalSupply() external view returns (uint256);
}
