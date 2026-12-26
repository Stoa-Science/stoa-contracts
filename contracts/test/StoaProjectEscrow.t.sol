// contracts/test/StoaProjectEscrow.t.sol
// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {DeployGuard} from "../src/DeployGuard.sol";
import {StoaProjectEscrow} from "../src/StoaProjectEscrow.sol";
import {MockUSDC} from "./mocks/MockUSDC.sol";
import {ReentrantUSDC} from "./mocks/ReentrantUSDC.sol";
import {SilentUSDC} from "./mocks/SilentUSDC.sol";

contract DeployGuardHarness {
    function check(uint256 chainId) external pure {
        DeployGuard.assertLocalOrSepolia(chainId);
    }
}

contract StoaProjectEscrowTest is Test {
    uint256 internal constant ORACLE_KEY = 0xA11CE;
    uint256 internal constant TEN_USDC = 10_000_000;

    MockUSDC internal usdc;
    StoaProjectEscrow internal escrow;
    address internal treasury;
    address internal discipline;
    address internal vault;
    address internal donor;
    address internal oracle;
    uint256 internal oracleKey;

    function setUp() public {
        oracleKey = ORACLE_KEY;
        oracle = vm.addr(oracleKey);
        treasury = makeAddr("treasury");
        discipline = makeAddr("discipline");
        vault = makeAddr("vault");
        donor = makeAddr("donor");
        usdc = new MockUSDC();
        escrow = new StoaProjectEscrow(address(usdc), treasury, discipline, vault, oracle);
    }

    function _deposit(address from, uint256 amount) internal {
        usdc.mint(from, amount);
        vm.startPrank(from);
        usdc.approve(address(escrow), amount);
        escrow.deposit(amount);
        vm.stopPrank();
    }

    function _sign(bytes32 commitHash, uint256 amount, uint256 nonce, uint256 key)
        internal
        view
        returns (bytes memory)
    {
        bytes32 digest = escrow.hashMilestone(commitHash, amount, nonce);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }

    function test_exitGate_donationSplitsAndMilestoneUnlocks() public {
        _deposit(donor, TEN_USDC);
        (uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare) = escrow.previewSplit(TEN_USDC);

        assertEq(projectShare, 9_000_000);
        assertEq(disciplineShare, 500_000);
        assertEq(treasuryShare, 500_000);
        assertEq(projectShare + disciplineShare + treasuryShare, TEN_USDC);
        assertEq(escrow.projectBalance(), projectShare);
        assertEq(usdc.balanceOf(address(escrow)), projectShare);
        assertEq(usdc.balanceOf(discipline), disciplineShare);
        assertEq(usdc.balanceOf(treasury), treasuryShare);

        bytes32 commitHash = keccak256("milestone-revision");
        uint256 tranche = 4_500_000;
        escrow.releaseMilestone(commitHash, tranche, 1, _sign(commitHash, tranche, 1, oracleKey));

        assertEq(escrow.projectBalance(), projectShare - tranche);
        assertEq(usdc.balanceOf(vault), tranche);
        assertTrue(escrow.usedNonces(1));
        assertTrue(escrow.usedCommits(commitHash));
    }

    function test_dustStaysInTreasuryAndSumIsExact() public {
        _deposit(donor, 1);
        (uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare) = escrow.previewSplit(1);
        assertEq(projectShare, 0);
        assertEq(disciplineShare, 0);
        assertEq(treasuryShare, 1);
        assertEq(usdc.balanceOf(treasury), 1);
        assertEq(escrow.projectBalance(), 0);

        uint256 odd = 3;
        (projectShare, disciplineShare, treasuryShare) = escrow.previewSplit(odd);
        assertEq(projectShare + disciplineShare + treasuryShare, odd);
        assertEq(projectShare, 2);
        assertEq(disciplineShare, 0);
        assertEq(treasuryShare, 1);
    }

    function testFuzz_splitAlwaysSumsToDonation(uint256 amount) public {
        amount = bound(amount, 1, type(uint128).max);
        (uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare) = escrow.previewSplit(amount);
        assertEq(projectShare + disciplineShare + treasuryShare, amount);
        assertLe(projectShare, amount);
        assertLe(disciplineShare, amount - projectShare);

        uint256 projectBefore = escrow.projectBalance();
        uint256 disciplineBefore = usdc.balanceOf(discipline);
        uint256 treasuryBefore = usdc.balanceOf(treasury);
        _deposit(donor, amount);
        assertEq(escrow.projectBalance() - projectBefore, projectShare);
        assertEq(usdc.balanceOf(discipline) - disciplineBefore, disciplineShare);
        assertEq(usdc.balanceOf(treasury) - treasuryBefore, treasuryShare);
        assertEq(usdc.balanceOf(address(escrow)), escrow.projectBalance());
    }

    function test_replayAndCommitReuseAreRejected() public {
        _deposit(donor, TEN_USDC);
        bytes32 commitHash = keccak256("milestone-revision");
        bytes memory signature = _sign(commitHash, 1_000_000, 7, oracleKey);
        escrow.releaseMilestone(commitHash, 1_000_000, 7, signature);

        vm.expectRevert(StoaProjectEscrow.Replay.selector);
        escrow.releaseMilestone(commitHash, 1_000_000, 7, signature);

        bytes memory second = _sign(commitHash, 1_000_000, 8, oracleKey);
        vm.expectRevert(StoaProjectEscrow.CommitUsed.selector);
        escrow.releaseMilestone(commitHash, 1_000_000, 8, second);
        assertEq(usdc.balanceOf(vault), 1_000_000);
    }

    function testFuzz_reusedNonceCannotReleaseTwice(uint128 rawAmount, uint256 nonce) public {
        uint256 amount = bound(uint256(rawAmount), 1, 1_000_000);
        _deposit(donor, 5_000_000);
        bytes32 commitHash = keccak256(abi.encode("fuzz", nonce, amount));
        bytes memory signature = _sign(commitHash, amount, nonce, oracleKey);
        escrow.releaseMilestone(commitHash, amount, nonce, signature);
        uint256 vaultBefore = usdc.balanceOf(vault);

        vm.expectRevert(StoaProjectEscrow.Replay.selector);
        escrow.releaseMilestone(commitHash, amount, nonce, signature);
        assertEq(usdc.balanceOf(vault), vaultBefore);
    }

    function testFuzz_unauthorizedSignerCannotRelease(uint256 evilKey, uint96 rawAmount) public {
        uint256 curveOrder = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
        evilKey = bound(evilKey, 1, curveOrder - 1);
        vm.assume(evilKey != oracleKey);
        vm.assume(vm.addr(evilKey) != oracle);

        _deposit(donor, TEN_USDC);
        uint256 amount = bound(uint256(rawAmount), 1, TEN_USDC / 2);
        bytes32 commitHash = keccak256("unauth");
        uint256 beforeBalance = escrow.projectBalance();
        bytes memory signature = _sign(commitHash, amount, 1, evilKey);

        vm.expectRevert(StoaProjectEscrow.BadSignature.selector);
        escrow.releaseMilestone(commitHash, amount, 1, signature);
        assertEq(escrow.projectBalance(), beforeBalance);
        assertEq(usdc.balanceOf(vault), 0);
    }

    function test_strangerCannotHaltPauseOrRotateOracle() public {
        address stranger = makeAddr("stranger");
        vm.startPrank(stranger);
        vm.expectRevert(StoaProjectEscrow.NotOracle.selector);
        escrow.halt(address(0));
        vm.expectRevert(StoaProjectEscrow.NotOracle.selector);
        escrow.pause();
        vm.expectRevert(StoaProjectEscrow.NotOracle.selector);
        escrow.unpause();
        vm.expectRevert(StoaProjectEscrow.NotOracle.selector);
        escrow.setOracle(stranger);
        vm.stopPrank();
        assertFalse(escrow.halted());
        assertFalse(escrow.paused());
        assertEq(escrow.oracle(), oracle);
    }

    function test_pauseFreezesDepositsAndReleasesUntilUnpaused() public {
        _deposit(donor, TEN_USDC);
        vm.prank(oracle);
        escrow.pause();

        usdc.mint(donor, 1);
        vm.startPrank(donor);
        usdc.approve(address(escrow), 1);
        vm.expectRevert(StoaProjectEscrow.PausedProject.selector);
        escrow.deposit(1);
        vm.stopPrank();

        bytes32 commitHash = keccak256("paused");
        bytes memory signature = _sign(commitHash, 1, 1, oracleKey);
        vm.expectRevert(StoaProjectEscrow.PausedProject.selector);
        escrow.releaseMilestone(commitHash, 1, 1, signature);

        vm.prank(oracle);
        escrow.unpause();
        escrow.releaseMilestone(commitHash, 1, 1, _sign(commitHash, 1, 1, oracleKey));
        assertEq(usdc.balanceOf(vault), 1);
    }

    function test_haltCascadesToSuccessorOrDisciplinePool() public {
        _deposit(donor, TEN_USDC);
        vm.expectRevert(StoaProjectEscrow.NotHalted.selector);
        escrow.cascade();

        address successor = makeAddr("successor");
        vm.prank(oracle);
        escrow.halt(successor);
        uint256 held = escrow.projectBalance();
        escrow.cascade();
        assertEq(escrow.projectBalance(), 0);
        assertEq(usdc.balanceOf(successor), held);

        vm.prank(oracle);
        vm.expectRevert(StoaProjectEscrow.AlreadyHalted.selector);
        escrow.halt(address(0));
    }

    function test_haltWithNoSuccessorRoutesToDisciplinePool() public {
        _deposit(donor, 10_000);
        uint256 disciplineBefore = usdc.balanceOf(discipline);
        vm.prank(oracle);
        escrow.halt(address(0));
        uint256 held = escrow.projectBalance();
        escrow.cascade();
        assertEq(usdc.balanceOf(discipline) - disciplineBefore, held);
    }

    function test_haltRejectsEscrowAndPayoutVaultAsSuccessor() public {
        vm.startPrank(oracle);
        vm.expectRevert(StoaProjectEscrow.BadSuccessor.selector);
        escrow.halt(address(escrow));
        vm.expectRevert(StoaProjectEscrow.BadSuccessor.selector);
        escrow.halt(vault);
        vm.stopPrank();
    }

    function test_haltedProjectRejectsDepositEvenAfterUnpause() public {
        vm.startPrank(oracle);
        escrow.pause();
        escrow.halt(address(0));
        escrow.unpause();
        vm.stopPrank();

        usdc.mint(donor, TEN_USDC);
        vm.startPrank(donor);
        usdc.approve(address(escrow), TEN_USDC);
        vm.expectRevert(StoaProjectEscrow.HaltedProject.selector);
        escrow.deposit(TEN_USDC);
        vm.stopPrank();
    }

    function test_signatureIsBoundToContractAndChain() public {
        _deposit(donor, TEN_USDC);
        bytes32 commitHash = keccak256("bound");
        bytes memory signature = _sign(commitHash, 100, 3, oracleKey);

        StoaProjectEscrow other = new StoaProjectEscrow(address(usdc), treasury, discipline, vault, oracle);
        usdc.mint(donor, TEN_USDC);
        vm.startPrank(donor);
        usdc.approve(address(other), TEN_USDC);
        other.deposit(TEN_USDC);
        vm.stopPrank();
        vm.expectRevert(StoaProjectEscrow.BadSignature.selector);
        other.releaseMilestone(commitHash, 100, 3, signature);

        vm.chainId(84_532);
        vm.expectRevert(StoaProjectEscrow.BadSignature.selector);
        escrow.releaseMilestone(commitHash, 100, 3, signature);
    }

    function test_highSSignatureIsRejected() public {
        _deposit(donor, TEN_USDC);
        bytes32 commitHash = keccak256("malleable");
        bytes32 digest = escrow.hashMilestone(commitHash, 100, 4);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(oracleKey, digest);
        uint256 curveOrder = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
        bytes32 highS = bytes32(curveOrder - uint256(s));
        uint8 flipped = v == 27 ? 28 : 27;

        vm.expectRevert(StoaProjectEscrow.BadSignature.selector);
        escrow.releaseMilestone(commitHash, 100, 4, abi.encodePacked(r, highS, flipped));
        assertEq(usdc.balanceOf(vault), 0);
    }

    function test_reentrancyOnDepositIsRejected() public {
        ReentrantUSDC evil = new ReentrantUSDC();
        StoaProjectEscrow trap = new StoaProjectEscrow(address(evil), treasury, discipline, vault, oracle);
        evil.setTarget(address(trap));
        evil.mint(donor, 100);
        vm.startPrank(donor);
        evil.approve(address(trap), 100);
        // The inner deposit hits the guard. The failed token call surfaces as TransferFailed.
        vm.expectRevert(StoaProjectEscrow.TransferFailed.selector);
        trap.deposit(50);
        vm.stopPrank();
        assertEq(trap.projectBalance(), 0);
    }

    function test_silentTokenReturnIsAccepted() public {
        SilentUSDC silent = new SilentUSDC();
        StoaProjectEscrow quiet = new StoaProjectEscrow(address(silent), treasury, discipline, vault, oracle);
        silent.mint(donor, 10_000);
        vm.startPrank(donor);
        silent.approve(address(quiet), 10_000);
        quiet.deposit(10_000);
        vm.stopPrank();
        (uint256 projectShare,,) = quiet.previewSplit(10_000);
        assertEq(quiet.projectBalance(), projectShare);
        assertEq(silent.balanceOf(address(quiet)), projectShare);
    }

    function test_constructorRejectsZeroAddresses() public {
        vm.expectRevert(StoaProjectEscrow.ZeroAddress.selector);
        new StoaProjectEscrow(address(0), treasury, discipline, vault, oracle);
        vm.expectRevert(StoaProjectEscrow.ZeroAddress.selector);
        new StoaProjectEscrow(address(usdc), address(0), discipline, vault, oracle);
    }

    function test_emptyDepositAndOverReleaseRevert() public {
        vm.expectRevert(StoaProjectEscrow.ZeroAmount.selector);
        escrow.deposit(0);
        bytes memory signature = _sign(keccak256("x"), 1, 1, oracleKey);
        vm.expectRevert(StoaProjectEscrow.InsufficientBalance.selector);
        escrow.releaseMilestone(keccak256("x"), 1, 1, signature);
    }

    function test_deployGuardRefusesMainnet() public {
        DeployGuardHarness harness = new DeployGuardHarness();
        harness.check(84_532);
        harness.check(31_337);
        vm.expectRevert(abi.encodeWithSelector(DeployGuard.WrongNetwork.selector, 8453));
        harness.check(8453);
        vm.expectRevert(abi.encodeWithSelector(DeployGuard.WrongNetwork.selector, 1));
        harness.check(1);
    }

    function test_directEtherIsRejected() public {
        (bool ok,) = address(escrow).call{value: 1 ether}("");
        assertFalse(ok);
    }

    function test_haltedBeforePausedWhenBothAreSet() public {
        _deposit(donor, TEN_USDC);
        vm.startPrank(oracle);
        escrow.pause();
        escrow.halt(discipline);
        vm.stopPrank();

        bytes32 commitHash = keccak256("halted-and-paused");
        bytes memory signature = _sign(commitHash, 1_000_000, 11, oracleKey);
        vm.expectRevert(StoaProjectEscrow.HaltedProject.selector);
        escrow.releaseMilestone(commitHash, 1_000_000, 11, signature);

        usdc.mint(donor, TEN_USDC);
        vm.startPrank(donor);
        usdc.approve(address(escrow), TEN_USDC);
        vm.expectRevert(StoaProjectEscrow.HaltedProject.selector);
        escrow.deposit(TEN_USDC);
        vm.stopPrank();
        assertEq(usdc.balanceOf(vault), 0);
    }

    function test_domainSeparatorFollowsChainId() public {
        bytes32 commitHash = keccak256("chain-id");
        uint256 amount = 1_000_000;
        uint256 nonce = 12;
        bytes32 original = escrow.hashMilestone(commitHash, amount, nonce);
        assertEq(escrow.hashMilestone(commitHash, amount, nonce), original);

        _deposit(donor, TEN_USDC);
        bytes memory stale = _sign(commitHash, amount, nonce, oracleKey);

        // Literals, not a saved block.chainid. The compiler treats chainid as
        // invariant, so a local copy is rewritten after vm.chainId.
        vm.chainId(84532);
        assertTrue(escrow.hashMilestone(commitHash, amount, nonce) != original);
        vm.expectRevert(StoaProjectEscrow.BadSignature.selector);
        escrow.releaseMilestone(commitHash, amount, nonce, stale);

        bytes memory fresh = _sign(commitHash, amount, nonce, oracleKey);
        escrow.releaseMilestone(commitHash, amount, nonce, fresh);
        assertEq(usdc.balanceOf(vault), amount);

        vm.chainId(31337);
        assertEq(escrow.hashMilestone(commitHash, amount, nonce), original);
    }
}
