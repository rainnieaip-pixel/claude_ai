//+------------------------------------------------------------------+
//|                                SMC_XAUUSD_M1_Scalper_EA.mq5      |
//|  Smart Money Concepts scalping EA for XAUUSD (and broker-        |
//|  specific gold symbols) built on independently recreated         |
//|  price-action logic: multi-timeframe bias, BOS/CHoCH, liquidity  |
//|  sweeps, order blocks, fair value gaps and premium/discount      |
//|  zones. No third-party indicator source is used or required.     |
//|                                                                    |
//|  Sequence: M15 bias -> M5 confirmation -> M1 liquidity sweep ->   |
//|  M1 CHoCH/BOS -> Order Block / FVG retest -> Premium/Discount ->  |
//|  confirmation candle -> risk & execution filters -> entry.        |
//|                                                                    |
//|  Non-repainting notes:                                            |
//|   - All structure (BOS/CHoCH), liquidity, OB and FVG detection    |
//|     use only fully CLOSED candles (index 1+ in a series array).   |
//|   - Once a swing level is consumed by a BOS/CHoCH it is marked    |
//|     used and never reused or moved.                               |
//|   - Signals are evaluated once per new M1 bar and executed        |
//|     immediately (market) or as a resting limit order; Strategy    |
//|     Tester and live behaviour follow the same code path.          |
//|   - Difference vs live: the Strategy Tester fills market orders   |
//|     at the simulated tick price for the chosen model, which can   |
//|     differ slightly from live slippage; this cannot be fully      |
//|     eliminated by any EA.                                         |
//+------------------------------------------------------------------+
#property copyright "SMC XAUUSD M1 Scalper EA"
#property link      ""
#property version   "1.00"
#property strict
#property description "Smart Money Concepts scalping EA for XAUUSD M1 with independently recreated BOS/CHoCH, liquidity sweep, order block and FVG logic."

#include <Trade/Trade.mqh>
#include "Include/SMC_Definitions.mqh"
#include "Include/SMC_SwingDetector.mqh"
#include "Include/SMC_StructureAnalyzer.mqh"
#include "Include/SMC_LiquidityAnalyzer.mqh"
#include "Include/SMC_OrderBlockDetector.mqh"
#include "Include/SMC_FVGDetector.mqh"
#include "Include/SMC_PremiumDiscount.mqh"
#include "Include/SMC_Indicators.mqh"
#include "Include/SMC_RiskManager.mqh"
#include "Include/SMC_SessionNews.mqh"
#include "Include/SMC_Statistics.mqh"
#include "Include/SMC_Dashboard.mqh"
#include "Include/SMC_Logger.mqh"

//====================================================================
// 1. GENERAL SETTINGS
//====================================================================
input group "1. General Settings"
input long     InpMagicNumber            = 20260715;   // Magic number
input string   InpTradeComment           = "SMC-M1";    // Trade comment
input int      InpMaxSlippagePoints      = 30;          // Max slippage (points)

//====================================================================
// 2. MULTI-TIMEFRAME STRUCTURE
//====================================================================
input group "2. Multi-Timeframe Structure"
input int      InpM5ConfirmationValidityBars = 20;      // M5 confirmation validity (bars)
input int      InpM1SignalValidityBars       = 5;       // M1 sweep/CHoCH validity (bars)

//====================================================================
// 3. SWING DETECTION
//====================================================================
input group "3. Swing Detection"
input int      InpInternalSwingLength    = 3;            // M1 internal swing length
input int      InpM5SwingLength          = 5;            // M5 swing length
input int      InpM15SwingLength         = 5;            // M15 swing length
input double   InpMinimumSwingDistanceATR= 0.20;         // Minimum swing distance (x ATR)

//====================================================================
// 4-6. BOS AND CHOCH
//====================================================================
input group "4. Break of Structure / Change of Character"
input double   InpStructureBreakBufferATR   = 0.05;      // BOS buffer (x ATR)
input bool     InpRequireCloseForBreak      = true;      // Require close beyond level
input bool     InpAllowWickBreak            = false;     // Allow wick-only break
input int      InpCHoCHConfirmationBars     = 2;         // CHoCH confirmation bars
input double   InpMinimumCHoCHDisplacementATR = 0.20;    // Min CHoCH displacement (x ATR)
input bool     InpRequireDisplacementCandle = true;      // Require displacement candle for CHoCH

//====================================================================
// 5. LIQUIDITY
//====================================================================
input group "5. Liquidity"
input int      InpLiquidityLookbackBars     = 50;        // Liquidity lookback (bars)
input double   InpLiquiditySweepBufferATR   = 0.03;      // Sweep buffer (x ATR)
input double   InpMaxSweepDistanceATR       = 0.50;      // Max sweep distance (x ATR)
input bool     InpRequireCloseBackInside    = true;      // Require close back inside level
input double   InpEqualHighLowToleranceATR  = 0.05;      // Equal high/low tolerance (x ATR)
input int      InpLiquiditySweepValidityBars= 10;        // Sweep validity (bars)
input double   InpEqualLevelToleranceATR    = 0.05;      // Equal level tolerance (x ATR)
input int      InpMinimumEqualLevelTouches  = 2;         // Min touches for equal level
input int      InpEqualLevelLookbackBars    = 100;       // Equal level lookback (bars)

//====================================================================
// 6. ORDER BLOCKS
//====================================================================
input group "6. Order Blocks"
input int      InpOrderBlockSearchBars      = 15;        // OB search window (bars)
input double   InpMaximumOrderBlockSizeATR  = 1.50;      // Max OB size (x ATR)
input double   InpMinimumDisplacementATR    = 0.50;      // Min displacement for OB (x ATR)
input ENUM_OB_ZONE_MODE      InpOBZoneMode      = OB_ZONE_FULL_RANGE;      // OB zone definition
input ENUM_OB_ENTRY_MODE     InpOBEntryMode     = OB_ENTRY_ZONE_TOUCH;     // OB entry mode
input ENUM_OB_MITIGATION_MODE InpOBMitigationMode = OB_MITIGATION_WICK_TOUCH; // OB mitigation mode
input bool     InpUseFreshOrderBlocksOnly   = true;       // Use fresh order blocks only
input int      InpMaxOrderBlockRetests      = 1;          // Max OB retests
input int      InpOrderBlockValidityBars    = 50;         // OB validity (bars)

//====================================================================
// 7. FAIR VALUE GAPS
//====================================================================
input group "7. Fair Value Gaps"
input double   InpMinimumFVGSizeATR    = 0.10;   // Min FVG size (x ATR)
input double   InpMaximumFVGSizeATR    = 2.00;   // Max FVG size (x ATR)
input int      InpFVGValidityBars      = 30;     // FVG validity (bars)
input double   InpFVGFillThresholdPercent = 50;  // FVG "filled" threshold (%)
input bool     InpRequireFVGDisplacement  = true; // Require displacement candle
input ENUM_FVG_ENTRY_MODE InpFVGEntryMode = FVG_ENTRY_OVERLAP_WITH_OB; // FVG entry mode

//====================================================================
// 8. PREMIUM / DISCOUNT
//====================================================================
input group "8. Premium and Discount"
input bool     InpUsePremiumDiscountFilter   = true;   // Use premium/discount filter
input double   InpBuyMaximumRangePositionPercent  = 55; // Buy: max range position (%)
input double   InpSellMinimumRangePositionPercent = 45; // Sell: min range position (%)
input int      InpDealingRangeLookbackBars   = 100;     // Dealing range lookback (bars)

//====================================================================
// 9. ENTRY SCORE
//====================================================================
input group "9. Entry Score"
input bool     InpUseSetupScore       = true;   // Use setup score gate
input int      InpMinimumEntryScore   = 10;     // Minimum entry score
input bool     InpDisplaySetupScore   = true;   // Display setup score on chart

//====================================================================
// 10. RSI FILTER
//====================================================================
input group "10. RSI Filter (optional)"
input bool     InpUseRSIFilter   = false;
input int      InpRSIPeriod      = 14;
input ENUM_TIMEFRAMES InpRSITimeframe = PERIOD_M1;
input double   InpBuyRSIMinimum  = 50;
input double   InpBuyRSIMaximum  = 70;
input double   InpSellRSIMinimum = 30;
input double   InpSellRSIMaximum = 50;

//====================================================================
// 11. MACD FILTER
//====================================================================
input group "11. MACD Filter (optional)"
input bool     InpUseMACDFilter   = false;
input int      InpMACDFastEMA     = 12;
input int      InpMACDSlowEMA     = 26;
input int      InpMACDSignalPeriod= 9;
input ENUM_TIMEFRAMES InpMACDTimeframe = PERIOD_M1;

//====================================================================
// 12. VWAP FILTER
//====================================================================
input group "12. VWAP Filter (optional)"
input bool     InpUseVWAPFilter = false;
input ENUM_VWAP_RESET InpVWAPResetMode = VWAP_RESET_DAILY;

//====================================================================
// 13. VOLUME
//====================================================================
input group "13. Tick Volume"
input bool     InpUseTickVolumeFilter  = false;
input int      InpVolumeAveragePeriod  = 20;
input double   InpMinimumVolumeMultiplier = 1.20;

//====================================================================
// 14. STOP LOSS
//====================================================================
input group "14. Stop Loss"
input ENUM_SL_MODE InpStopLossMode   = SL_MODE_HYBRID;
input int      InpATRPeriod          = 14;
input double   InpStopATRMultiplier  = 1.20;
input double   InpStopBufferATR      = 0.10;
input double   InpMinimumStopATR     = 0.50;
input double   InpMaximumStopATR     = 3.00;
input double   InpMaximumStopDistancePoints = 0;   // 0 = no cap
input double   InpMinimumStopDistancePoints = 0;   // 0 = broker minimum only

