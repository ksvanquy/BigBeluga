//+------------------------------------------------------------------+
//|                                            CRT_Sessions_Only.mq5 |
//|                    Module phiên giao dịch độc lập (chỉ vẽ, không lọc) |
//+------------------------------------------------------------------+
#property copyright "CRT Pure Price Blueprint v2"
#property version   "2.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

#define SESS_PREFIX "CRT_SESS_"

enum ENUM_TZ_MODE
  {
   TZ_SERVER_HOURS = 0, // Giờ phiên tính theo giờ server
   TZ_AUTO_GMT     = 1, // Giờ phiên tính theo GMT, tự detect offset server
   TZ_MANUAL_GMT   = 2  // Giờ phiên tính theo GMT, nhập tay GMT+ của server
  };

//--- Inputs: Session module
input group "=== Module phiên giao dịch (chỉ vẽ, không lọc) ==="
input bool         InpShowSessions   = true;             // Bật module phiên
input ENUM_TZ_MODE InpTZMode         = TZ_SERVER_HOURS;  // Cách xác định giờ phiên
input int          InpManualGMT      = 2;                // GMT+ của server (khi chọn nhập tay)
input int          InpSessDays       = 5;                // Số ngày vẽ ngược
input bool         InpShowSessLabels = true;             // Hiện tên phiên
input int          InpFontSize       = 8;                // Cỡ chữ nhãn
input string       InpFontName       = "Consolas";       // Font chữ nhãn

input bool         InpAsiaOn         = true;             // Vẽ phiên Asia
input int          InpAsiaStart      = 2;                // Asia bắt đầu (giờ)
input int          InpAsiaEnd        = 10;               // Asia kết thúc (giờ)
input color        InpAsiaColor      = C'35,45,80';      // Màu Asia

input bool         InpLondonOn       = true;             // Vẽ phiên London
input int          InpLondonStart    = 10;               // London bắt đầu (giờ)
input int          InpLondonEnd      = 19;               // London kết thúc (giờ)
input color        InpLondonColor    = C'30,70,50';      // Màu London

input bool         InpNYOn           = true;             // Vẽ phiên New York
input int          InpNYStart        = 15;               // New York bắt đầu (giờ)
input int          InpNYEnd          = 24;               // New York kết thúc (giờ)
input color        InpNYColor        = C'80,50,40';      // Màu New York

input bool         InpKZLondonOn     = false;            // Vẽ killzone London
input int          InpKZLondonStart  = 9;                // Killzone London bắt đầu (giờ)
input int          InpKZLondonEnd    = 12;               // Killzone London kết thúc (giờ)
input bool         InpKZNYOn         = false;            // Vẽ killzone New York
input int          InpKZNYStart      = 14;               // Killzone New York bắt đầu (giờ)
input int          InpKZNYEnd        = 17;               // Killzone New York kết thúc (giờ)
input color        InpKZColor        = C'90,90,30';      // Màu killzone

//--- Global state
datetime g_last_sess_bar = 0;
bool     g_sess_has_obj  = false;

//+------------------------------------------------------------------+
int TZOffsetSec()
  {
   if(InpTZMode == TZ_SERVER_HOURS)
      return(0);
   if(InpTZMode == TZ_MANUAL_GMT)
      return(InpManualGMT * 3600);
   long diff = (long)(TimeTradeServer() - TimeGMT());
   return((int)(MathRound(diff / 1800.0) * 1800.0));
  }

void DrawSession(const string key, const string title, const int sh, const int eh_in,
                 const color clr, const datetime day_ref, const int off)
  {
   int eh = eh_in;
   if(eh <= sh)
      eh += 24;

   datetime t1      = day_ref + (datetime)(sh * 3600 + off);
   datetime t2      = day_ref + (datetime)(eh * 3600 + off);
   datetime now_srv = TimeCurrent();
   if(t1 > now_srv)
      return;

   bool     running = (t2 > now_srv);
   datetime t2_draw = running ? (iTime(_Symbol, _Period, 0) + (datetime)PeriodSeconds(_Period)) : t2;
   datetime t_stop  = running ? now_srv : (t2 - 1);

   double hi[], lo[];
   ArraySetAsSeries(hi, false);
   ArraySetAsSeries(lo, false);
   int nh = CopyHigh(_Symbol, _Period, t1, t_stop, hi);
   int nl = CopyLow(_Symbol, _Period, t1, t_stop, lo);
   if(nh <= 0 || nl <= 0)
      return;

   double hmax = hi[ArrayMaximum(hi)];
   double lmin = lo[ArrayMinimum(lo)];

   string name = SESS_PREFIX + key + "_" + IntegerToString((long)t1);
   if(ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, hmax, t2_draw, lmin))
     {
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_FILL, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }

   if(InpShowSessLabels)
     {
      string lname = name + "_T";
      if(ObjectCreate(0, lname, OBJ_TEXT, 0, t1, hmax))
        {
         ObjectSetString(0, lname, OBJPROP_TEXT, title);
         ObjectSetString(0, lname, OBJPROP_FONT, InpFontName);
         ObjectSetInteger(0, lname, OBJPROP_FONTSIZE, InpFontSize);
         ObjectSetInteger(0, lname, OBJPROP_COLOR, clrGray);
         ObjectSetInteger(0, lname, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
         ObjectSetInteger(0, lname, OBJPROP_BACK, true);
         ObjectSetInteger(0, lname, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, lname, OBJPROP_HIDDEN, true);
        }
     }
  }

void UpdateSessions()
  {
   bool allowed = InpShowSessions && (PeriodSeconds(_Period) <= PeriodSeconds(PERIOD_H4));
   if(!allowed)
     {
      if(g_sess_has_obj)
        {
         ObjectsDeleteAll(0, SESS_PREFIX);
         g_sess_has_obj = false;
        }
      return;
     }

   datetime cur_t = iTime(_Symbol, _Period, 0);
   if(cur_t <= 0 || cur_t == g_last_sess_bar)
      return;
   g_last_sess_bar = cur_t;

   ObjectsDeleteAll(0, SESS_PREFIX);

   int      off     = TZOffsetSec();
   datetime now_ref = TimeCurrent() - (datetime)off;
   datetime mid_ref = now_ref - (now_ref % 86400);
   int      days    = MathMax(1, InpSessDays);

   for(int d = 0; d < days; d++)
     {
      datetime day_ref = mid_ref - (datetime)(d * 86400);
      if(InpAsiaOn)
         DrawSession("ASIA", "Asia", InpAsiaStart, InpAsiaEnd, InpAsiaColor, day_ref, off);
      if(InpLondonOn)
         DrawSession("LON", "London", InpLondonStart, InpLondonEnd, InpLondonColor, day_ref, off);
      if(InpNYOn)
         DrawSession("NY", "New York", InpNYStart, InpNYEnd, InpNYColor, day_ref, off);
      if(InpKZLondonOn)
         DrawSession("KZL", "KZ London", InpKZLondonStart, InpKZLondonEnd, InpKZColor, day_ref, off);
      if(InpKZNYOn)
         DrawSession("KZN", "KZ NY", InpKZNYStart, InpKZNYEnd, InpKZColor, day_ref, off);
     }

   g_sess_has_obj = true;
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   g_last_sess_bar = 0;
   g_sess_has_obj  = false;
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0, SESS_PREFIX);
   ChartRedraw(0);
  }

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const int begin,
                const double &price[])
  {
   UpdateSessions();
   return(rates_total);
  }
//+------------------------------------------------------------------+