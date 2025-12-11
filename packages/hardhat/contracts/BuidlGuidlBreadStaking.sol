//SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title BuidlGuidlBreadStaking
 * @notice Staking contract for BGBRD tokens with tiered boost multipliers
 * @dev Users stake BGBRD to receive boosted daily bread distributions (calculated off-chain)
 */
contract BuidlGuidlBreadStaking {
    // Events
    event Staked(address indexed user, uint256 amount, uint256 newTotal);
    event WithdrawalInitiated(address indexed user, uint256 amount, uint256 availableAt);
    event WithdrawalCancelled(address indexed user, uint256 amount);
    event WithdrawalCompleted(address indexed user, uint256 amount);

    // Errors
    error CannotStakeZero();
    error CannotSetZeroAddress();
    error InsufficientStake();
    error NoWithdrawalPending();
    error WithdrawalNotReady();
    error WithdrawalAlreadyPending();
    error TransferFailed();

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

    /// @param breadToken_ Address of the BGBRD token contract
    constructor(address breadToken_) {
        if (breadToken_ == address(0)) revert CannotSetZeroAddress();
        breadToken = IERC20(breadToken_);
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

