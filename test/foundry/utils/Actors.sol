// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {MintPass} from "../../../contracts/MintPass.sol";

/// @dev A payer or payout whose reaction to incoming ETH is scripted by the test: accept it,
/// reject it, or call back into the pass before returning.
contract ScriptedReceiver {
    enum Mode {
        Accept,
        Reject,
        ReenterPurchase,
        ReenterProposePayout,
        ReenterAcceptPayout
    }

    error Rejected();

    MintPass public pass;
    Mode public mode;
    /// @dev What a failed call back into the pass does: true reverts `receive` with the same
    /// error, false swallows it and keeps the ETH.
    bool public bubble;
    /// @dev `to` of a re-entrant purchase, or the address a re-entrant proposePayout proposes.
    address public target;
    uint256 public planId;

    uint256 public receives;
    uint256 public reentryAttempts;
    uint256 public reentrySuccesses;
    bytes public lastReentryError;

    function script(MintPass pass_, Mode mode_, bool bubble_, address target_, uint256 planId_) external {
        pass = pass_;
        mode = mode_;
        bubble = bubble_;
        target = target_;
        planId = planId_;
    }

    receive() external payable {
        ++receives;
        if (mode == Mode.Accept) return;
        if (mode == Mode.Reject) revert Rejected();

        ++reentryAttempts;
        bool ok;
        bytes memory result;
        if (mode == Mode.ReenterPurchase) {
            // Pays with the ETH it was just sent, so the only thing in the way is the guard.
            (ok, result) = address(pass).call{value: msg.value}(abi.encodeCall(MintPass.purchase, (target, planId)));
        } else if (mode == Mode.ReenterProposePayout) {
            (ok, result) = address(pass).call(abi.encodeCall(MintPass.proposePayout, (target)));
        } else {
            (ok, result) = address(pass).call(abi.encodeCall(MintPass.acceptPayout, ()));
        }
        if (ok) {
            ++reentrySuccesses;
            return;
        }
        lastReentryError = result;
        if (bubble) {
            assembly ("memory-safe") {
                revert(add(result, 0x20), mload(result))
            }
        }
    }
}

/// @dev A payer or payout that records what the pass reports while a purchase is still in its
/// payout or refund call, to check that every state change happens before any ETH leaves.
contract CallbackProbe {
    MintPass public pass;
    address public holder;

    bool public called;
    uint256 public tokenId;
    address public owner;
    uint256 public expiresAt;
    uint256 public since;
    uint256 public balance;
    uint256 public passEth;

    function watch(MintPass pass_, address holder_) external {
        pass = pass_;
        holder = holder_;
    }

    receive() external payable {
        if (address(pass) == address(0)) return;
        called = true;
        tokenId = pass.tokenOf(holder);
        since = pass.sinceOf(holder);
        balance = pass.balanceOf(holder);
        if (tokenId != 0) {
            owner = pass.ownerOf(tokenId);
            expiresAt = pass.expiresAt(tokenId);
        }
        passEth = address(pass).balance;
    }
}

/// @dev Answers `decimals()` with a value that does not fit the interface's uint8.
contract WideDecimalsFeed {
    function decimals() external pure returns (uint256) {
        return 256;
    }
}
