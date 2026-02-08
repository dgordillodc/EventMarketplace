// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity 0.8.28;

/**
 * =============================================================================
 * @title EventTicketHub - Decentralized Event Ticket Management System
 * =============================================================================
 * 
 * @author David Gordillo
 * @notice A comprehensive smart contract for managing events and ticket sales on the blockchain
 * @dev This contract implements a complete ticketing system with the following features:
 *      - User registration and profile management
 *      - Event creation with multiple ticket tiers
 *      - Ticket purchasing, transfer, and validation
 *      - Event lifecycle management (Draft → Active → SoldOut/Completed/Cancelled)
 *      - Marketplace integration for secondary ticket sales
 * 
 * @custom:version 2.0.0 (Updated for EventMarketplace integration)
 * @custom:original-version 1.0.0
 * 
 * =============================================================================
 * * MARKETPLACE INTEGRATION:
 * =============================================================================
 * 
 * This version includes marketplace integration features:
 *   - approvedMarketplaces mapping: Track authorized marketplace contracts
 *   - approveMarketplace(): Owner can authorize marketplace contracts
 *   - revokeMarketplace(): Owner can revoke marketplace authorization
 *   - transferTicketFromMarketplace(): Allows approved marketplaces to transfer tickets
 *   - isTicketTransferable(): View function to check if a ticket can be transferred
 *   - getTicketOwner(): View function to get ticket owner (for marketplace queries)
 * 
 * These additions enable the EventMarketplace to facilitate secondary sales
 * while maintaining security through access control.
 * 
 * =============================================================================
 */

 contract EventTicketHub {

    // =========================================================================
    //                         STATE VARIABLES
    // =========================================================================    

    /// @notice Counter for generating unique event IDs
    /// @dev Starts at 1 and increments with each new event
    uint256 public nextEventId = 1;
    
    /// @notice Counter for generating unique ticket IDs
    /// @dev Starts at 1 and increments with each new ticket
    uint256 public nextTicketId = 1;
    
    /// @notice Total number of events created on the platform
    /// @dev Useful for global statistics
    uint256 public totalEvents = 0;
    
    /// @notice Total number of tickets sold on the platform
    /// @dev Useful for global statistics
    uint256 public totalTickets = 0; 

    /// @notice Contract owner address (deployer)
    /// @dev Required for marketplace authorization
    address public owner;

    // =========================================================================
    //                     MARKETPLACE INTEGRATION
    // =========================================================================

    /// @notice Mapping of approved marketplace contracts
    /// @dev Only approved marketplaces can call transferTicketFromMarketplace
    mapping(address => bool) public approvedMarketplaces;

    // =========================================================================
    //                               ENUMS
    // =========================================================================   

    /**
    * @notice Possible states in an event's lifecycle
    * @dev Normal flow: Draft → Active → SoldOut/Completed
    *      An event can be cancelled from any state except Completed
    */
    enum EventStatus { 
        Draft,      // 0 - Created but not active, tickets cannot be purchased
        Active,     // 1 - Open for ticket sales
        SoldOut,    // 2 - All tickets sold, event not yet held
        Cancelled,  // 3 - Event cancelled, tickets invalidated
        Completed   // 4 - Event successfully finished
    }

    /**
    * @notice Available ticket types with different access levels
    * @dev Each type has its own independent inventory and pricing
    *      This enables differentiated pricing strategies
    * 
    * Access Hierarchy:
    *   General   → Basic event access
    *   VIP       → Basic access + exclusive VIP areas
    *   Backstage → Full access including restricted areas
    */
    enum TicketType { 
        General,    // 0 - Standard admission, most affordable
        VIP,        // 1 - VIP access with additional benefits
        Backstage   // 2 - Full access including backstage, most exclusive
    }

    /**
    * @notice Event categories supported by the platform
    * @dev Categories help users filter and search for events
    *      Can also be used for statistics and analytics
    */
    enum EventCategory {
        Concert,    // 0 - Music concerts and live performances
        Sports,     // 1 - Sports events (matches, competitions)
        Conference, // 2 - Professional conferences and talks
        Festival,   // 3 - Multi-day festivals
        Theater     // 4 - Theater plays and artistic performances
    }

    // =========================================================================
    //                              STRUCTS
    // =========================================================================  

    /**
     * @notice Structure containing all information about an event
     * @dev This structure is comprehensive as events have many attributes.
     *      Stored in the `events` mapping indexed by event ID.
     */
    struct Event {
        // --- Identification ---
        uint256 id;             // Unique event ID, generated sequentially
        string name;            // Event name (e.g., "Mad Cool Festival 2026")
        string venue;           // Event location (e.g., "Madrid")
        
        // --- Timing ---
        uint256 eventDate;      // Event date (timestamp or YYYYMMDD format)
        
        // --- Ownership and State ---
        address organizer;      // Address of the organizer who created the event
        EventStatus status;     // Current event status (Draft, Active, etc.)
        EventCategory category; // Event category (Concert, Sports, etc.)
        
        // --- Ticket Inventory (Total Capacity) ---
        uint256 generalTicketsTotal;    // Total General ticket capacity
        uint256 vipTicketsTotal;        // Total VIP ticket capacity
        uint256 backstageTicketsTotal;  // Total Backstage ticket capacity
        
        // --- Ticket Inventory (Sold) ---
        uint256 generalTicketsSold;     // General tickets already sold
        uint256 vipTicketsSold;         // VIP tickets already sold
        uint256 backstageTicketsSold;   // Backstage tickets already sold
        
        // --- Pricing (in base currency units) ---
        uint256 generalPrice;    // Price per General ticket
        uint256 vipPrice;        // Price per VIP ticket
        uint256 backstagePrice;  // Price per Backstage ticket
        
        // --- Control ---
        bool exists;            // Flag to verify if the event exists
    }
    
    /**
     * @notice Structure representing a purchased ticket
     * @dev Each ticket is unique and associated with an event and owner.
     *      Tickets can be transferred between registered users.
     */
    struct Ticket {
        uint256 id;             // Unique ticket ID
        uint256 eventId;        // ID of the associated event
        address owner;          // Address of the current owner
        TicketType ticketType;  // Ticket type (General, VIP, Backstage)
        bool isUsed;            // True if the ticket has been used at the event
        bool isValid;           // True if the ticket is valid (not cancelled)
    }
    
    /**
     * @notice User profile on the platform
     * @dev Stores user information and statistics.
     *      Registration is required to purchase tickets or create events.
     */
    struct UserProfile {
        address userAddress;        // User's wallet address
        string displayName;         // Display name on the platform
        uint256 eventsCreated;      // Counter of events created
        uint256 ticketsPurchased;   // Counter of tickets purchased
        bool isRegistered;          // True if the user is registered
    } 

    // =========================================================================
    //                             MAPPINGS
    // =========================================================================         

    /// @notice Stores all events indexed by their ID
    /// @dev Usage: events[eventId] to access a specific event
    mapping(uint256 => Event) internal events;
    
    /// @notice Stores all tickets indexed by their ID
    /// @dev Usage: tickets[ticketId] to access a specific ticket
    mapping(uint256 => Ticket) public tickets;
    
    /// @notice Stores user profiles indexed by address
    /// @dev Usage: users[userAddress] to access a user's profile
    mapping(address => UserProfile) public users;
    
    /// @notice List of attendees per event
    /// @dev Usage: eventAttendees[eventId] returns array of addresses
    ///      Allows knowing who will attend each event
    mapping(uint256 => address[]) public eventAttendees;
    
    /// @notice List of ticket IDs per user
    /// @dev Usage: userTicketIds[userAddress] returns array of ticket IDs
    ///      Allows a user to see all their tickets
    mapping(address => uint256[]) public userTicketIds;

    // =========================================================================
    //                              ARRAYS
    // =========================================================================

    /// @notice Array containing all created event IDs
    /// @dev Allows listing/iterating all platform events
    uint256[] public allEventIds;

    // =========================================================================
    //                     CUSTOM ERRORS
    // =========================================================================

    /// @notice Error when caller is not the contract owner
    error NotOwner();
    
    /// @notice Error when marketplace is not approved
    error MarketplaceNotApproved();
    
    /// @notice Error when ticket cannot be transferred
    error TicketNotTransferable();

    // =========================================================================
    //                            MODIFIERS
    // =========================================================================

    /**
     * @notice Verifies that an event exists
     * @dev Prevents operations on non-existent events
     * @param eventId_ ID of the event to verify
     */
    modifier eventMustExist(uint256 eventId_) {
        if (!events[eventId_].exists) revert();
        _;
    }
    
    /**
     * @notice Verifies that an event is in Active status
     * @dev Tickets can only be purchased for active events
     * @param eventId_ ID of the event to verify
     */
    modifier eventMustBeActive(uint256 eventId_) {
        if (events[eventId_].status != EventStatus.Active) revert();
        _;
    }
    
    /**
     * @notice Verifies that the user is registered
     * @dev Registration is required to purchase tickets or create events
     * @param user_ Address of the user to verify
     */
    modifier userMustBeRegistered(address user_) {
        if (!users[user_].isRegistered) revert();
        _;
    }
    
    /**
     * @notice Verifies that the event is in Draft status
     * @dev Only draft events can be activated
     * @param eventId_ ID of the event to verify
     */
    modifier eventMustBeDraft(uint256 eventId_) {
        if (events[eventId_].status != EventStatus.Draft) revert();
        _;
    }
    
    /**
     * @notice Verifies that the event is not completed
     * @dev A completed event cannot be modified
     * @param eventId_ ID of the event to verify
     */
    modifier eventNotCompleted(uint256 eventId_) {
        if (events[eventId_].status == EventStatus.Completed) revert();
        _;
    }
    
    /**
     * @notice Verifies that the event is not cancelled
     * @dev A cancelled event cannot be modified
     * @param eventId_ ID of the event to verify
     */
    modifier eventNotCancelled(uint256 eventId_) {
        if (events[eventId_].status == EventStatus.Cancelled) revert();
        _;
    }

    /**
     * @notice Verifies that the caller is the contract owner
     * @dev Required for marketplace authorization functions
     */
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /**
     * @notice Verifies that the caller is an approved marketplace
     * @dev Required for transferTicketFromMarketplace
     */
    modifier onlyApprovedMarketplace() {
        if (!approvedMarketplaces[msg.sender]) revert MarketplaceNotApproved();
        _;
    }

    // =========================================================================
    //                              EVENTS
    // =========================================================================

    /**
     * @notice Emitted when a new event is created
     * @dev Allows frontend to display notifications for new events
     * @param eventId Unique ID of the created event
     * @param name Event name
     * @param organizer Organizer's address
     * @param category Event category
     */
    event EventCreated(
        uint256 eventId, 
        string name, 
        address organizer, 
        EventCategory category
    );
    
    /**
     * @notice Emitted when an event's status changes
     * @dev Useful for updating UIs when an event is activated, cancelled, etc.
     * @param eventId Event ID
     * @param newStatus New event status
     */
    event EventStatusChanged(
        uint256 eventId, 
        EventStatus newStatus
    );
    
    /**
     * @notice Emitted when a ticket is purchased
     * @dev Record of all purchases for auditing and analytics
     * @param ticketId Unique ID of the purchased ticket
     * @param eventId Event ID
     * @param buyer Buyer's address
     * @param ticketType Type of ticket purchased
     */
    event TicketPurchased(
        uint256 ticketId, 
        uint256 eventId, 
        address buyer, 
        TicketType ticketType
    );
    
    /**
     * @notice Emitted when a ticket is used at the event
     * @dev Allows verifying actual attendance vs tickets sold
     * @param ticketId ID of the used ticket
     * @param eventId Event ID
     * @param attendee Attendee's address
     */
    event TicketUsed(
        uint256 ticketId, 
        uint256 eventId, 
        address attendee
    );
    
    /**
     * @notice Emitted when a ticket is transferred to another user
     * @dev Record of the ticket's ownership chain
     * @param ticketId ID of the transferred ticket
     * @param fromUser Previous owner's address
     * @param toUser New owner's address
     */
    event TicketTransferred(
        uint256 ticketId, 
        address fromUser, 
        address toUser
    );
    
    /**
     * @notice Emitted when a new user registers
     * @dev Useful for user growth analytics
     * @param userAddress Registered user's address
     * @param displayName Name chosen by the user
     */
    event UserRegistered(
        address userAddress, 
        string displayName
    ); 

    /**
     * @notice Emitted when a marketplace is approved
     * @param marketplace Address of the approved marketplace
     */
    event MarketplaceApproved(address indexed marketplace);

    /**
     * @notice Emitted when a marketplace is revoked
     * @param marketplace Address of the revoked marketplace
     */
    event MarketplaceRevoked(address indexed marketplace);

    // =========================================================================
    //                           CONSTRUCTOR
    // =========================================================================

    /**
     * @notice Constructor sets the contract owner
     * @dev Owner is needed for marketplace authorization
     */
    constructor() {
        owner = msg.sender;
    }

    // =========================================================================
    //                  MARKETPLACE FUNCTIONS
    // =========================================================================

    /**
     * @notice Approve a marketplace contract to transfer tickets
     * @dev Only owner can call. Approved marketplaces can facilitate secondary sales.
     * @param marketplace_ Address of the marketplace contract to approve
     * 
     * Emits: {MarketplaceApproved}
     */
    function approveMarketplace(address marketplace_) external onlyOwner {
        if (marketplace_ == address(0)) revert();
        approvedMarketplaces[marketplace_] = true;
        emit MarketplaceApproved(marketplace_);
    }

    /**
     * @notice Revoke a marketplace contract's approval
     * @dev Only owner can call. Revoked marketplaces can no longer transfer tickets.
     * @param marketplace_ Address of the marketplace contract to revoke
     * 
     * Emits: {MarketplaceRevoked}
     */
    function revokeMarketplace(address marketplace_) external onlyOwner {
        approvedMarketplaces[marketplace_] = false;
        emit MarketplaceRevoked(marketplace_);
    }

    /**
     * @notice Transfer a ticket through an approved marketplace
     * @dev Only approved marketplaces can call this function.
     *      This enables secondary ticket sales while maintaining security.
     * 
     * Requirements:
     * - Caller must be an approved marketplace
     * - from_ must be the current ticket owner
     * - Ticket must be valid and not used
     * - to_ must be a registered user
     * - Associated event must not be cancelled
     * 
     * Emits: {TicketTransferred}
     * 
     * @param ticketId_ ID of the ticket to transfer
     * @param from_ Current owner's address
     * @param to_ New owner's address
     */
    function transferTicketFromMarketplace(
        uint256 ticketId_,
        address from_,
        address to_
    ) 
        external 
        onlyApprovedMarketplace 
        userMustBeRegistered(to_)
    {
        // Validate current ownership
        if (tickets[ticketId_].owner != from_) revert TicketNotTransferable();
        
        // Validate ticket is valid
        if (!tickets[ticketId_].isValid) revert TicketNotTransferable();
        
        // Validate ticket hasn't been used
        if (tickets[ticketId_].isUsed) revert TicketNotTransferable();
        
        // Validate event is not cancelled
        uint256 eventId = tickets[ticketId_].eventId;
        if (events[eventId].status == EventStatus.Cancelled) revert TicketNotTransferable();
        
        // Update ticket owner
        tickets[ticketId_].owner = to_;
        
        // Add ticket to new owner's list
        userTicketIds[to_].push(ticketId_);
        
        // Update new owner's statistics
        users[to_].ticketsPurchased = users[to_].ticketsPurchased + 1;
        
        // Emit transfer event
        emit TicketTransferred(ticketId_, from_, to_);
    }

    /**
     * @notice Check if a ticket can be transferred (for marketplace queries)
     * @dev View function - no gas cost when called externally
     * @param ticketId_ ID of the ticket to check
     * @return bool True if ticket can be transferred
     */
    function isTicketTransferable(uint256 ticketId_) external view returns (bool) {
        Ticket memory tkt = tickets[ticketId_];
        
        // Must be valid and not used
        if (!tkt.isValid || tkt.isUsed) return false;
        
        // Event must not be cancelled
        if (events[tkt.eventId].status == EventStatus.Cancelled) return false;
        
        return true;
    }

    /**
     * @notice Get the owner of a ticket (for marketplace queries)
     * @dev View function - no gas cost when called externally
     * @param ticketId_ ID of the ticket to query
     * @return address Owner's address
     */
    function getTicketOwner(uint256 ticketId_) external view returns (address) {
        return tickets[ticketId_].owner;
    }

    /**
     * @notice Get ticket price by event and type (for marketplace queries)
     * @dev View function to help marketplace calculate prices
     * @param eventId_ ID of the event
     * @param ticketType_ Type of ticket
     * @return uint256 Original ticket price
     */
    function getTicketPrice(uint256 eventId_, TicketType ticketType_) 
        external 
        view 
        eventMustExist(eventId_)
        returns (uint256) 
    {
        if (ticketType_ == TicketType.General) {
            return events[eventId_].generalPrice;
        }
        if (ticketType_ == TicketType.VIP) {
            return events[eventId_].vipPrice;
        }
        return events[eventId_].backstagePrice;
    }

    // =========================================================================
    //                         USER FUNCTIONS
    // =========================================================================

    /**
     * @notice Registers a new user on the platform
     * @dev Registration is required before purchasing tickets or creating events.
     *      Each address can only register once.
     * 
     * Emits: {UserRegistered} with the user's address and name
     * 
     * @param userAddress_ Address of the user to register
     * @param displayName_ Name to display on the platform
     * 
     * Usage Example:
     *   registerUser(0x123..., "Pablo Fernández")
     */
    function registerUser(address userAddress_, string memory displayName_) public {
        // Validation: verify user is not already registered
        // This prevents duplicate registrations
        if (users[userAddress_].isRegistered) revert();
        
        // Create new user profile in memory
        UserProfile memory newUser;
        newUser.userAddress = userAddress_;
        newUser.displayName = displayName_;
        newUser.eventsCreated = 0;
        newUser.ticketsPurchased = 0;
        newUser.isRegistered = true;
        
        // Save to storage (persistent on blockchain)
        users[userAddress_] = newUser;
        
        // Emit event so frontend can display confirmation
        emit UserRegistered(userAddress_, displayName_);
    }

    // =========================================================================
    //                    EVENT MANAGEMENT FUNCTIONS
    // =========================================================================

    /**
     * @notice Creates a new event (step 1: basic info)
     * @param organizer_ Organizer's address
     * @param name_ Event name
     * @param venue_ Event location
     * @param eventDate_ Event date
     * @param category_ Event category
     */
    function createEvent(
        address organizer_,
        string memory name_,
        string memory venue_,
        uint256 eventDate_,
        EventCategory category_
    ) public userMustBeRegistered(organizer_) {
        
        uint256 eventId = nextEventId;
        nextEventId = nextEventId + 1;
        
        events[eventId].id = eventId;
        events[eventId].name = name_;
        events[eventId].venue = venue_;
        events[eventId].eventDate = eventDate_;
        events[eventId].organizer = organizer_;
        events[eventId].status = EventStatus.Draft;
        events[eventId].category = category_;
        events[eventId].exists = true;
        
        allEventIds.push(eventId);
        users[organizer_].eventsCreated = users[organizer_].eventsCreated + 1;
        totalEvents = totalEvents + 1;
        
        emit EventCreated(eventId, name_, organizer_, category_);
    }

    /**
     * @notice Configures tickets for an event (step 2: tickets and prices)
     * @param eventId_ ID of the event
     * @param generalTotal_ Total General tickets
     * @param vipTotal_ Total VIP tickets
     * @param backstageTotal_ Total Backstage tickets
     * @param generalPrice_ Price per General ticket
     * @param vipPrice_ Price per VIP ticket
     * @param backstagePrice_ Price per Backstage ticket
     */
    function setEventTickets(
        uint256 eventId_,
        uint256 generalTotal_,
        uint256 vipTotal_,
        uint256 backstageTotal_,
        uint256 generalPrice_,
        uint256 vipPrice_,
        uint256 backstagePrice_
    ) public eventMustExist(eventId_) eventMustBeDraft(eventId_) {
        
        events[eventId_].generalTicketsTotal = generalTotal_;
        events[eventId_].vipTicketsTotal = vipTotal_;
        events[eventId_].backstageTicketsTotal = backstageTotal_;
        events[eventId_].generalTicketsSold = 0;
        events[eventId_].vipTicketsSold = 0;
        events[eventId_].backstageTicketsSold = 0;
        events[eventId_].generalPrice = generalPrice_;
        events[eventId_].vipPrice = vipPrice_;
        events[eventId_].backstagePrice = backstagePrice_;
    }

    /**
     * @notice Activates an event to allow ticket sales
     * @dev Changes status from Draft to Active.
     *      Once active, users can purchase tickets.
     * 
     * Requirements:
     * - Event must exist
     * - Event must be in Draft status
     * 
     * Emits: {EventStatusChanged} with the new Active status
     * 
     * @param eventId_ ID of the event to activate
     */
    function activateEvent(uint256 eventId_) 
        public 
        eventMustExist(eventId_) 
        eventMustBeDraft(eventId_) 
    {
        // Change status to Active - tickets can now be purchased
        events[eventId_].status = EventStatus.Active;
        
        // Notify the status change
        emit EventStatusChanged(eventId_, EventStatus.Active);
    }
    
    /**
     * @notice Cancels an event
     * @dev An event can be cancelled if it hasn't been completed yet.
     * 
     * Requirements:
     * - Event must exist
     * - Event must not already be Completed or Cancelled
     * 
     * Emits: {EventStatusChanged} with the new Cancelled status
     * 
     * @param eventId_ ID of the event to cancel
     */
    function cancelEvent(uint256 eventId_) 
        public 
        eventMustExist(eventId_) 
        eventNotCompleted(eventId_)
        eventNotCancelled(eventId_)
    {
        // Change status to Cancelled
        events[eventId_].status = EventStatus.Cancelled;
        
        // Notify the status change
        emit EventStatusChanged(eventId_, EventStatus.Cancelled);
    }
    
    /**
     * @notice Marks an event as completed
     * @dev Used when the event has already taken place.
     * 
     * Requirements:
     * - Event must exist
     * - Event must be in Active or SoldOut status
     * - Event must not be cancelled
     * 
     * Emits: {EventStatusChanged} with the new Completed status
     * 
     * @param eventId_ ID of the event to complete
     */
    function completeEvent(uint256 eventId_) 
        public 
        eventMustExist(eventId_)
        eventNotCancelled(eventId_)
    {
        // Get current status for validation
        EventStatus currentStatus = events[eventId_].status;
        
        // Can only complete if Active or SoldOut
        if (currentStatus != EventStatus.Active) {
            if (currentStatus != EventStatus.SoldOut) revert();
        }
        
        // Change status to Completed
        events[eventId_].status = EventStatus.Completed;
        
        // Notify the status change
        emit EventStatusChanged(eventId_, EventStatus.Completed);
    }

    // =========================================================================
    //                        TICKET FUNCTIONS
    // =========================================================================

    /**
     * @notice Purchases a ticket for an event
     * @dev User must be registered and the event must be active.
     *      Availability is verified based on the requested ticket type.
     *      If all tickets are sold, the event changes to SoldOut.
     * 
     * Requirements:
     * - Buyer must be registered
     * - Event must exist
     * - Event must be in Active status
     * - Tickets of the requested type must be available
     * 
     * Emits: 
     * - {TicketPurchased} with purchase details
     * - {EventStatusChanged} if the event becomes SoldOut
     * 
     * @param buyer_ Buyer's address
     * @param eventId_ ID of the event to purchase a ticket for
     * @param ticketType_ Type of ticket to purchase (General, VIP, Backstage)
     * 
     * Usage Example:
     *   purchaseTicket(0x123..., 1, TicketType.VIP)
     */
    function purchaseTicket(
        address buyer_,
        uint256 eventId_, 
        TicketType ticketType_
    ) 
        public 
        userMustBeRegistered(buyer_)
        eventMustExist(eventId_) 
        eventMustBeActive(eventId_) 
    {
        // ==========================================
        // STEP 1: Verify ticket availability
        // ==========================================
        
        if (ticketType_ == TicketType.General) {
            if (events[eventId_].generalTicketsSold >= events[eventId_].generalTicketsTotal) revert();
        }
        if (ticketType_ == TicketType.VIP) {
            if (events[eventId_].vipTicketsSold >= events[eventId_].vipTicketsTotal) revert();
        }
        if (ticketType_ == TicketType.Backstage) {
            if (events[eventId_].backstageTicketsSold >= events[eventId_].backstageTicketsTotal) revert();
        }
        
        // ==========================================
        // STEP 2: Create the new ticket
        // ==========================================
        
        uint256 ticketId = nextTicketId;
        nextTicketId = nextTicketId + 1;
        
        Ticket memory newTicket;
        newTicket.id = ticketId;
        newTicket.eventId = eventId_;
        newTicket.owner = buyer_;
        newTicket.ticketType = ticketType_;
        newTicket.isUsed = false;
        newTicket.isValid = true;
        
        tickets[ticketId] = newTicket;
        
        // ==========================================
        // STEP 3: Update sales counters
        // ==========================================
        
        if (ticketType_ == TicketType.General) {
            events[eventId_].generalTicketsSold = events[eventId_].generalTicketsSold + 1;
        }
        if (ticketType_ == TicketType.VIP) {
            events[eventId_].vipTicketsSold = events[eventId_].vipTicketsSold + 1;
        }
        if (ticketType_ == TicketType.Backstage) {
            events[eventId_].backstageTicketsSold = events[eventId_].backstageTicketsSold + 1;
        }
        
        // ==========================================
        // STEP 4: Update relationships and statistics
        // ==========================================
        
        userTicketIds[buyer_].push(ticketId);
        eventAttendees[eventId_].push(buyer_);
        users[buyer_].ticketsPurchased = users[buyer_].ticketsPurchased + 1;
        totalTickets = totalTickets + 1;
        
        // ==========================================
        // STEP 5: Check if event is now SoldOut
        // ==========================================
        
        uint256 totalAvailable = events[eventId_].generalTicketsTotal 
                                + events[eventId_].vipTicketsTotal 
                                + events[eventId_].backstageTicketsTotal;
                                
        uint256 totalSold = events[eventId_].generalTicketsSold 
                          + events[eventId_].vipTicketsSold 
                          + events[eventId_].backstageTicketsSold;
        
        if (totalSold >= totalAvailable) {
            events[eventId_].status = EventStatus.SoldOut;
            emit EventStatusChanged(eventId_, EventStatus.SoldOut);
        }
        
        // ==========================================
        // STEP 6: Emit purchase event
        // ==========================================
        emit TicketPurchased(ticketId, eventId_, buyer_, ticketType_);
    }
    
    /**
     * @notice Transfers a ticket to another registered user
     * @dev Enables resale or gifting of tickets between users.
     *      The ticket maintains its validity but changes owner.
     * 
     * Requirements:
     * - Current owner must match currentOwner_
     * - Ticket must be valid and unused
     * - New owner must be registered
     * 
     * Emits: {TicketTransferred} with transfer details
     * 
     * @param ticketId_ ID of the ticket to transfer
     * @param currentOwner_ Address of the current owner
     * @param newOwner_ Address of the new owner
     */
    function transferTicket(
        uint256 ticketId_, 
        address currentOwner_,
        address newOwner_
    ) 
        public 
        userMustBeRegistered(newOwner_) 
    {
        // Validate that currentOwner_ is the actual owner
        if (tickets[ticketId_].owner != currentOwner_) revert();
        
        // Validate that the ticket is valid
        if (!tickets[ticketId_].isValid) revert();
        
        // Validate that the ticket hasn't been used
        if (tickets[ticketId_].isUsed) revert();
        
        // Update the ticket owner
        tickets[ticketId_].owner = newOwner_;
        
        // Add ticket to new owner's list
        userTicketIds[newOwner_].push(ticketId_);
        
        // Update new owner's statistics
        users[newOwner_].ticketsPurchased = users[newOwner_].ticketsPurchased + 1;
        
        // Emit transfer event
        emit TicketTransferred(ticketId_, currentOwner_, newOwner_);
    }
    
    /**
     * @notice Uses a ticket to access the event
     * @dev Marks the ticket as used. Once used, it cannot be used again
     *      or transferred.
     * 
     * Requirements:
     * - Owner must match owner_
     * - Ticket must be valid
     * - Ticket must not already be used
     * - Associated event must not be cancelled
     * 
     * Emits: {TicketUsed} with usage details
     * 
     * @param ticketId_ ID of the ticket to use
     * @param owner_ Address of the ticket owner
     */
    function useTicket(uint256 ticketId_, address owner_) public {
        // Validate that owner_ is the actual owner
        if (tickets[ticketId_].owner != owner_) revert();
        
        // Validate that the ticket is valid
        if (!tickets[ticketId_].isValid) revert();
        
        // Validate that it hasn't been used before
        if (tickets[ticketId_].isUsed) revert();
        
        // Get the associated event
        uint256 eventId = tickets[ticketId_].eventId;
        
        // Validate that the event is not cancelled
        if (events[eventId].status == EventStatus.Cancelled) revert();
        
        // Mark the ticket as used
        tickets[ticketId_].isUsed = true;
        
        // Emit usage event
        emit TicketUsed(ticketId_, eventId, owner_);
    }

    // =========================================================================
    //                          VIEW FUNCTIONS
    // =========================================================================
    // View functions don't modify state and don't cost gas when called
    // externally. They are ideal for frontend queries.
    // =========================================================================

    /**
     * @notice Gets the basic details of an event
     * @param eventId_ ID of the event to query
     * @return id Event ID
     * @return name Event name
     * @return venue Event location
     * @return eventDate Event date
     * @return organizer Organizer's address
     * @return status Current event status
     * @return category Event category
     */
    function getEventDetails(uint256 eventId_) 
        public 
        view 
        eventMustExist(eventId_) 
        returns (
            uint256 id,
            string memory name,
            string memory venue,
            uint256 eventDate,
            address organizer,
            EventStatus status,
            EventCategory category
        ) 
    {
        Event memory evt = events[eventId_];
        return (
            evt.id, 
            evt.name, 
            evt.venue, 
            evt.eventDate, 
            evt.organizer, 
            evt.status, 
            evt.category
        );
    }
    
    /**
     * @notice Gets ticket inventory information for an event
     * @param eventId_ ID of the event to query
     * @return generalTotal Total General tickets
     * @return generalSold General tickets sold
     * @return vipTotal Total VIP tickets
     * @return vipSold VIP tickets sold
     * @return backstageTotal Total Backstage tickets
     * @return backstageSold Backstage tickets sold
     */
    function getEventTicketInfo(uint256 eventId_) 
        public 
        view 
        eventMustExist(eventId_) 
        returns (
            uint256 generalTotal,
            uint256 generalSold,
            uint256 vipTotal,
            uint256 vipSold,
            uint256 backstageTotal,
            uint256 backstageSold
        ) 
    {
        Event memory evt = events[eventId_];
        return (
            evt.generalTicketsTotal,
            evt.generalTicketsSold,
            evt.vipTicketsTotal,
            evt.vipTicketsSold,
            evt.backstageTicketsTotal,
            evt.backstageTicketsSold
        );
    }
    
    /**
     * @notice Gets prices for all ticket types of an event
     * @param eventId_ ID of the event to query
     * @return generalPrice General ticket price
     * @return vipPrice VIP ticket price
     * @return backstagePrice Backstage ticket price
     */
    function getEventPrices(uint256 eventId_) 
        public 
        view 
        eventMustExist(eventId_) 
        returns (
            uint256 generalPrice,
            uint256 vipPrice,
            uint256 backstagePrice
        ) 
    {
        Event memory evt = events[eventId_];
        return (evt.generalPrice, evt.vipPrice, evt.backstagePrice);
    }
    
    /**
     * @notice Gets the details of a ticket
     * @param ticketId_ ID of the ticket to query
     * @return id Ticket ID
     * @return eventId Associated event ID
     * @return ticketOwner Owner's address
     * @return ticketType Ticket type
     * @return isUsed Whether the ticket has been used
     * @return isValid Whether the ticket is valid
     */
    function getTicketDetails(uint256 ticketId_) 
        public 
        view 
        returns (
            uint256 id,
            uint256 eventId,
            address ticketOwner,
            TicketType ticketType,
            bool isUsed,
            bool isValid
        ) 
    {
        Ticket memory tkt = tickets[ticketId_];
        return (
            tkt.id, 
            tkt.eventId, 
            tkt.owner, 
            tkt.ticketType, 
            tkt.isUsed, 
            tkt.isValid
        );
    }
    
    /**
     * @notice Gets a user's profile
     * @param user_ Address of the user to query
     * @return userAddress User's address
     * @return displayName Display name
     * @return eventsCreated Number of events created
     * @return ticketsPurchased Number of tickets purchased
     * @return isRegistered Whether they are registered
     */
    function getUserProfile(address user_) 
        public 
        view 
        returns (
            address userAddress,
            string memory displayName,
            uint256 eventsCreated,
            uint256 ticketsPurchased,
            bool isRegistered
        ) 
    {
        UserProfile memory profile = users[user_];
        return (
            profile.userAddress, 
            profile.displayName, 
            profile.eventsCreated, 
            profile.ticketsPurchased, 
            profile.isRegistered
        );
    }
    
    /**
     * @notice Gets all ticket IDs owned by a user
     * @param user_ User's address
     * @return Array of ticket IDs
     */
    function getUserTickets(address user_) public view returns (uint256[] memory) {
        return userTicketIds[user_];
    }
    
    /**
     * @notice Gets all attendee addresses for an event
     * @param eventId_ Event ID
     * @return Array of attendee addresses
     */
    function getEventAttendees(uint256 eventId_) public view returns (address[] memory) {
        return eventAttendees[eventId_];
    }
    
    /**
     * @notice Gets all event IDs on the platform
     * @return Array of all event IDs
     */
    function getAllEvents() public view returns (uint256[] memory) {
        return allEventIds;
    }
    
    /**
     * @notice Gets global platform statistics
     * @return eventsCount Total events created
     * @return ticketsCount Total tickets sold
     */
    function getPlatformStats() 
        public 
        view 
        returns (uint256 eventsCount, uint256 ticketsCount) 
    {
        return (totalEvents, totalTickets);
    }
    
    /**
     * @notice Calculates remaining tickets of a specific type for an event
     * @param eventId_ Event ID
     * @param ticketType_ Ticket type to query
     * @return Number of remaining tickets
     */
    function getTicketsRemaining(uint256 eventId_, TicketType ticketType_) 
        public 
        view 
        eventMustExist(eventId_) 
        returns (uint256) 
    {
        if (ticketType_ == TicketType.General) {
            return events[eventId_].generalTicketsTotal - events[eventId_].generalTicketsSold;
        }
        if (ticketType_ == TicketType.VIP) {
            return events[eventId_].vipTicketsTotal - events[eventId_].vipTicketsSold;
        }
        return events[eventId_].backstageTicketsTotal - events[eventId_].backstageTicketsSold;
    }    

}
