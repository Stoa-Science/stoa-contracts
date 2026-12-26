// contracts/script/LocalExit.s.sol
// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.28;

import {Script} from "forge-std/Script.sol";
import {DeployGuard} from "../src/DeployGuard.sol";
import {StoaProjectEscrow} from "../src/StoaProjectEscrow.sol";
import {MockUSDC} from "../test/mocks/MockUSDC.sol";

/// @notice Anvil-only exit gate: a 10 USDC gift splits 90/5/5 and a milestone signature unlocks a tranche.
///         Keys are read from the environment. This script reverts on every chain except local anvil.
contract LocalExit is Script {
    function run() external {
        DeployGuard.assertLocalOrSepolia(block.chainid);
        require(block.chainid == 31_337, "local exit gate is anvil only");

        uint256 deployerKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        uint256 oracleKey = vm.envUint("ORACLE_PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        address oracle = vm.addr(oracleKey);
        address treasury = vm.envAddress("TREASURY_ADDRESS");
        address discipline = vm.envAddress("DISCIPLINE_POOL_ADDRESS");
        address vault = vm.envAddress("PAYOUT_VAULT_ADDRESS");

        vm.startBroadcast(deployerKey);
        MockUSDC usdc = new MockUSDC();
        StoaProjectEscrow escrow = new StoaProjectEscrow(address(usdc), treasury, discipline, vault, oracle);
        uint256 gift = 10_000_000;
        usdc.mint(deployer, gift);
        usdc.approve(address(escrow), gift);
        escrow.deposit(gift);
        vm.stopBroadcast();

        (uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare) = escrow.previewSplit(gift);
        require(projectShare + disciplineShare + treasuryShare == gift, "split dropped dust");
        require(projectShare == 9_000_000 && disciplineShare == 500_000 && treasuryShare == 500_000, "split");
        require(usdc.balanceOf(address(escrow)) == projectShare, "escrow balance");
        require(usdc.balanceOf(discipline) == disciplineShare, "discipline share");
        require(usdc.balanceOf(treasury) == treasuryShare, "treasury share");

        bytes32 commitHash = keccak256("milestone-revision");
        uint256 tranche = projectShare / 2;
        uint256 nonce = 1;
        bytes32 digest = escrow.hashMilestone(commitHash, tranche, nonce);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(oracleKey, digest);

        vm.startBroadcast(deployerKey);
        escrow.releaseMilestone(commitHash, tranche, nonce, abi.encodePacked(r, s, v));
        vm.stopBroadcast();

        require(escrow.projectBalance() == projectShare - tranche, "tranche");
        require(usdc.balanceOf(vault) == tranche, "payout vault");
        require(escrow.usedNonces(nonce), "nonce");
    }
}
