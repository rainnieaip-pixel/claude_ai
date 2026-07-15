//+------------------------------------------------------------------+
//|                                    SMC_OrderBlockDetector.mqh    |
//|  Detects the last opposite-colour candle preceding a strong      |
//|  displacement move that produced a confirmed BOS/CHoCH, tracks   |
//|  mitigation state and validity ageing.                           |
//+------------------------------------------------------------------+
#ifndef SMC_ORDERBLOCKDETECTOR_MQH
#define SMC_ORDERBLOCKDETECTOR_MQH

#include "SMC_Definitions.mqh"

#define SMC_MAX_OBS 40

class COrderBlockDetector
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   int               m_searchBars;
   double            m_maxSizeATR;
   double            m_minDisplacementATR;
   ENUM_OB_ZONE_MODE m_zoneMode;
   ENUM_OB_MITIGATION_MODE m_mitigationMode;
   bool              m_freshOnly;
   int               m_maxRetests;
   int               m_validityBars;

   OrderBlockInfo    m_bullOBs[];
   OrderBlockInfo    m_bearOBs[];

   void ComputeZone(const MqlRates &c,const bool bullish,double &zoneHigh,double &zoneLow,double &mid)
     {
      switch(m_zoneMode)
        {
         case OB_ZONE_BODY_ONLY:
            zoneHigh = MathMax(c.open,c.close); zoneLow = MathMin(c.open,c.close);
            break;
         case OB_ZONE_OPEN_TO_LOW:
            if(bullish) { zoneHigh=c.open; zoneLow=c.low; } else { zoneHigh=c.high; zoneLow=c.open; }
            break;
         case OB_ZONE_MIDPOINT:
           {
            // collapse the zone to a narrow band around the candle's 50% level,
            // giving a precise midpoint-style retest/limit entry
            double full=(c.high+c.low)/2.0;
            double band=(c.high-c.low)*0.10;
            zoneHigh=full+band; zoneLow=full-band;
            break;
           }
         default: // OB_ZONE_FULL_RANGE
            zoneHigh=c.high; zoneLow=c.low;
            break;
        }
      mid=(zoneHigh+zoneLow)/2.0;
     }

