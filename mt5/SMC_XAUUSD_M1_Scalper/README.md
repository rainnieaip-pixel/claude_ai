# SMC XAUUSD M1 Scalper EA

A production-ready MetaTrader 5 (MQL5) Expert Advisor that trades XAUUSD (and
broker-specific gold symbols) on the M1 chart using independently
recreated Smart Money Concepts price-action logic: multi-timeframe bias,
Break of Structure (BOS), Change of Character (CHoCH), liquidity sweeps,
order blocks, fair value gaps (FVG) and premium/discount zones.

This EA does **not** copy, reverse-engineer or depend on any third-party
indicator (including LuxAlgo). Every concept is recomputed from raw price
(`MqlRates`) using standard, well-documented price-action definitions.

## 1. File layout

```
SMC_XAUUSD_M1_Scalper/
├── SMC_XAUUSD_M1_Scalper_EA.mq5      Main EA (place in MQL5/Experts/)
├── Include/                           Modular logic (place in MQL5/Experts/Include/,
│   ├── SMC_Definitions.mqh            keeping the relative "Include/" path
│   ├── SMC_SwingDetector.mqh          next to the .mq5, exactly as shipped)
│   ├── SMC_StructureAnalyzer.mqh
│   ├── SMC_LiquidityAnalyzer.mqh
│   ├── SMC_OrderBlockDetector.mqh
│   ├── SMC_FVGDetector.mqh
│   ├── SMC_PremiumDiscount.mqh
│   ├── SMC_Indicators.mqh
│   ├── SMC_RiskManager.mqh
│   ├── SMC_SessionNews.mqh
│   ├── SMC_Statistics.mqh
│   ├── SMC_Dashboard.mqh
│   └── SMC_Logger.mqh
├── Presets/
│   ├── SMC_XAUUSD_M1_Conservative.set
│   ├── SMC_XAUUSD_M1_Balanced.set     (recommended default)
│   └── SMC_XAUUSD_M1_Aggressive.set
└── README.md
```

The EA is deliberately split into small, single-responsibility modules
(`MarketDataManager`-style separation: swing detection, structure analysis,
liquidity, order blocks, FVG, premium/discount, indicators, risk, session/news,
statistics, dashboard, logging) rather than one monolithic file, so any of the
pieces can be audited, unit-tested or extended independently. The `#include`
paths in the `.mq5` are relative (`"Include/SMC_..."`), so keep the folder
structure intact.

## 2. Installation

1. Copy the whole `SMC_XAUUSD_M1_Scalper` folder into
   `<Terminal Data Folder>/MQL5/Experts/`.
   (Find the data folder via MT5 → File → Open Data Folder.)
2. The `Include/` subfolder must sit next to the `.mq5` file — do not move
   the `.mqh` files into the shared `MQL5/Include/` folder unless you also
   update the `#include "Include/SMC_..."` paths at the top of the `.mq5`.
3. Restart MetaTrader 5 or right-click **Expert Advisors** in the Navigator
   and choose **Refresh**.

## 3. Compilation

1. Open `SMC_XAUUSD_M1_Scalper_EA.mq5` in MetaEditor (double-click it in the
   Navigator, or open MetaEditor and use File → Open).
2. Press **F7** (Compile) or click the Compile toolbar button.
3. Confirm the "Errors" tab shows **0 errors, 0 warnings**. The Include files
   are picked up automatically via the relative `#include` paths.

## 4. Attaching to a chart

1. Open an **XAUUSD** (or your broker's gold symbol, e.g. `XAUUSDm`, `GOLD`,
   `GOLDm`) chart.
2. Set the chart timeframe to **M1** (the EA reads M1/M5/M15 internally via
   `CopyRates`/`iATR` regardless of the visible chart timeframe, but M1 is
   the recommended chart for visual confirmation and matches the EA's entry
   logic).
