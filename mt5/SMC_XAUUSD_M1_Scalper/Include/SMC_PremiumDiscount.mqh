//+------------------------------------------------------------------+
//|                                    SMC_PremiumDiscount.mqh       |
//|  Active dealing range and premium/discount/equilibrium zone      |
//|  calculation from the most recent significant swing high/low.    |
//+------------------------------------------------------------------+
#ifndef SMC_PREMIUMDISCOUNT_MQH
#define SMC_PREMIUMDISCOUNT_MQH

#include "SMC_Definitions.mqh"
#include "SMC_SwingDetector.mqh"

class CPremiumDiscountAnalyzer
  {
private:
   int    m_lookbackBars;
public:
   void Init(const int lookbackBars) { m_lookbackBars=lookbackBars; }

   bool ComputeRange(CSwingDetector *swings,DealingRange &range) const
     {
      SwingPoint hi,lo;
      bool okHi = swings.HighestHigh(m_lookbackBars,hi);
      bool okLo = swings.LowestLow(m_lookbackBars,lo);
      if(!okHi || !okLo || hi.price<=lo.price) { range.valid=false; return false; }
      range.rangeHigh=hi.price; range.rangeLow=lo.price;
      range.equilibrium=(hi.price+lo.price)/2.0;
      range.valid=true;
      return true;
     }

   //--- position of price within the range, 0 = range low, 100 = range high
   double RangePositionPercent(const DealingRange &range,const double price) const
     {
      double span=range.rangeHigh-range.rangeLow;
      if(span<=0) return 50.0;
      return (price-range.rangeLow)/span*100.0;
     }

   bool IsDiscount(const DealingRange &range,const double price,const double maxPercent) const
     {
      return RangePositionPercent(range,price) <= maxPercent;
     }

   bool IsPremium(const DealingRange &range,const double price,const double minPercent) const
     {
      return RangePositionPercent(range,price) >= minPercent;
     }
  };

#endif // SMC_PREMIUMDISCOUNT_MQH
