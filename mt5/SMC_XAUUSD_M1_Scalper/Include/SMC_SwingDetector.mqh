//+------------------------------------------------------------------+
//|                                          SMC_SwingDetector.mqh   |
//|  Confirmed swing-high / swing-low detector for a single symbol   |
//|  and timeframe. Only CLOSED candles are used - a swing at bar i  |
//|  is only confirmed once "length" bars have closed on its right,  |
//|  so historical swings never repaint.                             |
//+------------------------------------------------------------------+
#ifndef SMC_SWINGDETECTOR_MQH
#define SMC_SWINGDETECTOR_MQH

#include "SMC_Definitions.mqh"

#define SMC_MAX_SWINGS 200

class CSwingDetector
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   int               m_length;          // bars required on each side
   double            m_minDistancePts;  // minimum distance in points between consecutive same-side swings (noise filter)
   datetime          m_lastScannedBarTime;

   SwingPoint        m_highs[];
   SwingPoint        m_lows[];

   void              PushHigh(const SwingPoint &sp)
     {
      int n = ArraySize(m_highs);
      // dedupe: this exact swing (by time) may already be tracked from an earlier, overlapping scan
      for(int i=n-1;i>=0 && i>=n-20;i--)
         if(m_highs[i].time==sp.time) return;
      // noise filter: skip if too close in price to the previous stored high
      if(n>0 && MathAbs(sp.price - m_highs[n-1].price) < m_minDistancePts*_Point && sp.price <= m_highs[n-1].price)
         return;
      if(n>=SMC_MAX_SWINGS)
        {
         for(int i=0;i<n-1;i++) m_highs[i]=m_highs[i+1];
         m_highs[n-1]=sp;
        }
      else
        {
         ArrayResize(m_highs,n+1);
         m_highs[n]=sp;
        }
     }

   void              PushLow(const SwingPoint &sp)
     {
      int n = ArraySize(m_lows);
      for(int i=n-1;i>=0 && i>=n-20;i--)
         if(m_lows[i].time==sp.time) return;
      if(n>0 && MathAbs(sp.price - m_lows[n-1].price) < m_minDistancePts*_Point && sp.price >= m_lows[n-1].price)
         return;
      if(n>=SMC_MAX_SWINGS)
        {
         for(int i=0;i<n-1;i++) m_lows[i]=m_lows[i+1];
         m_lows[n-1]=sp;
        }
      else
        {
         ArrayResize(m_lows,n+1);
         m_lows[n]=sp;
        }
     }