//====================================================================
// 15. TAKE PROFIT
//====================================================================
input group "15. Take Profit"
input ENUM_TP_MODE InpTakeProfitMode   = TP_MODE_HYBRID;
input double   InpRiskRewardRatio      = 2.0;
input double   InpTakeProfitATRMultiplier = 2.0;
input double   InpMinimumAcceptableRR  = 1.50;

//====================================================================
// 16. POSITION MANAGEMENT
//====================================================================
input group "16. Position Management"
input bool     InpUsePartialTakeProfit = true;
input double   InpTP1_RR              = 1.0;
input double   InpTP1_ClosePercent    = 50;
input double   InpTP2_RR              = 2.0;
input double   InpTP2_ClosePercent    = 30;
input double   InpMoveToBreakevenAtRR = 1.0;
input double   InpBreakevenOffsetPoints = 5;
input bool     InpUseTrailingStop     = true;
input ENUM_TRAIL_MODE InpTrailingMode = TRAIL_MODE_ATR;
input double   InpTrailingStartRR     = 1.5;
input double   InpTrailingATRMultiplier = 1.0;
input double   InpTrailingStepPoints  = 10;

//====================================================================
// 17. RISK MANAGEMENT
//====================================================================
input group "17. Risk Management"
input ENUM_RISK_MODE InpRiskMode   = RISK_MODE_PERCENT_BALANCE;
input double   InpFixedLotSize     = 0.01;
input double   InpRiskPercentPerTrade = 0.50;
input double   InpMaximumLotSize   = 0;   // 0 = symbol max
input double   InpMinimumLotSize   = 0;   // 0 = symbol min
input int      InpMaximumOpenPositions       = 1;
input int      InpMaximumPositionsPerDirection = 1;

//====================================================================
// 18. DAILY PROTECTION
//====================================================================
input group "18. Daily Protection"
input int      InpMaximumTradesPerDay     = 5;
input int      InpMaximumTradesPerSession = 3;
input int      InpMaximumConsecutiveLosses= 3;
input int      InpMaximumLossesPerDay     = 3;
input double   InpMaximumDailyLossPercent = 2.0;
input double   InpDailyProfitTargetPercent= 3.0;
input int      InpCooldownMinutesAfterLoss= 30;
input int      InpMinimumMinutesBetweenTrades = 10;

//====================================================================
// 19. SPREAD AND SLIPPAGE
//====================================================================
input group "19. Spread and Slippage"
input double   InpMaximumSpreadPoints     = 350;   // Gold spreads run wide - broker dependent
input double   InpMaximumSpreadATRPercent = 15.0;
input bool     InpRecheckSpreadBeforeOrder= true;

//====================================================================
// 20. SESSIONS
//====================================================================
input group "20. Sessions"
input bool     InpUseSessionFilter  = true;
input int      InpBrokerGMTOffset   = 0;     // Broker server time minus GMT (hours)
input int      InpLondonStartHour   = 7;     // GMT
input int      InpLondonEndHour     = 16;    // GMT
input int      InpNewYorkStartHour  = 12;    // GMT
input int      InpNewYorkEndHour    = 21;    // GMT
input bool     InpTradeLondonSession   = true;
input bool     InpTradeNewYorkSession  = true;
input bool     InpTradeAsianSession    = false;
input int      InpAvoidFirstMinutesAfterOpen = 5;
input int      InpAvoidLastMinutesBeforeClose= 10;

//====================================================================
// 21. NEWS FILTER
//====================================================================
input group "21. News Filter"
input bool     InpUseNewsFilter      = false;
input string   InpNewsCurrencies     = "USD";
input bool     InpBlockHighImpactNews  = true;
input bool     InpBlockMediumImpactNews= false;
input int      InpMinutesBeforeNews  = 30;
input int      InpMinutesAfterNews   = 30;
input string   InpManualBlockedTimes = ""; // "YYYY.MM.DD HH:MM;YYYY.MM.DD HH:MM"

//====================================================================
// 22. VOLATILITY
//====================================================================
input group "22. Volatility"
input bool     InpUseVolatilityFilter = true;
input double   InpMinimumATRPoints    = 15;
input double   InpMaximumATRPoints    = 800;
input double   InpMaximumEntryCandleATR = 2.0;
input double   InpMaximumRecentRangeATR = 5.0;

//====================================================================
// 23. PENDING ORDERS
//====================================================================
input group "23. Pending Orders"
input ENUM_EXEC_MODE InpEntryExecutionMode = EXEC_MODE_MARKET;
input int      InpPendingOrderExpiryBars   = 10;
input bool     InpCancelPendingOnStructureInvalidation = true;
input bool     InpCancelPendingOutsideSession = true;
input bool     InpCancelPendingBeforeNews     = true;

//====================================================================
// 24. DASHBOARD
//====================================================================
input group "24. Dashboard"
input bool     InpShowDashboard        = true;
input bool     InpShowStructureObjects = true;
input bool     InpShowOrderBlocks      = true;
input bool     InpShowFVG              = true;
input bool     InpShowLiquidityLevels  = true;
input int      InpMaximumObjectsOnChart= 200;

//====================================================================
// 25. ALERTS AND LOGGING
//====================================================================
input group "25. Alerts and Logging"
input bool     InpEnablePopupAlert     = false;
input bool     InpEnablePushNotification = false;
input bool     InpEnableEmailAlert     = false;
input bool     InpEnableSoundAlert     = false;
input bool     InpEnableDetailedLogging= true;

//====================================================================
// GLOBAL OBJECTS
//====================================================================
CTrade               Trade;
CStructureAnalyzer    M15Structure, M5Structure, M1Structure;
CLiquidityAnalyzer     Liquidity;
COrderBlockDetector    OrderBlocks;
CFVGDetector           FVGs;
CPremiumDiscountAnalyzer PremiumDiscount;
CIndicatorSuite         Indicators;
CRiskManager            RiskMgr;
CSessionManager         SessionMgr;
CNewsFilter             NewsFilterMgr;
CStatisticsManager      Stats;
CChartDashboard         Dashboard;
CTradeLogger            Logger;

string   g_symbol;
datetime g_lastM1BarTime=0, g_lastM5BarTime=0, g_lastM15BarTime=0;
bool     g_initOk=false;

//--- per-position management state (partial TP / breakeven / trailing) ------
struct ManagedPosition
  {
   ulong    ticket;
   bool     isBuy;
   double   entryPrice;
   double   initialStop;
   double   initialRiskPrice;   // |entry-initialStop|, frozen at open
   bool     tp1Done;
   bool     tp2Done;
   bool     beDone;
  };
ManagedPosition g_managed[];

//--- duplicate-signal protection: remember which liquidity/OB/FVG events were already traded
datetime g_lastSweepTraded=0;
datetime g_lastOBTraded=0;
datetime g_lastFVGTraded=0;
datetime g_lastStopLossTime=0;

//--- pending order tracking (one at a time) ----------------------------------
ulong    g_pendingTicket=0;
datetime g_pendingPlacedBarTime=0;
bool     g_pendingIsBuy=false;

//--- forward declarations ----------------------------------------------------
bool  IsNewBar(const ENUM_TIMEFRAMES tf,datetime &lastTime);
void  RefreshAnalysis(const bool newM1,const bool newM5,const bool newM15);
void  ManageOpenPositions();
void  EvaluateEntrySignals();
void  UpdateDashboard();
void  HandlePendingOrders();
int   FindManagedIndex(const ulong ticket);
void  RemoveManagedPosition(const ulong ticket);

