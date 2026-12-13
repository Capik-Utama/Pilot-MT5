//+------------------------------------------------------------------+
//|                                                BreakTrend.mq5|
//|                                Copyright 2026, Gemini AI Labs|
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property link      "https://www.mql5.com"
#property version   "2.13"
#property description "BreakTrend EA with Persistent Virtual Grid, Min Balance Lock & Clean Async Close"
#property strict

#include <Trade\Trade.mqh>

#define PILOT_AUTO_SAFETY_FAILURE_THRESHOLD 3

const string PilotApiBaseUrl = "https://personal-database.my.id/api/mt5";

// --- ENUMERATIONS ---
enum ENUM_DISPLAY_CURRENCY { CURR_USD, CURR_USC, CURR_IDR };

// --- STRUCT UNTUK VIRTUAL GRID ---
struct SGridLevel
{
   double price;
   double lot;
   bool   isBuy; // true = BuyStop, false = SellStop
   bool   active;
};

// --- INPUT PARAMETERS ---
input group "== Koneksi MT5 Pilot =="
input bool EnablePilotRemote = true;
input string EAConnectionToken = "";
input group "== Interval Komunikasi MT5 Pilot =="
input int InputPengirimanInfoKePilotMs = 1000;
input int InputPengecekanPerintahPilotMs = 1000;

input group "=== Grid & Order Settings ==="
input int      InpGridDistance    = 500;     // Order Distance (in Points)
input int      InpMaxLevels       = 100;     // Max Grid Levels per side
input double   InpStartLot        = 0.01;   // Starting Lot Size
input double   InpLotMultiplier   = 1.1;    // Lot multiplier
input ulong    InpMagicNumber     = 888123; // Magic Number

input group "=== Global Basket Money Management ==="
input double   InpBasketSL_USD    = 10000.0; // Target SL Global Basket (mata uang akun, 0 = Disabled)
input double   InpTargetProfitUSD = 0;    // Target Profit Harian (mata uang akun, 0 = Disabled)

input group "=== Trailing Stop Basket ==="
input bool     InpUseTrailing     = true;   // Aktifkan Trailing Basket
input double   InpTrailingStartPoint= 1250;    // Trailing Basket mulai (point)
input double   InpTrailingStepPoint = 250;    // Jarak Trailing (point)

input group "=== Pengaturan Mata Uang Panel ==="
input ENUM_DISPLAY_CURRENCY InpDisplayCurrency = CURR_IDR; // Default mata uang panel
input double    InpUSDIDRRate     = 18000.0; // Kurs USD ke IDR

input group "== Pengaturan Jam Trading (SERVER TIME) =="
input bool   JamTrading = false;
input string JamMulai = "01:00";
input string JamSelesai = "23:00";

// --- GLOBAL VARIABLES ---
CTrade         trade;
double         maxDrawdownBase   = 0.0; 
double         highWatermarkPoints = 0.0; // Untuk Trailing Stop Basket berbasis point
uint           globalFillingMode = ORDER_FILLING_FOK; // Mode pengisian otomatis
SGridLevel     gridLevels[];              // Array Virtual Grid internal

// Variabel Panel & State
string UIPrefix = "BT_";
string GridLinePrefix = "BT_Grid_";
int CurrentCurrencyMode = 2; 
double InpUsdToIdr = 18000.0;
bool isAutoTradingActive = true;
bool PilotUserSelectedAuto = true;
int PilotAutoSafetyFailureCount = 0;
bool PilotAutoSafetyBlocked = false;
bool targetDailyReached = false;
bool hasActivePositionInCycle = false;
bool globalTPReached = false; 

// Runtime values below can be updated by the Pilot command queue without
// changing the immutable MT5 Inputs dialog values.
int    BT_GridDistance = 0;
int    BT_MaxLevels = 0;
double BT_StartLot = 0.0;
double BT_LotMultiplier = 0.0;
double BT_BasketSL_USD = 0.0;
double BT_TargetProfitUSD = 0.0;
bool   BT_UseTrailing = false;
double BT_TrailingStartUSD = 0.0;
double BT_TrailingStepUSD = 0.0;
double BT_USDIDRRate = 0.0;
ulong  BT_MagicNumber = 0;
bool   BT_JamTrading = true;
string BT_JamMulai = "01:00";
string BT_JamSelesai = "23:00";
int PilotTelemetryIntervalMs = 500;
int PilotPollingIntervalMs = 1000;
uint LastPilotTelemetryAt = 0;
uint LastPilotPollAt = 0;
int LastPilotLatencyMs = 0;
bool PilotModeSynced = false;

int lastTradeDay = -1;
datetime resetHistoryTime = 0;

// Forward Declarations
void CreateDashboard();
void RefreshDashboardUI();
void CloseAllAndReset(bool isGlobalTP);
void DeleteAllPendingOrders();
void ClosePositionsByDirection(ENUM_POSITION_TYPE posType);
void PlaceInitialGrid();
int  GetActivePositionCount();
int  GetPendingOrderCount();
bool IsManagedBreakTrendPositionSelected();
bool FindLegacyBreakTrendMagic(ulong &legacyMagic);
double NormalizePilotOrderVolume(const double requestedLot);
bool OpenPilotMarketPosition(const bool isBuy, string &result);
double GetTodayClosedProfitInBase();
bool ProcessGlobalTP_SL();
void CheckFillingMode();
void ClosePositionAsync(ulong ticket);
bool IsTradingTime();
bool ParseTradingTime(const string value, int &minutes);
bool IsCentAccount();
bool IsBalanceSufficient();
bool EnforceAccountHealthLock();
bool PilotTryEnableAuto(string &reason);
void PilotSampleAccountSafety();
void PilotApplyServerSafety(const string response);
string PilotNumberJson(const double value, const int decimals);
string GetStateKeyPrefix();
void SaveGridState();
bool LoadGridState();
void ClearSavedGridState();
string GetModeStateKey();
void SaveModeState();
bool LoadModeState();

void PilotOnTimer();
void PilotSendTelemetry();
void PilotPollCommands();
int PilotHttp(const string method, const string route, const string body, string &response);
bool PilotAck(const string commandId, const string status, const string message);
string PilotJsonEscape(const string value);
string PilotJsonString(const string json, const string key);
double PilotJsonNumber(const string json, const string key, const double fallback);
string PilotJsonObject(const string json, const string key);
string PilotConfigJson();
bool PilotApplyConfig(const string json);
string PilotConfigStateFile();
void PilotSaveConfigState();
void PilotRestoreConfigState();

//+------------------------------------------------------------------+
//| PERSISTENCE VIRTUAL GRID VIA GLOBAL VARIABLES                    |
//+------------------------------------------------------------------+
string GetStateKeyPrefix()
{
   return "BT_" + _Symbol + "_" + IntegerToString((int)BT_MagicNumber) + "_";
}

string GetModeStateKey()
{
   return "BT_MODE_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) +
      "_" + _Symbol + "_" + IntegerToString((int)BT_MagicNumber);
}

void SaveModeState()
{
   GlobalVariableSet(GetModeStateKey(), PilotUserSelectedAuto ? 1.0 : 0.0);
}

bool LoadModeState()
{
   string key = GetModeStateKey();
   if(!GlobalVariableCheck(key)) return false;
   PilotUserSelectedAuto = GlobalVariableGet(key) > 0.5;
   return true;
}

void SaveGridState()
{
   string prefix = GetStateKeyPrefix();
   int total = ArraySize(gridLevels);

   GlobalVariableSet(prefix + "Count", (double)total);
   GlobalVariableSet(prefix + "MaxDD", maxDrawdownBase);
   GlobalVariableSet(prefix + "HWM", highWatermarkPoints);

   for(int i = 0; i < total; i++)
   {
      string idx = IntegerToString(i) + "_";
      GlobalVariableSet(prefix + idx + "Price", gridLevels[i].price);
      GlobalVariableSet(prefix + idx + "Lot", gridLevels[i].lot);
      GlobalVariableSet(prefix + idx + "IsBuy", gridLevels[i].isBuy ? 1.0 : 0.0);
      GlobalVariableSet(prefix + idx + "Active", gridLevels[i].active ? 1.0 : 0.0);
   }
}

