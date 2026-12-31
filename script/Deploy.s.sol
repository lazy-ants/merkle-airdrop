// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {MerkleAirdrop} from "../src/MerkleAirdrop.sol";
import {IERC20} from "../src/interfaces/IERC20.sol";

/// forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
/// Required env: TOKEN, MERKLE_ROOT, CLAIM_DAYS, OWNER
contract Deploy is Script {
    /// @dev Far above any real claim period, far below a Unix timestamp.
    uint256 public constant MAX_CLAIM_DAYS = 3650;

    error TokenHasNoCode(address token);
    error EmptyMerkleRoot();
    error InvalidClaimDays(uint256 claimDays);

    function run() external returns (MerkleAirdrop airdrop) {
        airdrop = deploy(
            vm.envAddress("TOKEN"),
            vm.envBytes32("MERKLE_ROOT"),
            vm.envUint("CLAIM_DAYS"),
            vm.envAddress("OWNER")
        );

        console2.log("MerkleAirdrop deployed at", address(airdrop));
        console2.log("Claims close, sweep opens after (Unix time)", airdrop.deadline());
    }

    /// @notice Nothing can be changed after deployment and the owner gets the tokens back only
    /// after the deadline, so a mistake in the settings has to stop here.
    function deploy(address token, bytes32 root, uint256 claimDays, address owner)
        public
        returns (MerkleAirdrop airdrop)
    {
        if (token.code.length == 0) revert TokenHasNoCode(token);
        if (root == bytes32(0)) revert EmptyMerkleRoot();
        if (claimDays == 0 || claimDays > MAX_CLAIM_DAYS) revert InvalidClaimDays(claimDays);

        uint256 deadline = block.timestamp + claimDays * 1 days;
        vm.startBroadcast();
        airdrop = new MerkleAirdrop(IERC20(token), root, deadline, owner);
        vm.stopBroadcast();
    }
}
