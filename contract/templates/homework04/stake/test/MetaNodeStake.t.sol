// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {MetaNodeToken} from "../src/MetaNode.sol";
import {MetaNodeStake} from "../src/MetaNodeStake.sol";
import {TestERC20} from "../src/TestERC20.sol";

contract MetaNodeStakeV2 is MetaNodeStake {
    function implementationVersion() external pure returns (uint256) {
        return 2;
    }
}

/// @notice EOA-like caller is not enough to hit `_safeETHTransfer` return-data branches.
contract BoolFallbackUser {
    MetaNodeStake public immutable stake;
    bool public immutable ok;

    constructor(MetaNodeStake stake_, bool ok_) {
        stake = stake_;
        ok = ok_;
    }

    function deposit() external payable {
        stake.depositETH{value: msg.value}();
    }

    function unstake(uint256 amount) external {
        stake.unstake(0, amount);
    }

    function withdraw() external {
        stake.withdraw(0);
    }

    fallback(bytes calldata) external payable returns (bytes memory) {
        return abi.encode(ok);
    }
}

contract RevertingReceiver {
    MetaNodeStake public immutable stake;

    constructor(MetaNodeStake stake_) {
        stake = stake_;
    }

    function deposit() external payable {
        stake.depositETH{value: msg.value}();
    }

    function unstake(uint256 amount) external {
        stake.unstake(0, amount);
    }

    function withdraw() external {
        stake.withdraw(0);
    }

    receive() external payable {
        revert("no eth");
    }
}

