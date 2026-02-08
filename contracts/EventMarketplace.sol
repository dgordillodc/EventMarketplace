// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity 0.8.28;

/**
 * @title EventMarketplace - Secondary Ticket Marketplace
 * @author David Gordillo
 * @notice Decentralized marketplace for event ticket resale with
 *         loyalty-based discounts from the EventToken ecosystem.
 * 
 * @dev Ecosystem Architecture:
 * 
 *   ┌─────────────────┐      ┌─────────────────┐      ┌─────────────────┐
 *   │ EventTicketHub  │◄────►│ EventMarketplace│◄────►│   EventToken    │
 *   │    (Tickets)    │      │    (Market)     │      │   (Discounts)   │
 *   └─────────────────┘      └─────────────────┘      └─────────────────┘
 * 
 * Purchase Flow:
 *   1. Seller lists ticket on marketplace
 *   2. Buyer calls buyListing() with ETH
 *   3. Marketplace queries EventToken for buyer's discount
 *   4. Final price calculated (original - discount)
 *   5. ETH sent to seller via call()
 *   6. Ticket transferred via EventTicketHub
 * 
 * Features:
 *   - Configurable marketplace fee (default 2.5%)
 *   - Automatic discounts by loyalty tier (0-20%)
 *   - Automatic refund of excess ETH
 *   - Reentrancy protection via Checks-Effects-Interactions
 * 
 * @custom:version 1.0.0
 */

import "./interfaces/IEventTicketHub.sol";
import "./interfaces/IEventToken.sol";