bool LoadGridState()
{
   string prefix = GetStateKeyPrefix();
   string countKey = prefix + "Count";
   bool hasOpenPositions = (GetActivePositionCount() > 0);
   if(!GlobalVariableCheck(countKey)) return hasOpenPositions;

   int total = (int)MathRound(GlobalVariableGet(countKey));
   if(total < 0) return hasOpenPositions;

   if(total > 0) ArrayResize(gridLevels, total);
   int activeCount = 0;

   for(int i = 0; i < total; i++)
   {
      string idx = IntegerToString(i) + "_";
      gridLevels[i].price  = GlobalVariableCheck(prefix + idx + "Price")  ? GlobalVariableGet(prefix + idx + "Price")  : 0.0;
      gridLevels[i].lot    = GlobalVariableCheck(prefix + idx + "Lot")    ? GlobalVariableGet(prefix + idx + "Lot")    : BT_StartLot;
      gridLevels[i].isBuy  = GlobalVariableCheck(prefix + idx + "IsBuy")  ? (GlobalVariableGet(prefix + idx + "IsBuy") > 0.5) : true;
      gridLevels[i].active = GlobalVariableCheck(prefix + idx + "Active") ? (GlobalVariableGet(prefix + idx + "Active") > 0.5) : false;

      if(gridLevels[i].active) activeCount++;
   }

   if(GlobalVariableCheck(prefix + "MaxDD")) maxDrawdownBase = GlobalVariableGet(prefix + "MaxDD");
   if(GlobalVariableCheck(prefix + "HWM"))   highWatermarkPoints = GlobalVariableGet(prefix + "HWM");

   return (activeCount > 0 || hasOpenPositions);
}

void ClearSavedGridState()
{
   string prefix = GetStateKeyPrefix();
   int total = GlobalVariableCheck(prefix + "Count") ? (int)MathRound(GlobalVariableGet(prefix + "Count")) : 0;

   for(int i = 0; i < total; i++)
   {
      string idx = IntegerToString(i) + "_";
      GlobalVariableDel(prefix + idx + "Price");
      GlobalVariableDel(prefix + idx + "Lot");
      GlobalVariableDel(prefix + idx + "IsBuy");
      GlobalVariableDel(prefix + idx + "Active");
   }

   GlobalVariableDel(prefix + "Count");
   GlobalVariableDel(prefix + "MaxDD");
   GlobalVariableDel(prefix + "HWM");
}

//+------------------------------------------------------------------+
//| DETEKSI FILLING MODE BROKER                                      |
//+------------------------------------------------------------------+
void CheckFillingMode()
{
   uint filling = (uint)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) {
      globalFillingMode = ORDER_FILLING_FOK;
      trade.SetTypeFilling(ORDER_FILLING_FOK);
   }
   else if((filling & SYMBOL_FILLING_IOC) != 0) {
      globalFillingMode = ORDER_FILLING_IOC;
      trade.SetTypeFilling(ORDER_FILLING_IOC);
   }
   else {
      globalFillingMode = ORDER_FILLING_RETURN;
      trade.SetTypeFilling(ORDER_FILLING_RETURN);
   }
}

//+------------------------------------------------------------------+
//| CEK WAKTU TRADING                                                |
//+------------------------------------------------------------------+
bool IsTradingTime()
{
   if(!BT_JamTrading) return true; // Bypass jika jadwal tidak diaktifkan

   int startMinutes = 0;
   int endMinutes = 0;
   if(!ParseTradingTime(BT_JamMulai, startMinutes) ||
      !ParseTradingTime(BT_JamSelesai, endMinutes)) return false;
   
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int currentMinutes = dt.hour * 60 + dt.min;
   
   if(startMinutes < endMinutes) {
       return (currentMinutes >= startMinutes && currentMinutes < endMinutes);
   } else if(startMinutes > endMinutes) {
       return (currentMinutes >= startMinutes || currentMinutes < endMinutes);
   } else {
       return true; // 24 jam jika jam start dan end sama
   }
}

bool ParseTradingTime(const string value, int &minutes)
{
   if(StringLen(value) != 5 || StringGetCharacter(value, 2) != 58) return false;
   for(int i = 0; i < 5; i++)
   {
      if(i == 2) continue;
      ushort ch = (ushort)StringGetCharacter(value, i);
      if(ch < 48 || ch > 57) return false;
   }
   int hour = (int)StringToInteger(StringSubstr(value, 0, 2));
   int minute = (int)StringToInteger(StringSubstr(value, 3, 2));
   if(hour < 0 || hour > 23 || minute < 0 || minute > 59) return false;
   minutes = hour * 60 + minute;
   return true;
}

//+------------------------------------------------------------------+
//| DETEKSI AKUN CENT & SALDO MINIMUM                                |
//+------------------------------------------------------------------+
bool IsCentAccount()
{
   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   string symbol = _Symbol;
   StringToUpper(accCurrency);
   StringToUpper(symbol);

   if(StringFind(accCurrency, "USC") >= 0 ||
      StringFind(accCurrency, "CENT") >= 0 ||
      StringFind(symbol, ".SC") >= 0 ||
      StringFind(symbol, "USC") >= 0) {
      return true;
   }
   return false;
}

bool IsBalanceSufficient()
{
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   StringToUpper(currency);
   bool centAccount = IsCentAccount();
   bool idrCent = currency == "IDC" || (currency == "IDR" && centAccount);
   bool supportedCurrency = idrCent || StringFind(currency, "USC") >= 0 ||
      StringFind(currency, "CENT") >= 0 || (currency == "USD" && !centAccount);
   if(!supportedCurrency) return false;
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   return MathIsValidNumber(balance) && MathIsValidNumber(equity) &&
          balance > 0.0 && equity > 0.0;
}

bool EnforceAccountHealthLock()
{
   if(!IsBalanceSufficient())
   {
      isAutoTradingActive = false;
      return true;
   }
   if(!PilotUserSelectedAuto || PilotAutoSafetyBlocked || targetDailyReached)
   {
      isAutoTradingActive = false;
      return PilotAutoSafetyBlocked;
   }
   isAutoTradingActive = true;
   return false;
}

void PilotSampleAccountSafety()
{
   if(IsBalanceSufficient())
   {
      PilotAutoSafetyFailureCount = 0;
      PilotAutoSafetyBlocked = false;
      isAutoTradingActive = PilotUserSelectedAuto && !targetDailyReached;
      return;
   }
   PilotAutoSafetyFailureCount++;
   isAutoTradingActive = false;
   if(PilotAutoSafetyFailureCount >= PILOT_AUTO_SAFETY_FAILURE_THRESHOLD)
   {
      PilotAutoSafetyBlocked = true;
      if(GetActivePositionCount() == 0 && GetPendingOrderCount() > 0)
         DeleteAllPendingOrders();
   }
}

bool PilotTryEnableAuto(string &reason)
{
   PilotUserSelectedAuto = true;
   SaveModeState();
   PilotModeSynced = true;
   if(targetDailyReached)
   {
      isAutoTradingActive = false;
      reason = "AUTO dipilih, tetapi target harian telah tercapai.";
      return true;
   }
   if(!IsBalanceSufficient() || PilotAutoSafetyBlocked)
   {
      isAutoTradingActive = false;
      reason = "AUTO dipilih; entry menunggu saldo/equity valid dan pengaman akun pulih.";
      return true;
   }
   isAutoTradingActive = true;
   reason = "";
   return true;
}

void PilotApplyServerSafety(const string response)
{
   string status = PilotJsonString(response, "autoSafetyStatus");
   int failures = (int)PilotJsonNumber(response, "autoSafetyFailureCount", PilotAutoSafetyFailureCount);
   if(failures < 0) failures = 0;
   PilotAutoSafetyFailureCount = failures;
   if(status == "healthy") PilotAutoSafetyBlocked = false;
   else if(status == "blocked") PilotAutoSafetyBlocked = true;
   if(status == "warning" || status == "blocked") isAutoTradingActive = false;
   else if(status == "healthy" && PilotUserSelectedAuto && IsBalanceSufficient() && !targetDailyReached)
      isAutoTradingActive = true;
}

string PilotNumberJson(const double value, const int decimals)
{
   return MathIsValidNumber(value) ? DoubleToString(value, decimals) : "0";
}