3. Drag `SMC XAUUSD M1 Scalper EA` from the Navigator onto the chart.
4. On the **Common** tab, enable "Allow live trading" (and "Allow DLL
   imports" is not required — the EA uses no DLLs).
5. Load a preset from `Presets/` on the **Inputs** tab, or configure inputs
   manually (see section 6).
6. The EA automatically trades the symbol of the chart it is attached to —
   you do not need to hard-code the gold symbol anywhere.

## 5. Backtesting instructions

1. Open the **Strategy Tester** (Ctrl+R).
2. Expert Advisor: `SMC_XAUUSD_M1_Scalper_EA`.
3. Symbol: `XAUUSD` (or your broker's gold symbol). Timeframe: **M1**
   (the EA internally requests M5/M15 history via `CopyRates`, so make sure
   your broker/history center has M5 and M15 data available for the test
   symbol and period — "Every tick based on real ticks" gives the most
   accurate M1 candle-close timing).
4. Model: **Every tick** or **Every tick based on real ticks** for the most
   realistic fills; "OHLC on M1" also works since all signal logic only
   needs closed-candle OHLC data, but partial-TP/trailing precision suffers.
5. Load a `.set` file from `Presets/` via the Inputs tab → Load.
6. Enable **Visual mode** to watch the dashboard and trade markers.
7. Run. Because all structure/liquidity/OB/FVG detection uses only closed
   candles and a level, once consumed by a BOS/CHoCH, is never reused, the
   Strategy Tester's signal sequence matches what the EA would have done
   live, tick-for-tick timing of market-order fills aside (see section 15,
   "Known limitations").

## 6. Optimization instructions

1. In the Strategy Tester, switch to the **Inputs** tab and tick the
   checkbox next to each parameter you want to optimize, filling in
   Start/Step/Stop.
2. Recommended optimizable parameters (also listed as `input` in the EA):
   `InpInternalSwingLength`, `InpM5SwingLength`, `InpM15SwingLength`,
   `InpStructureBreakBufferATR`, `InpLiquiditySweepBufferATR`,
   `InpMinimumDisplacementATR`, `InpMinimumFVGSizeATR`,
   `InpOrderBlockValidityBars`, `InpMinimumEntryScore`,
   `InpStopATRMultiplier`, `InpRiskRewardRatio`, `InpLondonStartHour`,
   `InpLondonEndHour`, `InpMinimumATRPoints`, `InpMaximumSpreadPoints`,
   `InpM5ConfirmationValidityBars`.
3. Optimization criterion: choose **Custom max** (`OnTester()` in this EA
   returns a composite score — see below) or **Complex Criterion Max** built
   into MT5.
4. The EA's `OnTester()` penalizes over-fit parameter sets: it returns `0`
   outright if there are fewer than 20 trades, if the profit factor is
   non-positive or implausibly high (>10, usually a data artefact), or if
   relative equity drawdown is ≥ 50%. Otherwise it scores
   `netProfit × min(profitFactor,3) × (1 + recoveryFactor×0.1) × min(trades/50,1) / (1 + maxDD/10)`,
   which rewards profitable, high-recovery-factor, reasonably-frequent
   results over a handful of lucky trades. Do not optimize on **Balance
   Max** alone — it will happily select strategies with 3 trades and 95%
   drawdown risk.

## 7. Recommended presets

All three presets set every input explicitly (144 inputs). They differ only
in risk sizing, score threshold, RR targets and daily-protection limits —
the underlying SMC logic (swing lengths, BOS/CHoCH rules, OB/FVG detection)
is intentionally identical across presets so behaviour stays predictable.

| Setting | Conservative | Balanced (default) | Aggressive |
|---|---|---|---|
| Risk / trade | 0.25% | 0.50% | 1.00% |
| Max trades / day | 3 | 5 | 8 |
| Min entry score | 13 / 20 | 10 / 20 | 8 / 20 |
| Min acceptable RR | 1.80 | 1.50 | 1.30 |
| Target RR | 2.5 | 2.0 | 1.8 |
| Max consecutive losses | 2 | 3 | 4 |
| Daily loss limit | 1.0% | 2.0% | 3.0% |
| Max spread (points) | 250 | 350 | 450 |
| RSI + VWAP filters | On | Off | Off |
| Asian session | Off | Off | On |

Load via Strategy Tester/Inputs tab → **Load** → pick the `.set` file.

## 8. Buy logic (summary)

```
M15 bias BULLISH (confirmed BOS + HH/HL structure)
   → M5 bullish BOS or CHoCH within InpM5ConfirmationValidityBars bars
   → M1 sell-side liquidity sweep (price wicks below a recent swing low,
     closes back above it) within InpLiquiditySweepValidityBars bars
   → M1 bullish CHoCH or micro-BOS confirming the reversal, occurring at
     or after the sweep, within InpM1SignalValidityBars bars
   → price sits in the Discount half of the active dealing range
     (InpUsePremiumDiscountFilter, InpBuyMaximumRangePositionPercent)
   → a fresh bullish Order Block and/or unfilled bullish FVG is being
     retested right now (their overlap scores highest)
   → the confirmation candle closes bullish
   → spread / session / volatility / daily-protection / news filters clear
   → position size from RiskManager, stop from Structure/ATR/Hybrid,
     target from Fixed-RR/Liquidity/Swing/ATR/Hybrid (must clear
     InpMinimumAcceptableRR) → Buy (market or resting Buy Limit)
```

Setup score must reach `InpMinimumEntryScore` (see the scoring table in
`SMC_XAUUSD_M1_Scalper_EA.mq5`, function `EvaluateBuySetup`) when
`InpUseSetupScore=true`. A single BOS or CHoCH alone never triggers a trade —
the EA requires the entire M15→M5→M1 chain plus a zone retest and
confirmation candle.

## 9. Sell logic (summary)

Mirror image of the Buy logic: M15 bias BEARISH, M5 bearish BOS/CHoCH,
M1 buy-side liquidity sweep, M1 bearish CHoCH/micro-BOS, price in the
Premium half of the range, a fresh bearish Order Block/FVG retest, a
bearish confirmation candle, all risk/session/news/daily filters clear.
See `EvaluateSellSetup` in the `.mq5`.

## 10. Risk management explanation

- **Never a hard-coded gold pip value.** Lot size is derived purely from
  `SymbolInfoDouble(SYMBOL_TRADE_TICK_SIZE)` and
  `SymbolInfoDouble(SYMBOL_TRADE_TICK_VALUE)`:
  `lossPerLot = (stopDistance / tickSize) * tickValue`, then
  `lot = riskAmount / lossPerLot`. This is correct regardless of the
  broker's digit format, contract size, or whether the symbol is
  `XAUUSD`, `XAUUSDm`, `GOLD` or `GOLDm`.
- Lot size is normalized to the symbol's `SYMBOL_VOLUME_MIN/MAX/STEP` via
  `CRiskManager::NormalizeVolume()`.
- Stop-loss respects `SYMBOL_TRADE_STOPS_LEVEL` / `SYMBOL_TRADE_FREEZE_LEVEL`
  through `MinStopDistancePrice()`; a computed stop wider than
  `InpMaximumStopATR` / `InpMaximumStopDistancePoints` causes the EA to
  **reject the trade** rather than silently widen it.
- Take-profit is rejected (trade not opened) if the resulting reward:risk
  falls below `InpMinimumAcceptableRR`.
- Daily protection (`CStatisticsManager`) persists trade counts, losses,
  consecutive losses and daily P/L across terminal restarts using terminal
  Global Variables keyed by symbol + magic number, and resets automatically
  at the start of each new broker trading day.

## 11. Known limitations

- **Strategy Tester vs live fills.** Market orders are sent at the current
  Bid/Ask the instant a new M1 bar closes; the Strategy Tester fills them
  against its simulated tick stream for the chosen execution model, which
  can differ by a few points from a live broker's actual fill/slippage.
  This is a general MT5 limitation, not specific to this EA.
- **Economic calendar availability.** `CalendarValueHistory`/
  `CalendarEventById` require the terminal to have calendar data
  synchronised (normally automatic when connected to a broker that
  publishes MQL5 calendar data). If unavailable, the EA prints one warning
  and continues trading using only the manual news windows
  (`InpManualBlockedTimes`) — it never halts or crashes because of a
  missing calendar.
- **Tick volume, not real volume.** Spot gold has no centralized exchange,
  so `InpUseTickVolumeFilter` uses MT5 tick volume (number of price
  changes) as a proxy for activity, not traded contract volume.
- **VWAP is a from-scratch session VWAP** (typical price × tick volume,
  cumulative from the configured session start), not a broker-supplied
  indicator — accuracy depends on tick volume being representative.
- **Broker-specific instrument variants** (`XAUUSDm`, `GOLDm`, mini/micro
  contracts) are supported through `SymbolInfoDouble`/`SymbolInfoInteger`
  everywhere, but you should still confirm `SYMBOL_TRADE_STOPS_LEVEL` and
  spread behaviour for your specific broker before going live.
- One resting pending order at a time (`InpEntryExecutionMode=LimitOrder`);
  the EA does not stack multiple simultaneous OB/FVG limit orders.

## 12. Debugging checklist

- **EA doesn't trade at all:** check the Experts log for
  `WARNING: insufficient historical data` (needs enough M15/M5/M1 bars —
  wait for history to load or scroll the chart left) and confirm "Allow
  live trading" is enabled in the EA's Common tab.
- **"BUY/SELL BLOCKED" spam in the log:** enable
  `InpEnableDetailedLogging=true` and read the reason list — it will name
  the exact missing condition (e.g. "No sell-side liquidity sweep on M1",
  "Spread 42 pts too high", "Daily loss limit reached").
- **No trades even though the dashboard shows a high score:** check
  `Trading: BLOCKED` and `Reason:` on the dashboard panel; usually a
  session/news/spread/daily-limit gate, not the SMC logic itself.
- **FATAL: failed to create ATR/RSI/MACD indicator handles:** verify the
  symbol has enough history for the configured `InpATRPeriod`/
  `InpRSIPeriod`, and that the enabled optional filters
  (`InpUseRSIFilter`, `InpUseMACDFilter`) reference a timeframe with data.
- **Orders rejected with a retcode:** check `Trade.ResultRetcodeDescription()`
  in the Experts log; common causes are an unsupported filling mode (the
  EA auto-detects IOC/FOK/Return from `SYMBOL_FILLING_MODE`, but some
  brokers require a specific one) or a stop distance inside the broker's
  freeze level.
- **Dashboard not visible:** confirm `InpShowDashboard=true` and that no
  other EA/script on the chart uses the same object name prefix
  (`SMCEA_<magic>_`).

## 13. Example log output

```
2026.07.15 08:31:02  SMC-M1-Scalper | Initialized on XAUUSD, timeframe PERIOD_M1. Magic=20260715
2026.07.15 08:34:00  SMC-M1-Scalper | BUY BLOCKED | Score 6/10 | No sell-side liquidity sweep on M1 | No fresh bullish Order Block or valid FVG being retested | Spread 28/350
2026.07.15 08:41:00  SMC-M1-Scalper | SELL BLOCKED | Score 4/10 | M15 bias not bearish | No valid M5 bearish BOS/CHoCH within validity window | Spread 26/350
2026.07.15 09:12:00  SMC-M1-Scalper | BUY OPENED | Lot 0.05 | Entry 2412.35 | SL 2409.80 | TP 2417.45 | Score 12/10
2026.07.15 09:47:00  SMC-M1-Scalper | BREAKEVEN | Ticket 123456789 | SL moved to 2412.40
2026.07.15 10:05:00  SMC-M1-Scalper | PARTIAL TP1 | Ticket 123456789 | Closed 0.02 lots at 1.0R
2026.07.15 10:22:00  SMC-M1-Scalper | TRADE CLOSED | Position 123456789 | P/L 18.40 | Daily P/L 18.40 | Consec.Loss 0
```

## 14. Version history

- **1.00** — Initial release: multi-timeframe SMC bias/structure engine
  (BOS/CHoCH), liquidity sweep + equal-high/low detection, order block and
  FVG detection with mitigation tracking, premium/discount zones, a
  weighted setup-score gate, RSI/MACD/VWAP/tick-volume optional filters,
  Structure/ATR/Hybrid stop-loss, Fixed-RR/Liquidity/Swing/ATR/Hybrid
  take-profit, partial take-profit + breakeven + trailing stop position
  management, risk-based position sizing with no hard-coded pip value,
  daily protection limits persisted via Global Variables, session and
  two-mode news filtering, on-chart dashboard, and a custom `OnTester()`
  optimization criterion. Conservative/Balanced/Aggressive presets
  included.
