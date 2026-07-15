//+------------------------------------------------------------------+
//|                                          SMC_RiskManager.mqh     |
//|  Broker-agnostic position sizing and stop/target math. Never     |
//|  assumes a fixed XAUUSD pip value - everything is derived from   |
//|  SymbolInfo* so it works across brokers, digit formats and       |
//|  contract sizes.                                                  |
//+------------------------------------------------------------------+
#ifndef SMC_RISKMANAGER_MQH
#define SMC_RISKMANAGER_MQH

#include "SMC_Definitions.mqh"

class CRiskManager
  {
private:
   string   m_symbol;
   int      m_digits;
   double   m_point;
   double   m_tickSize;
   double   m_tickValue;
   double   m_volMin, m_volMax, m_volStep;
   int      m_stopLevelPoints;
   int      m_freezeLevelPoints;

public:
   void Init(const string sym)
     {
      m_symbol=sym;
      m_digits   =(int)SymbolInfoInteger(sym,SYMBOL_DIGITS);
      m_point    =SymbolInfoDouble(sym,SYMBOL_POINT);
      m_tickSize =SymbolInfoDouble(sym,SYMBOL_TRADE_TICK_SIZE);
      m_tickValue=SymbolInfoDouble(sym,SYMBOL_TRADE_TICK_VALUE);
      m_volMin   =SymbolInfoDouble(sym,SYMBOL_VOLUME_MIN);
      m_volMax   =SymbolInfoDouble(sym,SYMBOL_VOLUME_MAX);
      m_volStep  =SymbolInfoDouble(sym,SYMBOL_VOLUME_STEP);
      m_stopLevelPoints  =(int)SymbolInfoInteger(sym,SYMBOL_TRADE_STOPS_LEVEL);
      m_freezeLevelPoints=(int)SymbolInfoInteger(sym,SYMBOL_TRADE_FREEZE_LEVEL);
      if(m_tickSize<=0)  m_tickSize=m_point;
      if(m_volStep<=0)   m_volStep=0.01;
      if(m_volMin<=0)    m_volMin=0.01;
     }

   double NormalizePrice(const double price) const { return NormalizeDouble(price,m_digits); }

   double NormalizeVolume(double vol) const
     {
      vol = MathRound(vol/m_volStep)*m_volStep;
      vol = MathMax(m_volMin,MathMin(m_volMax,vol));
      int stepDigits = (int)MathRound(-MathLog10(m_volStep));
      if(stepDigits<0) stepDigits=2;
      return NormalizeDouble(vol,stepDigits);
     }

   double MinLot() const { return m_volMin; }
   double MaxLot() const { return m_volMax; }
   double VolStep() const { return m_volStep; }
   int    StopLevelPoints() const { return m_stopLevelPoints; }
   int    FreezeLevelPoints() const { return m_freezeLevelPoints; }

   //--- minimum broker-enforced stop distance in price units (with a small safety margin)
   double MinStopDistancePrice() const
     {
      return (m_stopLevelPoints+2)*m_point;
     }

   bool ValidateStopDistance(const double entryPrice,const double stopPrice) const
     {
      double dist=MathAbs(entryPrice-stopPrice);
      return dist >= MinStopDistancePrice();
     }

   //--- risk amount in account currency from balance/equity and percent
   double RiskAmount(const ENUM_RISK_MODE mode,const double riskPercent,const double fixedLot,double &outFixedLot) const
     {
      outFixedLot=fixedLot;
      if(mode==RISK_MODE_PERCENT_BALANCE) return AccountInfoDouble(ACCOUNT_BALANCE)*riskPercent/100.0;
      if(mode==RISK_MODE_PERCENT_EQUITY)  return AccountInfoDouble(ACCOUNT_EQUITY) *riskPercent/100.0;
      return 0.0; // fixed lot mode does not use a risk amount
     }

   //--- core lot-sizing function: derives lot purely from tick value / tick size,
   //--- so it is correct regardless of contract size or broker pip definition.
   double CalcLotFromRisk(const ENUM_RISK_MODE mode,const double riskPercent,const double fixedLot,
                           const double stopDistancePrice,const double userMinLot,const double userMaxLot) const
     {
      if(mode==RISK_MODE_FIXED_LOT)
         return NormalizeVolume(fixedLot);

      if(stopDistancePrice<=0 || m_tickSize<=0 || m_tickValue<=0)
         return NormalizeVolume(fixedLot>0?fixedLot:m_volMin);

      double riskAmount = (mode==RISK_MODE_PERCENT_EQUITY)
                            ? AccountInfoDouble(ACCOUNT_EQUITY)*riskPercent/100.0
                            : AccountInfoDouble(ACCOUNT_BALANCE)*riskPercent/100.0;

      double lossPerLot = (stopDistancePrice/m_tickSize)*m_tickValue;
      if(lossPerLot<=0) return NormalizeVolume(fixedLot>0?fixedLot:m_volMin);

      double lot = riskAmount/lossPerLot;
      double lo = (userMinLot>0)?MathMax(userMinLot,m_volMin):m_volMin;
      double hi = (userMaxLot>0)?MathMin(userMaxLot,m_volMax):m_volMax;
      lot = MathMax(lo,MathMin(hi,lot));
      return NormalizeVolume(lot);
     }

   //--- Stop-loss builders -------------------------------------------------
   double StructureStopBuy(const double structureLow,const double atrValue,const double bufferATR) const
     {
      return structureLow - atrValue*bufferATR;
     }
   double StructureStopSell(const double structureHigh,const double atrValue,const double bufferATR) const
     {
      return structureHigh + atrValue*bufferATR;
     }
   double ATRStopBuy(const double entryPrice,const double atrValue,const double mult) const
     {
      return entryPrice - atrValue*mult;
     }
   double ATRStopSell(const double entryPrice,const double atrValue,const double mult) const
     {
      return entryPrice + atrValue*mult;
     }

   double ClampStopDistance(const double entryPrice,double stopDistance,const double atrValue,
                             const double minATRmult,const double maxATRmult,
                             const double minPoints,const double maxPoints) const
     {
      double minDist = MathMax(minATRmult*atrValue, (minPoints>0?minPoints*m_point:0));
      double maxDist = maxPoints>0 ? MathMin(maxATRmult*atrValue,maxPoints*m_point) : maxATRmult*atrValue;
      if(maxDist>0 && maxDist>minDist) stopDistance=MathMin(stopDistance,maxDist);
      stopDistance=MathMax(stopDistance,minDist);
      stopDistance=MathMax(stopDistance,MinStopDistancePrice());
      return stopDistance;
     }

   //--- Take-profit helpers -------------------------------------------------
   double FixedRRTarget(const double entryPrice,const double stopPrice,const double rr,const bool isBuy) const
     {
      double riskDist=MathAbs(entryPrice-stopPrice);
      return isBuy ? entryPrice+riskDist*rr : entryPrice-riskDist*rr;
     }

   double CalcRR(const double entryPrice,const double stopPrice,const double targetPrice) const
     {
      double risk=MathAbs(entryPrice-stopPrice);
      if(risk<=0) return 0;
      return MathAbs(targetPrice-entryPrice)/risk;
     }
  };

#endif // SMC_RISKMANAGER_MQH
