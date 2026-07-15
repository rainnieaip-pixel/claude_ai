//+------------------------------------------------------------------+
//|                                            SMC_Definitions.mqh   |
//|                        SMC XAUUSD M1 Scalper EA - Shared Types   |
//|  Enums, structs and small constants shared by every module.      |
//|  This EA recreates standard Smart Money Concepts price-action    |
//|  logic (swings, BOS/CHoCH, liquidity, order blocks, FVG) from    |
//|  first principles. No third-party indicator code is used.        |
//+------------------------------------------------------------------+
#ifndef SMC_DEFINITIONS_MQH
#define SMC_DEFINITIONS_MQH

//--- Directional bias --------------------------------------------------
enum ENUM_BIAS
  {
   BIAS_NEUTRAL = 0,
   BIAS_BULLISH = 1,
   BIAS_BEARISH = -1
  };

//--- Generic structure event type --------------------------------------
enum ENUM_STRUCTURE_EVENT
  {
   STRUCT_EVENT_NONE = 0,
   STRUCT_EVENT_BOS_BULL,
   STRUCT_EVENT_BOS_BEAR,
   STRUCT_EVENT_CHOCH_BULL,
   STRUCT_EVENT_CHOCH_BEAR
  };

//--- Order block refined zone modes -------------------------------------
enum ENUM_OB_ZONE_MODE
  {
   OB_ZONE_FULL_RANGE = 0,   // High/Low of the OB candle
   OB_ZONE_BODY_ONLY,        // Open/Close of the OB candle
   OB_ZONE_OPEN_TO_LOW,      // Open to Low (bull) / Open to High (bear)
   OB_ZONE_MIDPOINT          // 50% of the OB candle range
  };

enum ENUM_OB_ENTRY_MODE
  {
   OB_ENTRY_MARKET_AT_CONFIRMATION = 0,
   OB_ENTRY_ZONE_TOUCH,
   OB_ENTRY_MIDPOINT_LIMIT
  };

enum ENUM_OB_MITIGATION_MODE
  {
   OB_MITIGATION_WICK_TOUCH = 0,
   OB_MITIGATION_BODY_CLOSE,
   OB_MITIGATION_FULL_INVALIDATION
  };

//--- Fair value gap entry modes -----------------------------------------
enum ENUM_FVG_ENTRY_MODE
  {
   FVG_ENTRY_TOUCH = 0,
   FVG_ENTRY_MIDPOINT,
   FVG_ENTRY_FULL_FILL,
   FVG_ENTRY_OVERLAP_WITH_OB
  };

//--- Stop loss / take profit modes --------------------------------------
enum ENUM_SL_MODE
  {
   SL_MODE_STRUCTURE = 0,
   SL_MODE_ATR,
   SL_MODE_HYBRID
  };

enum ENUM_TP_MODE
  {
   TP_MODE_FIXED_RR = 0,
   TP_MODE_LIQUIDITY_TARGET,
   TP_MODE_SWING_TARGET,
   TP_MODE_ATR_TARGET,
   TP_MODE_HYBRID
  };

enum ENUM_TRAIL_MODE
  {
   TRAIL_MODE_ATR = 0,
   TRAIL_MODE_SWING_STRUCTURE,
   TRAIL_MODE_FIXED_POINTS
  };

//--- Risk sizing modes ----------------------------------------------------
enum ENUM_RISK_MODE
  {
   RISK_MODE_FIXED_LOT = 0,
   RISK_MODE_PERCENT_BALANCE,
   RISK_MODE_PERCENT_EQUITY
  };

//--- Order execution modes -------------------------------------------------
enum ENUM_EXEC_MODE
  {
   EXEC_MODE_MARKET = 0,
   EXEC_MODE_LIMIT_ORDER
  };

enum ENUM_VWAP_RESET
  {
   VWAP_RESET_DAILY = 0,
   VWAP_RESET_LONDON,
   VWAP_RESET_NEWYORK
  };

//--- Trade direction (internal, independent of MT5 ORDER_TYPE) -----------
enum ENUM_TRADE_DIR
  {
   DIR_NONE = 0,
   DIR_BUY  = 1,
   DIR_SELL = -1
  };

//--- Swing point -----------------------------------------------------------
struct SwingPoint
  {
   datetime time;
   double   price;
   int      barShift;      // shift at time of detection (informational only)
   bool     isHigh;         // true = swing high, false = swing low
   bool     usedForBOS;      // level already consumed by a BOS signal
   bool     valid;
  };

//--- Break of structure / change of character event ------------------------
struct StructureEvent
  {
   ENUM_STRUCTURE_EVENT type;
   datetime time;
   double   level;     // broken swing level
   double   breakPrice; // close price that confirmed the break
  };

//--- Order block -------------------------------------------------------------
struct OrderBlockInfo
  {
   bool     bullish;
   datetime time;
   double   zoneHigh;
   double   zoneLow;
   double   midpoint;
   bool     mitigated;
   bool     fresh;         // never retested
   int      retestCount;
   int      barIndexCreated; // bars-ago index when created (for validity aging)
   bool     valid;
  };

//--- Fair value gap ------------------------------------------------------------
struct FVGInfo
  {
   bool     bullish;
   datetime time;
   double   top;
   double   bottom;
   double   midpoint;
   double   fillPercent;
   bool     filled;
   int      barIndexCreated;
   bool     valid;
  };

//--- Liquidity level (equal highs/lows, session extremes, swings) -----------
struct LiquidityLevel
  {
   double   price;
   datetime time;
   bool     isHigh;
   int      touches;
   bool     swept;
   datetime sweptTime;
   bool     valid;
  };

//--- Result of a liquidity sweep scan -----------------------------------------
struct LiquiditySweepResult
  {
   bool     found;
   bool     bullishSweep;  // sell-side liquidity swept -> bullish setup
   double   level;
   double   extremePrice;
   datetime time;
   int      barShift;
  };

//--- Dealing range (premium/discount) -----------------------------------------
struct DealingRange
  {
   double   rangeHigh;
   double   rangeLow;
   double   equilibrium;
   bool     valid;
  };

//--- Setup score breakdown -----------------------------------------------------
struct ScoreBreakdown
  {
   int      total;
   int      required;
   string   failReasons;   // human readable list of failed/missing conditions
   string   passReasons;
  };

//--- Utility: safe division -----------------------------------------------------
double SafeDivide(const double numerator,const double denominator,const double fallback=0.0)
  {
   if(MathAbs(denominator) < 1e-12)
      return fallback;
   return numerator/denominator;
  }

#endif // SMC_DEFINITIONS_MQH