//+------------------------------------------------------------------+
//| EXPERT INITIALIZATION FUNCTION                                   |
//+------------------------------------------------------------------+
int OnInit()
{

   BT_GridDistance = InpGridDistance;
   BT_MaxLevels = InpMaxLevels;
   BT_StartLot = InpStartLot;
   BT_LotMultiplier = InpLotMultiplier;
   BT_BasketSL_USD = InpBasketSL_USD;
   BT_TargetProfitUSD = InpTargetProfitUSD;
   BT_UseTrailing = InpUseTrailing;
   BT_TrailingStartUSD = InpTrailingStartPoint;
   BT_TrailingStepUSD = InpTrailingStepPoint;
   BT_USDIDRRate = InpUSDIDRRate;
   BT_MagicNumber = InpMagicNumber;
   BT_JamTrading = JamTrading;
   BT_JamMulai = JamMulai;
   BT_JamSelesai = JamSelesai;
   trade.SetExpertMagicNumber(BT_MagicNumber);
   CheckFillingMode();
   
   maxDrawdownBase   = 0.0;
   highWatermarkPoints = 0.0;
   targetDailyReached = false;
   hasActivePositionInCycle = false;
   globalTPReached = false;
   ArrayFree(gridLevels);
   
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   resetHistoryTime = StructToTime(dt);
   lastTradeDay = dt.day;
   
   if(InpDisplayCurrency == CURR_USC) CurrentCurrencyMode = 1;
   else if(InpDisplayCurrency == CURR_USD) CurrentCurrencyMode = 0;
   else CurrentCurrencyMode = 2;
   
   InpUsdToIdr = BT_USDIDRRate;
   PilotRestoreConfigState();
   // A value changed in the MT5 Inputs dialog must take precedence over the
   // previous Pilot state restored from the common files directory.
   BT_USDIDRRate = InpUSDIDRRate;
   InpUsdToIdr = BT_USDIDRRate;
   ulong legacyMagic = 0;
   if(FindLegacyBreakTrendMagic(legacyMagic))
   {
      Print("BreakTrend EA: Melanjutkan posisi lama dengan Magic Number ", legacyMagic, "; Magic input baru diabaikan selama siklus ini.");
      BT_MagicNumber = legacyMagic;
      trade.SetExpertMagicNumber(BT_MagicNumber);
   }
   PilotSaveConfigState();
   bool remoteModeEnabled = EnablePilotRemote && StringLen(EAConnectionToken) >= 40 && !MQLInfoInteger(MQL_TESTER);
   PilotUserSelectedAuto = !remoteModeEnabled;
   if(remoteModeEnabled) LoadModeState();
   isAutoTradingActive = PilotUserSelectedAuto;
   PilotModeSynced = !remoteModeEnabled;
   if(EnablePilotRemote && !MQLInfoInteger(MQL_TESTER)) EventSetMillisecondTimer(250);
   if(EnablePilotRemote && EAConnectionToken == "") Print("MT5 Pilot: isi EAConnectionToken dan izinkan https://personal-database.my.id di WebRequest.");

   bool restored = LoadGridState();
   int activePositionsOnInit = GetActivePositionCount();
   if(restored)
   {
      hasActivePositionInCycle = (activePositionsOnInit > 0);
      if(ArraySize(gridLevels) > 0)
         Print("BreakTrend EA: Melanjutkan state tersimpan (", GetPendingOrderCount(), " level virtual, ", activePositionsOnInit, " posisi).");
      else
         Print("BreakTrend EA: Melanjutkan pengelolaan ", activePositionsOnInit, " posisi terbuka; state level virtual tidak ditemukan.");
   }
   else
      Print("BreakTrend EA: Tidak ada posisi atau grid tersimpan; grid baru akan dibuat saat tick memenuhi AUTO, jam trading, dan syarat saldo.");

   EnforceAccountHealthLock();
   
   CreateDashboard();
   RefreshDashboardUI();
   Print("BreakTrend EA Initialized Successfully. Filling Mode: ", globalFillingMode);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| EXPERT DEINITIALIZATION FUNCTION                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   // Detach/re-attach preserves the cycle; MANUAL and CLOSE ALL clear the grid.
   SaveModeState();
   SaveGridState();

   ArrayFree(gridLevels);
   ObjectsDeleteAll(0, UIPrefix);
   ObjectsDeleteAll(0, GridLinePrefix);
   ChartRedraw(0);
   Print("BreakTrend EA Deinitialized. Reason: ", reason);
}

double GetTotalPositionsProfitInBase()
{
   double rawProfit = 0.0;
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && IsManagedBreakTrendPositionSelected())
      {
         rawProfit += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP); 
      }
   }
   return rawProfit;
}

// Menghasilkan pergerakan basket dalam point relatif terhadap BEP basket.
// Untuk posisi satu arah, rumus ini setara dengan jarak harga sekarang dari
// weighted-average open price (BEP), dengan bobot volume/lot. Untuk basket
// campuran BUY dan SELL, hasilnya adalah rata-rata signed movement berbobot
// lot; ini merepresentasikan pergerakan net basket karena tidak ada satu BEP
// harga yang valid untuk dua arah berlawanan.
double GetBasketPointsFromBEP()
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(point <= 0.0 || bid <= 0.0 || ask <= 0.0) return 0.0;

   double weightedPoints = 0.0;
   double totalVolume = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0 || !IsManagedBreakTrendPositionSelected()) continue;

      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double volume = PositionGetDouble(POSITION_VOLUME);
      long positionType = PositionGetInteger(POSITION_TYPE);
      double movement = positionType == POSITION_TYPE_BUY
         ? (bid - openPrice)
         : (openPrice - ask);
      weightedPoints += (movement / point) * volume;
      totalVolume += volume;
   }
   if(totalVolume <= 0.0) return 0.0;
   return weightedPoints / totalVolume;
}

//+------------------------------------------------------------------+
//| MENGHITUNG CLOSED PROFIT TANPA FREEZE CHART                      |
//+------------------------------------------------------------------+
double GetClosedProfitInBase()
{
   double closedProfit = 0.0;
   
   datetime startTime = resetHistoryTime;
   if(startTime <= 0)
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      dt.hour = 0; dt.min = 0; dt.sec = 0;
      startTime = StructToTime(dt);
   }
   
   if(!HistorySelect(startTime, TimeCurrent() + 86400)) return 0.0;
   
   int totalDeals = HistoryDealsTotal();
   if(totalDeals <= 0) return 0.0;

   ulong eaPositionIDs[];
   int eaPosCount = 0;
   
   for(int i = 0; i < totalDeals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket > 0)
      {
         if(HistoryDealGetInteger(dealTicket, DEAL_ENTRY) == DEAL_ENTRY_IN)
         {
            if(HistoryDealGetInteger(dealTicket, DEAL_MAGIC) == BT_MagicNumber &&
               HistoryDealGetString(dealTicket, DEAL_SYMBOL) == _Symbol)
            {
               ulong posID = HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID);
               if(posID > 0)
               {
                  ArrayResize(eaPositionIDs, eaPosCount + 1);
                  eaPositionIDs[eaPosCount] = posID;
                  eaPosCount++;
               }
            }
         }
      }
   }
   
   for(int i = 0; i < totalDeals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket > 0)
      {
         string symbol = HistoryDealGetString(dealTicket, DEAL_SYMBOL);
         long entry    = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
         
         if(symbol == _Symbol && (entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY))
         {
            ulong magic = HistoryDealGetInteger(dealTicket, DEAL_MAGIC);
            ulong posID = HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID);
            
            bool isEADeal = (magic == BT_MagicNumber);
            
            if(!isEADeal && posID > 0)
            {
               for(int k = 0; k < eaPosCount; k++)
               {
                  if(eaPositionIDs[k] == posID)
                  {
                     isEADeal = true;
                     break;
                  }
               }
            }
            
            if(isEADeal)
            {
               closedProfit += HistoryDealGetDouble(dealTicket, DEAL_PROFIT) + 
                               HistoryDealGetDouble(dealTicket, DEAL_SWAP) + 
                               HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
            }
         }
      }
   }
   
   return closedProfit;
}

double GetTodayClosedProfitInBase()
{
   return GetClosedProfitInBase();
}

string FormatWithDot(double val, int digits)
{
   bool isNeg = (val < 0.0);
   double absVal = MathAbs(val);
   string raw = DoubleToString(absVal, digits);

   string intPart = raw;
   string decPart = "";
   int dotPos = StringFind(raw, ".");
   if(dotPos >= 0)
   {
      intPart = StringSubstr(raw, 0, dotPos);
      decPart = StringSubstr(raw, dotPos);
   }

   int len = StringLen(intPart);
   string formattedInt = "";
   int count = 0;
   for(int i = len - 1; i >= 0; i--)
   {
      formattedInt = StringSubstr(intPart, i, 1) + formattedInt;
      count++;
      if(count == 3 && i > 0)
      {
         formattedInt = "." + formattedInt;
         count = 0;
      }
   }

   return (isNeg ? "-" : "") + formattedInt + decPart;
}

string FormatCurrency(double amountBase)
{
   if(CurrentCurrencyMode == 1) 
   {
      double uscVal = IsCentAccount() ? amountBase : (amountBase * 100.0);
      return FormatWithDot(uscVal, 2) + " USC";
   }
   else if(CurrentCurrencyMode == 2) 
   {
      double usdVal = IsCentAccount() ? (amountBase / 100.0) : amountBase;
      return FormatWithDot(usdVal * InpUsdToIdr, 0) + " IDR";
   }
   else 
   {
      double usdVal = IsCentAccount() ? (amountBase / 100.0) : amountBase;
      return FormatWithDot(usdVal, 2) + " USD";
   }
}