//+------------------------------------------------------------------+
//| Expert initialization function                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_symbol = _Symbol; // always trade the symbol of the attached chart

   Trade.SetExpertMagicNumber(InpMagicNumber);
   Trade.SetDeviationInPoints((ulong)InpMaxSlippagePoints);
   // Pick a broker-supported order filling mode explicitly rather than assuming
   // FOK, since many gold CFD brokers only support IOC or Return.
   long fillingMask = SymbolInfoInteger(g_symbol,SYMBOL_FILLING_MODE);
   ENUM_ORDER_TYPE_FILLING fillingMode = ORDER_FILLING_RETURN;
   if((fillingMask & SYMBOL_FILLING_IOC)!=0)      fillingMode=ORDER_FILLING_IOC;
   else if((fillingMask & SYMBOL_FILLING_FOK)!=0) fillingMode=ORDER_FILLING_FOK;
   Trade.SetTypeFilling(fillingMode);
   Trade.SetAsyncMode(false);

   Logger.Init("SMC-M1-Scalper",InpEnablePopupAlert,InpEnablePushNotification,InpEnableEmailAlert,
               InpEnableSoundAlert,InpEnableDetailedLogging);

   string upperSym=g_symbol; StringToUpper(upperSym);
   if(StringFind(upperSym,"XAU")<0 && StringFind(upperSym,"GOLD")<0)
      Logger.LogAlways(StringFormat("WARNING: symbol '%s' does not look like a gold symbol. EA will still run using this chart's symbol.",g_symbol));

   RiskMgr.Init(g_symbol);
   SessionMgr.Init(InpBrokerGMTOffset,InpLondonStartHour,InpLondonEndHour,InpNewYorkStartHour,InpNewYorkEndHour,
                    InpTradeLondonSession,InpTradeNewYorkSession,InpTradeAsianSession,
                    InpAvoidFirstMinutesAfterOpen,InpAvoidLastMinutesBeforeClose);
   NewsFilterMgr.Init(InpUseNewsFilter,InpBlockHighImpactNews,InpBlockMediumImpactNews,
                       InpMinutesBeforeNews,InpMinutesAfterNews,InpManualBlockedTimes);
   Stats.Init(g_symbol,InpMagicNumber);

   Dashboard.Init("SMCEA_"+IntegerToString((int)InpMagicNumber)+"_",ChartID(),InpMaximumObjectsOnChart);

   // Minimum swing distance is expressed as a multiple of ATR (InpMinimumSwingDistanceATR).
   // It cannot be converted to a fixed point value at init time because ATR changes over
   // time, so each detector starts with a zero filter and RefreshAnalysis() re-applies the
   // correct ATR-derived point distance every bar via CSwingDetector::SetMinDistancePoints().
   M15Structure.Init(g_symbol,PERIOD_M15,InpM15SwingLength,0,
                      InpStructureBreakBufferATR,InpRequireCloseForBreak,InpAllowWickBreak,
                      InpCHoCHConfirmationBars,InpMinimumCHoCHDisplacementATR,InpRequireDisplacementCandle);
   M5Structure.Init(g_symbol,PERIOD_M5,InpM5SwingLength,0,
                     InpStructureBreakBufferATR,InpRequireCloseForBreak,InpAllowWickBreak,
                     InpCHoCHConfirmationBars,InpMinimumCHoCHDisplacementATR,InpRequireDisplacementCandle);
   M1Structure.Init(g_symbol,PERIOD_M1,InpInternalSwingLength,0,
                     InpStructureBreakBufferATR,InpRequireCloseForBreak,InpAllowWickBreak,
                     InpCHoCHConfirmationBars,InpMinimumCHoCHDisplacementATR,InpRequireDisplacementCandle);

   Liquidity.Init(g_symbol,PERIOD_M1,InpLiquidityLookbackBars,InpLiquiditySweepBufferATR,InpMaxSweepDistanceATR,
                   InpRequireCloseBackInside,InpEqualLevelToleranceATR,InpMinimumEqualLevelTouches);

   OrderBlocks.Init(g_symbol,PERIOD_M1,InpOrderBlockSearchBars,InpMaximumOrderBlockSizeATR,InpMinimumDisplacementATR,
                     InpOBZoneMode,InpOBMitigationMode,InpUseFreshOrderBlocksOnly,InpMaxOrderBlockRetests,
                     InpOrderBlockValidityBars);

   FVGs.Init(g_symbol,PERIOD_M1,InpMinimumFVGSizeATR,InpMaximumFVGSizeATR,InpFVGValidityBars,
             InpFVGFillThresholdPercent,InpRequireFVGDisplacement);

   PremiumDiscount.Init(InpDealingRangeLookbackBars);

   Indicators.Init(g_symbol);
   if(!Indicators.CreateATRHandles(InpATRPeriod))
     {
      Logger.LogAlways("FATAL: failed to create ATR indicator handles.");
      return(INIT_FAILED);
     }
   if(InpUseRSIFilter && !Indicators.CreateRSIHandle(InpRSIPeriod,InpRSITimeframe))
     {
      Logger.LogAlways("FATAL: failed to create RSI indicator handle.");
      return(INIT_FAILED);
     }
   if(InpUseMACDFilter && !Indicators.CreateMACDHandle(InpMACDFastEMA,InpMACDSlowEMA,InpMACDSignalPeriod,InpMACDTimeframe))
     {
      Logger.LogAlways("FATAL: failed to create MACD indicator handle.");
      return(INIT_FAILED);
     }

   if(Bars(g_symbol,PERIOD_M15) < InpM15SwingLength*2+20 ||
      Bars(g_symbol,PERIOD_M5)  < InpM5SwingLength*2+20  ||
      Bars(g_symbol,PERIOD_M1)  < InpInternalSwingLength*2+20)
      Logger.LogAlways("WARNING: insufficient historical data on one or more timeframes at startup. EA will wait for enough bars before trading.");

   ArrayResize(g_managed,0);
   g_initOk=true;
   Logger.LogAlways(StringFormat("Initialized on %s, timeframe %s. Magic=%d",g_symbol,EnumToString((ENUM_TIMEFRAMES)Period()),(int)InpMagicNumber));
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   Indicators.ReleaseAll();
   Dashboard.RemoveAll();
  }

//+------------------------------------------------------------------+
//| New-bar detector for an arbitrary timeframe                       |
//+------------------------------------------------------------------+
bool IsNewBar(const ENUM_TIMEFRAMES tf,datetime &lastTime)
  {
   datetime t[1];
   if(CopyTime(g_symbol,tf,0,1,t) < 1) return false;
   if(t[0]!=lastTime) { lastTime=t[0]; return true; }
   return false;
  }

//+------------------------------------------------------------------+
//| Recompute structure/liquidity/OB/FVG state for the timeframes     |
//| that just closed a new bar. Keeps per-tick work minimal.          |
//+------------------------------------------------------------------+
void RefreshAnalysis(const bool newM1,const bool newM5,const bool newM15)
  {
   double atrM1=0,atrM5=0,atrM15=0;
   Indicators.GetATR(PERIOD_M1,atrM1);
   Indicators.GetATR(PERIOD_M5,atrM5);
   Indicators.GetATR(PERIOD_M15,atrM15);

   if(newM15 && atrM15>0)
     {
      M15Structure.Swings().SetMinDistancePoints(atrM15*InpMinimumSwingDistanceATR/_Point);
      M15Structure.Update(atrM15);
     }
   if(newM5 && atrM5>0)
     {
      M5Structure.Swings().SetMinDistancePoints(atrM5*InpMinimumSwingDistanceATR/_Point);
      M5Structure.Update(atrM5);
     }
   if(newM1 && atrM1>0)
     {
      M1Structure.Swings().SetMinDistancePoints(atrM1*InpMinimumSwingDistanceATR/_Point);
      datetime prevBOS=M1Structure.LastBOS().time, prevCHoCH=M1Structure.LastCHoCH().time;
      M1Structure.Update(atrM1);

      if(M1Structure.LastBOS().time!=prevBOS && M1Structure.LastBOS().time>0)
        {
         bool bull=(M1Structure.LastBOS().type==STRUCT_EVENT_BOS_BULL);
         OrderBlocks.DetectFromEvent(M1Structure.LastBOS().time,bull,atrM1);
        }
      if(M1Structure.LastCHoCH().time!=prevCHoCH && M1Structure.LastCHoCH().time>0)
        {
         bool bull=(M1Structure.LastCHoCH().type==STRUCT_EVENT_CHOCH_BULL);
         OrderBlocks.DetectFromEvent(M1Structure.LastCHoCH().time,bull,atrM1);
        }

      OrderBlocks.UpdateState();
      FVGs.Update(atrM1);
      Liquidity.UpdateEqualLevels(M1Structure.Swings(),atrM1,InpEqualLevelLookbackBars);
      Indicators.UpdateVWAP(InpVWAPResetMode,InpBrokerGMTOffset);
     }
  }

//+------------------------------------------------------------------+
//| Small formatting / helper utilities                               |
//+------------------------------------------------------------------+
string BiasToString(const ENUM_BIAS b)
  {
   if(b==BIAS_BULLISH) return "BULLISH";
   if(b==BIAS_BEARISH) return "BEARISH";
   return "NEUTRAL";
  }

string StructEventToString(const StructureEvent &e)
  {
   switch(e.type)
     {
      case STRUCT_EVENT_BOS_BULL:   return StringFormat("Bull BOS @ %s",DoubleToString(e.level,_Digits));
      case STRUCT_EVENT_BOS_BEAR:   return StringFormat("Bear BOS @ %s",DoubleToString(e.level,_Digits));
      case STRUCT_EVENT_CHOCH_BULL: return StringFormat("Bull CHoCH @ %s",DoubleToString(e.level,_Digits));
      case STRUCT_EVENT_CHOCH_BEAR: return StringFormat("Bear CHoCH @ %s",DoubleToString(e.level,_Digits));
      default: return "None";
     }
  }

//--- count open positions for this symbol+magic, split by direction
void GetPositionCounts(int &total,int &buys,int &sells)
  {
   total=0; buys=0; sells=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL)!=g_symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      total++;
      if(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY) buys++; else sells++;
     }
  }

//--- nearest opposing swing point beyond fromPrice, used for swing-based TP
bool NearestSwingTarget(CSwingDetector *swings,const bool wantAbove,const double fromPrice,double &target)
  {
   bool found=false;
   if(wantAbove)
     {
      SwingPoint sp;
      for(int i=0;i<swings.HighCount();i++)
         if(swings.GetHigh(i,sp) && sp.price>fromPrice && (!found || sp.price<target)) { target=sp.price; found=true; }
     }
   else
     {
      SwingPoint sp;
      for(int i=0;i<swings.LowCount();i++)
         if(swings.GetLow(i,sp) && sp.price<fromPrice && (!found || sp.price>target)) { target=sp.price; found=true; }
     }
   return found;
  }

