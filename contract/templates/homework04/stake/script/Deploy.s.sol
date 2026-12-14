// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {MetaNodeToken} from "../src/MetaNode.sol";
import {MetaNodeStake} from "../src/MetaNodeStake.sol";

/// @notice Deploy MetaNodeToken, UUPS proxy, fund rewards, and add the ETH pool.
contract DeployScript is Script {
    function run() external {
        uint256 startBlock = vm.envOr("START_BLOCK", block.number);
        uint256 endBlock = vm.envOr("END_BLOCK", startBlock + 1_000_000);
        uint256 perBlock = vm.envOr("METANODE_PER_BLOCK", uint256(1 ether));

        vm.startBroadcast();

        MetaNodeToken token = new MetaNodeToken();
        MetaNodeStake implementation = new MetaNodeStake();
        ERC1967Proxy proxy = new ERC1967Proxy(
            address(implementation),
            abi.encodeCall(
                MetaNodeStake.initialize,
                (IERC20(address(token)), startBlock, endBlock, perBlock)
            )
        );

        token.transfer(address(proxy), token.balanceOf(msg.sender));

        MetaNodeStake stake = MetaNodeStake(address(proxy));
        // First pool must be ETH. min deposit 0.01 ETH, unlock after 20 blocks.
        stake.addPool(address(0), 100, 0.01 ether, 20, false);

        vm.stopBroadcast();

        console2.log("MetaNodeToken", address(token));
        console2.log("MetaNodeStake implementation", address(implementation));
        console2.log("MetaNodeStake proxy", address(proxy));
    }
}
