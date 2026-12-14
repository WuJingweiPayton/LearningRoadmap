# 合约实战（homework04）

对应题目见 [homework04.md](../../homework04.md)。三块要求各自一份清单，作答写在旁边的文档里，不把答案塞进要求文件。

| 部分 | 要求 | 作答 |
| --- | --- | --- |
| MetaNodeStake | [stake/需求.md](./stake/需求.md) | [业务与合约职责](./stake/docs/业务与合约职责.md)、[迁移记录](./stake/docs/迁移记录.md)、[测试报告](./stake/docs/TEST_REPORT.md) |
| MetaNodeSwap | [swap/需求.md](./swap/需求.md) | [MetaNodeSwap 与 Uniswap](./swap/MetaNodeSwap与Uniswap.md)、[Uniswap V2 核心接口](./swap/UniswapV2核心接口.md) |
| ERC / EIP | [eips/需求.md](./eips/需求.md) | [ERC 与 EIP 标准](./eips/ERC与EIP标准.md) |

Stake 的 Foundry 工程在 `stake/`。编译、测试、覆盖率和部署命令见该目录的 [README](./stake/README.md)。

完成标准：

1. `stake/需求.md`、`swap/需求.md`、`eips/需求.md` 覆盖题目里的每一条，链接保持可点。
2. `cd stake && forge test` 通过，`forge coverage` 统计的源码行覆盖率不低于 80%，数字写在 `stake/docs/TEST_REPORT.md`。
3. `forge script script/Deploy.s.sol` 能在本地链广播部署。
4. Swap 笔记回答 V2 七问和 V3 六问，并说明 MetaNodeSwap 相对 V3 省掉了什么。
5. EIP 文档按 DEX、借贷、NFT、钱包、AI+Web3 分组，每条标准有官方链接。
