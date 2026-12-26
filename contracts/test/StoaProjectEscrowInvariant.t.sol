// contracts/test/StoaProjectEscrowInvariant.t.sol
// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Vm} from "forge-std/Vm.sol";
import {StoaProjectEscrow} from "../src/StoaProjectEscrow.sol";
import {MockUSDC} from "./mocks/MockUSDC.sol";

contract EscrowHandler {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    StoaProjectEscrow public immutable escrow;
    MockUSDC public immutable token;
    address public immutable oracle;
    uint256 private immutable oracleKey;

    uint256 public deposited;
    uint256 public projectShares;
    uint256 public disciplineShares;
    uint256 public treasuryShares;
    uint256 public released;
    uint256 public cascaded;

    constructor(StoaProjectEscrow escrow_, MockUSDC token_, address oracle_, uint256 oracleKey_) {
        escrow = escrow_;
        token = token_;
        oracle = oracle_;
        oracleKey = oracleKey_;
    }

    function deposit(uint96 raw) external {
        uint256 amount = (uint256(raw) % 1_000_000_000_000) + 1;
        token.mint(address(this), amount);
        token.approve(address(escrow), amount);
        try escrow.deposit(amount) {
            (uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare) = escrow.previewSplit(amount);
            deposited += amount;
            projectShares += projectShare;
            disciplineShares += disciplineShare;
            treasuryShares += treasuryShare;
        } catch {}
    }

    function releaseValid(uint96 raw, uint256 nonce) external {
        uint256 balance = escrow.projectBalance();
        if (balance == 0 || escrow.paused() || escrow.halted()) return;
        uint256 amount = (uint256(raw) % balance) + 1;
        if (amount > balance) amount = balance;
        bytes32 commitHash = keccak256(abi.encode("inv", nonce, raw, deposited));
        if (escrow.usedNonces(nonce) || escrow.usedCommits(commitHash)) return;
        bytes32 digest = escrow.hashMilestone(commitHash, amount, nonce);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(oracleKey, digest);
        try escrow.releaseMilestone(commitHash, amount, nonce, abi.encodePacked(r, s, v)) {
            released += amount;
        } catch {}
    }

    function releaseBogus(uint96 raw, uint256 nonce) external {
        uint256 amount = uint256(raw) + 1;
        try escrow.releaseMilestone(keccak256(abi.encode("bogus", nonce)), amount, nonce, hex"") {} catch {}
    }

    function setPause(bool next) external {
        vm.prank(oracle);
        if (next) escrow.pause();
        else escrow.unpause();
    }

    function haltAndCascade() external {
        if (!escrow.halted()) {
            vm.prank(oracle);
            escrow.halt(address(0));
        }
        uint256 remaining = escrow.projectBalance();
        if (remaining == 0) return;
        try escrow.cascade() {
            cascaded += remaining;
        } catch {}
    }
}

contract StoaProjectEscrowInvariantTest is StdInvariant, Test {
    MockUSDC internal token;
    StoaProjectEscrow internal escrow;
    EscrowHandler internal handler;
    address internal treasury;
    address internal discipline;
    address internal vault;

    function setUp() public {
        uint256 oracleKey = 0xBEEF;
        address oracle = vm.addr(oracleKey);
        treasury = makeAddr("treasury");
        discipline = makeAddr("discipline");
        vault = makeAddr("vault");
        token = new MockUSDC();
        escrow = new StoaProjectEscrow(address(token), treasury, discipline, vault, oracle);
        handler = new EscrowHandler(escrow, token, oracle, oracleKey);

        bytes4[] memory selectors = new bytes4[](5);
        selectors[0] = handler.deposit.selector;
        selectors[1] = handler.releaseValid.selector;
        selectors[2] = handler.releaseBogus.selector;
        selectors[3] = handler.setPause.selector;
        selectors[4] = handler.haltAndCascade.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
        targetContract(address(handler));
    }

    function invariant_splitAndBalancesStayExact() public view {
        assertEq(handler.projectShares() + handler.disciplineShares() + handler.treasuryShares(), handler.deposited());
        assertEq(token.balanceOf(address(escrow)), escrow.projectBalance());
        assertEq(token.balanceOf(discipline), handler.disciplineShares() + handler.cascaded());
        assertEq(token.balanceOf(treasury), handler.treasuryShares());
        assertEq(token.balanceOf(vault), handler.released());
        assertEq(escrow.projectBalance() + handler.released() + handler.cascaded(), handler.projectShares());
    }

    function invariant_unauthorizedGhostDoesNotMoveVault() public view {
        assertLe(handler.released(), handler.projectShares());
        assertLe(token.balanceOf(vault), handler.deposited());
    }
}
