// contracts/src/DeployGuard.sol
// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.28;

/// @notice Chain allow-list for deployment scripts. Base mainnet is refused.
library DeployGuard {
    error WrongNetwork(uint256 chainId);

    /// @dev 84532 is Base Sepolia. 31337 is a local anvil chain. Nothing else is accepted.
    function assertLocalOrSepolia(uint256 chainId) internal pure {
        if (chainId != 84_532 && chainId != 31_337) revert WrongNetwork(chainId);
    }
}
