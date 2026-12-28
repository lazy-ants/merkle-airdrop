// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Builds the tree that `MerkleAirdrop` verifies. Off-chain use only (scripts and tests).
/// @dev Same layout as OpenZeppelin's `StandardMerkleTree` for the leaf types
/// `(uint256 index, address account, uint256 amount)`, so both produce the same root: leaves are
/// sorted by hash and stored from the end of an array of `2n - 1` nodes, the root is node 0 and
/// the children of node `i` are `2i + 1` and `2i + 2`.
library MerkleTree {
    error EmptyTree();

    function leafHash(uint256 index, address account, uint256 amount)
        internal
        pure
        returns (bytes32)
    {
        return keccak256(bytes.concat(keccak256(abi.encode(index, account, amount))));
    }

    /// @return tree All nodes, root first.
    /// @return position Where leaf `i` of the input sits in `tree`; pass it to `proof`.
    function build(bytes32[] memory leaves)
        internal
        pure
        returns (bytes32[] memory tree, uint256[] memory position)
    {
        uint256 n = leaves.length;
        if (n == 0) revert EmptyTree();

        uint256[] memory order = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            order[i] = i;
        }
        _sort(leaves, order, 0, n);

        tree = new bytes32[](2 * n - 1);
        position = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            uint256 at = tree.length - 1 - i;
            tree[at] = leaves[order[i]];
            position[order[i]] = at;
        }
        for (uint256 i = n - 1; i > 0; i--) {
            tree[i - 1] = _pair(tree[2 * i - 1], tree[2 * i]);
        }
    }

    function proof(bytes32[] memory tree, uint256 at)
        internal
        pure
        returns (bytes32[] memory path)
    {
        uint256 depth;
        for (uint256 i = at; i > 0; i = (i - 1) / 2) {
            depth++;
        }
        path = new bytes32[](depth);
        for (uint256 d = 0; d < depth; d++) {
            // Left children have odd positions, right children even ones.
            path[d] = tree[at % 2 == 1 ? at + 1 : at - 1];
            at = (at - 1) / 2;
        }
    }

    function _pair(bytes32 a, bytes32 b) private pure returns (bytes32) {
        return a <= b ? keccak256(bytes.concat(a, b)) : keccak256(bytes.concat(b, a));
    }

    /// @dev Quicksort of `order[from:to]` by leaf hash. Hashes are uniformly distributed, so the
    /// middle element is as good a pivot as any.
    function _sort(bytes32[] memory leaves, uint256[] memory order, uint256 from, uint256 to)
        private
        pure
    {
        if (to - from < 2) return;
        (order[from], order[(from + to) / 2]) = (order[(from + to) / 2], order[from]);
        bytes32 pivot = leaves[order[from]];
        uint256 split = from;
        for (uint256 i = from + 1; i < to; i++) {
            if (leaves[order[i]] < pivot) {
                split++;
                (order[split], order[i]) = (order[i], order[split]);
            }
        }
        (order[from], order[split]) = (order[split], order[from]);
        _sort(leaves, order, from, split);
        _sort(leaves, order, split + 1, to);
    }
}
