// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity 0.8.28;

/**
 * @title IEventTicketHub - Ticket Management Interface
 * @author David Gordillo
 * @notice Interface for interacting with the EventTicketHub contract
 * @dev Defines functions required for EventMarketplace to:
 *      - Transfer tickets between users
 *      - Verify ownership and transferability
 *      - Query ticket information
 */
interface IEventTicketHub {

    // =========================================================================
    //                               ENUMS
    // =========================================================================

    /**
     * @notice Available ticket types
     */
    enum TicketType {
        General,    // 0 - Standard admission
        VIP,        // 1 - Preferential access
        Backstage   // 2 - Full access
    }

    // =========================================================================
    //                        TRANSFER FUNCTIONS
    // =========================================================================

    /**
     * @notice Transfers a ticket through an approved marketplace
     * @dev Can only be called by approved marketplace contracts
     * @param ticketId_ ID of the ticket to transfer
     * @param from_ Address of the current owner (seller)
     * @param to_ Address of the new owner (buyer)
     */
    function transferTicketFromMarketplace(
        uint256 ticketId_,
        address from_,
        address to_
    ) external;

    // =========================================================================
    //                        QUERY FUNCTIONS
    // =========================================================================

    /**
     * @notice Checks if a ticket can be transferred
     * @param ticketId_ ID of the ticket to check
     * @return bool true if the ticket can be transferred
     */
    function isTicketTransferable(uint256 ticketId_) external view returns (bool);

    /**
     * @notice Gets the current owner of a ticket
     * @param ticketId_ ID of the ticket
     * @return address Owner's address
     */
    function getTicketOwner(uint256 ticketId_) external view returns (address);

    /**
     * @notice Gets the price of a ticket by event and type
     * @param eventId_ ID of the event
     * @param ticketType_ Type of ticket
     * @return uint256 Price in wei
     */
    function getTicketPrice(uint256 eventId_, TicketType ticketType_) external view returns (uint256);

    /**
     * @notice Gets complete ticket information
     * @param ticketId_ ID of the ticket
     * @return id Ticket ID
     * @return eventId Event ID it belongs to
     * @return ticketOwner Owner's address
     * @return ticketType Type of ticket (General/VIP/Backstage)
     * @return isUsed Whether it has been used
     * @return isValid Whether it is valid
     */
    function getTicketDetails(uint256 ticketId_) external view returns (
        uint256 id,
        uint256 eventId,
        address ticketOwner,
        TicketType ticketType,
        bool isUsed,
        bool isValid
    );

    /**
     * @notice Gets user profile information
     * @param user_ User's address
     * @return userAddress User's address
     * @return displayName Display name
     * @return eventsCreated Events created
     * @return ticketsPurchased Tickets purchased
     * @return isRegistered Whether registered
     */
    function getUserProfile(address user_) external view returns (
        address userAddress,
        string memory displayName,
        uint256 eventsCreated,
        uint256 ticketsPurchased,
        bool isRegistered
    );
}