contract EventMarketplace {

    // =========================================================================
    //                              CUSTOM ERRORS
    // =========================================================================
    
    /// @notice Thrown when caller is not the contract owner
    error NotOwner();
    
    /// @notice Thrown when caller is not the listing seller
    error NotSeller();
    
    /// @notice Thrown when listing does not exist
    error ListingNotFound();
    
    /// @notice Thrown when listing is not active
    error ListingNotActive();
    
    /// @notice Thrown when payment amount is insufficient
    error InsufficientPayment();
    
    /// @notice Thrown when ETH transfer fails
    error TransferFailed();
    
    /// @notice Thrown when ticket is not transferable
    error TicketNotTransferable();
    
    /// @notice Thrown when price is zero
    error InvalidPrice();
    
    /// @notice Thrown when trying to buy own listing
    error CannotBuyOwnListing();

    // =========================================================================
    //                               ENUMS
    // =========================================================================

    /**
     * @notice Status of a marketplace listing
     * @dev Listings can only be purchased when Active
     */
    enum ListingStatus {
        Active,     // 0 - Available for purchase
        Sold,       // 1 - Already sold
        Cancelled   // 2 - Cancelled by seller
    }

    // =========================================================================
    //                              STRUCTS
    // =========================================================================

    /**
     * @notice Information about a ticket listing
     * @dev Stored in the listings mapping
     */
    struct Listing {
        uint256 listingId;      // Unique listing ID
        uint256 ticketId;       // ID of the ticket being sold
        address seller;         // Address of the seller
        uint256 price;          // Price in wei
        ListingStatus status;   // Current status
        uint256 createdAt;      // Timestamp of creation
    }

    // =========================================================================
    //                         STATE VARIABLES
    // =========================================================================

    /// @notice Contract owner (deployer)
    address public owner;

    /// @notice Reference to EventTicketHub contract
    IEventTicketHub public ticketHub;

    /// @notice Reference to EventToken contract
    IEventToken public eventToken;

    /// @notice Counter for generating unique listing IDs
    uint256 public nextListingId = 1;

    /// @notice Total number of listings created
    uint256 public totalListings = 0;

    /// @notice Total number of successful sales
    uint256 public totalSales = 0;

    /// @notice Total volume in ETH (wei)
    uint256 public totalVolume = 0;

    /// @notice Marketplace fee in basis points (100 = 1%)
    /// @dev Fee is deducted from seller's proceeds
    uint256 public marketplaceFee = 250; // 2.5% default

    /// @notice Accumulated fees available for withdrawal
    uint256 public accumulatedFees = 0;

    /// @notice Percentage base for calculations (100% = 10000)
    uint256 public constant PERCENTAGE_BASE = 10000;

    // =========================================================================
    //                             MAPPINGS
    // =========================================================================

    /// @notice All listings indexed by listing ID
    mapping(uint256 => Listing) public listings;

    /// @notice Listings by seller address
    mapping(address => uint256[]) public sellerListings;

    /// @notice Check if a ticket is currently listed
    mapping(uint256 => bool) public isTicketListed;

    // =========================================================================
    //                              EVENTS
    // =========================================================================

    /**
     * @notice Emitted when a new listing is created
     * @param listingId Unique listing ID
     * @param ticketId Ticket being sold
     * @param seller Seller's address
     * @param price Listing price in wei
     */
    event ListingCreated(
        uint256 indexed listingId,
        uint256 indexed ticketId,
        address indexed seller,
        uint256 price
    );

    /**
     * @notice Emitted when a listing is sold
     * @param listingId Listing ID
     * @param ticketId Ticket sold
     * @param seller Seller's address
     * @param buyer Buyer's address
     * @param price Original price
     * @param finalPrice Price after discount
     * @param discount Discount applied (basis points)
     */
    event ListingSold(
        uint256 indexed listingId,
        uint256 indexed ticketId,
        address indexed seller,
        address buyer,
        uint256 price,
        uint256 finalPrice,
        uint256 discount
    );

    /**
     * @notice Emitted when a listing is cancelled
     * @param listingId Listing ID
     * @param ticketId Ticket ID
     * @param seller Seller's address
     */
    event ListingCancelled(
        uint256 indexed listingId,
        uint256 indexed ticketId,
        address indexed seller
    );

    /**
     * @notice Emitted when marketplace fee is updated
     * @param oldFee Previous fee
     * @param newFee New fee
     */
    event FeeUpdated(uint256 oldFee, uint256 newFee);

    /**
     * @notice Emitted when fees are withdrawn
     * @param to Recipient address
     * @param amount Amount withdrawn
     */
    event FeesWithdrawn(address indexed to, uint256 amount);

    /**
     * @notice Emitted when ETH is received directly
     * @param sender Address that sent ETH
     * @param amount Amount received
     */
    event EtherReceived(address indexed sender, uint256 amount);

    // =========================================================================
    //                            MODIFIERS
    // =========================================================================

    /**
     * @notice Restricts function to contract owner
     */
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /**
     * @notice Validates that a listing exists and is active
     * @param listingId_ ID of the listing to validate
     */
    modifier validListing(uint256 listingId_) {
        if (listings[listingId_].listingId == 0) revert ListingNotFound();
        if (listings[listingId_].status != ListingStatus.Active) revert ListingNotActive();
        _;
    }

    // =========================================================================
    //                           CONSTRUCTOR
    // =========================================================================

    /**
     * @notice Initialize the marketplace with external contract addresses
     * @dev Both addresses must be valid deployed contracts
     * @param ticketHub_ Address of EventTicketHub contract
     * @param eventToken_ Address of EventToken contract
     */
    constructor(address ticketHub_, address eventToken_) {
        owner = msg.sender;
        ticketHub = IEventTicketHub(ticketHub_);
        eventToken = IEventToken(eventToken_);
    }

    // =========================================================================
    //                       RECEIVE / FALLBACK
    // =========================================================================

    /**
     * @notice Receive ETH sent directly to contract
     * @dev Required for contract to receive ETH without data
     */
    receive() external payable {
        emit EtherReceived(msg.sender, msg.value);
    }

    /**
     * @notice Fallback for calls with data that don't match any function
     * @dev Also receives ETH if sent with unrecognized function calls
     */
    fallback() external payable {
        emit EtherReceived(msg.sender, msg.value);
    }

    // =========================================================================
    //                       LISTING FUNCTIONS
    // =========================================================================

    /**
     * @notice Create a new listing to sell a ticket
     * @dev Seller must own the ticket and ticket must be transferable
     * 
     * Requirements:
     *   - Caller must own the ticket
     *   - Ticket must not be already listed
     *   - Ticket must be transferable (valid, not used, event not cancelled)
     *   - Price must be greater than 0
     * 
     * Emits: {ListingCreated}
     * 
     * @param ticketId_ ID of the ticket to sell
     * @param price_ Price in wei
     * @return listingId The ID of the created listing
     */
    function createListing(uint256 ticketId_, uint256 price_) 
        external 
        returns (uint256 listingId) 
    {
        // Validate price
        if (price_ == 0) revert InvalidPrice();
        
        // Check ticket is not already listed
        if (isTicketListed[ticketId_]) revert TicketNotTransferable();
        
        // Verify caller owns the ticket
        address ticketOwner = ticketHub.getTicketOwner(ticketId_);
        if (ticketOwner != msg.sender) revert NotSeller();
        
        // Verify ticket is transferable
        if (!ticketHub.isTicketTransferable(ticketId_)) revert TicketNotTransferable();
        
        // Create listing
        listingId = nextListingId;
        nextListingId = nextListingId + 1;
        
        listings[listingId] = Listing({
            listingId: listingId,
            ticketId: ticketId_,
            seller: msg.sender,
            price: price_,
            status: ListingStatus.Active,
            createdAt: block.timestamp
        });
        
        // Update tracking
        sellerListings[msg.sender].push(listingId);
        isTicketListed[ticketId_] = true;
        totalListings = totalListings + 1;
        
        emit ListingCreated(listingId, ticketId_, msg.sender, price_);
        
        return listingId;
    }

    /**
     * @notice Cancel an active listing
     * @dev Only the seller can cancel their listing
     * 
     * Requirements:
     *   - Listing must exist and be active
     *   - Caller must be the seller
     * 
     * Emits: {ListingCancelled}
     * 
     * @param listingId_ ID of the listing to cancel
     */
    function cancelListing(uint256 listingId_) 
        external 
        validListing(listingId_) 
    {
        Listing storage listing = listings[listingId_];
        
        // Only seller can cancel
        if (listing.seller != msg.sender) revert NotSeller();
        
        // Update status
        listing.status = ListingStatus.Cancelled;
        isTicketListed[listing.ticketId] = false;
        
        emit ListingCancelled(listingId_, listing.ticketId, msg.sender);
    }

    /**
     * @notice Purchase a listed ticket
     * @dev Buyer sends ETH, receives ticket, seller receives payment minus fees
     * 
     * Flow:
     *   1. Validate listing and payment
     *   2. Query buyer's discount from EventToken
     *   3. Calculate final price (original - discount)
     *   4. Calculate marketplace fee
     *   5. Send ETH to seller via call()
     *   6. Transfer ticket via EventTicketHub
     *   7. Refund excess ETH to buyer
     * 
     * Requirements:
     *   - Listing must exist and be active
     *   - Buyer cannot be the seller
     *   - Payment must be sufficient (after discount)
     * 
     * Emits: {ListingSold}
     * 
     * @param listingId_ ID of the listing to purchase
     */
    function buyListing(uint256 listingId_) 
        external 
        payable 
        validListing(listingId_) 
    {
        Listing storage listing = listings[listingId_];
        
        // Cannot buy own listing
        if (listing.seller == msg.sender) revert CannotBuyOwnListing();
        
        // Get buyer's discount from EventToken
        uint256 discount = eventToken.getDiscountOf(msg.sender);
        
        // Calculate final price
        uint256 originalPrice = listing.price;
        uint256 discountAmount = (originalPrice * discount) / PERCENTAGE_BASE;
        uint256 finalPrice = originalPrice - discountAmount;
        
        // Validate payment
        if (msg.value < finalPrice) revert InsufficientPayment();
        
        // Calculate marketplace fee
        uint256 feeAmount = (finalPrice * marketplaceFee) / PERCENTAGE_BASE;
        uint256 sellerProceeds = finalPrice - feeAmount;
        
        // Update state BEFORE external calls (Checks-Effects-Interactions)
        listing.status = ListingStatus.Sold;
        isTicketListed[listing.ticketId] = false;
        
        totalSales = totalSales + 1;
        totalVolume = totalVolume + finalPrice;
        accumulatedFees = accumulatedFees + feeAmount;
        
        // Transfer ETH to seller using call()
        (bool success, ) = listing.seller.call{value: sellerProceeds}("");
        if (!success) revert TransferFailed();
        
        // Transfer ticket through EventTicketHub
        ticketHub.transferTicketFromMarketplace(
            listing.ticketId,
            listing.seller,
            msg.sender
        );
        
        // Refund excess ETH to buyer
        uint256 excess = msg.value - finalPrice;
        if (excess > 0) {
            (bool refundSuccess, ) = msg.sender.call{value: excess}("");
            if (!refundSuccess) revert TransferFailed();
        }
        
        emit ListingSold(
            listingId_,
            listing.ticketId,
            listing.seller,
            msg.sender,
            originalPrice,
            finalPrice,
            discount
        );
    }

    // =========================================================================
    //                        VIEW FUNCTIONS
    // =========================================================================

    /**
     * @notice Get listing details
     * @param listingId_ ID of the listing
     * @return listing Full listing struct
     */
    function getListing(uint256 listingId_) 
        external 
        view 
        returns (Listing memory listing) 
    {
        return listings[listingId_];
    }

    /**
     * @notice Calculate the final price for a buyer including their discount
     * @dev Useful for frontend to show price before purchase
     * @param listingId_ ID of the listing
     * @param buyer_ Address of potential buyer
     * @return originalPrice Original listing price
     * @return discount Discount in basis points
     * @return finalPrice Price after discount
     */
    function calculatePrice(uint256 listingId_, address buyer_)
        external
        view
        returns (
            uint256 originalPrice,
            uint256 discount,
            uint256 finalPrice
        )
    {
        Listing memory listing = listings[listingId_];
        originalPrice = listing.price;
        
        discount = eventToken.getDiscountOf(buyer_);
        
        uint256 discountAmount = (originalPrice * discount) / PERCENTAGE_BASE;
        finalPrice = originalPrice - discountAmount;
        
        return (originalPrice, discount, finalPrice);
    }

    /**
     * @notice Get all listings by a seller
     * @param seller_ Address of the seller
     * @return Array of listing IDs
     */
    function getSellerListings(address seller_) 
        external 
        view 
        returns (uint256[] memory) 
    {
        return sellerListings[seller_];
    }

    /**
     * @notice Get marketplace statistics
     * @return _totalListings Total listings created
     * @return _totalSales Total successful sales
     * @return _totalVolume Total ETH volume (wei)
     * @return _accumulatedFees Fees available for withdrawal
     */
    function getStats()
        external
        view
        returns (
            uint256 _totalListings,
            uint256 _totalSales,
            uint256 _totalVolume,
            uint256 _accumulatedFees
        )
    {
        return (totalListings, totalSales, totalVolume, accumulatedFees);
    }

    /**
     * @notice Get buyer's tier and discount from EventToken
     * @param buyer_ Address to check
     * @return tier Buyer's loyalty tier
     * @return discount Discount in basis points
     */
    function getBuyerDiscount(address buyer_)
        external
        view
        returns (IEventToken.Tier tier, uint256 discount)
    {
        tier = eventToken.getTierOf(buyer_);
        discount = eventToken.getDiscountOf(buyer_);
        return (tier, discount);
    }

    // =========================================================================
    //                        ADMIN FUNCTIONS
    // =========================================================================

    /**
     * @notice Update the marketplace fee
     * @dev Only owner can call. Fee is in basis points (100 = 1%)
     * @param newFee_ New fee (max 1000 = 10%)
     */
    function setMarketplaceFee(uint256 newFee_) external onlyOwner {
        require(newFee_ <= 1000, "Fee too high"); // Max 10%
        
        uint256 oldFee = marketplaceFee;
        marketplaceFee = newFee_;
        
        emit FeeUpdated(oldFee, newFee_);
    }

    /**
     * @notice Withdraw accumulated marketplace fees
     * @dev Only owner can call. Sends all accumulated fees to owner.
     * 
     * Emits: {FeesWithdrawn}
     */
    function withdrawFees() external onlyOwner {
        uint256 amount = accumulatedFees;
        require(amount > 0, "No fees to withdraw");
        
        accumulatedFees = 0;
        
        (bool success, ) = owner.call{value: amount}("");
        if (!success) revert TransferFailed();
        
        emit FeesWithdrawn(owner, amount);
    }

    /**
     * @notice Update EventTicketHub contract address
     * @dev Only owner can call. Use if contract is upgraded.
     * @param newTicketHub_ New contract address
     */
    function setTicketHub(address newTicketHub_) external onlyOwner {
        require(newTicketHub_ != address(0), "Invalid address");
        ticketHub = IEventTicketHub(newTicketHub_);
    }

    /**
     * @notice Update EventToken contract address
     * @dev Only owner can call. Use if contract is upgraded.
     * @param newEventToken_ New contract address
     */
    function setEventToken(address newEventToken_) external onlyOwner {
        require(newEventToken_ != address(0), "Invalid address");
        eventToken = IEventToken(newEventToken_);
    }
}
