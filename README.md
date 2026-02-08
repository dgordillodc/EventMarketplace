# EventMarketplace

> Decentralized secondary ticket marketplace with loyalty-based discounts

[![Solidity](https://img.shields.io/badge/Solidity-0.8.28-363636?logo=solidity)](https://soliditylang.org/)
[![License](https://img.shields.io/badge/License-LGPL--3.0-blue.svg)](LICENSE)

## Overview

EventMarketplace is a decentralized platform for event ticket resale. It connects three smart contracts that work together to provide a complete event management solution with an integrated loyalty program.

## Architecture

```
┌─────────────────┐      ┌─────────────────┐      ┌─────────────────┐
│ EventTicketHub  │◄────►│ EventMarketplace│◄────►│   EventToken    │
│    (Tickets)    │      │    (Market)     │      │   (Discounts)   │
└─────────────────┘      └─────────────────┘      └─────────────────┘
       │                         │                        │
  Ticket Data              Listing/Sales              Discounts
  Transfers                ETH Handling               Tier System
```

| Contract | Purpose | Description |
|----------|---------|-------------|
| **EventToken** | ERC-20 loyalty token | Staking, tiers, discounts. Deployed on Arbitrum One |
| **EventTicketHub** | Event & ticket management | Users, events, ticket sales, validation |
| **EventMarketplace** | Secondary market | Listings, purchases with discounts, fees |

**EventToken on Arbitrum One:** [`0x030ae3125a9cdAD35B933D4f92CccdE78934A778`](https://arbiscan.io/address/0x030ae3125a9cdAD35B933D4f92CccdE78934A778)

## Features

- **Ticket Listings** — Users can list their tickets for sale at any price
- **Automatic Discounts** — Buyers receive discounts based on their loyalty tier (0–20%)
- **Configurable Fees** — Marketplace fee adjustable by owner (default 2.5%, max 10%)
- **Secure Transfers** — Implements Checks-Effects-Interactions pattern
- **Excess Refunds** — Automatically returns overpayment to buyers

## Discount System

Buyers earn discounts by staking EVTK tokens:

| Tier | Min Points | Discount | How to Reach |
|------|------------|----------|--------------|
| Bronze | 0 | 0% | Default |
| Silver | 100 | 5% | Stake 100 EVTK (Flexible) |
| Gold | 500 | 10% | Stake 500 EVTK (Flexible) |
| Platinum | 1000 | 20% | Stake 500 EVTK (Committed) |

## Quick Start

### Prerequisites

- Solidity ^0.8.28
- Remix IDE (recommended) or Hardhat/Foundry
- OpenZeppelin Contracts (for EventToken compilation)

### Project Structure

All contracts needed to test the full ecosystem are included in this repository:

```
EventMarketplace/
├── README.md
├── TESTING_GUIDE.md               ← 30 comprehensive tests
├── LICENSE
├── contracts/
│   ├── EventMarketplace.sol       ← Main contract (this project)
│   ├── EventTicketHub.sol         ← Ticket management (ecosystem dependency)
│   ├── EventToken.sol             ← ERC-20 loyalty token (ecosystem dependency)
│   └── interfaces/
│       ├── IEventTicketHub.sol
│       └── IEventToken.sol
```

> **Note:** `EventToken.sol` and `EventTicketHub.sol` are included as ecosystem dependencies so you can test the full system. EventToken requires OpenZeppelin contracts to compile.

### Deployment Order (Remix IDE)

```
1. Compile all contracts (Solidity 0.8.28)
2. Deploy EventToken("EventToken", "EVTK", <ownerAddress>)
3. Deploy EventTicketHub()
4. Deploy EventMarketplace(<ticketHubAddress>, <eventTokenAddress>)
5. Call EventTicketHub.approveMarketplace(<marketplaceAddress>)
```

### Basic Usage

```solidity
// Seller: List a ticket for sale
marketplace.createListing(ticketId, priceInWei);

// Buyer: Check price with their discount applied
(uint256 original, uint256 discount, uint256 finalPrice) = marketplace.calculatePrice(listingId, buyerAddress);

// Buyer: Purchase the ticket (send ETH >= finalPrice)
marketplace.buyListing{value: finalPrice}(listingId);
```

## Purchase Flow

```
Buyer calls buyListing() with ETH
         │
         ▼
Query EventToken for buyer's discount (0–2000 basis points)
         │
         ▼
Calculate: finalPrice = originalPrice - discount
         │
         ▼
Validate: msg.value >= finalPrice
         │
         ▼
Calculate: fee = finalPrice × 2.5%
           sellerProceeds = finalPrice - fee
         │
         ▼
Update state (Checks-Effects-Interactions)
         │
         ▼
Send ETH to seller via call()
         │
         ▼
Transfer ticket via EventTicketHub
         │
         ▼
Refund excess ETH to buyer (if any)
```

## Contract Interface

### Core Functions

| Function | Description |
|----------|-------------|
| `createListing(ticketId, price)` | List a ticket for sale |
| `cancelListing(listingId)` | Cancel your listing |
| `buyListing(listingId)` | Purchase a listed ticket (payable) |
| `calculatePrice(listingId, buyer)` | Preview price with discount |
| `getBuyerDiscount(buyer)` | Get buyer's tier and discount |

### Admin Functions

| Function | Description |
|----------|-------------|
| `setMarketplaceFee(newFee)` | Update fee in basis points (max 1000 = 10%) |
| `withdrawFees()` | Withdraw accumulated marketplace fees |
| `setTicketHub(address)` | Update EventTicketHub reference |
| `setEventToken(address)` | Update EventToken reference |

### View Functions

| Function | Description |
|----------|-------------|
| `getListing(listingId)` | Get listing details |
| `getSellerListings(seller)` | Get all listings by seller |
| `getStats()` | Get marketplace statistics |

## Technical Details

### Custom Errors

Gas-efficient error handling (9 custom errors):

```solidity
error NotOwner();              error NotSeller();
error ListingNotFound();       error ListingNotActive();
error InsufficientPayment();   error TransferFailed();
error TicketNotTransferable(); error InvalidPrice();
error CannotBuyOwnListing();
```

### Events

```solidity
event ListingCreated(uint256 indexed listingId, uint256 indexed ticketId, address indexed seller, uint256 price);
event ListingSold(uint256 indexed listingId, uint256 indexed ticketId, address indexed seller, address buyer, uint256 price, uint256 finalPrice, uint256 discount);
event ListingCancelled(uint256 indexed listingId, uint256 indexed ticketId, address indexed seller);
event FeeUpdated(uint256 oldFee, uint256 newFee);
event FeesWithdrawn(address indexed to, uint256 amount);
event EtherReceived(address indexed sender, uint256 amount);
```

### Security

- **Checks-Effects-Interactions** — State updated before external calls
- **Reentrancy Protection** — Fees reset before withdrawal
- **Access Control** — Owner-only admin functions, marketplace approval system
- **Input Validation** — All parameters validated with custom errors
- **Safe ETH Transfers** — Uses `call()` instead of `transfer()`

### Gas Optimization

- Custom errors instead of require strings
- Tight variable packing in structs
- Minimal storage operations
- View functions for read queries

## Testing

See [TESTING_GUIDE.md](TESTING_GUIDE.md) for a complete test suite with **30 tests** organized in 7 phases covering deployment, listings, cancellations, purchases with discounts, admin functions, and edge cases.

## Technology Stack

| Technology | Purpose |
|------------|---------|
| Solidity 0.8.28 | Smart contract language |
| OpenZeppelin | ERC-20 base (EventToken) |
| NatSpec | Contract documentation |
| Custom Errors | Gas-efficient error handling |

## Author

**David Gordillo**

[![GitHub](https://img.shields.io/badge/GitHub-dgordillodc-181717?logo=github)](https://github.com/dgordillodc)
[![LinkedIn](https://img.shields.io/badge/LinkedIn-Connect-0A66C2?logo=linkedin)](https://www.linkedin.com/in/david-gordillo-del-caño-6321031ab)

## License

This project is licensed under the LGPL-3.0 License.
