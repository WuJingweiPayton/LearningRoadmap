# MetaNodeStake 测试报告

命令在 `LearningRoadmap/contract/templates/homework04/stake` 下执行。依赖已由 `install-deps.sh` 装好。Solc 0.8.22。`forge coverage` 会暂时关掉优化器，这是 Foundry 出覆盖率时的默认行为，和 `foundry.toml` 里本来就关闭优化器一致。

## 测试

```bash
forge test
```

23 个测试全部通过，0 个失败。覆盖原来的 Hardhat 用例（部署、改配置、暂停、加池、存入、解质押、跨过锁定区块后提现），并补了这些路径：

- 初始化参数非法、重复初始化
- 非管理员不能改配置、不能升级
- 加池规则：第一池必须是 ETH、锁定区块不能为 0、结束后不能再加、`withUpdate` 会刷新已有池
- 奖励按质押份额分、按池子权重分、加仓前先结清旧奖励、空池区间不发奖
- 领取时合约余额不够，只转出剩余的 1 wei
- 提现和领取分别被暂停
- ETH 转出：接收方回传 `true`、回传 `false`、直接 revert
- UUPS：无 `UPGRADE_ROLE` 的地址升级失败，管理员升级后新实现的 `implementationVersion()` 为 2，池子数据还在

## 覆盖率

```bash
forge coverage --report summary --no-match-coverage "test/|script/"
```

| 文件 | 行 | 语句 | 分支 | 函数 |
| --- | --- | --- | --- | --- |
| `src/MetaNode.sol` | 100%（2/2） | 100%（1/1） | — | 100%（1/1） |
| `src/MetaNodeStake.sol` | 100%（222/222） | 100%（223/223） | 85.58%（89/104） | 100%（32/32） |
| `src/TestERC20.sol` | 100%（2/2） | 100%（1/1） | — | 100%（1/1） |
| 合计 | 100%（226/226） | 100%（225/225） | 85.58%（89/104） | 100%（34/34） |

行覆盖率高于题目要求的 80%。没覆盖到的分支是 `tryMul` / `tryAdd` 一类溢出失败，以及「ETH 池的代币地址不是 0」这种在现有管理函数里写不出来的状态。正常存取、发奖、暂停、升级都走到了。

## 部署

```bash
forge build
forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 --private-key <anvil 0 号账户> --broadcast
```

在本机 Anvil（chain id 31337）上广播成功，gas 约 8,688,291。脚本创建了奖励币、实现合约、代理，并把 ETH 池加上。地址见 [迁移记录](./迁移记录.md)。Sepolia 使用同一脚本，不在这次报告里写死一个测试网地址。