public:
   void Init(const string sym,const ENUM_TIMEFRAMES tf,const int searchBars,const double maxSizeATR,
             const double minDisplacementATR,const ENUM_OB_ZONE_MODE zoneMode,
             const ENUM_OB_MITIGATION_MODE mitigationMode,const bool freshOnly,const int maxRetests,
             const int validityBars)
     {
      m_symbol=sym; m_tf=tf; m_searchBars=searchBars; m_maxSizeATR=maxSizeATR;
      m_minDisplacementATR=minDisplacementATR; m_zoneMode=zoneMode; m_mitigationMode=mitigationMode;
      m_freshOnly=freshOnly; m_maxRetests=maxRetests; m_validityBars=validityBars;
      ArrayResize(m_bullOBs,0); ArrayResize(m_bearOBs,0);
     }

   //--- Called after a bullish/bearish BOS or CHoCH confirms at eventTime.
   bool DetectFromEvent(const datetime eventTime,const bool bullish,const double atrValue)
     {
      int dispShift = iBarShift(m_symbol,m_tf,eventTime,false);
      if(dispShift<0) return false;

      MqlRates r[];
      ArraySetAsSeries(r,true);
      int needBars = dispShift+m_searchBars+2;
      if(CopyRates(m_symbol,m_tf,0,needBars,r) < needBars) return false;

      for(int s=dispShift; s<dispShift+m_searchBars && s<ArraySize(r)-1; s++)
        {
         bool candleIsOpposite = bullish ? (r[s].close<r[s].open) : (r[s].close>r[s].open);
         if(!candleIsOpposite) continue;

         double obRange = r[s].high-r[s].low;
         if(obRange > atrValue*m_maxSizeATR) continue;

         double dispMove = bullish ? (r[dispShift].close - r[s].close) : (r[s].close - r[dispShift].close);
         if(dispMove < atrValue*m_minDisplacementATR) continue;

         OrderBlockInfo ob;
         ob.bullish=bullish; ob.time=r[s].time;
         ComputeZone(r[s],bullish,ob.zoneHigh,ob.zoneLow,ob.midpoint);
         ob.mitigated=false; ob.fresh=true; ob.retestCount=0; ob.barIndexCreated=s; ob.valid=true;

         if(bullish)
           {
            for(int i=0;i<ArraySize(m_bullOBs);i++) if(m_bullOBs[i].time==ob.time) return true; // already tracked
            int n=ArraySize(m_bullOBs); ArrayResize(m_bullOBs,n+1); m_bullOBs[n]=ob;
           }
         else
           {
            for(int i=0;i<ArraySize(m_bearOBs);i++) if(m_bearOBs[i].time==ob.time) return true;
            int n=ArraySize(m_bearOBs); ArrayResize(m_bearOBs,n+1); m_bearOBs[n]=ob;
           }
         return true;
        }
      return false;
     }

   //--- Update mitigation / freshness / aging state; call once per closed bar
   void UpdateState()
     {
      MqlRates r[];
      ArraySetAsSeries(r,true);
      if(CopyRates(m_symbol,m_tf,0,3,r) < 2) return;
      double lastClose=r[1].close, lastHigh=r[1].high, lastLow=r[1].low;
      int curShift = 0;

      for(int i=ArraySize(m_bullOBs)-1;i>=0;i--)
        {
         int age = iBarShift(m_symbol,m_tf,m_bullOBs[i].time,false);
         if(age>m_validityBars || age<0) { ArrayRemove(m_bullOBs,i,1); continue; }
         bool touched=false;
         switch(m_mitigationMode)
           {
            case OB_MITIGATION_BODY_CLOSE: touched = lastClose < m_bullOBs[i].zoneLow; break;
            case OB_MITIGATION_FULL_INVALIDATION: touched = lastClose < m_bullOBs[i].zoneLow; break;
            default: touched = lastLow <= m_bullOBs[i].zoneHigh; break; // wick touch = any dip into zone
           }
         if(touched)
           {
            if(m_bullOBs[i].fresh) { m_bullOBs[i].fresh=false; }
            m_bullOBs[i].retestCount++;
            if(m_mitigationMode==OB_MITIGATION_FULL_INVALIDATION || m_bullOBs[i].retestCount>m_maxRetests)
               m_bullOBs[i].mitigated=true;
            else if(m_mitigationMode==OB_MITIGATION_BODY_CLOSE && lastClose<m_bullOBs[i].zoneLow)
               m_bullOBs[i].mitigated=true;
           }
         if(m_bullOBs[i].mitigated) ArrayRemove(m_bullOBs,i,1);
        }

      for(int i=ArraySize(m_bearOBs)-1;i>=0;i--)
        {
         int age = iBarShift(m_symbol,m_tf,m_bearOBs[i].time,false);
         if(age>m_validityBars || age<0) { ArrayRemove(m_bearOBs,i,1); continue; }
         bool touched=false;
         switch(m_mitigationMode)
           {
            case OB_MITIGATION_BODY_CLOSE: touched = lastClose > m_bearOBs[i].zoneHigh; break;
            case OB_MITIGATION_FULL_INVALIDATION: touched = lastClose > m_bearOBs[i].zoneHigh; break;
            default: touched = lastHigh >= m_bearOBs[i].zoneLow; break;
           }
         if(touched)
           {
            if(m_bearOBs[i].fresh) { m_bearOBs[i].fresh=false; }
            m_bearOBs[i].retestCount++;
            if(m_mitigationMode==OB_MITIGATION_FULL_INVALIDATION || m_bearOBs[i].retestCount>m_maxRetests)
               m_bearOBs[i].mitigated=true;
            else if(m_mitigationMode==OB_MITIGATION_BODY_CLOSE && lastClose>m_bearOBs[i].zoneHigh)
               m_bearOBs[i].mitigated=true;
           }
         if(m_bearOBs[i].mitigated) ArrayRemove(m_bearOBs,i,1);
        }
     }

   int BullCount() const { return ArraySize(m_bullOBs); }
   int BearCount() const { return ArraySize(m_bearOBs); }
   bool GetBull(const int idxFromEnd,OrderBlockInfo &out) const
     { int n=ArraySize(m_bullOBs); int i=n-1-idxFromEnd; if(i<0||i>=n) return false; out=m_bullOBs[i]; return true; }
   bool GetBear(const int idxFromEnd,OrderBlockInfo &out) const
     { int n=ArraySize(m_bearOBs); int i=n-1-idxFromEnd; if(i<0||i>=n) return false; out=m_bearOBs[i]; return true; }

   //--- most recent order block whose zone contains price and passes freshness rule
   bool FindRetestable(const bool bullish,const double price,OrderBlockInfo &out) const
     {
      if(bullish)
        {
         for(int i=ArraySize(m_bullOBs)-1;i>=0;i--)
           {
            if(m_freshOnly && !m_bullOBs[i].fresh) continue;
            if(m_bullOBs[i].mitigated) continue;
            if(price<=m_bullOBs[i].zoneHigh && price>=m_bullOBs[i].zoneLow) { out=m_bullOBs[i]; return true; }
           }
        }
      else
        {
         for(int i=ArraySize(m_bearOBs)-1;i>=0;i--)
           {
            if(m_freshOnly && !m_bearOBs[i].fresh) continue;
            if(m_bearOBs[i].mitigated) continue;
            if(price>=m_bearOBs[i].zoneLow && price<=m_bearOBs[i].zoneHigh) { out=m_bearOBs[i]; return true; }
           }
        }
      return false;
     }

   //--- nearest opposing (untouched) order block beyond fromPrice, for TP targeting
   bool NearestOpposing(const bool wantBullishOB,const double fromPrice,double &nearEdge) const
     {
      bool found=false;
      if(wantBullishOB)
        {
         for(int i=0;i<ArraySize(m_bullOBs);i++)
            if(m_bullOBs[i].zoneHigh>fromPrice && (!found || m_bullOBs[i].zoneLow<nearEdge)) { nearEdge=m_bullOBs[i].zoneLow; found=true; }
        }
      else
        {
         for(int i=0;i<ArraySize(m_bearOBs);i++)
            if(m_bearOBs[i].zoneLow<fromPrice && (!found || m_bearOBs[i].zoneHigh>nearEdge)) { nearEdge=m_bearOBs[i].zoneHigh; found=true; }
        }
      return found;
     }
  };

#endif // SMC_ORDERBLOCKDETECTOR_MQH
