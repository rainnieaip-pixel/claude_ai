//+------------------------------------------------------------------+
//|                                        SMC_FVGDetector.mqh       |
//|  Three-candle Fair Value Gap detection and fill-state tracking.  |
//+------------------------------------------------------------------+
#ifndef SMC_FVGDETECTOR_MQH
#define SMC_FVGDETECTOR_MQH

#include "SMC_Definitions.mqh"

#define SMC_MAX_FVGS 40

class CFVGDetector
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   double            m_minSizeATR;
   double            m_maxSizeATR;
   int               m_validityBars;
   double            m_fillThresholdPct;
   bool              m_requireDisplacement;
   datetime          m_lastProcessedBar;

   FVGInfo           m_bullFVGs[];
   FVGInfo           m_bearFVGs[];

public:
   void Init(const string sym,const ENUM_TIMEFRAMES tf,const double minSizeATR,const double maxSizeATR,
             const int validityBars,const double fillThresholdPct,const bool requireDisplacement)
     {
      m_symbol=sym; m_tf=tf; m_minSizeATR=minSizeATR; m_maxSizeATR=maxSizeATR;
      m_validityBars=validityBars; m_fillThresholdPct=fillThresholdPct;
      m_requireDisplacement=requireDisplacement; m_lastProcessedBar=0;
      ArrayResize(m_bullFVGs,0); ArrayResize(m_bearFVGs,0);
     }

   //--- Call once per new closed bar. atrValue = ATR of this timeframe.
   bool Update(const double atrValue)
     {
      MqlRates r[];
      ArraySetAsSeries(r,true);
      if(CopyRates(m_symbol,m_tf,0,5,r) < 4) return false;

      datetime closedBarTime = r[1].time;
      if(closedBarTime==m_lastProcessedBar) { RefreshFillState(); return false; }
      m_lastProcessedBar=closedBarTime;

      // candle1 = r[3] (oldest), candle2 = r[2], candle3 = r[1] (newest closed)
      double gapUpSize   = r[1].low  - r[3].high;
      double gapDownSize = r[3].low  - r[1].high;
      bool candle2Bull = r[2].close>r[2].open;
      bool candle2Bear = r[2].close<r[2].open;

      if(gapUpSize > atrValue*m_minSizeATR && gapUpSize < atrValue*m_maxSizeATR)
        {
         bool displOk = !m_requireDisplacement || candle2Bull;
         if(displOk)
           {
            FVGInfo f; f.bullish=true; f.time=r[2].time; f.top=r[1].low; f.bottom=r[3].high;
            f.midpoint=(f.top+f.bottom)/2.0; f.fillPercent=0; f.filled=false;
            f.barIndexCreated=1; f.valid=true;
            int n=ArraySize(m_bullFVGs); ArrayResize(m_bullFVGs,n+1); m_bullFVGs[n]=f;
           }
        }
      if(gapDownSize > atrValue*m_minSizeATR && gapDownSize < atrValue*m_maxSizeATR)
        {
         bool displOk = !m_requireDisplacement || candle2Bear;
         if(displOk)
           {
            FVGInfo f; f.bullish=false; f.time=r[2].time; f.top=r[3].low; f.bottom=r[1].high;
            f.midpoint=(f.top+f.bottom)/2.0; f.fillPercent=0; f.filled=false;
            f.barIndexCreated=1; f.valid=true;
            int n=ArraySize(m_bearFVGs); ArrayResize(m_bearFVGs,n+1); m_bearFVGs[n]=f;
           }
        }

      RefreshFillState();
      return true;
     }

   void RefreshFillState()
     {
      MqlRates r[];
      ArraySetAsSeries(r,true);
      if(CopyRates(m_symbol,m_tf,0,2,r) < 2) return;
      double lastLow=r[1].low, lastHigh=r[1].high;

      for(int i=ArraySize(m_bullFVGs)-1;i>=0;i--)
        {
         int age = iBarShift(m_symbol,m_tf,m_bullFVGs[i].time,false);
         if(age<0 || age>m_validityBars) { ArrayRemove(m_bullFVGs,i,1); continue; }
         double range=m_bullFVGs[i].top-m_bullFVGs[i].bottom;
         if(range>0 && lastLow<m_bullFVGs[i].top)
           {
            double filled = (m_bullFVGs[i].top-MathMax(lastLow,m_bullFVGs[i].bottom))/range*100.0;
            if(filled>m_bullFVGs[i].fillPercent) m_bullFVGs[i].fillPercent=filled;
           }
         if(m_bullFVGs[i].fillPercent>=m_fillThresholdPct)
           {
            m_bullFVGs[i].filled=true;
            if(m_bullFVGs[i].fillPercent>=99.0) ArrayRemove(m_bullFVGs,i,1);
           }
        }

      for(int i=ArraySize(m_bearFVGs)-1;i>=0;i--)
        {
         int age = iBarShift(m_symbol,m_tf,m_bearFVGs[i].time,false);
         if(age<0 || age>m_validityBars) { ArrayRemove(m_bearFVGs,i,1); continue; }
         double range=m_bearFVGs[i].top-m_bearFVGs[i].bottom;
         if(range>0 && lastHigh>m_bearFVGs[i].bottom)
           {
            double filled = (MathMin(lastHigh,m_bearFVGs[i].top)-m_bearFVGs[i].bottom)/range*100.0;
            if(filled>m_bearFVGs[i].fillPercent) m_bearFVGs[i].fillPercent=filled;
           }
         if(m_bearFVGs[i].fillPercent>=m_fillThresholdPct)
           {
            m_bearFVGs[i].filled=true;
            if(m_bearFVGs[i].fillPercent>=99.0) ArrayRemove(m_bearFVGs,i,1);
           }
        }
     }

   int BullCount() const { return ArraySize(m_bullFVGs); }
   int BearCount() const { return ArraySize(m_bearFVGs); }
   bool GetBull(const int idxFromEnd,FVGInfo &out) const
     { int n=ArraySize(m_bullFVGs); int i=n-1-idxFromEnd; if(i<0||i>=n) return false; out=m_bullFVGs[i]; return true; }
   bool GetBear(const int idxFromEnd,FVGInfo &out) const
     { int n=ArraySize(m_bearFVGs); int i=n-1-idxFromEnd; if(i<0||i>=n) return false; out=m_bearFVGs[i]; return true; }

   bool FindRetestable(const bool bullish,const double price,FVGInfo &out) const
     {
      if(bullish)
        {
         for(int i=ArraySize(m_bullFVGs)-1;i>=0;i--)
           {
            if(m_bullFVGs[i].filled) continue;
            if(price<=m_bullFVGs[i].top && price>=m_bullFVGs[i].bottom) { out=m_bullFVGs[i]; return true; }
           }
        }
      else
        {
         for(int i=ArraySize(m_bearFVGs)-1;i>=0;i--)
           {
            if(m_bearFVGs[i].filled) continue;
            if(price>=m_bearFVGs[i].bottom && price<=m_bearFVGs[i].top) { out=m_bearFVGs[i]; return true; }
           }
        }
      return false;
     }

   bool NearestOpposing(const bool wantBullishFVG,const double fromPrice,double &nearEdge) const
     {
      bool found=false;
      if(wantBullishFVG)
        {
         for(int i=0;i<ArraySize(m_bullFVGs);i++)
            if(m_bullFVGs[i].top>fromPrice && !m_bullFVGs[i].filled && (!found || m_bullFVGs[i].bottom<nearEdge)) { nearEdge=m_bullFVGs[i].bottom; found=true; }
        }
      else
        {
         for(int i=0;i<ArraySize(m_bearFVGs);i++)
            if(m_bearFVGs[i].bottom<fromPrice && !m_bearFVGs[i].filled && (!found || m_bearFVGs[i].top>nearEdge)) { nearEdge=m_bearFVGs[i].top; found=true; }
        }
      return found;
     }
  };

#endif // SMC_FVGDETECTOR_MQH
