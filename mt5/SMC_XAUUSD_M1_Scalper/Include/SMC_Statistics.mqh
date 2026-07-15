//+------------------------------------------------------------------+
//|                                          SMC_Statistics.mqh      |
//|  Daily trade statistics and protection rules. State survives     |
//|  terminal restarts via terminal Global Variables, keyed by       |
//|  symbol + magic number so multiple charts do not collide.        |
//+------------------------------------------------------------------+
#ifndef SMC_STATISTICS_MQH
#define SMC_STATISTICS_MQH

#include "SMC_Definitions.mqh"

class CStatisticsManager
  {
private:
   string   m_prefix;
   int      m_currentDay;      // YYYYMMDD of broker server time
   int      m_dailyTrades;
   int      m_dailySessionTrades;
   int      m_dailyLosses;
   int      m_consecutiveLosses;
   double   m_dailyPL;             // money
   double   m_dayStartBalance;
   datetime m_lastTradeCloseTime;
   datetime m_lastLossCloseTime;

   string GVName(const string key) const { return m_prefix+"_"+key; }

   int DayKey(const datetime t) const
     {
      MqlDateTime dt; TimeToStruct(t,dt);
      return dt.year*10000+dt.mon*100+dt.day;
     }

   void Persist()
     {
      GlobalVariableSet(GVName("Day"),(double)m_currentDay);
      GlobalVariableSet(GVName("Trades"),(double)m_dailyTrades);
      GlobalVariableSet(GVName("SessTrades"),(double)m_dailySessionTrades);
      GlobalVariableSet(GVName("Losses"),(double)m_dailyLosses);
      GlobalVariableSet(GVName("ConsecLoss"),(double)m_consecutiveLosses);
      GlobalVariableSet(GVName("PL"),m_dailyPL);
      GlobalVariableSet(GVName("StartBal"),m_dayStartBalance);
      GlobalVariableSet(GVName("LastClose"),(double)m_lastTradeCloseTime);
      GlobalVariableSet(GVName("LastLoss"),(double)m_lastLossCloseTime);
     }

   void ResetDay(const datetime now)
     {
      m_currentDay=DayKey(now);
      m_dailyTrades=0; m_dailySessionTrades=0; m_dailyLosses=0; m_consecutiveLosses=0;
      m_dailyPL=0; m_dayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE);
      Persist();
     }

public:
   void Init(const string symbol,const long magic)
     {
      m_prefix=StringFormat("SMC_EA_%s_%d",symbol,(int)magic);
      datetime now=TimeCurrent();

      if(GlobalVariableCheck(GVName("Day")))
        {
         m_currentDay        =(int)GlobalVariableGet(GVName("Day"));
         m_dailyTrades        =(int)GlobalVariableGet(GVName("Trades"));
         m_dailySessionTrades =(int)GlobalVariableGet(GVName("SessTrades"));
         m_dailyLosses         =(int)GlobalVariableGet(GVName("Losses"));
         m_consecutiveLosses    =(int)GlobalVariableGet(GVName("ConsecLoss"));
         m_dailyPL             =GlobalVariableGet(GVName("PL"));
         m_dayStartBalance      =GlobalVariableGet(GVName("StartBal"));
         m_lastTradeCloseTime =(datetime)GlobalVariableGet(GVName("LastClose"));
         m_lastLossCloseTime  =(datetime)GlobalVariableGet(GVName("LastLoss"));
        }
      else
        {
         ResetDay(now);
        }

      if(DayKey(now)!=m_currentDay)
         ResetDay(now);
     }

   void CheckNewDay()
     {
      datetime now=TimeCurrent();
      if(DayKey(now)!=m_currentDay)
         ResetDay(now);
     }

   void ResetSessionCounter() { m_dailySessionTrades=0; Persist(); }

   void RegisterTradeResult(const double profit)
     {
      CheckNewDay();
      m_dailyTrades++;
      m_dailySessionTrades++;
      m_dailyPL+=profit;
      datetime now=TimeCurrent();
      m_lastTradeCloseTime=now;
      if(profit<0)
        {
         m_dailyLosses++;
         m_consecutiveLosses++;
         m_lastLossCloseTime=now;
        }
      else
         m_consecutiveLosses=0;
      Persist();
     }

   //--- Evaluate all daily protection rules; returns true if trading allowed
   bool CanTrade(const int maxTradesPerDay,const int maxLossesPerDay,const int maxConsecutiveLosses,
                 const double maxDailyLossPercent,const double dailyProfitTargetPercent,
                 const int cooldownMinutesAfterLoss,const int minMinutesBetweenTrades,
                 const int maxTradesPerSession,string &blockReason)
     {
      CheckNewDay();
      datetime now=TimeCurrent();

      if(maxTradesPerDay>0 && m_dailyTrades>=maxTradesPerDay) { blockReason="Max trades/day reached"; return false; }
      if(maxTradesPerSession>0 && m_dailySessionTrades>=maxTradesPerSession) { blockReason="Max trades/session reached"; return false; }
      if(maxLossesPerDay>0 && m_dailyLosses>=maxLossesPerDay) { blockReason="Max losing trades/day reached"; return false; }
      if(maxConsecutiveLosses>0 && m_consecutiveLosses>=maxConsecutiveLosses) { blockReason="Max consecutive losses reached"; return false; }

      if(m_dayStartBalance>0)
        {
         double lossPercent = -m_dailyPL/m_dayStartBalance*100.0;
         if(maxDailyLossPercent>0 && lossPercent>=maxDailyLossPercent) { blockReason="Daily loss limit reached"; return false; }
         double profitPercent = m_dailyPL/m_dayStartBalance*100.0;
         if(dailyProfitTargetPercent>0 && profitPercent>=dailyProfitTargetPercent) { blockReason="Daily profit target reached"; return false; }
        }

      if(cooldownMinutesAfterLoss>0 && m_lastLossCloseTime>0)
        {
         double minsSinceLoss=(now-m_lastLossCloseTime)/60.0;
         if(minsSinceLoss<cooldownMinutesAfterLoss) { blockReason=StringFormat("Cooldown after loss (%.0f/%d min)",minsSinceLoss,cooldownMinutesAfterLoss); return false; }
        }

      if(minMinutesBetweenTrades>0 && m_lastTradeCloseTime>0)
        {
         double minsSinceTrade=(now-m_lastTradeCloseTime)/60.0;
         if(minsSinceTrade<minMinutesBetweenTrades) { blockReason=StringFormat("Min time between trades (%.0f/%d min)",minsSinceTrade,minMinutesBetweenTrades); return false; }
        }

      blockReason="";
      return true;
     }

   int    DailyTrades() const { return m_dailyTrades; }
   int    DailyLosses() const { return m_dailyLosses; }
   int    ConsecutiveLosses() const { return m_consecutiveLosses; }
   double DailyPL() const { return m_dailyPL; }
   double DailyPLPercent() const { return SafeDivide(m_dailyPL,m_dayStartBalance,0.0)*100.0; }
  };

#endif // SMC_STATISTICS_MQH
