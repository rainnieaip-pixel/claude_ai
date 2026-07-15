//+------------------------------------------------------------------+
//|                                         SMC_SessionNews.mqh      |
//|  Trading-session window filter and a two-mode news filter        |
//|  (MT5 economic calendar when available, manual windows always).  |
//+------------------------------------------------------------------+
#ifndef SMC_SESSIONNEWS_MQH
#define SMC_SESSIONNEWS_MQH

#include "SMC_Definitions.mqh"

class CSessionManager
  {
private:
   int    m_gmtOffsetHours;
   int    m_londonStart, m_londonEnd;
   int    m_nyStart, m_nyEnd;
   bool   m_tradeLondon, m_tradeNY, m_tradeAsian;
   int    m_avoidFirstMin, m_avoidLastMin;

public:
   void Init(const int gmtOffsetHours,const int londonStart,const int londonEnd,const int nyStart,const int nyEnd,
             const bool tradeLondon,const bool tradeNY,const bool tradeAsian,
             const int avoidFirstMin,const int avoidLastMin)
     {
      m_gmtOffsetHours=gmtOffsetHours;
      m_londonStart=londonStart; m_londonEnd=londonEnd;
      m_nyStart=nyStart; m_nyEnd=nyEnd;
      m_tradeLondon=tradeLondon; m_tradeNY=tradeNY; m_tradeAsian=tradeAsian;
      m_avoidFirstMin=avoidFirstMin; m_avoidLastMin=avoidLastMin;
     }

   datetime ServerToGMT(const datetime serverTime) const { return serverTime - m_gmtOffsetHours*3600; }

   //--- returns true if inside [startHour,endHour) GMT, accounting for wrap past midnight
   bool InWindow(const int gmtHour,const int gmtMinute,const int startHour,const int endHour,
                 const int avoidFirstMin,const int avoidLastMin,bool &edgeBlocked) const
     {
      edgeBlocked=false;
      int minutesNow = gmtHour*60+gmtMinute;
      int startM = startHour*60;
      int endM   = endHour*60;
      bool inside;
      if(startM==endM) inside=false;
      else if(startM<endM) inside = (minutesNow>=startM && minutesNow<endM);
      else inside = (minutesNow>=startM || minutesNow<endM); // wraps midnight

      if(!inside) return false;

      int fromStart = (minutesNow-startM+1440)%1440;
      int toEnd     = (endM-minutesNow+1440)%1440;
      if(fromStart<avoidFirstMin || toEnd<=avoidLastMin) edgeBlocked=true;
      return true;
     }

   bool IsTradingAllowed(const datetime serverTime,string &activeSessionName) const
     {
      datetime gmt = ServerToGMT(serverTime);
      MqlDateTime dt; TimeToStruct(gmt,dt);
      activeSessionName="None";
      bool edge; bool allowed=false;

      if(m_tradeLondon && InWindow(dt.hour,dt.min,m_londonStart,m_londonEnd,m_avoidFirstMin,m_avoidLastMin,edge))
        { activeSessionName="London"; allowed = !edge; }

      if(m_tradeNY && InWindow(dt.hour,dt.min,m_nyStart,m_nyEnd,m_avoidFirstMin,m_avoidLastMin,edge))
        {
         if(activeSessionName=="London") activeSessionName="London/NY Overlap"; else activeSessionName="New York";
         allowed = allowed || !edge;
         if(edge && activeSessionName!="London/NY Overlap") allowed=false;
        }

      if(!m_tradeLondon && !m_tradeNY && m_tradeAsian)
        {
         // Asian = complement of London/NY, roughly 22:00-08:00 GMT
         if(InWindow(dt.hour,dt.min,22,m_londonStart,m_avoidFirstMin,m_avoidLastMin,edge))
           { activeSessionName="Asian"; allowed=!edge; }
        }

      return allowed;
     }
  };

//+------------------------------------------------------------------+
//|  News filter: MT5 Economic Calendar (when available) + manual    |
//|  blocked windows. Fails safe (never blocks the EA from running)  |
//|  if calendar data cannot be retrieved.                            |
//+------------------------------------------------------------------+
class CNewsFilter
  {
private:
   bool     m_useFilter;
   bool     m_blockHigh, m_blockMedium;
   int      m_minutesBefore, m_minutesAfter;
   bool     m_calendarWarningPrinted;
   datetime m_manualTimes[];

public:
   void Init(const bool useFilter,const bool blockHigh,const bool blockMedium,
             const int minutesBefore,const int minutesAfter,const string manualBlockedTimesCSV)
     {
      m_useFilter=useFilter; m_blockHigh=blockHigh; m_blockMedium=blockMedium;
      m_minutesBefore=minutesBefore; m_minutesAfter=minutesAfter;
      m_calendarWarningPrinted=false;
      ParseManualTimes(manualBlockedTimesCSV);
     }

   void ParseManualTimes(const string csv)
     {
      ArrayResize(m_manualTimes,0);
      string parts[];
      int n=StringSplit(csv,';',parts);
      for(int i=0;i<n;i++)
        {
         string s=parts[i];
         StringTrimLeft(s); StringTrimRight(s);
         if(StringLen(s)==0) continue;
         datetime t=StringToTime(s);
         if(t>0)
           {
            int m=ArraySize(m_manualTimes);
            ArrayResize(m_manualTimes,m+1);
            m_manualTimes[m]=t;
           }
        }
     }

   //--- returns true if now is inside a blocked news window
   bool IsBlocked(const datetime serverTime,const string currency,string &reason)
     {
      reason="";
      if(!m_useFilter) return false;

      for(int i=0;i<ArraySize(m_manualTimes);i++)
        {
         long diffMin = (long)(serverTime-m_manualTimes[i])/60;
         if(diffMin>=-m_minutesBefore && diffMin<=m_minutesAfter)
           { reason="Manual news window"; return true; }
        }

      MqlCalendarValue values[];
      datetime from = serverTime - m_minutesBefore*60 - 3600;
      datetime to   = serverTime + m_minutesAfter*60 + 3600;
      if(CalendarValueHistory(values,from,to,NULL,currency))
        {
         for(int i=0;i<ArraySize(values);i++)
           {
            MqlCalendarEvent ev;
            if(!CalendarEventById(values[i].event_id,ev)) continue;
            bool importantEnough = (ev.importance==CALENDAR_IMPORTANCE_HIGH && m_blockHigh) ||
                                    (ev.importance==CALENDAR_IMPORTANCE_MODERATE && m_blockMedium);
            if(!importantEnough) continue;
            long diffMin=(long)(serverTime-values[i].time)/60;
            if(diffMin>=-m_minutesBefore && diffMin<=m_minutesAfter)
              { reason="Calendar: "+ev.name; return true; }
           }
        }
      else
        {
         if(!m_calendarWarningPrinted)
           {
            PrintFormat("SMC EA WARNING: MT5 economic calendar unavailable (error %d). Continuing with manual news windows only.",GetLastError());
            m_calendarWarningPrinted=true;
           }
        }
      return false;
     }
  };

#endif // SMC_SESSIONNEWS_MQH
