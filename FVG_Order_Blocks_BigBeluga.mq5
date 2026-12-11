//+------------------------------------------------------------------+
//| FVG Order Blocks [BigBeluga] - MetaTrader 5 port                 |
//| Original Pine Script: BigBeluga                                  |
//| License: CC BY-NC-SA 4.0                                         |
//| https://creativecommons.org/licenses/by-nc-sa/4.0/               |
//| Non-commercial use; adaptations must use the same license.       |
//+------------------------------------------------------------------+
#property copyright "BigBeluga - MQL5 adaptation"
#property link      "https://creativecommons.org/licenses/by-nc-sa/4.0/"
#property version   "1.00"
#property indicator_chart_window
#property indicator_plots 0

input double InpFilterPercent       = 0.5;       // Filter Gaps by %
input bool   InpShowFVG             = true;      // Fair Value Gaps
input int    InpBlocksAmount        = 6;         // Blocks Amount (each direction)
input bool   InpShowBroken          = false;     // Keep broken blocks
input bool   InpShowSignals         = false;     // Order Blocks Signals
input color  InpBullColor           = C'20,190,148';
input color  InpBearColor           = C'194,25,25';
input int    InpATRPeriod           = 200;
input int    InpLookbackBars        = 2000;
input int    InpExtendBars          = 15;

struct Zone
{
   string   name;
   double   top;
   double   bottom;
   datetime born;
   bool     broken;
};

Zone BullZones[];
Zone BearZones[];
int  AtrHandle = INVALID_HANDLE;
string Prefix;
datetime LastBarTime = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpBlocksAmount < 1 || InpATRPeriod < 1 || InpLookbackBars < 3)
      return INIT_PARAMETERS_INCORRECT;

   Prefix = "BB_FVGOB_" + IntegerToString((int)ChartID()) + "_";
   AtrHandle = iATR(_Symbol, _Period, InpATRPeriod);
   if(AtrHandle == INVALID_HANDLE)
   {
      Print("Unable to create ATR handle. Error: ", GetLastError());
      return INIT_FAILED;
   }
   IndicatorSetString(INDICATOR_SHORTNAME, "FVG Order Blocks [BigBeluga]");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(AtrHandle != INVALID_HANDLE)
      IndicatorRelease(AtrHandle);
   DeleteOurObjects();
}

//+------------------------------------------------------------------+
void DeleteOurObjects()
{
   ObjectsDeleteAll(0, Prefix);
}

//+------------------------------------------------------------------+
color WithAlpha(color clr, uchar alpha)
{
   return (color)ColorToARGB(clr, alpha);
}

//+------------------------------------------------------------------+
string PriceText(double value)
{
   return DoubleToString(value * 100.0, 1) + "%";
}

//+------------------------------------------------------------------+
void CreateRectangle(const string name, datetime t1, double p1,
                     datetime t2, double p2, color clr,
                     bool fill, bool back, int width=1)
{
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   if(!ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2))
      return;
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_FILL, fill);
   ObjectSetInteger(0, name, OBJPROP_BACK, back);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
void CreateText(const string name, datetime t, double price,
                const string value, color clr, int size=8)
{
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   if(!ObjectCreate(0, name, OBJ_TEXT, 0, t, price))
      return;
   ObjectSetString(0, name, OBJPROP_TEXT, value);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_RIGHT);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
void AddZone(Zone &zones[], const string name, double top,
             double bottom, datetime born)
{
   int n = ArraySize(zones);
   ArrayResize(zones, n + 1);
   zones[n].name = name;
   zones[n].top = MathMax(top, bottom);
   zones[n].bottom = MathMin(top, bottom);
   zones[n].born = born;
   zones[n].broken = false;
}

//+------------------------------------------------------------------+
void RemoveZone(Zone &zones[], int index, bool deleteObject=true)
{
   if(index < 0 || index >= ArraySize(zones))
      return;
   if(deleteObject)
      ObjectDelete(0, zones[index].name);
   int n = ArraySize(zones);
   for(int j=index; j<n-1; j++)
      zones[j] = zones[j+1];
   ArrayResize(zones, n-1);
}

//+------------------------------------------------------------------+
void LimitZones(Zone &zones[])
{
   while(ArraySize(zones) > InpBlocksAmount)
      RemoveZone(zones, 0, true);
}

