// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MerkleAirdrop} from "../src/MerkleAirdrop.sol";
import {IERC20} from "../src/interfaces/IERC20.sol";
import {SafeTransferLib} from "../src/libraries/SafeTransferLib.sol";
import {MockERC20, NoReturnToken, FalseReturnToken} from "./mocks/MockERC20.sol";

contract MerkleAirdropTest is Test {
    MockERC20 token;
    MerkleAirdrop airdrop;

    address owner = makeAddr("owner");
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    address dave = makeAddr("dave");

    // Indices deliberately span several bitmap words (0, 1, 255, 256).
    uint256[4] idx = [uint256(0), 1, 255, 256];
    address[4] who;
    uint256[4] amt = [uint256(100e18), 200e18, 300e18, 400e18];
    bytes32[4] leaves;
    bytes32 p01;
    bytes32 p23;
    uint256 deadline;

    function setUp() public {
        who = [alice, bob, carol, dave];
        for (uint256 i = 0; i < 4; i++) {
            leaves[i] = keccak256(bytes.concat(keccak256(abi.encode(idx[i], who[i], amt[i]))));
        }
        p01 = _pair(leaves[0], leaves[1]);
        p23 = _pair(leaves[2], leaves[3]);
        bytes32 root = _pair(p01, p23);

        deadline = block.timestamp + 7 days;
        token = new MockERC20();
        airdrop = new MerkleAirdrop(IERC20(address(token)), root, deadline, owner);
        token.mint(address(airdrop), 1_000e18);
    }

    function _pair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a <= b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    function _proof(uint256 i) internal view returns (bytes32[] memory proof) {
        proof = new bytes32[](2);
        if (i == 0) (proof[0], proof[1]) = (leaves[1], p23);
        if (i == 1) (proof[0], proof[1]) = (leaves[0], p23);
        if (i == 2) (proof[0], proof[1]) = (leaves[3], p01);
        if (i == 3) (proof[0], proof[1]) = (leaves[2], p01);
    }

    function test_everyLeafCanClaim() public {
        for (uint256 i = 0; i < 4; i++) {
            airdrop.claim(idx[i], who[i], amt[i], _proof(i));
            assertEq(token.balanceOf(who[i]), amt[i]);
            assertTrue(airdrop.isClaimed(idx[i]));
        }
        assertEq(token.balanceOf(address(airdrop)), 1_000e18 - 1_000e18);
    }

    function test_claimEmitsEvent() public {
        vm.expectEmit(true, true, false, true);
        emit MerkleAirdrop.Claimed(idx[0], alice, amt[0]);
        airdrop.claim(idx[0], alice, amt[0], _proof(0));
    }

    function test_cannotClaimTwice() public {
        airdrop.claim(idx[1], bob, amt[1], _proof(1));
        vm.expectRevert(MerkleAirdrop.AlreadyClaimed.selector);
        airdrop.claim(idx[1], bob, amt[1], _proof(1));
    }

    function test_bitmapWordsAreIndependent() public {
        airdrop.claim(idx[2], carol, amt[2], _proof(2)); // index 255 (last bit of word 0)
        assertTrue(airdrop.isClaimed(255));
        assertFalse(airdrop.isClaimed(256)); // first bit of word 1
        assertFalse(airdrop.isClaimed(0));
    }

    function test_wrongAmountOrAccountIsRejected() public {
        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(idx[0], alice, amt[0] + 1, _proof(0));

        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(idx[0], bob, amt[0], _proof(0));

        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(idx[0], alice, amt[0], _proof(1)); // someone else's proof
    }

    function test_internalNodeCannotBeUsedAsLeaf() public {
        // An attacker presenting the 64-byte preimage of an inner node must not succeed.
        bytes32[] memory proof = new bytes32[](1);
        proof[0] = p23;
        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(uint256(leaves[0]), address(uint160(uint256(leaves[1]))), 0, proof);
    }

    function test_claimAfterDeadlineReverts() public {
        vm.warp(deadline + 1);
        vm.expectRevert(MerkleAirdrop.ClaimPeriodOver.selector);
        airdrop.claim(idx[0], alice, amt[0], _proof(0));
    }

    function test_claimOnDeadlineStillWorks() public {
        vm.warp(deadline);
        airdrop.claim(idx[0], alice, amt[0], _proof(0));
        assertEq(token.balanceOf(alice), amt[0]);
    }

    function test_sweepOnlyOwnerAndOnlyAfterDeadline() public {
        vm.prank(owner);
        vm.expectRevert(MerkleAirdrop.ClaimPeriodActive.selector);
        airdrop.sweep(owner);

        vm.warp(deadline + 1);
        vm.expectRevert(MerkleAirdrop.NotOwner.selector);
        airdrop.sweep(owner);

        vm.prank(owner);
        vm.expectRevert(MerkleAirdrop.ZeroAddress.selector);
        airdrop.sweep(address(0));
    }

    function test_sweepReturnsUnclaimedRemainder() public {
        airdrop.claim(idx[0], alice, amt[0], _proof(0));
        vm.warp(deadline + 1);
        vm.prank(owner);
        airdrop.sweep(owner);
        assertEq(token.balanceOf(owner), 1_000e18 - amt[0]);
        assertEq(token.balanceOf(address(airdrop)), 0);
    }

    function testFuzz_randomClaimsNeverVerify(uint256 index, address account, uint256 amount)
        public
    {
        bytes32[] memory proof = new bytes32[](2);
        proof[0] = leaves[0];
        proof[1] = p23;
        vm.assume(!(index == idx[1] && account == bob && amount == amt[1]));
        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(index, account, amount, proof);
    }

    function test_constructorValidation() public {
        vm.expectRevert(MerkleAirdrop.ZeroAddress.selector);
        new MerkleAirdrop(IERC20(address(0)), bytes32(0), deadline, owner);
        vm.expectRevert(MerkleAirdrop.ZeroAddress.selector);
        new MerkleAirdrop(IERC20(address(token)), bytes32(0), deadline, address(0));
        vm.expectRevert(MerkleAirdrop.DeadlineInPast.selector);
        new MerkleAirdrop(IERC20(address(token)), bytes32(0), block.timestamp, owner);
    }

    function test_worksWithTokensThatReturnNothing() public {
        NoReturnToken usdtLike = new NoReturnToken();
        MerkleAirdrop a = new MerkleAirdrop(IERC20(address(usdtLike)), leaves[0], deadline, owner);
        usdtLike.mint(address(a), 5);
        vm.warp(deadline + 1);
        vm.prank(owner);
        a.sweep(owner);
        assertEq(usdtLike.balanceOf(owner), 5);
    }

    function test_revertsWhenTokenReturnsFalseOrIsNotAContract() public {
        FalseReturnToken bad = new FalseReturnToken();
        MerkleAirdrop a = new MerkleAirdrop(IERC20(address(bad)), leaves[0], deadline, owner);
        MerkleAirdrop b = new MerkleAirdrop(IERC20(address(0xdead)), leaves[0], deadline, owner);

        vm.warp(deadline + 1);
        vm.startPrank(owner);
        vm.expectRevert(SafeTransferLib.TransferFailed.selector);
        a.sweep(owner);

        vm.expectRevert(); // balanceOf on a non-contract reverts before any transfer
        b.sweep(owner);
        vm.stopPrank();
    }
}