//+------------------------------------------------------------------+
//| Stop-loss builder shared by buy/sell setups.                      |
//| Returns false (with reason) if the resulting distance exceeds the |
//| configured maximum - the trade must then be rejected outright.    |
//+------------------------------------------------------------------+
bool ComputeStopLoss(const bool isBuy,const double entryPrice,const double structureLevel,
                      const double atrM1,double &stopPrice,string &rejectReason)
  {
   double structDist=0,atrDist=0;
   if(isBuy)
     {
      structDist = entryPrice - RiskMgr.StructureStopBuy(structureLevel,atrM1,InpStopBufferATR);
      atrDist    = entryPrice - RiskMgr.ATRStopBuy(entryPrice,atrM1,InpStopATRMultiplier);
     }
   else
     {
      structDist = RiskMgr.StructureStopSell(structureLevel,atrM1,InpStopBufferATR) - entryPrice;
      atrDist    = RiskMgr.ATRStopSell(entryPrice,atrM1,InpStopATRMultiplier) - entryPrice;
     }
   structDist=MathAbs(structDist); atrDist=MathAbs(atrDist);

   double rawDist;
   if(InpStopLossMode==SL_MODE_STRUCTURE) rawDist=structDist;
   else if(InpStopLossMode==SL_MODE_ATR)  rawDist=atrDist;
   else rawDist=MathMax(structDist,atrDist); // Hybrid = larger (safer) distance

   double minAllowed=MathMax(InpMinimumStopATR*atrM1, RiskMgr.MinStopDistancePrice());
   if(InpMinimumStopDistancePoints>0) minAllowed=MathMax(minAllowed,InpMinimumStopDistancePoints*_Point);

   double maxAllowed=InpMaximumStopATR*atrM1;
   if(InpMaximumStopDistancePoints>0) maxAllowed=MathMin(maxAllowed,InpMaximumStopDistancePoints*_Point);

   if(maxAllowed>0 && rawDist>maxAllowed)
     {
      rejectReason=StringFormat("Stop distance %.1f pts exceeds maximum %.1f pts",rawDist/_Point,maxAllowed/_Point);
      return false;
     }
   double finalDist=MathMax(rawDist,minAllowed);
   stopPrice = isBuy ? entryPrice-finalDist : entryPrice+finalDist;
   stopPrice = RiskMgr.NormalizePrice(stopPrice);
   rejectReason="";
   return true;
  }

//+------------------------------------------------------------------+
//| Take-profit builder shared by buy/sell setups.                    |
//+------------------------------------------------------------------+
double ComputeTakeProfit(const bool isBuy,const double entryPrice,const double stopPrice,const double atrM1)
  {
   double target=0; bool found=false;

   if(InpTakeProfitMode==TP_MODE_FIXED_RR)
     {
      target=RiskMgr.FixedRRTarget(entryPrice,stopPrice,InpRiskRewardRatio,isBuy);
      found=true;
     }
   else if(InpTakeProfitMode==TP_MODE_ATR_TARGET)
     {
      target = isBuy ? entryPrice+atrM1*InpTakeProfitATRMultiplier : entryPrice-atrM1*InpTakeProfitATRMultiplier;
      found=true;
     }
   else if(InpTakeProfitMode==TP_MODE_LIQUIDITY_TARGET)
     {
      found=Liquidity.NearestLiquidityTarget(isBuy,entryPrice,target);
     }
   else if(InpTakeProfitMode==TP_MODE_SWING_TARGET)
     {
      found=NearestSwingTarget(M5Structure.Swings(),isBuy,entryPrice,target);
     }
   else // Hybrid: prefer the nearest valid structural target that still clears MinimumAcceptableRR
     {
      double candidates[]; int cnt=0;
      double t;
      ArrayResize(candidates,6);
      if(Liquidity.NearestLiquidityTarget(isBuy,entryPrice,t))         candidates[cnt++]=t;
      if(NearestSwingTarget(M5Structure.Swings(),isBuy,entryPrice,t))  candidates[cnt++]=t;
      if(OrderBlocks.NearestOpposing(!isBuy,entryPrice,t))             candidates[cnt++]=t; // opposing OB colour
      if(FVGs.NearestOpposing(!isBuy,entryPrice,t))                    candidates[cnt++]=t;
      double best=0; bool bestFound=false;
      for(int i=0;i<cnt;i++)
        {
         double rr=RiskMgr.CalcRR(entryPrice,stopPrice,candidates[i]);
         if(rr>=InpMinimumAcceptableRR)
           {
            if(!bestFound || (isBuy && candidates[i]<best) || (!isBuy && candidates[i]>best))
              { best=candidates[i]; bestFound=true; }
           }
        }
      if(bestFound) { target=best; found=true; }
     }

   if(!found)
      target=RiskMgr.FixedRRTarget(entryPrice,stopPrice,InpRiskRewardRatio,isBuy);

   return RiskMgr.NormalizePrice(target);
  }

//+------------------------------------------------------------------+
//| Result of a Buy/Sell setup evaluation, including the setup score  |
//| breakdown and everything needed to place the trade if approved.   |
//+------------------------------------------------------------------+
struct SetupResult
  {
   bool                 mandatoryPassed;
   bool                 scorePassed;
   int                  score;
   int                  requiredScore;
   string               failReasons;
   double               entryPrice;
   double               stopPrice;
   double               takeProfit;
   bool                 useOB;
   OrderBlockInfo       ob;
   bool                 useFVG;
   FVGInfo              fvg;
   bool                 hasSweep;
   LiquiditySweepResult sweep;
  };

void AddFail(string &reasons,const string txt) { reasons += (StringLen(reasons)>0 ? " | " : "") + txt; }

