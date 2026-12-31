// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Deploy} from "../script/Deploy.s.sol";
import {MerkleAirdrop} from "../src/MerkleAirdrop.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract DeployTest is Test {
    bytes32 constant ROOT = keccak256("root");

    Deploy script;
    address token;
    address owner = makeAddr("owner");

    function setUp() public {
        vm.warp(1_800_000_000);
        script = new Deploy();
        token = address(new MockERC20());
    }

    function test_runDeploysWithTheSettingsFromTheEnvironment() public {
        vm.setEnv("TOKEN", vm.toString(token));
        vm.setEnv("MERKLE_ROOT", vm.toString(ROOT));
        vm.setEnv("CLAIM_DAYS", "30");
        vm.setEnv("OWNER", vm.toString(owner));

        MerkleAirdrop airdrop = script.run();

        assertEq(address(airdrop.token()), token);
        assertEq(airdrop.merkleRoot(), ROOT);
        assertEq(airdrop.deadline(), block.timestamp + 30 days);
        assertEq(airdrop.owner(), owner);
    }

    function test_rejectsATokenWithoutCode() public {
        address wrong = makeAddr("wallet");
        vm.expectRevert(abi.encodeWithSelector(Deploy.TokenHasNoCode.selector, wrong));
        script.deploy(wrong, ROOT, 30, owner);
    }

    function test_rejectsAnEmptyRoot() public {
        vm.expectRevert(Deploy.EmptyMerkleRoot.selector);
        script.deploy(token, bytes32(0), 30, owner);
    }

    function test_rejectsAClaimPeriodThatIsNotANumberOfDays() public {
        uint256 max = script.MAX_CLAIM_DAYS();
        uint256[3] memory wrong = [uint256(0), max + 1, block.timestamp + 30 days];
        for (uint256 i = 0; i < wrong.length; i++) {
            vm.expectRevert(abi.encodeWithSelector(Deploy.InvalidClaimDays.selector, wrong[i]));
            script.deploy(token, ROOT, wrong[i], owner);
        }
        assertEq(script.deploy(token, ROOT, max, owner).deadline(), block.timestamp + max * 1 days);
    }
}
