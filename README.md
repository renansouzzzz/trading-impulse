# Trading Impulse

A MetaTrader 5 Expert Advisor, written in MQL5, that detects strong bullish impulses in an uptrend and buys the pullback with a limit order.

> This EA sends orders. Run it in the Strategy Tester or on a demo account first. It is a personal project, not financial advice.

## How it works

1. **Context.** Price has to be in an uptrend, measured with a fast EMA (20), a slow SMA (200) and the slope normalised by ATR.
2. **Impulse.** A sequence of 3 to 6 candles is checked candle by candle for body size and range, then as a whole for height and overlap.
3. **Entry.** A buy limit is placed at the higher of two levels: a percentage retracement of the impulse, or a maximum distance from the top in ATR. The second one keeps the order reachable after very large moves. A market entry is also available.
4. **Risk.** The stop goes below the origin of the impulse, and the lot size is calculated from a fixed percentage of the balance. If that size is below the broker's minimum, the minimum lot is used by default; set `InpAllowMinLot` to `false` to skip those trades.
5. **Management.** Breakeven after a set profit in R, with an optional trailing stop based on ATR or on recent lows.

## Technical notes

- **State recovery.** The initial risk and breakeven status of an open trade are saved in terminal global variables, so the EA can keep managing it after a restart or a parameter change.
- **Order checks.** Spread, stop level, risk range, lot limits and trading permissions are checked before an order is sent. Every rejected signal is logged with its reason.
- **Lab.** Each impulse is recorded, and three entry types (limit, market, breakout) are simulated against several breakeven levels. Results go to a CSV file. If a candle touches both stop and target, it counts as a stop.
- **Chart tools.** A status panel and a risk ruler that marks levels in multiples of the initial risk.

## Installation

1. Copy `src/ImpulseExecutor.mq5` to `MQL5/Experts` in the MetaTrader 5 data folder.
2. Open it in MetaEditor and compile with F7.
3. Attach it to a chart, or select it in the Strategy Tester.

## Main inputs

| Input | Default | Description |
|---|---|---|
| `InpEntryMode` | `ENTRY_LIMIT` | Limit order on the pullback or market order |
| `InpEntryRetrace` | 0.382 | Impulse retracement used for the limit order |
| `InpMaxPullbackATR` | 1.20 | Maximum distance below the top, in ATR |
| `InpRiskPercent` | 1.0 | Risk per trade, as a percentage of the balance |
| `InpTargetR` | 2.0 | Target in multiples of the risk |
| `InpBeTriggerR` | 1.0 | Profit in R that moves the stop to breakeven |
| `InpLabEnable` | `true` | Record impulses and simulate entries to CSV |

## Reading the lab CSV

The file is named `<prefix>_<symbol>_<timeframe>.csv`, uses `;` as the separator and is saved in the terminal's common `Files` folder. New rows are appended, so use the `run` and `cfg` columns to separate sessions and settings.

Each impulse produces one row per entry type and breakeven level. With the default four levels, that is 12 rows. Filter by `leg` and `be_r` before counting impulses or averaging results, or the same move is counted several times.

| Column | Meaning |
|---|---|
| `leg` | Simulated entry: `limit`, `market` or `breakout` |
| `leg_status` | `filled`, or the reason there is no finished trade: `expired`, `too_close`, `invalid_risk`, `deep_pullback`, `no_breakout`, `incomplete` |
| `risk_ok` | 1 if the risk is inside the range allowed by the inputs |
| `mfe_r`, `mae_r` | Best and worst excursion in R, until the initial stop or the target |
| `mfe_full_r` | Best excursion in R when the target is ignored |
| `be_r` | Breakeven trigger tested in this row, in R (0 = none) |
| `result_r` | Result in R; empty if the simulated trade did not close |
| `exit_why` | `stop`, `be`, `target` or `timeout` |

`incomplete` marks simulations that were still open when the EA was removed or the test ended.

## Limitations

- Long trades only.
- The simulation uses closed candles, so it does not know the order of prices inside a candle. It does not simulate the trailing stop.
- Forex and CFD brokers usually provide tick volume rather than real volume, which affects the optional volume filter.
