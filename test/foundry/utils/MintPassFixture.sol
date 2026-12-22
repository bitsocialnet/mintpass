// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {MintPass} from "../../../contracts/MintPass.sol";
import {MockAggregator} from "../../../contracts/test/MockAggregator.sol";

/// @dev Shared constants and helpers for the Foundry suite.
abstract contract MintPassFixture is Test {
    uint256 internal constant YEAR = 365 days;
    uint256 internal constant MAX_PREPAID = 10 * YEAR;

    // The mainnet deployment parameters. deploy/config.ts is the source of truth; these are a
    // copy, because Solidity cannot read it. Update both together.
    string internal constant NAME = "5chan Pass";
    string internal constant SYMBOL = "5PASS";
    uint256 internal constant MAX_STALENESS = 2 hours;
    uint64 internal constant PLAN0_DURATION = uint64(YEAR);
    uint128 internal constant PLAN0_CENTS = 3000;
    uint64 internal constant PLAN1_DURATION = uint64(3 * YEAR);
    uint128 internal constant PLAN1_CENTS = 6000;

    uint8 internal constant FEED_DECIMALS = 8;
    int256 internal constant ETH_USD = 2500e8;
    /// @dev 2027-01-01T00:00:00Z. Forge starts at timestamp 1, which no deployment will ever see.
    uint256 internal constant START = 1_798_761_600;

    // MintPass storage layout (`forge inspect MintPass storageLayout`). The tests that read raw
    // storage also compare it with the public views, so a wrong slot here fails loudly.
    uint256 internal constant SLOT_OWNERS = 2;
    uint256 internal constant SLOT_BALANCES = 3;
    uint256 internal constant SLOT_TOKEN_APPROVALS = 4;
    uint256 internal constant SLOT_OPERATOR_APPROVALS = 5;
    /// @dev `payout` in the low 160 bits, `_lastTokenId` in the next 64.
    uint256 internal constant SLOT_PAYOUT_AND_LAST_TOKEN_ID = 6;
    uint256 internal constant SLOT_PENDING_PAYOUT = 7;
    uint256 internal constant SLOT_PLANS = 8;
    uint256 internal constant SLOT_HOLDERS = 9;

    function _productionPlans() internal pure returns (MintPass.Plan[] memory plans) {
        plans = new MintPass.Plan[](2);
        plans[0] = MintPass.Plan({duration: PLAN0_DURATION, priceUsdCents: PLAN0_CENTS});
        plans[1] = MintPass.Plan({duration: PLAN1_DURATION, priceUsdCents: PLAN1_CENTS});
    }

    function _singlePlan(uint64 duration, uint128 cents) internal pure returns (MintPass.Plan[] memory plans) {
        plans = new MintPass.Plan[](1);
        plans[0] = MintPass.Plan({duration: duration, priceUsdCents: cents});
    }

    function _deployProduction(address payout_, address feed_) internal returns (MintPass) {
        return new MintPass(NAME, SYMBOL, payout_, feed_, MAX_STALENESS, _productionPlans());
    }

    /// @dev The block time. The tests read it through the cheatcode and never as
    /// `block.timestamp`, which the compiler may reuse from before a `vm.warp`.
    function _now() internal view returns (uint256) {
        return vm.getBlockTimestamp();
    }

    /**
     * @dev Independent reference for the price: ceil(cents * 10^(18 + decimals) / (answer * 100))
     * in plain checked uint256 arithmetic, with no shared code with the contract's `Math.mulDiv`.
     * It is exact, not an approximation: cents < 2^128 and 10^36 < 2^120, so the numerator is
     * below 2^248. Callers keep `answer <= type(uint256).max / 100`.
     */
    function _referenceWei(uint256 cents, uint256 answer, uint256 decimals) internal pure returns (uint256) {
        uint256 numerator = cents * 10 ** (18 + decimals);
        uint256 denominator = answer * 100;
        uint256 quotient = numerator / denominator;
        return numerator % denominator == 0 ? quotient : quotient + 1;
    }

    /// @dev The reference price of plan `planId` from what the feed reports right now.
    function _referenceQuote(MintPass pass, MockAggregator feed, uint256 planId) internal view returns (uint256) {
        (, int256 answer,,,) = feed.latestRoundData();
        return _referenceWei(pass.plans()[planId].priceUsdCents, uint256(answer), feed.decimals());
    }

    // ------------------------------------------------------------------------------------------
    // Raw storage
    // ------------------------------------------------------------------------------------------

    function _rawPayoutSlot(MintPass pass) internal view returns (uint256) {
        return uint256(vm.load(address(pass), bytes32(SLOT_PAYOUT_AND_LAST_TOKEN_ID)));
    }

    /// @dev `_lastTokenId`, which has no getter.
    function _rawLastTokenId(MintPass pass) internal view returns (uint256) {
        return _rawPayoutSlot(pass) >> 160;
    }

    function _rawPayout(MintPass pass) internal view returns (address) {
        return address(uint160(_rawPayoutSlot(pass)));
    }

    /// @dev The packed `Holder` struct of `account`: tokenId, expiresAt, since (64 bits each).
    function _rawHolder(MintPass pass, address account) internal view returns (uint256) {
        return uint256(vm.load(address(pass), keccak256(abi.encode(account, SLOT_HOLDERS))));
    }

    function _rawOwner(MintPass pass, uint256 tokenId) internal view returns (address) {
        return address(uint160(uint256(vm.load(address(pass), keccak256(abi.encode(tokenId, SLOT_OWNERS))))));
    }

    /// @dev OpenZeppelin's own balance counter, which MintPass hides behind its expiry-aware
    /// `balanceOf`. It is 1 for every address that ever held a pass.
    function _rawErc721Balance(MintPass pass, address account) internal view returns (uint256) {
        return uint256(vm.load(address(pass), keccak256(abi.encode(account, SLOT_BALANCES))));
    }

    function _rawTokenApproval(MintPass pass, uint256 tokenId) internal view returns (uint256) {
        return uint256(vm.load(address(pass), keccak256(abi.encode(tokenId, SLOT_TOKEN_APPROVALS))));
    }

    function _rawOperatorApproval(MintPass pass, address owner, address operator) internal view returns (uint256) {
        bytes32 inner = keccak256(abi.encode(owner, SLOT_OPERATOR_APPROVALS));
        return uint256(vm.load(address(pass), keccak256(abi.encode(operator, inner))));
    }
}
