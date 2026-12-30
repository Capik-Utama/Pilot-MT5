//+------------------------------------------------------------------+
//|                                                 Follow Trend.mq5 |
//|                                    Copyright 2026, Capik Trading |
//+------------------------------------------------------------------+
#property strict
#property copyright "Copyright 2026, Capik Trading"
#property version    "5.81"

// --- ENUMERATIONS ---
enum ENUM_DISPLAY_CURRENCY { CURR_IDR, CURR_USD, CURR_USC };
enum ENUM_IND_CHOICE { IND_HEIKIN, IND_CANDLESTICK };
enum ENUM_SL_TP_MODE { SLTP_GLOBAL, SLTP_INDIVIDU };

//--- Input Parameters
input group         "== EA Execution Settings =="
input int           InpIntervalSeconds    = 5;                   // Interval Entry Waktu (Detik)
input double        InpLotAwal            = 0.01;                // Lot Entry Awal
input double        InpLotStep            = 0.00;                // Penambahan Lot Setiap Entry (0 = Lot Tetap)
input int           InpMaxLayers          = 0;                   // Maksimal Layer (0 = Tanpa Batas / Unlimited)

input group         "== Pengaturan Indikator =="
input ENUM_IND_CHOICE InpIndicatorType      = IND_HEIKIN;        // Pilihan Indikator (Heikin Ashi / Candlestick)
input ENUM_TIMEFRAMES InpIndicatorTimeframe = PERIOD_CURRENT;    // Timeframe Indikator

input group         "== Pengaturan Magic Number =="
input long          InpMagicBuy           = 1001000;             // Magic Number untuk Posisi Buy
input long          InpMagicSell          = 1001000;             // Magic Number untuk Posisi Sell

input group         "== Pengaturan Mata Uang Panel =="
input ENUM_DISPLAY_CURRENCY InpDisplayCurrency = CURR_IDR;       // Default Display Panel: IDR
input double        InpUSDIDRRate         = 180;                 // Kurs USD ke IDR

input group         "== Pengaturan SL, TP & Trailing =="
input ENUM_SL_TP_MODE InpSlTpMode         = SLTP_GLOBAL;         // Pilih Mode SL & TP (Global / Individu)
input double        InpStopLoss           = 1000;                // Stop Loss (Global Basket / Per Layer dalam Satuan Akun, 0 = OFF)
input double        InpTakeProfit         = 1.25;                // Take Profit / Trailing Start (Satuan Akun, 0 = OFF)
input double        InpTrailingLock       = 0.25;                // Trailing Lock (Satuan Akun, 0 = OFF / Jika 0 = TP biasa)

input group         "=== Trading Hours (Broker Server Time) ==="
input bool          JamTrading            = false;               // JamTrading (Aktifkan Filter Jam)
input string        JamMulai              = "00:00";             // JamMulai (Format HH:MM)
input string        JamSelesai            = "23:00";             // JamSelesai (Format HH:MM)

//--- Global Variables Strategy
datetime last_entry_time      = 0;
datetime last_d1_time         = 0;
double   totalClosedProfit    = 0;
double   currentFloatingUSD   = 0; 
double   maxFloatingUSD       = 0; 
double   MaxFloatBuy          = 0;
double   MaxFloatSell         = 0;
datetime reset_time           = 0;
int      totalEntryCount      = 0;
int      current_signal_phase = -1;
datetime cycle_start_time     = 0;

//--- Panel Control State & UI Bridge
string   UIPrefix            = "FM_";
int      CurrentCurrencyMode = 2; // Default IDR
double   InpUsdToIdr         = 17000.0;
bool     isAutoTradingActive = true;

//+------------------------------------------------------------------+
//| HELPER PERSISTENT DATA TERMINAL GLOBAL VARIABLES                 |
//+------------------------------------------------------------------+
string GetGVKey(string keyName) {
   return UIPrefix + _Symbol + "_" + keyName;
}

void SaveGV(string keyName, double value) {
   GlobalVariableSet(GetGVKey(keyName), value);
}

double LoadGV(string keyName, double defaultValue=0.0) {
   string fullKey = GetGVKey(keyName);
   if(GlobalVariableCheck(fullKey)) return GlobalVariableGet(fullKey);
   return defaultValue;
}

void DelGV(string keyName) {
   if(GlobalVariableCheck(GetGVKey(keyName))) {
      GlobalVariableDel(GetGVKey(keyName));
   }
}