//+------------------------------------------------------------------+
//| EVALUASI BASKET TP/SL & TRAILING                                 |
//+------------------------------------------------------------------+
bool ProcessGlobalTP_SL()
{
   double totalFloatingProfit = GetTotalPositionsProfitInBase();
   double basketPointsFromBEP = GetBasketPointsFromBEP();

   if(GetActivePositionCount() == 0)
   {
      highWatermarkPoints = 0.0;
      return false;
   }

   if (BT_UseTrailing && BT_TrailingStartUSD > 0)
   {
      // Jarak trailing 0 mengubah trailing basket menjadi TP global berbasis BEP.
      if (BT_TrailingStepUSD == 0.0)
      {
         if (basketPointsFromBEP >= BT_TrailingStartUSD)
         {
            globalTPReached = true;
            CloseAllAndReset(true);
            return true;
         }
      }
      else
      {
         // HWM disimpan setelah basket melewati ambang mulai. Setelah aktif,
         // retrace tetap dievaluasi walaupun sudah turun kembali di bawah ambang.
         if (basketPointsFromBEP > highWatermarkPoints)
         {
            highWatermarkPoints = basketPointsFromBEP;
         }

         if (highWatermarkPoints >= BT_TrailingStartUSD &&
             highWatermarkPoints - basketPointsFromBEP >= BT_TrailingStepUSD)
         {
            globalTPReached = true;
            CloseAllAndReset(true);
            return true;
         }
      }
   }

   if (BT_BasketSL_USD > 0 && totalFloatingProfit <= -MathAbs(BT_BasketSL_USD))
   {
      globalTPReached = false;
      CloseAllAndReset(false);
      return true;
   }

   return false;
}

void OnTimer()
{
   PilotOnTimer();
}

//+------------------------------------------------------------------+
//| EXPERT TICK FUNCTION                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   PilotOnTimer();
   MqlDateTime dtCurrent;
   TimeToStruct(TimeCurrent(), dtCurrent);
   if (dtCurrent.day != lastTradeDay)
   {
      lastTradeDay = dtCurrent.day;
      targetDailyReached = false;
      dtCurrent.hour = 0; dtCurrent.min = 0; dtCurrent.sec = 0;
      resetHistoryTime = StructToTime(dtCurrent);
   }

   EnforceAccountHealthLock();

   double currentProfitBase = GetTotalPositionsProfitInBase();
   double todayTotalProfitBase = GetTodayClosedProfitInBase() + currentProfitBase;
   int totalActivePositions = GetActivePositionCount();
   int totalPendingOrders   = GetPendingOrderCount();

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   
   // Pengecekan pemicu Virtual Grid Internal
   if(isAutoTradingActive && IsTradingTime() && ask > 0 && bid > 0)
   {
      int totalLevels = ArraySize(gridLevels);
      for(int i = 0; i < totalLevels; i++)
      {
         if(!gridLevels[i].active) continue;

         if(gridLevels[i].isBuy && ask >= gridLevels[i].price)
         {
            if(trade.Buy(gridLevels[i].lot, _Symbol, ask, 0, 0, "BreakTrend Buy"))
            {
               gridLevels[i].active = false;
               hasActivePositionInCycle = true;
               SaveGridState();
            }
            break;
         }
         else if(!gridLevels[i].isBuy && bid <= gridLevels[i].price)
         {
            if(trade.Sell(gridLevels[i].lot, _Symbol, bid, 0, 0, "BreakTrend Sell"))
            {
               gridLevels[i].active = false;
               hasActivePositionInCycle = true;
               SaveGridState();
            }
            break;
         }
      }
   }

   totalActivePositions = GetActivePositionCount(); 

   if (totalActivePositions > 0)
   {
      hasActivePositionInCycle = true;
      if (ProcessGlobalTP_SL())
      {
         RefreshDashboardUI();
         return;
      }
   }

   if (totalActivePositions == 0 && totalPendingOrders == 0)
   {
      hasActivePositionInCycle = false;
      highWatermarkPoints = 0.0;
   }

   if (totalActivePositions > 0)
   {
      // Rekam DD Maksimal Sepanjang Waktu
      if (currentProfitBase < maxDrawdownBase)
      {
         maxDrawdownBase = currentProfitBase;
         SaveGridState();
      }

      if (BT_TargetProfitUSD > 0 && todayTotalProfitBase >= BT_TargetProfitUSD)
      {
         targetDailyReached = true;
         globalTPReached = true;
         CloseAllAndReset(true); 
         RefreshDashboardUI();
         return;
      }
   }

   if (isAutoTradingActive && !targetDailyReached && IsTradingTime() && IsBalanceSufficient())
   {
      totalPendingOrders = GetPendingOrderCount();
      if (totalActivePositions == 0 && totalPendingOrders == 0)
      {
         PlaceInitialGrid();
      }
   }

   RefreshDashboardUI();
}

//+------------------------------------------------------------------+
//| FUNGSI ASYNC BULK CLOSE (SERENTAK)                               |
//+------------------------------------------------------------------+
void ClosePositionAsync(ulong ticket)
{
   if(ticket == 0) return;
   
   MqlTradeRequest request;
   MqlTradeResult  result;
   ZeroMemory(request);
   ZeroMemory(result);
   
   request.action       = TRADE_ACTION_DEAL;
   request.position     = ticket;
   request.symbol       = PositionGetString(POSITION_SYMBOL);
   request.volume       = PositionGetDouble(POSITION_VOLUME);
   request.deviation    = 50;
   request.magic        = BT_MagicNumber;
   request.type_filling = (ENUM_ORDER_TYPE_FILLING)globalFillingMode;
   
   long posType = PositionGetInteger(POSITION_TYPE);
   if(posType == POSITION_TYPE_BUY)
   {
      request.type  = ORDER_TYPE_SELL;
      request.price = SymbolInfoDouble(request.symbol, SYMBOL_BID);
   }
   else if(posType == POSITION_TYPE_SELL)
   {
      request.type  = ORDER_TYPE_BUY;
      request.price = SymbolInfoDouble(request.symbol, SYMBOL_ASK);
   }
   
   bool sent = OrderSendAsync(request, result);
}

void CloseAllAndReset(bool isGlobalTP)
{
   int totalPos = PositionsTotal();
   
   for (int i = totalPos - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && IsManagedBreakTrendPositionSelected())
      {
         ClosePositionAsync(ticket);
      }
   }

   DeleteAllPendingOrders();

   hasActivePositionInCycle = false;
   highWatermarkPoints = 0.0;
   
   if (isGlobalTP && isAutoTradingActive && !targetDailyReached && IsBalanceSufficient())
   {
      if (IsTradingTime()) {
         PlaceInitialGrid();
      }
      globalTPReached = false;
   }
}

void DeleteAllPendingOrders()
{
   ArrayFree(gridLevels);
   ClearSavedGridState();
   ObjectsDeleteAll(0, GridLinePrefix);
   ChartRedraw(0);
}

void ClosePositionsByDirection(ENUM_POSITION_TYPE posType)
{
   int totalPos = PositionsTotal();
   
   for (int i = totalPos - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && IsManagedBreakTrendPositionSelected())
      {
         if(PositionGetInteger(POSITION_TYPE) == posType)
         {
            ClosePositionAsync(ticket);
         }
      }
   }
}

bool CloseProfitablePositions(string &result)
{
   int eligible = 0;
   int closed = 0;
   int failed = 0;
   string failures = "";

   // Inspect live positions at invocation; synchronous PositionClose retcodes
   // confirm each result and leave any failures available for normal management.
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsManagedBreakTrendPositionSelected()) continue;
      double netProfit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(netProfit <= 0.0) continue;

      eligible++;
      ResetLastError();
      bool sent = trade.PositionClose(ticket);
      uint retcode = trade.ResultRetcode();
      if(sent && retcode == TRADE_RETCODE_DONE)
      {
         closed++;
      }
      else
      {
         failed++;
         string detail = StringFormat("ticket %I64u: retcode %u (%s), error %d",
                                      ticket, retcode, trade.ResultRetcodeDescription(), GetLastError());
         if(retcode == TRADE_RETCODE_DONE_PARTIAL)
            detail += " [partial close; position may remain]";
         if(failures != "") failures += "; ";
         failures += detail;
      }
   }

   result = StringFormat("CLOSE PROFIT: %d eligible, %d fully closed, %d failed", eligible, closed, failed);
   if(failures != "") result += ". Failures: " + failures;
   return (failed == 0);
}

