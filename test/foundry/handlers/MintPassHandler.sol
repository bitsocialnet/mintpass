// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {MintPass} from "../../../contracts/MintPass.sol";
import {IERC5192} from "../../../contracts/interfaces/IERC5192.sol";
import {MockAggregator} from "../../../contracts/test/MockAggregator.sol";
import {MintPassFixture} from "../utils/MintPassFixture.sol";
import {ScriptedReceiver} from "../utils/Actors.sol";

/**
 * @dev The only contract the invariant fuzzer calls. Every function is one thing somebody could
 * do to a deployed pass: buy, renew, gift, let time pass, move the price feed, rotate the payout,
 * or try to move, approve or burn a token.
 *
 * The handler never reverts on purpose (the suite runs with `fail_on_revert = true`). Before each
 * call into the pass it works out, from its own bookkeeping, whether the call must succeed or with
 * which error it must revert, and fails the run if the pass does anything else. So a call the pass
 * rejects still tests something: that it was rejected for exactly the expected reason.
 *
 * Bookkeeping is kept in two independent forms:
 * - the model (`modelOf`, `ghost_payout`, ...): what the handler computes the state should be;
 * - the observations (`seenOf`, `ghost_expiryDecreases`, ...): what the pass itself reported after
 *   every single call, compared with what it reported the call before. These need no model, so
 *   they still hold if the model shares a mistake with the contract.
 */
