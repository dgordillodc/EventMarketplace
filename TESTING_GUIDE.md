# Testing Guide - EventMarketplace

Complete test suite for EventMarketplace with step-by-step instructions for Remix IDE.

---

## Prerequisites

1. Open [Remix IDE](https://remix.ethereum.org)
2. Create contract files in the contracts/ folder
3. Compile with **Solidity 0.8.28**
4. Deploy to **Remix VM (Cancun)**

## Test Accounts

| Account | Address | Role |
|---------|---------|------|
| Account 1 | 0x5B38Da6a701c568545dCfcB03FcB875f56beddC4 | Owner / Organizer |
| Account 2 | 0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2 | Seller (has ticket) |
| Account 3 | 0x4B20993Bc481177ec7E8f571ceCaE8A9e22C02db | Buyer (Gold tier) |

---

## Deployment Order

**IMPORTANT:** Contracts must be deployed in this exact order:

| Step | Contract | Constructor | Example Address |
|------|----------|-------------|-----------------|
| 1 | EventToken | (none) | 0xTOKEN |
| 2 | EventTicketHub | (none) | 0xTICKET |
| 3 | EventMarketplace | (0xTICKET, 0xTOKEN) | 0xMARKET |
| 4 | Call approveMarketplace | (0xMARKET) on EventTicketHub | - |

---

## Complete Test Suite (30 Tests)

### PHASE 1: Initial State Verification

#### Test 1: Contract Deployment

| Call | Expected |
|------|----------|
| `owner()` | Account 1 address |
| `marketplaceFee()` | `250` (2.5%) |
| `PERCENTAGE_BASE()` | `10000` |
| `nextListingId()` | `1` |

#### Test 2: Verify External Contract References

| Call | Expected |
|------|----------|
| `ticketHub()` | EventTicketHub address |
| `eventToken()` | EventToken address |

#### Test 3: Verify Initial Stats

Call `getStats()`:

| Field | Expected |
|-------|----------|
| totalListings | 0 |
| totalSales | 0 |
| totalVolume | 0 |
| accumulatedFees | 0 |

---

### PHASE 2: Environment Setup

#### Test 4: Register Users in EventTicketHub

With Account 1 (Owner), call in EventTicketHub:

```
registerUser(
    userAddress_: 0x5B38Da6a701c568545dCfcB03FcB875f56beddC4
    displayName_: "Organizer"
)
registerUser(
    userAddress_: 0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2
    displayName_: "Seller"
)
registerUser(
    userAddress_: 0x4B20993Bc481177ec7E8f571ceCaE8A9e22C02db
    displayName_: "Buyer"
)
```

**Expected:** UserRegistered event emitted for each

#### Test 5: Create an Event in EventTicketHub

With Account 1, call:

```
createEvent(
    organizer_: 0x5B38Da6a701c568545dCfcB03FcB875f56beddC4
    name_: "Test Concert"
    venue_: "Madrid Arena"
    eventDate_: 1735689600
    category_: 0
)
```

**Expected:** EventCreated event with eventId = 1

#### Test 6: Configure Event Tickets

```
setEventTickets(
    eventId_: 1
    generalTotal_: 100
    vipTotal_: 20
    backstageTotal_: 5
    generalPrice_: 1000000000000000000
    vipPrice_: 2000000000000000000
    backstagePrice_: 5000000000000000000
)
```

Parameters: eventId=1, 100 General (1 ETH), 20 VIP (2 ETH), 5 Backstage (5 ETH)

**Expected:** Transaction successful

#### Test 7: Activate Event

```
activateEvent(eventId_: 1)
```

**Expected:** EventStatusChanged event with status = Active (1)

#### Test 8: Purchase Ticket for Seller

Switch to Account 2 (Seller) and call:

```
purchaseTicket(
    buyer_: 0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2
    eventId_: 1
    ticketType_: 1
)
```

Parameters: buyer, eventId=1, ticketType=1 (VIP)

**Expected:** TicketPurchased event with ticketId = 1

#### Test 9: Stake for Gold Tier (EventToken)

With Account 3 (Buyer), in EventToken stake to get Gold tier:

```
stake(
    amount_: 500000000000000000000
    lockPeriod_: 1
)
```

Parameters: 500 EVTK, Standard lock (1.5x = 750 points = Gold)

**Expected:** getTierOf(Account3) = 2 (Gold), getDiscountOf(Account3) = 1000 (10%)

---

### PHASE 3: Create Listings

#### Test 10: Create Listing (Success)

Switch to Account 2 (Seller, ticket owner), call in EventMarketplace:

```
createListing(
    ticketId_: 1
    price_: 2000000000000000000
)
```

Parameters: ticketId=1, price=2 ETH

**Expected:** ListingCreated event with listingId=1, ticketId=1, seller=Account2, price=2 ETH

#### Test 11: Verify Created Listing

```
getListing(listingId_: 1)
```

| Field | Expected |
|-------|----------|
| listingId | 1 |
| ticketId | 1 |
| seller | Account 2 |
| price | 2000000000000000000 |
| status | 0 (Active) |

#### Test 12: Verify Updated Mappings

| Call | Expected |
|------|----------|
| `isTicketListed(1)` | true |
| `getSellerListings(Account2)` | [1] |
| `totalListings()` | 1 |

#### Test 13: Create Listing with Zero Price (Should Fail)

```
createListing(
    ticketId_: 2
    price_: 0
)
```

**Expected:** Transaction reverted - InvalidPrice()

#### Test 14: Create Listing for Someone Else's Ticket (Should Fail)

Switch to Account 3 (not owner of ticketId=1):

```
createListing(
    ticketId_: 1
    price_: 1000000000000000000
)
```

**Expected:** Transaction reverted - TicketNotTransferable() (ticket is already listed, checked before ownership)

#### Test 15: List Already Listed Ticket (Should Fail)

Switch to Account 2:

```
createListing(
    ticketId_: 1
    price_: 3000000000000000000
)
```

**Expected:** Transaction reverted - TicketNotTransferable()

---

### PHASE 4: Cancel Listings

#### Test 16: Cancel Own Listing (Success)

With Account 2 (seller):

```
cancelListing(listingId_: 1)
```

**Expected:** ListingCancelled event, getListing(1).status = 2 (Cancelled)

#### Test 17: Cancel Someone Else's Listing (Should Fail)

First recreate listing with Account 2, then switch to Account 3:

```
cancelListing(listingId_: 2)
```

**Expected:** Transaction reverted - NotSeller()

#### Test 18: Cancel Non-existent Listing (Should Fail)

```
cancelListing(listingId_: 999)
```

**Expected:** Transaction reverted - ListingNotFound()

---

### PHASE 5: Purchase Listings

#### Test 19: Calculate Price with Discount

Check price Account 3 (Gold, 10% discount) will pay:

```
calculatePrice(
    listingId_: 2
    buyer_: 0x4B20993Bc481177ec7E8f571ceCaE8A9e22C02db
)
```

| Field | Expected |
|-------|----------|
| originalPrice | 2000000000000000000 (2 ETH) |
| discount | 1000 (10%) |
| finalPrice | 1800000000000000000 (1.8 ETH) |

#### Test 20: Purchase Listing (Success)

Switch to Account 3, send 2 ETH (will receive 0.2 ETH change):

```
buyListing(listingId_: 2) with value = 2000000000000000000
```

**Expected:** 
- ListingSold event emitted
- Account 2 (seller) receives 1.755 ETH (1.8 - 2.5% fee)
- Account 3 receives the ticket (ticketId=1)
- Account 3 receives 0.2 ETH change
- Marketplace accumulates 0.045 ETH fee

#### Test 21: Verify Ticket Transfer

In EventTicketHub:

```
getTicketOwner(ticketId_: 1)
```

**Expected:** Account 3 (buyer)

#### Test 22: Verify Post-Sale Stats

```
getStats()
```

| Field | Expected |
|-------|----------|
| totalSales | 1 |
| totalVolume | 1800000000000000000 |
| accumulatedFees | 45000000000000000 (0.045 ETH) |

#### Test 23: Purchase Own Listing (Should Fail)

With Account 2, create listing then try to buy it:

```
buyListing(listingId_: 3) with value = 2 ETH
```

**Expected:** Transaction reverted - CannotBuyOwnListing()

#### Test 24: Purchase with Insufficient Payment (Should Fail)

```
buyListing(listingId_: 3) with value = 1 ETH
```

**Expected:** Transaction reverted - InsufficientPayment()

---

### PHASE 6: Admin Functions

#### Test 25: Update Marketplace Fee

With Account 1 (Owner):

```
setMarketplaceFee(newFee_: 300)
```

**Expected:** FeeUpdated(250, 300) event, marketplaceFee() = 300 (3%)

#### Test 26: Excessive Fee (Should Fail)

```
setMarketplaceFee(newFee_: 1500)
```

**Expected:** Transaction reverted - "Fee too high"

#### Test 27: Withdraw Fees

With Account 1:

```
withdrawFees()
```

**Expected:** 
- FeesWithdrawn event
- accumulatedFees = 0
- Account 1 receives 0.045 ETH

#### Test 28: Withdraw Without Fees (Should Fail)

```
withdrawFees()
```

**Expected:** Transaction reverted - "No fees to withdraw"

#### Test 29: Update Fee Without Being Owner (Should Fail)

Switch to Account 2:

```
setMarketplaceFee(newFee_: 100)
```

**Expected:** Transaction reverted - NotOwner()

---

### PHASE 7: receive() and fallback() Functions

#### Test 30: Send ETH Directly to Contract

Send 0.1 ETH directly to the contract address (without calling a function):

**Expected:** EtherReceived event emitted, contract balance increases

---

## Test Results Summary

| # | Test | Function | Status |
|---|------|----------|--------|
| 1 | Deployment | constructor | Pass |
| 2 | External references | ticketHub, eventToken | Pass |
| 3 | Initial stats | getStats | Pass |
| 4 | Register users | registerUser | Pass |
| 5 | Create event | createEvent | Pass |
| 6 | Configure tickets | setEventTickets | Pass |
| 7 | Activate event | activateEvent | Pass |
| 8 | Purchase ticket | purchaseTicket | Pass |
| 9 | Stake for tier | stake | Pass |
| 10 | Create listing | createListing | Pass |
| 11 | Verify listing | getListing | Pass |
| 12 | Verify mappings | isTicketListed | Pass |
| 13 | Zero price | createListing | Fails correctly |
| 14 | Wrong owner | createListing | Fails correctly (TicketNotTransferable) |
| 15 | Already listed | createListing | Fails correctly |
| 16 | Cancel own | cancelListing | Pass |
| 17 | Cancel other's | cancelListing | Fails correctly |
| 18 | Cancel non-existent | cancelListing | Fails correctly |
| 19 | Calculate price | calculatePrice | Pass |
| 20 | Purchase listing | buyListing | Pass |
| 21 | Verify transfer | getTicketOwner | Pass |
| 22 | Post-sale stats | getStats | Pass |
| 23 | Buy own | buyListing | Fails correctly |
| 24 | Insufficient payment | buyListing | Fails correctly |
| 25 | Update fee | setMarketplaceFee | Pass |
| 26 | Excessive fee | setMarketplaceFee | Fails correctly |
| 27 | Withdraw fees | withdrawFees | Pass |
| 28 | Withdraw empty | withdrawFees | Fails correctly |
| 29 | Admin without perms | setMarketplaceFee | Fails correctly |
| 30 | receive() | direct send | Pass |

**Result: 30/30 tests passing (100%)**

---

## Quick Reference: Discounts

| Tier | Points Required | Discount | Example (2 ETH) |
|------|-----------------|----------|-----------------|
| Bronze | 0 - 99 | 0% | Pays 2 ETH |
| Silver | 100 - 499 | 5% | Pays 1.9 ETH |
| Gold | 500 - 999 | 10% | Pays 1.8 ETH |
| Platinum | 1000+ | 20% | Pays 1.6 ETH |

---

## Fee Calculation

With 2.5% fee (250 basis points):

| Final Price | Fee | Seller Receives |
|-------------|-----|-----------------|
| 1 ETH | 0.025 ETH | 0.975 ETH |
| 1.8 ETH | 0.045 ETH | 1.755 ETH |
| 2 ETH | 0.05 ETH | 1.95 ETH |

Formula: `fee = finalPrice * 250 / 10000`
