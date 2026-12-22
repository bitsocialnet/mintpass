// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {MintPass} from "../../contracts/MintPass.sol";
import {MintPassFixture} from "./utils/MintPassFixture.sol";

/// @dev A feed whose round fields are independent of each other. MockAggregator returns
/// `updatedAt` for `startedAt` and `roundId` for `answeredInRound`, so no test that uses it can
/// tell which of those fields the contract reads. The real Chainlink proxy does not tie them.
contract IndependentFieldsFeed {
    uint8 public constant decimals = 8;
    int256 public answer;
    uint80 public roundId;
    uint256 public startedAt;
    uint256 public updatedAt;
    uint80 public answeredInRound;

    function set(int256 answer_, uint80 roundId_, uint256 startedAt_, uint256 updatedAt_, uint80 answeredInRound_)
        external
    {
        (answer, roundId, startedAt, updatedAt, answeredInRound) =
        (answer_, roundId_, startedAt_, updatedAt_, answeredInRound_);
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (roundId, answer, startedAt, updatedAt, answeredInRound);
    }
}

/// @dev Added after the fresh review of this suite: two seeded faults survived every other test.
/// One measured staleness from `startedAt` instead of `updatedAt`; the other added a check that
/// `answeredInRound` equals `roundId`. This test fails on both.
contract MintPassFeedFieldsTest is MintPassFixture {
    function testFuzz_feed_onlyAnswerAndUpdatedAtAreRead(
        uint80 roundId,
        uint256 startedAt,
        uint80 answeredInRound,
        uint256 age
    ) public {
        vm.warp(START);
        IndependentFieldsFeed feed = new IndependentFieldsFeed();
        MintPass pass = _deployProduction(makeAddr("payout"), address(feed));
        address buyer = makeAddr("buyer");
        vm.deal(buyer, 1 ether);

        // A fresh updatedAt is accepted whatever the other three fields say.
        feed.set(ETH_USD, roundId, startedAt, START - bound(age, 0, MAX_STALENESS), answeredInRound);
        assertEq(pass.quote(0), 0.012 ether, "a fresh updatedAt was refused because of another round field");
        vm.prank(buyer);
        pass.purchase{value: 0.012 ether}(buyer, 0);
        assertEq(pass.balanceOf(buyer), 1);

        // A stale updatedAt is refused although startedAt is fresh, and the error names updatedAt.
        uint256 stale = START - MAX_STALENESS - 1;
        feed.set(ETH_USD, roundId, START, stale, answeredInRound);
        bytes memory err = abi.encodeWithSelector(MintPass.StalePrice.selector, stale);
        vm.expectRevert(err);
        pass.quote(0);
        vm.expectRevert(err);
        vm.prank(buyer);
        pass.purchase{value: 0.012 ether}(buyer, 0);
    }
}