//+------------------------------------------------------------------+
//| Evaluate a bullish (Buy) setup end-to-end.                        |
//+------------------------------------------------------------------+
bool EvaluateBuySetup(SetupResult &res)
  {
   // SetupResult auto-initializes (numeric fields to 0, strings to "") on declaration
   res.requiredScore=InpMinimumEntryScore;
   string fails="";
   int score=0;

   double atrM1=0; Indicators.GetATR(PERIOD_M1,atrM1);
   double ask=SymbolInfoDouble(g_symbol,SYMBOL_ASK), bid=SymbolInfoDouble(g_symbol,SYMBOL_BID);

   //--- 1) M15 bias
   bool m15Ok = (M15Structure.Bias()==BIAS_BULLISH);
   if(m15Ok) score+=2; else AddFail(fails,"M15 bias not bullish");

   //--- 2) M5 confirmation
   bool m5BosOk   = (M5Structure.LastBOS().type==STRUCT_EVENT_BOS_BULL)   && M5Structure.BarsSince(M5Structure.LastBOS().time)<=InpM5ConfirmationValidityBars;
   bool m5ChochOk = (M5Structure.LastCHoCH().type==STRUCT_EVENT_CHOCH_BULL) && M5Structure.BarsSince(M5Structure.LastCHoCH().time)<=InpM5ConfirmationValidityBars;
   bool m5Ok = (M5Structure.Bias()==BIAS_BULLISH) && (m5BosOk || m5ChochOk);
   if(m5Ok) score+=2; else AddFail(fails,"No valid M5 bullish BOS/CHoCH within validity window");

   //--- 3) M1 liquidity sweep (sell-side)
   LiquiditySweepResult sweep;
   bool sweepOk = Liquidity.ScanSweep(M1Structure.Swings(),atrM1,InpLiquiditySweepValidityBars,sweep) && sweep.bullishSweep;
   if(sweepOk) { score+=2; res.hasSweep=true; res.sweep=sweep; } else AddFail(fails,"No sell-side liquidity sweep on M1");

   //--- 4) M1 CHoCH / micro-BOS confirming the reversal, occurring at/after the sweep
   bool m1BosOk   = (M1Structure.LastBOS().type==STRUCT_EVENT_BOS_BULL)   && M1Structure.BarsSince(M1Structure.LastBOS().time)<=InpM1SignalValidityBars   && (!sweepOk || M1Structure.LastBOS().time>=sweep.time);
   bool m1ChochOk = (M1Structure.LastCHoCH().type==STRUCT_EVENT_CHOCH_BULL) && M1Structure.BarsSince(M1Structure.LastCHoCH().time)<=InpM1SignalValidityBars && (!sweepOk || M1Structure.LastCHoCH().time>=sweep.time);
   bool m1Ok = m1BosOk || m1ChochOk;
   if(m1Ok) score+=2; else AddFail(fails,"No M1 bullish CHoCH/micro-BOS after the sweep");

   //--- 5) Premium/Discount zone
   DealingRange range;
   bool rangeOk=PremiumDiscount.ComputeRange(M1Structure.Swings(),range);
   double posPct = rangeOk ? PremiumDiscount.RangePositionPercent(range,ask) : 50.0;
   bool pdAligned = rangeOk && posPct<=InpBuyMaximumRangePositionPercent;
   bool pdOk = !InpUsePremiumDiscountFilter || pdAligned;
   if(pdAligned) score+=1;
   if(!pdOk) AddFail(fails,StringFormat("Price not in Discount zone (%.1f%%)",posPct));

   //--- 6) Order Block / FVG retest
   OrderBlockInfo ob; bool obFound=OrderBlocks.FindRetestable(true,ask,ob);
   FVGInfo fvg; bool fvgFound=FVGs.FindRetestable(true,ask,fvg);
   bool overlap = obFound && fvgFound && !(ob.zoneHigh<fvg.bottom || ob.zoneLow>fvg.top);
   bool zoneOk = obFound || fvgFound;
   if(obFound && ob.fresh) score+=1;
   if(fvgFound) score+=1;
   if(overlap) score+=2;
   if(!zoneOk) AddFail(fails,"No fresh bullish Order Block or valid FVG being retested");
   res.useOB=obFound; res.ob=ob; res.useFVG=fvgFound; res.fvg=fvg;

   //--- 7) Confirmation candle + displacement strength (last CLOSED M1 candle)
   MqlRates r[]; ArraySetAsSeries(r,true);
   bool haveRates = CopyRates(g_symbol,PERIOD_M1,0,3,r)>=2;
   bool confirmCandleOk = haveRates && r[1].close>r[1].open;
   if(confirmCandleOk) score+=1; else AddFail(fails,"Confirmation candle did not close bullish");
   bool displacementOk = haveRates && MathAbs(r[1].close-r[1].open) >= atrM1*InpMinimumDisplacementATR;
   if(displacementOk) score+=1;

   //--- optional filters (mandatory when enabled, always score when aligned) --
   bool rsiGateOk=true;
   if(InpUseRSIFilter)
     {
      double rsi;
      if(Indicators.GetRSI(rsi))
        {
         rsiGateOk = (rsi>=InpBuyRSIMinimum && rsi<=InpBuyRSIMaximum);
         if(rsiGateOk) score+=1; else AddFail(fails,StringFormat("RSI %.1f outside bullish range",rsi));
        }
     }
   bool macdGateOk=true;
   if(InpUseMACDFilter)
     {
      double hNow,hPrev;
      if(Indicators.GetMACDHistogram(hNow,hPrev))
        {
         macdGateOk = (hNow>0 || hNow>hPrev);
         if(macdGateOk) score+=1; else AddFail(fails,"MACD not bullish/improving");
        }
     }
   bool vwapGateOk=true;
   if(InpUseVWAPFilter && Indicators.VWAPReady())
     {
      double vwap=Indicators.VWAP();
      vwapGateOk = (bid>vwap) || (sweepOk && r[1].close>vwap);
      if(vwapGateOk) score+=1; else AddFail(fails,"Price below VWAP without reclaim");
     }
   bool volumeGateOk=true;
   if(InpUseTickVolumeFilter)
     {
      bool expanded=false;
      if(Indicators.TickVolumeExpanded(PERIOD_M1,InpVolumeAveragePeriod,InpMinimumVolumeMultiplier,expanded))
        {
         volumeGateOk=expanded;
         if(volumeGateOk) score+=1; else AddFail(fails,"Tick volume did not expand on displacement candle");
        }
     }

   //--- 8) Spread
   double spreadPts = (ask-bid)/_Point;
   bool spreadOk = spreadPts<=InpMaximumSpreadPoints && (InpMaximumSpreadATRPercent<=0 || atrM1<=0 || spreadPts<=(atrM1/_Point)*InpMaximumSpreadATRPercent/100.0);
   if(!spreadOk) AddFail(fails,StringFormat("Spread %.1f pts too high",spreadPts));

   //--- 9) Session
   string sessionName; bool sessionOk = !InpUseSessionFilter || SessionMgr.IsTradingAllowed(TimeCurrent(),sessionName);
   if(!sessionOk) AddFail(fails,"Outside allowed trading session");

   //--- 10) Volatility
   double atrPts=atrM1/_Point;
   bool volOk = !InpUseVolatilityFilter || (atrPts>=InpMinimumATRPoints && atrPts<=InpMaximumATRPoints);
   bool candleTooLarge = haveRates && (r[1].high-r[1].low) > atrM1*InpMaximumEntryCandleATR;
   if(!volOk) AddFail(fails,"ATR outside allowed volatility range");
   if(candleTooLarge) { volOk=false; AddFail(fails,"Entry candle too extended vs ATR - avoiding chase"); }

   //--- 11) No conflicting position / position caps
   int total,buys,sells; GetPositionCounts(total,buys,sells);
   bool posOk = (sells==0) && total<InpMaximumOpenPositions && buys<InpMaximumPositionsPerDirection;
   if(!posOk) AddFail(fails,"Conflicting or maximum positions already open");

   //--- 12) Daily protection
   string blockReason;
   bool dailyOk = Stats.CanTrade(InpMaximumTradesPerDay,InpMaximumLossesPerDay,InpMaximumConsecutiveLosses,
                                  InpMaximumDailyLossPercent,InpDailyProfitTargetPercent,
                                  InpCooldownMinutesAfterLoss,InpMinimumMinutesBetweenTrades,
                                  InpMaximumTradesPerSession,blockReason);
   if(!dailyOk) AddFail(fails,blockReason);

   //--- 13) News filter
   string newsReason; bool newsBlocked=NewsFilterMgr.IsBlocked(TimeCurrent(),InpNewsCurrencies,newsReason);
   if(newsBlocked) AddFail(fails,"News window: "+newsReason);

   //--- 14) Duplicate-signal protection (one trade per liquidity/OB/FVG event)
   bool dupOk = true;
   if(sweepOk && sweep.time==g_lastSweepTraded) { dupOk=false; AddFail(fails,"Liquidity sweep already traded"); }
   if(obFound && ob.time==g_lastOBTraded)       { dupOk=false; AddFail(fails,"Order Block already traded"); }
   if(fvgFound && fvg.time==g_lastFVGTraded)    { dupOk=false; AddFail(fails,"FVG already traded"); }

   res.score=score;
   res.mandatoryPassed = m15Ok && m5Ok && sweepOk && m1Ok && pdOk && zoneOk && confirmCandleOk &&
                          rsiGateOk && macdGateOk && vwapGateOk && volumeGateOk &&
                          spreadOk && sessionOk && volOk && posOk && dailyOk && !newsBlocked && dupOk;
   res.scorePassed = !InpUseSetupScore || score>=InpMinimumEntryScore;
   res.failReasons=fails;

   if(res.mandatoryPassed && res.scorePassed)
     {
      res.entryPrice=ask;
      string rejectReason;
      double structureLevel = MathMin(sweepOk?sweep.extremePrice:ask, obFound?ob.zoneLow:ask);
      if(!ComputeStopLoss(true,res.entryPrice,structureLevel,atrM1,res.stopPrice,rejectReason))
        {
         res.mandatoryPassed=false;
         AddFail(res.failReasons,rejectReason);
         return false;
        }
      res.takeProfit=ComputeTakeProfit(true,res.entryPrice,res.stopPrice,atrM1);
      double rr=RiskMgr.CalcRR(res.entryPrice,res.stopPrice,res.takeProfit);
      if(rr<InpMinimumAcceptableRR)
        {
         res.mandatoryPassed=false;
         AddFail(res.failReasons,StringFormat("RR %.2f below minimum %.2f",rr,InpMinimumAcceptableRR));
         return false;
        }
      return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
//| Position sizing + market order execution                         |
//+------------------------------------------------------------------+
void ExecuteMarketOrder(const bool isBuy,SetupResult &res)
  {
   double stopDist=MathAbs(res.entryPrice-res.stopPrice);
   double lot=RiskMgr.CalcLotFromRisk(InpRiskMode,InpRiskPercentPerTrade,InpFixedLotSize,stopDist,
                                        InpMinimumLotSize,InpMaximumLotSize);
   if(lot<RiskMgr.MinLot())
     {
      Logger.Notify(StringFormat("%s BLOCKED | Lot size computed below broker minimum (%.2f)",isBuy?"BUY":"SELL",lot));
      return;
     }

   if(InpRecheckSpreadBeforeOrder)
     {
      double ask=SymbolInfoDouble(g_symbol,SYMBOL_ASK), bid=SymbolInfoDouble(g_symbol,SYMBOL_BID);
      double spreadPts=(ask-bid)/_Point;
      if(spreadPts>InpMaximumSpreadPoints)
        {
         Logger.Notify(StringFormat("%s BLOCKED | Spread widened to %.1f pts before send",isBuy?"BUY":"SELL",spreadPts));
         return;
        }
     }

   bool sent = isBuy
      ? Trade.Buy(lot,g_symbol,0,res.stopPrice,res.takeProfit,InpTradeComment)
      : Trade.Sell(lot,g_symbol,0,res.stopPrice,res.takeProfit,InpTradeComment);

   if(!sent)
     {
      Logger.Notify(StringFormat("%s ORDER REJECTED | retcode=%d %s",isBuy?"BUY":"SELL",
                     Trade.ResultRetcode(),Trade.ResultRetcodeDescription()));
      return;
     }

   ulong ticket=Trade.ResultOrder();
   if(ticket==0) ticket=Trade.ResultDeal();

   int n=ArraySize(g_managed); ArrayResize(g_managed,n+1);
   g_managed[n].ticket=ticket; g_managed[n].isBuy=isBuy; g_managed[n].entryPrice=res.entryPrice;
   g_managed[n].initialStop=res.stopPrice; g_managed[n].initialRiskPrice=stopDist;
   g_managed[n].tp1Done=false; g_managed[n].tp2Done=false; g_managed[n].beDone=false;

   if(res.hasSweep) g_lastSweepTraded=res.sweep.time;
   if(res.useOB)     g_lastOBTraded=res.ob.time;
   if(res.useFVG)    g_lastFVGTraded=res.fvg.time;

   Dashboard.DrawTradeLine("Entry",res.entryPrice,clrWhite);
   Dashboard.DrawTradeLine("SL",res.stopPrice,clrRed);
   Dashboard.DrawTradeLine("TP1",res.takeProfit,clrLime);

   Logger.Notify(StringFormat("%s OPENED | Lot %.2f | Entry %.2f | SL %.2f | TP %.2f | Score %d/%d",
                 isBuy?"BUY":"SELL",lot,res.entryPrice,res.stopPrice,res.takeProfit,res.score,res.requiredScore));
  }

//+------------------------------------------------------------------+
//| Pending limit order execution (Order Block / FVG / overlap entry) |
//+------------------------------------------------------------------+
void ExecutePendingOrder(const bool isBuy,SetupResult &res)
  {
   if(g_pendingTicket!=0)
     return; // one pending setup at a time - avoid duplicate pending orders

   double limitPrice;
   if(res.useOB && res.useFVG)
     limitPrice = (MathMax(res.ob.zoneLow,res.fvg.bottom)+MathMin(res.ob.zoneHigh,res.fvg.top))/2.0;
   else if(res.useOB)
     limitPrice = res.ob.midpoint;
   else
     limitPrice = res.fvg.midpoint;
   limitPrice=RiskMgr.NormalizePrice(limitPrice);

   double atrM1=0; Indicators.GetATR(PERIOD_M1,atrM1);
   double structureLevel = res.hasSweep ? res.sweep.extremePrice : limitPrice;
   double stopPrice;
   string rejReason;
   if(!ComputeStopLoss(isBuy,limitPrice,structureLevel,atrM1,stopPrice,rejReason))
     { Logger.Notify("PENDING BLOCKED | "+rejReason); return; }
   double takeProfit=ComputeTakeProfit(isBuy,limitPrice,stopPrice,atrM1);

   double stopDist=MathAbs(limitPrice-stopPrice);
   double lot=RiskMgr.CalcLotFromRisk(InpRiskMode,InpRiskPercentPerTrade,InpFixedLotSize,stopDist,
                                        InpMinimumLotSize,InpMaximumLotSize);
   if(lot<RiskMgr.MinLot()) return;

   datetime expiry = TimeCurrent()+InpPendingOrderExpiryBars*PeriodSeconds(PERIOD_M1);
   bool sent = isBuy
      ? Trade.BuyLimit(lot,limitPrice,g_symbol,stopPrice,takeProfit,ORDER_TIME_SPECIFIED,expiry,InpTradeComment)
      : Trade.SellLimit(lot,limitPrice,g_symbol,stopPrice,takeProfit,ORDER_TIME_SPECIFIED,expiry,InpTradeComment);

   if(!sent)
     {
      Logger.Notify(StringFormat("PENDING %s REJECTED | retcode=%d",isBuy?"BUY LIMIT":"SELL LIMIT",Trade.ResultRetcode()));
      return;
     }

   g_pendingTicket=Trade.ResultOrder();
   g_pendingPlacedBarTime=iTime(g_symbol,PERIOD_M1,0);
   g_pendingIsBuy=isBuy;

   if(res.hasSweep) g_lastSweepTraded=res.sweep.time;
   if(res.useOB)     g_lastOBTraded=res.ob.time;
   if(res.useFVG)    g_lastFVGTraded=res.fvg.time;

   Logger.Notify(StringFormat("PENDING %s PLACED | Lot %.2f | Limit %.2f | SL %.2f | TP %.2f",
                 isBuy?"BUY LIMIT":"SELL LIMIT",lot,limitPrice,stopPrice,takeProfit));
  }

//+------------------------------------------------------------------+
//| Cancel/expire pending orders when conditions no longer hold       |
//+------------------------------------------------------------------+
void HandlePendingOrders()
  {
   if(g_pendingTicket==0) return;
   if(!OrderSelect(g_pendingTicket))
     { g_pendingTicket=0; return; } // filled or already removed

   bool cancel=false; string reason="";

   if(InpCancelPendingOutsideSession && InpUseSessionFilter)
     {
      string sName;
      if(!SessionMgr.IsTradingAllowed(TimeCurrent(),sName)) { cancel=true; reason="session ended"; }
     }
   if(!cancel && InpCancelPendingBeforeNews && InpUseNewsFilter)
     {
      string nReason;
      if(NewsFilterMgr.IsBlocked(TimeCurrent(),InpNewsCurrencies,nReason)) { cancel=true; reason="news window"; }
     }
   if(!cancel && InpCancelPendingOnStructureInvalidation)
     {
      ENUM_BIAS need = g_pendingIsBuy?BIAS_BULLISH:BIAS_BEARISH;
      if(M15Structure.Bias()!=need) { cancel=true; reason="M15 structure invalidated"; }
     }

   if(cancel)
     {
      Trade.OrderDelete(g_pendingTicket);
      Logger.Notify("PENDING ORDER CANCELLED | "+reason);
      g_pendingTicket=0;
     }
  }

//+------------------------------------------------------------------+
//| Evaluate a bearish (Sell) setup end-to-end (mirrors the Buy path) |
//+------------------------------------------------------------------+
bool EvaluateSellSetup(SetupResult &res)
  {
   // SetupResult auto-initializes (numeric fields to 0, strings to "") on declaration
   res.requiredScore=InpMinimumEntryScore;
   string fails="";
   int score=0;

   double atrM1=0; Indicators.GetATR(PERIOD_M1,atrM1);
   double ask=SymbolInfoDouble(g_symbol,SYMBOL_ASK), bid=SymbolInfoDouble(g_symbol,SYMBOL_BID);

   bool m15Ok = (M15Structure.Bias()==BIAS_BEARISH);
   if(m15Ok) score+=2; else AddFail(fails,"M15 bias not bearish");

   bool m5BosOk   = (M5Structure.LastBOS().type==STRUCT_EVENT_BOS_BEAR)   && M5Structure.BarsSince(M5Structure.LastBOS().time)<=InpM5ConfirmationValidityBars;
   bool m5ChochOk = (M5Structure.LastCHoCH().type==STRUCT_EVENT_CHOCH_BEAR) && M5Structure.BarsSince(M5Structure.LastCHoCH().time)<=InpM5ConfirmationValidityBars;
   bool m5Ok = (M5Structure.Bias()==BIAS_BEARISH) && (m5BosOk || m5ChochOk);
   if(m5Ok) score+=2; else AddFail(fails,"No valid M5 bearish BOS/CHoCH within validity window");

   LiquiditySweepResult sweep;
   bool sweepOk = Liquidity.ScanSweep(M1Structure.Swings(),atrM1,InpLiquiditySweepValidityBars,sweep) && !sweep.bullishSweep && sweep.found;
   if(sweepOk) { score+=2; res.hasSweep=true; res.sweep=sweep; } else AddFail(fails,"No buy-side liquidity sweep on M1");

   bool m1BosOk   = (M1Structure.LastBOS().type==STRUCT_EVENT_BOS_BEAR)   && M1Structure.BarsSince(M1Structure.LastBOS().time)<=InpM1SignalValidityBars   && (!sweepOk || M1Structure.LastBOS().time>=sweep.time);
   bool m1ChochOk = (M1Structure.LastCHoCH().type==STRUCT_EVENT_CHOCH_BEAR) && M1Structure.BarsSince(M1Structure.LastCHoCH().time)<=InpM1SignalValidityBars && (!sweepOk || M1Structure.LastCHoCH().time>=sweep.time);
   bool m1Ok = m1BosOk || m1ChochOk;
   if(m1Ok) score+=2; else AddFail(fails,"No M1 bearish CHoCH/micro-BOS after the sweep");

   DealingRange range;
   bool rangeOk=PremiumDiscount.ComputeRange(M1Structure.Swings(),range);
   double posPct = rangeOk ? PremiumDiscount.RangePositionPercent(range,bid) : 50.0;
   bool pdAligned = rangeOk && posPct>=InpSellMinimumRangePositionPercent;
   bool pdOk = !InpUsePremiumDiscountFilter || pdAligned;
   if(pdAligned) score+=1;
   if(!pdOk) AddFail(fails,StringFormat("Price not in Premium zone (%.1f%%)",posPct));

   OrderBlockInfo ob; bool obFound=OrderBlocks.FindRetestable(false,bid,ob);
   FVGInfo fvg; bool fvgFound=FVGs.FindRetestable(false,bid,fvg);
   bool overlap = obFound && fvgFound && !(ob.zoneHigh<fvg.bottom || ob.zoneLow>fvg.top);
   bool zoneOk = obFound || fvgFound;
   if(obFound && ob.fresh) score+=1;
   if(fvgFound) score+=1;
   if(overlap) score+=2;
   if(!zoneOk) AddFail(fails,"No fresh bearish Order Block or valid FVG being retested");
   res.useOB=obFound; res.ob=ob; res.useFVG=fvgFound; res.fvg=fvg;

   MqlRates r[]; ArraySetAsSeries(r,true);
   bool haveRates = CopyRates(g_symbol,PERIOD_M1,0,3,r)>=2;
   bool confirmCandleOk = haveRates && r[1].close<r[1].open;
   if(confirmCandleOk) score+=1; else AddFail(fails,"Confirmation candle did not close bearish");
   bool displacementOk = haveRates && MathAbs(r[1].close-r[1].open) >= atrM1*InpMinimumDisplacementATR;
   if(displacementOk) score+=1;

   bool rsiGateOk=true;
   if(InpUseRSIFilter)
     {
      double rsi;
      if(Indicators.GetRSI(rsi))
        {
         rsiGateOk = (rsi>=InpSellRSIMinimum && rsi<=InpSellRSIMaximum);
         if(rsiGateOk) score+=1; else AddFail(fails,StringFormat("RSI %.1f outside bearish range",rsi));
        }
     }
   bool macdGateOk=true;
   if(InpUseMACDFilter)
     {
      double hNow,hPrev;
      if(Indicators.GetMACDHistogram(hNow,hPrev))
        {
         macdGateOk = (hNow<0 || hNow<hPrev);
         if(macdGateOk) score+=1; else AddFail(fails,"MACD not bearish/weakening");
        }
     }
   bool vwapGateOk=true;
   if(InpUseVWAPFilter && Indicators.VWAPReady())
     {
      double vwap=Indicators.VWAP();
      vwapGateOk = (ask<vwap) || (sweepOk && r[1].close<vwap);
      if(vwapGateOk) score+=1; else AddFail(fails,"Price above VWAP without rejection");
     }
   bool volumeGateOk=true;
   if(InpUseTickVolumeFilter)
     {
      bool expanded=false;
      if(Indicators.TickVolumeExpanded(PERIOD_M1,InpVolumeAveragePeriod,InpMinimumVolumeMultiplier,expanded))
        {
         volumeGateOk=expanded;
         if(volumeGateOk) score+=1; else AddFail(fails,"Tick volume did not expand on displacement candle");
        }
     }

   double spreadPts = (ask-bid)/_Point;
   bool spreadOk = spreadPts<=InpMaximumSpreadPoints && (InpMaximumSpreadATRPercent<=0 || atrM1<=0 || spreadPts<=(atrM1/_Point)*InpMaximumSpreadATRPercent/100.0);
   if(!spreadOk) AddFail(fails,StringFormat("Spread %.1f pts too high",spreadPts));

   string sessionName; bool sessionOk = !InpUseSessionFilter || SessionMgr.IsTradingAllowed(TimeCurrent(),sessionName);
   if(!sessionOk) AddFail(fails,"Outside allowed trading session");

   double atrPts=atrM1/_Point;
   bool volOk = !InpUseVolatilityFilter || (atrPts>=InpMinimumATRPoints && atrPts<=InpMaximumATRPoints);
   bool candleTooLarge = haveRates && (r[1].high-r[1].low) > atrM1*InpMaximumEntryCandleATR;
   if(!volOk) AddFail(fails,"ATR outside allowed volatility range");
   if(candleTooLarge) { volOk=false; AddFail(fails,"Entry candle too extended vs ATR - avoiding chase"); }

   int total,buys,sells; GetPositionCounts(total,buys,sells);
   bool posOk = (buys==0) && total<InpMaximumOpenPositions && sells<InpMaximumPositionsPerDirection;
   if(!posOk) AddFail(fails,"Conflicting or maximum positions already open");

   string blockReason;
   bool dailyOk = Stats.CanTrade(InpMaximumTradesPerDay,InpMaximumLossesPerDay,InpMaximumConsecutiveLosses,
                                  InpMaximumDailyLossPercent,InpDailyProfitTargetPercent,
                                  InpCooldownMinutesAfterLoss,InpMinimumMinutesBetweenTrades,
                                  InpMaximumTradesPerSession,blockReason);
   if(!dailyOk) AddFail(fails,blockReason);

   string newsReason; bool newsBlocked=NewsFilterMgr.IsBlocked(TimeCurrent(),InpNewsCurrencies,newsReason);
   if(newsBlocked) AddFail(fails,"News window: "+newsReason);

   bool dupOk = true;
   if(sweepOk && sweep.time==g_lastSweepTraded) { dupOk=false; AddFail(fails,"Liquidity sweep already traded"); }
   if(obFound && ob.time==g_lastOBTraded)       { dupOk=false; AddFail(fails,"Order Block already traded"); }
   if(fvgFound && fvg.time==g_lastFVGTraded)    { dupOk=false; AddFail(fails,"FVG already traded"); }

   res.score=score;
   res.mandatoryPassed = m15Ok && m5Ok && sweepOk && m1Ok && pdOk && zoneOk && confirmCandleOk &&
                          rsiGateOk && macdGateOk && vwapGateOk && volumeGateOk &&
                          spreadOk && sessionOk && volOk && posOk && dailyOk && !newsBlocked && dupOk;
   res.scorePassed = !InpUseSetupScore || score>=InpMinimumEntryScore;
   res.failReasons=fails;

   if(res.mandatoryPassed && res.scorePassed)
     {
      res.entryPrice=bid;
      string rejectReason;
      double structureLevel = MathMax(sweepOk?sweep.extremePrice:bid, obFound?ob.zoneHigh:bid);
      if(!ComputeStopLoss(false,res.entryPrice,structureLevel,atrM1,res.stopPrice,rejectReason))
        {
         res.mandatoryPassed=false;
         AddFail(res.failReasons,rejectReason);
         return false;
        }
      res.takeProfit=ComputeTakeProfit(false,res.entryPrice,res.stopPrice,atrM1);
      double rr=RiskMgr.CalcRR(res.entryPrice,res.stopPrice,res.takeProfit);
      if(rr<InpMinimumAcceptableRR)
        {
         res.mandatoryPassed=false;
         AddFail(res.failReasons,StringFormat("RR %.2f below minimum %.2f",rr,InpMinimumAcceptableRR));
         return false;
        }
      return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
//| Orchestrates one evaluation pass: try Buy, then Sell, execute the |
//| first valid setup, and log a clear reason when neither qualifies. |
//+------------------------------------------------------------------+
int g_lastBuyScore=0, g_lastSellScore=0;
string g_lastBuyFail="", g_lastSellFail="";

void EvaluateEntrySignals()
  {
   if(!g_initOk) return;
   if(Bars(g_symbol,PERIOD_M15)<InpM15SwingLength*2+20 || Bars(g_symbol,PERIOD_M5)<InpM5SwingLength*2+20 ||
      Bars(g_symbol,PERIOD_M1)<InpInternalSwingLength*2+20)
      return; // not enough history yet - fail safe

   if(InpEntryExecutionMode==EXEC_MODE_LIMIT_ORDER && g_pendingTicket!=0)
      return; // a pending setup is already resting

   SetupResult buyRes;
   bool buyValid=EvaluateBuySetup(buyRes);
   g_lastBuyScore=buyRes.score; g_lastBuyFail=buyRes.failReasons;

   if(buyValid)
     {
      if(InpEntryExecutionMode==EXEC_MODE_MARKET) ExecuteMarketOrder(true,buyRes);
      else ExecutePendingOrder(true,buyRes);
      return;
     }

   SetupResult sellRes;
   bool sellValid=EvaluateSellSetup(sellRes);
   g_lastSellScore=sellRes.score; g_lastSellFail=sellRes.failReasons;

   if(sellValid)
     {
      if(InpEntryExecutionMode==EXEC_MODE_MARKET) ExecuteMarketOrder(false,sellRes);
      else ExecutePendingOrder(false,sellRes);
      return;
     }

   double ask=SymbolInfoDouble(g_symbol,SYMBOL_ASK), bid=SymbolInfoDouble(g_symbol,SYMBOL_BID);
   Logger.Log(StringFormat("BUY BLOCKED | Score %d/%d | %s | Spread %.0f/%.0f",
              buyRes.score,buyRes.requiredScore,buyRes.failReasons,(ask-bid)/_Point,InpMaximumSpreadPoints));
   Logger.Log(StringFormat("SELL BLOCKED | Score %d/%d | %s | Spread %.0f/%.0f",
              sellRes.score,sellRes.requiredScore,sellRes.failReasons,(ask-bid)/_Point,InpMaximumSpreadPoints));
  }

//+------------------------------------------------------------------+
//| Managed-position helper lookups                                   |
//+------------------------------------------------------------------+
int FindManagedIndex(const ulong ticket)
  {
   for(int i=0;i<ArraySize(g_managed);i++) if(g_managed[i].ticket==ticket) return i;
   return -1;
  }

void RemoveManagedPosition(const ulong ticket)
  {
   int idx=FindManagedIndex(ticket);
   if(idx>=0) ArrayRemove(g_managed,idx,1);
  }

//+------------------------------------------------------------------+
//| Partial take-profit, break-even and trailing-stop management,     |
//| executed every tick against all open EA positions.                |
//+------------------------------------------------------------------+
void ManageOpenPositions()
  {
   double atrM1=0; Indicators.GetATR(PERIOD_M1,atrM1);

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL)!=g_symbol || PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;

      int idx=FindManagedIndex(ticket);
      if(idx<0)
        {
         // position exists (e.g. after EA restart / pending fill) but isn't tracked yet - adopt it
         int n=ArraySize(g_managed); ArrayResize(g_managed,n+1);
         g_managed[n].ticket=ticket;
         g_managed[n].isBuy=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY);
         g_managed[n].entryPrice=PositionGetDouble(POSITION_PRICE_OPEN);
         g_managed[n].initialStop=PositionGetDouble(POSITION_SL);
         g_managed[n].initialRiskPrice=MathAbs(g_managed[n].entryPrice-g_managed[n].initialStop);
         if(g_managed[n].initialRiskPrice<=0) g_managed[n].initialRiskPrice=atrM1*InpStopATRMultiplier;
         g_managed[n].tp1Done=false; g_managed[n].tp2Done=false; g_managed[n].beDone=false;
         idx=n;
        }

      bool isBuy=g_managed[idx].isBuy;
      double entry=g_managed[idx].entryPrice;
      double risk=g_managed[idx].initialRiskPrice;
      if(risk<=0) continue;
      double price = isBuy?SymbolInfoDouble(g_symbol,SYMBOL_BID):SymbolInfoDouble(g_symbol,SYMBOL_ASK);
      double rr = isBuy ? (price-entry)/risk : (entry-price)/risk;
      double curSL=PositionGetDouble(POSITION_SL);
      double curTP=PositionGetDouble(POSITION_TP);
      double volume=PositionGetDouble(POSITION_VOLUME);

      //--- Partial take-profit stages
      if(InpUsePartialTakeProfit)
        {
         if(!g_managed[idx].tp1Done && rr>=InpTP1_RR)
           {
            double closeVol=RiskMgr.NormalizeVolume(volume*InpTP1_ClosePercent/100.0);
            if(closeVol>=RiskMgr.MinLot() && closeVol<volume)
              {
               if(Trade.PositionClosePartial(ticket,closeVol))
                 {
                  g_managed[idx].tp1Done=true;
                  Logger.Notify(StringFormat("PARTIAL TP1 | Ticket %I64u | Closed %.2f lots at %.1fR",ticket,closeVol,rr));
                 }
              }
            else g_managed[idx].tp1Done=true;
           }
         if(g_managed[idx].tp1Done && !g_managed[idx].tp2Done && rr>=InpTP2_RR)
           {
            volume=PositionGetDouble(POSITION_VOLUME);
            double closeVol=RiskMgr.NormalizeVolume(volume*InpTP2_ClosePercent/100.0);
            if(closeVol>=RiskMgr.MinLot() && closeVol<volume)
              {
               if(Trade.PositionClosePartial(ticket,closeVol))
                 {
                  g_managed[idx].tp2Done=true;
                  Logger.Notify(StringFormat("PARTIAL TP2 | Ticket %I64u | Closed %.2f lots at %.1fR",ticket,closeVol,rr));
                 }
              }
            else g_managed[idx].tp2Done=true;
           }
        }

      //--- Break-even
      if(!g_managed[idx].beDone && rr>=InpMoveToBreakevenAtRR)
        {
         double beSL = isBuy ? entry+InpBreakevenOffsetPoints*_Point : entry-InpBreakevenOffsetPoints*_Point;
         bool improves = isBuy ? (beSL>curSL) : (curSL<=0 || beSL<curSL);
         if(improves && RiskMgr.ValidateStopDistance(price,beSL))
           {
            if(Trade.PositionModify(ticket,RiskMgr.NormalizePrice(beSL),curTP))
              {
               g_managed[idx].beDone=true;
               Logger.Notify(StringFormat("BREAKEVEN | Ticket %I64u | SL moved to %.2f",ticket,beSL));
              }
           }
        }

      //--- Trailing stop
      if(InpUseTrailingStop && rr>=InpTrailingStartRR)
        {
         double newSL=curSL;
         if(InpTrailingMode==TRAIL_MODE_ATR && atrM1>0)
           {
            newSL = isBuy ? price-atrM1*InpTrailingATRMultiplier : price+atrM1*InpTrailingATRMultiplier;
           }
         else if(InpTrailingMode==TRAIL_MODE_FIXED_POINTS)
           {
            newSL = isBuy ? price-InpTrailingStepPoints*_Point : price+InpTrailingStepPoints*_Point;
           }
         else // TRAIL_MODE_SWING_STRUCTURE
           {
            SwingPoint sp;
            if(isBuy && M1Structure.Swings().GetLastUnbrokenLow(sp)) newSL=sp.price;
            else if(!isBuy && M1Structure.Swings().GetLastUnbrokenHigh(sp)) newSL=sp.price;
           }

         bool improves = isBuy ? (newSL>curSL+InpTrailingStepPoints*_Point) : (curSL<=0 || newSL<curSL-InpTrailingStepPoints*_Point);
         if(improves && RiskMgr.ValidateStopDistance(price,newSL))
           {
            double clamped = isBuy ? MathMin(newSL,price-RiskMgr.MinStopDistancePrice())
                                    : MathMax(newSL,price+RiskMgr.MinStopDistancePrice());
            if((isBuy && clamped>curSL) || (!isBuy && (curSL<=0 || clamped<curSL)))
               Trade.PositionModify(ticket,RiskMgr.NormalizePrice(clamped),curTP);
           }
        }
     }

   // prune managed entries whose positions no longer exist
   for(int i=ArraySize(g_managed)-1;i>=0;i--)
      if(!PositionSelectByTicket(g_managed[i].ticket)) ArrayRemove(g_managed,i,1);
  }

//+------------------------------------------------------------------+
//| Refresh the on-chart dashboard panel                               |
//+------------------------------------------------------------------+
void UpdateDashboard()
  {
   if(!InpShowDashboard) return;

   double atrM1=0; Indicators.GetATR(PERIOD_M1,atrM1);
   double ask=SymbolInfoDouble(g_symbol,SYMBOL_ASK), bid=SymbolInfoDouble(g_symbol,SYMBOL_BID);

   string sessionName="None";
   bool sessionAllowed = !InpUseSessionFilter || SessionMgr.IsTradingAllowed(TimeCurrent(),sessionName);
   string newsReason;
   bool newsBlocked = NewsFilterMgr.IsBlocked(TimeCurrent(),InpNewsCurrencies,newsReason);

   OrderBlockInfo obBull,obBear; string activeOB="None";
   if(OrderBlocks.GetBull(0,obBull)) activeOB=StringFormat("Bull %.2f-%.2f",obBull.zoneLow,obBull.zoneHigh);
   else if(OrderBlocks.GetBear(0,obBear)) activeOB=StringFormat("Bear %.2f-%.2f",obBear.zoneLow,obBear.zoneHigh);

   FVGInfo fvgBull,fvgBear; string activeFVG="None";
   if(FVGs.GetBull(0,fvgBull)) activeFVG=StringFormat("Bull %.2f-%.2f",fvgBull.bottom,fvgBull.top);
   else if(FVGs.GetBear(0,fvgBear)) activeFVG=StringFormat("Bear %.2f-%.2f",fvgBear.bottom,fvgBear.top);

   DealingRange range; string pdZone="N/A";
   if(PremiumDiscount.ComputeRange(M1Structure.Swings(),range))
     {
      double pos=PremiumDiscount.RangePositionPercent(range,(ask+bid)/2.0);
      pdZone = (pos<=InpBuyMaximumRangePositionPercent)?StringFormat("DISCOUNT %.0f%%",pos):
               (pos>=InpSellMinimumRangePositionPercent)?StringFormat("PREMIUM %.0f%%",pos):StringFormat("EQUILIBRIUM %.0f%%",pos);
     }

   double lotEstimate=RiskMgr.CalcLotFromRisk(InpRiskMode,InpRiskPercentPerTrade,InpFixedLotSize,
                       MathMax(atrM1*InpStopATRMultiplier,RiskMgr.MinStopDistancePrice()),
                       InpMinimumLotSize,InpMaximumLotSize);

   string reason = g_lastBuyScore>=g_lastSellScore ? g_lastBuyFail : g_lastSellFail;
   if(newsBlocked) reason = "News: "+newsReason;
   bool allowed = (g_lastBuyFail=="" ) || (g_lastSellFail=="");

   DashboardData d;
   d.eaName="SMC XAUUSD M1 Scalper"; d.version="1.00"; d.symbol=g_symbol;
   d.spread=(ask-bid)/_Point; d.maxSpread=InpMaximumSpreadPoints;
   d.m15Bias=BiasToString(M15Structure.Bias());
   d.m5Structure=BiasToString(M5Structure.Bias());
   d.m1Structure=BiasToString(M1Structure.Bias());
   d.lastBOS=StructEventToString(M1Structure.LastBOS());
   d.lastCHoCH=StructEventToString(M1Structure.LastCHoCH());
   d.lastSweep=Liquidity.LastSweep().found?StringFormat("%s @ %.2f",Liquidity.LastSweep().bullishSweep?"Sell-side":"Buy-side",Liquidity.LastSweep().level):"None";
   d.activeOB=activeOB; d.activeFVG=activeFVG; d.pdZone=pdZone;
   d.atr=atrM1;
   d.score=MathMax(g_lastBuyScore,g_lastSellScore); d.requiredScore=InpMinimumEntryScore;
   d.sessionStatus=sessionAllowed?sessionName:StringFormat("%s (blocked)",sessionName);
   d.newsStatus=newsBlocked?"BLOCKED":"Clear";
   d.dailyTrades=Stats.DailyTrades(); d.dailyPL=Stats.DailyPL(); d.consecutiveLosses=Stats.ConsecutiveLosses();
   d.riskPercent=(InpRiskMode==RISK_MODE_FIXED_LOT)?0:InpRiskPercentPerTrade;
   d.lotEstimate=lotEstimate;
   d.tradingAllowed=allowed;
   d.blockReason=reason;

   Dashboard.Draw(d);
  }

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(!g_initOk) return;

   Stats.CheckNewDay();

   bool newM1  = IsNewBar(PERIOD_M1,g_lastM1BarTime);
   bool newM5  = IsNewBar(PERIOD_M5,g_lastM5BarTime);
   bool newM15 = IsNewBar(PERIOD_M15,g_lastM15BarTime);

   if(newM1 || newM5 || newM15)
      RefreshAnalysis(newM1,newM5,newM15);

   if(newM1)
      EvaluateEntrySignals();

   ManageOpenPositions();
   HandlePendingOrders();
   UpdateDashboard();
  }

