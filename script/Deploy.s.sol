// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {MerkleAirdrop} from "../src/MerkleAirdrop.sol";
import {IERC20} from "../src/interfaces/IERC20.sol";

/// forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
/// Required env: TOKEN, MERKLE_ROOT, CLAIM_DAYS, OWNER
contract Deploy is Script {
    function run() external returns (MerkleAirdrop airdrop) {
        IERC20 token = IERC20(vm.envAddress("TOKEN"));
        bytes32 root = vm.envBytes32("MERKLE_ROOT");
        uint256 deadline = block.timestamp + vm.envUint("CLAIM_DAYS") * 1 days;
        address owner = vm.envAddress("OWNER");

        vm.startBroadcast();
        airdrop = new MerkleAirdrop(token, root, deadline, owner);
        vm.stopBroadcast();

        console2.log("MerkleAirdrop deployed at", address(airdrop));
    }
}
