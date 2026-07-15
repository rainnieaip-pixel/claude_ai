//+------------------------------------------------------------------+
//|                                     SMC_LiquidityAnalyzer.mqh    |
//|  Liquidity sweep detection and equal-high/equal-low pooling.     |
//|  Operates on closed candles of a single (usually M1) timeframe.  |
//+------------------------------------------------------------------+
#ifndef SMC_LIQUIDITYANALYZER_MQH
#define SMC_LIQUIDITYANALYZER_MQH

#include "SMC_Definitions.mqh"
#include "SMC_SwingDetector.mqh"

class CLiquidityAnalyzer
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   int               m_lookbackBars;
   double            m_sweepBufferATR;
   double            m_maxSweepDistATR;
   bool              m_requireCloseBackInside;
   double            m_equalTolATR;
   int               m_minEqualTouches;

   LiquiditySweepResult m_lastSweep;
   LiquidityLevel       m_equalHighs[];
   LiquidityLevel       m_equalLows[];

public:
   void Init(const string sym,const ENUM_TIMEFRAMES tf,const int lookbackBars,const double sweepBufferATR,
             const double maxSweepDistATR,const bool requireCloseBackInside,const double equalTolATR,
             const int minEqualTouches)
     {
      m_symbol=sym; m_tf=tf; m_lookbackBars=lookbackBars;
      m_sweepBufferATR=sweepBufferATR; m_maxSweepDistATR=maxSweepDistATR;
      m_requireCloseBackInside=requireCloseBackInside;
      m_equalTolATR=equalTolATR; m_minEqualTouches=minEqualTouches;
      ZeroMemory(m_lastSweep);
     }

   //--- Scan the most recently closed candle for a liquidity sweep against
   //--- swing highs/lows supplied by the caller (usually M1 internal swings).
   //--- validityBars limits how many closed bars back we still call a sweep "fresh".
   bool ScanSweep(CSwingDetector *swings,const double atrValue,const int validityBars,LiquiditySweepResult &result)
     {
      ZeroMemory(result);
      MqlRates r[];
      ArraySetAsSeries(r,true);
      if(CopyRates(m_symbol,m_tf,0,MathMax(validityBars+3,5),r) < 3)
         return false;

      double sweepBuf = atrValue*m_sweepBufferATR;
      double maxDist   = atrValue*m_maxSweepDistATR;

      for(int shift=1; shift<=validityBars && shift<ArraySize(r)-1; shift++)
        {
         // Sell-side sweep (below a recent swing low) -> bullish setup
         SwingPoint sl;
         for(int i=0;i<swings.LowCount();i++)
           {
            if(!swings.GetLow(i,sl)) continue;
            if(sl.time>=r[shift].time) continue; // level must predate the sweep candle
            double dist = sl.price - r[shift].low;
            if(r[shift].low < sl.price - sweepBuf && dist <= maxDist)
              {
               bool closedBackInside = r[shift].close > sl.price;
               if(!m_requireCloseBackInside || closedBackInside)
                 {
                  result.found=true; result.bullishSweep=true; result.level=sl.price;
                  result.extremePrice=r[shift].low; result.time=r[shift].time; result.barShift=shift;
                  m_lastSweep=result;
                  return true;
                 }
              }
           }
         // Buy-side sweep (above a recent swing high) -> bearish setup
         SwingPoint sh;
         for(int i=0;i<swings.HighCount();i++)
           {
            if(!swings.GetHigh(i,sh)) continue;
            if(sh.time>=r[shift].time) continue;
            double dist = r[shift].high - sh.price;
            if(r[shift].high > sh.price + sweepBuf && dist <= maxDist)
              {
               bool closedBackInside = r[shift].close < sh.price;
               if(!m_requireCloseBackInside || closedBackInside)
                 {
                  result.found=true; result.bullishSweep=false; result.level=sh.price;
                  result.extremePrice=r[shift].high; result.time=r[shift].time; result.barShift=shift;
                  m_lastSweep=result;
                  return true;
                 }
              }
           }
        }
      return false;
     }

   LiquiditySweepResult LastSweep() const { return m_lastSweep; }

   //--- Recompute equal-high / equal-low liquidity pools over a lookback window
   void UpdateEqualLevels(CSwingDetector *swings,const double atrValue,const int lookbackBars)
     {
      ArrayResize(m_equalHighs,0);
      ArrayResize(m_equalLows,0);
      double tol = atrValue*m_equalTolATR;

      SwingPoint highs[]; swings.GetAllHighs(highs);
      SwingPoint lows[];  swings.GetAllLows(lows);
      datetime cutoff = TimeCurrent()-PeriodSeconds(m_tf)*lookbackBars;

      bool used[]; ArrayResize(used,ArraySize(highs)); ArrayInitialize(used,false);
      for(int i=0;i<ArraySize(highs);i++)
        {
         if(used[i] || highs[i].time<cutoff) continue;
         int touches=1; double sum=highs[i].price;
         for(int j=i+1;j<ArraySize(highs);j++)
           {
            if(used[j] || highs[j].time<cutoff) continue;
            if(MathAbs(highs[j].price-highs[i].price)<=tol) { touches++; sum+=highs[j].price; used[j]=true; }
           }
         if(touches>=m_minEqualTouches)
           {
            LiquidityLevel lvl; lvl.price=sum/touches; lvl.time=highs[i].time; lvl.isHigh=true;
            lvl.touches=touches; lvl.swept=false; lvl.valid=true;
            int n=ArraySize(m_equalHighs); ArrayResize(m_equalHighs,n+1); m_equalHighs[n]=lvl;
           }
        }

      ArrayResize(used,ArraySize(lows)); ArrayInitialize(used,false);
      for(int i=0;i<ArraySize(lows);i++)
        {
         if(used[i] || lows[i].time<cutoff) continue;
         int touches=1; double sum=lows[i].price;
         for(int j=i+1;j<ArraySize(lows);j++)
           {
            if(used[j] || lows[j].time<cutoff) continue;
            if(MathAbs(lows[j].price-lows[i].price)<=tol) { touches++; sum+=lows[j].price; used[j]=true; }
           }
         if(touches>=m_minEqualTouches)
           {
            LiquidityLevel lvl; lvl.price=sum/touches; lvl.time=lows[i].time; lvl.isHigh=false;
            lvl.touches=touches; lvl.swept=false; lvl.valid=true;
            int n=ArraySize(m_equalLows); ArrayResize(m_equalLows,n+1); m_equalLows[n]=lvl;
           }
        }
     }

   int EqualHighCount() const { return ArraySize(m_equalHighs); }
   int EqualLowCount()  const { return ArraySize(m_equalLows); }
   bool GetEqualHigh(const int i,LiquidityLevel &out) const { if(i<0||i>=ArraySize(m_equalHighs)) return false; out=m_equalHighs[i]; return true; }
   bool GetEqualLow(const int i,LiquidityLevel &out)  const { if(i<0||i>=ArraySize(m_equalLows))  return false; out=m_equalLows[i];  return true; }

   //--- nearest opposing liquidity level beyond a given price, used for TP targeting
   bool NearestLiquidityTarget(const bool wantAbove,const double fromPrice,double &target) const
     {
      bool found=false;
      if(wantAbove)
        {
         for(int i=0;i<ArraySize(m_equalHighs);i++)
            if(m_equalHighs[i].price>fromPrice && (!found || m_equalHighs[i].price<target)) { target=m_equalHighs[i].price; found=true; }
        }
      else
        {
         for(int i=0;i<ArraySize(m_equalLows);i++)
            if(m_equalLows[i].price<fromPrice && (!found || m_equalLows[i].price>target)) { target=m_equalLows[i].price; found=true; }
        }
      return found;
     }
  };

#endif // SMC_LIQUIDITYANALYZER_MQH
