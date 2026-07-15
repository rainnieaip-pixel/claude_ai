//+------------------------------------------------------------------+
//|                                          SMC_Indicators.mqh      |
//|  Thin wrappers around iRSI / iMACD plus a self-computed session  |
//|  VWAP and a tick-volume moving-average filter. All handles are   |
//|  validated on creation and released in Deinit().                 |
//+------------------------------------------------------------------+
#ifndef SMC_INDICATORS_MQH
#define SMC_INDICATORS_MQH

#include "SMC_Definitions.mqh"

class CIndicatorSuite
  {
private:
   string   m_symbol;
   int      m_rsiHandle;
   int      m_macdHandle;
   int      m_atrM1Handle, m_atrM5Handle, m_atrM15Handle;
   int      m_volumeAvgPeriod;
   double   m_minVolumeMultiplier;

   //--- VWAP state
   ENUM_VWAP_RESET m_vwapResetMode;
   double   m_vwapCumPV;
   double   m_vwapCumVol;
   datetime m_vwapSessionStart;

public:
   void Init(const string sym)
     {
      m_symbol=sym;
      m_rsiHandle=INVALID_HANDLE; m_macdHandle=INVALID_HANDLE;
      m_atrM1Handle=INVALID_HANDLE; m_atrM5Handle=INVALID_HANDLE; m_atrM15Handle=INVALID_HANDLE;
      m_vwapCumPV=0; m_vwapCumVol=0; m_vwapSessionStart=0;
     }

   bool CreateATRHandles(const int period)
     {
      m_atrM1Handle  = iATR(m_symbol,PERIOD_M1,period);
      m_atrM5Handle  = iATR(m_symbol,PERIOD_M5,period);
      m_atrM15Handle = iATR(m_symbol,PERIOD_M15,period);
      return(m_atrM1Handle!=INVALID_HANDLE && m_atrM5Handle!=INVALID_HANDLE && m_atrM15Handle!=INVALID_HANDLE);
     }

   bool CreateRSIHandle(const int period,const ENUM_TIMEFRAMES tf)
     {
      m_rsiHandle=iRSI(m_symbol,tf,period,PRICE_CLOSE);
      return m_rsiHandle!=INVALID_HANDLE;
     }

   bool CreateMACDHandle(const int fastEma,const int slowEma,const int signalPeriod,const ENUM_TIMEFRAMES tf)
     {
      m_macdHandle=iMACD(m_symbol,tf,fastEma,slowEma,signalPeriod,PRICE_CLOSE);
      return m_macdHandle!=INVALID_HANDLE;
     }

   void ReleaseAll()
     {
      if(m_rsiHandle!=INVALID_HANDLE)  IndicatorRelease(m_rsiHandle);
      if(m_macdHandle!=INVALID_HANDLE) IndicatorRelease(m_macdHandle);
      if(m_atrM1Handle!=INVALID_HANDLE)  IndicatorRelease(m_atrM1Handle);
      if(m_atrM5Handle!=INVALID_HANDLE)  IndicatorRelease(m_atrM5Handle);
      if(m_atrM15Handle!=INVALID_HANDLE) IndicatorRelease(m_atrM15Handle);
     }

   bool GetATR(const ENUM_TIMEFRAMES tf,double &value,const int shift=1)
     {
      int handle = (tf==PERIOD_M1)?m_atrM1Handle : (tf==PERIOD_M5)?m_atrM5Handle : m_atrM15Handle;
      if(handle==INVALID_HANDLE) return false;
      double buf[];
      ArraySetAsSeries(buf,true);
      if(CopyBuffer(handle,0,shift,1,buf) < 1) return false;
      value=buf[0];
      return value>0;
     }

   bool GetRSI(double &value,const int shift=1)
     {
      if(m_rsiHandle==INVALID_HANDLE) return false;
      double buf[]; ArraySetAsSeries(buf,true);
      if(CopyBuffer(m_rsiHandle,0,shift,1,buf) < 1) return false;
      value=buf[0];
      return true;
     }

   bool GetMACD(double &mainLine,double &signalLine,const int shift=1)
     {
      if(m_macdHandle==INVALID_HANDLE) return false;
      double mainBuf[],signalBuf[];
      ArraySetAsSeries(mainBuf,true); ArraySetAsSeries(signalBuf,true);
      if(CopyBuffer(m_macdHandle,0,shift,1,mainBuf) < 1) return false;
      if(CopyBuffer(m_macdHandle,1,shift,1,signalBuf) < 1) return false;
      mainLine=mainBuf[0]; signalLine=signalBuf[0];
      return true;
     }

   bool GetMACDHistogram(double &histNow,double &histPrev)
     {
      double m0,s0,m1,s1;
      if(!GetMACD(m0,s0,1)) return false;
      if(!GetMACD(m1,s1,2)) return false;
      histNow=m0-s0; histPrev=m1-s1;
      return true;
     }

   //--- Tick-volume expansion check: last closed candle's volume vs its moving average
   bool TickVolumeExpanded(const ENUM_TIMEFRAMES tf,const int avgPeriod,const double multiplier,bool &expanded)
     {
      long vol[];
      ArraySetAsSeries(vol,true);
      int need=avgPeriod+2;
      if(CopyTickVolume(m_symbol,tf,0,need,vol) < need) return false;
      double sum=0;
      for(int i=2;i<need;i++) sum+=(double)vol[i]; // exclude forming bar(0) and last closed(1) from the average baseline
      double avg=sum/(need-2);
      expanded = (avg>0) && ((double)vol[1] >= avg*multiplier);
      return true;
     }

   //--- Session VWAP, recomputed incrementally on each new M1 closed bar
   void UpdateVWAP(const ENUM_VWAP_RESET resetMode,const int brokerGmtOffsetHours)
     {
      m_vwapResetMode=resetMode;
      MqlRates r[];
      ArraySetAsSeries(r,true);
      if(CopyRates(m_symbol,PERIOD_M1,1,1,r) < 1) return;

      MqlDateTime dt;
      TimeToStruct(r[0].time,dt);
      datetime sessionStart;
      switch(resetMode)
        {
         case VWAP_RESET_LONDON:  { dt.hour=8-brokerGmtOffsetHours;  dt.min=0; dt.sec=0; sessionStart=StructToTime(dt); break; }
         case VWAP_RESET_NEWYORK:{ dt.hour=13-brokerGmtOffsetHours; dt.min=0; dt.sec=0; sessionStart=StructToTime(dt); break; }
         default: { dt.hour=0; dt.min=0; dt.sec=0; sessionStart=StructToTime(dt); break; } // Daily (broker day)
        }
      if(sessionStart>r[0].time) sessionStart-=86400;

      if(sessionStart!=m_vwapSessionStart)
        {
         m_vwapSessionStart=sessionStart;
         m_vwapCumPV=0; m_vwapCumVol=0;
        }

      double typicalPrice=(r[0].high+r[0].low+r[0].close)/3.0;
      double vol=(double)r[0].tick_volume;
      m_vwapCumPV  += typicalPrice*vol;
      m_vwapCumVol += vol;
     }

   double VWAP() const { return SafeDivide(m_vwapCumPV,m_vwapCumVol,0.0); }
   bool   VWAPReady() const { return m_vwapCumVol>0; }
  };

#endif // SMC_INDICATORS_MQH
