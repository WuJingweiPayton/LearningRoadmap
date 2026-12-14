# MetaNodeStake（Foundry）

对应要求见 [需求.md](./需求.md)。业务合约从 Hardhat 工程原样迁过来，逻辑没有改。

## 依赖

`lib/` 不提交。版本记在 `foundry.lock`：forge-std v1.18.0，OpenZeppelin Contracts 与 Upgradeable v5.0.2。

```bash
bash install-deps.sh
```

## 编译和测试

```bash
forge build
forge test
forge coverage --report summary --no-match-coverage "test/|script/"
```

最近一次结果见 [docs/TEST_REPORT.md](./docs/TEST_REPORT.md)。

## 本地部署

另开一个终端跑 `anvil`。下面这把私钥是 Anvil 的 0 号账户，只用于本机链。

```bash
forge script script/Deploy.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
  --broadcast
```

脚本会部署 `MetaNodeToken`、UUPS 实现合约和 `ERC1967Proxy`，把奖励代币转进代理，并添加 ETH 池（权重 100，最小质押 0.01 ETH，锁定 20 个区块）。

## Sepolia

```bash
cp .env.example .env
# 填入 SEPOLIA_RPC_URL 和 PRIVATE_KEY
set -a && source .env && set +a
forge script script/Deploy.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" \
  --private-key "$PRIVATE_KEY" \
  --broadcast
```

可选环境变量：`START_BLOCK`、`END_BLOCK`、`METANODE_PER_BLOCK`。不填时，起始区块是当前区块，结束区块是起始区块加 100 万，每区块奖励 1 个 MetaNode。
