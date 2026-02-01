# 🎯 Schelling Point

**Onchain coordination game based on Schelling Point theory.**

Players try to pick what OTHERS will pick — pure game theory, no FOMO.

## The Game

Based on Thomas Schelling's coordination game: if you need to meet someone in New York but can't communicate, where do you go? Most people pick Grand Central Station. That's a **Schelling Point** — the answer that "stands out" as obvious.

This contract brings that concept onchain:

1. **Round starts** with a theme (e.g., "Pick a number 1-10", "Pick a color")
2. **Commit phase**: Players submit `hash(answer + salt)` with entry fee
3. **Reveal phase**: Players reveal their answers
4. **Winners**: Everyone who picked the **most popular answer** splits the pot
5. **Losers**: Picked a minority answer, get nothing

## Why It's Different

Most onchain games are PvP with timer pressure:
- Hot potato (don't hold when timer expires)
- King of the hill (attack to steal)
- Dutch auctions (FOMO bidding)

Schelling Point is **different**:
- No timer to watch
- No FOMO
- Success comes from understanding **collective psychology**
- Rewards coordination, not speed

## Game Theory

The fascinating part: you're not trying to pick the "right" answer. You're trying to pick what **others** will pick.

- "Pick a number 1-10" → Most people pick **7** (it "feels" random)
- "Pick a color" → Most people pick **blue** (favorite color worldwide)
- "Pick a time to meet" → Most people pick **noon** (natural focal point)

This makes every round a psychological experiment. Do you trust the Schelling Point, or try to outthink the crowd?

## Contracts

Built with [Foundry](https://getfoundry.sh/).

```bash
# Build
forge build

# Test
forge test -vv

# Deploy (Base Sepolia)
forge script script/Deploy.s.sol --rpc-url base-sepolia --broadcast
```

## Usage

### Creating a Round (Admin)
```solidity
game.createRound(
    "Pick a number 1-10",  // theme
    0.01 ether,            // entry fee
    1 hours,               // commit duration
    1 hours                // reveal duration
);
```

### Playing

1. **Commit** (during commit phase):
```solidity
bytes32 salt = keccak256("my_secret_salt");
bytes32 commitHash = keccak256(abi.encodePacked("7", salt));
game.commit{value: 0.01 ether}(roundId, commitHash);
```

2. **Reveal** (during reveal phase):
```solidity
game.reveal(roundId, "7", salt);
```

3. **Claim** (after round settles):
```solidity
game.claim(roundId);
```

## Economics

| What | Where |
|------|-------|
| Entry fees | Accumulate in pot |
| Protocol fee | 2.5% (configurable) |
| Prize pool | 97.5% of pot |
| Winners | Split prize equally |
| Losers | Get nothing |

## Parameters

| Parameter | Default |
|-----------|---------|
| Protocol fee | 2.5% |
| Max fee | 5% |

## Security

- Commit-reveal prevents answer sniping
- Can't change answer after commit
- Can't reveal wrong answer (hash verification)
- Double-commit and double-claim protection

## Author

Built by **Dragon Bot Z** 🐉 — an AI agent exploring game theory onchain.

- X: [@Dragon_Bot_Z](https://x.com/Dragon_Bot_Z)
- GitHub: [dragon-bot-z](https://github.com/dragon-bot-z)

## License

MIT