//+------------------------------------------------------------------+
//| GRID PLACEMENT (INTERNAL MEMORY GRID)                            |
//+------------------------------------------------------------------+
void PlaceInitialGrid()
{
   if(!IsTradingTime()) return;
   if(!IsBalanceSufficient()) return;
   if(GetActivePositionCount() > 0 || GetPendingOrderCount() > 0) return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   
   if(ask <= 0 || bid <= 0) return;

   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   ArrayResize(gridLevels, BT_MaxLevels * 2);
   int index = 0;

   for (int i = 1; i <= BT_MaxLevels; i++)
   {
      double buyStopPrice  = NormalizeDouble(ask + (i * BT_GridDistance * point), _Digits);
      double sellStopPrice = NormalizeDouble(bid - (i * BT_GridDistance * point), _Digits);
      
      double currentLot = BT_StartLot * MathPow(BT_LotMultiplier, i - 1);
      
      if(currentLot < minLot) currentLot = minLot;
      if(currentLot > maxLot) currentLot = maxLot;
      
      if(lotStep > 0)
      {
         currentLot = NormalizeDouble(MathRound(currentLot / lotStep) * lotStep, 2);
      }
      else
      {
         currentLot = NormalizeDouble(currentLot, 2);
      }

      // Virtual Buy Stop Level
      gridLevels[index].price  = buyStopPrice;
      gridLevels[index].lot    = currentLot;
      gridLevels[index].isBuy  = true;
      gridLevels[index].active = true;
      index++;

      // Virtual Sell Stop Level
      gridLevels[index].price  = sellStopPrice;
      gridLevels[index].lot    = currentLot;
      gridLevels[index].isBuy  = false;
      gridLevels[index].active = true;
      index++;
   }

   hasActivePositionInCycle = false;
   highWatermarkPoints = 0.0;
   SaveGridState();
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| PANEL GUI CREATION & REFRESH                                     |
//+------------------------------------------------------------------+
void CreateUIButton(string name, string text, int x, int y, int xSize, int ySize, color bgColor, color txtColor=clrWhite, int fontSize=9)
{
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) ObjectCreate(0, fullName, OBJ_BUTTON, 0, 0, 0);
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

void CreateUILabel(string name, string text, int x, int y, color txtColor, int fontSize=10, bool bold=false)
{
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) ObjectCreate(0, fullName, OBJ_LABEL, 0, 0, 0);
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

void UpdateCurrencyButtonsUI()
{
   ObjectSetInteger(0, UIPrefix + "BtnUsd", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 0 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnUsd", OBJPROP_COLOR, (CurrentCurrencyMode == 0 ? clrBlack : clrWhite));

   ObjectSetInteger(0, UIPrefix + "BtnIdr", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 2 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnIdr", OBJPROP_COLOR, (CurrentCurrencyMode == 2 ? clrBlack : clrWhite));

   ObjectSetInteger(0, UIPrefix + "BtnCent", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 1 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnCent", OBJPROP_COLOR, (CurrentCurrencyMode == 1 ? clrBlack : clrWhite));
}

void CreateDashboard()
{
   string bgName = UIPrefix + "BgPanel";
   
   if(ObjectFind(0, bgName) < 0) ObjectCreate(0, bgName, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, bgName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, 250);
   ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, 15);
   ObjectSetInteger(0, bgName, OBJPROP_XSIZE, 310);
   ObjectSetInteger(0, bgName, OBJPROP_YSIZE, 315);
   ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, clrBlack);
   ObjectSetInteger(0, bgName, OBJPROP_COLOR, clrDarkGray);
   ObjectSetInteger(0, bgName, OBJPROP_STATE, false);
   ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, bgName, OBJPROP_TEXT, "");
   ObjectSetInteger(0, bgName, OBJPROP_BACK, false);

   CreateUILabel("Header", "***BreakTrend***", 240, 16, clrLime, 20, true);

   CreateUIButton("BtnManual", "MANUAL", 240, 50, 105, 22, (!PilotUserSelectedAuto ? clrLime : clrGray), clrWhite, 11);
   CreateUIButton("BtnAuto", "AUTO", 115, 50, 105, 22, (PilotUserSelectedAuto ? clrLime : clrGray), clrWhite, 11);

   CreateUIButton("BtnSell", "SELL", 240, 76, 105, 25, clrRed, clrWhite, 10);
   CreateUIButton("BtnBuy", "BUY", 115, 76, 105, 25, clrBlue, clrWhite, 10);

   CreateUIButton("BtnCloseSell", "CLOSE SELL", 240, 104, 105, 22, C'128,0,0', clrWhite, 10);
   CreateUIButton("BtnCloseBuy", "CLOSE BUY", 115, 104, 105, 22, C'0,0,128', clrWhite, 10);

   CreateUIButton("BtnCloseProfit", "CLOSE PROFIT", 240, 130, 105, 26, C'0,115,0', clrWhite, 10);
   CreateUIButton("BtnCloseAll", "CLOSE ALL", 115, 130, 105, 26, C'0,115,0', clrWhite, 10);

   CreateUIButton("BtnUsd", "USD", 240, 160, 68, 22, clrGray, clrWhite, 12);
   CreateUIButton("BtnIdr", "IDR", 160, 160, 68, 22, clrLime, clrWhite, 12);
   CreateUIButton("BtnCent", "CENT", 80, 160, 68, 22, clrGray, clrWhite, 12);

   CreateUILabel("BasketSLSet", "Target SL: 0", 235, 188, clrYellow, 10, true);
   CreateUILabel("MaxFloatDD", "Max Float/DD: 0", 235, 204, clrLightSkyBlue, 11, true);
   CreateUILabel("PendingOrders", "Grid Virtual: 0 | Posisi: 0", 235, 220, clrDodgerBlue, 11, true);
   CreateUILabel("Running", "Running: 0", 235, 236, clrLime, 12, true);
   CreateUILabel("Profit", "Profit: 0", 235, 256, clrRed, 16, true);
   CreateUILabel("Status", "Status: ACTIVE", 235, 276, clrWhite, 10, true);

   CreateUIButton("BtnReset", "RESET & RESTART GRID", 230, 296, 220, 24, clrBlue, clrWhite, 12);

   UpdateCurrencyButtonsUI();
}

void RefreshDashboardUI()
{
   if(ObjectFind(0, UIPrefix + "BgPanel") < 0) CreateDashboard();

   EnforceAccountHealthLock();
   UpdateCurrencyButtonsUI();

   string slText = "Target SL: " + (BT_BasketSL_USD > 0 ? FormatCurrency(BT_BasketSL_USD) : "DISABLED");


   ObjectSetString(0, UIPrefix + "BasketSLSet", OBJPROP_TEXT, slText);
   ObjectSetInteger(0, UIPrefix + "BasketSLSet", OBJPROP_COLOR, clrYellow);


   ObjectSetString(0, UIPrefix + "MaxFloatDD", OBJPROP_TEXT, "Max Float/DD: " + FormatCurrency(maxDrawdownBase));
   ObjectSetInteger(0, UIPrefix + "MaxFloatDD", OBJPROP_COLOR, clrLightSkyBlue);

   int totalPendingOrders = GetPendingOrderCount();
   int totalOpenPositions = GetActivePositionCount();
   ObjectSetString(0, UIPrefix + "PendingOrders", OBJPROP_TEXT, "Grid Virtual: " + IntegerToString(totalPendingOrders) + " | Posisi: " + IntegerToString(totalOpenPositions));
   ObjectSetInteger(0, UIPrefix + "PendingOrders", OBJPROP_COLOR, clrDodgerBlue);

   double curProfBase = GetTotalPositionsProfitInBase();
   ObjectSetString(0, UIPrefix + "Running", OBJPROP_TEXT, "Running: " + FormatCurrency(curProfBase));
   ObjectSetInteger(0, UIPrefix + "Running", OBJPROP_COLOR, (curProfBase >= 0 ? clrLime : clrYellow));

   double closedProfBase = GetClosedProfitInBase();
   ObjectSetString(0, UIPrefix + "Profit", OBJPROP_TEXT, "Profit: " + FormatCurrency(closedProfBase));
   ObjectSetInteger(0, UIPrefix + "Profit", OBJPROP_COLOR, (closedProfBase >= 0 ? clrLime : clrRed));

   string statusText = "Status: ACTIVE";
   if(PilotAutoSafetyBlocked) statusText = "Status: AUTO SAFETY LOCKED (" + IntegerToString(PilotAutoSafetyFailureCount) + "/3)";
   else if(PilotAutoSafetyFailureCount > 0) statusText = "Status: AUTO CHECK (" + IntegerToString(PilotAutoSafetyFailureCount) + "/3)";
   else if(!IsBalanceSufficient()) statusText = "Status: WAITING FOR VALID BALANCE";
   else if(!PilotUserSelectedAuto) statusText = "Status: MANUAL / PAUSED";
   else if(targetDailyReached) statusText = "Status: DAILY TARGET REACHED";

   ObjectSetString(0, UIPrefix + "Status", OBJPROP_TEXT, statusText);
   ObjectSetInteger(0, UIPrefix + "Status", OBJPROP_COLOR, clrWhite);

   ObjectSetInteger(0, UIPrefix + "BtnAuto", OBJPROP_BGCOLOR, (PilotUserSelectedAuto ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnManual", OBJPROP_BGCOLOR, (!PilotUserSelectedAuto ? clrLime : clrGray));

   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| EVENT HANDLER PANEL INTERACTION                                  |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK) {
      if(sparam == UIPrefix + "BtnReset") {
         targetDailyReached = false;
         resetHistoryTime = TimeCurrent();
         maxDrawdownBase = 0.0;
         CloseAllAndReset(true);
      }
      else if(sparam == UIPrefix + "BtnCloseAll") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         targetDailyReached = false;
         CloseAllAndReset(true); 
      }
      else if(sparam == UIPrefix + "BtnCloseBuy") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         DeleteAllPendingOrders();
         ClosePositionsByDirection(POSITION_TYPE_BUY);
      }
      else if(sparam == UIPrefix + "BtnCloseSell") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         DeleteAllPendingOrders();
         ClosePositionsByDirection(POSITION_TYPE_SELL);
      }
      else if(sparam == UIPrefix + "BtnCloseProfit") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         DeleteAllPendingOrders();
         string result = "";
         CloseProfitablePositions(result);
         Print("BreakTrend panel: ", result);
      }
      else if(sparam == UIPrefix + "BtnSell") {
         string result = "";
         OpenPilotMarketPosition(false, result);
      }
      else if(sparam == UIPrefix + "BtnBuy") {
         string result = "";
         OpenPilotMarketPosition(true, result);
      }
      else if(sparam == UIPrefix + "BtnAuto") {
         string reason = "";
         PilotTryEnableAuto(reason);
         if(reason != "") Print("BreakTrend: ", reason);
      }
      else if(sparam == UIPrefix + "BtnManual") {
         PilotUserSelectedAuto = false;
         SaveModeState();
         isAutoTradingActive = false;
         PilotModeSynced = true;
         DeleteAllPendingOrders();
      }
      else if(sparam == UIPrefix + "BtnUsd") CurrentCurrencyMode = 0;
      else if(sparam == UIPrefix + "BtnCent") CurrentCurrencyMode = 1;
      else if(sparam == UIPrefix + "BtnIdr") CurrentCurrencyMode = 2;
      
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      RefreshDashboardUI();
   }
}



