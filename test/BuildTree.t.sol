// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {BuildTree} from "../script/BuildTree.s.sol";
import {MerkleTree} from "../script/lib/MerkleTree.sol";
import {MerkleAirdrop} from "../src/MerkleAirdrop.sol";
import {IERC20} from "../src/interfaces/IERC20.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract BuildTreeTest is Test {
    // Computed for example.csv with `StandardMerkleTree.of` of the OpenZeppelin merkle-tree package.
    bytes32 constant EXAMPLE_ROOT =
        0x6957b387d387eaf24d7e73056ea446419f4a393ed5c7515f8d62b2c7d2fab376;
    string constant A = "0x1111111111111111111111111111111111111111";
    string constant B = "0x2222222222222222222222222222222222222222";

    BuildTree script;

    function setUp() public {
        script = new BuildTree();
    }

    function test_exampleMatchesOpenZeppelinAndEveryWrittenProofClaims() public {
        string memory output = "airdrop/test-claims.json";
        (address[] memory accounts, uint256[] memory amounts) =
            script.parse(vm.readFile("airdrop/example.csv"));
        (bytes32 root, uint256 total) = script.write(output, accounts, amounts);
        string memory json = vm.readFile(output);
        vm.removeFile(output);

        assertEq(root, EXAMPLE_ROOT);
        assertEq(vm.parseJsonBytes32(json, ".root"), root);
        assertEq(vm.parseJsonUint(json, ".total"), total);

        (MerkleAirdrop airdrop, MockERC20 token) = _deploy(root, total);
        for (uint256 i = 0; i < accounts.length; i++) {
            string memory claim = string.concat(".claims[", vm.toString(i), "]");
            airdrop.claim(
                vm.parseJsonUint(json, string.concat(claim, ".index")),
                vm.parseJsonAddress(json, string.concat(claim, ".account")),
                vm.parseJsonUint(json, string.concat(claim, ".amount")),
                vm.parseJsonBytes32Array(json, string.concat(claim, ".proof"))
            );
            assertEq(token.balanceOf(accounts[i]), amounts[i]);
        }
        assertEq(token.balanceOf(address(airdrop)), 0, "total funds exactly every claim");
    }

    function testFuzz_everyProofClaimsForAnyListSize(uint256 size, uint256 seed) public {
        size = bound(size, 1, 40);
        bytes32[] memory leaves = new bytes32[](size);
        for (uint256 i = 0; i < size; i++) {
            leaves[i] = MerkleTree.leafHash(i, _who(seed, i), i + 1);
        }
        (bytes32[] memory tree, uint256[] memory position) = MerkleTree.build(leaves);

        (MerkleAirdrop airdrop, MockERC20 token) = _deploy(tree[0], size * (size + 1) / 2);
        for (uint256 i = 0; i < size; i++) {
            airdrop.claim(i, _who(seed, i), i + 1, MerkleTree.proof(tree, position[i]));
        }
        assertEq(token.balanceOf(address(airdrop)), 0);
    }

    function test_parseSkipsHeaderBlankLinesAndWindowsLineEndings() public {
        (address[] memory accounts, uint256[] memory amounts) =
            script.parse(string.concat("Address,Amount\r\n\r\n", A, " , 5\r\n", B, ",7\r\n\n"));
        assertEq(accounts.length, 2);
        assertEq(amounts.length, 2);
        assertEq(accounts[0], vm.parseAddress(A));
        assertEq(amounts[0], 5);
        assertEq(accounts[1], vm.parseAddress(B));
        assertEq(amounts[1], 7);
    }

    function test_parseRejectsBadRowsWithTheirLine() public {
        string memory first = string.concat(A, ",1\n");
        _rejects(string.concat(first, B), 2, "expected address,amount");
        _rejects(string.concat(first, B, ",1,000"), 2, "expected address,amount");
        _rejects(string.concat(first, "\n", A, ",2"), 3, "duplicate address");
        _rejects("0x1234,1", 1, "invalid address");
        _rejects("0x000000000000000000000000000000000000000g,1", 1, "invalid address");
        _rejects("0x0000000000000000000000000000000000000000,1", 1, "zero address");
        _rejects(string.concat(A, ",0"), 1, "zero amount");
        string memory notInteger = "amount must be an integer in base units";
        _rejects(string.concat(A, ",1.5"), 1, notInteger);
        _rejects(string.concat(A, ",0x10"), 1, notInteger);
        _rejects(string.concat(A, ",1e18"), 1, notInteger);
        _rejects(string.concat(A, ",-1"), 1, notInteger);
        _rejects(string.concat(A, ","), 1, notInteger);
    }

    function test_parseChecksTheAddressChecksum() public {
        // The first example address of EIP-55, then the same with the case of one letter changed.
        (address[] memory accounts,) = script.parse("0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed,1");
        assertEq(accounts[0], 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed);
        _rejects("0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed,1", 1, "wrong address checksum");
    }

    function test_parseRejectsAnEmptyList() public {
        vm.expectRevert(BuildTree.NoRecipients.selector);
        script.parse("address,amount\n");
    }

    function _rejects(string memory csv, uint256 line, string memory reason) private {
        vm.expectRevert(abi.encodeWithSelector(BuildTree.InvalidRow.selector, line, reason));
        script.parse(csv);
    }

    function _who(uint256 seed, uint256 i) private pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encode(seed, i)))));
    }

    function _deploy(bytes32 root, uint256 funds) private returns (MerkleAirdrop a, MockERC20 t) {
        t = new MockERC20();
        a = new MerkleAirdrop(IERC20(address(t)), root, block.timestamp + 1 days, address(this));
        t.mint(address(a), funds);
    }
}
