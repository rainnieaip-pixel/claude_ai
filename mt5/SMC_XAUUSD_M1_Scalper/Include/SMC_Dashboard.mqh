//+------------------------------------------------------------------+
//|                                          SMC_Dashboard.mqh       |
//|  On-chart status panel and optional structure/zone drawing.      |
//|  All objects are prefixed and tracked so they can be cleanly     |
//|  removed on Deinit, and capped to avoid chart slowdown.          |
//+------------------------------------------------------------------+
#ifndef SMC_DASHBOARD_MQH
#define SMC_DASHBOARD_MQH

#include "SMC_Definitions.mqh"

struct DashboardData
  {
   string   eaName;
   string   version;
   string   symbol;
   double   spread;
   double   maxSpread;
   string   m15Bias;
   string   m5Structure;
   string   m1Structure;
   string   lastBOS;
   string   lastCHoCH;
   string   lastSweep;
   string   activeOB;
   string   activeFVG;
   string   pdZone;
   double   atr;
   int      score;
   int      requiredScore;
   string   sessionStatus;
   string   newsStatus;
   int      dailyTrades;
   double   dailyPL;
   int      consecutiveLosses;
   double   riskPercent;
   double   lotEstimate;
   bool     tradingAllowed;
   string   blockReason;
  };

