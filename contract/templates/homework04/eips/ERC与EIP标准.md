# ERC 与 EIP 标准

题目按使用场景点名。同一个标准在好几个场景里出现时，这里只解释一次。编号链接指向 [Ethereum Improvement Proposals](https://eips.ethereum.org/all)，仓库在 [ethereum/EIPs](https://github.com/ethereum/EIPs) 和 [ethereum/ERCs](https://github.com/ethereum/ERCs)。

X402 不是 EIP 编号，出处写在它自己那一节。

ERC-8004、ERC-8183 在编写时仍是草案，以 eips.ethereum.org 上的状态为准。

## 场景对照

| 场景 | 用到的标准 | 在这个场景里解决什么 |
| --- | --- | --- |
| DEX（Uniswap） | ERC-20、ERC-2612、ERC-721、EIP-712 | 交易的是 ERC-20；LP 代币可以用签名授权；V3 头寸是 ERC-721；`permit` 和挂单签名都按 EIP-712 组织 |
| 借贷（Aave） | ERC-20、ERC-2612、ERC-4626、EIP-712 | 存借的是 ERC-20；`permit` 省掉授权交易；金库份额用 ERC-4626 的存取接口对接；信用委托和许可签名走 EIP-712 |
| NFT（OpenSea） | ERC-721、ERC-1155、ERC-165、ERC-2981、ERC-1271、EIP-712 | 两种 NFT；用 ERC-165 认出合约；版税查询；合约钱包签名挂单；订单本身是 EIP-712 结构 |
| 钱包（MetaMask） | ERC-4337、EIP-7702 | 用用户操作和打包者做账户抽象；让现有外部账户在一笔交易里临时执行合约代码 |
| AI + Web3 | ERC-8004、X402、ERC-8183 | 给代理一个可发现的身份和信誉；用 HTTP 402 付费调用；用托管任务把「做完再付钱」写成合约状态 |

## ERC-20

[EIP-20](https://eips.ethereum.org/EIPS/eip-20)

同质化代币。余额、转账、授权额度，外加可选的名字、符号和小数位。`transfer` / `approve` / `transferFrom` 是后面几乎所有协议的底层。

DEX 用它表示交易对两边的资产和 V2 的 LP 代币。借贷用它表示存款资产和债务代币。MetaNodeStake 的奖励币、MetaNodeSwap 的两种交易资产，都是这个接口。

## ERC-165

[EIP-165](https://eips.ethereum.org/EIPS/eip-165)

`supportsInterface(bytes4)` 用来问合约「你实现了哪个接口」。ERC-721 和 ERC-1155 都要求实现它。

OpenSea 这类市场不能靠猜函数选择器来判断一个合约是单币 NFT、多币 NFT，还是两者都不是。先查 ERC-165，再决定用哪套转移和授权。

## ERC-721

[EIP-721](https://eips.ethereum.org/EIPS/eip-721)

每个 `tokenId` 独一无二，有单独的所有者和授权。适合一件对一件的资产。

OpenSea 的单件 NFT 挂单、转移、授权都走这套接口。Uniswap V3 把流动性头寸做成 ERC-721，因为每个头寸的区间和手续费都不同，不能拼成同质的 ERC-20。MetaNodeSwap 的 `PositionManager` 用同一办法：一张 NFT 对应一份代持的流动性。

## ERC-1155

[EIP-1155](https://eips.ethereum.org/EIPS/eip-1155)

一个合约里多种 `id`，每种 id 可以有很多份，并且可以批量转。同一套接口里也能表达「每种 id 只有一份」的情形。

OpenSea 同时支持 721 和 1155。游戏道具、系列门票这类「很多份、但 id 不同」的资产用 1155 更合适，批量转移也省交易。

## EIP-712

[EIP-712](https://eips.ethereum.org/EIPS/eip-712)

把要签名的数据写成有类型的结构，加上域名分隔符 `domainSeparator`（名字、版本、chain id、合约地址）。钱包能展示字段，签名也不能拿到另一条链或另一个合约上重放。

它本身不定义业务，只定义签名长什么样。下面这些都靠它：

- ERC-2612 的 `permit`
- Uniswap 的限价单、Permit2
- Aave 的许可和信用委托
- OpenSea Seaport 的订单
- ERC-1271 要验证的那份摘要，经常就是 EIP-712 哈希
- ERC-4337 的用户操作、EIP-7702 的授权列表，也使用结构化签名

## ERC-2612

[EIP-2612](https://eips.ethereum.org/EIPS/eip-2612)

给 ERC-20 加 `permit`：用户对 `owner, spender, value, nonce, deadline` 做 EIP-712 签名，任何人可以替他提交，合约里把额度记上。少一笔单独的 `approve`，也能让没有 ETH 付 gas 的地址完成授权。

Uniswap V2 的 LP 代币实现了它，路由的 `removeLiquidityWithPermit` 直接用。Aave 在存款资产上用同样的许可，让「授权 + 存款」合成用户的一次签名。nonce 和 deadline 用来防重放、防一笔签名永久有效。

## ERC-1271

[EIP-1271](https://eips.ethereum.org/EIPS/eip-1271)

`isValidSignature(hash, signature)` 给合约账户用。外部账户的签名可以用 `ecrecover` 验证，合约没有私钥，只能由合约自己说「这笔签名我认」。

OpenSea 的挂单如果来自多签或智能合约钱包，市场合约就调用卖家合约的 `isValidSignature`，而不是只做椭圆曲线恢复。返回值是规定的 magic value 才算通过。

## ERC-2981

[EIP-2981](https://eips.ethereum.org/EIPS/eip-2981)

`royaltyInfo(tokenId, salePrice)` 返回版税接收者和数额。它只回答「按这个售价应该付多少」，不强制市场真的付。

OpenSea 用它查询创作者版税。链上市场可以选择遵守，也可以忽略。接收者和比例可以按 `tokenId` 不同。

## ERC-4626

[EIP-4626](https://eips.ethereum.org/EIPS/eip-4626)

代币化金库。资产是一种 ERC-20，份额是另一种 ERC-20。标准规定 `convertToShares` / `convertToAssets`，以及 `deposit`、`mint`、`withdraw`、`redeem`：既可以按资产数量存，也可以按想要的份额存，取出时对称。

借贷和收益金库都需要「存入资产、拿回一张可以转让的份额」。有了这组函数，聚合器不必为每个金库写适配器。Aave 的 aToken 用缩放余额表示存款，接口和 ERC-4626 并不相同；新的借贷金库和包在 Aave 外面的金库会实现 4626，这样路由可以按同一套存取调用。

## ERC-4337

[EIP-4337](https://eips.ethereum.org/EIPS/eip-4337)

不改共识的账户抽象。用户签的是 `UserOperation`，而不是一笔普通交易。打包者（bundler）把许多用户操作打进一笔交易，送给入口合约。入口合约检查签名、向付款人收 gas，再调用账户合约。账户合约自己决定验证规则，所以可以用多签、会话密钥或社交恢复。付款人可以是另一个地址，用户本人可以不持有 ETH。

钱包用它提供智能账户：批量调用、代付 gas、替换掉「先 approve 再 swap」这种两步操作。它和下面的 7702 解决的问题叠在一起，但路径不同。4337 的账户是合约，7702 改的是外部账户自己。

## EIP-7702

[EIP-7702](https://eips.ethereum.org/EIPS/eip-7702)

让外部账户在一笔交易里挂上一段合约代码。交易带一个授权列表，用签名指定要委托的实现合约。执行期间，这个外部账户按该实现合约的逻辑运行，地址不变。

钱包因此不必先把资产迁到一个新的合约账户，也能做批量调用和代付。授权可以只对这一笔有效，也可以写成持续委托，之后再撤掉。和 4337 一起用时，外部账户可以在保持原地址的同时，变成打包者能够调用的智能账户。

## ERC-8004

[EIP-8004](https://eips.ethereum.org/EIPS/eip-8004)，Trustless Agents

给跨组织的代理发现和信任，不规定怎么付款。三个登记处：

- 身份：用 ERC-721 给代理一个 id，`tokenURI` 指向注册文件（名字、端点、支持哪种信任模型）。全局标识是「链命名空间 + chain id + 登记合约 + token id」。
- 信誉：客户对一次服务提交反馈，链上留下可组合的原始信号，怎么打分可以放在链下。
- 验证：把一次工作交给再执行、zkML 或 TEE 等验证者，记下 0 到 100 的结果。

它依赖 EIP-155、EIP-712、EIP-721、EIP-1271。注册文件里可以声明是否接受 X402。付款本身不在这个标准里。

## X402

规范：[x402 specification v2](https://github.com/coinbase/x402/blob/main/specs/x402-specification-v2.md)。它复用 HTTP 状态码 402（Payment Required），不是一条 ERC。

调用方请求资源时，如果还没付款，服务端返回 402，并在 `PAYMENT-REQUIRED` 里给出可接受的付法：网络（CAIP-2，例如 `eip155:84532`）、金额、资产合约、收款地址、超时。调用方签名一份支付载荷，放进 `PAYMENT-SIGNATURE` 再请求一次。服务端核对后结算，用 `PAYMENT-RESPONSE` 带回结果。

这给代理和 API 一个「先看到价格，再在下一次 HTTP 请求里付」的回路，不必先做一笔单独的链上转账再把交易哈希贴回来。ERC-8004 把这种付费信号当作信誉的补充，不把它写进身份标准本身。

## ERC-8183

[EIP-8183](https://eips.ethereum.org/EIPS/eip-8183)，Agentic Commerce

一次带托管的任务。角色是客户、服务方和评估者。评估者可以就是客户。状态大致是：创建后尚未托管、已托管、已提交成果、然后进入完成、拒绝或过期。

客户把预算放进合约。服务方提交成果。只有评估者能在已提交之后调用完成或拒绝。完成则把托管付给服务方（可以扣平台费），拒绝或到期则退回客户。完成和拒绝可以带一个理由哈希，方便和 ERC-8004 的信誉记录对上。

它依赖 ERC-20，因为托管的是代币。和 X402 的差别是：X402 在 HTTP 上为一次调用收款，8183 在链上把「交付是否被接受」和付款绑在一起。