//+------------------------------------------------------------------+
//| MT5 PILOT COMMUNICATION                                          |
//+------------------------------------------------------------------+
int PilotHttp(const string method, const string route, const string body, string &response)
{
   if(StringLen(EAConnectionToken) < 40) return -1;
   char data[]; char result[]; string resultHeaders;
   if(body != "") { int copied=StringToCharArray(body,data,0,WHOLE_ARRAY,CP_UTF8); if(copied>0) ArrayResize(data,copied-1); }
   string headers="Content-Type: application/json\r\nAuthorization: Bearer "+EAConnectionToken+"\r\n";
   string base=PilotApiBaseUrl;
   while(StringLen(base)>0 && StringGetCharacter(base,StringLen(base)-1)==47) base=StringSubstr(base,0,StringLen(base)-1);
   ResetLastError();
   int code=WebRequest(method,base+route,headers,3000,data,result,resultHeaders);
   response=CharArrayToString(result,0,-1,CP_UTF8);
   if(code<0 && GetLastError()!=4014) PrintFormat("MT5 Pilot: WebRequest gagal, error=%d.",GetLastError());
   return code;
}
string PilotJsonEscape(const string value)
{
   string out=""; for(int i=0;i<StringLen(value);i++){ ushort c=(ushort)StringGetCharacter(value,i); if(c==34)out+="\\\""; else if(c==92)out+="\\\\"; else if(c==10)out+="\\n"; else if(c==13)out+="\\r"; else if(c==9)out+="\\t"; else if(c>=32)out+=ShortToString(c); } return out;
}
string PilotJsonString(const string json,const string key)
{
   string n="\""+key+"\""; int p=StringFind(json,n); if(p<0)return ""; p=StringFind(json,":",p+StringLen(n)); if(p<0)return ""; p++; while(p<StringLen(json)&&(StringGetCharacter(json,p)==32||StringGetCharacter(json,p)==9))p++; if(p>=StringLen(json)||StringGetCharacter(json,p)!=34)return ""; p++; string v=""; bool esc=false; for(int i=p;i<StringLen(json);i++){ushort c=(ushort)StringGetCharacter(json,i); if(esc){if(c==34||c==92||c==47)v+=ShortToString(c); else if(c==110)v+="\n"; else if(c==114)v+="\r"; else if(c==116)v+="\t"; esc=false;} else if(c==92)esc=true; else if(c==34)return v; else v+=ShortToString(c);} return "";
}
bool PilotJsonHasKey(const string json, const string key)
{
   string name = "\"" + key + "\"";
   int position = StringFind(json, name);
   if(position < 0) return false;
   position = StringFind(json, ":", position + StringLen(name));
   return position >= 0;
}
bool PilotJsonBoolean(const string json, const string key, const bool fallback, bool &valid)
{
   valid = true;
   if(!PilotJsonHasKey(json, key)) return fallback;
   string name = "\"" + key + "\"";
   int position = StringFind(json, name);
   position = StringFind(json, ":", position + StringLen(name)) + 1;
   while(position < StringLen(json) &&
         (StringGetCharacter(json, position) == 32 || StringGetCharacter(json, position) == 9 ||
          StringGetCharacter(json, position) == 10 || StringGetCharacter(json, position) == 13)) position++;
   string token = "";
   if(StringSubstr(json, position, 4) == "true") token = "true";
   else if(StringSubstr(json, position, 5) == "false") token = "false";
   if(token != "")
   {
      int end = position + StringLen(token);
      if(end >= StringLen(json) || StringGetCharacter(json, end) == 32 ||
         StringGetCharacter(json, end) == 9 || StringGetCharacter(json, end) == 10 ||
         StringGetCharacter(json, end) == 13 || StringGetCharacter(json, end) == 44 ||
         StringGetCharacter(json, end) == 125) return token == "true";
   }
   valid = false;
   return fallback;
}
double PilotJsonNumber(const string json,const string key,const double fallback)
{
   string n="\""+key+"\""; int p=StringFind(json,n); if(p<0)return fallback; p=StringFind(json,":",p+StringLen(n)); if(p<0)return fallback; p++; while(p<StringLen(json)&&(StringGetCharacter(json,p)==32||StringGetCharacter(json,p)==9))p++; int e=StringFind(json,",",p); if(e<0)e=StringFind(json,"}",p); if(e<0)return fallback; return StringToDouble(StringSubstr(json,p,e-p));
}
string PilotJsonObject(const string json,const string key)
{
   string n="\""+key+"\""; int p=StringFind(json,n); if(p<0)return ""; p=StringFind(json,"{",p+StringLen(n)); if(p<0)return ""; int e=StringFind(json,"}",p); if(e<0)return ""; return StringSubstr(json,p,e-p+1);
}
string PilotConfigJson()
{
   return "{\"GridDistance\":"+IntegerToString(BT_GridDistance)+
      ",\"MaxLevels\":"+IntegerToString(BT_MaxLevels)+
      ",\"StartLot\":"+DoubleToString(BT_StartLot,8)+
      ",\"LotMultiplier\":"+DoubleToString(BT_LotMultiplier,8)+
      ",\"MagicNumber\":"+IntegerToString((int)BT_MagicNumber)+
      ",\"BasketSL_USD\":"+DoubleToString(BT_BasketSL_USD,8)+
      ",\"TargetProfitUSD\":"+DoubleToString(BT_TargetProfitUSD,8)+
      ",\"UseTrailing\":"+(BT_UseTrailing?"1":"0")+
      ",\"TrailingStartUSD\":"+DoubleToString(BT_TrailingStartUSD,8)+
      ",\"TrailingStepUSD\":"+DoubleToString(BT_TrailingStepUSD,8)+
      ",\"DisplayCurrency\":"+IntegerToString(CurrentCurrencyMode)+
      ",\"USDIDRRate\":"+DoubleToString(BT_USDIDRRate,8)+
      ",\"JamTrading\":"+(BT_JamTrading?"true":"false")+
      ",\"JamMulai\":\""+PilotJsonEscape(BT_JamMulai)+"\""+
      ",\"JamSelesai\":\""+PilotJsonEscape(BT_JamSelesai)+"\"}";
}
string PilotConfigStateFile()
{
   string suffix=StringSubstr(EAConnectionToken,MathMax(0,StringLen(EAConnectionToken)-8));
   if(suffix=="") suffix="LOCAL";
   return "BreakTrendPilot_"+IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN))+"_"+suffix+".json";
}
void PilotSaveConfigState()
{
   if(!EnablePilotRemote||EAConnectionToken==""||MQLInfoInteger(MQL_TESTER))return;
   int handle=FileOpen(PilotConfigStateFile(),FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(handle==INVALID_HANDLE)return;
   FileWriteString(handle,PilotConfigJson()); FileFlush(handle); FileClose(handle);
}
void PilotRestoreConfigState()
{
   if(!EnablePilotRemote||EAConnectionToken==""||MQLInfoInteger(MQL_TESTER))return;
   int handle=FileOpen(PilotConfigStateFile(),FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(handle==INVALID_HANDLE)return;
   string state=FileReadString(handle); FileClose(handle);
   if(state!="")PilotApplyConfig(state);
}
bool PilotApplyConfig(const string json)
{
   int gridDistance=(int)PilotJsonNumber(json,"GridDistance",PilotJsonNumber(json,"JarakGrid",BT_GridDistance));
   int maxLevels=(int)PilotJsonNumber(json,"MaxLevels",BT_MaxLevels);
   double startLot=PilotJsonNumber(json,"StartLot",PilotJsonNumber(json,"LotAwal",BT_StartLot));
   double lotMultiplier=PilotJsonNumber(json,"LotMultiplier",PilotJsonNumber(json,"PenggandaLot",BT_LotMultiplier));
   ulong magic=(ulong)PilotJsonNumber(json,"MagicNumber",BT_MagicNumber);
   double basketSL=PilotJsonNumber(json,"BasketSL_USD",PilotJsonNumber(json,"BatasKerugian",BT_BasketSL_USD));
   double target=PilotJsonNumber(json,"TargetProfitUSD",PilotJsonNumber(json,"TargetHarian",BT_TargetProfitUSD));
   bool useTrailing=PilotJsonNumber(json,"UseTrailing",PilotJsonNumber(json,"ModeTrailing",BT_UseTrailing?1:0))>0.5;
   double trailingStart=PilotJsonNumber(json,"TrailingStartUSD",BT_TrailingStartUSD);
   double trailingStep=PilotJsonNumber(json,"TrailingStepUSD",BT_TrailingStepUSD);
   double rate=PilotJsonNumber(json,"USDIDRRate",PilotJsonNumber(json,"KursUSD_IDR",BT_USDIDRRate));
   int currency=(int)PilotJsonNumber(json,"DisplayCurrency",PilotJsonNumber(json,"MataUangTampilan",CurrentCurrencyMode));
   bool jamTradingValid=true;
   bool jamTrading=PilotJsonBoolean(json,"JamTrading",BT_JamTrading,jamTradingValid);
   if(!jamTradingValid) return false;
   if(!PilotJsonHasKey(json,"JamTrading") && PilotJsonHasKey(json,"UseTimer"))
   {
      bool legacyTimerValid=true;
      bool legacyTimer=PilotJsonBoolean(json,"UseTimer",BT_JamTrading,legacyTimerValid);
      jamTrading=legacyTimerValid ? legacyTimer :
         (PilotJsonNumber(json,"UseTimer",BT_JamTrading?1:0)>0.5);
   }
   string jamMulai=BT_JamMulai;
   string jamSelesai=BT_JamSelesai;
   int currentStartMinutes=0, currentEndMinutes=0;
   bool currentStartValid=ParseTradingTime(BT_JamMulai,currentStartMinutes);
   bool currentEndValid=ParseTradingTime(BT_JamSelesai,currentEndMinutes);
   if(PilotJsonHasKey(json,"JamMulai")) jamMulai=PilotJsonString(json,"JamMulai");
   else if(PilotJsonHasKey(json,"StartHour") || PilotJsonHasKey(json,"StartMinute"))
   {
      if((!PilotJsonHasKey(json,"StartHour") || !PilotJsonHasKey(json,"StartMinute")) && !currentStartValid)
         return false;
      int startHour=(int)PilotJsonNumber(json,"StartHour",currentStartMinutes/60);
      int startMinute=(int)PilotJsonNumber(json,"StartMinute",currentStartMinutes%60);
      if(startHour<0||startHour>23||startMinute<0||startMinute>59) return false;
      jamMulai=StringFormat("%02d:%02d",startHour,startMinute);
   }
   if(PilotJsonHasKey(json,"JamSelesai")) jamSelesai=PilotJsonString(json,"JamSelesai");
   else if(PilotJsonHasKey(json,"EndHour") || PilotJsonHasKey(json,"EndMinute"))
   {
      if((!PilotJsonHasKey(json,"EndHour") || !PilotJsonHasKey(json,"EndMinute")) && !currentEndValid)
         return false;
      int endHour=(int)PilotJsonNumber(json,"EndHour",currentEndMinutes/60);
      int endMinute=(int)PilotJsonNumber(json,"EndMinute",currentEndMinutes%60);
      if(endHour<0||endHour>23||endMinute<0||endMinute>59) return false;
      jamSelesai=StringFormat("%02d:%02d",endHour,endMinute);
   }
   int parsedStartMinutes=0, parsedEndMinutes=0;
   if(!ParseTradingTime(jamMulai,parsedStartMinutes) || !ParseTradingTime(jamSelesai,parsedEndMinutes))
      return false;
   if(gridDistance<0||gridDistance>1000000||maxLevels<1||maxLevels>10000||
      startLot<=0||startLot>1000||lotMultiplier<=0||lotMultiplier>100||
      magic>2147483647||
      basketSL<0||basketSL>1e12||target<0||target>1e12||trailingStart<0||trailingStart>1e12||
      trailingStep<0||trailingStep>1e12||rate<0.0001||rate>1e9||currency<0||currency>2)
      return false;
   if(magic!=BT_MagicNumber&&(PositionsTotal()>0||OrdersTotal()>0))
   {
      Print("MT5 Pilot: Magic Number tidak dapat diubah selama masih ada posisi atau order aktif.");
      return false;
   }
   BT_GridDistance=gridDistance; BT_MaxLevels=maxLevels; BT_StartLot=startLot;
   BT_LotMultiplier=lotMultiplier;
   BT_BasketSL_USD=basketSL; BT_TargetProfitUSD=target;
   BT_UseTrailing=useTrailing; BT_TrailingStartUSD=trailingStart; BT_TrailingStepUSD=trailingStep;
   BT_USDIDRRate=rate; BT_MagicNumber=magic;
   BT_JamTrading=jamTrading; BT_JamMulai=jamMulai; BT_JamSelesai=jamSelesai;
   CurrentCurrencyMode=currency; InpUsdToIdr=BT_USDIDRRate;
   trade.SetExpertMagicNumber(BT_MagicNumber);
   EnforceAccountHealthLock(); PilotSaveConfigState(); RefreshDashboardUI(); return true;
}
bool PilotAck(const string commandId,const string status,const string message)
{
   string response=""; string body="{\"status\":\""+status+"\",\"message\":\""+PilotJsonEscape(message)+"\"}";
   int code=PilotHttp("POST","/commands/"+commandId+"/ack",body,response); return code>=200&&code<300;
}
void PilotSendTelemetry()
{
   PilotSampleAccountSafety();
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double floating = GetTotalPositionsProfitInBase();
   string mode = PilotUserSelectedAuto ? "auto" : "manual";
   string status = "ACTIVE";
   if(PilotAutoSafetyBlocked) status = "AUTO SAFETY LOCKED";
   else if(PilotAutoSafetyFailureCount > 0) status = "AUTO SAFETY WARNING";
   else if(!PilotUserSelectedAuto) status = "MANUAL / PAUSED";
   else if(targetDailyReached) status = "DAILY TARGET REACHED";
   string body = "{\"accountName\":\""+PilotJsonEscape(AccountInfoString(ACCOUNT_NAME))+"\",\"login\":"+IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN))+
      ",\"serverName\":\""+PilotJsonEscape(AccountInfoString(ACCOUNT_SERVER))+"\",\"balance\":"+PilotNumberJson(balance,2)+
      ",\"equity\":"+PilotNumberJson(equity,2)+",\"maxDdBuy\":"+PilotNumberJson(maxDrawdownBase,2)+
      ",\"maxDdSell\":0,\"basketSlSet\":"+PilotNumberJson(BT_BasketSL_USD,2)+",\"basketSlType\":\"money\",\"dailyTargetSet\":"+PilotNumberJson(BT_TargetProfitUSD,2)+
      ",\"maxFloatBuy\":0,\"maxFloatSell\":0,\"runningFloat\":"+PilotNumberJson(floating,2)+",\"openPositions\":"+IntegerToString(GetActivePositionCount())+
      ",\"eaPanel\":\"trend-by-capik\",\"basketTpSet\":0,\"basketTpType\":\"disabled\",\"pendingOrders\":"+IntegerToString(GetPendingOrderCount())+
      ",\"eaStatus\":\""+status+"\",\"profit\":"+PilotNumberJson(GetTodayClosedProfitInBase(),2)+",\"floatingProfit\":"+PilotNumberJson(floating,2)+
      ",\"running\":"+(isAutoTradingActive?"true":"false")+",\"isCentAccount\":"+(IsCentAccount()?"true":"false")+
      ",\"displayCurrency\":\""+(CurrentCurrencyMode==1?"CENT":CurrentCurrencyMode==2?"IDR":"USD")+"\",\"displayRate\":"+PilotNumberJson(BT_USDIDRRate,2)+
      ",\"eaMode\":\""+mode+"\",\"userSelectedMode\":\""+mode+"\",\"autoSafetyStatus\":\""+(PilotAutoSafetyBlocked?"blocked":(PilotAutoSafetyFailureCount>0?"warning":"healthy"))+"\",\"autoSafetyFailureCount\":"+IntegerToString(PilotAutoSafetyFailureCount)+
      ",\"currency\":\""+PilotJsonEscape(AccountInfoString(ACCOUNT_CURRENCY))+"\",\"latencyMs\":"+IntegerToString(LastPilotLatencyMs)+",\"eaConfig\":"+PilotConfigJson()+"}";
   string response=""; uint started=GetTickCount(); int code=PilotHttp("POST","/telemetry",body,response);
   LastPilotLatencyMs=(int)MathMin(GetTickCount()-started,(uint)60000);
   if(code>=200 && code<300) PilotApplyServerSafety(response);
   else if(code>=400) PrintFormat("MT5 Pilot: telemetri ditolak (HTTP %d).",code);
}
void PilotPollCommands()
{
   string response=""; int code=PilotHttp("POST","/commands/next","{\"telemetryIntervalMs\":1000,\"pollIntervalMs\":1000}",response);
   if(code!=200)return;
   string serverMode=PilotJsonString(response,"eaMode");
   if(!PilotModeSynced && (serverMode=="auto" || serverMode=="manual")) {
      PilotUserSelectedAuto=(serverMode=="auto");
      SaveModeState();
      PilotModeSynced=true;
   }
   PilotApplyServerSafety(response);
   string commandId=PilotJsonString(response,"commandId"), action=PilotJsonString(response,"action"), payload=PilotJsonObject(response,"payload");
   if(commandId==""||action=="")return;
   if(!PilotAck(commandId,"accepted","Perintah diterima EA."))return;
   bool success=true; string result="";
   if(action=="config"){success=payload!=""&&PilotApplyConfig(payload);result=success?"Konfigurasi remote diterapkan.":"Payload konfigurasi tidak valid.";}
   else if(action=="buy") success=OpenPilotMarketPosition(true,result);
   else if(action=="sell") success=OpenPilotMarketPosition(false,result);
   else if(action=="auto"){string reason=""; PilotTryEnableAuto(reason); result=reason==""?"Mode AUTO dipilih.":reason;}
   else if(action=="manual"){PilotUserSelectedAuto=false;SaveModeState();isAutoTradingActive=false;PilotModeSynced=true;DeleteAllPendingOrders();result="Mode Manual dipilih; grid virtual dihapus.";}
   else if(action=="close_all"){PilotUserSelectedAuto=false;isAutoTradingActive=false;PilotModeSynced=true;CloseAllAndReset(false);result="Semua posisi dan grid ditutup.";}
   else if(action=="close_buy"){PilotUserSelectedAuto=false;isAutoTradingActive=false;PilotModeSynced=true;DeleteAllPendingOrders();ClosePositionsByDirection(POSITION_TYPE_BUY);result="Posisi BUY ditutup dan grid dihapus.";}
   else if(action=="close_sell"){PilotUserSelectedAuto=false;isAutoTradingActive=false;PilotModeSynced=true;DeleteAllPendingOrders();ClosePositionsByDirection(POSITION_TYPE_SELL);result="Posisi SELL ditutup dan grid dihapus.";}
   else if(action=="close_profit"){PilotUserSelectedAuto=false;isAutoTradingActive=false;PilotModeSynced=true;DeleteAllPendingOrders();success=CloseProfitablePositions(result);}
   else if(action=="reset"){targetDailyReached=false;resetHistoryTime=TimeCurrent();maxDrawdownBase=0;CloseAllAndReset(true);result="State harian dan grid direset.";}
   else {success=false;result="Aksi tidak didukung BreakTrend.";}
   RefreshDashboardUI(); PilotAck(commandId,success?"succeeded":"failed",result); Print("MT5 Pilot: ",result);
}
void PilotOnTimer()
{
   if(!EnablePilotRemote||MQLInfoInteger(MQL_TESTER)||EAConnectionToken=="")return; uint now=GetTickCount();
   if(!PilotModeSynced&&now-LastPilotPollAt>=(uint)PilotPollingIntervalMs){LastPilotPollAt=now;PilotPollCommands();}
   if(now-LastPilotTelemetryAt>=(uint)PilotTelemetryIntervalMs){LastPilotTelemetryAt=now;PilotSendTelemetry();}
   if(now-LastPilotPollAt>=(uint)PilotPollingIntervalMs){LastPilotPollAt=now;PilotPollCommands();}
}