public:
   void              Init(const string sym,const ENUM_TIMEFRAMES tf,const int length,const double minDistancePoints)
     {
      m_symbol=sym; m_tf=tf; m_length=MathMax(1,length); m_minDistancePts=MathMax(0.0,minDistancePoints);
      m_lastScannedBarTime=0;
      ArrayResize(m_highs,0);
      ArrayResize(m_lows,0);
     }

   //--- Incrementally confirm new swings; call on every new bar. Existing
   //--- swing points (and their usedForBOS flags) are never rebuilt or reset,
   //--- so a level, once consumed by a BOS/CHoCH, stays consumed - the EA
   //--- never repaints or refires a historical structure event.
   bool              Update()
     {
      int bars = Bars(m_symbol,m_tf);
      int need = m_length*2+3;
      if(bars < need)
         return false;

      // Bounded scan window: only the region that could plausibly have become
      // newly confirmable since the previous call, plus a small safety margin
      // to cover any missed ticks/bars. This avoids rescanning all history.
      int scanWindow = m_length*2+30;

      MqlRates rates[];
      ArraySetAsSeries(rates,true);
      int copied = CopyRates(m_symbol,m_tf,0,MathMin(bars,scanWindow+m_length+5),rates);
      if(copied < need)
         return false;

      datetime newestBar = rates[0].time; // currently forming bar (shift 0)
      if(newestBar == m_lastScannedBarTime)
         return false; // nothing new since last confirmed bar
      m_lastScannedBarTime = newestBar;

      // Series array: index 0 = current (forming) bar. We only confirm a swing
      // at shift "s" once "length" closed bars exist on both sides, i.e. s must
      // be >= length+1 (skip the currently forming bar at index 0).
      int scanFrom = MathMin(copied-1-m_length, scanWindow);
      for(int s=scanFrom; s>=1+m_length; s--)
        {
         bool isHigh=true, isLow=true;
         for(int k=1;k<=m_length;k++)
           {
            if(rates[s].high <= rates[s-k].high || rates[s].high <= rates[s+k].high) isHigh=false;
            if(rates[s].low  >= rates[s-k].low  || rates[s].low  >= rates[s+k].low)  isLow=false;
            if(!isHigh && !isLow) break;
           }
         if(isHigh)
           {
            SwingPoint sp; sp.time=rates[s].time; sp.price=rates[s].high; sp.barShift=s;
            sp.isHigh=true; sp.usedForBOS=false; sp.valid=true;
            PushHigh(sp);
           }
         if(isLow)
           {
            SwingPoint sp; sp.time=rates[s].time; sp.price=rates[s].low; sp.barShift=s;
            sp.isHigh=false; sp.usedForBOS=false; sp.valid=true;
            PushLow(sp);
           }
        }
      return true;
     }

   //--- allows the caller to refresh the ATR-derived noise filter each bar
   void              SetMinDistancePoints(const double points) { m_minDistancePts=MathMax(0.0,points); }

   int               HighCount() const { return ArraySize(m_highs); }
   int               LowCount()  const { return ArraySize(m_lows); }

   //--- idxFromEnd = 0 -> most recent
   bool              GetHigh(const int idxFromEnd, SwingPoint &out) const
     {
      int n=ArraySize(m_highs);
      int i=n-1-idxFromEnd;
      if(i<0 || i>=n) return false;
      out=m_highs[i];
      return true;
     }

   bool              GetLow(const int idxFromEnd, SwingPoint &out) const
     {
      int n=ArraySize(m_lows);
      int i=n-1-idxFromEnd;
      if(i<0 || i>=n) return false;
      out=m_lows[i];
      return true;
     }

   //--- most recent swing high/low not yet consumed by a BOS
   bool              GetLastUnbrokenHigh(SwingPoint &out) const
     {
      for(int i=ArraySize(m_highs)-1;i>=0;i--)
         if(!m_highs[i].usedForBOS) { out=m_highs[i]; return true; }
      return false;
     }

   bool              GetLastUnbrokenLow(SwingPoint &out) const
     {
      for(int i=ArraySize(m_lows)-1;i>=0;i--)
         if(!m_lows[i].usedForBOS) { out=m_lows[i]; return true; }
      return false;
     }

   void              MarkHighUsed(const datetime t)
     {
      for(int i=0;i<ArraySize(m_highs);i++)
         if(m_highs[i].time==t) m_highs[i].usedForBOS=true;
     }

   void              MarkLowUsed(const datetime t)
     {
      for(int i=0;i<ArraySize(m_lows);i++)
         if(m_lows[i].time==t) m_lows[i].usedForBOS=true;
     }

   //--- highest/lowest swing over the last N bars (for dealing range calcs)
   bool              HighestHigh(const int lookbackBars, SwingPoint &out) const
     {
      bool found=false; datetime cutoff=TimeCurrent()-PeriodSeconds(m_tf)*lookbackBars;
      for(int i=ArraySize(m_highs)-1;i>=0;i--)
        {
         if(m_highs[i].time<cutoff) break;
         if(!found || m_highs[i].price>out.price) { out=m_highs[i]; found=true; }
        }
      if(!found && ArraySize(m_highs)>0) { out=m_highs[ArraySize(m_highs)-1]; found=true; }
      return found;
     }

   bool              LowestLow(const int lookbackBars, SwingPoint &out) const
     {
      bool found=false; datetime cutoff=TimeCurrent()-PeriodSeconds(m_tf)*lookbackBars;
      for(int i=ArraySize(m_lows)-1;i>=0;i--)
        {
         if(m_lows[i].time<cutoff) break;
         if(!found || m_lows[i].price<out.price) { out=m_lows[i]; found=true; }
        }
      if(!found && ArraySize(m_lows)>0) { out=m_lows[ArraySize(m_lows)-1]; found=true; }
      return found;
     }

   void              GetAllHighs(SwingPoint &arr[]) const
     {
      int n=ArraySize(m_highs); ArrayResize(arr,n);
      for(int i=0;i<n;i++) arr[i]=m_highs[i];
     }

   void              GetAllLows(SwingPoint &arr[]) const
     {
      int n=ArraySize(m_lows); ArrayResize(arr,n);
      for(int i=0;i<n;i++) arr[i]=m_lows[i];
     }
  };

#endif // SMC_SWINGDETECTOR_MQH
