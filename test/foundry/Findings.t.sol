// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {MintPass} from "../../contracts/MintPass.sol";
import {MockAggregator} from "../../contracts/test/MockAggregator.sol";
import {MintPassFixture} from "./utils/MintPassFixture.sol";

/// @dev Can accept the payout role and nothing else: no receive, no way to reach proposePayout.
contract DeadEndPayout {
    function accept(MintPass pass) external {
        pass.acceptPayout();
    }
}

/// @dev Forces ETH into `target`, which cannot refuse it.
contract ForceEth {
    constructor(address payable target) payable {
        selfdestruct(target);
    }
}

/// @dev Answers `decimals()` and nothing else, as an ERC-20 passed as the feed by mistake would.
contract OnlyDecimals {
    uint8 public constant decimals = 18;
}

/// @dev Buys plan 0 for many holders in one transaction.
contract BulkBuyer {
    function buy(MintPass pass, address[] calldata holders) external payable {
        uint256 quoted = pass.quote(0);
        for (uint256 i = 0; i < holders.length; ++i) {
            pass.purchase{value: quoted}(holders[i], 0);
        }
    }
}

/**
 * @dev One test per finding of the pre-deployment review, named after the finding's id. These are
 * characterisation tests: each passes because it pins what the contract does today, which becomes
 * permanent at deployment. The comment on each says what deploying it as it is accepts.
 *
 * Findings about the deploy script, the metadata and the ABI are in test/findings.test.ts, those
 * that need the real Chainlink proxy in test/fork.mainnet.test.ts. token-5 (the zero address as
 * sender) is reproduced by the `zeroSender` tests in MintPass.fuzz.t.sol.
 */
