//SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title BuidlGuidlBreadStaking
 * @notice Staking contract for BGBRD tokens with tiered boost multipliers and slashing mechanism
 * @dev Users stake BGBRD to receive boosted daily bread distributions (calculated off-chain)
 * @dev Includes slashing mechanism for bad actors
 */
contract BuidlGuidlBreadStaking {
    // Events
    event Staked(address indexed user, uint256 amount, uint256 newTotal);
    event WithdrawalInitiated(address indexed user, uint256 amount, uint256 availableAt);
    event WithdrawalCancelled(address indexed user, uint256 amount);
    event WithdrawalCompleted(address indexed user, uint256 amount);
    event Slashed(address indexed user, uint256 amount, address indexed slasher, uint256 remainingStake);
    event SlasherTransferred(address indexed previousSlasher, address indexed newSlasher);

    // Errors
    error CannotStakeZero();
    error CannotSetZeroAddress();
    error InsufficientStake();
    error NoWithdrawalPending();
    error WithdrawalNotReady();
    error WithdrawalAlreadyPending();
    error TransferFailed();
    error InsufficientStakeToSlash();
    error InvalidSlashPercentage();
    error OnlySlasher();

    // Enums
    enum Tier {
        None,      // 0-199 BGBRD: 1.00x
        Silver,    // 200-499 BGBRD: 1.25x
        Gold,      // 500-999 BGBRD: 1.40x
        Diamond,   // 1,000-1,999 BGBRD: 1.60x
        Legend     // 2,000+ BGBRD: 2.00x
    }

    // Structs
    struct StakeInfo {
        uint256 amount;
        uint256 stakedAt;
    }

    struct WithdrawalRequest {
        uint256 amount;
        uint256 availableAt;
    }

    /// @notice Address that can slash stakes and transfer slasher role
    address public slasher;

    /// @notice The BGBRD token contract
    IERC20 public immutable breadToken;

    /// @notice Delay period before withdrawal can be completed (24 hours)
    uint256 public constant WITHDRAWAL_DELAY = 24 hours;

    /// @notice Basis points for multiplier calculations (10000 = 1x)
    uint256 private constant BASIS_POINTS = 10000;

    /// @notice Tier thresholds in wei (with 18 decimals)
    uint256 private constant SILVER_THRESHOLD = 200 ether;
    uint256 private constant GOLD_THRESHOLD = 500 ether;
    uint256 private constant DIAMOND_THRESHOLD = 1000 ether;
    uint256 private constant LEGEND_THRESHOLD = 2000 ether;

    /// @notice Multipliers in basis points
    uint256 private constant NONE_MULTIPLIER = 10000;    // 1.00x
    uint256 private constant SILVER_MULTIPLIER = 12500;  // 1.25x
    uint256 private constant GOLD_MULTIPLIER = 14000;    // 1.40x
    uint256 private constant DIAMOND_MULTIPLIER = 16000; // 1.60x
    uint256 private constant LEGEND_MULTIPLIER = 20000;  // 2.00x

    /// @notice Mapping of user address to their stake info
    /// @dev StakeInfo contains: amount (uint256) - total BGBRD staked, stakedAt (uint256) - timestamp of first stake
    mapping(address => StakeInfo) public stakes;

    /// @notice Mapping of user address to their pending withdrawal request
    /// @dev WithdrawalRequest contains: amount (uint256) - BGBRD to withdraw, availableAt (uint256) - timestamp when withdrawal can be completed
    /// @dev Only one withdrawal can be pending at a time per user
    mapping(address => WithdrawalRequest) public withdrawalRequests;

    /// @notice Total amount of BGBRD staked in the contract
    uint256 public totalStaked;

    /// @notice Total amount of BGBRD that has been slashed (locked forever in contract)
    uint256 public totalSlashed;

    /// @param breadToken_ Address of the BGBRD token contract
    /// @param slasher_ Address that can slash stakes and transfer slasher role
    constructor(address breadToken_, address slasher_) {
        if (breadToken_ == address(0)) revert CannotSetZeroAddress();
        if (slasher_ == address(0)) revert CannotSetZeroAddress();
        breadToken = IERC20(breadToken_);
        slasher = slasher_;
    }

    /// @notice Modifier to restrict function access to only the slasher
    modifier onlySlasher() {
        if (msg.sender != slasher) revert OnlySlasher();
        _;
    }

    /// @notice Stake BGBRD tokens to receive boost multiplier
    /// @param amount Amount of BGBRD to stake (in wei)
    /// @dev User must approve this contract to spend their BGBRD first
    function stake(uint256 amount) external {
        if (amount == 0) revert CannotStakeZero();
        
        // Transfer tokens from user to this contract
        bool success = breadToken.transferFrom(msg.sender, address(this), amount);
        if (!success) revert TransferFailed();

        // Update stake info
        StakeInfo storage userStake = stakes[msg.sender];
        if (userStake.amount == 0) {
            userStake.stakedAt = block.timestamp;
        }
        userStake.amount += amount;

        // Update total staked
        totalStaked += amount;

        emit Staked(msg.sender, amount, userStake.amount);
    }

    /// @notice Initiate withdrawal of staked tokens (starts 24-hour delay)
    /// @param amount Amount of BGBRD to withdraw
    /// @dev Must wait 24 hours before calling completeWithdrawal
    function initiateWithdrawal(uint256 amount) external {
        StakeInfo storage userStake = stakes[msg.sender];
        
        if (amount == 0) revert CannotStakeZero();
        if (userStake.amount < amount) revert InsufficientStake();
        if (withdrawalRequests[msg.sender].amount > 0) revert WithdrawalAlreadyPending();

        // Create withdrawal request
        uint256 availableAt = block.timestamp + WITHDRAWAL_DELAY;
        withdrawalRequests[msg.sender] = WithdrawalRequest({
            amount: amount,
            availableAt: availableAt
        });

        emit WithdrawalInitiated(msg.sender, amount, availableAt);
    }

    /// @notice Cancel a pending withdrawal request
    /// @dev Allows user to cancel if they change their mind
    function cancelWithdrawal() external {
        WithdrawalRequest storage request = withdrawalRequests[msg.sender];
        if (request.amount == 0) revert NoWithdrawalPending();

        uint256 amount = request.amount;
        delete withdrawalRequests[msg.sender];

        emit WithdrawalCancelled(msg.sender, amount);
    }

    /// @notice Complete withdrawal after 24-hour delay
    /// @dev Can only be called after the withdrawal delay has passed
    function completeWithdrawal() external {
        WithdrawalRequest storage request = withdrawalRequests[msg.sender];
        
        if (request.amount == 0) revert NoWithdrawalPending();
        if (block.timestamp < request.availableAt) revert WithdrawalNotReady();

        uint256 amount = request.amount;
        StakeInfo storage userStake = stakes[msg.sender];

        // Update stake info
        userStake.amount -= amount;
        if (userStake.amount == 0) {
            delete stakes[msg.sender];
        }

        // Update total staked
        totalStaked -= amount;

        // Clear withdrawal request
        delete withdrawalRequests[msg.sender];

        // Transfer tokens back to user
        bool success = breadToken.transfer(msg.sender, amount);
        if (!success) revert TransferFailed();

        emit WithdrawalCompleted(msg.sender, amount);
    }

    /// @notice Slash a user's stake by a specific amount
    /// @param user Address of the user to slash
    /// @param amount Amount to slash in wei
    /// @dev Only callable by the slasher address
    /// @dev Automatically cancels any pending withdrawal for the user
    /// @dev Slashed tokens remain locked in the contract permanently (effectively burned)
    function slash(address user, uint256 amount) external onlySlasher {
        StakeInfo storage userStake = stakes[user];
        
        if (amount == 0) revert CannotStakeZero();
        if (userStake.amount < amount) revert InsufficientStakeToSlash();

        // Cancel pending withdrawal if one exists
        WithdrawalRequest storage request = withdrawalRequests[user];
        if (request.amount > 0) {
            uint256 cancelledAmount = request.amount;
            delete withdrawalRequests[user];
            emit WithdrawalCancelled(user, cancelledAmount);
        }

        // Update stake info
        userStake.amount -= amount;
        uint256 remainingStake = userStake.amount;
        
        if (userStake.amount == 0) {
            delete stakes[user];
        }

        // Update total staked and total slashed
        totalStaked -= amount;
        totalSlashed += amount;

        // Slashed tokens remain locked in contract (no transfer needed)
        // They cannot be withdrawn and are effectively removed from circulation

        emit Slashed(user, amount, msg.sender, remainingStake);
    }

    /// @notice Slash a user's stake by a percentage (in basis points)
    /// @param user Address of the user to slash
    /// @param basisPoints Percentage to slash (10000 = 100%, 5000 = 50%, etc.)
    /// @dev Only callable by the slasher address
    /// @dev Convenience function that calculates amount based on percentage
    /// @dev Automatically cancels any pending withdrawal for the user
    /// @dev Slashed tokens remain locked in the contract permanently (effectively burned)
    function slashPercentage(address user, uint256 basisPoints) external onlySlasher {
        if (basisPoints == 0 || basisPoints > BASIS_POINTS) revert InvalidSlashPercentage();
        
        StakeInfo storage userStake = stakes[user];
        uint256 amount = (userStake.amount * basisPoints) / BASIS_POINTS;
        
        if (amount == 0) revert CannotStakeZero();
        if (userStake.amount < amount) revert InsufficientStakeToSlash();

        // Cancel pending withdrawal if one exists
        WithdrawalRequest storage request = withdrawalRequests[user];
        if (request.amount > 0) {
            uint256 cancelledAmount = request.amount;
            delete withdrawalRequests[user];
            emit WithdrawalCancelled(user, cancelledAmount);
        }

        // Update stake info
        userStake.amount -= amount;
        uint256 remainingStake = userStake.amount;
        
        if (userStake.amount == 0) {
            delete stakes[user];
        }

        // Update total staked and total slashed
        totalStaked -= amount;
        totalSlashed += amount;

        // Slashed tokens remain locked in contract (no transfer needed)
        // They cannot be withdrawn and are effectively removed from circulation

        emit Slashed(user, amount, msg.sender, remainingStake);
    }

    /// @notice Transfer slasher role to a new address
    /// @param newSlasher Address of the new slasher
    /// @dev Only callable by the current slasher
    /// @dev Cannot transfer to zero address (would permanently disable slashing)
    function transferSlasher(address newSlasher) external onlySlasher {
        if (newSlasher == address(0)) revert CannotSetZeroAddress();
        address previousSlasher = slasher;
        slasher = newSlasher;
        emit SlasherTransferred(previousSlasher, newSlasher);
    }

    /// @notice Check if a user can be slashed for a specific amount
    /// @param user Address of the user
    /// @param amount Amount to check
    /// @return Whether the slash would succeed
    /// @dev Useful for off-chain validation before submitting slash transaction
    function canSlash(address user, uint256 amount) external view returns (bool) {
        if (amount == 0) return false;
        return stakes[user].amount >= amount;
    }

    /// @notice Get the tier for a given stake amount
    /// @param amount Stake amount in wei
    /// @return The tier enum value
    function getTier(uint256 amount) public pure returns (Tier) {
        if (amount >= LEGEND_THRESHOLD) return Tier.Legend;
        if (amount >= DIAMOND_THRESHOLD) return Tier.Diamond;
        if (amount >= GOLD_THRESHOLD) return Tier.Gold;
        if (amount >= SILVER_THRESHOLD) return Tier.Silver;
        return Tier.None;
    }

    /// @notice Get the boost multiplier in basis points for a given stake amount
    /// @param amount Stake amount in wei
    /// @return Boost multiplier in basis points (10000 = 1x, 20000 = 2x)
    function getMultiplierForAmount(uint256 amount) public pure returns (uint256) {
        Tier tier = getTier(amount);
        
        if (tier == Tier.Legend) return LEGEND_MULTIPLIER;
        if (tier == Tier.Diamond) return DIAMOND_MULTIPLIER;
        if (tier == Tier.Gold) return GOLD_MULTIPLIER;
        if (tier == Tier.Silver) return SILVER_MULTIPLIER;
        return NONE_MULTIPLIER;
    }

    /// @notice Get the boost multiplier for a specific user
    /// @param user Address of the user
    /// @return Boost multiplier in basis points (10000 = 1x, 20000 = 2x)
    function getBoostMultiplier(address user) external view returns (uint256) {
        return getMultiplierForAmount(stakes[user].amount);
    }

    /// @notice Get stake info for a user
    /// @param user Address of the user
    /// @return amount Amount staked
    /// @return stakedAt Timestamp when first staked
    /// @return tier Current tier
    /// @return multiplier Current boost multiplier in basis points
    function getStakeInfo(address user) external view returns (
        uint256 amount,
        uint256 stakedAt,
        Tier tier,
        uint256 multiplier
    ) {
        StakeInfo memory userStake = stakes[user];
        amount = userStake.amount;
        stakedAt = userStake.stakedAt;
        tier = getTier(amount);
        multiplier = getMultiplierForAmount(amount);
    }

    /// @notice Get withdrawal request info for a user
    /// @param user Address of the user
    /// @return amount Amount pending withdrawal
    /// @return availableAt Timestamp when withdrawal becomes available
    /// @return isReady Whether withdrawal can be completed now
    function getWithdrawalInfo(address user) external view returns (
        uint256 amount,
        uint256 availableAt,
        bool isReady
    ) {
        WithdrawalRequest memory request = withdrawalRequests[user];
        amount = request.amount;
        availableAt = request.availableAt;
        isReady = request.amount > 0 && block.timestamp >= request.availableAt;
    }

    /// @notice Batch query boost multipliers for multiple users
    /// @param users Array of user addresses
    /// @return multipliers Array of boost multipliers in basis points
    /// @dev Gas-efficient way for off-chain code to query multiple users at once
    function getBatchBoostMultipliers(address[] calldata users) 
        external 
        view 
        returns (uint256[] memory multipliers) 
    {
        multipliers = new uint256[](users.length);
        for (uint256 i = 0; i < users.length; i++) {
            multipliers[i] = getMultiplierForAmount(stakes[users[i]].amount);
        }
    }

    /// @notice Get the remaining time until withdrawal is available
    /// @param user Address of the user
    /// @return Seconds remaining (0 if ready or no pending withdrawal)
    function getRemainingWithdrawalTime(address user) external view returns (uint256) {
        WithdrawalRequest memory request = withdrawalRequests[user];
        if (request.amount == 0) return 0;
        if (block.timestamp >= request.availableAt) return 0;
        return request.availableAt - block.timestamp;
    }
}

