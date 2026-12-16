// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "./interfaces/IERC20.sol";
import {SafeTransferLib} from "./libraries/SafeTransferLib.sol";

/// @title MerkleAirdrop
/// @notice One-shot token distribution. Recipients prove membership in a Merkle tree and anyone
/// may submit the claim on their behalf; tokens always go to the account in the leaf.
/// After `deadline` the owner can sweep whatever was not claimed.
/// @dev Leaves are double-hashed (`keccak256(bytes.concat(keccak256(abi.encode(...))))`) so a
/// 64-byte internal node can never be passed off as a leaf (second-preimage protection).
/// Pairs are hashed in sorted order, compatible with OpenZeppelin's MerkleProof.
contract MerkleAirdrop {
    using SafeTransferLib for IERC20;

    error ZeroAddress();
    error DeadlineInPast();
    error ClaimPeriodOver();
    error ClaimPeriodActive();
    error AlreadyClaimed();
    error InvalidProof();
    error NotOwner();

    event Claimed(uint256 indexed index, address indexed account, uint256 amount);
    event Swept(address indexed to, uint256 amount);

    IERC20 public immutable token;
    bytes32 public immutable merkleRoot;
    uint256 public immutable deadline;
    address public immutable owner;

    /// @dev Packed bitmap: bit `index % 256` of word `index / 256`.
    mapping(uint256 => uint256) private _claimedBitMap;

    constructor(IERC20 token_, bytes32 merkleRoot_, uint256 deadline_, address owner_) {
        if (address(token_) == address(0) || owner_ == address(0)) revert ZeroAddress();
        if (deadline_ <= block.timestamp) revert DeadlineInPast();
        token = token_;
        merkleRoot = merkleRoot_;
        deadline = deadline_;
        owner = owner_;
    }

    function isClaimed(uint256 index) public view returns (bool) {
        return _claimedBitMap[index >> 8] & (1 << (index & 0xff)) != 0;
    }

    function claim(uint256 index, address account, uint256 amount, bytes32[] calldata proof)
        external
    {
        if (block.timestamp > deadline) revert ClaimPeriodOver();
        if (isClaimed(index)) revert AlreadyClaimed();

        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(index, account, amount))));
        if (!_verify(proof, leaf)) revert InvalidProof();

        // Effects before interactions.
        _claimedBitMap[index >> 8] |= 1 << (index & 0xff);
        token.safeTransfer(account, amount);

        emit Claimed(index, account, amount);
    }

    /// @notice Sends the unclaimed remainder to `to` once the claim period is over.
    function sweep(address to) external {
        if (msg.sender != owner) revert NotOwner();
        if (block.timestamp <= deadline) revert ClaimPeriodActive();
        if (to == address(0)) revert ZeroAddress();

        uint256 amount = token.balanceOf(address(this));
        token.safeTransfer(to, amount);
        emit Swept(to, amount);
    }

    function _verify(bytes32[] calldata proof, bytes32 leaf) private view returns (bool) {
        bytes32 computed = leaf;
        for (uint256 i = 0; i < proof.length; i++) {
            bytes32 sibling = proof[i];
            computed = computed <= sibling
                ? keccak256(abi.encodePacked(computed, sibling))
                : keccak256(abi.encodePacked(sibling, computed));
        }
        return computed == merkleRoot;
    }
}