//+------------------------------------------------------------------+
//| FUNGSI FILTER JAM TRADING (BROKER SERVER TIME)                   |
//+------------------------------------------------------------------+
bool IsTradingTime() {
   if(!JamTrading) return true; // Jika JamTrading = false, trading bebas 24 jam

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int currentMinutes = dt.hour * 60 + dt.min;

   string startParts[];
   string endParts[];
   if(StringSplit(JamMulai, ':', startParts) != 2 || StringSplit(JamSelesai, ':', endParts) != 2) {
      return true; // Jika format salah, jangan blokir EA
   }

   int startMinutes = (int)StringToInteger(startParts[0]) * 60 + (int)StringToInteger(startParts[1]);
   int endMinutes   = (int)StringToInteger(endParts[0]) * 60 + (int)StringToInteger(endParts[1]);

   if(startMinutes <= endMinutes) {
      // Rentang waktu normal dalam hari yang sama (contoh: 01:00 - 23:00)
      return (currentMinutes >= startMinutes && currentMinutes <= endMinutes);
   } else {
      // Rentang waktu lintas hari (contoh: 22:00 - 04:00)
      return (currentMinutes >= startMinutes || currentMinutes <= endMinutes);
   }
}

//+------------------------------------------------------------------+
//| NORMALISASI VOLUME LOT SESUAI BATASAN BROKER                     |
//+------------------------------------------------------------------+
double NormalizeLot(double lot) {
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   
   if(stepLot > 0) {
      lot = MathRound(lot / stepLot) * stepLot;
   }
   
   if(lot < minLot) lot = minLot;
   if(lot > maxLot) lot = maxLot;
   
   return NormalizeDouble(lot, 2);
}

