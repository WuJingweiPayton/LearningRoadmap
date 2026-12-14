# MetaNodeSwap 与 Uniswap

阅读对象是 [Base2_Solidity_Dex](https://github.com/MetaNodeAcademy/Base2_Solidity_Dex) 的 `swap-contract`。先写 V2、V3 里和这套合约有关的部分，再对测试和合约。

## Uniswap V2

### 1. AMM 和订单簿

AMM（自动做市商）用合约里的资产池报价。价格由池子里两种资产的数量决定，交易者直接和池子成交，不需要对手方先挂一笔单。

订单簿把买单和卖单按价格排队，成交价来自能匹配上的那一档。有人撤单或没人挂单时，市场可能没有报价。AMM 只要池子里还有两边的资产就能成交，代价是大单会把价格沿着曲线推远，而且流动性提供者要承担下面说的无常损失。

### 2. 核心算法

V2 每个交易对一个池子，不变量是常数乘积：

```text
reserveIn * reserveOut = k
```

手续费 0.3%，先从输入里扣掉再参与乘积。卖出 `amountIn` 时：

```text
amountInWithFee = amountIn * 997
amountOut = amountInWithFee * reserveOut / (reserveIn * 1000 + amountInWithFee)
```

成交后 `k` 略增，增加的部分就是留给 LP 的手续费。`997/1000` 写在 `UniswapV2Library.getAmountOut` 里。

### 3. 滑点

滑点是成交价相对下单时看到的价格变差了多少。池子越浅、单子越大，同样的输入换出的输出越少，因为你自己的交易把储备比例推走了。别人的交易插在你前面，也会让你看到的价格作废。

避免滑点过高，是在路由里写下限，而不是只看报价：

- `swapExactTokensForTokens` 传 `amountOutMin`，实际输出低于它就回滚。
- `swapTokensForExactTokens` 传 `amountInMax`，实际输入高于它就回滚。
- `deadline` 过了就拒绝成交，避免一笔交易在mempool里放太久。

前端通常让用户设一个可接受的滑点百分比，再把报价乘上这个比例得到 `amountOutMin`。设成 0 或 100% 等于不设保护。

### 4. 三明治攻击

攻击者看到内存池里一笔即将成交的买单，先买同方向把价格打高（前置），等受害者按更差的价格成交，再卖出（后置）。受害者多付的价差是攻击者的利润，中间夹着受害者，所以叫三明治。

能降低风险的做法：

- `amountOutMin` / `amountInMax` 卡紧，攻击空间小于 gas 就不值得做。
- `deadline` 设短。
- 走私有内存池或带订单保护的 RPC，让交易不在公开内存池里被看见。
- 把大单拆小，或选更深的池子，单笔对价格的推动更小。

这些都是把攻击变得无利可图，不是从协议里删掉排序权。

### 5. LP 做什么

LP 把两种代币按当时的储备比例存进池子，合约铸造 LP 代币，代表他占池子的份额。交易者付的 0.3% 留在池子里，`k` 变大，LP 赎回时按份额拿走两种代币，手续费就在这两种余额的增长里。

LP 是 AMM 的对手方。没有 LP，池子没有储备，公式没有价格。

### 6. 无常损失

价格相对存入时变了，按份额赎回的两种代币，其市值会低于「一直拿在钱包里不提供流动性」。这个差额叫无常损失。价格回到原点，损失消失，所以叫无常；如果在变过之后赎回，损失就实现了。手续费收入可能盖过它，也可能盖不过。

设价格变成原来的 `r` 倍（另一种资产计价），持有流动性相对持有原币的价值比是：

```text
2 * sqrt(r) / (1 + r)
```

无常损失是这个比值减 1。价格变成 2 倍时，`r = 2`：

```text
2 * sqrt(2) / 3 - 1 ≈ -5.7%
```

也就是比单纯持有少大约 5.7%，还没算手续费。价格变成 4 倍大约少 20%。推导来自恒定乘积：赎回时两种数量与价格的平方根成比例，而单纯持有的价值随价格线性变。

### 7. 核心接口

单独写在 [UniswapV2核心接口.md](./UniswapV2核心接口.md)。

## Uniswap V3

资料对照 [understandV3Witepaper.md](https://github.com/Dapp-Learning-DAO/Dapp-Learning/blob/main/defi/Uniswap-V3/whitepaperGuide/understandV3Witepaper.md)。

### 1. 集中流动性的优势

V2 的流动性铺在 `(0, ∞)` 整个价格上。稳定币对大部分时间停在 1 附近，离 1 很远的那一段储备几乎用不上，但仍然占着 LP 的资金。

V3 让 LP 选一个价格区间。价格在区间内时，这段流动性参与成交，同样的资金能托起更深的买卖；价格走出区间后，头寸变成单一资产，不再成交，直到价格回来。资金效率更高，LP 也可以用区间表达对价格的判断。代价是要自己选区间，出界后不再赚手续费，还要再调整。

### 2. 合约里大致怎么做

池子不保存「每一档挂了多少代币」，而保存当前价格上的活跃流动性 `liquidity`，外加每个 tick 上的 `liquidityNet`。价格穿过一个已经初始化的 tick 时，把该 tick 的 `liquidityNet` 加进当前流动性（方向相反时是减）。这样只有价格附近的头寸参与计算。

每个头寸用 `(owner, tickLower, tickUpper)` 做键，记录放入的流动性，以及上次结算手续费时的累计值。交易沿价格走，用 `tickBitmap` 找到下一个有流动性变化的 tick，在两个 tick 之间按当前流动性做一次常数乘积（实际用的是 `sqrtPrice`），再跨 tick、改流动性，直到输入用完或碰到用户给的价格限制。

手续费按「每单位流动性累计了多少」记在全局，再用区间外的累计值算出某个头寸区间内的部分。头寸很多时，也不必在每一笔交易里给每个 LP 写存储。

### 3. tick 和价格

```text
price = 1.0001 ^ tick
```

`tick` 是整数。相邻 tick 的价格大约差 1 个基点（0.01%）。合约里真正存的是 `sqrtPriceX96`，也就是 `sqrt(price) * 2^96`，用定点数做乘除，避免开方。`TickMath.getSqrtPriceAtTick` 和 `getTickAtSqrtPrice` 负责两边的换算。价格上升，tick 变大。

### 4. 为什么需要 tick

集中流动性要在某些价格上切换「哪些头寸在干活」。如果价格是连续的实数，合约没法在每个价格都记一笔流动性变化。tick 把价格轴切成离散的格点，流动性只允许放在格点之间，跨格时才更新 `liquidity`。交易循环也只在这些格点上停。

### 5. tick spacing 和费率

不是每个整数 tick 都能当区间边界。边界必须是 `tickSpacing` 的整数倍。Uniswap V3 把费率和 spacing 绑在一起：

| 费率 | fee 参数 | tick spacing |
| --- | --- | --- |
| 0.01% | 100 | 1 |
| 0.05% | 500 | 10 |
| 0.30% | 3000 | 60 |
| 1% | 10000 | 200 |

`fee` 的单位是百万分之一，3000 就是 0.30%。

### 6. 为什么不同费率用不同 spacing

低费率池给价格很稳的交易对，例如稳定币。LP 需要把区间收得很窄，spacing 取 1，格点才够密。

高费率池给波动大的交易对。如果格点同样密，一笔交易会穿过很多 tick，每次跨 tick 都要写存储，gas 会上去；区间也可以碎到没有实际深度。把 spacing 放大，允许的区间边界变疏，跨 tick 更少，流动性也更不容易切成空档。费率高一些，用来补偿这些池子里 LP 承担的波动和无常损失。

同一个交易对可以同时存在几个费率的池，各自有自己的 spacing。路由自己选池子，或者拆到多个池。

## MetaNodeSwap 在测什么

测试在 `swap-contract/test/MetaNodeSwap/`。`Lock.ts` 和 `MyToken.ts` 是 Hardhat 模板，不是这套 DEX。

| 文件 | 用例在验证什么 |
| --- | --- |
| `Factory.ts` | `createPool` 会按地址排序 token，发出 `PoolCreated`。同一对 token、同一区间、同一费率再创建，得到同一个池。两个地址相同会 `IDENTICAL_ADDRESSES`，`getPool` 同样拒绝。 |
| `Pool.ts` | 用价格 1 和 40000 对应的 tick 当区间，费率 3000（0.30%），初始价格按 1 个 token0 换 10000 个 token1。`pool info` 核对 token、区间、费率和 `sqrtPriceX96`。`mint and burn and collect` 通过 `TestLP` 加流动性、撤出再取币。`swap` 走池子的兑换。 |
| `PoolManager.ts` | `getPairs` 和 `getAllPools` 能列出刚建的池。`token0 < token1` 不满足时创建失败，避免把价格方向建反。 |
| `PositionManager.ts` | `mint && burn && collect` 用 NFT 头寸完成加池、撤流动性和取币。`collet with fee`（源码里就是这个拼写）先加大量流动性，再经 `TestSwap` 成交，然后检查手续费能随 `collect` 取出。 |
| `SwapRouter.ts` | 同一对 token 建两个池，费率 3000 和 10000。`exactInput` 指定输入，断言换出的 token1。`exactOutput` 指定输出。`quoteExactInput` 用 10 个 token0 询价，期望约 97750 个 token1（价格约 10000，扣过手续费和价格移动）。`quoteExactOutput` 要换出 10000 个 token1，期望大约 1.005 个 token0。 |

询价测试用的是 `simulate`，因为报价路径会在回调里 `revert` 带回数量，再被路由接住，并不真正转账。

## 合约怎么分工

```mermaid
---
config:
  theme: redux-color
  look: neo
---
flowchart TB
  router["SwapRouter"] --> poolNode["Pool"]
  position["PositionManager"] --> poolNode
  manager["PoolManager"] --> factory["Factory"]
  factory --> poolNode
```

`Factory` 用 CREATE2 创建 `Pool`。salt 来自 `token0, token1, tickLower, tickUpper, fee`，所以同一组参数地址固定。构造函数不能带这些参数，否则 init code 变了，地址就算不准。工厂先把参数写进 `parameters`，`Pool` 的构造函数再读出来，存进 `immutable`。token 会先按地址排序。相同区间和费率的池如果已经有了，直接返回旧地址。

`PoolManager` 继承工厂，给前端用。`createAndInitializePoolIfNecessary` 建池并写入初始 `sqrtPriceX96`，并要求调用方传入的 `token0 < token1`。`getPairs`、`getAllPools` 把池子列表一次性返回，不依赖链下索引。`PoolInfo` 里有两种代币、池子序号、费率、区间、当前 tick、`sqrtPriceX96` 和流动性。

`Pool` 是一个交易池。`tickLower`、`tickUpper`、`fee` 在创建时写死。`initialize` 要求初始 tick 落在 `[tickLower, tickUpper)`。流动性是池子上的一个 `liquidity` 数，头寸按地址记在 `positions`，不是按「地址 + 区间」。`mint` 按流动性算出要付的两种代币，回调 `mintCallback` 把币要进来。`burn` 只减少流动性并把欠用户的数量记到 `tokensOwed`。`collect` 再把币转出。`swap` 只调用一次 `SwapMath.computeSwapStep`：价格限制取用户的 `sqrtPriceLimitX96` 和池子区间边界里更紧的那一个。输入没用完也可以停，也就是部分成交。

手续费记在 `feeGrowthGlobal0X128` 和 `feeGrowthGlobal1X128`，是「每单位流动性累计的手续费」，放大 `2^128` 来保住精度。头寸里的 `feeGrowthInside0LastX128` 是上次结算时的全局值。差值乘上该头寸的流动性，就是这段时间的手续费，在 `mint` / `burn` 时滚进 `tokensOwed`。交易当时不给每个 LP 写账。

`PositionManager` 是 ERC721。用户不直接做 LP 的话，由它代持 `Pool` 里的头寸，NFT id 就是 `positionId`。`mint` 让用户先 `approve`，回调里 `transferFrom`。`burn` 撤掉流动性但先不转币。`collect` 把 `tokensOwed` 转给接收者；流动性已经是 0 时烧掉这张 NFT。`isAuthorizedForToken` 保证只有这张 NFT 的持有者或被授权地址能烧、能取。

`SwapRouter` 按 `indexPath` 依次走同一对代币的多个池（测试里就是费率 3000 和 10000 那两个）。`exactInput` 指定付出的数量，`exactOutput` 指定想得到的数量，最后用 `amountOutMinimum` 或 `amountInMaximum` 卡住滑点。`quoteExactInput` / `quoteExactOutput` 把 `recipient` 设成 `address(0)`。回调发现付款人是 0 地址时，用 `revert` 把两个数量编码抛出，`swapInPool` 的 `try/catch` 再解出来。这是 V3 `Quoter` 的做法：询价复用 `swap`，但不转账。

## 它是简化版 V3，不是另一套 V2

它借用了 V3 的价格表示和单段流动性数学：`sqrtPriceX96`、`TickMath`、`SwapMath.computeSwapStep`、`LiquidityAmounts`，费率也是百万分之一，3000 表示 0.30%。头寸有区间，手续费用每单位流动性的累计值来分。

它没有做 V3 池子里最重的那一段：

- V3 一个池子覆盖整个价格轴，每个 LP 自己选 `[tickLower, tickUpper]`。这里一个 `Pool` 只有一个区间，所有 LP 都加在这个区间上。想要别的区间或别的费率，就再创建一个池，用 `index` 区分。
- V3 的 `swap` 是一个循环，穿过一个个 tick 并改 `liquidity`。这里区间不会在交易过程中切换，所以一次 `computeSwapStep` 就结束，没有 `tickBitmap`，也没有 `liquidityNet`。
- V3 的头寸键是所有者和两个 tick。这里 `Pool.positions` 的键只有地址，区间放在池子的不可变量上。`PositionManager` 再用 ERC721 把「这个用户在这个池子里的一份」包起来。
- 工厂允许同一对代币有多个池。V2 是一对代币一个池；V3 是一对代币加一个费率一个池。这里是一对代币加区间加费率，还可以有多份。

所以读的时候可以把它看成：把 V3 的「一个池、多段区间」拆成「多个池、每池一段区间」，从而删掉跨 tick 的状态机，留下报价、滑点和按流动性分手续费。
