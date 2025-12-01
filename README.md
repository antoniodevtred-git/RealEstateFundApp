🔏 RealEstateFund

RealEstateFund is a decentralized real-estate investment protocol built with Solidity and Foundry.
It allows users to invest in tokenized properties, earn rewards, and withdraw their capital based on transparent, on-chain rules — without intermediaries.

The protocol handles investment timeframes, penalties, reward distribution, and property status changes in a secure and automated way.

🏠 What This Protocol Enables

✔️ Admin-only property creation
✔️ User investments with strict boundaries

Minimum 15% of property price

Maximum 50% of property price

✔️ Time-based investment logic

⏳ < 1 year → 10% penalty

📘 1–3 years → withdraw principal (no reward)

🟩 > 3 years → +20% reward

🏁 Property sold → immediate 20% reward

✔️ Secure withdrawals with CEI and ReentrancyGuard
✔️ Precise preview of returns (previewWithdraw)
✔️ Safe ERC20 transfers using SafeERC20
✔️ Full protection against overfunding, double investing, double withdrawing, insufficient balance, etc.

This contract simulates a real, on-chain real-estate investment fund, designed with DeFi-grade security and testing.

🔐 Security

CEI pattern (Checks → Effects → Interactions)

ReentrancyGuard to prevent reentrancy attacks

OnlyOwner administrative controls

Safe ERC20 transfers via SafeERC20

Defensive input validation using lightweight error codes (E-XX)

Full test coverage for all critical branches

🧠 Investment Rules
📉 Early Withdrawal (< 1 year)

❌ No reward

🚨 10% penalty

User receives: amount - penalty

⚖️ Normal Withdrawal (1–3 years)

❌ No reward

❌ No penalty

User receives: amount

🟩 Full Reward (> 3 years)

Reward = 20% of investment amount

User receives: amount + reward

🏁 Property Sold (any time)

Immediate right to 20% reward, even before 1 year

No penalty applied

🧪 Testing Suite
✔ 70+ tests
✔ Full coverage of time-based logic
✔ Attack simulation (reentrancy)
✔ Property lifecycle tests
✔ Investment & withdrawal flows
✔ Balance & reward calculations
✔ Administrative functions
✔ Liquidity conditions

## Foundry

**Foundry is a blazing fast, portable and modular toolkit for Ethereum application development written in Rust.**

Foundry consists of:

- **Forge**: Ethereum testing framework (like Truffle, Hardhat and DappTools).
- **Cast**: Swiss army knife for interacting with EVM smart contracts, sending transactions and getting chain data.
- **Anvil**: Local Ethereum node, akin to Ganache, Hardhat Network.
- **Chisel**: Fast, utilitarian, and verbose solidity REPL.

## Documentation

https://book.getfoundry.sh/

## Usage

### Build

```shell
$ forge build
```

### Test

```shell
$ forge test
```

### Format

```shell
$ forge fmt
```

### Gas Snapshots

```shell
$ forge snapshot
```

### Anvil

```shell
$ anvil
```

### Deploy

```shell
$ forge script script/Counter.s.sol:CounterScript --rpc-url <your_rpc_url> --private-key <your_private_key>
```

### Cast

```shell
$ cast <subcommand>
```

### Help

```shell
$ forge --help
$ anvil --help
$ cast --help
```