//+------------------------------------------------------------------+
//| Trade transaction handler - feeds closed-trade results into the   |
//| daily statistics / protection engine.                             |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result)
  {
   if(trans.type!=TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetString(trans.deal,DEAL_SYMBOL)!=g_symbol) return;
   if(HistoryDealGetInteger(trans.deal,DEAL_MAGIC)!=InpMagicNumber) return;
   if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal,DEAL_ENTRY)!=DEAL_ENTRY_OUT) return;

   double profit = HistoryDealGetDouble(trans.deal,DEAL_PROFIT)
                  + HistoryDealGetDouble(trans.deal,DEAL_SWAP)
                  + HistoryDealGetDouble(trans.deal,DEAL_COMMISSION);
   Stats.RegisterTradeResult(profit);
   if(profit<0) g_lastStopLossTime=TimeCurrent();

   ulong posId=HistoryDealGetInteger(trans.deal,DEAL_POSITION_ID);
   if(!PositionSelectByTicket(posId)) RemoveManagedPosition(posId);

   Logger.Notify(StringFormat("TRADE CLOSED | Position %I64u | P/L %.2f | Daily P/L %.2f | Consec.Loss %d",
                 posId,profit,Stats.DailyPL(),Stats.ConsecutiveLosses()));
  }

//+------------------------------------------------------------------+
//| Strategy Tester custom optimization criterion                     |
//| Penalizes low trade counts, weak profit factor and deep drawdown  |
//| so optimizations do not converge on fragile, over-fit parameter   |
//| sets that depend on a handful of lucky trades.                     |
//+------------------------------------------------------------------+
double OnTester()
  {
   double netProfit   = TesterStatistics(STAT_PROFIT);
   double profitFactor = TesterStatistics(STAT_PROFIT_FACTOR);
   double trades        = TesterStatistics(STAT_TRADES);
   double maxDD          = TesterStatistics(STAT_EQUITY_DDREL_PERCENT);
   double recoveryFactor  = TesterStatistics(STAT_RECOVERY_FACTOR);

   if(trades<20) return 0.0; // too few trades to trust the result
   if(profitFactor<=0 || profitFactor>10) return 0.0; // reject degenerate results
   if(maxDD>=50) return 0.0; // unacceptable drawdown

   double tradeCountFactor = MathMin(1.0,trades/50.0);
   double score = netProfit * MathMin(profitFactor,3.0) * (1.0+recoveryFactor*0.1) * tradeCountFactor / (1.0+maxDD/10.0);
   return score;
  }
