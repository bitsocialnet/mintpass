// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {console} from "forge-std/console.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {MintPass} from "../../contracts/MintPass.sol";
import {MockAggregator} from "../../contracts/test/MockAggregator.sol";
import {MintPassFixture} from "./utils/MintPassFixture.sol";
import {MintPassHandler} from "./handlers/MintPassHandler.sol";

/**
 * @dev Stateful invariants for MintPass, deployed with the mainnet parameters and a mock feed.
 *
 * The fuzzer calls only the handler (see MintPassHandler). All `invariant_` functions below are
 * checked together, after every single handler call of a run (forge 1.10 runs one campaign per
 * test contract and reports it as "invariants"). In addition the handler compares every call
 * into the pass with what its model expects.
 */
contract MintPassInvariantTest is MintPassFixture {
    MintPass internal pass;
    MockAggregator internal feed;
    MintPassHandler internal handler;

    address[] internal holders;
    bytes32 internal codehash;

    function setUp() public {
        vm.warp(START);
        feed = new MockAggregator(FEED_DECIMALS, ETH_USD);
        pass = _deployProduction(makeAddr("payout0"), address(feed));
        handler = new MintPassHandler(pass, feed);
        holders = handler.holders();
        codehash = address(pass).codehash;

        bytes4[] memory selectors = new bytes4[](20);
        selectors[0] = MintPassHandler.buyForSelf.selector;
        selectors[1] = MintPassHandler.gift.selector;
        selectors[2] = MintPassHandler.renew.selector;
        selectors[3] = MintPassHandler.purchaseAnything.selector;
        selectors[4] = MintPassHandler.purchaseUnderpaying.selector;
        selectors[5] = MintPassHandler.quote.selector;
        selectors[6] = MintPassHandler.warp.selector;
        selectors[7] = MintPassHandler.warpToExpiry.selector;
        selectors[8] = MintPassHandler.feedUpdate.selector;
        selectors[9] = MintPassHandler.feedSetDecimals.selector;
        selectors[10] = MintPassHandler.feedBreak.selector;
        selectors[11] = MintPassHandler.proposePayout.selector;
        selectors[12] = MintPassHandler.acceptPayout.selector;
        selectors[13] = MintPassHandler.rotatePayout.selector;
        selectors[14] = MintPassHandler.payoutCallByAnyone.selector;
        selectors[15] = MintPassHandler.tryTransfer.selector;
        selectors[16] = MintPassHandler.tryApprove.selector;
        selectors[17] = MintPassHandler.tryBurn.selector;
        selectors[18] = MintPassHandler.setMood.selector;
        selectors[19] = MintPassHandler.forceEth.selector;
        targetContract(address(handler));
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    // ------------------------------------------------------------------------------------------
    // 1. The contract never retains ETH from purchases
    // ------------------------------------------------------------------------------------------

    function invariant_01_holdsNoEthFromPurchases() public view {
        assertEq(address(pass).balance, handler.ghost_forcedEth(), "the pass holds ETH nobody forced into it");
    }

    // ------------------------------------------------------------------------------------------
    // 2. Conservation of ETH
    // ------------------------------------------------------------------------------------------

    function invariant_02_everyWeiIsAccountedFor() public view {
        uint256 spent;
        uint256 earned;
        for (uint256 i = 0; i < holders.length; ++i) {
            address account = holders[i];
            spent += handler.ghost_spent(account);
            earned += handler.ghost_earned(account);
            if (account == address(pass)) continue; // covered by invariant 1
            // Each account holds what it was given, minus the quoted price of what it bought, plus
            // what it earned as payout. Anything else means a wrong charge or a wrong refund.
            assertEq(
                account.balance,
                handler.ghost_funded(account) + handler.ghost_earned(account) - handler.ghost_spent(account),
                "an account's balance is not funded + earned - spent"
            );
        }
        // Everything paid is what the payouts received. Any tracked address can become the payout
        // (see MintPassHandler.payoutCallByAnyone), so the sum runs over all of them.
        assertEq(spent, handler.ghost_totalPaid(), "sum spent != total paid");
        assertEq(earned, handler.ghost_totalPaid(), "sum earned != total paid");
    }

    // ------------------------------------------------------------------------------------------
    // 3. One token per address, forever
    // ------------------------------------------------------------------------------------------

    function invariant_03_oneTokenPerAddressForever() public {
        uint256 minted = _rawLastTokenId(pass);
        assertEq(minted, handler.minted(), "token id counter != number of first purchases");
        assertEq(handler.ghost_tokenIdChanges(), 0, "tokenOf changed after it was set");

        // Ids are contiguous from 1: every id up to the counter has one owner, whose token it is.
        for (uint256 tokenId = 1; tokenId <= minted; ++tokenId) {
            address owner = pass.ownerOf(tokenId);
            assertTrue(handler.isHolder(owner), "token owned by an address nobody bought for");
            assertEq(pass.tokenOf(owner), tokenId, "tokenOf(ownerOf(id)) != id");
        }
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 0));
        pass.ownerOf(0);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, minted + 1));
        pass.ownerOf(minted + 1);

        // The number of minted tokens is the number of distinct holders.
        uint256 distinctHolders;
        for (uint256 i = 0; i < holders.length; ++i) {
            uint256 tokenId = pass.tokenOf(holders[i]);
            if (tokenId == 0) continue;
            ++distinctHolders;
            assertLe(tokenId, minted, "tokenOf above the counter");
            assertEq(pass.ownerOf(tokenId), holders[i], "ownerOf(tokenOf(a)) != a");
            // Cannot fail by itself: the handler's observation is an earlier read of the same view,
            // and every change goes through the handler. The two assertions above are the test.
            assertEq(tokenId, handler.seenOf(holders[i]).tokenId, "tokenOf differs from the last observation");
        }
        assertEq(distinctHolders, minted, "minted count != distinct holders");
        assertEq(pass.tokenOf(address(0)), 0, "the zero address holds a token");
    }

    // ------------------------------------------------------------------------------------------
    // 4. Expiry only moves forward and never beyond MAX_PREPAID after a purchase
    // ------------------------------------------------------------------------------------------

    function invariant_04_expiryNeverDecreasesAndIsCapped() public view {
        assertEq(handler.ghost_expiryDecreases(), 0, "an expiry decreased");
        for (uint256 i = 0; i < holders.length; ++i) {
            uint256 tokenId = pass.tokenOf(holders[i]);
            if (tokenId == 0) continue;
            uint256 expiry = pass.expiresAt(tokenId);
            // Expiry only changes in a purchase, so the cap at the last purchase is the tightest
            // bound that holds at any later time.
            assertLe(
                expiry,
                handler.modelOf(holders[i]).lastPurchaseAt + MAX_PREPAID,
                "expiry beyond last purchase + MAX_PREPAID"
            );
            assertGt(expiry, handler.modelOf(holders[i]).lastPurchaseAt, "a purchase bought no time");
            // Cannot fail: `expiry` is read from a uint64. It documents the storage type only.
            assertLe(expiry, type(uint64).max, "expiry does not fit its storage field");
        }
    }

    // ------------------------------------------------------------------------------------------
    // 5. sinceOf is written once, at the first purchase
    // ------------------------------------------------------------------------------------------

    function invariant_05_sinceIsWrittenOnceAtTheFirstPurchase() public view {
        for (uint256 i = 0; i < holders.length; ++i) {
            address holder = holders[i];
            uint256 tokenId = pass.tokenOf(holder);
            uint256 since = pass.sinceOf(holder);
            assertEq(since != 0, tokenId != 0, "sinceOf != 0 must mean tokenOf != 0, and the reverse");
            // The handler read sinceOf after every call and counted each time the value changed.
            assertEq(handler.ghost_sinceWrites(holder), tokenId == 0 ? 0 : 1, "sinceOf written more than once");
            assertEq(since, handler.modelOf(holder).since, "sinceOf is not the time of the first purchase");
            if (tokenId == 0) continue;
            assertLe(since, _now(), "sinceOf in the future");
            assertLt(since, pass.expiresAt(tokenId), "since must be before expiresAt");
        }
        assertEq(pass.sinceOf(address(0)), 0, "the zero address has a since");
    }

    // ------------------------------------------------------------------------------------------
    // 6. balanceOf follows expiry
    // ------------------------------------------------------------------------------------------

    function invariant_06_balanceIsOneExactlyUntilExpiry() public view {
        assertEq(_now(), handler.ghost_now(), "the test and the handler disagree about the time");
        for (uint256 i = 0; i < holders.length; ++i) {
            address holder = holders[i];
            uint256 tokenId = pass.tokenOf(holder);
            uint256 expiry = tokenId == 0 ? 0 : pass.expiresAt(tokenId);
            uint256 expected = _now() < expiry ? 1 : 0;
            assertEq(pass.balanceOf(holder), expected, "balanceOf is not 1 exactly while now < expiresAt");
            assertEq(pass.isValid(holder), expected == 1, "isValid disagrees with balanceOf");
            // The same against the expiry the handler computed.
            assertEq(
                pass.balanceOf(holder),
                _now() < handler.modelOf(holder).expiresAt ? 1 : 0,
                "balanceOf disagrees with the model's expiry"
            );
        }
        assertFalse(pass.isValid(address(0)), "the zero address holds a valid pass");
    }

    // ------------------------------------------------------------------------------------------
    // 7. Soulbound
    // ------------------------------------------------------------------------------------------

    function invariant_07_tokensNeverMoveAndAreNeverApproved() public view {
        address[] memory order = handler.mintOrder();
        for (uint256 i = 0; i < order.length; ++i) {
            uint256 tokenId = i + 1;
            assertEq(pass.ownerOf(tokenId), order[i], "a token changed owner");
            assertEq(_rawOwner(pass, tokenId), order[i], "raw owner slot differs from ownerOf");
            assertEq(pass.getApproved(tokenId), address(0), "a token has an approved address");
            assertEq(_rawTokenApproval(pass, tokenId), 0, "raw approval slot is set");
            assertTrue(pass.locked(tokenId), "a minted token is not locked");
        }
        // A different pairing of owner and operator on every call, so all pairs get checked.
        uint256 shift = handler.summary().calls;
        for (uint256 i = 0; i < holders.length; ++i) {
            address operator = holders[(i + shift) % holders.length];
            assertFalse(pass.isApprovedForAll(holders[i], operator), "an operator is approved");
            assertEq(_rawOperatorApproval(pass, holders[i], operator), 0, "raw operator approval slot is set");
        }
        // The event log says the same: one mint Transfer and one Locked per token, nothing else.
        assertEq(handler.ghost_mintEvents(), order.length, "Transfer events != mints");
        assertEq(handler.ghost_lockedEvents(), order.length, "Locked events != mints");
        assertEq(handler.ghost_unexpectedEvents(), 0, "a transfer, approval or unknown event was emitted");
    }

    // ------------------------------------------------------------------------------------------
    // 8. Payout rotation
    // ------------------------------------------------------------------------------------------

    function invariant_08_payoutChangesOnlyByAcceptance() public view {
        address payout = pass.payout();
        // ghost_payout is written in one place: after acceptPayout succeeded for the pending address.
        assertEq(payout, handler.ghost_payout(), "payout changed without an acceptance");
        assertEq(pass.pendingPayout(), handler.ghost_pendingPayout(), "pendingPayout differs from the model");
        assertTrue(payout != address(0), "payout is the zero address");
        assertTrue(payout != address(pass), "payout is the pass itself");
        assertTrue(pass.pendingPayout() != address(pass), "pendingPayout is the pass itself");

        // `payout` and the token id counter share a slot: neither write may disturb the other.
        assertEq(
            _rawPayoutSlot(pass),
            uint256(uint160(payout)) | (handler.minted() << 160),
            "payout slot is not payout | lastTokenId << 160"
        );
        assertEq(
            uint256(vm.load(address(pass), bytes32(SLOT_PENDING_PAYOUT))),
            uint256(uint160(pass.pendingPayout())),
            "pendingPayout slot has stray bits"
        );

        MintPassHandler.Summary memory s = handler.summary();
        assertEq(handler.ghost_payoutChangedEvents(), s.acceptances, "PayoutChanged events != acceptances");
        assertEq(handler.ghost_payoutProposedEvents(), s.proposals, "PayoutProposed events != proposals");
    }

    // ------------------------------------------------------------------------------------------
    // 9. ERC-165
    // ------------------------------------------------------------------------------------------

    function invariant_09_erc165AnswersAreConstant() public view {
        assertTrue(pass.supportsInterface(0x01ffc9a7), "ERC-165");
        assertTrue(pass.supportsInterface(0x80ac58cd), "ERC-721");
        assertTrue(pass.supportsInterface(0x5b5e139f), "ERC-721 Metadata");
        assertTrue(pass.supportsInterface(0xb45a3c0e), "ERC-5192");
        assertFalse(pass.supportsInterface(0xffffffff), "ERC-165 invalid id");
        assertFalse(pass.supportsInterface(0x00000000), "zero id");
        assertFalse(pass.supportsInterface(0x780e9d63), "ERC-721 Enumerable");
        assertFalse(pass.supportsInterface(0x150b7a02), "ERC-721 Receiver");
        assertFalse(pass.supportsInterface(0xd9b67a26), "ERC-1155");
        assertFalse(pass.supportsInterface(0x2a55205a), "ERC-2981");
        assertFalse(pass.supportsInterface(0x49064906), "ERC-4906");
    }

    // ------------------------------------------------------------------------------------------
    // Further invariants
    // ------------------------------------------------------------------------------------------

    /// @dev Every pass is exactly what the handler's model says, and the packed storage word of
    /// each holder holds exactly the three fields the views report.
    function invariant_10_stateMatchesTheReferenceModel() public view {
        for (uint256 i = 0; i < holders.length; ++i) {
            address holder = holders[i];
            MintPassHandler.Model memory model = handler.modelOf(holder);
            uint256 tokenId = pass.tokenOf(holder);
            assertEq(tokenId, model.tokenId, "tokenOf differs from the model");
            assertEq(pass.sinceOf(holder), model.since, "sinceOf differs from the model");
            uint256 expiry = tokenId == 0 ? 0 : pass.expiresAt(tokenId);
            assertEq(expiry, model.expiresAt, "expiresAt differs from the model");
            assertEq(
                _rawHolder(pass, holder),
                model.tokenId | (model.expiresAt << 64) | (model.since << 128),
                "holder slot is not tokenId | expiresAt << 64 | since << 128"
            );
            // OpenZeppelin's hidden counter: 1 for every address that ever held a pass.
            assertEq(_rawErc721Balance(pass, holder), tokenId == 0 ? 0 : 1, "raw ERC-721 balance is not 0 or 1");
        }
        MintPassHandler.Summary memory s = handler.summary();
        assertEq(handler.ghost_purchasedEvents(), s.purchases, "Purchased events != successful purchases");
        assertEq(handler.minted(), s.mints, "mints counted twice or not at all");
    }

    /// @dev Nothing set at deployment can change afterwards.
    function invariant_11_configurationIsImmutable() public view {
        assertEq(pass.name(), NAME, "name");
        assertEq(pass.symbol(), SYMBOL, "symbol");
        assertEq(address(pass.priceFeed()), address(feed), "priceFeed");
        assertEq(pass.maxStaleness(), MAX_STALENESS, "maxStaleness");
        assertEq(pass.MAX_PREPAID(), MAX_PREPAID, "MAX_PREPAID");
        assertEq(pass.planCount(), 2, "planCount");
        MintPass.Plan[] memory plans = pass.plans();
        assertEq(plans.length, 2, "plans length");
        assertEq(plans[0].duration, PLAN0_DURATION, "plan 0 duration");
        assertEq(plans[0].priceUsdCents, PLAN0_CENTS, "plan 0 price");
        assertEq(plans[1].duration, PLAN1_DURATION, "plan 1 duration");
        assertEq(plans[1].priceUsdCents, PLAN1_CENTS, "plan 1 price");
        assertEq(address(pass).codehash, codehash, "code changed");
    }

    /// @dev A re-entrant purchase from a payout or a refund recipient never gets past the guard.
    function invariant_12_reentrantPurchasesNeverSucceed() public view {
        assertEq(handler.ghost_reentrySuccesses(), 0, "a re-entrant purchase succeeded");
    }

    /// @dev Token views revert for ids that were never minted and work for all that were.
    function invariant_13_tokenViewsExistExactlyForMintedIds() public {
        uint256 minted = handler.minted();
        uint256[2] memory missing = [uint256(0), minted + 1];
        for (uint256 i = 0; i < missing.length; ++i) {
            bytes memory err = abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, missing[i]);
            vm.expectRevert(err);
            pass.expiresAt(missing[i]);
            vm.expectRevert(err);
            pass.locked(missing[i]);
            vm.expectRevert(err);
            pass.tokenURI(missing[i]);
            vm.expectRevert(err);
            pass.getApproved(missing[i]);
        }
        if (minted == 0) return;
        // One token per call, a different one each time.
        uint256 tokenId = 1 + handler.summary().calls % minted;
        address owner = pass.ownerOf(tokenId);
        string memory json = string.concat(
            '{"name":"5chan Pass #',
            vm.toString(tokenId),
            '","description":"5chan Pass is a MintPass. Non-transferable; counts only until expiresAt; renewable.",',
            '"attributes":[{"trait_type":"expiresAt","display_type":"date","value":',
            vm.toString(pass.expiresAt(tokenId)),
            '},{"trait_type":"since","display_type":"date","value":',
            vm.toString(pass.sinceOf(owner)),
            "}]}"
        );
        assertEq(
            pass.tokenURI(tokenId),
            string.concat("data:application/json;base64,", vm.toBase64(bytes(json))),
            "tokenURI is not the expected metadata"
        );
    }

    // ------------------------------------------------------------------------------------------
    // The handler did real work
    // ------------------------------------------------------------------------------------------

    /// @dev Written by `afterInvariant` when FUZZ_SUMMARY=1: one line per run, the ABI-encoded
    /// handler summary. `yarn test:fuzz` sets it and has scripts/fuzz-summary.mjs check the lines.
    string internal constant SUMMARY_FILE = "cache_forge/handler-summary.txt";

    /**
     * @dev Runs at the end of every run and reports what the handler did (printed with `-vv`).
     * An invariant that holds because nothing happened proves nothing, so `yarn test:fuzz` fails
     * unless every run sold, renewed, expired and rotated: scripts/fuzz-summary.mjs checks that.
     *
     * The check is deliberately not an assertion here. It was one at first, and that went wrong
     * exactly when it mattered: with a broken pass, the runs that reach their end are the ones
     * that happened to avoid the broken path, so they also missed a floor. forge then reported
     * that next to the real failure, spent minutes trying to shrink a 400-call sequence, and
     * replayed it as a failure after the pass was fixed.
     */
    function afterInvariant() public {
        MintPassHandler.Summary memory s = handler.summary();
        _logSummary(s);
        if (vm.envOr("FUZZ_SUMMARY", false)) vm.writeLine(SUMMARY_FILE, vm.toString(abi.encode(s)));
    }

    function _logSummary(MintPassHandler.Summary memory s) private pure {
        console.log("handler calls in this run:", s.calls);
        console.log("  purchases ok:", s.purchases);
        console.log("    mints / renewals / restarts after expiry:", s.mints, s.renewals, s.restarts);
        console.log("    gifts / refunded overpayments:", s.gifts, s.refunds);
        console.log("  purchases reverted as expected:", s.purchasesReverted);
        console.log("    InsufficientPayment / StalePrice / InvalidPrice:", s.insufficientPayment, s.stalePrice, s.invalidPrice);
        console.log(
            "    UnsupportedFeedDecimals / PrepaidLimitExceeded:", s.unsupportedFeedDecimals, s.prepaidLimitExceeded
        );
        console.log("    PayoutFailed / RefundFailed:", s.payoutFailed, s.refundFailed);
        console.log("    InvalidPlan / InvalidRecipient:", s.invalidPlan, s.invalidRecipient);
        console.log("  quotes ok / reverted:", s.quotes, s.quotesReverted);
        console.log("  warps / passes seen expiring:", s.warps, s.expiries);
        console.log("  feed updates / feed breaks:", s.feedUpdates, s.feedBreaks);
        console.log("  payout proposals ok / rejected:", s.proposals, s.proposalsRejected);
        console.log("  payout acceptances / of which changed the payout:", s.acceptances, s.payoutChanges);
        console.log("  payout calls by the wrong caller (reverted):", s.strangerPayoutCalls);
        console.log("  transfer / approval / burn attempts (reverted):", s.transferAttempts, s.approvalAttempts, s.burnAttempts);
        console.log("  re-entrant purchases stopped by the guard:", s.reentryAttempts);
        console.log("  forced ETH deposits:", s.forcedDeposits);
    }
}