//+------------------------------------------------------------------+
//| HITUNG JUMLAH POSISI (BERDASARKAN MAGIC NUMBER)                  |
//+------------------------------------------------------------------+
int CountPositions() {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      if(PositionSelectByTicket(PositionGetTicket(i))) {
         long magic = PositionGetInteger(POSITION_MAGIC);
         if((magic == InpMagicBuy || magic == InpMagicSell) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
            count++;
         }
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| NORMALISASI CURRENCY KE USD                                      |
//+------------------------------------------------------------------+
double GetAccToUSDMultiplier() {
   string accCurr = AccountInfoString(ACCOUNT_CURRENCY);
   StringToUpper(accCurr);
   
   if(StringFind(accCurr, "USC") >= 0 || StringFind(accCurr, "CENT") >= 0) {
      return 0.01; 
   }
   if(StringFind(accCurr, "IDR") >= 0) {
      return 1.0 / (InpUSDIDRRate > 0 ? InpUSDIDRRate : 17000.0);
   }
   
   return 1.0; 
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit() {
   EventSetTimer(1); 
   ObjectsDeleteAll(0, UIPrefix);

   if(InpDisplayCurrency == CURR_USD) CurrentCurrencyMode = 0;
   else if(InpDisplayCurrency == CURR_USC) CurrentCurrencyMode = 1;
   else CurrentCurrencyMode = 2; 
   
   InpUsdToIdr = InpUSDIDRRate;
   last_d1_time = iTime(_Symbol, PERIOD_D1, 0);

   if(GlobalVariableCheck(GetGVKey("ResetTime"))) {
      reset_time = (datetime)LoadGV("ResetTime");
   } else {
      reset_time = TimeCurrent();
      SaveGV("ResetTime", (double)reset_time);
   }

   MaxFloatBuy          = LoadGV("MaxFloatBuy", 0.0);
   MaxFloatSell         = LoadGV("MaxFloatSell", 0.0);
   maxFloatingUSD       = LoadGV("MaxFloatingUSD", 0.0);
   
   totalEntryCount      = (int)LoadGV("TotalEntryCount", 0.0);
   current_signal_phase = (int)LoadGV("CurrentSignalPhase", -1.0);
   cycle_start_time     = (datetime)LoadGV("CycleStartTime", 0.0);
   
   CreateDashboard();
   UpdateHistoryStats();
   RefreshDashboardUI();
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason) {
   EventKillTimer();
   ObjectsDeleteAll(0, UIPrefix);

   if(reason == REASON_REMOVE) {
      DelGV("ResetTime");
      DelGV("MaxFloatBuy");
      DelGV("MaxFloatSell");
      DelGV("MaxFloatingUSD");
      DelGV("TotalEntryCount");
      DelGV("CurrentSignalPhase");
      DelGV("CycleStartTime");
      DelGV("BasketPeak");
   }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick() {
   datetime currentD1 = iTime(_Symbol, PERIOD_D1, 0);
   if(currentD1 != last_d1_time) {
      ResetStats();
      last_d1_time = currentD1;
   }

   UpdateHistoryStats();
   ManagePositions(); // Manajemen SL/TP/Trailing tetap jalan 24 jam untuk posisi aktif

   int activePos = CountPositions();
   if(activePos == 0 && totalEntryCount > 0) {
      totalEntryCount = 0; SaveGV("TotalEntryCount", 0.0);
      current_signal_phase = -1; SaveGV("CurrentSignalPhase", -1.0);
      cycle_start_time = 0; SaveGV("CycleStartTime", 0.0);
      DelGV("BasketPeak");
   }

   // Logika Finish Current Cycle:
   // Tetap entry jika masih dalam jam trading ATAU masih ada posisi terbuka (activePos > 0)
   // Berhenti total hanya ketika activePos == 0 dan jam trading sudah habis
   if(isAutoTradingActive && (IsTradingTime() || activePos > 0)) {
      int raw_sig = GetCurrentSignal(); 
      bool canEntry = false;

      if(raw_sig != -1) {
         if(raw_sig != current_signal_phase) {
            current_signal_phase = raw_sig;
            SaveGV("CurrentSignalPhase", (double)current_signal_phase);
            
            cycle_start_time = TimeCurrent();
            SaveGV("CycleStartTime", (double)cycle_start_time);
         } 
         
         if(TimeCurrent() >= last_entry_time + (datetime)InpIntervalSeconds) {
            canEntry = true;
         }
      }

      if(canEntry) {
         bool isLayerAllowed = (InpMaxLayers <= 0 || totalEntryCount < InpMaxLayers);
         
         if(isLayerAllowed) {
            long magicToUse = (current_signal_phase == ORDER_TYPE_BUY) ? InpMagicBuy : InpMagicSell;
            double lotToEntry = NormalizeLot(InpLotAwal + (totalEntryCount * InpLotStep));
            
            if(OpenOrder((ENUM_ORDER_TYPE)current_signal_phase, lotToEntry, magicToUse)) {
               last_entry_time = TimeCurrent();
               totalEntryCount++; 
               SaveGV("TotalEntryCount", (double)totalEntryCount);
            }
         }
      }
   }

   RefreshDashboardUI();
}

//+------------------------------------------------------------------+
//| Timer function                                                   |
//+------------------------------------------------------------------+
void OnTimer() {
   UpdateHistoryStats();
   RefreshDashboardUI();
}

//+------------------------------------------------------------------+
//| FORMAT ANGKA DENGAN PEMISAH RIBUAN TITIK (CONTOH: 180.000)       |
//+------------------------------------------------------------------+
string FormatNumberWithDots(double value, int digits) {
   string sign = (value < 0) ? "-" : "";
   string raw  = DoubleToString(MathAbs(value), digits);

   string intPart = raw;
   string decPart = "";

   int dotPos = StringFind(raw, ".");
   if(dotPos >= 0) {
      intPart = StringSubstr(raw, 0, dotPos);
      decPart = StringSubstr(raw, dotPos); // Termasuk bagian desimal (misal ".25")
   }

   string formattedInt = "";
   int len = StringLen(intPart);
   for(int i = 0; i < len; i++) {
      formattedInt += StringSubstr(intPart, i, 1);
      int remaining = len - 1 - i;
      if(remaining > 0 && (remaining % 3) == 0) {
         formattedInt += ".";
      }
   }

   return sign + formattedInt + decPart;
}

//+------------------------------------------------------------------+
//| DUALGRID UI ENGINE MODULE                                        |
//+------------------------------------------------------------------+
string FormatCurrency(double amountUSD) {
   if(CurrentCurrencyMode == 1) { 
      return FormatNumberWithDots(amountUSD * 100.0, 2) + " USC";
   } else if(CurrentCurrencyMode == 0) { 
      return FormatNumberWithDots(amountUSD, 2) + " USD";
   } else { 
      return FormatNumberWithDots(amountUSD * InpUsdToIdr, 0) + " IDR";
   }
}

void CreateUIButton(string name, string text, int x, int y, int xSize, int ySize, color bgColor, color txtColor=clrWhite, int fontSize=9) {
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) {
      ObjectCreate(0, fullName, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, fullName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, fullName, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, fullName, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, fullName, OBJPROP_XSIZE, xSize);
      ObjectSetInteger(0, fullName, OBJPROP_YSIZE, ySize);
      ObjectSetString(0, fullName, OBJPROP_TEXT, text);
      ObjectSetInteger(0, fullName, OBJPROP_BGCOLOR, bgColor);
      ObjectSetInteger(0, fullName, OBJPROP_COLOR, txtColor);
      ObjectSetInteger(0, fullName, OBJPROP_FONTSIZE, fontSize);
      ObjectSetString(0, fullName, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, fullName, OBJPROP_BACK, false);
      ObjectSetInteger(0, fullName, OBJPROP_SELECTABLE, false);
   }
}

void CreateUILabel(string name, string text, int x, int y, color txtColor, int fontSize=10, bool bold=false) {
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) {
      ObjectCreate(0, fullName, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, fullName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, fullName, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, fullName, OBJPROP_YDISTANCE, y);
      ObjectSetString(0, fullName, OBJPROP_TEXT, text);
      ObjectSetInteger(0, fullName, OBJPROP_COLOR, txtColor);
      ObjectSetInteger(0, fullName, OBJPROP_FONTSIZE, fontSize);
      ObjectSetString(0, fullName, OBJPROP_FONT, bold ? "Arial Bold" : "Arial");
      ObjectSetInteger(0, fullName, OBJPROP_BACK, false);
      ObjectSetInteger(0, fullName, OBJPROP_SELECTABLE, false);
   }
}

void UpdateCurrencyButtonsUI() {
   ObjectSetInteger(0, UIPrefix + "BtnUsd", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 0 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnUsd", OBJPROP_COLOR, (CurrentCurrencyMode == 0 ? clrBlack : clrWhite));

   ObjectSetInteger(0, UIPrefix + "BtnCent", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 1 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnCent", OBJPROP_COLOR, (CurrentCurrencyMode == 1 ? clrBlack : clrWhite));

   ObjectSetInteger(0, UIPrefix + "BtnIdr", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 2 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnIdr", OBJPROP_COLOR, (CurrentCurrencyMode == 2 ? clrBlack : clrWhite));
}

void CreateDashboard() {
   string bgName = UIPrefix + "BgPanel";
   
   if(ObjectFind(0, bgName) < 0) {
      ObjectCreate(0, bgName, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, bgName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, 250); 
      ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, 15);  
      ObjectSetInteger(0, bgName, OBJPROP_XSIZE, 310);     
      ObjectSetInteger(0, bgName, OBJPROP_YSIZE, 330);     
      ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, clrBlack); 
      ObjectSetInteger(0, bgName, OBJPROP_COLOR, clrDarkGray); 
      ObjectSetInteger(0, bgName, OBJPROP_STATE, false);
      ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, bgName, OBJPROP_TEXT, ""); 
      ObjectSetInteger(0, bgName, OBJPROP_BACK, false); 
   }

   CreateUILabel("Header", "***FollowTrend***", 240, 16, clrLime, 20, true);

   CreateUIButton("BtnManual", "MANUAL", 240, 50, 105, 22, (!isAutoTradingActive ? clrLime : clrGray), clrWhite, 12);
   CreateUIButton("BtnAuto", "AUTO", 115, 50, 105, 22, (isAutoTradingActive ? clrLime : clrGray), clrWhite, 12);

   CreateUIButton("BtnSell", "SELL", 240, 76, 105, 25, clrRed, clrWhite, 12);
   CreateUIButton("BtnBuy", "BUY", 115, 76, 105, 25, clrBlue, clrWhite, 12);

   CreateUIButton("BtnCloseSell", "Close Sell", 240, 104, 105, 22, C'150,0,0', clrWhite, 12);
   CreateUIButton("BtnCloseBuy", "Close Buy", 115, 104, 105, 22, C'0,0,150', clrWhite, 12);

   CreateUIButton("BtnCloseAll", "CLOSE ALL", 240, 130, 230, 26, C'0,120,0', clrWhite, 12);

   CreateUIButton("BtnUsd", "USD", 240, 160, 68, 22, clrGray, clrWhite, 12);
   CreateUIButton("BtnIdr", "IDR", 160, 160, 68, 22, clrLime, clrBlack, 12);
   CreateUIButton("BtnCent", "CENT", 80, 160, 68, 22, clrGray, clrWhite, 12);

   CreateUILabel("SLTPSet", "SL/TP Set: ...", 235, 188, clrOrange, 10, true);
   CreateUILabel("MaxFloatBuy", "Max Float Buy: 0", 235, 208, clrRed, 11, true);
   CreateUILabel("MaxFloatSell", "Max Float Sell: 0", 235, 226, clrRed, 11, true);
   CreateUILabel("Running", "Running: 0", 235, 246, clrYellow, 12, true);
   CreateUILabel("Profit", "Profit: 0", 235, 266, clrLime, 13, true);
   CreateUILabel("Status", "Status: ACTIVE", 235, 290, clrWhite, 10, true);

   CreateUIButton("BtnReset", "RESET ALL", 230, 306, 220, 24, clrBlue, clrWhite, 14);

   UpdateCurrencyButtonsUI();
}

void RefreshDashboardUI() {
   if(ObjectFind(0, UIPrefix + "BgPanel") < 0) {
      CreateDashboard();
   }

   UpdateCurrencyButtonsUI();

   string sltpText = "";
   bool isTrailActive = (InpTrailingLock > 0);
   
   if(InpSlTpMode == SLTP_GLOBAL) {
      sltpText = "G.SL: " + ((InpStopLoss > 0) ? FormatCurrency(InpStopLoss) : "OFF") + 
                 " | G." + (isTrailActive ? "Trail: " : "TP: ") + ((InpTakeProfit > 0) ? FormatCurrency(InpTakeProfit) : "OFF");
   } else {
      sltpText = "Indiv SL: " + ((InpStopLoss > 0) ? FormatCurrency(InpStopLoss) : "OFF") + 
                 " | " + (isTrailActive ? "Trail: " : "TP: ") + ((InpTakeProfit > 0) ? FormatCurrency(InpTakeProfit) : "OFF");
   }

   ObjectSetString(0, UIPrefix + "SLTPSet", OBJPROP_TEXT, sltpText);

   ObjectSetString(0, UIPrefix + "MaxFloatBuy", OBJPROP_TEXT, "Max Float Buy: " + FormatCurrency(MaxFloatBuy));
   ObjectSetString(0, UIPrefix + "MaxFloatSell", OBJPROP_TEXT, "Max Float Sell: " + FormatCurrency(MaxFloatSell));

   ObjectSetString(0, UIPrefix + "Running", OBJPROP_TEXT, "Running: " + FormatCurrency(currentFloatingUSD));
   ObjectSetInteger(0, UIPrefix + "Running", OBJPROP_COLOR, (currentFloatingUSD >= 0 ? clrLime : clrYellow));

   string profitText = "Profit: " + FormatCurrency(totalClosedProfit);
   ObjectSetString(0, UIPrefix + "Profit", OBJPROP_TEXT, profitText);
   ObjectSetInteger(0, UIPrefix + "Profit", OBJPROP_COLOR, (totalClosedProfit >= 0 ? clrLime : clrRed));

   int activePos = CountPositions();
   string statusText = "Status: ";
   if(!isAutoTradingActive) {
      statusText += "MANUAL";
      ObjectSetInteger(0, UIPrefix + "Status", OBJPROP_COLOR, clrWhite);
   } else if(!IsTradingTime() && activePos > 0) {
      statusText += "FINISHING CYCLE";
      ObjectSetInteger(0, UIPrefix + "Status", OBJPROP_COLOR, clrYellow);
   } else if(!IsTradingTime() && activePos == 0) {
      statusText += "OUT OF HOURS";
      ObjectSetInteger(0, UIPrefix + "Status", OBJPROP_COLOR, clrOrange);
   } else {
      statusText += "ACTIVE";
      ObjectSetInteger(0, UIPrefix + "Status", OBJPROP_COLOR, clrLime);
   }
   
   ObjectSetString(0, UIPrefix + "Status", OBJPROP_TEXT, statusText);
   
   ObjectSetInteger(0, UIPrefix + "BtnAuto", OBJPROP_BGCOLOR, (isAutoTradingActive ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnManual", OBJPROP_BGCOLOR, (!isAutoTradingActive ? clrLime : clrGray));

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| EVENT HANDLER INTERAKSI TOMBOL PANEL                             |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam) {
   if(id == CHARTEVENT_OBJECT_CLICK) {
      if(sparam == UIPrefix + "BtnReset") {
         ResetStats();
         ObjectSetInteger(0, UIPrefix + "BtnReset", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnCloseAll") {
         BulkCloseAll();
         ObjectSetInteger(0, UIPrefix + "BtnCloseAll", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnCloseBuy") {
         BulkCloseDirection(InpMagicBuy, POSITION_TYPE_BUY);
         ObjectSetInteger(0, UIPrefix + "BtnCloseBuy", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnCloseSell") {
         BulkCloseDirection(InpMagicSell, POSITION_TYPE_SELL);
         ObjectSetInteger(0, UIPrefix + "BtnCloseSell", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnBuy") {
         bool isLayerAllowed = (InpMaxLayers <= 0 || totalEntryCount < InpMaxLayers);
         if(isLayerAllowed) {
            double lotToEntry = NormalizeLot(InpLotAwal + (totalEntryCount * InpLotStep));
            if(OpenOrder(ORDER_TYPE_BUY, lotToEntry, InpMagicBuy)) {
               totalEntryCount++;
               SaveGV("TotalEntryCount", (double)totalEntryCount);
            }
         }
         ObjectSetInteger(0, UIPrefix + "BtnBuy", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnSell") {
         bool isLayerAllowed = (InpMaxLayers <= 0 || totalEntryCount < InpMaxLayers);
         if(isLayerAllowed) {
            double lotToEntry = NormalizeLot(InpLotAwal + (totalEntryCount * InpLotStep));
            if(OpenOrder(ORDER_TYPE_SELL, lotToEntry, InpMagicSell)) {
               totalEntryCount++;
               SaveGV("TotalEntryCount", (double)totalEntryCount);
            }
         }
         ObjectSetInteger(0, UIPrefix + "BtnSell", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnAuto") {
         isAutoTradingActive = true;
         ObjectSetInteger(0, UIPrefix + "BtnAuto", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnManual") {
         isAutoTradingActive = false;
         ObjectSetInteger(0, UIPrefix + "BtnManual", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnUsd") {
         CurrentCurrencyMode = 0;
         ObjectSetInteger(0, UIPrefix + "BtnUsd", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnCent") {
         CurrentCurrencyMode = 1;
         ObjectSetInteger(0, UIPrefix + "BtnCent", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnIdr") {
         CurrentCurrencyMode = 2;
         ObjectSetInteger(0, UIPrefix + "BtnIdr", OBJPROP_STATE, false);
      }
      
      RefreshDashboardUI();
   }
}

//+------------------------------------------------------------------+
//| INDICATOR SIGNAL ENGINE (HEIKIN ASHI / CANDLESTICK)              |
//+------------------------------------------------------------------+
int GetCurrentSignal() {
   int barsToCopy = 50;
   MqlRates rates[];
   ArraySetAsSeries(rates, false);

   if(CopyRates(_Symbol, InpIndicatorTimeframe, 0, barsToCopy, rates) < barsToCopy) return -1;
   int curr = barsToCopy - 1;

   if(InpIndicatorType == IND_HEIKIN) {
      double haOpen[];
      double haClose[];
      ArrayResize(haOpen, barsToCopy);
      ArrayResize(haClose, barsToCopy);

      haClose[0] = (rates[0].open + rates[0].high + rates[0].low + rates[0].close) / 4.0;
      haOpen[0]  = (rates[0].open + rates[0].close) / 2.0;

      for(int i = 1; i < barsToCopy; i++) {
         haClose[i] = (rates[i].open + rates[i].high + rates[i].low + rates[i].close) / 4.0;
         haOpen[i]  = (haOpen[i-1] + haClose[i-1]) / 2.0;
      }

      if(haClose[curr] > haOpen[curr]) return ORDER_TYPE_BUY;  
      if(haClose[curr] < haOpen[curr]) return ORDER_TYPE_SELL; 
   }
   else if(InpIndicatorType == IND_CANDLESTICK) {
      if(rates[curr].close > rates[curr].open) return ORDER_TYPE_BUY;
      if(rates[curr].close < rates[curr].open) return ORDER_TYPE_SELL;
   }
   
   return -1;
}

//+------------------------------------------------------------------+
//| EKSEKUSI POSISI KE BROKER                                        |
//+------------------------------------------------------------------+
bool OpenOrder(ENUM_ORDER_TYPE type, double lot, long magic) {
   MqlTradeRequest req = {}; MqlTradeResult res = {};
   double price = (type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);

   req.action              = TRADE_ACTION_DEAL; 
   req.symbol              = _Symbol; 
   req.volume              = lot;
   req.type                = type; 
   req.magic               = magic; 
   req.price               = price;
   req.sl                  = 0; 
   req.tp                  = 0;
   req.type_filling        = GetFillingType(); 
   req.deviation           = 10;
   
   bool success = OrderSend(req, res);
   return (success && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED));
}

//+------------------------------------------------------------------+
//| PENUTUPAN POSISI SERENTAK (ASYNCHRONOUS)                         |
//+------------------------------------------------------------------+
bool ClosePositionAsync(ulong ticket) {
   if(!PositionSelectByTicket(ticket)) return false;
   
   long magic = PositionGetInteger(POSITION_MAGIC);
   if(magic != InpMagicBuy && magic != InpMagicSell) return false;
   if(PositionGetString(POSITION_SYMBOL) != _Symbol) return false;

   MqlTradeRequest req = {}; MqlTradeResult res = {};
   req.action              = TRADE_ACTION_DEAL; 
   req.position            = ticket; 
   req.symbol              = _Symbol; 
   req.volume              = PositionGetDouble(POSITION_VOLUME);
   req.type                = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   req.price               = (req.type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   req.magic               = magic; 
   req.type_filling        = GetFillingType(); 
   req.deviation           = 10;
   
   return OrderSendAsync(req, res);
}

void BulkCloseAll() {
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket)) {
         long magic = PositionGetInteger(POSITION_MAGIC);
         if((magic == InpMagicBuy || magic == InpMagicSell) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
            ClosePositionAsync(ticket);
            DelGV("Peak_" + IntegerToString(ticket));
         }
      }
   }
   
   totalEntryCount = 0; SaveGV("TotalEntryCount", 0.0);
   current_signal_phase = -1; SaveGV("CurrentSignalPhase", -1.0);
   cycle_start_time = 0; SaveGV("CycleStartTime", 0.0);
   DelGV("BasketPeak");
}

void BulkCloseDirection(long targetMagic, ENUM_POSITION_TYPE targetPosType) {
   int closedCount = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket)) {
         if(PositionGetInteger(POSITION_MAGIC) == targetMagic && 
            PositionGetInteger(POSITION_TYPE) == targetPosType && 
            PositionGetString(POSITION_SYMBOL) == _Symbol) {
            if(ClosePositionAsync(ticket)) {
               closedCount++;
               DelGV("Peak_" + IntegerToString(ticket));
            }
         }
      }
   }
   
   if(closedCount > 0 && CountPositions() <= closedCount) {
      totalEntryCount = 0; SaveGV("TotalEntryCount", 0.0);
      current_signal_phase = -1; SaveGV("CurrentSignalPhase", -1.0);
      cycle_start_time = 0; SaveGV("CycleStartTime", 0.0);
      DelGV("BasketPeak");
   }
}

//+------------------------------------------------------------------+
//| MANAJEMEN POSISI (GLOBAL / INDIVIDU DENGAN STRICT MAGIC NUMBER)  |
//+------------------------------------------------------------------+
void ManagePositions() {
   double currentTotalFloatingNative = 0; 
   double floatBuyNative = 0, floatSellNative = 0;
   int countBuy = 0, countSell = 0;
   double accToUsd = GetAccToUSDMultiplier();

   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket)) {
         long magic = PositionGetInteger(POSITION_MAGIC);
         // Filter ketat berdasarkan Magic Number & Simbol
         if((magic == InpMagicBuy || magic == InpMagicSell) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
            
            double profitNative = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
            currentTotalFloatingNative += profitNative;
            
            ENUM_POSITION_TYPE posType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
            
            if(posType == POSITION_TYPE_BUY) {
               floatBuyNative += profitNative;
               countBuy++;
            } else {
               floatSellNative += profitNative;
               countSell++;
            }

            // --- EVALUASI SL & TP / TRAILING INDIVIDU (SATUAN AKUN ASLI) ---
            if(InpSlTpMode == SLTP_INDIVIDU) {
               string peakKey = "Peak_" + IntegerToString(ticket);

               if(InpStopLoss > 0 && profitNative <= -MathAbs(InpStopLoss)) {
                  PrintFormat("[INDIVIDUAL SL] Ticket: %d | Profit: %.2f | SL: -%.2f", (int)ticket, profitNative, MathAbs(InpStopLoss));
                  ClosePositionAsync(ticket);
                  DelGV(peakKey);
                  continue;
               }
               
               if(InpTakeProfit > 0) {
                  if(InpTrailingLock <= 0) {
                     // TP Biasa tanpa Trailing
                     if(profitNative >= MathAbs(InpTakeProfit)) {
                        PrintFormat("[INDIVIDUAL TP] Ticket: %d | Profit: %.2f | TP: %.2f", (int)ticket, profitNative, MathAbs(InpTakeProfit));
                        ClosePositionAsync(ticket);
                        DelGV(peakKey);
                     }
                  } 
                  else {
                     // Logika Trailing Individu
                     double tpStart = MathAbs(InpTakeProfit);
                     double lockAmt = MathAbs(InpTrailingLock);
                     
                     double peakProfit = LoadGV(peakKey, -999999999.0);
                     
                     if(profitNative >= tpStart) {
                        if(profitNative > peakProfit) {
                           peakProfit = profitNative;
                           SaveGV(peakKey, peakProfit);
                        }
                     }
                     
                     if(peakProfit >= tpStart) {
                        double trailingDistance = (lockAmt < tpStart) ? (tpStart - lockAmt) : 0.0;
                        double stopLevel = peakProfit - trailingDistance;
                        
                        if(stopLevel < lockAmt && lockAmt < tpStart) stopLevel = lockAmt;

                        if(profitNative <= stopLevel) {
                           PrintFormat("[INDIVIDUAL TRAILING HIT] Ticket: %d | Profit: %.2f | Peak: %.2f | StopLevel: %.2f", 
                                       (int)ticket, profitNative, peakProfit, stopLevel);
                           ClosePositionAsync(ticket);
                           DelGV(peakKey);
                        }
                     }
                  }
               }
            }
         }
      }
   }
   
   // Konversi ke USD hanya untuk keperluan tampilan Dashboard
   currentFloatingUSD = currentTotalFloatingNative * accToUsd;
   double floatBuyUSD  = floatBuyNative * accToUsd;
   double floatSellUSD = floatSellNative * accToUsd;

   if(currentFloatingUSD < maxFloatingUSD) { maxFloatingUSD = currentFloatingUSD; SaveGV("MaxFloatingUSD", maxFloatingUSD); }
   if(floatBuyUSD < MaxFloatBuy)   { MaxFloatBuy = floatBuyUSD; SaveGV("MaxFloatBuy", MaxFloatBuy); }
   if(floatSellUSD < MaxFloatSell) { MaxFloatSell = floatSellUSD; SaveGV("MaxFloatSell", MaxFloatSell); }
   
   int totalActivePositions = countBuy + countSell;

   // Bersihkan BasketPeak jika tidak ada posisi aktif
   if(totalActivePositions == 0) {
      DelGV("BasketPeak");
      return;
   }

   // --- EVALUASI GLOBAL BASKET SL & TP / TRAILING (SATUAN AKUN ASLI) ---
   if(InpSlTpMode == SLTP_GLOBAL) {
      if(InpStopLoss > 0 && currentTotalFloatingNative <= -MathAbs(InpStopLoss)) {
         PrintFormat("[BASKET SL] Floating: %.2f | SL Limit: -%.2f", currentTotalFloatingNative, MathAbs(InpStopLoss));
         BulkCloseAll();
         return;
      }
      
      if(InpTakeProfit > 0) {
         if(InpTrailingLock <= 0) {
            // TP Global Biasa
            if(currentTotalFloatingNative >= MathAbs(InpTakeProfit)) {
               PrintFormat("[BASKET TP] Floating: %.2f | TP Limit: %.2f", currentTotalFloatingNative, MathAbs(InpTakeProfit));
               BulkCloseAll();
               return;
            }
         } else {
            // Logika Trailing Global
            string gPeakKey = "BasketPeak";
            double tpStart  = MathAbs(InpTakeProfit);
            double lockAmt  = MathAbs(InpTrailingLock);
            
            double basketPeak = LoadGV(gPeakKey, -999999999.0);
            
            if(currentTotalFloatingNative >= tpStart) {
               if(currentTotalFloatingNative > basketPeak) {
                  basketPeak = currentTotalFloatingNative;
                  SaveGV(gPeakKey, basketPeak);
               }
            }
            
            if(basketPeak >= tpStart) {
               double trailingDistance = (lockAmt < tpStart) ? (tpStart - lockAmt) : 0.0;
               double stopLevel = basketPeak - trailingDistance;
               
               if(stopLevel < lockAmt && lockAmt < tpStart) stopLevel = lockAmt;

               if(currentTotalFloatingNative <= stopLevel) {
                  PrintFormat("[BASKET TRAILING HIT] Floating: %.2f | Peak: %.2f | StopLevel: %.2f", 
                              currentTotalFloatingNative, basketPeak, stopLevel);
                  BulkCloseAll();
                  DelGV(gPeakKey);
                  return;
               }
            }
         }
      }
   }
}

void UpdateHistoryStats() {
   if(HistorySelect(reset_time, TimeCurrent())) {
      totalClosedProfit = 0;
      double accToUsd = GetAccToUSDMultiplier();
      
      for(int i = 0; i < HistoryDealsTotal(); i++) {
         ulong t = HistoryDealGetTicket(i);
         long magic = HistoryDealGetInteger(t, DEAL_MAGIC);
         if(HistoryDealGetString(t, DEAL_SYMBOL) == _Symbol && (magic == InpMagicBuy || magic == InpMagicSell)) {
            if(HistoryDealGetInteger(t, DEAL_ENTRY) == DEAL_ENTRY_OUT || HistoryDealGetInteger(t, DEAL_ENTRY) == DEAL_ENTRY_OUT_BY) {
               double dealTotal = HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_COMMISSION);
               totalClosedProfit += dealTotal * accToUsd;
            }
         }
      }
   }
}

void ResetStats() { 
   reset_time = TimeCurrent(); 
   SaveGV("ResetTime", (double)reset_time);
   
   current_signal_phase = -1; SaveGV("CurrentSignalPhase", -1.0);
   cycle_start_time = 0; SaveGV("CycleStartTime", 0.0);
   DelGV("BasketPeak");
   
   totalClosedProfit    = 0; 
   currentFloatingUSD   = 0;
   maxFloatingUSD       = 0; SaveGV("MaxFloatingUSD", 0.0);
   MaxFloatBuy          = 0; SaveGV("MaxFloatBuy", 0.0);
   MaxFloatSell         = 0; SaveGV("MaxFloatSell", 0.0);
   RefreshDashboardUI();
}

ENUM_ORDER_TYPE_FILLING GetFillingType() {
   long filling = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}
