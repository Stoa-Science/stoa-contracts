// contracts/src/StoaProjectEscrow.sol
// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.28;

/// @notice Minimal ERC-20 surface for native USDC. Stoa does not issue a token.
interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// @title StoaProjectEscrow
/// @notice Holds USDC for one project. A deposit splits 90% to the project, 5% to the
///         discipline grant pool, and 5% to the operations treasury.
///         Integer dust stays in the treasury share so the three shares sum to the
///         amount actually received. Researchers never call this contract.
contract StoaProjectEscrow {
    uint256 public constant PROJECT_BPS = 9_000;
    uint256 public constant DISCIPLINE_BPS = 500;
    uint256 public constant BPS = 10_000;
    uint256 private constant _UNLOCKED = 1;
    uint256 private constant _LOCKED = 2;
    uint256 private constant _SECP256K1_HALF_N = 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    bytes32 private constant _DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant _MILESTONE_TYPEHASH =
        keccak256("Milestone(bytes32 commitHash,uint256 amount,uint256 nonce)");
    bytes32 private constant _NAME_HASH = keccak256("StoaProjectEscrow");
    bytes32 private constant _VERSION_HASH = keccak256("1");

    IERC20 public immutable usdc;
    address public immutable treasury;
    address public immutable disciplinePool;
    address public immutable payoutVault;
    uint256 private immutable _cachedChainId;
    bytes32 private immutable _cachedDomainSeparator;
    address public oracle;

    uint256 public projectBalance;
    bool public halted;
    bool public paused;
    address public successor;
    mapping(uint256 nonce => bool used) public usedNonces;
    mapping(bytes32 commitHash => bool used) public usedCommits;
    uint256 private _guard = _UNLOCKED;

    error ZeroAmount();
    error ZeroAddress();
    error TransferFailed();
    error HaltedProject();
    error PausedProject();
    error NotHalted();
    error AlreadyHalted();
    error NotOracle();
    error BadSignature();
    error BadSuccessor();
    error Replay();
    error CommitUsed();
    error InsufficientBalance();
    error Reentrancy();

    event Deposited(
        address indexed from, uint256 amount, uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare
    );
    event MilestoneReleased(bytes32 indexed commitHash, uint256 amount, uint256 nonce);
    event Halted(address indexed successor);
    event Cascaded(address indexed to, uint256 amount);
    event PauseUpdated(bool paused);
    event OracleUpdated(address indexed oracle);

    modifier nonReentrant() {
        if (_guard != _UNLOCKED) revert Reentrancy();
        _guard = _LOCKED;
        _;
        _guard = _UNLOCKED;
    }

    modifier onlyOracle() {
        if (msg.sender != oracle) revert NotOracle();
        _;
    }

    constructor(address usdc_, address treasury_, address disciplinePool_, address payoutVault_, address oracle_) {
        if (
            usdc_ == address(0) || treasury_ == address(0) || disciplinePool_ == address(0)
                || payoutVault_ == address(0) || oracle_ == address(0)
        ) revert ZeroAddress();
        usdc = IERC20(usdc_);
        treasury = treasury_;
        disciplinePool = disciplinePool_;
        payoutVault = payoutVault_;
        oracle = oracle_;
        _cachedChainId = block.chainid;
        _cachedDomainSeparator = _buildDomainSeparator();
    }

    function _buildDomainSeparator() private view returns (bytes32) {
        return keccak256(abi.encode(_DOMAIN_TYPEHASH, _NAME_HASH, _VERSION_HASH, block.chainid, address(this)));
    }

    function _domainSeparator() private view returns (bytes32) {
        if (block.chainid == _cachedChainId) return _cachedDomainSeparator;
        return _buildDomainSeparator();
    }

    /// @notice Split `amount` into project, discipline, and treasury shares.
    ///         The remainder from rounding down the 90% and 5% shares is added to the treasury
    ///         share so the three values sum to `amount`.
    function previewSplit(uint256 amount)
        public
        pure
        returns (uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare)
    {
        if (amount == 0) revert ZeroAmount();
        projectShare = (amount * PROJECT_BPS) / BPS;
        disciplineShare = (amount * DISCIPLINE_BPS) / BPS;
        treasuryShare = amount - projectShare - disciplineShare;
    }

    /// @notice EIP-712 digest a milestone oracle signs. Bound to this contract and chain.
    function hashMilestone(bytes32 commitHash, uint256 amount, uint256 nonce) public view returns (bytes32) {
        bytes32 structHash = keccak256(abi.encode(_MILESTONE_TYPEHASH, commitHash, amount, nonce));
        return keccak256(abi.encodePacked("\x19\x01", _domainSeparator(), structHash));
    }

    /// @notice Pull USDC and split it. The project share stays here. The other shares are forwarded.
    function deposit(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        if (halted) revert HaltedProject();
        if (paused) revert PausedProject();

        uint256 beforeBalance = _balance();
        _pull(msg.sender, amount);
        uint256 received = _balance() - beforeBalance;
        if (received == 0) revert ZeroAmount();

        (uint256 projectShare, uint256 disciplineShare, uint256 treasuryShare) = previewSplit(received);
        projectBalance += projectShare;
        _push(disciplinePool, disciplineShare);
        _push(treasury, treasuryShare);
        emit Deposited(msg.sender, received, projectShare, disciplineShare, treasuryShare);
    }

    /// @notice Oracle-signed drip to the payout vault after a milestone revision.
    ///         The vault is liquidated to a bank transfer off chain. Anyone may submit a valid signature.
    function releaseMilestone(bytes32 commitHash, uint256 amount, uint256 nonce, bytes calldata signature)
        external
        nonReentrant
    {
        if (halted) revert HaltedProject();
        if (paused) revert PausedProject();
        if (commitHash == bytes32(0) || amount == 0) revert ZeroAmount();
        if (amount > projectBalance) revert InsufficientBalance();
        if (usedNonces[nonce]) revert Replay();
        if (usedCommits[commitHash]) revert CommitUsed();
        if (_recover(hashMilestone(commitHash, amount, nonce), signature) != oracle) revert BadSignature();

        usedNonces[nonce] = true;
        usedCommits[commitHash] = true;
        projectBalance -= amount;
        _push(payoutVault, amount);
        emit MilestoneReleased(commitHash, amount, nonce);
    }

    /// @notice Reversible freeze. Deposits and milestone releases stop. Cascade stays available after a halt.
    function pause() external onlyOracle nonReentrant {
        if (paused) return;
        paused = true;
        emit PauseUpdated(true);
    }

    function unpause() external onlyOracle nonReentrant {
        if (!paused) return;
        paused = false;
        emit PauseUpdated(false);
    }

    /// @notice Confirmed fraud freeze. Unspent funds can then move to `successor_` or the discipline pool.
    function halt(address successor_) external onlyOracle nonReentrant {
        if (halted) revert AlreadyHalted();
        if (successor_ == address(this) || successor_ == payoutVault) revert BadSuccessor();
        halted = true;
        successor = successor_;
        emit Halted(successor_);
    }

    /// @notice After a halt, move the unspent project balance to the successor, or the discipline pool.
    function cascade() external nonReentrant {
        if (!halted) revert NotHalted();
        uint256 amount = projectBalance;
        if (amount == 0) revert ZeroAmount();
        projectBalance = 0;
        address to = successor == address(0) ? disciplinePool : successor;
        _push(to, amount);
        emit Cascaded(to, amount);
    }

    function setOracle(address next) external onlyOracle nonReentrant {
        if (next == address(0) || next == address(this)) revert ZeroAddress();
        oracle = next;
        emit OracleUpdated(next);
    }

    function _balance() private view returns (uint256) {
        (bool ok, bytes memory ret) = address(usdc).staticcall(abi.encodeCall(IERC20.balanceOf, (address(this))));
        if (!ok || ret.length != 32) revert TransferFailed();
        return abi.decode(ret, (uint256));
    }

    function _pull(address from, uint256 amount) private {
        (bool ok, bytes memory ret) =
            address(usdc).call(abi.encodeCall(IERC20.transferFrom, (from, address(this), amount)));
        if (!ok || !_returnedTrue(ret)) revert TransferFailed();
    }

    function _push(address to, uint256 amount) private {
        if (amount == 0) return;
        (bool ok, bytes memory ret) = address(usdc).call(abi.encodeCall(IERC20.transfer, (to, amount)));
        if (!ok || !_returnedTrue(ret)) revert TransferFailed();
    }

    /// @dev Accept a boolean true or an empty success return (some stablecoin builds omit the bool).
    function _returnedTrue(bytes memory ret) private pure returns (bool) {
        if (ret.length == 0) return true;
        if (ret.length != 32) return false;
        return abi.decode(ret, (bool));
    }

    function _recover(bytes32 digest, bytes calldata signature) private pure returns (address) {
        if (signature.length != 65) revert BadSignature();
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }
        if (uint256(s) > _SECP256K1_HALF_N) revert BadSignature();
        if (v < 27) {
            if (v > 1) revert BadSignature();
            unchecked {
                v += 27;
            }
        }
        if (v != 27 && v != 28) revert BadSignature();
        address signer = ecrecover(digest, v, r, s);
        if (signer == address(0)) revert BadSignature();
        return signer;
    }
}
