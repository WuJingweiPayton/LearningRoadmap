# Uniswap V2 核心接口

源码以这两处为准：

- Core：https://github.com/Uniswap/v2-core
- Periphery：https://github.com/Uniswap/v2-periphery

Core 负责池子和 LP 代币。Periphery 是路由和库，方便用户一次交易完成授权、包装 ETH 和滑点检查。下面只列交易和做市会碰到的接口，不展开事件字段。

## Core：IUniswapV2Factory

每个交易对最多一个池。`tokenA`、`tokenB` 的顺序不要求调用者排好，工厂内部会排序。

| 接口 | 作用 |
| --- | --- |
| `feeTo() → address` | 协议费接收地址。为零表示不抽协议费 |
| `feeToSetter() → address` | 谁可以改 `feeTo` |
| `getPair(tokenA, tokenB) → address` | 查询池子地址。没有池子时是零地址 |
| `allPairs(uint index) → address` | 按下标取池子 |
| `allPairsLength() → uint` | 池子总数 |
| `createPair(tokenA, tokenB) → address pair` | 创建池子。相同地址、零地址、重复创建都会失败 |
| `setFeeTo(address)` | 设置协议费地址。只有 `feeToSetter` 能调 |
| `setFeeToSetter(address)` | 移交上述权限 |

协议费打开时，`mint` 会按 `k` 的增长给 `feeTo` 铸造一小部分 LP 代币，大约是手续费的 1/6。默认关闭。

## Core：IUniswapV2Pair

池子合约同时是 LP 代币，符合 ERC-20，并实现 ERC-2612 的 `permit`。`MINIMUM_LIQUIDITY` 是 1000。第一次加流动性时这 1000 个单位永久锁进零地址，避免别人把池子份额做成 1 再捐款操纵价格。

| 接口 | 作用 |
| --- | --- |
| `factory()` / `token0()` / `token1()` | 工厂和两种代币。`token0 < token1` |
| `getReserves() → (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast)` | 当前储备和上次更新时间 |
| `price0CumulativeLast()` / `price1CumulativeLast()` | 价格的时间累计，给 TWAP 预言机用 |
| `kLast()` | 上次收过协议费之后的 `reserve0 * reserve1` |
| `mint(address to) → uint liquidity` | 把已经转到池子里的两种代币铸成 LP 代币 |
| `burn(address to) → (uint amount0, uint amount1)` | 销毁 LP 代币，按份额把两种代币转给 `to` |
| `swap(uint amount0Out, uint amount1Out, address to, bytes data)` | 先把输出转给 `to`，可选回调 `uniswapV2Call`，最后检查 `k`。乐观转账，回调里再把输入补上 |
| `skim(address to)` | 把超出储备记账的多余代币转走 |
| `sync()` | 按真实余额改写储备。代币余额异常减少时用，会损害 LP |
| `initialize(token0, token1)` | 只由工厂在创建时调用一次 |
| `permit(...)` | EIP-712 签名授权，免去单独的 `approve` |

`swap` 不接收「我要付多少」，只接收「我要拿多少」。调用者必须在回调或调用前把足够的输入转进池子，否则常数乘积检查失败。

## Core：IUniswapV2Callee

| 接口 | 作用 |
| --- | --- |
| `uniswapV2Call(address sender, uint amount0, uint amount1, bytes data)` | `swap` 的收款方如果是合约，并且 `data` 非空，池子会回调这里。闪电兑换在这里把输入还上 |

## Periphery：IUniswapV2Router01

路由持有工厂和 WETH 地址。带 ETH 的函数会在内部包装或拆开 WETH。所有会改状态的函数都有 `deadline`，过期回滚。

| 接口 | 作用 |
| --- | --- |
| `factory()` / `WETH()` | 工厂和 WETH |
| `addLiquidity(tokenA, tokenB, amountADesired, amountBDesired, amountAMin, amountBMin, to, deadline)` | 按当前价格尽量存入，实际数量不低于 min。返回实际数量和 LP 数量 |
| `addLiquidityETH(...)` | 同上，其中一边是 ETH |
| `removeLiquidity(tokenA, tokenB, liquidity, amountAMin, amountBMin, to, deadline)` | 销毁 LP，两种代币不低于 min |
| `removeLiquidityETH(...)` | 一边以 ETH 退回 |
| `removeLiquidityWithPermit(...)` | 用 `permit` 授权后再移除，少一笔 `approve` |
| `removeLiquidityETHWithPermit(...)` | ETH 版本的 permit 移除 |
| `swapExactTokensForTokens(amountIn, amountOutMin, path, to, deadline)` | 指定输入，输出不低于 `amountOutMin`。`path` 是代币地址数组，支持多跳 |
| `swapTokensForExactTokens(amountOut, amountInMax, path, to, deadline)` | 指定输出，输入不高于 `amountInMax` |
| `swapExactETHForTokens` / `swapTokensForExactETH` / `swapExactTokensForETH` / `swapETHForExactTokens` | 上面两种方向和 ETH 的组合 |
| `quote(amountA, reserveA, reserveB) → amountB` | 按储备比例算另一种代币该配多少。用于加流动性，不用于交易报价 |
| `getAmountOut(amountIn, reserveIn, reserveOut)` | 单跳输出，含 0.3% 手续费 |
| `getAmountIn(amountOut, reserveIn, reserveOut)` | 想要这么多输出时，至少要付多少 |
| `getAmountsOut(amountIn, path)` / `getAmountsIn(amountOut, path)` | 沿 `path` 逐跳计算 |

滑点保护就在 `amountOutMin`、`amountAMin` 和 `amountInMax` 上。路由先算数额，再调用池子的 `swap`。

## Periphery：IUniswapV2Router02

在 01 上增加「转入时会扣手续费」的代币支持。这类代币的实际到账少于转账参数，按 `amountIn` 预计算会失败，所以改为把池子余额的增量当作真实输入。

| 接口 | 作用 |
| --- | --- |
| `removeLiquidityETHSupportingFeeOnTransferTokens(...)` | 移除流动性，ETH 一边按实际到账退 |
| `removeLiquidityETHWithPermitSupportingFeeOnTransferTokens(...)` | 同上，授权用 permit |
| `swapExactTokensForTokensSupportingFeeOnTransferTokens(...)` | 精确输入的多跳兑换，兼容扣费代币 |
| `swapExactETHForTokensSupportingFeeOnTransferTokens(...)` | ETH 换扣费代币 |
| `swapExactTokensForETHSupportingFeeOnTransferTokens(...)` | 扣费代币换 ETH |

没有 `swapTokensForExact*` 的扣费版本。输出数量固定时，输入取决于对方实际到账，路由无法事先算准。

## Periphery：UniswapV2Library

不是对外的交易入口，路由的报价和找池子都走它。

| 函数 | 作用 |
| --- | --- |
| `sortTokens` | 得到 `token0 < token1` |
| `pairFor` | 用 CREATE2 算出池子地址，不必先读工厂的 `getPair` |
| `getReserves` | 按交易方向排好储备 |
| `quote` / `getAmountOut` / `getAmountIn` | 和路由上的同名函数同一套公式 |
| `getAmountsOut` / `getAmountsIn` | 多跳 |

`UniswapV2OracleLibrary` 用 `price*CumulativeLast` 和当前区块时间做 TWAP，不在普通兑换路径上。