//+------------------------------------------------------------------+
void DrawZone(const Zone &z, color clr, datetime rightTime,
              bool broken=false)
{
   color drawColor = broken ? WithAlpha(clrSilver, 45) : WithAlpha(clr, 75);
   CreateRectangle(z.name, z.born, z.top, rightTime, z.bottom,
                   drawColor, true, true, broken ? 0 : 1);
}

//+------------------------------------------------------------------+
void AddFVGVisual(const string name, datetime leftTime, datetime rightTime,
                  double top, double bottom, color clr, double pct)
{
   CreateRectangle(name, leftTime, top, rightTime, bottom,
                   WithAlpha(clr, 35), true, true, 0);
   // A small percentage label approximates Pine's box text.
   CreateText(name + "_txt", rightTime, (top + bottom) / 2.0,
              PriceText(pct), clr, 8);
}

//+------------------------------------------------------------------+
void AddSignal(const string name, datetime t, double price,
               const string glyph, color clr, bool bullish)
{
   if(ObjectFind(0, name) >= 0)
      return;
   if(!ObjectCreate(0, name, OBJ_TEXT, 0, t, price))
      return;
   ObjectSetString(0, name, OBJPROP_TEXT, glyph);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial Unicode MS");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 14);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR,
                    bullish ? ANCHOR_UPPER : ANCHOR_LOWER);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
// Remove zones invalidated by the current completed candle.
void UpdateBullZones(const MqlRates &bar, const MqlRates &prev,
                     bool isBullGap, datetime signalTime)
{
   for(int i=ArraySize(BullZones)-1; i>=0; i--)
   {
      Zone z = BullZones[i];
      if(z.broken)
         continue;
      if(bar.high < z.bottom)
      {
         if(InpShowBroken)
            BullZones[i].broken = true;
         else
            RemoveZone(BullZones, i, true);
      }
      else if(InpShowSignals && !isBullGap &&
              bar.low > z.top && prev.low <= z.top)
      {
         AddSignal(Prefix + "SIG_BUY_" + IntegerToString((long)signalTime),
                   signalTime, prev.low, "︽", InpBullColor, true);
      }
   }
}

//+------------------------------------------------------------------+
void UpdateBearZones(const MqlRates &bar, const MqlRates &prev,
                     bool isBearGap, datetime signalTime)
{
   for(int i=ArraySize(BearZones)-1; i>=0; i--)
   {
      Zone z = BearZones[i];
      if(z.broken)
         continue;
      if(bar.low > z.top)
      {
         if(InpShowBroken)
            BearZones[i].broken = true;
         else
            RemoveZone(BearZones, i, true);
      }
      else if(InpShowSignals && !isBearGap &&
              bar.high < z.bottom && prev.high >= z.bottom)
      {
         AddSignal(Prefix + "SIG_SELL_" + IntegerToString((long)signalTime),
                   signalTime, prev.high, "﹀", InpBearColor, false);
      }
   }
}

