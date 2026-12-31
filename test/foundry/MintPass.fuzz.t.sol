// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {stdError} from "forge-std/StdError.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {MintPass} from "../../contracts/MintPass.sol";
import {IERC5192} from "../../contracts/interfaces/IERC5192.sol";
import {MockAggregator} from "../../contracts/test/MockAggregator.sol";
import {MintPassFixture} from "./utils/MintPassFixture.sol";
import {CallbackProbe, ScriptedReceiver, WideDecimalsFeed} from "./utils/Actors.sol";

/**
 * @dev Stateless fuzz tests for MintPass: each test starts from a fresh deployment with the
 * mainnet parameters and a mock feed (`pass`), or deploys its own when it needs other parameters.
 */
contract MintPassFuzzTest is MintPassFixture {
    MockAggregator internal feed;
    MintPass internal pass;
    address internal payout = makeAddr("payout");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    /// @dev `answer * 100` must fit uint256 for the contract to price anything.
    uint256 internal constant MAX_PRICEABLE_ANSWER = type(uint256).max / 100;

    function setUp() public {
        vm.warp(START);
        feed = new MockAggregator(FEED_DECIMALS, ETH_USD);
        pass = _deployProduction(payout, address(feed));
    }

    // ------------------------------------------------------------------------------------------
    // Price math
    // ------------------------------------------------------------------------------------------

    /// @dev Any price in cents, any answer the contract can price, any supported decimals.
    function testFuzz_quote_matchesFullPrecisionReference(
        uint128 cents,
        uint256 answerSeed,
        uint8 answerBits,
        uint8 decimals
    ) public {
        cents = uint128(bound(cents, 1, type(uint128).max));
        decimals = uint8(bound(decimals, 0, 18));
        uint256 answer = _spread(answerSeed, answerBits, 249); // 2^249 - 1 < MAX_PRICEABLE_ANSWER
        MintPass p = _deployWithPrice(cents, answer, decimals);

        uint256 quoted = p.quote(0);
        assertEq(quoted, _referenceWei(cents, answer, decimals), "quote differs from the reference");
        assertGt(quoted, 0, "a pass is never free");

        // The rounding, stated without a division. `quoted * denominator` is what the buyer pays
        // and `numerator` is what the pass costs, both in units of 1 / denominator wei.
        // No overflow: quoted * denominator < numerator + denominator, and numerator < 2^248.
        uint256 numerator = uint256(cents) * 10 ** (18 + uint256(decimals));
        uint256 denominator = answer * 100;
        assertGe(quoted * denominator, numerator, "rounding undercharged");
        assertLt((quoted - 1) * denominator, numerator, "rounding overcharged by a whole wei or more");
    }

    /// @dev The two mainnet plans, from $0.01 to $100,000,000 per ETH on an 8-decimal feed.
    function testFuzz_quote_productionPlansOverAnyPlausiblePrice(uint256 answer) public {
        answer = bound(answer, 1e6, 1e16);
        feed.setAnswer(int256(answer));
        assertEq(pass.quote(0), _referenceWei(PLAN0_CENTS, answer, FEED_DECIMALS), "plan 0");
        assertEq(pass.quote(1), _referenceWei(PLAN1_CENTS, answer, FEED_DECIMALS), "plan 1");
        assertEq(pass.quote(0), _referenceQuote(pass, feed, 0), "reference read from the pass and the feed");
    }

    /// @dev Anchors that do not go through the reference implementation.
    function test_quote_knownValues() public {
        assertEq(pass.quote(0), 0.012 ether, "$30 at $2,500");
        assertEq(pass.quote(1), 0.024 ether, "$60 at $2,500");
        feed.setAnswer(1e8);
        assertEq(pass.quote(0), 30 ether, "$30 at $1");
        feed.setAnswer(3000e8);
        assertEq(pass.quote(0), 0.01 ether, "$30 at $3,000");
        assertEq(pass.quote(1), 0.02 ether, "$60 at $3,000");
        feed.setAnswer(7000e8); // 30 / 7000 ETH does not divide evenly: rounded up
        assertEq(pass.quote(0), 4285714285714286, "$30 at $7,000");
    }

    /// @dev The same USD price gives the same wei whatever number of decimals the feed reports.
    function testFuzz_quote_isIndependentOfFeedScale(
        uint128 cents,
        uint256 answerSeed,
        uint8 answerBits,
        uint8 decimals,
        uint8 extraDecimals
    ) public {
        cents = uint128(bound(cents, 1, type(uint128).max));
        decimals = uint8(bound(decimals, 0, 18));
        extraDecimals = uint8(bound(extraDecimals, 0, 18 - decimals));
        uint256 answer = _spread(answerSeed, answerBits, 180); // times 10^18 still priceable
        MintPass p = _deployWithPrice(cents, answer, decimals);
        uint256 quoted = p.quote(0);

        feed.setDecimals(decimals + extraDecimals);
        feed.setAnswer(int256(answer * 10 ** uint256(extraDecimals)));
        assertEq(p.quote(0), quoted, "rescaling the feed changed the price");
    }

    /// @dev A more expensive ETH never makes a pass cost more wei, and a dearer plan never costs less.
    function testFuzz_quote_isMonotonic(
        uint128 centsA,
        uint128 centsB,
        uint256 answerSeedA,
        uint256 answerSeedB,
        uint8 answerBits,
        uint8 decimals
    ) public {
        uint128 cheap = uint128(bound(centsA, 1, type(uint128).max));
        uint128 dear = uint128(bound(centsB, cheap, type(uint128).max));
        decimals = uint8(bound(decimals, 0, 18));
        uint256 low = _spread(answerSeedA, answerBits, 249);
        uint256 high = bound(answerSeedB, low, MAX_PRICEABLE_ANSWER);

        MintPass.Plan[] memory plans = new MintPass.Plan[](2);
        plans[0] = MintPass.Plan({duration: 1 days, priceUsdCents: cheap});
        plans[1] = MintPass.Plan({duration: 1 days, priceUsdCents: dear});
        feed.setDecimals(decimals);
        feed.setAnswer(int256(low));
        MintPass p = new MintPass(NAME, SYMBOL, payout, address(feed), MAX_STALENESS, plans);

        uint256 cheapAtLow = p.quote(0);
        assertLe(cheapAtLow, p.quote(1), "the dearer plan is cheaper");
        feed.setAnswer(int256(high));
        assertLe(p.quote(0), cheapAtLow, "ETH went up and so did the price in wei");
    }

    function testFuzz_quoteAndPurchase_unknownPlanReverts(uint256 planId, uint256 value) public {
        planId = bound(planId, 2, type(uint256).max);
        bytes memory err = abi.encodeWithSelector(MintPass.InvalidPlan.selector, planId);
        vm.expectRevert(err);
        pass.quote(planId);
        vm.deal(alice, value);
        vm.expectRevert(err);
        vm.prank(alice);
        pass.purchase{value: value}(alice, planId);
    }

    // ------------------------------------------------------------------------------------------
    // Paying
    // ------------------------------------------------------------------------------------------

    function testFuzz_purchase_exactQuoteSucceeds_anyLessReverts(
        uint256 answerSeed,
        uint8 answerBits,
        uint8 decimals,
        uint256 planSeed,
        uint256 shortSeed
    ) public {
        _setFeed(answerSeed, answerBits, decimals);
        uint256 planId = planSeed % 2;
        uint256 quoted = pass.quote(planId);
        vm.deal(alice, quoted);

        // One wei short, then any amount short.
        uint256[2] memory shortBy = [uint256(1), bound(shortSeed, 1, quoted)];
        for (uint256 i = 0; i < shortBy.length; ++i) {
            uint256 sent = quoted - shortBy[i];
            vm.expectRevert(abi.encodeWithSelector(MintPass.InsufficientPayment.selector, quoted, sent));
            vm.prank(alice);
            pass.purchase{value: sent}(alice, planId);
        }
        assertEq(pass.tokenOf(alice), 0, "an underpaid purchase minted");
        assertEq(alice.balance, quoted, "an underpaid purchase took ETH");
        assertEq(payout.balance, 0, "an underpaid purchase paid the payout");

        vm.expectEmit(address(pass));
        emit IERC721.Transfer(address(0), alice, 1);
        vm.expectEmit(address(pass));
        emit IERC5192.Locked(1);
        vm.expectEmit(address(pass));
        emit MintPass.Purchased(alice, alice, 1, planId, quoted, _now() + _duration(planId));
        vm.prank(alice);
        assertEq(pass.purchase{value: quoted}(alice, planId), 1, "token id");

        assertEq(alice.balance, 0, "payer kept ETH after paying exactly the quote");
        assertEq(payout.balance, quoted, "payout did not get the quote");
        assertEq(address(pass).balance, 0, "the pass kept ETH");
        assertEq(pass.ownerOf(1), alice);
        assertEq(pass.balanceOf(alice), 1);
    }

    /// @dev Whatever is sent on top of the quote comes back to the payer, to the wei.
    function testFuzz_refund_isExactForAnyOverpayment(
        uint256 answerSeed,
        uint8 answerBits,
        uint8 decimals,
        uint256 planSeed,
        uint256 overpay,
        bool gift
    ) public {
        _setFeed(answerSeed, answerBits, decimals);
        uint256 planId = planSeed % 2;
        uint256 quoted = pass.quote(planId);
        overpay = bound(overpay, 0, type(uint256).max - quoted);
        address holder = gift ? bob : alice;

        vm.deal(alice, quoted + overpay);
        vm.expectEmit(address(pass));
        emit MintPass.Purchased(alice, holder, 1, planId, quoted, _now() + _duration(planId));
        vm.prank(alice);
        pass.purchase{value: quoted + overpay}(holder, planId);

        assertEq(alice.balance, overpay, "the payer's net spend is not the quote");
        assertEq(payout.balance, quoted, "the payout did not get exactly the quote");
        assertEq(address(pass).balance, 0, "the pass kept ETH");
        assertEq(pass.ownerOf(1), holder);
        if (gift) {
            assertEq(bob.balance, 0, "the refund went to the holder");
            assertEq(pass.tokenOf(alice), 0, "the payer of a gift got a pass");
            assertEq(pass.sinceOf(alice), 0, "the payer of a gift got a since");
        }
    }

    function testFuzz_refund_toAContractPayer(uint256 planSeed, uint256 overpay) public {
        uint256 planId = planSeed % 2;
        uint256 quoted = pass.quote(planId);
        overpay = bound(overpay, 0, type(uint128).max);
        ScriptedReceiver wallet = new ScriptedReceiver();

        _buy(pass, address(wallet), bob, planId, quoted + overpay);
        assertEq(address(wallet).balance, overpay, "the wallet's net spend is not the quote");
        assertEq(wallet.receives(), overpay == 0 ? 0 : 1, "a refund of zero must not call the payer");
        assertEq(payout.balance, quoted);
        assertEq(address(pass).balance, 0);
    }

    // ------------------------------------------------------------------------------------------
    // Feed validation
    // ------------------------------------------------------------------------------------------

    /// @dev An answer aged exactly maxStaleness is accepted; one second older is not.
    function testFuzz_staleness_boundary(uint256 maxStaleness, uint256 age, uint256 tooOld) public {
        maxStaleness = bound(maxStaleness, 1, 10 * YEAR);
        MintPass p = new MintPass(NAME, SYMBOL, payout, address(feed), maxStaleness, _productionPlans());
        uint256 updatedAt = _now();
        feed.setRound(ETH_USD, updatedAt);

        vm.warp(updatedAt + bound(age, 0, maxStaleness));
        assertEq(p.quote(0), 0.012 ether, "an answer within maxStaleness was refused");

        vm.warp(updatedAt + maxStaleness);
        assertEq(p.quote(0), 0.012 ether, "an answer aged exactly maxStaleness was refused");
        _buy(p, alice, alice, 0, 0.012 ether);
        assertEq(p.balanceOf(alice), 1);

        bytes memory stale = abi.encodeWithSelector(MintPass.StalePrice.selector, updatedAt);
        uint256[2] memory later = [uint256(1), bound(tooOld, 1, 100 * YEAR)];
        for (uint256 i = 0; i < later.length; ++i) {
            vm.warp(updatedAt + maxStaleness + later[i]);
            vm.expectRevert(stale);
            p.quote(0);
            vm.deal(bob, 1 ether);
            vm.expectRevert(stale);
            vm.prank(bob);
            p.purchase{value: 1 ether}(bob, 0);
        }
    }

    function testFuzz_staleness_updatedAtInTheFutureReverts(uint256 ahead) public {
        uint256 updatedAt = _now() + bound(ahead, 1, type(uint256).max - _now());
        feed.setRound(ETH_USD, updatedAt);
        _expectQuoteAndPurchaseRevert(abi.encodeWithSelector(MintPass.StalePrice.selector, updatedAt));
    }

    /// @dev Including block times so early that an age check alone would accept `updatedAt == 0`.
    function testFuzz_staleness_updatedAtZeroReverts(uint256 timestamp, bool early) public {
        timestamp = early ? bound(timestamp, 0, MAX_STALENESS) : bound(timestamp, 0, type(uint64).max);
        vm.warp(timestamp);
        feed.setRound(ETH_USD, 0);
        _expectQuoteAndPurchaseRevert(abi.encodeWithSelector(MintPass.StalePrice.selector, 0));
    }

    function testFuzz_feed_answerZeroOrNegativeReverts(int256 answer) public {
        answer = bound(answer, type(int256).min, 0);
        feed.setAnswer(answer);
        _expectQuoteAndPurchaseRevert(abi.encodeWithSelector(MintPass.InvalidPrice.selector, answer));
    }

    /// @dev An answer so large that `answer * 100` overflows is refused by checked arithmetic
    /// (Panic 0x11) rather than a named error. Chainlink answers are int192 at most, far below.
    function testFuzz_feed_answerTooLargeToPriceFailsClosed(uint256 answer) public {
        answer = bound(answer, MAX_PRICEABLE_ANSWER + 1, uint256(type(int256).max));
        feed.setAnswer(int256(answer));
        _expectQuoteAndPurchaseRevert(stdError.arithmeticError);

        feed.setAnswer(int256(MAX_PRICEABLE_ANSWER));
        assertEq(pass.quote(0), 1, "the largest priceable answer");
    }

    function testFuzz_feed_moreThan18DecimalsAfterDeploymentReverts(uint8 decimals) public {
        decimals = uint8(bound(decimals, 19, 255));
        feed.setDecimals(decimals);
        _expectQuoteAndPurchaseRevert(abi.encodeWithSelector(MintPass.UnsupportedFeedDecimals.selector, decimals));
    }

    function test_feed_thatRevertsBlocksQuoteAndPurchase() public {
        feed.setShouldRevert(true);
        _expectQuoteAndPurchaseRevert(abi.encodeWithSignature("Error(string)", "MockAggregator: reverted"));
    }

    // ------------------------------------------------------------------------------------------
    // Renewal, expiry and MAX_PREPAID
    // ------------------------------------------------------------------------------------------

    function testFuzz_renewal_stacksOnTheRemainingTime(uint256 firstPlan, uint256 secondPlan, uint256 wait, bool gift)
        public
    {
        firstPlan %= 2;
        secondPlan %= 2;
        uint256 mintedAt = _now();
        _buy(pass, alice, alice, firstPlan, pass.quote(firstPlan));
        uint256 firstExpiry = mintedAt + _duration(firstPlan);
        assertEq(pass.expiresAt(1), firstExpiry, "expiry of a new pass is not now + duration");

        // Any moment while the pass is still valid, the last second included.
        _advance(bound(wait, 0, _duration(firstPlan) - 1));
        assertEq(pass.balanceOf(alice), 1);
        vm.expectEmit(address(pass));
        emit MintPass.Purchased(gift ? bob : alice, alice, 1, secondPlan, pass.quote(secondPlan), firstExpiry + _duration(secondPlan));
        assertEq(_buy(pass, gift ? bob : alice, alice, secondPlan, pass.quote(secondPlan)), 1, "a renewal changed the token id");

        assertEq(pass.expiresAt(1), firstExpiry + _duration(secondPlan), "a renewal did not stack on the old expiry");
        assertEq(pass.sinceOf(alice), mintedAt, "a renewal changed since");
        assertEq(_rawLastTokenId(pass), 1, "a renewal consumed a token id");
        assertEq(pass.tokenOf(bob), 0, "paying for someone's renewal minted a pass");
    }

    function testFuzz_expiredPass_restartsFromNow(uint256 firstPlan, uint256 secondPlan, uint256 late, bool gift) public {
        firstPlan %= 2;
        secondPlan %= 2;
        uint256 mintedAt = _now();
        _buy(pass, alice, alice, firstPlan, pass.quote(firstPlan));

        // From the expiry second itself up to decades later.
        _advance(_duration(firstPlan) + bound(late, 0, 50 * YEAR));
        assertEq(pass.balanceOf(alice), 0, "the pass did not expire");
        assertEq(pass.ownerOf(1), alice, "an expired pass lost its owner");

        _buy(pass, gift ? bob : alice, alice, secondPlan, pass.quote(secondPlan));
        assertEq(pass.expiresAt(1), _now() + _duration(secondPlan), "an expired pass did not restart from now");
        assertEq(pass.balanceOf(alice), 1);
        assertEq(pass.tokenOf(alice), 1, "buying again after expiry changed the token id");
        assertEq(pass.sinceOf(alice), mintedAt, "buying again after expiry changed since");
        assertEq(_rawLastTokenId(pass), 1, "buying again after expiry consumed a token id");
    }

    function testFuzz_balanceOf_isOneExactlyUntilExpiry(uint256 planSeed, uint256 elapsed) public {
        uint256 planId = planSeed % 2;
        uint256 mintedAt = _now();
        _buy(pass, alice, alice, planId, pass.quote(planId));
        uint256 expiry = pass.expiresAt(1);

        vm.warp(mintedAt + bound(elapsed, 0, 2 * _duration(planId)));
        assertEq(pass.balanceOf(alice), _now() < expiry ? 1 : 0, "balanceOf");
        assertEq(pass.isValid(alice), _now() < expiry, "isValid");

        vm.warp(expiry - 1);
        assertEq(pass.balanceOf(alice), 1, "one second before expiry");
        assertTrue(pass.isValid(alice));
        vm.warp(expiry);
        assertEq(pass.balanceOf(alice), 0, "at expiry");
        assertFalse(pass.isValid(alice));
        assertEq(pass.ownerOf(1), alice, "the token outlives its validity");
        assertTrue(pass.locked(1));

        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidOwner.selector, address(0)));
        pass.balanceOf(address(0));
    }

    /// @dev The mainnet plans: three 3-year purchases and one 1-year purchase land exactly on the
    /// limit; nothing more fits until time has passed.
    function test_maxPrepaid_productionPlans() public {
        uint256 start = _now();
        for (uint256 i = 0; i < 3; ++i) {
            _buy(pass, alice, alice, 1, pass.quote(1));
        }
        _buy(pass, alice, alice, 0, pass.quote(0));
        assertEq(pass.expiresAt(1), start + MAX_PREPAID, "10 years ahead is exactly the limit");

        _expectPrepaidLimit(pass, 0, start + 11 * YEAR, start + MAX_PREPAID);
        _expectPrepaidLimit(pass, 1, start + 13 * YEAR, start + MAX_PREPAID);

        // One year later there is room for one more year: one second earlier there is not.
        _advance(YEAR - 1);
        _expectPrepaidLimit(pass, 0, start + 11 * YEAR, _now() + MAX_PREPAID);
        _advance(1);
        _buy(pass, alice, alice, 0, pass.quote(0));
        assertEq(pass.expiresAt(1), _now() + MAX_PREPAID);
    }

    /// @dev For any first plan and any moment of renewal: the plan that lands exactly on
    /// `now + MAX_PREPAID` is sold, the plan one second longer is refused.
    function testFuzz_maxPrepaid_exactlyAtLimitPasses_oneSecondPastReverts(uint256 firstDuration, uint256 elapsed) public {
        firstDuration = bound(firstDuration, 1, MAX_PREPAID - 1);
        elapsed = bound(elapsed, 0, firstDuration - 1); // the pass is still valid at the renewal
        // Seconds that can still be added at the renewal: between 1 and MAX_PREPAID - 1.
        uint256 room = MAX_PREPAID - firstDuration + elapsed;

        MintPass.Plan[] memory plans = new MintPass.Plan[](3);
        plans[0] = MintPass.Plan({duration: uint64(firstDuration), priceUsdCents: PLAN0_CENTS});
        plans[1] = MintPass.Plan({duration: uint64(room), priceUsdCents: PLAN0_CENTS});
        plans[2] = MintPass.Plan({duration: uint64(room + 1), priceUsdCents: PLAN0_CENTS});
        MintPass p = new MintPass(NAME, SYMBOL, payout, address(feed), MAX_STALENESS, plans);

        uint256 start = _now();
        _buy(p, alice, alice, 0, 0.012 ether);
        _advance(elapsed);
        uint256 limit = _now() + MAX_PREPAID;
        assertEq(start + firstDuration + room, limit, "test setup: plan 1 must land on the limit");

        _expectPrepaidLimit(p, 2, limit + 1, limit);
        assertEq(p.expiresAt(1), start + firstDuration, "a refused renewal changed the expiry");

        _buy(p, alice, alice, 1, 0.012 ether);
        assertEq(p.expiresAt(1), limit, "the renewal that lands exactly on the limit was not applied");

        // Full: not even the shortest plan fits now.
        _expectPrepaidLimit(p, plans[0].duration <= plans[1].duration ? 0 : 1, limit + _min(firstDuration, room), limit);
    }

    /// @dev A plan as long as MAX_PREPAID can be bought, but never stacked.
    function testFuzz_maxPrepaid_planOfMaximumLength(uint256 elapsed) public {
        MintPass p = new MintPass(NAME, SYMBOL, payout, address(feed), MAX_STALENESS, _singlePlan(uint64(MAX_PREPAID), 1));
        uint256 start = _now();
        _buy(p, alice, alice, 0, p.quote(0));
        assertEq(p.expiresAt(1), start + MAX_PREPAID);

        elapsed = bound(elapsed, 0, 2 * MAX_PREPAID);
        _advance(elapsed);
        if (elapsed < MAX_PREPAID) {
            _expectPrepaidLimit(p, 0, start + 2 * MAX_PREPAID, _now() + MAX_PREPAID);
        } else {
            _buy(p, alice, alice, 0, p.quote(0));
            assertEq(p.expiresAt(1), _now() + MAX_PREPAID);
        }
    }

    // ------------------------------------------------------------------------------------------
    // uint64 storage fields
    // ------------------------------------------------------------------------------------------

    /**
     * @dev `since` and `expiresAt` are stored as uint64. At any block time, including ones no
     * chain will reach, a purchase either stores exactly the uint256 result or reverts with
     * SafeCast's error; it never stores a truncated value.
     */
    function testFuzz_uint64Fields_neverTruncate(uint256 timestamp, bool nearTheEdge, uint256 planSeed) public {
        uint256 edge = type(uint64).max;
        timestamp = nearTheEdge ? bound(timestamp, edge - 4 * YEAR, edge + 4 * YEAR) : bound(timestamp, 1, 1 << 70);
        uint256 planId = planSeed % 2;
        vm.warp(timestamp);
        assertEq(_now(), timestamp, "test setup: the EVM did not take the block time");
        feed.setAnswer(ETH_USD);
        vm.deal(alice, 1 ether);

        uint256 expiry = timestamp + _duration(planId);
        if (timestamp > edge) {
            vm.expectRevert(abi.encodeWithSelector(SafeCast.SafeCastOverflowedUintDowncast.selector, 64, timestamp));
        } else if (expiry > edge) {
            vm.expectRevert(abi.encodeWithSelector(SafeCast.SafeCastOverflowedUintDowncast.selector, 64, expiry));
        }
        vm.prank(alice);
        pass.purchase{value: 1 ether}(alice, planId);

        if (expiry > edge) {
            assertEq(pass.tokenOf(alice), 0, "a purchase that cannot be stored went through");
            assertEq(_rawHolder(pass, alice), 0);
        } else {
            assertEq(pass.sinceOf(alice), timestamp, "since was truncated");
            assertEq(pass.expiresAt(1), expiry, "expiresAt was truncated");
            assertEq(_rawHolder(pass, alice), 1 | (expiry << 64) | (timestamp << 128), "holder slot");
        }
    }

    /// @dev The same for a renewal, where only `expiresAt` is written.
    function testFuzz_uint64Fields_renewalNeverTruncates(uint256 timestamp, uint256 planSeed) public {
        uint256 edge = type(uint64).max;
        uint256 planId = planSeed % 2;
        uint256 mintedAt = _now();
        _buy(pass, alice, alice, 0, pass.quote(0));
        uint256 firstExpiry = pass.expiresAt(1);

        timestamp = bound(timestamp, edge - 4 * YEAR, edge + 4 * YEAR);
        vm.warp(timestamp);
        feed.setAnswer(ETH_USD);
        vm.deal(alice, 1 ether);
        uint256 expiry = timestamp + _duration(planId);
        if (expiry > edge) {
            vm.expectRevert(abi.encodeWithSelector(SafeCast.SafeCastOverflowedUintDowncast.selector, 64, expiry));
        }
        vm.prank(alice);
        pass.purchase{value: 1 ether}(alice, planId);

        assertEq(pass.expiresAt(1), expiry > edge ? firstExpiry : expiry, "expiresAt was truncated");
        assertEq(pass.sinceOf(alice), mintedAt, "since changed");
    }

    /// @dev The token id counter is a uint64 packed next to `payout`. 2^64 mints cannot happen, so
    /// the counter is forced to its maximum: the next mint must revert instead of wrapping to 0
    /// or spilling into the payout address.
    function test_uint64Fields_tokenIdCounterCannotWrap() public {
        _buy(pass, alice, alice, 0, pass.quote(0));
        assertEq(_rawPayoutSlot(pass), uint256(uint160(payout)) | (1 << 160), "test setup: slot layout");
        vm.store(
            address(pass),
            bytes32(SLOT_PAYOUT_AND_LAST_TOKEN_ID),
            bytes32(uint256(uint160(payout)) | (uint256(type(uint64).max) << 160))
        );

        vm.deal(bob, 1 ether);
        vm.expectRevert(stdError.arithmeticError);
        vm.prank(bob);
        pass.purchase{value: 1 ether}(bob, 0);

        assertEq(pass.payout(), payout, "payout was disturbed");
        assertEq(_rawLastTokenId(pass), type(uint64).max);
        // Existing holders are unaffected.
        assertEq(_buy(pass, alice, alice, 0, pass.quote(0)), 1);
    }

    // ------------------------------------------------------------------------------------------
    // Constructor validation
    // ------------------------------------------------------------------------------------------

    function test_constructor_rejectsTheZeroPayout() public {
        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidPayout.selector, address(0)));
        new MintPass(NAME, SYMBOL, address(0), address(feed), MAX_STALENESS, _productionPlans());
    }

    function test_constructor_rejectsItselfAsPayout() public {
        address self = vm.computeCreateAddress(address(this), vm.getNonce(address(this)));
        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidPayout.selector, self));
        new MintPass(NAME, SYMBOL, self, address(feed), MAX_STALENESS, _productionPlans());
    }

    function testFuzz_constructor_rejectsAFeedWithoutCode(address feed_) public {
        vm.assume(feed_.code.length == 0);
        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidFeed.selector, feed_));
        new MintPass(NAME, SYMBOL, payout, feed_, MAX_STALENESS, _productionPlans());
    }

    function test_constructor_rejectsAContractThatIsNotAFeed() public {
        address notAFeed = address(new ScriptedReceiver()); // has code, but no decimals()
        vm.expectRevert(bytes(""));
        new MintPass(NAME, SYMBOL, payout, notAFeed, MAX_STALENESS, _productionPlans());
    }

    function test_constructor_rejectsDecimalsThatDoNotFitUint8() public {
        address wide = address(new WideDecimalsFeed());
        vm.expectRevert(bytes(""));
        new MintPass(NAME, SYMBOL, payout, wide, MAX_STALENESS, _productionPlans());
    }

    function testFuzz_constructor_rejectsMoreThan18Decimals(uint8 decimals) public {
        decimals = uint8(bound(decimals, 19, 255));
        MockAggregator wide = new MockAggregator(decimals, ETH_USD);
        vm.expectRevert(abi.encodeWithSelector(MintPass.UnsupportedFeedDecimals.selector, decimals));
        new MintPass(NAME, SYMBOL, payout, address(wide), MAX_STALENESS, _productionPlans());
    }

    function test_constructor_rejectsZeroMaxStaleness() public {
        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidMaxStaleness.selector));
        new MintPass(NAME, SYMBOL, payout, address(feed), 0, _productionPlans());
    }

    function test_constructor_rejectsNoPlans() public {
        vm.expectRevert(abi.encodeWithSelector(MintPass.NoPlans.selector));
        new MintPass(NAME, SYMBOL, payout, address(feed), MAX_STALENESS, new MintPass.Plan[](0));
    }

    /// @dev A zero duration, a duration above MAX_PREPAID or a zero price, at any position.
    function testFuzz_constructor_rejectsAnInvalidPlanAtAnyIndex(uint256 count, uint256 index, uint256 defect, uint64 tooLong)
        public
    {
        count = bound(count, 1, 12);
        index = bound(index, 0, count - 1);
        MintPass.Plan[] memory plans = new MintPass.Plan[](count);
        for (uint256 i = 0; i < count; ++i) {
            plans[i] = MintPass.Plan({duration: uint64(1 days * (i + 1)), priceUsdCents: uint128(100 * (i + 1))});
        }
        defect %= 3;
        if (defect == 0) plans[index].duration = 0;
        else if (defect == 1) plans[index].duration = uint64(bound(tooLong, MAX_PREPAID + 1, type(uint64).max));
        else plans[index].priceUsdCents = 0;

        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidPlanConfig.selector, index));
        new MintPass(NAME, SYMBOL, payout, address(feed), MAX_STALENESS, plans);
    }

    /// @dev Everything valid is accepted and stored as given, with nothing sold and nothing pending.
    function testFuzz_constructor_storesAnyValidConfiguration(
        string memory name_,
        string memory symbol_,
        address payout_,
        uint256 maxStaleness,
        uint8 decimals,
        uint64[4] memory durations,
        uint128[4] memory prices,
        uint256 count
    ) public {
        vm.assume(payout_ != address(0));
        vm.assume(payout_ != vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 1));
        maxStaleness = bound(maxStaleness, 1, type(uint256).max);
        count = bound(count, 1, 4);
        MintPass.Plan[] memory plans = new MintPass.Plan[](count);
        for (uint256 i = 0; i < count; ++i) {
            plans[i] = MintPass.Plan({
                duration: uint64(bound(durations[i], 1, MAX_PREPAID)),
                priceUsdCents: uint128(bound(prices[i], 1, type(uint128).max))
            });
        }
        MockAggregator feed_ = new MockAggregator(uint8(bound(decimals, 0, 18)), ETH_USD);
        MintPass p = new MintPass(name_, symbol_, payout_, address(feed_), maxStaleness, plans);

        assertEq(p.name(), name_);
        assertEq(p.symbol(), symbol_);
        assertEq(p.payout(), payout_);
        assertEq(p.pendingPayout(), address(0));
        assertEq(address(p.priceFeed()), address(feed_));
        assertEq(p.maxStaleness(), maxStaleness);
        assertEq(p.planCount(), count);
        MintPass.Plan[] memory stored = p.plans();
        assertEq(stored.length, count);
        for (uint256 i = 0; i < count; ++i) {
            assertEq(stored[i].duration, plans[i].duration);
            assertEq(stored[i].priceUsdCents, plans[i].priceUsdCents);
        }
        assertEq(_rawLastTokenId(p), 0);
        assertEq(address(p).balance, 0);
    }

    // ------------------------------------------------------------------------------------------
    // Reentrancy
    // ------------------------------------------------------------------------------------------

    /// @dev A payout that buys another pass from inside the payout transfer is stopped by the guard.
    function testFuzz_reentrancy_payoutIntoPurchase(bool bubble, uint256 planSeed, uint256 innerPlanSeed, uint256 overpay)
        public
    {
        (MintPass p, ScriptedReceiver attacker) = _deployWithScriptedPayout();
        attacker.script(p, ScriptedReceiver.Mode.ReenterPurchase, bubble, bob, innerPlanSeed % 2);
        uint256 quoted = p.quote(planSeed % 2);
        overpay = bound(overpay, 0, 100 ether);
        vm.deal(alice, quoted + overpay);

        if (bubble) vm.expectRevert(abi.encodeWithSelector(MintPass.PayoutFailed.selector));
        vm.prank(alice);
        p.purchase{value: quoted + overpay}(alice, planSeed % 2);

        assertEq(p.tokenOf(bob), 0, "the re-entrant purchase minted");
        assertEq(address(p).balance, 0);
        if (bubble) {
            assertEq(p.tokenOf(alice), 0, "a reverted purchase minted");
            assertEq(_rawLastTokenId(p), 0);
            assertEq(alice.balance, quoted + overpay, "a reverted purchase kept ETH");
            assertEq(address(attacker).balance, 0);
        } else {
            _assertGuardStopped(attacker);
            assertEq(p.tokenOf(alice), 1);
            assertEq(_rawLastTokenId(p), 1, "more than one pass was sold");
            assertEq(alice.balance, overpay);
            assertEq(address(attacker).balance, quoted, "the payout got more or less than one price");
        }
    }

    /**
     * @dev proposePayout is not behind the guard, so the payout can call it from inside the payout
     * transfer. That is the payout using its own right at an odd moment: the effect is the same as
     * calling it in a separate transaction, and the purchase completes normally.
     */
    function testFuzz_reentrancy_payoutIntoProposePayout(bool bubble, address proposed, uint256 overpay) public {
        (MintPass p, ScriptedReceiver attacker) = _deployWithScriptedPayout();
        attacker.script(p, ScriptedReceiver.Mode.ReenterProposePayout, bubble, proposed, 0);
        bool validProposal = proposed != address(0) && proposed != address(p);
        uint256 quoted = p.quote(0);
        overpay = bound(overpay, 0, 100 ether);
        vm.deal(alice, quoted + overpay);

        if (bubble && !validProposal) vm.expectRevert(abi.encodeWithSelector(MintPass.PayoutFailed.selector));
        vm.prank(alice);
        p.purchase{value: quoted + overpay}(alice, 0);

        assertEq(p.payout(), address(attacker), "proposing changed the payout");
        assertEq(p.pendingPayout(), validProposal ? proposed : address(0));
        if (bubble && !validProposal) {
            assertEq(p.tokenOf(alice), 0);
            assertEq(alice.balance, quoted + overpay);
        } else {
            assertEq(p.tokenOf(alice), 1);
            assertEq(_rawLastTokenId(p), 1, "the proposal disturbed the token id counter");
            assertEq(alice.balance, overpay);
            assertEq(address(attacker).balance, quoted);
            assertEq(address(p).balance, 0);
            if (!validProposal) {
                assertEq(
                    attacker.lastReentryError(), abi.encodeWithSelector(MintPass.InvalidPayout.selector, proposed)
                );
            }
        }
    }

    /// @dev The payout calling acceptPayout from inside the payout transfer: refused unless it
    /// had nominated itself, in which case nothing changes but the pending proposal is cleared.
    function testFuzz_reentrancy_payoutIntoAcceptPayout(bool bubble, bool nominatedItself, uint256 overpay) public {
        (MintPass p, ScriptedReceiver attacker) = _deployWithScriptedPayout();
        attacker.script(p, ScriptedReceiver.Mode.ReenterAcceptPayout, bubble, address(0), 0);
        vm.prank(address(attacker));
        p.proposePayout(nominatedItself ? address(attacker) : bob);
        uint256 quoted = p.quote(0);
        overpay = bound(overpay, 0, 100 ether);
        vm.deal(alice, quoted + overpay);

        bool reverts = bubble && !nominatedItself;
        if (reverts) vm.expectRevert(abi.encodeWithSelector(MintPass.PayoutFailed.selector));
        vm.prank(alice);
        p.purchase{value: quoted + overpay}(alice, 0);

        assertEq(p.payout(), address(attacker), "the payout changed");
        assertEq(p.pendingPayout(), nominatedItself ? address(0) : bob);
        assertEq(p.tokenOf(alice), reverts ? 0 : 1);
        assertEq(address(attacker).balance, reverts ? 0 : quoted);
        assertEq(alice.balance, reverts ? quoted + overpay : overpay);
        if (!bubble && !nominatedItself) {
            assertEq(
                attacker.lastReentryError(),
                abi.encodeWithSelector(MintPass.NotPendingPayout.selector, address(attacker))
            );
        }
    }

    /// @dev A payer that buys another pass with its refund, from inside the refund transfer.
    function testFuzz_reentrancy_refundIntoPurchase(bool bubble, uint256 planSeed, uint256 innerPlanSeed, uint256 overpay)
        public
    {
        ScriptedReceiver attacker = new ScriptedReceiver();
        attacker.script(pass, ScriptedReceiver.Mode.ReenterPurchase, bubble, bob, innerPlanSeed % 2);
        uint256 quoted = pass.quote(planSeed % 2);
        // At least 1 wei over, so there is a refund; usually enough to pay for a second pass.
        overpay = bound(overpay, 1, 100 ether);
        vm.deal(address(attacker), quoted + overpay);

        if (bubble) vm.expectRevert(abi.encodeWithSelector(MintPass.RefundFailed.selector));
        vm.prank(address(attacker));
        pass.purchase{value: quoted + overpay}(alice, planSeed % 2);

        assertEq(pass.tokenOf(bob), 0, "the re-entrant purchase minted");
        assertEq(address(pass).balance, 0);
        if (bubble) {
            assertEq(pass.tokenOf(alice), 0, "a reverted purchase minted");
            assertEq(payout.balance, 0, "a reverted purchase paid the payout");
            assertEq(address(attacker).balance, quoted + overpay);
        } else {
            _assertGuardStopped(attacker);
            assertEq(pass.tokenOf(alice), 1);
            assertEq(_rawLastTokenId(pass), 1, "more than one pass was sold");
            assertEq(payout.balance, quoted, "the payout got more or less than one price");
            assertEq(address(attacker).balance, overpay, "the payer's net spend is not one price");
        }
    }

    /// @dev A payer is not the payout, so proposing from inside its refund is refused.
    function testFuzz_reentrancy_refundIntoProposePayout(bool bubble, address proposed, uint256 overpay) public {
        ScriptedReceiver attacker = new ScriptedReceiver();
        attacker.script(pass, ScriptedReceiver.Mode.ReenterProposePayout, bubble, proposed, 0);
        uint256 quoted = pass.quote(0);
        overpay = bound(overpay, 1, 100 ether);
        vm.deal(address(attacker), quoted + overpay);

        if (bubble) vm.expectRevert(abi.encodeWithSelector(MintPass.RefundFailed.selector));
        vm.prank(address(attacker));
        pass.purchase{value: quoted + overpay}(alice, 0);

        assertEq(pass.payout(), payout);
        assertEq(pass.pendingPayout(), address(0), "a payer proposed a payout");
        assertEq(pass.tokenOf(alice), bubble ? 0 : 1);
        assertEq(payout.balance, bubble ? 0 : quoted);
        if (!bubble) {
            assertEq(
                attacker.lastReentryError(), abi.encodeWithSelector(MintPass.NotPayout.selector, address(attacker))
            );
        }
    }

    /**
     * @dev The pending payout accepting from inside its own refund. acceptPayout is not behind the
     * guard, so it succeeds mid-purchase, but only after the price of that purchase has gone to
     * the payout it was bought under.
     */
    function testFuzz_reentrancy_refundIntoAcceptPayout(bool bubble, bool isPending, uint256 overpay) public {
        ScriptedReceiver attacker = new ScriptedReceiver();
        attacker.script(pass, ScriptedReceiver.Mode.ReenterAcceptPayout, bubble, address(0), 0);
        vm.prank(payout);
        pass.proposePayout(isPending ? address(attacker) : bob);
        uint256 quoted = pass.quote(0);
        overpay = bound(overpay, 1, 100 ether);
        vm.deal(address(attacker), quoted + overpay);

        bool reverts = bubble && !isPending;
        if (reverts) vm.expectRevert(abi.encodeWithSelector(MintPass.RefundFailed.selector));
        vm.prank(address(attacker));
        pass.purchase{value: quoted + overpay}(alice, 0);

        assertEq(pass.payout(), isPending ? address(attacker) : payout);
        assertEq(pass.pendingPayout(), isPending ? address(0) : bob);
        assertEq(pass.tokenOf(alice), reverts ? 0 : 1);
        assertEq(_rawLastTokenId(pass), reverts ? 0 : 1, "accepting mid-purchase disturbed the token id counter");
        assertEq(payout.balance, reverts ? 0 : quoted, "the price did not go to the payout of the purchase");
        assertEq(address(attacker).balance, reverts ? quoted + overpay : overpay, "the new payout got more than its refund");
        assertEq(address(pass).balance, 0);
    }

    /// @dev Every state change is made before any ETH leaves: both callbacks already see the
    /// finished purchase.
    function testFuzz_callbacks_seeTheFinishedPurchase(uint256 planSeed, uint256 overpay, bool renewal) public {
        CallbackProbe payoutProbe = new CallbackProbe();
        CallbackProbe payerProbe = new CallbackProbe();
        MintPass p = _deployProduction(address(payoutProbe), address(feed));
        uint256 planId = planSeed % 2;
        uint256 quoted = p.quote(planId);
        overpay = bound(overpay, 1, 100 ether);
        uint256 since = _now();
        if (renewal) {
            _buy(p, bob, alice, 0, p.quote(0));
            _advance(30 days);
        }
        payoutProbe.watch(p, alice);
        payerProbe.watch(p, alice);

        _buy(p, address(payerProbe), alice, planId, quoted + overpay);
        uint256 expiry = p.expiresAt(1);
        assertEq(expiry, (renewal ? since + PLAN0_DURATION : _now()) + _duration(planId));

        assertTrue(payoutProbe.called() && payerProbe.called(), "a callback did not run");
        CallbackProbe[2] memory probes = [payoutProbe, payerProbe];
        for (uint256 i = 0; i < probes.length; ++i) {
            assertEq(probes[i].tokenId(), 1, "token id seen in the callback");
            assertEq(probes[i].owner(), alice, "owner seen in the callback");
            assertEq(probes[i].expiresAt(), expiry, "expiry seen in the callback");
            assertEq(probes[i].since(), since, "since seen in the callback");
            assertEq(probes[i].balance(), 1, "balanceOf seen in the callback");
        }
        // While the payout is paid the pass still holds the refund; while the payer is refunded, nothing.
        assertEq(payoutProbe.passEth(), overpay);
        assertEq(payerProbe.passEth(), 0);
    }

    // ------------------------------------------------------------------------------------------
    // A payout or a payer that cannot receive ETH
    // ------------------------------------------------------------------------------------------

    function testFuzz_payoutThatRejectsEth_blocksPurchasesUntilRotated(uint256 planSeed, uint256 overpay) public {
        (MintPass p, ScriptedReceiver badPayout) = _deployWithScriptedPayout();
        badPayout.script(p, ScriptedReceiver.Mode.Reject, false, address(0), 0);
        uint256 planId = planSeed % 2;
        uint256 quoted = p.quote(planId);
        overpay = bound(overpay, 0, 100 ether);
        vm.deal(alice, quoted + overpay);

        vm.expectRevert(abi.encodeWithSelector(MintPass.PayoutFailed.selector));
        vm.prank(alice);
        p.purchase{value: quoted + overpay}(alice, planId);
        assertEq(p.tokenOf(alice), 0);
        assertEq(_rawHolder(p, alice), 0);
        assertEq(_rawLastTokenId(p), 0);
        assertEq(alice.balance, quoted + overpay);

        // The way out: the payout hands over to an address that can be paid.
        vm.prank(address(badPayout));
        p.proposePayout(payout);
        vm.prank(payout);
        p.acceptPayout();
        vm.prank(alice);
        p.purchase{value: quoted + overpay}(alice, planId);
        assertEq(p.tokenOf(alice), 1);
        assertEq(payout.balance, quoted);
        assertEq(alice.balance, overpay);
    }

    function test_payoutWithoutAReceiveFunction_blocksPurchases() public {
        MintPass p = _deployProduction(address(feed), address(feed)); // the feed mock takes no ETH
        vm.deal(alice, 1 ether);
        vm.expectRevert(abi.encodeWithSelector(MintPass.PayoutFailed.selector));
        vm.prank(alice);
        p.purchase{value: 1 ether}(alice, 0);
    }

    function testFuzz_payerThatRejectsItsRefund(uint256 planSeed, uint256 overpay) public {
        ScriptedReceiver payer = new ScriptedReceiver();
        payer.script(pass, ScriptedReceiver.Mode.Reject, false, address(0), 0);
        uint256 planId = planSeed % 2;
        uint256 quoted = pass.quote(planId);
        overpay = bound(overpay, 1, 100 ether);
        vm.deal(address(payer), quoted + overpay);

        vm.expectRevert(abi.encodeWithSelector(MintPass.RefundFailed.selector));
        vm.prank(address(payer));
        pass.purchase{value: quoted + overpay}(alice, planId);
        assertEq(pass.tokenOf(alice), 0);
        assertEq(payout.balance, 0, "a reverted purchase paid the payout");
        assertEq(address(payer).balance, quoted + overpay);

        // Paying exactly the quote needs no refund and works.
        vm.prank(address(payer));
        pass.purchase{value: quoted}(alice, planId);
        assertEq(pass.tokenOf(alice), 1);
        assertEq(payout.balance, quoted);
        assertEq(address(payer).balance, overpay);
    }

    // ------------------------------------------------------------------------------------------
    // Recipients
    // ------------------------------------------------------------------------------------------

    /// @dev Any non-zero address can be given a pass, and it is never called: the purchase works
    /// even when every call to the recipient would revert.
    function testFuzz_purchase_toAnyAddress_neverCallsIt(address to, uint256 planSeed, uint256 overpay) public {
        vm.assume(to != address(0) && to != alice && to != payout);
        // The feed is read by every purchase and the pass is the contract being called, so "never
        // called" cannot be asked of them; test_purchase_toContractsThePayoutAndThePassItself
        // buys for both.
        vm.assume(to != address(feed) && to != address(pass));
        assumeNotPrecompile(to);
        assumeNotForgeAddress(to);
        if (to.code.length == 0) vm.etch(to, hex"60006000fd"); // PUSH1 0 PUSH1 0 REVERT
        uint256 planId = planSeed % 2;
        uint256 quoted = pass.quote(planId);
        overpay = bound(overpay, 0, 100 ether);
        uint256 balanceBefore = to.balance;

        vm.expectCall(to, bytes(""), 0); // no call to `to`, with any calldata
        _buy(pass, alice, to, planId, quoted + overpay);

        assertEq(pass.ownerOf(1), to);
        assertEq(pass.tokenOf(to), 1);
        assertEq(pass.balanceOf(to), 1);
        assertEq(to.balance, balanceBefore, "the recipient's ETH changed");
    }

    function test_purchase_toContractsThePayoutAndThePassItself() public {
        uint256 quoted = pass.quote(0);

        // A contract with no ERC-721 receiver hook.
        assertEq(_buy(pass, alice, address(feed), 0, quoted), 1);
        assertEq(pass.balanceOf(address(feed)), 1);

        // The payout as holder, paid by someone else and then by itself.
        assertEq(_buy(pass, alice, payout, 0, quoted), 2);
        assertEq(pass.balanceOf(payout), 1);
        assertEq(payout.balance, 2 * quoted);
        vm.prank(payout);
        pass.purchase{value: quoted}(payout, 0);
        assertEq(payout.balance, 2 * quoted, "a payout renewing its own pass must break even");

        // The pass contract itself: allowed and harmless, the token just sits there.
        assertEq(_buy(pass, alice, address(pass), 0, quoted), 3);
        assertEq(pass.ownerOf(3), address(pass));
        assertEq(pass.balanceOf(address(pass)), 1);
        assertEq(address(pass).balance, 0);
        assertEq(payout.balance, 3 * quoted);
    }

    function testFuzz_purchase_toTheZeroAddressReverts(uint256 planId, uint256 value) public {
        vm.deal(alice, value);
        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidRecipient.selector));
        vm.prank(alice);
        pass.purchase{value: value}(address(0), planId);
    }

    // ------------------------------------------------------------------------------------------
    // Soulbound
    // ------------------------------------------------------------------------------------------

    function testFuzz_soulbound_noTransferSucceeds(
        address caller,
        address from,
        address to,
        uint256 tokenId,
        bytes memory data,
        uint256 shape
    ) public {
        // The first version of this test let the zero address be the caller and failed on it. No
        // call on Ethereum comes from the zero address, so it is left out here; what the contract
        // would do for it is recorded under "The zero address as sender" below.
        vm.assume(caller != address(0));
        _buy(pass, alice, alice, 0, pass.quote(0));
        _buy(pass, alice, bob, 0, pass.quote(0));
        // Mostly an existing token, moved by or from its owner.
        if (shape % 4 != 0) tokenId = bound(tokenId, 1, 2);
        bool exists = tokenId == 1 || tokenId == 2;
        if (exists && (shape >> 8) % 2 == 0) from = pass.ownerOf(tokenId);
        if (exists && (shape >> 16) % 2 == 0) caller = pass.ownerOf(tokenId);

        bytes memory err = to == address(0)
            ? abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(0))
            : exists
                ? abi.encodeWithSelector(MintPass.Soulbound.selector)
                : abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, tokenId);

        vm.expectRevert(err);
        vm.prank(caller);
        pass.transferFrom(from, to, tokenId);
        vm.expectRevert(err);
        vm.prank(caller);
        pass.safeTransferFrom(from, to, tokenId);
        vm.expectRevert(err);
        vm.prank(caller);
        pass.safeTransferFrom(from, to, tokenId, data);

        assertEq(pass.ownerOf(1), alice);
        assertEq(pass.ownerOf(2), bob);
        assertEq(_rawLastTokenId(pass), 2, "a transfer minted");
    }

    function testFuzz_soulbound_noApprovalSucceeds(address caller, address operator, uint256 tokenId, bool approved, bool byOwner)
        public
    {
        _buy(pass, alice, alice, 0, pass.quote(0));
        if (byOwner) (caller, tokenId) = (alice, 1);
        bytes memory err = abi.encodeWithSelector(MintPass.Soulbound.selector);

        vm.expectRevert(err);
        vm.prank(caller);
        pass.approve(operator, tokenId);
        vm.expectRevert(err);
        vm.prank(caller);
        pass.setApprovalForAll(operator, approved);

        assertEq(pass.getApproved(1), address(0));
        assertFalse(pass.isApprovedForAll(alice, operator));
        assertFalse(pass.isApprovedForAll(caller, operator));
    }

    /// @dev No burn, no mint, no admin function, no fallback and no receive: a call with a
    /// selector outside the ABI reverts, with or without ETH.
    function testFuzz_noEntryPointsOutsideTheAbi(bytes4 selector, bytes memory data, uint256 value) public {
        vm.assume(!_isInAbi(selector));
        value = bound(value, 0, 100 ether);
        vm.deal(alice, value);
        vm.prank(alice);
        (bool ok,) = address(pass).call{value: value}(abi.encodePacked(selector, data));
        assertFalse(ok, "a call outside the ABI succeeded");
        assertEq(address(pass).balance, 0);
    }

    function testFuzz_plainEthTransferReverts(uint256 value) public {
        value = bound(value, 0, 100 ether);
        vm.deal(alice, value);
        vm.prank(alice);
        (bool ok,) = address(pass).call{value: value}("");
        assertFalse(ok, "the pass accepted a plain transfer");
    }

    function testFuzz_tokenURI_reportsExpiryAndSince(uint256 planSeed, uint256 wait, bool boughtAgain) public {
        uint256 planId = planSeed % 2;
        uint256 since = _now();
        _buy(pass, alice, alice, planId, pass.quote(planId));
        _advance(bound(wait, 1, 5 * YEAR)); // the pass may have expired by now
        if (boughtAgain) _buy(pass, bob, alice, 0, pass.quote(0));

        string memory json = string.concat(
            '{"name":"5chan Pass #1","description":"5chan Pass is a MintPass. ',
            'Non-transferable; counts only until expiresAt; renewable.",',
            '"attributes":[{"trait_type":"expiresAt","display_type":"date","value":',
            vm.toString(pass.expiresAt(1)),
            '},{"trait_type":"since","display_type":"date","value":',
            vm.toString(since),
            "}]}"
        );
        assertEq(pass.tokenURI(1), string.concat("data:application/json;base64,", vm.toBase64(bytes(json))));

        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 2));
        pass.tokenURI(2);
    }

    /// @dev The four ids by value: a fuzzed bytes4 practically never lands on one of them.
    function test_supportsInterface_theFourIds() public view {
        assertTrue(pass.supportsInterface(0x01ffc9a7), "ERC-165");
        assertTrue(pass.supportsInterface(0x80ac58cd), "ERC-721");
        assertTrue(pass.supportsInterface(0x5b5e139f), "ERC-721 Metadata");
        assertTrue(pass.supportsInterface(0xb45a3c0e), "ERC-5192");
        assertEq(type(IERC5192).interfaceId, bytes4(0xb45a3c0e), "the ERC-5192 interface as declared");
        assertFalse(pass.supportsInterface(0xffffffff), "the id ERC-165 reserves as invalid");
    }

    function testFuzz_supportsInterface_onlyTheFourIds(bytes4 interfaceId) public view {
        bool expected = interfaceId == 0x01ffc9a7 // ERC-165
            || interfaceId == 0x80ac58cd // ERC-721
            || interfaceId == 0x5b5e139f // ERC-721 Metadata
            || interfaceId == 0xb45a3c0e; // ERC-5192
        assertEq(pass.supportsInterface(interfaceId), expected);
    }

    // ------------------------------------------------------------------------------------------
    // Payout rotation
    // ------------------------------------------------------------------------------------------

    function testFuzz_payout_onlyThePayoutCanPropose(address caller, address candidate) public {
        vm.assume(caller != payout);
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPayout.selector, caller));
        vm.prank(caller);
        pass.proposePayout(candidate);
        assertEq(pass.pendingPayout(), address(0));
    }

    function test_payout_rejectsTheZeroAddressAndThePassItself() public {
        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidPayout.selector, address(0)));
        vm.prank(payout);
        pass.proposePayout(address(0));
        vm.expectRevert(abi.encodeWithSelector(MintPass.InvalidPayout.selector, address(pass)));
        vm.prank(payout);
        pass.proposePayout(address(pass));
        assertEq(pass.pendingPayout(), address(0));
    }

    /// @dev For every sender but the zero address; see "The zero address as sender" below.
    function testFuzz_payout_nobodyCanAcceptWhenNothingIsPending(address caller) public {
        vm.assume(caller != address(0));
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPendingPayout.selector, caller));
        vm.prank(caller);
        pass.acceptPayout();
        assertEq(pass.payout(), payout);
    }

    /// @dev A complete handover between sales. Proceeds follow the payout only once it accepted,
    /// and the token id counter, which shares a storage slot with `payout`, is not disturbed.
    function testFuzz_payout_handover(address newPayout, address stranger, uint256 salesBefore) public {
        vm.assume(newPayout != address(0) && newPayout.code.length == 0 && newPayout != alice && newPayout != payout);
        assumeNotPrecompile(newPayout);
        assumeNotForgeAddress(newPayout);
        vm.assume(stranger != newPayout);
        salesBefore = bound(salesBefore, 0, 5);
        uint256 quoted = pass.quote(0);
        for (uint256 i = 0; i < salesBefore; ++i) {
            _buy(pass, alice, address(uint160(0x1000 + i)), 0, quoted);
        }
        uint256 newPayoutBefore = newPayout.balance;

        vm.expectEmit(address(pass));
        emit MintPass.PayoutProposed(payout, newPayout);
        vm.prank(payout);
        pass.proposePayout(newPayout);
        assertEq(pass.payout(), payout, "a proposal alone changed the payout");
        assertEq(pass.pendingPayout(), newPayout);

        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPendingPayout.selector, stranger));
        vm.prank(stranger);
        pass.acceptPayout();

        // Still the old payout's money.
        _buy(pass, alice, alice, 0, quoted);
        assertEq(payout.balance, (salesBefore + 1) * quoted);
        assertEq(newPayout.balance, newPayoutBefore);

        vm.expectEmit(address(pass));
        emit MintPass.PayoutChanged(payout, newPayout);
        vm.prank(newPayout);
        pass.acceptPayout();
        assertEq(pass.payout(), newPayout);
        assertEq(pass.pendingPayout(), address(0), "pendingPayout survived the acceptance");
        assertEq(_rawLastTokenId(pass), salesBefore + 1, "the handover changed the token id counter");
        assertEq(_rawPayoutSlot(pass), uint256(uint160(newPayout)) | ((salesBefore + 1) << 160));

        // Ids continue where they were, and the money now goes to the new payout.
        assertEq(_buy(pass, alice, bob, 0, quoted), salesBefore + 2);
        assertEq(newPayout.balance, newPayoutBefore + quoted);
        assertEq(payout.balance, (salesBefore + 1) * quoted);
        assertEq(pass.payout(), newPayout, "a mint disturbed the payout");

        // The old payout has no rights left, and the acceptance cannot be replayed.
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPayout.selector, payout));
        vm.prank(payout);
        pass.proposePayout(payout);
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPendingPayout.selector, newPayout));
        vm.prank(newPayout);
        pass.acceptPayout();
    }

    function testFuzz_payout_aNewProposalReplacesThePendingOne(address first, address second) public {
        vm.assume(first != address(0) && first != address(pass));
        vm.assume(second != address(0) && second != address(pass) && second != first);
        vm.startPrank(payout);
        pass.proposePayout(first);
        pass.proposePayout(second);
        vm.stopPrank();
        assertEq(pass.pendingPayout(), second);

        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPendingPayout.selector, first));
        vm.prank(first);
        pass.acceptPayout();
        vm.prank(second);
        pass.acceptPayout();
        assertEq(pass.payout(), second);
    }

    // ------------------------------------------------------------------------------------------
    // The zero address as sender
    // ------------------------------------------------------------------------------------------
    //
    // No transaction and no contract call on Ethereum has msg.sender == address(0): nobody holds
    // its key and no code lives there. MintPass, and the OpenZeppelin ERC-721 under it, rely on
    // that in two places. These tests record what the code does for such a sender, so that the
    // reliance is written down and a change to it is noticed. They describe behaviour nobody can
    // trigger on Ethereum, not behaviour anyone wants; every other test leaves the zero sender out.

    /// @dev acceptPayout compares the sender with pendingPayout, which is zero when nothing is
    /// pending. The zero sender passes that check and becomes the payout.
    function test_zeroSender_acceptPayoutWithNothingPending_makesTheZeroAddressPayout() public {
        vm.expectEmit(address(pass));
        emit MintPass.PayoutChanged(payout, address(0));
        vm.prank(address(0));
        pass.acceptPayout();
        assertEq(pass.payout(), address(0));
    }

    /**
     * @dev OpenZeppelin's `_update` skips its authorisation check when the caller it is given is
     * the zero address, and MintPass's own check only refuses tokens that already exist. So
     * `transferFrom(address(0), to, id)` sent by the zero address creates token `id` without a
     * purchase. The token is not a pass (no expiry is stored, `balanceOf` stays 0), but its id is
     * taken: once the counter reaches it, first purchases revert.
     */
    function testFuzz_zeroSender_transferFromOfAnUnmintedId_createsTheToken(address to, uint256 ahead) public {
        vm.assume(to != address(0) && to != alice && to != bob);
        assertEq(_buy(pass, alice, alice, 0, pass.quote(0)), 1);
        uint256 tokenId = 2 + bound(ahead, 0, 3);

        vm.prank(address(0));
        pass.transferFrom(address(0), to, tokenId);
        assertEq(pass.ownerOf(tokenId), to);
        assertEq(pass.balanceOf(to), 0, "the stray token counts as a pass");
        assertEq(pass.tokenOf(to), 0);
        assertEq(_rawLastTokenId(pass), 1, "the stray token moved the counter");

        // First purchases work until the counter reaches the taken id, then revert for good.
        for (uint256 next = 2; next < tokenId; ++next) {
            assertEq(_buy(pass, alice, address(uint160(0x1000 + next)), 0, pass.quote(0)), next);
        }
        uint256 quoted = pass.quote(0);
        vm.deal(bob, quoted);
        vm.expectRevert(abi.encodeWithSelector(MintPass.Soulbound.selector));
        vm.prank(bob);
        pass.purchase{value: quoted}(bob, 0);
        // Renewals of existing passes are unaffected.
        assertEq(_buy(pass, alice, alice, 0, quoted), 1);
    }

    /// @dev For any other sender the same call is refused: the token does not exist.
    function testFuzz_zeroSender_onlyTheZeroSenderGetsThrough(address caller, address to, uint256 tokenId) public {
        vm.assume(caller != address(0) && to != address(0));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, tokenId));
        vm.prank(caller);
        pass.transferFrom(address(0), to, tokenId);
    }

    // ------------------------------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------------------------------

    function _buy(MintPass p, address payer, address to, uint256 planId, uint256 value) internal returns (uint256) {
        vm.deal(payer, payer.balance + value);
        vm.prank(payer);
        return p.purchase{value: value}(to, planId);
    }

    /// @dev Moves time forward and has the feed report again, as a live feed would.
    function _advance(uint256 secondsForward) internal {
        vm.warp(_now() + secondsForward);
        feed.setAnswer(ETH_USD);
    }

    function _duration(uint256 planId) internal pure returns (uint256) {
        return planId == 0 ? PLAN0_DURATION : PLAN1_DURATION;
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    /// @dev A value between 1 and 2^bits - 1 with `bits` itself fuzzed, so that small and huge
    /// magnitudes are equally likely (a plain uint256 is almost always above 2^250).
    function _spread(uint256 seed, uint8 bitsSeed, uint256 maxBits) internal pure returns (uint256) {
        uint256 bits = bound(bitsSeed, 1, maxBits);
        return bound(seed, 1, (1 << bits) - 1);
    }

    /// @dev Puts the shared feed at any answer up to 2^120 and any supported number of decimals.
    function _setFeed(uint256 answerSeed, uint8 answerBits, uint8 decimals) internal {
        feed.setDecimals(uint8(bound(decimals, 0, 18)));
        feed.setAnswer(int256(_spread(answerSeed, answerBits, 120)));
    }

    function _deployWithPrice(uint128 cents, uint256 answer, uint8 decimals) internal returns (MintPass) {
        feed.setDecimals(decimals);
        feed.setAnswer(int256(answer));
        return new MintPass(NAME, SYMBOL, payout, address(feed), MAX_STALENESS, _singlePlan(1 days, cents));
    }

    function _deployWithScriptedPayout() internal returns (MintPass p, ScriptedReceiver receiver) {
        receiver = new ScriptedReceiver();
        p = _deployProduction(address(receiver), address(feed));
    }

    function _expectQuoteAndPurchaseRevert(bytes memory err) internal {
        vm.expectRevert(err);
        pass.quote(0);
        vm.deal(alice, 1000 ether);
        vm.expectRevert(err);
        vm.prank(alice);
        pass.purchase{value: 1000 ether}(alice, 0);
        assertEq(pass.tokenOf(alice), 0);
    }

    function _expectPrepaidLimit(MintPass p, uint256 planId, uint256 newExpiry, uint256 limit) internal {
        uint256 quoted = p.quote(planId);
        vm.deal(alice, quoted);
        vm.expectRevert(abi.encodeWithSelector(MintPass.PrepaidLimitExceeded.selector, newExpiry, limit));
        vm.prank(alice);
        p.purchase{value: quoted}(alice, planId);
    }

    function _assertGuardStopped(ScriptedReceiver attacker) internal view {
        assertEq(attacker.reentryAttempts(), 1, "the callback did not run");
        assertEq(attacker.reentrySuccesses(), 0, "the re-entrant call succeeded");
        assertEq(
            attacker.lastReentryError(),
            abi.encodeWithSelector(ReentrancyGuardTransient.ReentrancyGuardReentrantCall.selector),
            "the re-entrant call was not stopped by the guard"
        );
    }

    /// @dev Every function of MintPass (`forge inspect MintPass methodIdentifiers`).
    function _isInAbi(bytes4 selector) internal pure returns (bool) {
        string[29] memory signatures = [
            "MAX_PREPAID()",
            "acceptPayout()",
            "approve(address,uint256)",
            "balanceOf(address)",
            "expiresAt(uint256)",
            "getApproved(uint256)",
            "isApprovedForAll(address,address)",
            "isValid(address)",
            "locked(uint256)",
            "maxStaleness()",
            "name()",
            "ownerOf(uint256)",
            "payout()",
            "pendingPayout()",
            "planCount()",
            "plans()",
            "priceFeed()",
            "proposePayout(address)",
            "purchase(address,uint256)",
            "quote(uint256)",
            "safeTransferFrom(address,address,uint256)",
            "safeTransferFrom(address,address,uint256,bytes)",
            "setApprovalForAll(address,bool)",
            "sinceOf(address)",
            "supportsInterface(bytes4)",
            "symbol()",
            "tokenOf(address)",
            "tokenURI(uint256)",
            "transferFrom(address,address,uint256)"
        ];
        for (uint256 i = 0; i < signatures.length; ++i) {
            if (bytes4(keccak256(bytes(signatures[i]))) == selector) return true;
        }
        return false;
    }
}