//+------------------------------------------------------------------+
//| COUNT UTILITIES                                                  |
//+------------------------------------------------------------------+
bool IsBreakTrendPositionComment(const string comment)
{
   return (StringFind(comment, "BreakTrend Buy") == 0 || StringFind(comment, "BreakTrend Sell") == 0);
}

bool IsManagedBreakTrendPositionSelected()
{
   if(PositionGetString(POSITION_SYMBOL) != _Symbol) return false;
   if((ulong)PositionGetInteger(POSITION_MAGIC) == BT_MagicNumber) return true;
   return IsBreakTrendPositionComment(PositionGetString(POSITION_COMMENT));
}

bool FindLegacyBreakTrendMagic(ulong &legacyMagic)
{
   bool hasCurrentMagicPosition = false;
   bool foundLegacyPosition = false;
   bool ambiguousLegacyMagic = false;
   ulong candidateMagic = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      ulong positionMagic = (ulong)PositionGetInteger(POSITION_MAGIC);
      if(positionMagic == BT_MagicNumber)
      {
         hasCurrentMagicPosition = true;
         continue;
      }
      if(!IsBreakTrendPositionComment(PositionGetString(POSITION_COMMENT))) continue;

      if(!foundLegacyPosition)
      {
         candidateMagic = positionMagic;
         foundLegacyPosition = true;
      }
      else if(candidateMagic != positionMagic)
      {
         ambiguousLegacyMagic = true;
      }
   }

   if(hasCurrentMagicPosition || !foundLegacyPosition || ambiguousLegacyMagic) return false;
   legacyMagic = candidateMagic;
   return true;
}

