// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/SchellingPoint.sol";

contract SchellingPointTest is Test {
    SchellingPoint public game;
    
    address owner = address(this);
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address charlie = makeAddr("charlie");
    address dave = makeAddr("dave");
    
    uint256 constant ENTRY_FEE = 0.01 ether;
    uint256 constant COMMIT_DURATION = 1 hours;
    uint256 constant REVEAL_DURATION = 1 hours;
    
    function setUp() public {
        game = new SchellingPoint();
        
        // Fund players
        vm.deal(alice, 1 ether);
        vm.deal(bob, 1 ether);
        vm.deal(charlie, 1 ether);
        vm.deal(dave, 1 ether);
    }
    
    function testCreateRound() public {
        uint256 roundId = game.createRound(
            "Pick a number 1-10",
            ENTRY_FEE,
            COMMIT_DURATION,
            REVEAL_DURATION
        );
        
        assertEq(roundId, 1);
        
        (
            string memory theme,
            uint256 entryFee,
            uint256 commitDeadline,
            uint256 revealDeadline,
            uint256 totalPot,
            uint256 playerCount,
            bool settled
        ) = game.getRound(roundId);
        
        assertEq(theme, "Pick a number 1-10");
        assertEq(entryFee, ENTRY_FEE);
        assertEq(commitDeadline, block.timestamp + COMMIT_DURATION);
        assertEq(revealDeadline, block.timestamp + COMMIT_DURATION + REVEAL_DURATION);
        assertEq(totalPot, 0);
        assertEq(playerCount, 0);
        assertFalse(settled);
    }
    
    function testCommit() public {
        uint256 roundId = game.createRound("Pick a color", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("blue", salt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
        
        assertTrue(game.hasCommitted(roundId, alice));
        assertFalse(game.hasRevealed(roundId, alice));
        
        (, , , , uint256 totalPot, uint256 playerCount, ) = game.getRound(roundId);
        assertEq(totalPot, ENTRY_FEE);
        assertEq(playerCount, 1);
    }
    
    function testReveal() public {
        uint256 roundId = game.createRound("Pick a color", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("blue", salt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
        
        // Move to reveal phase
        vm.warp(block.timestamp + COMMIT_DURATION + 1);
        
        vm.prank(alice);
        game.reveal(roundId, "blue", salt);
        
        assertTrue(game.hasRevealed(roundId, alice));
    }
    
    function testFullGameWithClearWinner() public {
        uint256 roundId = game.createRound("Pick a number 1-10", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        // Alice, Bob, Charlie pick "7" (Schelling point!)
        // Dave picks "5"
        
        bytes32 aliceSalt = keccak256("alice");
        bytes32 bobSalt = keccak256("bob");
        bytes32 charlieSalt = keccak256("charlie");
        bytes32 daveSalt = keccak256("dave");
        
        // Commit phase - compute hashes first, then commit
        bytes32 aliceHash = game.getCommitHash("7", aliceSalt);
        bytes32 bobHash = game.getCommitHash("7", bobSalt);
        bytes32 charlieHash = game.getCommitHash("7", charlieSalt);
        bytes32 daveHash = game.getCommitHash("5", daveSalt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, aliceHash);
        
        vm.prank(bob);
        game.commit{value: ENTRY_FEE}(roundId, bobHash);
        
        vm.prank(charlie);
        game.commit{value: ENTRY_FEE}(roundId, charlieHash);
        
        vm.prank(dave);
        game.commit{value: ENTRY_FEE}(roundId, daveHash);
        
        // Move to reveal phase
        vm.warp(block.timestamp + COMMIT_DURATION + 1);
        
        // Reveal
        vm.prank(alice);
        game.reveal(roundId, "7", aliceSalt);
        
        vm.prank(bob);
        game.reveal(roundId, "7", bobSalt);
        
        vm.prank(charlie);
        game.reveal(roundId, "7", charlieSalt);
        
        vm.prank(dave);
        game.reveal(roundId, "5", daveSalt);
        
        // Move past reveal phase
        vm.warp(block.timestamp + REVEAL_DURATION + 1);
        
        // Settle
        game.settle(roundId, "7");
        
        // Check results
        (, , , , uint256 totalPot, , bool settled) = game.getRound(roundId);
        assertTrue(settled);
        assertEq(totalPot, 4 * ENTRY_FEE);
        
        // Winners claim
        uint256 aliceBalanceBefore = alice.balance;
        vm.prank(alice);
        game.claim(roundId);
        
        // Prize = (totalPot - 2.5% fee) / 3 winners
        // = (0.04 - 0.001) / 3 = 0.039 / 3 = 0.013 ETH each
        uint256 expectedPrize = (totalPot * 9750 / 10000) / 3;
        assertEq(alice.balance - aliceBalanceBefore, expectedPrize);
        
        // Dave (loser) tries to claim - should fail
        vm.prank(dave);
        vm.expectRevert(SchellingPoint.NotWinner.selector);
        game.claim(roundId);
    }
    
    function testInvalidReveal() public {
        uint256 roundId = game.createRound("Pick a color", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("blue", salt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
        
        // Move to reveal phase
        vm.warp(block.timestamp + COMMIT_DURATION + 1);
        
        // Try to reveal with wrong answer
        vm.prank(alice);
        vm.expectRevert(SchellingPoint.InvalidReveal.selector);
        game.reveal(roundId, "red", salt);
        
        // Try to reveal with wrong salt
        vm.prank(alice);
        vm.expectRevert(SchellingPoint.InvalidReveal.selector);
        game.reveal(roundId, "blue", keccak256("wrong_salt"));
    }
    
    function testCannotCommitAfterDeadline() public {
        uint256 roundId = game.createRound("Pick a color", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        // Move past commit phase
        vm.warp(block.timestamp + COMMIT_DURATION + 1);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("blue", salt);
        
        vm.prank(alice);
        vm.expectRevert(SchellingPoint.NotCommitPhase.selector);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
    }
    
    function testCannotRevealBeforeCommitEnds() public {
        uint256 roundId = game.createRound("Pick a color", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("blue", salt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
        
        // Still in commit phase
        vm.prank(alice);
        vm.expectRevert(SchellingPoint.NotRevealPhase.selector);
        game.reveal(roundId, "blue", salt);
    }
    
    function testDoubleCommitReverts() public {
        uint256 roundId = game.createRound("Pick a color", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("blue", salt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
        
        // Try to commit again
        vm.prank(alice);
        vm.expectRevert(SchellingPoint.AlreadyCommitted.selector);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
    }
    
    function testDoubleClaimReverts() public {
        uint256 roundId = game.createRound("Pick a number", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("7", salt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
        
        vm.warp(block.timestamp + COMMIT_DURATION + 1);
        
        vm.prank(alice);
        game.reveal(roundId, "7", salt);
        
        vm.warp(block.timestamp + REVEAL_DURATION + 1);
        
        game.settle(roundId, "7");
        
        vm.prank(alice);
        game.claim(roundId);
        
        // Try to claim again
        vm.prank(alice);
        vm.expectRevert(SchellingPoint.AlreadyClaimed.selector);
        game.claim(roundId);
    }
    
    function testProtocolFeeWithdrawal() public {
        uint256 roundId = game.createRound("Pick a number", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        bytes32 salt = keccak256("alice_salt");
        bytes32 commitHash = game.getCommitHash("7", salt);
        
        vm.prank(alice);
        game.commit{value: ENTRY_FEE}(roundId, commitHash);
        
        vm.warp(block.timestamp + COMMIT_DURATION + 1);
        
        vm.prank(alice);
        game.reveal(roundId, "7", salt);
        
        vm.warp(block.timestamp + REVEAL_DURATION + 1);
        
        game.settle(roundId, "7");
        
        // Owner withdraws fees
        uint256 expectedFee = (ENTRY_FEE * 250) / 10000;
        address treasury = address(0x999);
        uint256 treasuryBefore = treasury.balance;
        
        game.withdrawFees(treasury);
        
        assertEq(treasury.balance - treasuryBefore, expectedFee);
    }
    
    function testGetPhase() public {
        uint256 roundId = game.createRound("Pick a color", ENTRY_FEE, COMMIT_DURATION, REVEAL_DURATION);
        
        // Should be Commit phase
        assertEq(uint(game.getPhase(roundId)), uint(SchellingPoint.Phase.Commit));
        
        // Move to reveal phase
        vm.warp(block.timestamp + COMMIT_DURATION + 1);
        assertEq(uint(game.getPhase(roundId)), uint(SchellingPoint.Phase.Reveal));
        
        // Move past reveal phase
        vm.warp(block.timestamp + REVEAL_DURATION + 1);
        assertEq(uint(game.getPhase(roundId)), uint(SchellingPoint.Phase.Complete));
    }
}
