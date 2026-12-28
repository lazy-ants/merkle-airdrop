// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {MerkleTree} from "./lib/MerkleTree.sol";

/// forge script script/BuildTree.s.sol
/// Turns a CSV of `address,amount` rows into the Merkle root and one proof per recipient.
/// Optional env: RECIPIENTS (default airdrop/recipients.csv), CLAIMS (default airdrop/claims.json)
contract BuildTree is Script {
    /// @param line 1-based line of the CSV file.
    error InvalidRow(uint256 line, string reason);
    error NoRecipients();

    mapping(address => bool) private _seen;

    function run() external {
        string memory input = vm.envOr("RECIPIENTS", string("airdrop/recipients.csv"));
        string memory output = vm.envOr("CLAIMS", string("airdrop/claims.json"));

        (address[] memory accounts, uint256[] memory amounts) = parse(vm.readFile(input));
        (bytes32 root, uint256 total) = write(output, accounts, amounts);

        console2.log("Recipients: ", accounts.length);
        console2.log("Total to fund (base units): ", total);
        console2.log("MERKLE_ROOT:");
        console2.logBytes32(root);
        console2.log("Proofs written to", output);
    }

    /// @notice Reads `address,amount` rows. A leading `address,amount` header and blank lines are
    /// skipped; anything else that is not a valid row reverts with its line number.
    function parse(string memory csv)
        public
        returns (address[] memory accounts, uint256[] memory amounts)
    {
        string[] memory lines = vm.split(csv, "\n");
        accounts = new address[](lines.length);
        amounts = new uint256[](lines.length);
        uint256 n;
        for (uint256 i = 0; i < lines.length; i++) {
            // Strings made for one row do not outlive it, so their memory is reused: otherwise a
            // list of a few thousand recipients runs into Foundry's memory limit.
            uint256 free = _freeMemory();
            (address account, uint256 amount) = _row(i + 1, vm.trim(lines[i]));
            _releaseMemory(free);
            if (account == address(0)) continue;

            if (_seen[account]) revert InvalidRow(i + 1, "duplicate address");
            _seen[account] = true;
            (accounts[n], amounts[n]) = (account, amount);
            n++;
        }
        if (n == 0) revert NoRecipients();
        assembly ("memory-safe") {
            mstore(accounts, n)
            mstore(amounts, n)
        }
    }

    /// @notice Writes the root, the total and every claim as JSON. The index of a claim is the
    /// position of its row; amounts are strings because they do not fit a JavaScript number.
    function write(string memory output, address[] memory accounts, uint256[] memory amounts)
        public
        returns (bytes32 root, uint256 total)
    {
        uint256 n = accounts.length;
        bytes32[] memory leaves = new bytes32[](n);
        for (uint256 i = 0; i < n; i++) {
            leaves[i] = MerkleTree.leafHash(i, accounts[i], amounts[i]);
            total += amounts[i];
        }
        (bytes32[] memory tree, uint256[] memory position) = MerkleTree.build(leaves);
        root = tree[0];

        vm.writeFile(
            output,
            string.concat(
                '{\n"root": "',
                vm.toString(root),
                '",\n"total": "',
                vm.toString(total),
                '",\n"claims": [\n'
            )
        );
        for (uint256 i = 0; i < n; i++) {
            uint256 free = _freeMemory();
            string memory claim = string.concat(
                '{"index": ',
                vm.toString(i),
                ', "account": "',
                vm.toString(accounts[i]),
                '", "amount": "',
                vm.toString(amounts[i]),
                '", "proof": ',
                _json(MerkleTree.proof(tree, position[i])),
                i + 1 < n ? "}," : "}"
            );
            vm.writeLine(output, claim);
            _releaseMemory(free);
        }
        vm.writeLine(output, "]\n}");
    }

    /// @return account Zero for a line without a recipient: blank, or the header.
    function _row(uint256 line, string memory row)
        private
        pure
        returns (address account, uint256 amount)
    {
        if (bytes(row).length == 0) return (address(0), 0);
        if (line == 1 && _same(vm.toLowercase(row), "address,amount")) return (address(0), 0);

        string[] memory cells = vm.split(row, ",");
        if (cells.length != 2) revert InvalidRow(line, "expected address,amount");
        account = _account(line, vm.trim(cells[0]));
        amount = _amount(line, vm.trim(cells[1]));
    }

    function _account(uint256 line, string memory cell) private pure returns (address account) {
        bytes memory b = bytes(cell);
        bool ok = b.length == 42 && b[0] == "0" && b[1] == "x";
        for (uint256 i = 2; ok && i < 42; i++) {
            ok = _isDigit(b[i]) || (b[i] >= "a" && b[i] <= "f") || (b[i] >= "A" && b[i] <= "F");
        }
        if (!ok) revert InvalidRow(line, "invalid address");
        account = vm.parseAddress(cell);
        if (account == address(0)) revert InvalidRow(line, "zero address");
        // An all-lowercase address carries no checksum; any other spelling has to match it.
        if (!_same(cell, vm.toLowercase(cell)) && !_same(cell, vm.toString(account))) {
            revert InvalidRow(line, "wrong address checksum");
        }
    }

    /// @dev Only plain integers: `parseUint` alone would also take hex.
    function _amount(uint256 line, string memory cell) private pure returns (uint256 amount) {
        bytes memory b = bytes(cell);
        bool ok = b.length != 0 && b.length <= 78;
        for (uint256 i = 0; ok && i < b.length; i++) {
            ok = _isDigit(b[i]);
        }
        if (!ok) revert InvalidRow(line, "amount must be an integer in base units");
        amount = vm.parseUint(cell);
        if (amount == 0) revert InvalidRow(line, "zero amount");
    }

    function _json(bytes32[] memory values) private pure returns (string memory out) {
        out = "[";
        for (uint256 i = 0; i < values.length; i++) {
            out = string.concat(out, i == 0 ? '"' : ', "', vm.toString(values[i]), '"');
        }
        out = string.concat(out, "]");
    }

    function _freeMemory() private pure returns (uint256 pointer) {
        assembly ("memory-safe") {
            pointer := mload(0x40)
        }
    }

    /// @dev Everything allocated since `pointer` was read must be out of use.
    function _releaseMemory(uint256 pointer) private pure {
        assembly {
            mstore(0x40, pointer)
        }
    }

    function _isDigit(bytes1 c) private pure returns (bool) {
        return c >= "0" && c <= "9";
    }

    function _same(string memory a, string memory b) private pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