//+------------------------------------------------------------------+
// The source script also removes nested/overlapping zones. This
// reproduces its containment test for each direction.
void RemoveNestedZones(Zone &zones[])
{
   for(int i=ArraySize(zones)-1; i>=0; i--)
   {
      bool removeCurrent = false;
      for(int j=0; j<ArraySize(zones); j++)
      {
         if(i == j) continue;
         double otherTop = zones[j].top;
         if(otherTop < zones[i].top && otherTop > zones[i].bottom)
         {
            removeCurrent = true;
            break;
         }
      }
      if(removeCurrent)
         RemoveZone(zones, i, true);
   }
}

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   if(rates_total < InpATRPeriod + 5)
      return 0;

   ArraySetAsSeries(time, true);
   ArraySetAsSeries(open, true);
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low, true);
   ArraySetAsSeries(close, true);

   // Rebuild the indicator objects to keep historical state deterministic.
   DeleteOurObjects();
   ArrayResize(BullZones, 0);
   ArrayResize(BearZones, 0);

   double atr[];
   ArraySetAsSeries(atr, true);
   int copied = CopyBuffer(AtrHandle, 0, 0, rates_total, atr);
   if(copied <= 0)
      return prev_calculated;

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copiedRates = CopyRates(_Symbol, _Period, 0, rates_total, rates);
   if(copiedRates < 4)
      return prev_calculated;

   int oldest = MathMin(copiedRates - 3, InpLookbackBars);
   int seconds = PeriodSeconds(_Period);
   if(seconds <= 0) seconds = 60;
   datetime rightTime = time[0] + (datetime)(seconds * InpExtendBars);

   double maxUp = 0.0;
   double maxDn = 0.0;
   double upPct[], dnPct[];
   ArrayResize(upPct, oldest + 1);
   ArrayResize(dnPct, oldest + 1);
   ArrayInitialize(upPct, 0.0);
   ArrayInitialize(dnPct, 0.0);

   // First pass: calculate the rolling 200-bar normalization maxima.
   for(int i=oldest; i>=1; i--)
   {
      double up = (rates[i].low - rates[i+2].high) / rates[i].low * 100.0;
      double dn = (rates[i+2].low - rates[i].high) / rates[i+2].low * 100.0;
      upPct[i] = up;
      dnPct[i] = dn;
   }

   // Process oldest to newest, matching Pine's bar-by-bar state logic.
   for(int i=oldest; i>=1; i--)
   {
      if(atr[i] <= 0.0 || rates[i].low <= 0.0 || rates[i+2].low <= 0.0)
         continue;

      double maxUp200 = -DBL_MAX;
      double maxDn200 = -DBL_MAX;
      int endIndex = MathMin(oldest, i + 199);
      for(int k=i; k<=endIndex; k++)
      {
         if(upPct[k] > maxUp200) maxUp200 = upPct[k];
         if(dnPct[k] > maxDn200) maxDn200 = dnPct[k];
      }

      double filtUp = upPct[i];
      double filtDn = dnPct[i];
      bool bullGap = (rates[i+2].high < rates[i].low &&
                      rates[i+2].high < rates[i+1].high &&
                      rates[i+2].low < rates[i].low &&
                      filtUp > InpFilterPercent);
      bool bearGap = (rates[i+2].low > rates[i].high &&
                      rates[i+2].low > rates[i+1].low &&
                      rates[i+2].high > rates[i].high &&
                      filtDn > InpFilterPercent);

      // Process invalidation/signals before creating a new zone on this bar.
      UpdateBullZones(rates[i], rates[i+1], bullGap, rates[i].time);
      UpdateBearZones(rates[i], rates[i+1], bearGap, rates[i].time);

      if(bullGap)
      {
         string key = IntegerToString((long)rates[i].time);
         if(InpShowFVG)
         {
            double intensity = (maxUp200 > 0.0 ? MathMax(0.0, MathMin(1.0, filtUp/maxUp200)) : 0.0);
            color fvgColor = WithAlpha(clrSilver, (uchar)(20 + 35*intensity));
            AddFVGVisual(Prefix + "FVG_BUY_" + key,
                         rates[i+1].time, rates[i].time + (datetime)(seconds*5),
                         rates[i].low, rates[i+2].high, fvgColor, filtUp);
         }
         string zoneName = Prefix + "OB_BUY_" + key;
         AddZone(BullZones, zoneName, rates[i+2].high,
                 rates[i+2].high - atr[i], rates[i].time);
         LimitZones(BullZones);
      }

      if(bearGap)
      {
         string key = IntegerToString((long)rates[i].time);
         if(InpShowFVG)
         {
            double intensity = (maxDn200 > 0.0 ? MathMax(0.0, MathMin(1.0, filtDn/maxDn200)) : 0.0);
            color fvgColor = WithAlpha(clrSilver, (uchar)(20 + 35*intensity));
            AddFVGVisual(Prefix + "FVG_SELL_" + key,
                         rates[i+1].time, rates[i].time + (datetime)(seconds*5),
                         rates[i+2].low, rates[i].high, fvgColor, filtDn);
         }
         string zoneName = Prefix + "OB_SELL_" + key;
         AddZone(BearZones, zoneName, rates[i+2].low + atr[i],
                 rates[i+2].low, rates[i].time);
         LimitZones(BearZones);
      }

      RemoveNestedZones(BullZones);
      RemoveNestedZones(BearZones);
   }

   // Draw active zones extending to the right of the current candle.
   for(int b=0; b<ArraySize(BullZones); b++)
      DrawZone(BullZones[b], InpBullColor, rightTime, BullZones[b].broken);
   for(int s=0; s<ArraySize(BearZones); s++)
      DrawZone(BearZones[s], InpBearColor, rightTime, BearZones[s].broken);

   ChartRedraw(0);
   LastBarTime = time[0];
   return rates_total;
}
//+------------------------------------------------------------------+