contract MintPassHandler is MintPassFixture {
    struct Model {
        uint256 tokenId;
        uint256 expiresAt;
        uint256 since;
        uint256 lastPurchaseAt;
    }

    struct Seen {
        uint256 tokenId;
        uint256 expiresAt;
        uint256 since;
        bool valid;
    }

    struct Summary {
        uint256 calls;
        // Purchases that succeeded.
        uint256 purchases;
        uint256 mints; // for an address without a pass
        uint256 renewals; // for a pass that was still valid
        uint256 restarts; // for a pass that had expired
        uint256 gifts; // payer is not the holder
        uint256 refunds; // overpaid, excess returned
        // Purchases that reverted, each for the reason the model expected.
        uint256 purchasesReverted;
        uint256 insufficientPayment;
        uint256 stalePrice;
        uint256 invalidPrice;
        uint256 unsupportedFeedDecimals;
        uint256 prepaidLimitExceeded;
        uint256 payoutFailed;
        uint256 refundFailed;
        uint256 invalidPlan;
        uint256 invalidRecipient;
        uint256 quotes;
        uint256 quotesReverted;
        uint256 warps;
        uint256 expiries; // a pass seen valid before a call and expired after it
        uint256 feedUpdates;
        uint256 feedBreaks;
        uint256 proposals;
        uint256 proposalsRejected; // zero address or the pass itself
        uint256 acceptances;
        uint256 payoutChanges; // acceptances that moved the payout to another address
        uint256 strangerPayoutCalls; // propose or accept by the wrong caller, reverted
        uint256 transferAttempts; // all reverted
        uint256 approvalAttempts; // all reverted
        uint256 burnAttempts; // all reverted
        uint256 reentryAttempts; // all stopped by the reentrancy guard
        uint256 forcedDeposits;
    }

    struct Expected {
        bytes revertData; // empty when the purchase must succeed
        uint256 required;
        bool isMint;
        uint256 newExpiry;
    }

    MintPass public immutable pass;
    MockAggregator public immutable feed;

    ScriptedReceiver public immutable walletPayer; // a contract wallet that always accepts refunds
    ScriptedReceiver public immutable moodyPayer; // accepts, rejects or re-enters, as scripted
    ScriptedReceiver public immutable walletPayout;
    ScriptedReceiver public immutable moodyPayout;

    address[] internal _payers;
    address[] internal _payouts;
    /// @dev Every address that can be given a pass. All balances and views are checked for these.
    address[] internal _holders;
    mapping(address account => bool) public isHolder;

    uint64[] internal _durations;
    uint128[] internal _cents;

    // --- model -------------------------------------------------------------------------------
    mapping(address holder => Model) internal _model;
    address[] internal _mintOrder; // _mintOrder[i] was given token i + 1
    address public ghost_payout;
    address public ghost_pendingPayout;
    uint256 public ghost_now;

    // --- ETH ledger --------------------------------------------------------------------------
    mapping(address account => uint256) public ghost_funded; // ETH the handler created for it
    mapping(address account => uint256) public ghost_spent; // quoted prices of what it bought
    mapping(address account => uint256) public ghost_earned; // received as payout
    uint256 public ghost_totalPaid;
    uint256 public ghost_forcedEth;

    // --- observations ------------------------------------------------------------------------
    mapping(address holder => Seen) internal _seen;
    mapping(address holder => uint256) public ghost_sinceWrites; // times sinceOf took a new value
    uint256 public ghost_tokenIdChanges; // tokenOf changed after it was set
    uint256 public ghost_expiryDecreases;

    // --- events emitted by the pass ----------------------------------------------------------
    uint256 public ghost_mintEvents; // Transfer from the zero address
    uint256 public ghost_lockedEvents;
    uint256 public ghost_purchasedEvents;
    uint256 public ghost_payoutProposedEvents;
    uint256 public ghost_payoutChangedEvents;
    uint256 public ghost_unexpectedEvents; // any other event, or a Transfer that is not a mint

    uint256 public ghost_reentrySuccesses;

    Summary internal _summary;

    modifier step() {
        assertEq(_now(), ghost_now, "handler: time moved outside the handler");
        ++_summary.calls;
        vm.recordLogs();
        _;
        _drainLogs();
        _observe();
    }

    constructor(MintPass pass_, MockAggregator feed_) {
        pass = pass_;
        feed = feed_;
        ghost_now = _now();
        ghost_payout = pass_.payout();

        MintPass.Plan[] memory plans = pass_.plans();
        for (uint256 i = 0; i < plans.length; ++i) {
            _durations.push(plans[i].duration);
            _cents.push(plans[i].priceUsdCents);
        }

        walletPayer = new ScriptedReceiver();
        moodyPayer = new ScriptedReceiver();
        walletPayout = new ScriptedReceiver();
        moodyPayout = new ScriptedReceiver();

        for (uint256 i = 0; i < 5; ++i) {
            _payers.push(makeAddr(string.concat("payer", vm.toString(i))));
        }
        _payers.push(address(walletPayer));
        _payers.push(address(moodyPayer));

        _payouts.push(ghost_payout);
        _payouts.push(_payers[0]); // a payout that also buys passes
        _payouts.push(address(walletPayout));
        _payouts.push(address(moodyPayout));

        for (uint256 i = 0; i < _payers.length; ++i) {
            _addHolder(_payers[i]);
        }
        for (uint256 i = 0; i < _payouts.length; ++i) {
            _addHolder(_payouts[i]);
        }
        for (uint256 i = 0; i < 8; ++i) {
            _addHolder(makeAddr(string.concat("holder", vm.toString(i))));
        }
        // Contracts that cannot receive an ERC-721 token, and the pass itself.
        _addHolder(address(feed_));
        _addHolder(address(pass_));
    }

    // ------------------------------------------------------------------------------------------
    // Purchases
    // ------------------------------------------------------------------------------------------

    function buyForSelf(uint256 a, uint256 b) external step {
        _healFeedMostly(_rand(a, b, 0));
        address payer = _pick(_payers, _rand(a, b, 1));
        uint256 planId = _rand(a, b, 2) % _durations.length;
        _purchase(payer, payer, planId, _value(planId, _rand(a, b, 3)));
    }

    function gift(uint256 a, uint256 b) external step {
        _healFeedMostly(_rand(a, b, 0));
        address payer = _pick(_payers, _rand(a, b, 1));
        address to = _pick(_holders, _rand(a, b, 2));
        if (to == payer) to = _pick(_holders, _rand(a, b, 2) + 1);
        uint256 planId = _rand(a, b, 3) % _durations.length;
        _purchase(payer, to, planId, _value(planId, _rand(a, b, 4)));
    }

    /// @dev Buys for an address whose pass is still valid, paid by itself or by someone else. One
    /// time in four that is the pass paid up furthest ahead, to push against MAX_PREPAID. When no
    /// pass is valid it buys for one that expired, and before the first mint for anyone.
    function renew(uint256 a, uint256 b) external step {
        _healFeedMostly(_rand(a, b, 0));
        uint256 count = _mintOrder.length;
        address to = count == 0 ? _pick(_holders, _rand(a, b, 1)) : _pick(_mintOrder, _rand(a, b, 1));
        bool furthest = _rand(a, b, 5) % 4 == 0;
        for (uint256 i = 0; i < count; ++i) {
            address candidate = _mintOrder[(_rand(a, b, 1) % count + i) % count];
            if (_model[candidate].expiresAt <= _now()) continue;
            if (!furthest) {
                to = candidate;
                break;
            }
            if (_model[candidate].expiresAt >= _model[to].expiresAt) to = candidate;
        }
        address payer = _pick(_payers, _rand(a, b, 2));
        uint256 planId = _rand(a, b, 3) % _durations.length;
        _purchase(payer, to, planId, _value(planId, _rand(a, b, 4)));
    }

    /// @dev No help from the handler: the feed is left as it is, and now and then the recipient is
    /// the zero address or the plan does not exist.
    function purchaseAnything(uint256 a, uint256 b) external step {
        address payer = _pick(_payers, _rand(a, b, 0));
        address to = _rand(a, b, 1) % 16 == 0 ? address(0) : _pick(_holders, _rand(a, b, 2));
        uint256 planId = _rand(a, b, 3) % 16 == 0
            ? bound(_rand(a, b, 4), _durations.length, type(uint256).max)
            : _rand(a, b, 4) % _durations.length;
        _purchase(payer, to, planId, _value(planId, _rand(a, b, 5)));
    }

    function purchaseUnderpaying(uint256 a, uint256 b) external step {
        _healFeedMostly(_rand(a, b, 0));
        address payer = _pick(_payers, _rand(a, b, 1));
        address to = _pick(_holders, _rand(a, b, 2));
        uint256 planId = _rand(a, b, 3) % _durations.length;
        (bytes memory revertData, uint256 required) = _expectedQuote(planId);
        uint256 value = revertData.length == 0 ? _rand(a, b, 4) % required : 0;
        // One wei short is the case that matters most.
        if (revertData.length == 0 && _rand(a, b, 5) % 2 == 0) value = required - 1;
        _purchase(payer, to, planId, value);
    }

    function quote(uint256 a, uint256 b) external step {
        uint256 planId = _rand(a, b, 0) % 16 == 0
            ? bound(_rand(a, b, 1), _durations.length, type(uint256).max)
            : _rand(a, b, 1) % _durations.length;
        (bytes memory revertData, uint256 required) = _expectedQuote(planId);
        try pass.quote(planId) returns (uint256 quoted) {
            assertEq(revertData.length, 0, "handler: quote succeeded where the model expected a revert");
            assertEq(quoted, required, "handler: quote differs from the reference price");
            ++_summary.quotes;
        } catch (bytes memory reason) {
            assertGt(revertData.length, 0, "handler: quote reverted where the model expected a price");
            assertEq(reason, revertData, "handler: quote reverted for another reason than expected");
            ++_summary.quotesReverted;
        }
    }

    // ------------------------------------------------------------------------------------------
    // Time
    // ------------------------------------------------------------------------------------------

    function warp(uint256 a, uint256 b) external step {
        uint256 kind = _rand(a, b, 0) % 8;
        uint256 r = _rand(a, b, 1);
        uint256 delta;
        if (kind < 4) delta = bound(r, 1, MAX_STALENESS); // the feed answer may stay fresh
        else if (kind < 6) delta = bound(r, MAX_STALENESS + 1, 60 days);
        else if (kind < 7) delta = bound(r, 60 days, 400 days); // across a one-year pass
        else delta = bound(r, 400 days, 11 * YEAR); // across everything
        _warpTo(_now() + delta);
    }

    /// @dev Moves to one second before, exactly at, or one second after the expiry of a pass.
    function warpToExpiry(uint256 a, uint256 b) external step {
        uint256 count = _mintOrder.length;
        for (uint256 i = 0; i < count; ++i) {
            uint256 expiry = _model[_mintOrder[(_rand(a, b, 0) % count + i) % count]].expiresAt;
            uint256 target = expiry - 1 + _rand(a, b, 1) % 3;
            if (target > _now()) {
                _warpTo(target);
                return;
            }
        }
        // Nothing left to expire.
        _warpTo(_now() + bound(_rand(a, b, 2), 1, 1 days));
    }

    // ------------------------------------------------------------------------------------------
    // Price feed
    // ------------------------------------------------------------------------------------------

    /// @dev A fresh answer anywhere from 1 to 2^120 feed units.
    function feedUpdate(uint256 a, uint256 b) external step {
        uint256 bits = bound(_rand(a, b, 0), 1, 120);
        feed.setAnswer(int256(bound(_rand(a, b, 1), 1, (1 << bits) - 1)));
        ++_summary.feedUpdates;
    }

    /// @dev Usually a supported number of decimals. One time in eight an unsupported one, and then
    /// half of the time 19, the first that must be refused.
    function feedSetDecimals(uint256 a, uint256 b) external step {
        uint256 r = _rand(a, b, 1);
        uint256 unsupported = _rand(a, b, 2) % 2 == 0 ? 19 : bound(r, 19, 255);
        feed.setDecimals(uint8(_rand(a, b, 0) % 8 == 0 ? unsupported : bound(r, 0, 18)));
        ++_summary.feedUpdates;
    }

    function feedBreak(uint256 a, uint256 b) external step {
        (, int256 answer,,,) = feed.latestRoundData();
        if (answer <= 0) answer = ETH_USD;
        uint256 kind = _rand(a, b, 0) % 6;
        uint256 r = _rand(a, b, 1);
        if (kind == 0) feed.setAnswer(0);
        else if (kind == 1) feed.setAnswer(-int256(bound(r, 1, uint256(type(int256).max))));
        else if (kind == 2) feed.setRound(answer, _now() - MAX_STALENESS - bound(r, 1, 30 days));
        else if (kind == 3) feed.setRound(answer, _now() + bound(r, 1, 30 days));
        else if (kind == 4) feed.setRound(answer, 0);
        else feed.setRound(answer, _now() - MAX_STALENESS); // oldest answer still accepted
        ++_summary.feedBreaks;
    }

    // ------------------------------------------------------------------------------------------
    // Payout
    // ------------------------------------------------------------------------------------------

    function proposePayout(uint256 a, uint256 b) external step {
        address candidate;
        if (_rand(a, b, 0) % 8 == 0) candidate = _rand(a, b, 1) % 2 == 0 ? address(0) : address(pass);
        else candidate = _pick(_payouts, _rand(a, b, 1));
        _propose(ghost_payout, candidate);
    }

    /// @dev By the pending payout when there is one; otherwise by somebody, which must fail.
    function acceptPayout(uint256 a, uint256 b) external step {
        address pending = ghost_pendingPayout;
        _accept(pending == address(0) ? _pick(_holders, _rand(a, b, 0)) : pending);
    }

    /// @dev A complete handover. The candidate may be the current payout, which is how a pending
    /// proposal gets cancelled.
    function rotatePayout(uint256 a, uint256 b) external step {
        address candidate = _pick(_payouts, _rand(a, b, 0));
        _propose(ghost_payout, candidate);
        _accept(candidate);
    }

    /// @dev Propose or accept as any tracked address. It nearly always is the wrong caller and
    /// must be refused; when it happens to be the right one, the call must go through.
    function payoutCallByAnyone(uint256 a, uint256 b) external step {
        address caller = _pick(_holders, _rand(a, b, 0));
        if (_rand(a, b, 1) % 2 == 0) _propose(caller, _pick(_holders, _rand(a, b, 2)));
        else _accept(caller);
    }

    // ------------------------------------------------------------------------------------------
    // Attempts to move, approve or burn a token
    // ------------------------------------------------------------------------------------------

    function tryTransfer(uint256 a, uint256 b) external step {
        uint256 tokenId = _someTokenId(_rand(a, b, 0));
        bool exists = tokenId != 0 && tokenId <= _mintOrder.length;
        // The owner itself half of the time, since it has the best claim to move its token.
        address caller = exists && _rand(a, b, 1) % 2 == 0 ? _mintOrder[tokenId - 1] : _pick(_holders, _rand(a, b, 2));
        address from = exists ? _mintOrder[tokenId - 1] : caller;
        address to = _pick(_holders, _rand(a, b, 3));

        bytes memory expected = exists
            ? abi.encodeWithSelector(MintPass.Soulbound.selector)
            : abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, tokenId);
        uint256 kind = _rand(a, b, 4) % 3;
        vm.prank(caller);
        if (kind == 0) {
            try pass.transferFrom(from, to, tokenId) {
                revert("handler: transferFrom succeeded");
            } catch (bytes memory reason) {
                assertEq(reason, expected, "handler: transferFrom reverted for another reason");
            }
        } else if (kind == 1) {
            try pass.safeTransferFrom(from, to, tokenId) {
                revert("handler: safeTransferFrom succeeded");
            } catch (bytes memory reason) {
                assertEq(reason, expected, "handler: safeTransferFrom reverted for another reason");
            }
        } else {
            try pass.safeTransferFrom(from, to, tokenId, abi.encode(a, b)) {
                revert("handler: safeTransferFrom with data succeeded");
            } catch (bytes memory reason) {
                assertEq(reason, expected, "handler: safeTransferFrom with data reverted for another reason");
            }
        }
        ++_summary.transferAttempts;
    }

    function tryApprove(uint256 a, uint256 b) external step {
        uint256 tokenId = _someTokenId(_rand(a, b, 0));
        bool exists = tokenId != 0 && tokenId <= _mintOrder.length;
        address caller = exists && _rand(a, b, 1) % 2 == 0 ? _mintOrder[tokenId - 1] : _pick(_holders, _rand(a, b, 2));
        address operator = _pick(_holders, _rand(a, b, 3));
        bytes memory expected = abi.encodeWithSelector(MintPass.Soulbound.selector);

        vm.prank(caller);
        if (_rand(a, b, 4) % 2 == 0) {
            try pass.approve(operator, tokenId) {
                revert("handler: approve succeeded");
            } catch (bytes memory reason) {
                assertEq(reason, expected, "handler: approve reverted for another reason");
            }
        } else {
            try pass.setApprovalForAll(operator, _rand(a, b, 5) % 2 == 0) {
                revert("handler: setApprovalForAll succeeded");
            } catch (bytes memory reason) {
                assertEq(reason, expected, "handler: setApprovalForAll reverted for another reason");
            }
        }
        ++_summary.approvalAttempts;
    }

    /// @dev There is no burn function. What is left to try: a transfer to the zero address, a
    /// transfer to a dead address, and calling a `burn(uint256)` that does not exist.
    function tryBurn(uint256 a, uint256 b) external step {
        uint256 count = _mintOrder.length;
        if (count == 0) return;
        uint256 tokenId = 1 + _rand(a, b, 0) % count;
        address owner = _mintOrder[tokenId - 1];
        uint256 kind = _rand(a, b, 1) % 3;

        vm.prank(owner);
        if (kind == 0) {
            try pass.transferFrom(owner, address(0), tokenId) {
                revert("handler: transfer to the zero address succeeded");
            } catch (bytes memory reason) {
                assertEq(
                    reason,
                    abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(0)),
                    "handler: transfer to the zero address reverted for another reason"
                );
            }
        } else if (kind == 1) {
            try pass.transferFrom(owner, address(0xdead), tokenId) {
                revert("handler: transfer to a dead address succeeded");
            } catch (bytes memory reason) {
                assertEq(
                    reason,
                    abi.encodeWithSelector(MintPass.Soulbound.selector),
                    "handler: transfer to a dead address reverted for another reason"
                );
            }
        } else {
            (bool ok, bytes memory result) = address(pass).call(abi.encodeWithSignature("burn(uint256)", tokenId));
            assertFalse(ok, "handler: burn(uint256) exists");
            assertEq(result.length, 0, "handler: burn(uint256) reverted with data");
        }
        ++_summary.burnAttempts;
    }

    // ------------------------------------------------------------------------------------------
    // Hostile surroundings
    // ------------------------------------------------------------------------------------------

    /// @dev Makes the scripted payer or payout accept ETH, reject it, or re-enter `purchase`.
    function setMood(uint256 a, uint256 b) external step {
        ScriptedReceiver receiver = _rand(a, b, 0) % 2 == 0 ? moodyPayer : moodyPayout;
        uint256 kind = _rand(a, b, 1) % 4;
        ScriptedReceiver.Mode mode = kind < 2
            ? ScriptedReceiver.Mode.Accept
            : kind == 2 ? ScriptedReceiver.Mode.ReenterPurchase : ScriptedReceiver.Mode.Reject;
        // A swallowed re-entry: if the guard let it through, a second pass would be sold.
        receiver.script(pass, mode, false, _pick(_holders, _rand(a, b, 2)), _rand(a, b, 3) % _durations.length);
    }

    /// @dev ETH that reaches the pass without a call, as a selfdestruct or a block reward would.
    function forceEth(uint256 a, uint256 b) external step {
        uint256 amount = bound(_rand(a, b, 0), 1, 1000 ether);
        vm.deal(address(pass), address(pass).balance + amount);
        ghost_forcedEth += amount;
        ++_summary.forcedDeposits;
    }

    // ------------------------------------------------------------------------------------------
    // Views for the invariants
    // ------------------------------------------------------------------------------------------

    function holders() external view returns (address[] memory) {
        return _holders;
    }

    function mintOrder() external view returns (address[] memory) {
        return _mintOrder;
    }

    function minted() external view returns (uint256) {
        return _mintOrder.length;
    }

    function modelOf(address holder) external view returns (Model memory) {
        return _model[holder];
    }

    function seenOf(address holder) external view returns (Seen memory) {
        return _seen[holder];
    }

    function summary() external view returns (Summary memory) {
        return _summary;
    }

    // ------------------------------------------------------------------------------------------
    // Internals
    // ------------------------------------------------------------------------------------------

    function _purchase(address payer, address to, uint256 planId, uint256 value) private {
        Expected memory expected = _expectedPurchase(payer, to, planId, value);
        vm.deal(payer, payer.balance + value);
        ghost_funded[payer] += value;

        address payout_ = ghost_payout;
        uint256 payerBefore = payer.balance;
        uint256 payoutBefore = payout_.balance;
        uint256 passBefore = address(pass).balance;

        vm.prank(payer);
        try pass.purchase{value: value}(to, planId) returns (uint256 tokenId) {
            assertEq(expected.revertData.length, 0, "handler: purchase succeeded where the model expected a revert");
            _recordPurchase(payer, to, planId, value, tokenId, expected);
            if (payer == payout_) {
                assertEq(payer.balance, payerBefore, "handler: a payout buying a pass must break even");
            } else {
                assertEq(payer.balance, payerBefore - expected.required, "handler: payer did not pay exactly the price");
                assertEq(payout_.balance, payoutBefore + expected.required, "handler: payout did not get the price");
            }
        } catch (bytes memory reason) {
            assertGt(expected.revertData.length, 0, "handler: purchase reverted where the model expected success");
            assertEq(reason, expected.revertData, "handler: purchase reverted for another reason than expected");
            _countPurchaseRevert(bytes4(reason));
            assertEq(payer.balance, payerBefore, "handler: a reverted purchase moved the payer's ETH");
            assertEq(payout_.balance, payoutBefore, "handler: a reverted purchase paid the payout");
        }
        assertEq(address(pass).balance, passBefore, "handler: the pass balance changed during a purchase");
    }

    function _recordPurchase(
        address payer,
        address to,
        uint256 planId,
        uint256 value,
        uint256 tokenId,
        Expected memory expected
    ) private {
        Model storage model = _model[to];
        if (expected.isMint) {
            _mintOrder.push(to);
            model.tokenId = _mintOrder.length;
            model.since = _now();
            ++_summary.mints;
        } else if (_now() < model.expiresAt) {
            ++_summary.renewals;
        } else {
            ++_summary.restarts;
        }
        model.expiresAt = expected.newExpiry;
        model.lastPurchaseAt = _now();
        assertEq(tokenId, model.tokenId, "handler: purchase returned another token id than expected");

        ghost_spent[payer] += expected.required;
        ghost_earned[ghost_payout] += expected.required;
        ghost_totalPaid += expected.required;

        ++_summary.purchases;
        if (payer != to) ++_summary.gifts;
        if (value > expected.required) ++_summary.refunds;

        _checkPurchaseLogs(payer, to, planId, expected);
    }

    /// @dev A mint emits Transfer, Locked and Purchased, in that order; a renewal only Purchased.
    function _checkPurchaseLogs(address payer, address to, uint256 planId, Expected memory expected) private {
        Vm.Log[] memory logs = _drainLogs();
        uint256 tokenId = _model[to].tokenId;
        assertEq(logs.length, expected.isMint ? 3 : 1, "handler: unexpected number of events from a purchase");

        if (expected.isMint) {
            assertEq(logs[0].topics.length, 4, "handler: Transfer topics");
            assertEq(logs[0].topics[0], IERC721.Transfer.selector, "handler: first mint event is not Transfer");
            assertEq(logs[0].topics[1], bytes32(0), "handler: mint Transfer is not from the zero address");
            assertEq(logs[0].topics[2], bytes32(uint256(uint160(to))), "handler: mint Transfer recipient");
            assertEq(logs[0].topics[3], bytes32(tokenId), "handler: mint Transfer token id");
            assertEq(logs[1].topics.length, 1, "handler: Locked topics");
            assertEq(logs[1].topics[0], IERC5192.Locked.selector, "handler: second mint event is not Locked");
            assertEq(logs[1].data, abi.encode(tokenId), "handler: Locked token id");
        }

        Vm.Log memory purchased = logs[logs.length - 1];
        assertEq(purchased.topics.length, 4, "handler: Purchased topics");
        assertEq(purchased.topics[0], MintPass.Purchased.selector, "handler: last purchase event is not Purchased");
        assertEq(purchased.topics[1], bytes32(uint256(uint160(payer))), "handler: Purchased payer");
        assertEq(purchased.topics[2], bytes32(uint256(uint160(to))), "handler: Purchased holder");
        assertEq(purchased.topics[3], bytes32(tokenId), "handler: Purchased token id");
        assertEq(
            purchased.data,
            abi.encode(planId, expected.required, expected.newExpiry),
            "handler: Purchased plan, paid wei or expiry"
        );
    }

    /// @dev What `purchase` must do, checked in the order the contract checks.
    function _expectedPurchase(address payer, address to, uint256 planId, uint256 value)
        private
        view
        returns (Expected memory expected)
    {
        if (to == address(0)) {
            expected.revertData = abi.encodeWithSelector(MintPass.InvalidRecipient.selector);
            return expected;
        }
        (expected.revertData, expected.required) = _expectedQuote(planId);
        if (expected.revertData.length != 0) return expected;
        if (value < expected.required) {
            expected.revertData =
                abi.encodeWithSelector(MintPass.InsufficientPayment.selector, expected.required, value);
            return expected;
        }

        Model storage model = _model[to];
        expected.isMint = model.tokenId == 0;
        uint256 start = model.expiresAt > _now() ? model.expiresAt : _now();
        expected.newExpiry = start + _durations[planId];
        uint256 limit = _now() + MAX_PREPAID;
        if (expected.newExpiry > limit) {
            expected.revertData =
                abi.encodeWithSelector(MintPass.PrepaidLimitExceeded.selector, expected.newExpiry, limit);
        } else if (_rejectsEth(ghost_payout)) {
            expected.revertData = abi.encodeWithSelector(MintPass.PayoutFailed.selector);
        } else if (value > expected.required && _rejectsEth(payer)) {
            expected.revertData = abi.encodeWithSelector(MintPass.RefundFailed.selector);
        }
    }

    /// @dev What `quote` must do: empty `revertData` and the reference price, or the exact error.
    function _expectedQuote(uint256 planId) private view returns (bytes memory revertData, uint256 required) {
        if (planId >= _durations.length) {
            return (abi.encodeWithSelector(MintPass.InvalidPlan.selector, planId), 0);
        }
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
        if (answer <= 0) {
            return (abi.encodeWithSelector(MintPass.InvalidPrice.selector, answer), 0);
        }
        if (updatedAt == 0 || updatedAt > _now() || _now() - updatedAt > MAX_STALENESS) {
            return (abi.encodeWithSelector(MintPass.StalePrice.selector, updatedAt), 0);
        }
        uint256 decimals = feed.decimals();
        if (decimals > 18) {
            return (abi.encodeWithSelector(MintPass.UnsupportedFeedDecimals.selector, decimals), 0);
        }
        required = _referenceWei(_cents[planId], uint256(answer), decimals);
    }

    function _countPurchaseRevert(bytes4 selector) private {
        ++_summary.purchasesReverted;
        if (selector == MintPass.InsufficientPayment.selector) ++_summary.insufficientPayment;
        else if (selector == MintPass.StalePrice.selector) ++_summary.stalePrice;
        else if (selector == MintPass.InvalidPrice.selector) ++_summary.invalidPrice;
        else if (selector == MintPass.UnsupportedFeedDecimals.selector) ++_summary.unsupportedFeedDecimals;
        else if (selector == MintPass.PrepaidLimitExceeded.selector) ++_summary.prepaidLimitExceeded;
        else if (selector == MintPass.PayoutFailed.selector) ++_summary.payoutFailed;
        else if (selector == MintPass.RefundFailed.selector) ++_summary.refundFailed;
        else if (selector == MintPass.InvalidPlan.selector) ++_summary.invalidPlan;
        else if (selector == MintPass.InvalidRecipient.selector) ++_summary.invalidRecipient;
        else revert("handler: purchase revert not counted");
    }

    function _propose(address caller, address candidate) private {
        bytes memory expected;
        if (caller != ghost_payout) {
            expected = abi.encodeWithSelector(MintPass.NotPayout.selector, caller);
        } else if (candidate == address(0) || candidate == address(pass)) {
            expected = abi.encodeWithSelector(MintPass.InvalidPayout.selector, candidate);
        }

        vm.prank(caller);
        try pass.proposePayout(candidate) {
            assertEq(expected.length, 0, "handler: proposePayout succeeded where the model expected a revert");
            ghost_pendingPayout = candidate;
            ++_summary.proposals;
        } catch (bytes memory reason) {
            assertGt(expected.length, 0, "handler: proposePayout reverted where the model expected success");
            assertEq(reason, expected, "handler: proposePayout reverted for another reason than expected");
            if (caller != ghost_payout) ++_summary.strangerPayoutCalls;
            else ++_summary.proposalsRejected;
        }
    }

    function _accept(address caller) private {
        bool isPending = caller == ghost_pendingPayout;
        uint256 lastTokenIdBefore = _rawLastTokenId(pass);

        vm.prank(caller);
        try pass.acceptPayout() {
            assertTrue(isPending, "handler: acceptPayout succeeded for a caller that is not pending");
            if (caller != ghost_payout) ++_summary.payoutChanges;
            ghost_payout = caller;
            ghost_pendingPayout = address(0);
            ++_summary.acceptances;
            assertEq(pass.payout(), caller, "handler: payout after an acceptance");
            assertEq(pass.pendingPayout(), address(0), "handler: pendingPayout survived an acceptance");
        } catch (bytes memory reason) {
            assertFalse(isPending, "handler: acceptPayout reverted for the pending payout");
            assertEq(
                reason,
                abi.encodeWithSelector(MintPass.NotPendingPayout.selector, caller),
                "handler: acceptPayout reverted for another reason than expected"
            );
            ++_summary.strangerPayoutCalls;
        }
        // `payout` shares a storage slot with the token id counter.
        assertEq(_rawLastTokenId(pass), lastTokenIdBefore, "handler: acceptPayout changed the token id counter");
    }

    function _warpTo(uint256 timestamp) private {
        vm.warp(timestamp);
        ghost_now = timestamp;
        ++_summary.warps;
    }

    /// @dev Seven times out of eight, what a working oracle does: a supported number of decimals
    /// and an answer updated just now. Otherwise the feed is left in whatever state it is in.
    function _healFeedMostly(uint256 r) private {
        if (r % 8 == 0) return;
        if (feed.decimals() > 18) feed.setDecimals(FEED_DECIMALS);
        (, int256 answer,,,) = feed.latestRoundData();
        feed.setAnswer(answer > 0 ? answer : ETH_USD);
    }

    /// @dev The price exactly, or the price plus an overpayment of up to 1000 wei, up to the price
    /// again, or up to 2^128 wei. When no price can be worked out the purchase reverts anyway.
    function _value(uint256 planId, uint256 r) private view returns (uint256) {
        (bytes memory revertData, uint256 required) = _expectedQuote(planId);
        if (revertData.length != 0) return r % 10 ether;
        uint256 kind = r % 4;
        uint256 extra = uint256(keccak256(abi.encode(r)));
        if (kind == 0) return required;
        if (kind == 1) return required + 1 + extra % 1000;
        if (kind == 2) return required + 1 + extra % required;
        return required + 1 + extra % type(uint128).max;
    }

    /// @dev Usually a minted id; otherwise 0, the next id to be minted, or a random one.
    function _someTokenId(uint256 r) private view returns (uint256) {
        uint256 count = _mintOrder.length;
        uint256 kind = r % 8;
        uint256 other = uint256(keccak256(abi.encode(r)));
        if (kind == 0) return 0;
        if (kind == 1) return count + 1;
        if (kind == 2 || count == 0) return other;
        return 1 + other % count;
    }

    /// @dev Whether a plain ETH transfer to `account` fails right now. Any tracked address can be
    /// made the payout (payoutCallByAnyone, when the caller it picks is the payout), including
    /// the feed mock, which has no receive function. The pass itself can never be the payout.
    function _rejectsEth(address account) private view returns (bool) {
        if (account == address(feed)) return true;
        if (account != address(moodyPayer) && account != address(moodyPayout)) return false;
        return ScriptedReceiver(payable(account)).mode() == ScriptedReceiver.Mode.Reject;
    }

    function _addHolder(address account) private {
        if (isHolder[account]) return;
        isHolder[account] = true;
        _holders.push(account);
    }

    /// @dev Collects the events the pass emitted since the last call and counts them by kind.
    function _drainLogs() private returns (Vm.Log[] memory fromPass) {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 count;
        for (uint256 i = 0; i < logs.length; ++i) {
            if (logs[i].emitter == address(pass)) ++count;
        }
        fromPass = new Vm.Log[](count);
        count = 0;
        for (uint256 i = 0; i < logs.length; ++i) {
            if (logs[i].emitter != address(pass)) continue;
            fromPass[count++] = logs[i];
            bytes32 topic0 = logs[i].topics.length == 0 ? bytes32(0) : logs[i].topics[0];
            if (topic0 == IERC721.Transfer.selector && logs[i].topics[1] == bytes32(0)) ++ghost_mintEvents;
            else if (topic0 == IERC5192.Locked.selector) ++ghost_lockedEvents;
            else if (topic0 == MintPass.Purchased.selector) ++ghost_purchasedEvents;
            else if (topic0 == MintPass.PayoutProposed.selector) ++ghost_payoutProposedEvents;
            else if (topic0 == MintPass.PayoutChanged.selector) ++ghost_payoutChangedEvents;
            else ++ghost_unexpectedEvents;
        }
    }

    /// @dev Reads back what the pass reports for every address and compares it with what it
    /// reported after the previous call.
    function _observe() private {
        uint256 count = _holders.length;
        for (uint256 i = 0; i < count; ++i) {
            address holder = _holders[i];
            Seen storage seen = _seen[holder];
            uint256 tokenId = pass.tokenOf(holder);
            uint256 since = pass.sinceOf(holder);
            uint256 expiry = tokenId == 0 ? 0 : pass.expiresAt(tokenId);
            bool valid = pass.isValid(holder);

            if (seen.tokenId != 0 && tokenId != seen.tokenId) ++ghost_tokenIdChanges;
            if (since != seen.since) ++ghost_sinceWrites[holder];
            if (expiry < seen.expiresAt) ++ghost_expiryDecreases;
            if (seen.valid && !valid) ++_summary.expiries;

            seen.tokenId = tokenId;
            seen.since = since;
            seen.expiresAt = expiry;
            seen.valid = valid;
        }

        uint256 attempts = moodyPayer.reentryAttempts() + moodyPayout.reentryAttempts();
        if (attempts != _summary.reentryAttempts) {
            _summary.reentryAttempts = attempts;
            ghost_reentrySuccesses = moodyPayer.reentrySuccesses() + moodyPayout.reentrySuccesses();
            _checkGuardStopped(moodyPayer);
            _checkGuardStopped(moodyPayout);
        }
    }

    function _checkGuardStopped(ScriptedReceiver receiver) private view {
        if (receiver.reentryAttempts() == 0) return;
        assertEq(
            receiver.lastReentryError(),
            abi.encodeWithSelector(ReentrancyGuardTransient.ReentrancyGuardReentrantCall.selector),
            "handler: a re-entrant purchase was not stopped by the guard"
        );
    }

    function _pick(address[] storage from, uint256 r) private view returns (address) {
        return from[r % from.length];
    }

    function _rand(uint256 a, uint256 b, uint256 salt) private pure returns (uint256) {
        return uint256(keccak256(abi.encode(a, b, salt)));
    }
}
