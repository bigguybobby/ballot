// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/Ballot.sol";

contract BallotTest is Test {
    Ballot ballot;
    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    uint256 aliceWeight = 100;
    uint256 bobWeight = 50;

    bytes32 aliceLeaf;
    bytes32 bobLeaf;
    bytes32 root;

    function setUp() public {
        // Build a 2-leaf Merkle tree
        aliceLeaf = keccak256(bytes.concat(keccak256(abi.encode(alice, aliceWeight))));
        bobLeaf = keccak256(bytes.concat(keccak256(abi.encode(bob, bobWeight))));
        root = aliceLeaf < bobLeaf
            ? keccak256(abi.encodePacked(aliceLeaf, bobLeaf))
            : keccak256(abi.encodePacked(bobLeaf, aliceLeaf));

        ballot = new Ballot(root, 150, 4000); // 40% quorum
        ballot.createProposal("Test proposal", 7 days);
    }

    function _aliceProof() internal view returns (bytes32[] memory) {
        bytes32[] memory p = new bytes32[](1);
        p[0] = bobLeaf;
        return p;
    }

    function _bobProof() internal view returns (bytes32[] memory) {
        bytes32[] memory p = new bytes32[](1);
        p[0] = aliceLeaf;
        return p;
    }

    // ─── Constructor ─────────────────────────────────────────────────
    function test_constructor() public view {
        assertEq(ballot.admin(), address(this));
        assertEq(ballot.quorumBps(), 4000);
        assertEq(ballot.totalWeight(), 150);
    }

    function test_constructor_zeroRoot() public {
        vm.expectRevert(bytes("zero root"));
        new Ballot(bytes32(0), 150, 4000);
    }

    function test_constructor_zeroWeight() public {
        vm.expectRevert(bytes("zero weight"));
        new Ballot(root, 0, 4000);
    }

    function test_constructor_invalidQuorum() public {
        vm.expectRevert(bytes("invalid quorum"));
        new Ballot(root, 150, 0);
    }

    // ─── Create Proposal ─────────────────────────────────────────────
    function test_createProposal() public {
        uint256 id = ballot.createProposal("New proposal", 3 days);
        assertEq(id, 1);
    }

    function test_create_emptyDesc() public {
        vm.expectRevert(bytes("empty desc"));
        ballot.createProposal("", 3 days);
    }

    function test_create_tooShort() public {
        vm.expectRevert(bytes("too short"));
        ballot.createProposal("x", 30 minutes);
    }

    function test_create_notAdmin() public {
        vm.prank(alice);
        vm.expectRevert(bytes("not admin"));
        ballot.createProposal("x", 3 days);
    }

    // ─── Vote ────────────────────────────────────────────────────────
    function test_voteFor() public {
        vm.prank(alice);
        ballot.vote(0, 1, aliceWeight, _aliceProof());
        (, uint256 forV,,,,, ) = ballot.proposals(0);
        assertEq(forV, 100);
    }

    function test_voteAgainst() public {
        vm.prank(bob);
        ballot.vote(0, 0, bobWeight, _bobProof());
        (,, uint256 against,,,, ) = ballot.proposals(0);
        assertEq(against, 50);
    }

    function test_voteAbstain() public {
        vm.prank(alice);
        ballot.vote(0, 2, aliceWeight, _aliceProof());
        (,,, uint256 abstain,,, ) = ballot.proposals(0);
        assertEq(abstain, 100);
    }

    function test_vote_alreadyVoted() public {
        vm.prank(alice);
        ballot.vote(0, 1, aliceWeight, _aliceProof());
        vm.prank(alice);
        vm.expectRevert(bytes("already voted"));
        ballot.vote(0, 1, aliceWeight, _aliceProof());
    }

    function test_vote_invalidSupport() public {
        vm.prank(alice);
        vm.expectRevert(bytes("invalid support"));
        ballot.vote(0, 3, aliceWeight, _aliceProof());
    }

    function test_vote_invalidProof() public {
        vm.prank(alice);
        vm.expectRevert(bytes("invalid proof"));
        ballot.vote(0, 1, 999, _aliceProof()); // wrong weight
    }

    function test_vote_expired() public {
        vm.warp(block.timestamp + 8 days);
        vm.prank(alice);
        vm.expectRevert(bytes("not active"));
        ballot.vote(0, 1, aliceWeight, _aliceProof());
    }

    // ─── Execute ─────────────────────────────────────────────────────
    function test_execute_passed() public {
        vm.prank(alice);
        ballot.vote(0, 1, aliceWeight, _aliceProof());
        vm.warp(block.timestamp + 7 days);
        ballot.execute(0);
        assertTrue(ballot.hasPassed(0));
    }

    function test_execute_failed_noQuorum() public {
        vm.prank(bob);
        ballot.vote(0, 1, bobWeight, _bobProof()); // only 50/150 = 33% < 40%
        vm.warp(block.timestamp + 7 days);
        ballot.execute(0);
        assertFalse(ballot.hasPassed(0));
    }

    function test_execute_stillActive() public {
        vm.expectRevert(bytes("still active"));
        ballot.execute(0);
    }

    function test_execute_alreadyExecuted() public {
        vm.prank(alice);
        ballot.vote(0, 1, aliceWeight, _aliceProof());
        vm.warp(block.timestamp + 7 days);
        ballot.execute(0);
        vm.expectRevert(bytes("already executed"));
        ballot.execute(0);
    }

    // ─── Admin ───────────────────────────────────────────────────────
    function test_setVoterRoot() public {
        ballot.setVoterRoot(bytes32(uint256(1)), 200);
        assertEq(ballot.totalWeight(), 200);
    }

    function test_setVoterRoot_zeroRoot() public {
        vm.expectRevert(bytes("zero root"));
        ballot.setVoterRoot(bytes32(0), 200);
    }

    // ─── Views ───────────────────────────────────────────────────────
    function test_hasPassed_noVotes() public view {
        assertFalse(ballot.hasPassed(0));
    }
}
