//+------------------------------------------------------------------+
//|                                     SMC_StructureAnalyzer.mqh    |
//|  Break of Structure (BOS) and Change of Character (CHoCH)        |
//|  detection built on top of CSwingDetector. Uses closed candles   |
//|  only. A swing level is consumed at most once by a BOS/CHoCH so  |
//|  historical signals never repaint or get reused.                 |
//+------------------------------------------------------------------+
#ifndef SMC_STRUCTUREANALYZER_MQH
#define SMC_STRUCTUREANALYZER_MQH

#include "SMC_Definitions.mqh"
#include "SMC_SwingDetector.mqh"

class CStructureAnalyzer
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CSwingDetector    m_swings;
   ENUM_BIAS         m_bias;
   datetime          m_lastProcessedBar;

   StructureEvent    m_lastBOS;
   StructureEvent    m_lastCHoCH;

   double            m_bufferATR;
   bool              m_requireClose;
   bool              m_allowWickBreak;
   int               m_chochConfirmBars;
   double            m_minChochDisplacementATR;
   bool              m_requireDisplacement;

   double PointsATR(const double atrValue,const double mult) const { return atrValue*mult; }

public:
   void Init(const string sym,const ENUM_TIMEFRAMES tf,const int swingLength,const double minSwingDistPts,
             const double bufferATR,const bool requireClose,const bool allowWickBreak,
             const int chochConfirmBars,const double minChochDisplacementATR,const bool requireDisplacement)
     {
      m_symbol=sym; m_tf=tf;
      m_swings.Init(sym,tf,swingLength,minSwingDistPts);
      m_bias=BIAS_NEUTRAL;
      m_lastProcessedBar=0;
      ZeroMemory(m_lastBOS);
      ZeroMemory(m_lastCHoCH);
      m_bufferATR=bufferATR;
      m_requireClose=requireClose;
      m_allowWickBreak=allowWickBreak;
      m_chochConfirmBars=chochConfirmBars;
      m_minChochDisplacementATR=minChochDisplacementATR;
      m_requireDisplacement=requireDisplacement;
     }

   CSwingDetector *Swings() { return GetPointer(m_swings); }
   ENUM_BIAS Bias() const { return m_bias; }
   StructureEvent LastBOS() const { return m_lastBOS; }
   StructureEvent LastCHoCH() const { return m_lastCHoCH; }

   //--- Called once per new closed bar on this timeframe. atrValue must be the
   //--- ATR of THIS timeframe measured on the closed bar.
   bool Update(const double atrValue)
     {
      m_swings.Update();

      MqlRates rates[];
      ArraySetAsSeries(rates,true);
      int need=5;
      if(CopyRates(m_symbol,m_tf,0,need,rates) < need)
         return false;

      datetime closedBarTime = rates[1].time; // last fully closed bar
      if(closedBarTime == m_lastProcessedBar)
         return false;
      m_lastProcessedBar = closedBarTime;

      double closePrice = rates[1].close;
      double highPrice  = rates[1].high;
      double lowPrice   = rates[1].low;
      double bodySize   = MathAbs(rates[1].close-rates[1].open);
      double buffer     = PointsATR(atrValue,m_bufferATR);
      double minDispl    = PointsATR(atrValue,m_minChochDisplacementATR);

      double breakHighRef = m_allowWickBreak ? highPrice : closePrice;
      double breakLowRef  = m_allowWickBreak ? lowPrice  : closePrice;
      if(m_requireClose) { breakHighRef=closePrice; breakLowRef=closePrice; }

      //--- 1) Check bullish break of the last unbroken swing high
      SwingPoint sh;
      if(m_swings.GetLastUnbrokenHigh(sh) && breakHighRef > sh.price+buffer)
        {
         m_swings.MarkHighUsed(sh.time);
         bool displacementOk = !m_requireDisplacement || bodySize>=minDispl;
         // the counter-trend pivot must be recent, otherwise this is a stale level
         // break rather than a genuine one-leg structure shift
         bool recentEnough = (rates[1].time - sh.time) <= (long)m_chochConfirmBars*PeriodSeconds(m_tf)*50;
         if(m_bias==BIAS_BEARISH)
           {
            // reversal against prior bearish leg -> CHoCH
            if(displacementOk && recentEnough)
              {
               m_lastCHoCH.type=STRUCT_EVENT_CHOCH_BULL; m_lastCHoCH.time=rates[1].time;
               m_lastCHoCH.level=sh.price; m_lastCHoCH.breakPrice=closePrice;
               m_bias=BIAS_BULLISH;
              }
           }
         else
           {
            m_lastBOS.type=STRUCT_EVENT_BOS_BULL; m_lastBOS.time=rates[1].time;
            m_lastBOS.level=sh.price; m_lastBOS.breakPrice=closePrice;
            m_bias=BIAS_BULLISH;
           }
        }

      //--- 2) Check bearish break of the last unbroken swing low
      SwingPoint sl;
      if(m_swings.GetLastUnbrokenLow(sl) && breakLowRef < sl.price-buffer)
        {
         m_swings.MarkLowUsed(sl.time);
         bool displacementOk = !m_requireDisplacement || bodySize>=minDispl;
         bool recentEnough = (rates[1].time - sl.time) <= (long)m_chochConfirmBars*PeriodSeconds(m_tf)*50;
         if(m_bias==BIAS_BULLISH)
           {
            if(displacementOk && recentEnough)
              {
               m_lastCHoCH.type=STRUCT_EVENT_CHOCH_BEAR; m_lastCHoCH.time=rates[1].time;
               m_lastCHoCH.level=sl.price; m_lastCHoCH.breakPrice=closePrice;
               m_bias=BIAS_BEARISH;
              }
           }
         else
           {
            m_lastBOS.type=STRUCT_EVENT_BOS_BEAR; m_lastBOS.time=rates[1].time;
            m_lastBOS.level=sl.price; m_lastBOS.breakPrice=closePrice;
            m_bias=BIAS_BEARISH;
           }
        }

      return true;
     }

   //--- Higher-high/Higher-low (or LH/LL) confirmation used for M15 bias quality check
   ENUM_BIAS ConfirmedTrendBias() const
     {
      SwingPoint h0,h1,l0,l1;
      bool hasHigh1=m_swings.GetHigh(0,h0), hasHigh2=m_swings.GetHigh(1,h1);
      bool hasLow1 =m_swings.GetLow(0,l0),  hasLow2 =m_swings.GetLow(1,l1);
      if(hasHigh1 && hasHigh2 && hasLow1 && hasLow2)
        {
         bool higherHighs = h0.price>h1.price;
         bool higherLows  = l0.price>l1.price;
         bool lowerHighs  = h0.price<h1.price;
         bool lowerLows   = l0.price<l1.price;
         if(higherHighs && higherLows) return BIAS_BULLISH;
         if(lowerHighs && lowerLows)   return BIAS_BEARISH;
        }
      return BIAS_NEUTRAL;
     }

   //--- Bars elapsed (of this timeframe) since a given event time
   int BarsSince(const datetime t) const
     {
      if(t<=0) return INT_MAX;
      int shift = iBarShift(m_symbol,m_tf,t,false);
      return (shift<0)? INT_MAX : shift;
     }
  };

#endif // SMC_STRUCTUREANALYZER_MQH
