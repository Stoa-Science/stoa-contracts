// contracts/script/Deploy.s.sol
// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.28;

import {Script} from "forge-std/Script.sol";
import {DeployGuard} from "../src/DeployGuard.sol";
import {StoaProjectEscrow} from "../src/StoaProjectEscrow.sol";

/// @notice Deploys one project escrow. The RPC URL and the deployer key come from the environment.
///         Base mainnet is refused by DeployGuard.
contract Deploy is Script {
    function run() external returns (StoaProjectEscrow escrow) {
        DeployGuard.assertLocalOrSepolia(block.chainid);
        uint256 deployerKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address usdc = vm.envAddress("USDC_ADDRESS");
        address treasury = vm.envAddress("TREASURY_ADDRESS");
        address disciplinePool = vm.envAddress("DISCIPLINE_POOL_ADDRESS");
        address payoutVault = vm.envAddress("PAYOUT_VAULT_ADDRESS");
        address oracle = vm.envAddress("ORACLE_ADDRESS");

        vm.startBroadcast(deployerKey);
        escrow = new StoaProjectEscrow(usdc, treasury, disciplinePool, payoutVault, oracle);
        vm.stopBroadcast();
    }
}