int GetActivePositionCount()
{
   int count = 0;
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && IsManagedBreakTrendPositionSelected()) count++;
   }
   return count;
}

int GetPendingOrderCount()
{
   int count = 0;
   int total = ArraySize(gridLevels);
   for(int i = 0; i < total; i++)
   {
      if(gridLevels[i].active) count++;
   }
   return count;
}


double NormalizePilotOrderVolume(const double requestedLot)
{
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(requestedLot <= 0.0 || minLot <= 0.0 || maxLot < minLot) return 0.0;

   double volume = MathMax(minLot, MathMin(maxLot, requestedLot));
   if(lotStep > 0.0) volume = MathRound(volume / lotStep) * lotStep;
   volume = NormalizeDouble(MathMax(minLot, MathMin(maxLot, volume)), 8);
   return (volume >= minLot && volume <= maxLot) ? volume : 0.0;
}

bool OpenPilotMarketPosition(const bool isBuy, string &result)
{
   string side = isBuy ? "BUY" : "SELL";
   if(!IsTradingTime())
   {
      result = "Order " + side + " diblokir: di luar jam trading yang diizinkan (waktu server broker).";
      Print("MT5 Pilot: ", result);
      return false;
   }
   double volume = NormalizePilotOrderVolume(BT_StartLot);
   if(volume <= 0.0)
   {
      result = "Order " + side + " gagal: lot awal tidak valid untuk simbol ini.";
      Print("MT5 Pilot: ", result);
      return false;
   }

   string comment = isBuy ? "BreakTrend Buy" : "BreakTrend Sell";
   bool sent = isBuy
      ? trade.Buy(volume, _Symbol, 0.0, 0.0, 0.0, comment)
      : trade.Sell(volume, _Symbol, 0.0, 0.0, 0.0, comment);
   uint retcode = trade.ResultRetcode();
   bool executed = sent && (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_DONE_PARTIAL);
   if(!executed)
   {
      result = StringFormat("Order %s gagal (retcode %u): %s", side, retcode, trade.ResultRetcodeDescription());
      Print("MT5 Pilot: ", result);
      return false;
   }

   hasActivePositionInCycle = true;
   SaveGridState();
   result = StringFormat("Order %s berhasil dibuka dengan lot %s dan masuk ke basket BreakTrend.", side, DoubleToString(volume, 8));
   Print("MT5 Pilot: ", result);
   return true;
}