contract MetaNodeStakeTest is Test {
    uint256 internal constant PER_BLOCK = 100 ether;
    uint256 internal constant LOCK = 10;

    MetaNodeToken internal token;
    MetaNodeStake internal stake;
    address internal user1;
    address internal user2;

    function setUp() public {
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        token = new MetaNodeToken();
        stake = _newStake(address(token), PER_BLOCK);
        token.transfer(address(stake), 1_000_000 ether);
        stake.addPool(address(0), 100, 0.01 ether, LOCK, false);
    }

    function test_initializeStoresConfigAndRoles() public view {
        assertEq(address(stake.MetaNode()), address(token));
        assertEq(stake.MetaNodePerBlock(), PER_BLOCK);
        assertEq(stake.endBlock(), stake.startBlock() + 100_000);
        assertTrue(stake.hasRole(stake.DEFAULT_ADMIN_ROLE(), address(this)));
        assertTrue(stake.hasRole(stake.ADMIN_ROLE(), address(this)));
        assertTrue(stake.hasRole(stake.UPGRADE_ROLE(), address(this)));
        assertEq(stake.poolLength(), 1);
    }

    function test_initializeRejectsBadWindow() public {
        MetaNodeStake impl = new MetaNodeStake();
        vm.expectRevert(bytes("invalid parameters"));
        new ERC1967Proxy(
            address(impl),
            abi.encodeCall(MetaNodeStake.initialize, (IERC20(address(token)), 10, 9, PER_BLOCK))
        );
        vm.expectRevert(bytes("invalid parameters"));
        new ERC1967Proxy(
            address(impl),
            abi.encodeCall(MetaNodeStake.initialize, (IERC20(address(token)), 1, 10, 0))
        );
    }

    function test_cannotInitializeTwice() public {
        vm.expectRevert();
        stake.initialize(IERC20(address(token)), 1, 2, 1);
    }

    function test_adminSettersAndPauses() public {
        MetaNodeToken next = new MetaNodeToken();
        stake.setMetaNode(IERC20(address(next)));
        assertEq(address(stake.MetaNode()), address(next));

        stake.pauseWithdraw();
        assertTrue(stake.withdrawPaused());
        vm.expectRevert(bytes("withdraw has been already paused"));
        stake.pauseWithdraw();
        stake.unpauseWithdraw();
        assertFalse(stake.withdrawPaused());
        vm.expectRevert(bytes("withdraw has been already unpaused"));
        stake.unpauseWithdraw();

        stake.pauseClaim();
        assertTrue(stake.claimPaused());
        vm.expectRevert(bytes("claim has been already paused"));
        stake.pauseClaim();
        stake.unpauseClaim();
        assertFalse(stake.claimPaused());
        vm.expectRevert(bytes("claim has been already unpaused"));
        stake.unpauseClaim();

        uint256 endBlock = stake.endBlock();
        stake.setStartBlock(endBlock);
        assertEq(stake.startBlock(), endBlock);
        vm.expectRevert(bytes("start block must be smaller than end block"));
        stake.setStartBlock(endBlock + 1);

        stake.setEndBlock(endBlock + 50);
        assertEq(stake.endBlock(), endBlock + 50);
        uint256 startBlock = stake.startBlock();
        vm.expectRevert(bytes("start block must be smaller than end block"));
        stake.setEndBlock(startBlock - 1);

        stake.setMetaNodePerBlock(7 ether);
        assertEq(stake.MetaNodePerBlock(), 7 ether);
        vm.expectRevert(bytes("invalid parameter"));
        stake.setMetaNodePerBlock(0);
    }

    function test_nonAdminCannotConfigure() public {
        vm.startPrank(user1);
        vm.expectRevert();
        stake.setMetaNode(IERC20(address(token)));
        vm.expectRevert();
        stake.addPool(address(1), 1, 0, 1, false);
        vm.expectRevert();
        stake.pauseWithdraw();
        vm.expectRevert();
        stake.setMetaNodePerBlock(1);
        vm.stopPrank();
    }

    function test_addPoolRules() public {
        MetaNodeStake fresh = _newStake(address(token), PER_BLOCK);
        vm.expectRevert(bytes("invalid staking token address"));
        fresh.addPool(address(token), 1, 0, LOCK, false);

        fresh.addPool(address(0), 1, 0, LOCK, false);
        vm.expectRevert(bytes("invalid staking token address"));
        fresh.addPool(address(0), 1, 0, LOCK, false);

        vm.expectRevert(bytes("invalid withdraw locked blocks"));
        fresh.addPool(address(token), 1, 0, 0, false);

        fresh.setEndBlock(block.number);
        vm.roll(block.number + 1);
        vm.expectRevert(bytes("Already ended"));
        fresh.addPool(address(token), 1, 0, LOCK, false);
    }

    function test_addPoolWithUpdateAndSetWeight() public {
        vm.roll(block.number + 5);
        TestERC20 erc20 = new TestERC20("Stake", "STK", 1_000 ether);
        stake.addPool(address(erc20), 50, 1 ether, LOCK, true);

        (,, uint256 lastReward,,,,) = stake.pool(0);
        assertEq(lastReward, block.number);
        assertEq(stake.poolLength(), 2);
        assertEq(stake.totalPoolWeight(), 150);

        vm.expectRevert(bytes("invalid pool weight"));
        stake.setPoolWeight(0, 0, false);

        stake.setPoolWeight(0, 20, true);
        assertEq(stake.totalPoolWeight(), 70);
        (, uint256 weight,,,,,) = stake.pool(0);
        assertEq(weight, 20);

        vm.expectRevert(bytes("invalid pid"));
        stake.updatePool(9, 1, 1);
    }

    function test_adminUpdatePoolInfo() public {
        stake.updatePool(0, 0.5 ether, 20);
        (,,,,, uint256 minDeposit, uint256 lock) = stake.pool(0);
        assertEq(minDeposit, 0.5 ether);
        assertEq(lock, 20);
    }

    function test_getMultiplierClampsAndOverflows() public {
        uint256 start = stake.startBlock();
        uint256 end = stake.endBlock();
        assertEq(stake.getMultiplier(start, start + 10), 10 * PER_BLOCK);
        assertEq(stake.getMultiplier(0, end + 1_000), (end - start) * PER_BLOCK);

        vm.expectRevert(bytes("invalid block"));
        stake.getMultiplier(start + 2, start + 1);

        vm.expectRevert(bytes("end block must be greater than start block"));
        stake.getMultiplier(0, 0);

        stake.setMetaNodePerBlock(type(uint256).max);
        vm.expectRevert(bytes("multiplier overflow"));
        stake.getMultiplier(start, start + 2);
    }

    function test_depositEthAndErc20Accounting() public {
        _depositEth(user1, 1 ether);
        _depositEth(user2, 3 ether);
        assertEq(stake.stakingBalance(0, user1), 1 ether);
        assertEq(stake.stakingBalance(0, user2), 3 ether);
        (,,,, uint256 supply,,) = stake.pool(0);
        assertEq(supply, 4 ether);
        assertEq(address(stake).balance, 4 ether);

        TestERC20 erc20 = new TestERC20("Stake", "STK", 100 ether);
        stake.addPool(address(erc20), 10, 1 ether, LOCK, false);
        erc20.transfer(user1, 10 ether);
        vm.startPrank(user1);
        erc20.approve(address(stake), type(uint256).max);
        vm.expectRevert(bytes("deposit not support ETH staking"));
        stake.deposit(0, 1 ether);
        vm.expectRevert(bytes("deposit amount is too small"));
        stake.deposit(1, 1 ether);
        stake.deposit(1, 1 ether + 1);
        vm.stopPrank();
        assertEq(stake.stakingBalance(1, user1), 1 ether + 1);

        vm.deal(user1, 1 ether);
        vm.prank(user1);
        vm.expectRevert(bytes("deposit amount is too small"));
        stake.depositETH{value: 0.001 ether}();

        vm.expectRevert(bytes("invalid pid"));
        stake.stakingBalance(9, user1);
    }

    function test_zeroEthDepositWhenMinIsZero() public {
        MetaNodeStake fresh = _newStake(address(token), PER_BLOCK);
        fresh.addPool(address(0), 1, 0, LOCK, false);
        vm.prank(user1);
        fresh.depositETH{value: 0}();
        assertEq(fresh.stakingBalance(0, user1), 0);
    }

    function test_rewardsSplitByStakeThenFollowRemaining() public {
        _depositEth(user1, 1 ether);
        _depositEth(user2, 1 ether);
        vm.roll(block.number + 10);

        assertEq(stake.pendingMetaNode(0, user1), 5 * PER_BLOCK);
        assertEq(stake.pendingMetaNode(0, user2), 5 * PER_BLOCK);

        vm.prank(user1);
        stake.unstake(0, 1 ether);

        vm.roll(block.number + 10);
        assertEq(stake.pendingMetaNode(0, user1), 5 * PER_BLOCK);
        assertEq(stake.pendingMetaNode(0, user2), 15 * PER_BLOCK);
        assertEq(stake.pendingMetaNodeByBlockNumber(0, user2, block.number), 15 * PER_BLOCK);
    }

    function test_twoPoolsSplitByWeight() public {
        MetaNodeStake fresh = _newStake(address(token), PER_BLOCK);
        token.transfer(address(fresh), 1_000_000 ether);
        fresh.addPool(address(0), 1, 0.01 ether, LOCK, false);
        TestERC20 erc20 = new TestERC20("Stake", "STK", 10 ether);
        fresh.addPool(address(erc20), 3, 1 ether, LOCK, false);

        vm.deal(user1, 2 ether);
        vm.prank(user1);
        fresh.depositETH{value: 1 ether}();

        erc20.transfer(user2, 2 ether);
        vm.startPrank(user2);
        erc20.approve(address(fresh), type(uint256).max);
        fresh.deposit(1, 2 ether);
        vm.stopPrank();

        vm.roll(block.number + 4);
        assertEq(fresh.pendingMetaNode(0, user1), PER_BLOCK);
        assertEq(fresh.pendingMetaNode(1, user2), 3 * PER_BLOCK);
    }

    function test_secondDepositSettlesAlreadyEarnedRewards() public {
        _depositEth(user1, 1 ether);
        vm.roll(block.number + 10);
        _depositEth(user1, 1 ether);
        assertEq(stake.stakingBalance(0, user1), 2 ether);
        assertEq(stake.pendingMetaNode(0, user1), 10 * PER_BLOCK);
    }

    function test_firstDepositDoesNotMintRewardsForEmptySupply() public {
        vm.roll(block.number + 20);
        _depositEth(user1, 1 ether);
        (,,, uint256 acc,,,) = stake.pool(0);
        assertEq(acc, 0);
        assertEq(stake.pendingMetaNode(0, user1), 0);
    }

    function test_unstakeWithdrawAndClaim() public {
        _depositEth(user1, 1 ether);
        vm.roll(block.number + 10);

        vm.prank(user1);
        stake.unstake(0, 0.4 ether);
        assertEq(stake.stakingBalance(0, user1), 0.6 ether);

        (uint256 requested, uint256 ready) = stake.withdrawAmount(0, user1);
        assertEq(requested, 0.4 ether);
        assertEq(ready, 0);

        uint256 balBeforeLock = user1.balance;
        vm.prank(user1);
        stake.withdraw(0);
        assertEq(user1.balance, balBeforeLock);

        vm.roll(block.number + LOCK);
        (, ready) = stake.withdrawAmount(0, user1);
        assertEq(ready, 0.4 ether);

        vm.prank(user1);
        stake.withdraw(0);
        assertEq(user1.balance, balBeforeLock + 0.4 ether);
        (requested, ready) = stake.withdrawAmount(0, user1);
        assertEq(requested, 0);
        assertEq(ready, 0);

        uint256 pending = stake.pendingMetaNode(0, user1);
        assertGt(pending, 0);
        uint256 rewardBefore = token.balanceOf(user1);
        vm.prank(user1);
        stake.claim(0);
        assertEq(token.balanceOf(user1) - rewardBefore, pending);
        assertEq(stake.pendingMetaNode(0, user1), 0);
    }

    function test_withdrawSeveralUnlockedRequestsAndErc20() public {
        _depositEth(user1, 1 ether);
        vm.startPrank(user1);
        stake.unstake(0, 0.2 ether);
        stake.unstake(0, 0.3 ether);
        vm.stopPrank();
        vm.roll(block.number + LOCK);
        uint256 ethBefore = user1.balance;
        vm.prank(user1);
        stake.withdraw(0);
        assertEq(user1.balance, ethBefore + 0.5 ether);

        TestERC20 erc20 = new TestERC20("Stake", "STK", 100 ether);
        stake.addPool(address(erc20), 10, 1 ether, LOCK, false);
        erc20.transfer(user2, 10 ether);
        vm.startPrank(user2);
        erc20.approve(address(stake), type(uint256).max);
        stake.deposit(1, 4 ether);
        stake.unstake(1, 1.5 ether);
        vm.stopPrank();
        vm.roll(block.number + LOCK);
        vm.prank(user2);
        stake.withdraw(1);
        assertEq(erc20.balanceOf(user2), 7.5 ether);
        assertEq(stake.stakingBalance(1, user2), 2.5 ether);
    }

    function test_unstakeAndClaimRespectPauses() public {
        _depositEth(user1, 1 ether);
        vm.roll(block.number + 2);

        stake.pauseWithdraw();
        vm.prank(user1);
        vm.expectRevert(bytes("withdraw is paused"));
        stake.unstake(0, 0.1 ether);
        stake.unpauseWithdraw();

        stake.pauseClaim();
        vm.prank(user1);
        vm.expectRevert(bytes("claim is paused"));
        stake.claim(0);
        stake.unpauseClaim();

        vm.prank(user1);
        vm.expectRevert(bytes("Not enough staking token balance"));
        stake.unstake(0, 2 ether);
    }

    function test_claimShortfallTransfersWhateverBalanceRemains() public {
        MetaNodeStake fresh = _newStake(address(token), PER_BLOCK);
        token.transfer(address(fresh), 1);
        fresh.addPool(address(0), 100, 0.01 ether, LOCK, false);
        vm.deal(user1, 2 ether);
        vm.prank(user1);
        fresh.depositETH{value: 1 ether}();
        vm.roll(block.number + 5);
        assertGt(fresh.pendingMetaNode(0, user1), 1);

        vm.prank(user1);
        fresh.claim(0);
        assertEq(token.balanceOf(user1), 1);
        assertEq(token.balanceOf(address(fresh)), 0);
    }

    function test_claimWithNothingPendingStillUpdatesFinished() public {
        _depositEth(user1, 1 ether);
        vm.prank(user1);
        stake.claim(0);
        assertEq(token.balanceOf(user1), 0);
    }

    function test_massUpdateAndEarlyUpdatePool() public {
        stake.massUpdatePools();
        (,, uint256 last,,,,) = stake.pool(0);
        assertEq(last, block.number);

        uint256 again = block.number;
        stake.updatePool(0);
        (,, last,,,,) = stake.pool(0);
        assertEq(last, again);
    }

    function test_ethTransferReturnDataAndRevert() public {
        BoolFallbackUser okUser = new BoolFallbackUser(stake, true);
        okUser.deposit{value: 1 ether}();
        okUser.unstake(0.2 ether);
        vm.roll(block.number + LOCK);
        okUser.withdraw();
        assertEq(address(okUser).balance, 0.2 ether);

        BoolFallbackUser badUser = new BoolFallbackUser(stake, false);
        badUser.deposit{value: 1 ether}();
        badUser.unstake(0.2 ether);
        vm.roll(block.number + LOCK);
        vm.expectRevert(bytes("ETH transfer operation did not succeed"));
        badUser.withdraw();

        RevertingReceiver reverter = new RevertingReceiver(stake);
        reverter.deposit{value: 1 ether}();
        reverter.unstake(0.2 ether);
        vm.roll(block.number + LOCK);
        vm.expectRevert(bytes("ETH transfer call failed"));
        reverter.withdraw();
    }

    function test_upgradeOnlyRoleCanMoveImplementation() public {
        MetaNodeStakeV2 next = new MetaNodeStakeV2();
        vm.prank(user1);
        vm.expectRevert();
        stake.upgradeToAndCall(address(next), "");

        stake.upgradeToAndCall(address(next), "");
        assertEq(MetaNodeStakeV2(address(stake)).implementationVersion(), 2);
        assertEq(stake.poolLength(), 1);
    }

    function _newStake(address metaNode, uint256 perBlock) internal returns (MetaNodeStake) {
        MetaNodeStake impl = new MetaNodeStake();
        uint256 start = block.number;
        ERC1967Proxy proxy = new ERC1967Proxy(
            address(impl),
            abi.encodeCall(MetaNodeStake.initialize, (IERC20(metaNode), start, start + 100_000, perBlock))
        );
        return MetaNodeStake(address(proxy));
    }

    function _depositEth(address user, uint256 amount) internal {
        vm.deal(user, amount);
        vm.prank(user);
        stake.depositETH{value: amount}();
    }
}