class CChartDashboard
  {
private:
   string   m_prefix;
   long     m_chartId;
   int      m_objectCounter;
   int      m_maxObjects;
   string   m_managedObjects[];

   void TrackObject(const string name)
     {
      int n=ArraySize(m_managedObjects);
      ArrayResize(m_managedObjects,n+1);
      m_managedObjects[n]=name;
      while(ArraySize(m_managedObjects) > m_maxObjects)
        {
         ObjectDelete(m_chartId,m_managedObjects[0]);
         ArrayRemove(m_managedObjects,0,1);
        }
     }

   void Label(const string name,const string text,const int x,const int y,const color clr,const int fontSize=8)
     {
      string full=m_prefix+name;
      if(ObjectFind(m_chartId,full)<0)
        {
         ObjectCreate(m_chartId,full,OBJ_LABEL,0,0,0);
         ObjectSetInteger(m_chartId,full,OBJPROP_CORNER,CORNER_LEFT_UPPER);
         ObjectSetInteger(m_chartId,full,OBJPROP_XDISTANCE,x);
         ObjectSetInteger(m_chartId,full,OBJPROP_YDISTANCE,y);
         ObjectSetInteger(m_chartId,full,OBJPROP_FONTSIZE,fontSize);
         ObjectSetString(m_chartId,full,OBJPROP_FONT,"Consolas");
         ObjectSetInteger(m_chartId,full,OBJPROP_SELECTABLE,false);
         ObjectSetInteger(m_chartId,full,OBJPROP_HIDDEN,true);
        }
      ObjectSetString(m_chartId,full,OBJPROP_TEXT,text);
      ObjectSetInteger(m_chartId,full,OBJPROP_COLOR,clr);
     }

public:
   void Init(const string prefix,const long chartId,const int maxObjects)
     {
      m_prefix=prefix; m_chartId=chartId; m_maxObjects=MathMax(20,maxObjects);
      ArrayResize(m_managedObjects,0);
     }

   void RemoveAll()
     {
      ObjectsDeleteAll(m_chartId,m_prefix);
      ArrayResize(m_managedObjects,0);
     }

   void Draw(const DashboardData &d)
     {
      int x=10,y=15,dy=14;
      color hdr=clrGold, ok=clrLime, bad=clrTomato, neu=clrSilver;

      Label("hdr",StringFormat("%s %s | %s",d.eaName,d.version,d.symbol),x,y,hdr,9); y+=dy+2;
      Label("spread",StringFormat("Spread: %.1f / %.1f pts",d.spread,d.maxSpread),x,y,(d.spread>d.maxSpread?bad:neu)); y+=dy;
      Label("atr",StringFormat("ATR(M1): %s",DoubleToString(d.atr,_Digits)),x,y,neu); y+=dy;
      Label("m15",StringFormat("M15 Bias: %s",d.m15Bias),x,y,(d.m15Bias=="BULLISH"?ok:d.m15Bias=="BEARISH"?bad:neu)); y+=dy;
      Label("m5",StringFormat("M5 Structure: %s",d.m5Structure),x,y,neu); y+=dy;
      Label("m1",StringFormat("M1 Structure: %s",d.m1Structure),x,y,neu); y+=dy;
      Label("bos",StringFormat("Last BOS: %s",d.lastBOS),x,y,neu); y+=dy;
      Label("choch",StringFormat("Last CHoCH: %s",d.lastCHoCH),x,y,neu); y+=dy;
      Label("sweep",StringFormat("Last Sweep: %s",d.lastSweep),x,y,neu); y+=dy;
      Label("ob",StringFormat("Active OB: %s",d.activeOB),x,y,neu); y+=dy;
      Label("fvg",StringFormat("Active FVG: %s",d.activeFVG),x,y,neu); y+=dy;
      Label("pd",StringFormat("P/D Zone: %s",d.pdZone),x,y,neu); y+=dy;
      Label("score",StringFormat("Setup Score: %d / %d",d.score,d.requiredScore),x,y,(d.score>=d.requiredScore?ok:neu)); y+=dy;
      Label("sess",StringFormat("Session: %s",d.sessionStatus),x,y,neu); y+=dy;
      Label("news",StringFormat("News: %s",d.newsStatus),x,y,(d.newsStatus=="BLOCKED"?bad:neu)); y+=dy;
      Label("trades",StringFormat("Daily Trades: %d | Consec.Loss: %d",d.dailyTrades,d.consecutiveLosses),x,y,neu); y+=dy;
      Label("pl",StringFormat("Daily P/L: %.2f",d.dailyPL),x,y,(d.dailyPL<0?bad:ok)); y+=dy;
      Label("risk",StringFormat("Risk: %.2f%% | Est. Lot: %.2f",d.riskPercent,d.lotEstimate),x,y,neu); y+=dy;
      Label("status",StringFormat("Trading: %s",d.tradingAllowed?"ALLOWED":"BLOCKED"),x,y,(d.tradingAllowed?ok:bad),9); y+=dy;
      if(!d.tradingAllowed)
        { Label("reason",StringFormat("Reason: %s",d.blockReason),x,y,bad); y+=dy; }
      else
        { Label("reason","",x,y,bad); }
     }

   //--- structure/zone chart objects -----------------------------------------
   void DrawHLine(const string tag,const double price,const color clr,const ENUM_LINE_STYLE style=STYLE_DOT)
     {
      string name=m_prefix+"HL_"+tag+"_"+IntegerToString(m_objectCounter++);
      ObjectCreate(m_chartId,name,OBJ_HLINE,0,0,price);
      ObjectSetInteger(m_chartId,name,OBJPROP_COLOR,clr);
      ObjectSetInteger(m_chartId,name,OBJPROP_STYLE,style);
      ObjectSetInteger(m_chartId,name,OBJPROP_SELECTABLE,false);
      TrackObject(name);
     }

   void DrawRectangle(const string tag,const datetime t1,const double p1,const datetime t2,const double p2,
                       const color clr,const bool fill=true)
     {
      string name=m_prefix+"RC_"+tag+"_"+IntegerToString(m_objectCounter++);
      ObjectCreate(m_chartId,name,OBJ_RECTANGLE,0,t1,p1,t2,p2);
      ObjectSetInteger(m_chartId,name,OBJPROP_COLOR,clr);
      ObjectSetInteger(m_chartId,name,OBJPROP_FILL,fill);
      ObjectSetInteger(m_chartId,name,OBJPROP_BACK,true);
      ObjectSetInteger(m_chartId,name,OBJPROP_SELECTABLE,false);
      TrackObject(name);
     }

   void DrawTradeLine(const string tag,const double price,const color clr)
     {
      string name=m_prefix+"TL_"+tag;
      if(ObjectFind(m_chartId,name)<0)
        {
         ObjectCreate(m_chartId,name,OBJ_HLINE,0,0,price);
         ObjectSetInteger(m_chartId,name,OBJPROP_SELECTABLE,false);
        }
      ObjectSetDouble(m_chartId,name,OBJPROP_PRICE,price);
      ObjectSetInteger(m_chartId,name,OBJPROP_COLOR,clr);
      ObjectSetInteger(m_chartId,name,OBJPROP_STYLE,STYLE_DASH);
     }

   void RemoveTradeLines()
     {
      ObjectDelete(m_chartId,m_prefix+"TL_Entry");
      ObjectDelete(m_chartId,m_prefix+"TL_SL");
      ObjectDelete(m_chartId,m_prefix+"TL_TP1");
      ObjectDelete(m_chartId,m_prefix+"TL_TP2");
     }
  };

#endif // SMC_DASHBOARD_MQH