contract MintPassFindingsTest is MintPassFixture {
    MockAggregator internal feed;
    MintPass internal pass;
    address internal payout = makeAddr("payout");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    function setUp() public {
        vm.warp(START);
        feed = new MockAggregator(FEED_DECIMALS, ETH_USD);
        pass = _deployProduction(payout, address(feed));
    }

    // ------------------------------------------------------------------------------------------
    // Payout and ETH flow
    // ------------------------------------------------------------------------------------------

    /// @dev Deploying accepts: the handover proves only that the nominee can call acceptPayout. If it can
    /// neither receive ETH nor propose a successor, sales and renewals end and nobody can undo it.
    function test_money_1_aPayoutThatCannotBePaidOrPropose_endsSalesForever() public {
        _buy(alice, 0);
        DeadEndPayout deadEnd = new DeadEndPayout();
        _handOver(address(deadEnd));

        _expectPayoutFailed(bob);
        _expectPayoutFailed(alice); // a renewal

        // Neither the old payout nor the nominee's own deployer can take the role back.
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPayout.selector, payout));
        vm.prank(payout);
        pass.proposePayout(payout);
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPendingPayout.selector, payout));
        vm.prank(payout);
        pass.acceptPayout();
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPendingPayout.selector, address(deadEnd)));
        deadEnd.accept(pass);

        assertEq(pass.balanceOf(alice), 1, "the existing pass keeps working");
        // The constructor's half of the gap (a payout that can never be paid deploys) is
        // test_payoutWithoutAReceiveFunction_blocksPurchases in MintPass.fuzz.t.sol.
    }

    /// @dev Deploying accepts: there is no sweep, so ETH forced in (selfdestruct here) is locked for good.
    /// It changes no price, payment or refund.
    function test_money_3_forcedEth_neverLeaves() public {
        new ForceEth{value: 1 ether}(payable(address(pass)));
        assertEq(address(pass).balance, 1 ether);

        uint256 quote0 = pass.quote(0);
        uint256 quote1 = pass.quote(1);
        vm.deal(alice, quote0);
        vm.prank(alice);
        pass.purchase{value: quote0}(alice, 0);
        vm.deal(bob, 10 ether);
        vm.startPrank(bob);
        pass.purchase{value: 3 ether}(bob, 1); // overpaid
        pass.purchase{value: quote0 + 1}(alice, 0); // a renewal, overpaid by a wei
        vm.stopPrank();
        assertEq(payout.balance, quote0 + quote1 + quote0, "the payout gets the quotes only");
        assertEq(bob.balance, 10 ether - quote1 - quote0, "refunds stay exact");

        address next = makeAddr("next payout");
        _handOver(next);
        _buy(alice, 0);
        assertEq(next.balance, quote0, "a new payout gets its quote only");
        assertEq(address(pass).balance, 1 ether, "the forced ETH is still there");
    }

    /// @dev Deploying accepts: a proposal never expires. It is the only way to survive the payout losing its
    /// keys, and also the nominee's right to take the role at any time without further consent.
    function test_deploy_7_aStandingProposalCanBeAcceptedYearsLater() public {
        address nominee = makeAddr("recovery safe");

        // Nothing pending: with the payout silent, nobody else can move the role.
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPayout.selector, nominee));
        vm.prank(nominee);
        pass.proposePayout(nominee);
        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPendingPayout.selector, nominee));
        vm.prank(nominee);
        pass.acceptPayout();

        vm.prank(payout);
        pass.proposePayout(nominee);
        _advance(5 * YEAR);
        vm.prank(nominee);
        pass.acceptPayout();
        assertEq(pass.payout(), nominee);

        vm.expectRevert(abi.encodeWithSelector(MintPass.NotPayout.selector, payout));
        vm.prank(payout);
        pass.proposePayout(payout);
    }

    /// @dev Deploying accepts: the constructor is not what validates a deployment, scripts/deploy.ts is.
    /// Everything below deploys, and none of it can be changed afterwards.
    function test_deploy_9_whatTheConstructorDoesNotCheck() public {
        MintPass.Plan[] memory twins = new MintPass.Plan[](2);
        twins[0] = MintPass.Plan({duration: PLAN0_DURATION, priceUsdCents: PLAN0_CENTS});
        twins[1] = twins[0];

        // A "feed" with only decimals(), no name, no symbol, the same plan twice.
        vm.recordLogs();
        MintPass broken = new MintPass("", "", payout, address(new OnlyDecimals()), MAX_STALENESS, twins);
        assertEq(vm.getRecordedLogs().length, 0, "the initial payout is not announced by an event");
        assertEq(broken.name(), "");
        assertEq(broken.symbol(), "");
        assertEq(broken.planCount(), 2);
        vm.expectRevert(bytes(""));
        broken.quote(0);
        vm.deal(alice, 1 ether);
        vm.expectRevert(bytes(""));
        vm.prank(alice);
        broken.purchase{value: 1 ether}(alice, 0);

        // A staleness bound that bounds nothing: a 50-year-old answer still sells.
        MintPass unbounded =
            new MintPass(NAME, SYMBOL, payout, address(feed), type(uint256).max, _productionPlans());
        uint256 quoted = unbounded.quote(0);
        vm.warp(_now() + 50 * YEAR);
        assertEq(unbounded.quote(0), quoted);
    }

    // ------------------------------------------------------------------------------------------
    // Price feed
    // ------------------------------------------------------------------------------------------

    /// @dev Deploying accepts: the feed address is immutable. If Chainlink stops updating it, sales and
    /// renewals end maxStaleness later and never come back. The other way to get there, read
    /// access control on the proxy, is tested against the real one in test/fork.mainnet.test.ts.
    function test_oracle_1_whenTheFeedStops_salesAndRenewalsNeverComeBack() public {
        _buy(alice, 0);
        uint256 updatedAt = _now();
        vm.warp(updatedAt + MAX_STALENESS);
        pass.quote(0);

        uint256[3] memory later = [MAX_STALENESS + 1, 366 days, 20 * YEAR];
        bytes memory stale = abi.encodeWithSelector(MintPass.StalePrice.selector, updatedAt);
        vm.deal(alice, 1 ether);
        for (uint256 i = 0; i < later.length; ++i) {
            vm.warp(updatedAt + later[i]);
            vm.expectRevert(stale);
            pass.quote(0);
            vm.expectRevert(stale);
            vm.prank(alice);
            pass.purchase{value: 1 ether}(alice, 0);
        }
        assertEq(pass.balanceOf(alice), 0, "the pass ran out and could not be renewed");
    }

    /// @dev Deploying accepts: 7200 s assumes the 1 h heartbeat Chainlink uses today and does not promise.
    /// With one update a day in a quiet market, sales are open for two hours of every 24.
    function test_oracle_2_aDailyHeartbeat_leavesSalesOpenTwoHoursADay() public {
        uint256 open;
        uint256 closed;
        for (uint256 day = 0; day < 3; ++day) {
            uint256 updatedAt = START + day * 1 days;
            vm.warp(updatedAt);
            feed.setAnswer(ETH_USD);
            for (uint256 hour = 0; hour < 24; ++hour) {
                vm.warp(updatedAt + hour * 1 hours + 30 minutes);
                try pass.quote(0) {
                    ++open;
                    assertLt(hour, 2);
                } catch (bytes memory err) {
                    ++closed;
                    assertEq(err, abi.encodeWithSelector(MintPass.StalePrice.selector, updatedAt));
                }
            }
        }
        assertEq(open, 6);
        assertEq(closed, 66);
    }

    /// @dev Deploying accepts: only an answer <= 0 is rejected. An absurdly high one sells passes for wei,
    /// and MAX_PREPAID limits that to ten years per address, not to any number of addresses. The
    /// live aggregator's own maximum is 2^176 - 1.
    function test_oracle_3_aTooHighAnswer_sellsTenYearsForWeiToAnyNumberOfAddresses() public {
        // The harmless direction: a near-zero answer makes passes unaffordable, not free.
        feed.setAnswer(1);
        assertEq(pass.quote(0), 3e27);

        // A hundred times too high: ten years (3 x plan 1 + plan 0) for $2.10 instead of $210.
        feed.setAnswer(ETH_USD);
        assertEq(3 * pass.quote(1) + pass.quote(0), 0.084 ether);
        feed.setAnswer(ETH_USD * 100);
        assertEq(3 * pass.quote(1) + pass.quote(0), 0.00084 ether);

        feed.setAnswer(2 ** 176 - 1);
        assertEq(pass.quote(0), 1);
        assertEq(pass.quote(1), 1);
        uint256 limit = _now() + MAX_PREPAID;
        for (uint160 i = 0; i < 200; ++i) {
            address holder = address(0x100000 + i);
            for (uint256 n = 0; n < 3; ++n) {
                _buy(holder, 1);
            }
            _buy(holder, 0);
            assertEq(pass.expiresAt(pass.tokenOf(holder)), limit);
        }
        assertEq(payout.balance, 800, "2,000 years of passes for 800 wei");
        vm.deal(bob, 1);
        vm.expectRevert(abi.encodeWithSelector(MintPass.PrepaidLimitExceeded.selector, limit + YEAR, limit));
        vm.prank(bob);
        pass.purchase{value: 1}(address(0x100000), 0);

        // Correcting the feed takes nothing back.
        feed.setAnswer(ETH_USD);
        vm.warp(limit - 1);
        assertEq(pass.balanceOf(address(0x100000)), 1);
        assertEq(pass.balanceOf(address(0x100000 + 199)), 1);
    }

    /// @dev Deploying accepts, for the purchase pages: a feed update between the quote and inclusion can use
    /// up a 1% buffer. The purchase reverts; a larger buffer costs nothing, the excess comes back.
    function test_oracle_5_aFeedUpdateBeforeInclusion_canUseUpAOnePercentBuffer() public {
        feed.setAnswer(3000e8);
        uint256 quoted = pass.quote(1);
        assertEq(quoted, 0.02 ether);
        uint256 buffered = quoted + quoted / 100;
        vm.deal(alice, 1 ether);

        feed.setAnswer(2985e8); // -0.5%, one deviation step
        uint256 required = pass.quote(1);
        assertEq(required, 20100502512562815);
        vm.expectRevert(abi.encodeWithSelector(MintPass.InsufficientPayment.selector, required, quoted));
        vm.prank(alice);
        pass.purchase{value: quoted}(alice, 1);
        vm.prank(alice);
        pass.purchase{value: buffered}(alice, 1);
        assertEq(alice.balance, 1 ether - required, "the unused buffer is refunded");

        feed.setAnswer(2960e8); // -1.33%
        required = pass.quote(1);
        vm.expectRevert(abi.encodeWithSelector(MintPass.InsufficientPayment.selector, required, buffered));
        vm.prank(alice);
        pass.purchase{value: buffered}(alice, 1);
        uint256 before = alice.balance;
        vm.prank(alice);
        pass.purchase{value: quoted + quoted * 5 / 100}(alice, 1);
        assertEq(alice.balance, before - required, "5% was enough and cost no more");
    }

    // ------------------------------------------------------------------------------------------
    // What the passes mean to the apps
    // ------------------------------------------------------------------------------------------

    /// @dev Deploying accepts: votes cost the pass price each and nothing limits how many one payer funds.
    /// This is the contract's half; that one valid pass is one vote is the voting rule's.
    function test_integration_4_onePayerFundsAnyNumberOfHoldersInOneCall() public {
        address[] memory holders = new address[](200);
        for (uint160 i = 0; i < holders.length; ++i) {
            holders[i] = address(0x200000 + i);
        }
        uint256 total = holders.length * pass.quote(0);
        assertEq(total, 2.4 ether, "$6,000 at $2,500");
        BulkBuyer buyer = new BulkBuyer();
        vm.deal(bob, total);
        vm.prank(bob);
        buyer.buy{value: total}(pass, holders);

        for (uint256 i = 0; i < holders.length; ++i) {
            assertEq(pass.balanceOf(holders[i]), 1);
            assertEq(holders[i].balance, 0, "a holder needs no ETH");
        }
        assertEq(payout.balance, total);
    }

    /// @dev Deploying accepts: a pass on a lost key is lost. Neither the payer, the payout nor the holder can
    /// move it, and the contract keeps nothing to refund from.
    function test_integration_5_aPassOnALostKey_cannotBeMovedOrRefunded() public {
        address lost = makeAddr("lost key");
        uint256 quoted = pass.quote(1);
        vm.deal(bob, quoted);
        vm.prank(bob);
        uint256 tokenId = pass.purchase{value: quoted}(lost, 1);
        assertEq(payout.balance, quoted);
        assertEq(address(pass).balance, 0);

        address[3] memory callers = [bob, payout, lost];
        for (uint256 i = 0; i < callers.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(MintPass.Soulbound.selector));
            vm.prank(callers[i]);
            pass.transferFrom(lost, bob, tokenId);
        }
        vm.warp(START + 3 * YEAR - 1);
        assertEq(pass.balanceOf(lost), 1);
        assertEq(pass.balanceOf(bob), 0);
    }

    /// @dev Deploying accepts: USD prices never change, so a new price is a new contract while this one keeps
    /// selling at the old price. The payout can end that by handing over to a contract that rejects
    /// ETH, which is permanent and stops renewals too (the mechanism of money-1, used on purpose).
    function test_integration_6_pricesAreFixed_andOnlyThePayoutCanEndSales() public {
        bytes32 plansBefore = keccak256(abi.encode(pass.plans()));
        assertEq(pass.quote(0), 0.012 ether);
        feed.setAnswer(10_000e8);
        assertEq(pass.quote(0), 0.003 ether);

        // Prepaying at today's price: $180 buys nine years, one more plan 0 reaches the ten.
        uint256 start = _now();
        for (uint256 i = 0; i < 3; ++i) {
            _buy(alice, 1);
        }
        assertEq(pass.expiresAt(1), start + 9 * YEAR);
        uint256 quoted = pass.quote(1);
        vm.deal(alice, quoted);
        vm.expectRevert(
            abi.encodeWithSelector(MintPass.PrepaidLimitExceeded.selector, start + 12 * YEAR, start + MAX_PREPAID)
        );
        vm.prank(alice);
        pass.purchase{value: quoted}(alice, 1);
        _buy(alice, 0);
        assertEq(pass.expiresAt(1), start + MAX_PREPAID);

        // Years later the old contract still sells at the old price.
        _advance(5 * YEAR);
        _buy(bob, 0);
        assertEq(keccak256(abi.encode(pass.plans())), plansBefore);

        _handOver(address(new DeadEndPayout()));
        _expectPayoutFailed(makeAddr("new buyer"));
        _expectPayoutFailed(bob);
        assertEq(pass.balanceOf(bob), 1);
        vm.warp(START + 6 * YEAR);
        assertEq(pass.balanceOf(bob), 0, "existing passes run out on schedule");
        assertEq(pass.balanceOf(alice), 1);
    }

    /// @dev Deploying accepts: sinceOf is the first purchase and not the time paid for, so it cannot serve as
    /// a vote weight on its own.
    function test_integration_7_sinceOf_doesNotTellALapsedHolderFromALoyalOne() public {
        address lapsed = makeAddr("lapsed");
        address loyal = makeAddr("loyal");
        address never = makeAddr("never");
        vm.deal(bob, 1 ether);
        uint256 quoted = pass.quote(0);
        vm.prank(bob); // anyone can start any address's clock, and the address cannot reset it
        pass.purchase{value: quoted}(lapsed, 0);
        _buy(loyal, 0);

        for (uint256 year = 1; year < 5; ++year) {
            vm.warp(START + year * YEAR - 1 days);
            feed.setAnswer(ETH_USD);
            _buy(loyal, 0);
        }
        assertEq(pass.balanceOf(lapsed), 0);
        assertEq(pass.sinceOf(lapsed), START, "since stays set while the pass is expired");

        vm.warp(START + 5 * YEAR - 1 days);
        feed.setAnswer(ETH_USD);
        _buy(lapsed, 0);
        assertEq(pass.sinceOf(lapsed), pass.sinceOf(loyal));
        assertEq(pass.balanceOf(lapsed), 1);
        assertEq(pass.balanceOf(loyal), 1);
        // Two years were paid for; expiresAt - since says almost six.
        assertEq(pass.expiresAt(pass.tokenOf(lapsed)) - pass.sinceOf(lapsed), 6 * YEAR - 1 days);
        assertEq(pass.sinceOf(never), 0, "now - sinceOf is largest for an address that never bought");
    }

    // ------------------------------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------------------------------

    /// @dev `holder` buys or renews its own pass at the exact quote.
    function _buy(address holder, uint256 planId) internal {
        uint256 quoted = pass.quote(planId);
        vm.deal(holder, quoted);
        vm.prank(holder);
        pass.purchase{value: quoted}(holder, planId);
    }

    /// @dev Hands the payout role from the current payout to `next`.
    function _handOver(address next) internal {
        address current = pass.payout();
        vm.prank(current);
        pass.proposePayout(next);
        vm.prank(next);
        pass.acceptPayout();
        assertEq(pass.payout(), next);
        assertEq(pass.pendingPayout(), address(0));
    }

    function _expectPayoutFailed(address holder) internal {
        uint256 quoted = pass.quote(0);
        vm.deal(holder, quoted);
        vm.expectRevert(abi.encodeWithSelector(MintPass.PayoutFailed.selector));
        vm.prank(holder);
        pass.purchase{value: quoted}(holder, 0);
    }

    /// @dev Moves time forward and has the feed report again, as a live feed would.
    function _advance(uint256 secondsForward) internal {
        vm.warp(_now() + secondsForward);
        feed.setAnswer(ETH_USD);
    }
}
