//+------------------------------------------------------------------+
//|                                                Martiangle-Pilot.mq5     |
//|                                Copyright 2026, Gemini AI Labs    |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property link      "https://www.mql5.com"
#property version   "1.11"

#include <Trade/Trade.mqh>

enum ENUM_TRADE_MODE { MODE_BELI_JUAL, MODE_BELI_SAJA, MODE_JUAL_SAJA };
enum ENUM_CL_TYPE { CL_NILAI_UANG, CL_PERSEN };
enum ENUM_AFTER_LOGIC { SETELAH_STOP_HARI_INI, SETELAH_LANJUT };
enum ENUM_TS_MODE { MODE_GLOBAL_PER_ARAH, MODE_GLOBAL_SEMUA_ARAH };
enum ENUM_DISPLAY_CURRENCY { MATA_USD, MATA_CENT, MATA_IDR };

const string PilotApiBaseUrl = "https://personal-database.my.id/api/mt5";

input group "== Koneksi MT5 Pilot =="
input bool EnablePilotRemote = true;
input string EAConnectionToken = ""; // Tempel token yang dibuat dashboard. Jangan bagikan.

input group "== Interval Komunikasi MT5 Pilot =="
input int InputPengirimanInfoKePilotMs = 1000;
input int InputPengecekanPerintahPilotMs = 1000;

input group "== Mode Perdagangan =="
input ENUM_TRADE_MODE InputModePerdagangan = MODE_BELI_JUAL;

input group "== Mata Uang Tampilan =="
input ENUM_DISPLAY_CURRENCY InputMataUangTampilan = MATA_IDR;
input double    InputKursUSD_IDR        = 18000.0;

input group "== Identitas Arah Perdagangan =="
input int     InputMagicBeli    = 2864384;
input int     InputMagicJual   = 2864385;

input group "== Pengaturan Lot & Pengganda =="
input double    InputLotAwal         = 0.01;
input double    InputPenggandaLot   = 1.2;
input double    InputLotMaksimal          = 15;
input int       InputLangkahLayer       = 5;
input int       InputJarakGrid        = 500;
input int       InputJarakTrailingPending = 250;

input group "== Pengaman Perdagangan =="

input group "== Penutupan (Stop Loss & Target Harian) =="
input ENUM_CL_TYPE InputJenisBatasRugi   = CL_NILAI_UANG;
input double    InputBatasKerugian    = 10000.0;
input int       InputJedaSetelahSLMenit = 5;
input double    InputTargetHarian = 100000.0;
input ENUM_AFTER_LOGIC InputSetelahTargetTercapai = SETELAH_STOP_HARI_INI;

input group "== Pengaturan Trailing (POIN) =="
input ENUM_TS_MODE InputModeTrailing   = MODE_GLOBAL_SEMUA_ARAH;
input int        InputMulaiTrailingPoin = 1250;
input int        InputKunciProfitPoin    = 1000;
input int        InputLangkahTrailingPoin  = 250;

input group "== Jam Trading (Waktu Server Broker) =="
input bool JamTrading = true;
input string JamMulai = "01:00";
input string JamSelesai = "23:00";

// Runtime values mirrored from the MT5 inputs and optionally updated from the dashboard.
ENUM_TRADE_MODE ModePerdagangan = InputModePerdagangan;
ENUM_DISPLAY_CURRENCY MataUangTampilan = InputMataUangTampilan;
double KursUSD_IDR = InputKursUSD_IDR;
int MagicBeli = InputMagicBeli;
int MagicJual = InputMagicJual;
double LotAwal = InputLotAwal;
double PenggandaLot = InputPenggandaLot;
double LotMaksimal = InputLotMaksimal;
int LangkahLayer = InputLangkahLayer;
int JarakGrid = InputJarakGrid;
int JarakTrailingPending = InputJarakTrailingPending;
ENUM_CL_TYPE JenisBatasRugi = InputJenisBatasRugi;
double BatasKerugian = InputBatasKerugian;
int JedaSetelahSLMenit = InputJedaSetelahSLMenit;
double TargetHarian = InputTargetHarian;
ENUM_AFTER_LOGIC SetelahTargetTercapai = InputSetelahTargetTercapai;
ENUM_TS_MODE ModeTrailing = InputModeTrailing;
int MulaiTrailingPoin = InputMulaiTrailingPoin;
int KunciProfitPoin = InputKunciProfitPoin;
int LangkahTrailingPoin = InputLangkahTrailingPoin;
bool RuntimeJamTrading = true;
bool RuntimeJamConfigValid = true;
string RuntimeJamMulai = "01:00";
string RuntimeJamSelesai = "23:00";
string LastOrderBlockedReason = "";
string LastTradingHoursBlockLogReason = "";

CTrade trade;
double VSL_BuyPrice = 0, VSL_SellPrice = 0;
double MaxCombinedProfitPoints = 0;
double MaxFloatBuy = 0, MaxFloatSell = 0;
double MaxDrawdownBuy = 0, MaxDrawdownSell = 0;
datetime ResetTime = 0, LastDayReset = 0;
bool IsStoppedByTarget = false;
datetime StopLossCooldownUntil = 0;

double PendingTrail_BuyPrice = 0;
double PendingTrail_SellPrice = 0;

string UIPrefix = "DG_";
int CurrentCurrencyMode = 0;
double InpUsdToIdr = 18000.0;
bool isAutoTradingActive = false; // Effective entry permission; user preference is tracked separately.
bool PilotUserSelectedAuto = true;
int PilotAutoSafetyFailureCount = 0;
bool PilotAutoSafetyBlocked = false;
const int PILOT_AUTO_SAFETY_FAILURE_THRESHOLD = 3;
bool PilotModeSynced = false;
uint LastPilotTelemetryAt = 0;
uint LastPilotPollAt = 0;
int PilotTelemetryIntervalMs = 500;
int PilotPollingIntervalMs = 1000;
bool PilotInputIntervalsPending = false;
bool PilotShouldStoreIntervalInputs = false;
int LastPilotLatencyMs = 0;
string InputConfigSnapshot = "";

void CreateDashboard();
void RefreshDashboardUI();
void DeleteTrailingOrders();
void BulkCloseAll();
void BulkCloseDirection(int m);
bool OpenOrder(ENUM_ORDER_TYPE type, double lot, int magic);
void CheckStopLossPerDirection();
bool IsStopLossCooldownActive();
void StartStopLossCooldown();
bool CheckDailyTarget();
void ApplyGlobalTrailingPoints();
void ManageTrailingVisualLines();
void CheckInitialEntry();
bool CheckDirectionReEntry();
void CheckAndLayer();
bool HasOpenPositions();
double CalculateNextLot(double currentLot, double multiplier);
bool IsCentAccount();
bool PilotAutoBalanceAllows(string &reason);
bool PilotTryEnableAuto(string &reason);
bool PilotEnforceAutoBalance();
void PilotSampleAutoSafety();
void PilotApplyServerMode(const string response);
string PilotNumberJson(const double value, const int decimals);
string FormatCurrency(double amount);
void UpdateFloatingStats();
void PilotOnTimer();
void PilotSendTelemetry();
void PilotPollCommands();
int PilotHttp(const string method, const string route, const string body, string &response);
bool PilotAck(const string commandId, const string status, const string message);
string PilotJsonEscape(const string value);
string PilotJsonString(const string json, const string key);
double PilotFloatingProfit();
double PilotDailyProfit();
bool PilotCloseMagic(const int magic, int &closedCount, string &details);
bool PilotCloseProfit(int &closedCount, int &failureCount, string &details);
double PilotJsonNumber(const string json, const string key, const double fallback);
bool PilotJsonBool(const string json, const string key, const bool fallback);
string PilotJsonObject(const string json, const string key);
int PilotNormalizeTelemetryInterval(const int value);
int PilotNormalizePollingInterval(const int value);
string PilotIntervalInputKey();
bool PilotIntervalInputsStored();
bool PilotIntervalInputsChanged();
void PilotRememberIntervalInputs();
bool PilotValidTradingTime(const string value);
bool PilotTradingHoursAllows(string &reason);
bool PilotJsonHasKey(const string json, const string key);
bool PilotJsonBooleanValid(const string json, const string key);
string PilotConfigJson(const bool fromInputs);
string PilotConfigStateFile();
string PilotReadConfigState();
void PilotSaveConfigState();
bool PilotRestoreConfigState();
bool PilotApplyConfig(const string json);

int OnInit() {
   ModePerdagangan = InputModePerdagangan;
   MataUangTampilan = InputMataUangTampilan;
   KursUSD_IDR = InputKursUSD_IDR;
   MagicBeli = InputMagicBeli;
   MagicJual = InputMagicJual;
   PilotTelemetryIntervalMs = PilotNormalizeTelemetryInterval(InputPengirimanInfoKePilotMs);
   PilotPollingIntervalMs = PilotNormalizePollingInterval(InputPengecekanPerintahPilotMs);
   PilotInputIntervalsPending = PilotIntervalInputsChanged();
   PilotShouldStoreIntervalInputs = !PilotIntervalInputsStored() || PilotInputIntervalsPending;
   if(PilotTelemetryIntervalMs != InputPengirimanInfoKePilotMs)
      Print("MT5 Pilot: interval telemetry hanya menerima 500, 1000, atau 2000 ms; memakai 1000 ms.");
   if(PilotPollingIntervalMs != InputPengecekanPerintahPilotMs)
      Print("MT5 Pilot: interval polling hanya menerima 500, 1000, atau 2000 ms; memakai 1000 ms.");
   LotAwal = InputLotAwal;
   PenggandaLot = InputPenggandaLot;
   LotMaksimal = InputLotMaksimal;
   LangkahLayer = InputLangkahLayer;
   JarakGrid = InputJarakGrid;
   JarakTrailingPending = InputJarakTrailingPending;
   JenisBatasRugi = InputJenisBatasRugi;
   BatasKerugian = InputBatasKerugian;
   JedaSetelahSLMenit = InputJedaSetelahSLMenit;
   TargetHarian = InputTargetHarian;
   SetelahTargetTercapai = InputSetelahTargetTercapai;
   ModeTrailing = InputModeTrailing;
   MulaiTrailingPoin = InputMulaiTrailingPoin;
   KunciProfitPoin = InputKunciProfitPoin;
   LangkahTrailingPoin = InputLangkahTrailingPoin;
   RuntimeJamTrading = JamTrading;
   RuntimeJamMulai = JamMulai;
   RuntimeJamSelesai = JamSelesai;
   RuntimeJamConfigValid = !JamTrading || (PilotValidTradingTime(JamMulai) && PilotValidTradingTime(JamSelesai));
   InputConfigSnapshot = PilotConfigJson(true);
   ResetTime = (datetime)SeriesInfoInteger(_Symbol, PERIOD_D1, SERIES_LASTBAR_DATE);
   LastDayReset = ResetTime;
   trade.LogLevel(LOG_LEVEL_NO);

   if(MataUangTampilan == MATA_CENT) CurrentCurrencyMode = 1;
   else if(MataUangTampilan == MATA_IDR) CurrentCurrencyMode = 2;
   else CurrentCurrencyMode = 0;

   InpUsdToIdr = KursUSD_IDR;

   PilotUserSelectedAuto = !EnablePilotRemote;
   isAutoTradingActive = false; // Remote stays gated until server mode is read.
   PilotModeSynced = !EnablePilotRemote;
   if(isAutoTradingActive) {
      string autoBlockReason = "";
      if(!PilotAutoBalanceAllows(autoBlockReason)) {
         isAutoTradingActive = false;
         Print("MT5 Pilot: AUTO lokal diblokir. ", autoBlockReason);
      }
   }
   CreateDashboard();
   PilotRestoreConfigState();
   if(EnablePilotRemote && !MQLInfoInteger(MQL_TESTER)) EventSetMillisecondTimer(250);
   if(EnablePilotRemote && EAConnectionToken == "")
      Print("Martiangle Pilot: isi EAConnectionToken dari dashboard dan izinkan https://personal-database.my.id di Options > Expert Advisors agar telemetri aktif.");
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason) {
   EventKillTimer();
   ObjectsDeleteAll(0, UIPrefix);
   DeleteTrailingOrders();
   ObjectDelete(0, UIPrefix + "LineBuyTS");
   ObjectDelete(0, UIPrefix + "LineSellTS");
   ObjectDelete(0, UIPrefix + "LinePendingBuy");
   ObjectDelete(0, UIPrefix + "LinePendingSell");
}

bool IsCentAccount() {
   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   string symbol = _Symbol;

   if(StringFind(accCurrency, "IDC") >= 0 ||
      StringFind(accCurrency, "USC") >= 0 ||
      StringFind(accCurrency, "Cent") >= 0 ||
      StringFind(accCurrency, "cent") >= 0 ||
      StringFind(symbol, ".sc") >= 0) {
      return true;
   }
   return false;
}


string FormatNumberId(double amount, int decimalPlaces) {
   long scale = 1;
   for(int i = 0; i < decimalPlaces; i++) scale *= 10;

   long roundedAmount = (long)MathRound(MathAbs(amount) * scale);
   long wholePart = roundedAmount / scale;
   long fractionPart = roundedAmount % scale;
   string wholeText = StringFormat("%I64d", wholePart);
   string groupedText = "";
   int wholeLength = StringLen(wholeText);
   for(int i = 0; i < wholeLength; i++) {
      if(i > 0 && (wholeLength - i) % 3 == 0) groupedText += ".";
      groupedText += StringSubstr(wholeText, i, 1);
   }

   string result = (amount < 0.0 ? "-" : "") + groupedText;
   if(decimalPlaces > 0) {
      string fractionText = StringFormat("%I64d", fractionPart);
      while(StringLen(fractionText) < decimalPlaces) fractionText = "0" + fractionText;
      result += "," + fractionText;
   }
   return result;
}

string FormatCurrency(double amount) {
   double usdAmount = IsCentAccount() ? (amount / 100.0) : amount;

   if(CurrentCurrencyMode == 1) {
      return FormatNumberId(usdAmount * 100.0, 2) + " USC";
   } else if(CurrentCurrencyMode == 2) {
      return FormatNumberId(usdAmount * InpUsdToIdr, 0) + " IDR";
   } else {
      return FormatNumberId(usdAmount, 2) + " USD";
   }
}

bool PilotAutoBalanceAllows(string &reason) {
   reason = "";
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   StringToUpper(currency);
   bool currencyIsIdrCent = currency == "IDC" || (currency == "IDR" && IsCentAccount());
   bool currencyIsCent = currencyIsIdrCent || StringFind(currency, "USC") >= 0 || StringFind(currency, "CENT") >= 0;
   if(currency == "USD" && IsCentAccount()) {
      reason = "metadata akun cent tidak cocok dengan mata uang USD; pengaman AUTO menolak aktivasi.";
      return false;
   }
   if(!currencyIsCent && currency != "USD") {
      reason = StringFormat("mata uang akun %s belum didukung; pengaman AUTO hanya dapat memastikan USD, USC, atau IDC.", currency);
      return false;
   }
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(!MathIsValidNumber(balance) || !MathIsValidNumber(equity) || balance <= 0.0 || equity <= 0.0) {
      reason = "saldo/equity tidak valid; entry AUTO ditahan.";
      return false;
   }
   return true;
}

string PilotNumberJson(const double value, const int decimals) {
   return MathIsValidNumber(value) ? DoubleToString(value, decimals) : "0";
}

void PilotUpdateEffectiveMode() {
   string reason = "";
   isAutoTradingActive = PilotUserSelectedAuto && !PilotAutoSafetyBlocked && !IsStoppedByTarget && PilotAutoBalanceAllows(reason);
}

void PilotSampleAutoSafety() {
   string reason = "";
   if(PilotAutoBalanceAllows(reason)) {
      PilotAutoSafetyFailureCount = 0;
      PilotAutoSafetyBlocked = false;
   } else {
      PilotAutoSafetyFailureCount++;
      if(PilotAutoSafetyFailureCount >= PILOT_AUTO_SAFETY_FAILURE_THRESHOLD) {
         PilotAutoSafetyBlocked = true;
         if(!HasOpenPositions()) DeleteTrailingOrders();
      }
   }
   PilotUpdateEffectiveMode();
}

void PilotApplyServerMode(const string response) {
   string mode = PilotJsonString(response, "eaMode");
   string status = PilotJsonString(response, "autoSafetyStatus");
   int failures = (int)PilotJsonNumber(response, "autoSafetyFailureCount", PilotAutoSafetyFailureCount);
   if(mode == "auto" || mode == "manual") PilotUserSelectedAuto = (mode == "auto");
   if(failures >= 0) PilotAutoSafetyFailureCount = failures;
   if(status == "healthy") PilotAutoSafetyBlocked = false;
   else if(status == "blocked") PilotAutoSafetyBlocked = true;
   PilotUpdateEffectiveMode();
}

bool PilotTryEnableAuto(string &reason) {
   PilotUserSelectedAuto = true;
   PilotModeSynced = true;
   PilotUpdateEffectiveMode();
   if(!isAutoTradingActive) {
      if(IsStoppedByTarget) reason = "AUTO dipilih, tetapi target harian tercapai.";
      else if(PilotAutoSafetyBlocked) reason = "AUTO dipilih tetapi dikunci pengaman; menunggu sampel sehat.";
      else PilotAutoBalanceAllows(reason);
      return true;
   }
   reason = "";
   return true;
}

bool PilotEnforceAutoBalance() {
   bool wasActive = isAutoTradingActive;
   PilotUpdateEffectiveMode();
   return isAutoTradingActive;
}

void CreateUIButton(string name, string text, int x, int y, int xSize, int ySize, color bgColor, color txtColor=clrWhite, int fontSize=9) {
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) {
      ObjectCreate(0, fullName, OBJ_BUTTON, 0, 0, 0);
   }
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

void CreateUILabel(string name, string text, int x, int y, color txtColor, int fontSize=10, bool bold=false) {
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) {
      ObjectCreate(0, fullName, OBJ_LABEL, 0, 0, 0);
   }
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
   }
   ObjectSetInteger(0, bgName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, 250);
   ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, 15);
   ObjectSetInteger(0, bgName, OBJPROP_XSIZE, 310);
   ObjectSetInteger(0, bgName, OBJPROP_YSIZE, 335);
   ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, clrBlack);
   ObjectSetInteger(0, bgName, OBJPROP_COLOR, clrDarkGray);
   ObjectSetInteger(0, bgName, OBJPROP_STATE, false);
   ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, bgName, OBJPROP_TEXT, "");
   ObjectSetInteger(0, bgName, OBJPROP_BACK, false);

   CreateUILabel("Header", "*****Martiagle*****", 240, 16, clrLime, 22, true);

   CreateUIButton("BtnManual", "MANUAL", 240, 50, 105, 22, (!PilotUserSelectedAuto ? clrLime : clrGray), clrWhite, 11);
   CreateUIButton("BtnAuto", "AUTO", 115, 50, 105, 22, (PilotUserSelectedAuto ? clrLime : clrGray), clrWhite, 11);

   CreateUIButton("BtnSell", "SELL", 240, 76, 105, 25, clrRed, clrWhite, 12);
   CreateUIButton("BtnBuy", "BUY", 115, 76, 105, 25, clrBlue, clrWhite, 12);

   CreateUIButton("BtnCloseSell", "CLOSE SELL", 240, 104, 105, 22, C'150,0,0', clrWhite, 10);
   CreateUIButton("BtnCloseBuy", "CLOSE BUY", 115, 104, 105, 22, C'0,0,150', clrWhite, 10);

   CreateUIButton("BtnCloseProfit", "CLOSE PROFIT", 240, 130, 105, 26, C'0,120,0', clrWhite, 10);
   CreateUIButton("BtnCloseAll", "CLOSE ALL", 115, 130, 105, 26, C'0,120,0', clrWhite, 12);

   CreateUIButton("BtnUsd", "USD", 240, 160, 68, 22, clrLime, clrBlack, 12);
   CreateUIButton("BtnIdr", "IDR", 160, 160, 68, 22, clrGray, clrWhite, 12);
   CreateUIButton("BtnCent", "CENT", 80, 160, 68, 22, clrGray, clrWhite, 12);
   CreateUILabel("BasketSLSet", "Basket SL Set: 0", 235, 188, clrYellow, 10, true);
   CreateUILabel("DailyTargetSet", "Daily Target Set: 0", 235, 204, clrLime, 10, true);
   CreateUILabel("MaxFloatBuy", "Max Float Buy: 0", 235, 220, clrLightSkyBlue, 11, true);
   CreateUILabel("MaxFloatSell", "Max Float Sell: 0", 235, 236, clrLightSkyBlue, 11, true);
   CreateUILabel("Running", "Running: 0", 235, 256, clrLime, 12, true);
   CreateUILabel("Profit", "Profit: 0", 235, 276, clrLime, 16, true);
   CreateUILabel("Status", "Status: ACTIVE", 235, 296, clrWhite, 10, true);

   CreateUIButton("BtnReset", "RESET ALL", 230, 316, 220, 24, clrBlue, clrWhite, 14);

   UpdateCurrencyButtonsUI();
}

void RefreshDashboardUI() {
   if(ObjectFind(0, UIPrefix + "BgPanel") < 0) {
      CreateDashboard();
   }

   UpdateCurrencyButtonsUI();   string slText = "";
   if(JenisBatasRugi == CL_NILAI_UANG) slText = "Basket SL Set: -" + FormatCurrency(BatasKerugian);
   else slText = StringFormat("Basket SL Set: -%.1f%%", BatasKerugian);

   string dtText = "Daily Target Set: " + FormatCurrency(TargetHarian);

   ObjectSetString(0, UIPrefix + "BasketSLSet", OBJPROP_TEXT, slText);   ObjectSetString(0, UIPrefix + "DailyTargetSet", OBJPROP_TEXT, dtText);

   // Update current floating statistics and historical peak floating values.
   UpdateFloatingStats();

   double hProf = 0;
   if(HistorySelect(ResetTime, TimeCurrent())) {
      for(int i=HistoryDealsTotal()-1; i>=0; i--) {
         ulong t = HistoryDealGetTicket(i);
         if(t == 0) continue;
         if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
         int m = (int)HistoryDealGetInteger(t, DEAL_MAGIC);
         if(m != MagicBeli && m != MagicJual) continue;
         hProf += HistoryDealGetDouble(t, DEAL_PROFIT) +
                  HistoryDealGetDouble(t, DEAL_COMMISSION) +
                  HistoryDealGetDouble(t, DEAL_SWAP);
      }
   }

   double runningFloat = 0.0;
   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int m = (int)PositionGetInteger(POSITION_MAGIC);
      if(m == MagicBeli || m == MagicJual)
         runningFloat += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }

   ObjectSetString(0, UIPrefix + "MaxFloatBuy", OBJPROP_TEXT,
                   "Max Float Buy: " + FormatCurrency(MaxFloatBuy));
   ObjectSetString(0, UIPrefix + "MaxFloatSell", OBJPROP_TEXT,
                   "Max Float Sell: " + FormatCurrency(MaxFloatSell));
   ObjectSetString(0, UIPrefix + "Running", OBJPROP_TEXT,
                   "Running: " + FormatCurrency(runningFloat));
   ObjectSetInteger(0, UIPrefix + "Running", OBJPROP_COLOR,
                    (runningFloat >= 0 ? clrLime : clrYellow));

   ObjectSetString(0, UIPrefix + "Profit", OBJPROP_TEXT,
                   "Profit: " + FormatCurrency(hProf));
   ObjectSetInteger(0, UIPrefix + "Profit", OBJPROP_COLOR,
                    (hProf >= 0 ? clrLime : clrRed));

   string statusText = "Status: ACTIVE";
   if(IsStoppedByTarget) statusText = "Status: TARGET HIT";
   else if(IsStopLossCooldownActive()) statusText = "Status: SL COOLDOWN";
   else if(ModeTrailing == MODE_GLOBAL_PER_ARAH && (VSL_BuyPrice > 0 || VSL_SellPrice > 0)) statusText = "Status: TS PER ARAH";
   else if(ModeTrailing == MODE_GLOBAL_SEMUA_ARAH && MaxCombinedProfitPoints > 0) statusText = StringFormat("Status: TS ALL (%.0f Pts)", MaxCombinedProfitPoints);
   string safetyReason = "";
   if(!IsStoppedByTarget && PilotAutoSafetyBlocked) statusText = "Status: AUTO SAFETY LOCKED (" + IntegerToString(PilotAutoSafetyFailureCount) + "/3)";
   else if(!IsStoppedByTarget && PilotAutoSafetyFailureCount > 0) statusText = "Status: AUTO CHECK (" + IntegerToString(PilotAutoSafetyFailureCount) + "/3)";
   else if(!IsStoppedByTarget && !PilotUserSelectedAuto) statusText = "Status: MANUAL / PAUSED";
   else if(!IsStoppedByTarget && PilotUserSelectedAuto && !PilotAutoBalanceAllows(safetyReason)) statusText = "Status: WAITING FOR VALID BALANCE";

   ObjectSetString(0, UIPrefix + "Status", OBJPROP_TEXT, statusText);

   ObjectSetInteger(0, UIPrefix + "BtnAuto", OBJPROP_BGCOLOR, (PilotUserSelectedAuto ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnManual", OBJPROP_BGCOLOR, (!PilotUserSelectedAuto ? clrLime : clrGray));
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam) {
   if(id == CHARTEVENT_OBJECT_CLICK) {
      if(sparam == UIPrefix + "BtnReset") {
         // Reset TOTAL state: clear target lock, restart the daily calculation
         // from the moment RESET is pressed, and clear all trailing state.
         IsStoppedByTarget = false;
         StopLossCooldownUntil = 0;
         ResetTime = TimeCurrent();
         LastDayReset = (datetime)SeriesInfoInteger(_Symbol, PERIOD_D1, SERIES_LASTBAR_DATE);

         MaxFloatBuy = 0;
         MaxFloatSell = 0;
         MaxCombinedProfitPoints = 0;
         VSL_BuyPrice = 0;
         VSL_SellPrice = 0;
         PendingTrail_BuyPrice = 0;
         PendingTrail_SellPrice = 0;

         DeleteTrailingOrders();
         ObjectDelete(0, UIPrefix + "LineBuyTS");
         ObjectDelete(0, UIPrefix + "LineSellTS");
         ObjectDelete(0, UIPrefix + "LinePendingBuy");
         ObjectDelete(0, UIPrefix + "LinePendingSell");

         ObjectSetInteger(0, UIPrefix + "BtnReset", OBJPROP_STATE, false);

         // If AUTO is active and trading time is valid, start a new cycle immediately.
         // The existing entry/layer logic is reused unchanged.
         if(isAutoTradingActive) {
            // Start only the initial basket here. Layering starts on the next tick
            // after the newly opened positions are established.
            CheckInitialEntry();
         }
      }
      else if(sparam == UIPrefix + "BtnCloseAll") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         BulkCloseAll();
         ObjectSetInteger(0, UIPrefix + "BtnCloseAll", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnCloseProfit") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         int closedCount = 0, failureCount = 0;
         string details = "";
         bool success = PilotCloseProfit(closedCount, failureCount, details);
         Print("Martiangle: ", details);
         if(!success) Print("Martiangle: CLOSE PROFIT selesai dengan kegagalan; periksa log tiket.");
         ObjectSetInteger(0, UIPrefix + "BtnCloseProfit", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnCloseBuy") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         BulkCloseDirection(MagicBeli);
         ObjectSetInteger(0, UIPrefix + "BtnCloseBuy", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnCloseSell") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         BulkCloseDirection(MagicJual);
         ObjectSetInteger(0, UIPrefix + "BtnCloseSell", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnBuy") {
         OpenOrder(ORDER_TYPE_BUY, LotAwal, MagicBeli);
         ObjectSetInteger(0, UIPrefix + "BtnBuy", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnSell") {
         OpenOrder(ORDER_TYPE_SELL, LotAwal, MagicJual);
         ObjectSetInteger(0, UIPrefix + "BtnSell", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnAuto") {
         string reason = "";
         if(!PilotTryEnableAuto(reason))
            Print("MT5 Pilot: AUTO lokal ditolak. ", reason);
         ObjectSetInteger(0, UIPrefix + "BtnAuto", OBJPROP_STATE, false);
      }
      else if(sparam == UIPrefix + "BtnManual") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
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

void OnTimer() {
   PilotOnTimer();
}

void PilotOnTimer() {
   if(!EnablePilotRemote || MQLInfoInteger(MQL_TESTER) || EAConnectionToken == "") return;
   PilotEnforceAutoBalance();
   uint now = GetTickCount();
   bool pollAttempted = false;
   // On startup/re-init, read the server's last acknowledged mode before the first telemetry.
   if(!PilotModeSynced) {
      if(now - LastPilotPollAt >= (uint)PilotPollingIntervalMs) {
         LastPilotPollAt = now;
         PilotPollCommands();
         pollAttempted = true;
      }
      if(!PilotModeSynced) return;
      now = GetTickCount();
   }
   // Prioritize fresh card metrics when both requests are due. WebRequest is synchronous.
   if(now - LastPilotTelemetryAt >= (uint)PilotTelemetryIntervalMs) {
      LastPilotTelemetryAt = now;
      PilotSendTelemetry();
   }
   now = GetTickCount();
   if(!pollAttempted && now - LastPilotPollAt >= (uint)PilotPollingIntervalMs) {
      LastPilotPollAt = now;
      PilotPollCommands();
   }
}

string PilotJsonEscape(const string value) {
   string out = "";
   for(int i = 0; i < StringLen(value); i++) {
      ushort c = (ushort)StringGetCharacter(value, i);
      if(c == 34) out += "\\\"";
      else if(c == 92) out += "\\\\";
      else if(c == 10) out += "\\n";
      else if(c == 13) out += "\\r";
      else if(c == 9) out += "\\t";
      else if(c >= 32) out += ShortToString(c);
   }
   return out;
}

int PilotHttp(const string method, const string route, const string body, string &response) {
   if(StringLen(EAConnectionToken) < 40) return -1;
   char data[];
   if(body != "") {
      int copied = StringToCharArray(body, data, 0, WHOLE_ARRAY, CP_UTF8);
      if(copied > 0) ArrayResize(data, copied - 1); // Exclude the terminating NUL.
   }
   char result[];
   string resultHeaders;
   string headers = "Content-Type: application/json\r\nAuthorization: Bearer " + EAConnectionToken + "\r\n";
   string apiBase = PilotApiBaseUrl;
   while(StringLen(apiBase) > 0 && StringGetCharacter(apiBase, StringLen(apiBase) - 1) == 47)
      apiBase = StringSubstr(apiBase, 0, StringLen(apiBase) - 1);
   ResetLastError();
   int code = WebRequest(method, apiBase + route, headers, 3000, data, result, resultHeaders);
   response = CharArrayToString(result, 0, -1, CP_UTF8);
   if(code < 0) {
      int err = GetLastError();
      if(err != 4014) PrintFormat("MT5 Pilot: WebRequest gagal, error=%d. Izinkan domain HTTPS Manus di Options > Expert Advisors.", err);
   }
   return code;
}

string PilotJsonString(const string json, const string key) {
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return "";
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return "";
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9 || StringGetCharacter(json, p) == 10 || StringGetCharacter(json, p) == 13)) p++;
   if(p >= StringLen(json) || StringGetCharacter(json, p) != 34) return "";
   p++;
   string value = "";
   bool escaped = false;
   for(int i = p; i < StringLen(json); i++) {
      ushort c = (ushort)StringGetCharacter(json, i);
      if(escaped) {
         if(c == 34 || c == 92 || c == 47) value += ShortToString(c);
         else if(c == 110) value += "\n";
         else if(c == 114) value += "\r";
         else if(c == 116) value += "\t";
         escaped = false;
      } else if(c == 92) escaped = true;
      else if(c == 34) return value;
      else value += ShortToString(c);
   }
   return "";
}

double PilotJsonNumber(const string json, const string key, const double fallback) {
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return fallback;
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return fallback;
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9)) p++;
   int end = StringFind(json, ",", p);
   if(end < 0) end = StringFind(json, "}", p);
   if(end < 0) return fallback;
   return StringToDouble(StringSubstr(json, p, end - p));
}

bool PilotJsonBool(const string json, const string key, const bool fallback) {
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return fallback;
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return fallback;
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9)) p++;
   return StringSubstr(json, p, 4) == "true";
}

bool PilotJsonHasKey(const string json, const string key) {
   return StringFind(json, "\"" + key + "\"") >= 0;
}

bool PilotJsonBooleanValid(const string json, const string key) {
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return false;
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return false;
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9 || StringGetCharacter(json, p) == 10 || StringGetCharacter(json, p) == 13)) p++;
   string value = StringSubstr(json, p, 5);
   if(StringSubstr(value, 0, 4) == "true") p += 4;
   else if(value == "false") p += 5;
   else return false;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9 || StringGetCharacter(json, p) == 10 || StringGetCharacter(json, p) == 13)) p++;
   return p >= StringLen(json) || StringGetCharacter(json, p) == 44 || StringGetCharacter(json, p) == 125;
}

bool PilotValidTradingTime(const string value) {
   if(StringLen(value) != 5 || StringGetCharacter(value, 2) != 58) return false;
   for(int i = 0; i < 5; i++) {
      if(i == 2) continue;
      ushort c = (ushort)StringGetCharacter(value, i);
      if(c < 48 || c > 57) return false;
   }
   int hour = (int)StringToInteger(StringSubstr(value, 0, 2));
   int minute = (int)StringToInteger(StringSubstr(value, 3, 2));
   return hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59;
}

bool PilotTradingHoursAllows(string &reason) {
   reason = "";
   if(!RuntimeJamConfigValid) {
      reason = "Trading hours blocked: invalid trading-hours configuration; provide valid JamMulai/JamSelesai and JamTrading JSON boolean.";
      return false;
   }
   if(!RuntimeJamTrading) return true;
   if(!PilotValidTradingTime(RuntimeJamMulai) || !PilotValidTradingTime(RuntimeJamSelesai)) {
      reason = "Trading hours blocked: invalid JamMulai/JamSelesai; expected HH:MM (00:00-23:59).";
      return false;
   }
   int startMinutes = (int)StringToInteger(StringSubstr(RuntimeJamMulai, 0, 2)) * 60 + (int)StringToInteger(StringSubstr(RuntimeJamMulai, 3, 2));
   int endMinutes = (int)StringToInteger(StringSubstr(RuntimeJamSelesai, 0, 2)) * 60 + (int)StringToInteger(StringSubstr(RuntimeJamSelesai, 3, 2));
   if(startMinutes == endMinutes) return true;

   MqlDateTime serverTime;
   datetime now = TimeCurrent();
   if(now <= 0 || !TimeToStruct(now, serverTime)) {
      reason = "Trading hours blocked: broker/server time is unavailable.";
      return false;
   }
   int currentMinutes = serverTime.hour * 60 + serverTime.min;
   bool allowed = (startMinutes < endMinutes)
      ? (currentMinutes >= startMinutes && currentMinutes < endMinutes)
      : (currentMinutes >= startMinutes || currentMinutes < endMinutes);
   if(!allowed)
      reason = StringFormat("Trading hours blocked: broker time %02d:%02d is outside %s-%s (start inclusive, end exclusive).", serverTime.hour, serverTime.min, RuntimeJamMulai, RuntimeJamSelesai);
   return allowed;
}

string PilotJsonObject(const string json, const string key) {
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return "";
   p = StringFind(json, "{", p + StringLen(needle));
   if(p < 0) return "";
   int end = StringFind(json, "}", p);
   if(end < 0) return "";
   return StringSubstr(json, p, end - p + 1);
}

string PilotConfigJson(const bool fromInputs) {
   return "{\"ModePerdagangan\":" + IntegerToString(fromInputs ? (int)InputModePerdagangan : (int)ModePerdagangan) +
      ",\"MataUangTampilan\":" + IntegerToString(fromInputs ? (int)InputMataUangTampilan : (int)MataUangTampilan) +
      ",\"KursUSD_IDR\":" + DoubleToString(fromInputs ? InputKursUSD_IDR : KursUSD_IDR, 8) +
      ",\"MagicBeli\":" + IntegerToString(fromInputs ? InputMagicBeli : MagicBeli) +
      ",\"MagicJual\":" + IntegerToString(fromInputs ? InputMagicJual : MagicJual) +
      ",\"LotAwal\":" + DoubleToString(fromInputs ? InputLotAwal : LotAwal, 8) +
      ",\"PenggandaLot\":" + DoubleToString(fromInputs ? InputPenggandaLot : PenggandaLot, 8) +
      ",\"LotMaksimal\":" + DoubleToString(fromInputs ? InputLotMaksimal : LotMaksimal, 8) +
      ",\"LangkahLayer\":" + IntegerToString(fromInputs ? InputLangkahLayer : LangkahLayer) +
      ",\"JarakGrid\":" + IntegerToString(fromInputs ? InputJarakGrid : JarakGrid) +
      ",\"JarakTrailingPending\":" + IntegerToString(fromInputs ? InputJarakTrailingPending : JarakTrailingPending) +
      ",\"JenisBatasRugi\":" + IntegerToString(fromInputs ? (int)InputJenisBatasRugi : (int)JenisBatasRugi) +
      ",\"BatasKerugian\":" + DoubleToString(fromInputs ? InputBatasKerugian : BatasKerugian, 8) +
      ",\"JedaSetelahSLMenit\":" + IntegerToString(fromInputs ? InputJedaSetelahSLMenit : JedaSetelahSLMenit) +
      ",\"TargetHarian\":" + DoubleToString(fromInputs ? InputTargetHarian : TargetHarian, 8) +
      ",\"SetelahTargetTercapai\":" + IntegerToString(fromInputs ? (int)InputSetelahTargetTercapai : (int)SetelahTargetTercapai) +
      ",\"ModeTrailing\":" + IntegerToString(fromInputs ? (int)InputModeTrailing : (int)ModeTrailing) +
      ",\"MulaiTrailingPoin\":" + IntegerToString(fromInputs ? InputMulaiTrailingPoin : MulaiTrailingPoin) +
      ",\"KunciProfitPoin\":" + IntegerToString(fromInputs ? InputKunciProfitPoin : KunciProfitPoin) +
      ",\"LangkahTrailingPoin\":" + IntegerToString(fromInputs ? InputLangkahTrailingPoin : LangkahTrailingPoin) +
      ",\"JamTrading\":" + ((fromInputs ? JamTrading : RuntimeJamTrading) ? "true" : "false") +
      ",\"JamMulai\":\"" + PilotJsonEscape(fromInputs ? JamMulai : RuntimeJamMulai) + "\"" +
      ",\"JamSelesai\":\"" + PilotJsonEscape(fromInputs ? JamSelesai : RuntimeJamSelesai) + "\"" +
      "}";
}

string PilotConfigStateFile() {
   string tokenSuffix = StringSubstr(EAConnectionToken, MathMax(0, StringLen(EAConnectionToken) - 8));
   if(tokenSuffix == "") tokenSuffix = "LOCAL";
   return "MT5Pilot_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + tokenSuffix + ".json";
}

string PilotReadConfigState() {
   int handle = FileOpen(PilotConfigStateFile(), FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(handle == INVALID_HANDLE) return "";
   string state = FileReadString(handle);
   FileClose(handle);
   return state;
}

void PilotSaveConfigState() {
   if(!EnablePilotRemote || EAConnectionToken == "" || InputConfigSnapshot == "" || MQLInfoInteger(MQL_TESTER)) return;
   int handle = FileOpen(PilotConfigStateFile(), FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(handle == INVALID_HANDLE) {
      Print("MT5 Pilot: konfigurasi tidak dapat disimpan ke Common Files terminal.");
      return;
   }
   FileWriteString(handle, "{\"inputs\":" + InputConfigSnapshot + ",\"active\":" + PilotConfigJson(false) + "}");
   FileFlush(handle);
   FileClose(handle);
}

bool PilotRestoreConfigState() {
   if(!EnablePilotRemote || EAConnectionToken == "" || MQLInfoInteger(MQL_TESTER)) return false;
   string state = PilotReadConfigState();
   string savedInputs = PilotJsonObject(state, "inputs");
   string savedActive = PilotJsonObject(state, "active");
   if(savedInputs == "" || savedActive == "") {
      PilotSaveConfigState();
      return false;
   }

   PilotApplyConfig(savedActive);
   if(PilotJsonNumber(savedInputs, "ModePerdagangan", -1) != (int)InputModePerdagangan) ModePerdagangan = InputModePerdagangan;
   if(PilotJsonNumber(savedInputs, "MataUangTampilan", -1) != (int)InputMataUangTampilan) MataUangTampilan = InputMataUangTampilan;
   if(PilotJsonNumber(savedInputs, "KursUSD_IDR", -1) != InputKursUSD_IDR) KursUSD_IDR = InputKursUSD_IDR;
   if(PilotJsonNumber(savedInputs, "MagicBeli", -1) != InputMagicBeli) MagicBeli = InputMagicBeli;
   if(PilotJsonNumber(savedInputs, "MagicJual", -1) != InputMagicJual) MagicJual = InputMagicJual;
   if(PilotJsonNumber(savedInputs, "LotAwal", -1) != InputLotAwal) LotAwal = InputLotAwal;
   if(PilotJsonNumber(savedInputs, "PenggandaLot", -1) != InputPenggandaLot) PenggandaLot = InputPenggandaLot;
   if(PilotJsonNumber(savedInputs, "LotMaksimal", -1) != InputLotMaksimal) LotMaksimal = InputLotMaksimal;
   if(PilotJsonNumber(savedInputs, "LangkahLayer", -1) != InputLangkahLayer) LangkahLayer = InputLangkahLayer;
   if(PilotJsonNumber(savedInputs, "JarakGrid", -1) != InputJarakGrid) JarakGrid = InputJarakGrid;
   if(PilotJsonNumber(savedInputs, "JarakTrailingPending", -1) != InputJarakTrailingPending) JarakTrailingPending = InputJarakTrailingPending;
   if(PilotJsonNumber(savedInputs, "JenisBatasRugi", -1) != (int)InputJenisBatasRugi) JenisBatasRugi = InputJenisBatasRugi;
   if(PilotJsonNumber(savedInputs, "BatasKerugian", -1) != InputBatasKerugian) BatasKerugian = InputBatasKerugian;
   if(PilotJsonNumber(savedInputs, "JedaSetelahSLMenit", -1) != InputJedaSetelahSLMenit) JedaSetelahSLMenit = InputJedaSetelahSLMenit;
   if(PilotJsonNumber(savedInputs, "TargetHarian", -1) != InputTargetHarian) TargetHarian = InputTargetHarian;
   if(PilotJsonNumber(savedInputs, "SetelahTargetTercapai", -1) != (int)InputSetelahTargetTercapai) SetelahTargetTercapai = InputSetelahTargetTercapai;
   if(PilotJsonNumber(savedInputs, "ModeTrailing", -1) != (int)InputModeTrailing) ModeTrailing = InputModeTrailing;
   if(PilotJsonNumber(savedInputs, "MulaiTrailingPoin", -1) != InputMulaiTrailingPoin) MulaiTrailingPoin = InputMulaiTrailingPoin;
   if(PilotJsonNumber(savedInputs, "KunciProfitPoin", -1) != InputKunciProfitPoin) KunciProfitPoin = InputKunciProfitPoin;
   if(PilotJsonNumber(savedInputs, "LangkahTrailingPoin", -1) != InputLangkahTrailingPoin) LangkahTrailingPoin = InputLangkahTrailingPoin;
   if(PilotJsonHasKey(savedInputs, "JamTrading") && PilotJsonBooleanValid(savedInputs, "JamTrading") && PilotJsonBool(savedInputs, "JamTrading", RuntimeJamTrading) != JamTrading) RuntimeJamTrading = JamTrading;
   if(PilotJsonHasKey(savedInputs, "JamMulai") && PilotValidTradingTime(PilotJsonString(savedInputs, "JamMulai")) && PilotJsonString(savedInputs, "JamMulai") != JamMulai) RuntimeJamMulai = JamMulai;
   if(PilotJsonHasKey(savedInputs, "JamSelesai") && PilotValidTradingTime(PilotJsonString(savedInputs, "JamSelesai")) && PilotJsonString(savedInputs, "JamSelesai") != JamSelesai) RuntimeJamSelesai = JamSelesai;
   if(MataUangTampilan == MATA_CENT) CurrentCurrencyMode = 1;
   else if(MataUangTampilan == MATA_IDR) CurrentCurrencyMode = 2;
   else CurrentCurrencyMode = 0;
   InpUsdToIdr = KursUSD_IDR;
   RefreshDashboardUI();
   PilotSaveConfigState();
   return true;
}

bool PilotApplyConfig(const string json) {
   bool nextJamTrading = RuntimeJamTrading;
   string nextJamMulai = RuntimeJamMulai;
   string nextJamSelesai = RuntimeJamSelesai;
   bool hasJamSetting = PilotJsonHasKey(json, "JamTrading") || PilotJsonHasKey(json, "JamMulai") || PilotJsonHasKey(json, "JamSelesai");
   if(PilotJsonHasKey(json, "JamTrading")) {
      if(!PilotJsonBooleanValid(json, "JamTrading")) {
         RuntimeJamConfigValid = false;
         return false;
      }
      nextJamTrading = PilotJsonBool(json, "JamTrading", RuntimeJamTrading);
   }
   if(PilotJsonHasKey(json, "JamMulai")) {
      nextJamMulai = PilotJsonString(json, "JamMulai");
      if(!PilotValidTradingTime(nextJamMulai)) {
         RuntimeJamConfigValid = false;
         return false;
      }
   }
   if(PilotJsonHasKey(json, "JamSelesai")) {
      nextJamSelesai = PilotJsonString(json, "JamSelesai");
      if(!PilotValidTradingTime(nextJamSelesai)) {
         RuntimeJamConfigValid = false;
         return false;
      }
   }
   RuntimeJamTrading = nextJamTrading;
   RuntimeJamMulai = nextJamMulai;
   RuntimeJamSelesai = nextJamSelesai;
   if(hasJamSetting) RuntimeJamConfigValid = true;
   ModePerdagangan = (ENUM_TRADE_MODE)PilotJsonNumber(json, "ModePerdagangan", ModePerdagangan);
   MataUangTampilan = (ENUM_DISPLAY_CURRENCY)PilotJsonNumber(json, "MataUangTampilan", MataUangTampilan);
   KursUSD_IDR = PilotJsonNumber(json, "KursUSD_IDR", KursUSD_IDR);
   MagicBeli = (int)PilotJsonNumber(json, "MagicBeli", MagicBeli);
   MagicJual = (int)PilotJsonNumber(json, "MagicJual", MagicJual);
   LotAwal = PilotJsonNumber(json, "LotAwal", LotAwal);
   PenggandaLot = PilotJsonNumber(json, "PenggandaLot", PenggandaLot);
   LotMaksimal = PilotJsonNumber(json, "LotMaksimal", LotMaksimal);
   LangkahLayer = (int)PilotJsonNumber(json, "LangkahLayer", LangkahLayer);
   JarakGrid = (int)PilotJsonNumber(json, "JarakGrid", JarakGrid);
   JarakTrailingPending = (int)PilotJsonNumber(json, "JarakTrailingPending", JarakTrailingPending);
   JenisBatasRugi = (ENUM_CL_TYPE)PilotJsonNumber(json, "JenisBatasRugi", JenisBatasRugi);
   BatasKerugian = PilotJsonNumber(json, "BatasKerugian", BatasKerugian);
   JedaSetelahSLMenit = (int)PilotJsonNumber(json, "JedaSetelahSLMenit", JedaSetelahSLMenit);
   if(JedaSetelahSLMenit < 0) JedaSetelahSLMenit = 0;
   TargetHarian = PilotJsonNumber(json, "TargetHarian", TargetHarian);
   SetelahTargetTercapai = (ENUM_AFTER_LOGIC)PilotJsonNumber(json, "SetelahTargetTercapai", SetelahTargetTercapai);
   ModeTrailing = (ENUM_TS_MODE)PilotJsonNumber(json, "ModeTrailing", ModeTrailing);
   MulaiTrailingPoin = (int)PilotJsonNumber(json, "MulaiTrailingPoin", MulaiTrailingPoin);
   KunciProfitPoin = (int)PilotJsonNumber(json, "KunciProfitPoin", KunciProfitPoin);
   LangkahTrailingPoin = (int)PilotJsonNumber(json, "LangkahTrailingPoin", LangkahTrailingPoin);   if(MataUangTampilan == MATA_CENT) CurrentCurrencyMode = 1;
   else if(MataUangTampilan == MATA_IDR) CurrentCurrencyMode = 2;
   else CurrentCurrencyMode = 0;
   InpUsdToIdr = KursUSD_IDR;
   PilotEnforceAutoBalance();
   PilotSaveConfigState();
   RefreshDashboardUI();
   return true;
}

bool PilotAck(const string commandId, const string status, const string message) {
   string response = "";
   string body = "{\"status\":\"" + status + "\",\"message\":\"" + PilotJsonEscape(message) + "\"}";
   int code = PilotHttp("POST", "/commands/" + commandId + "/ack", body, response);
   if(code < 200 || code >= 300) return false;
   if(status == "succeeded" && PilotJsonString(response, "status") == "failed") return false;
   return true;
}

double PilotFloatingProfit() {
   double total = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int magic = (int)PositionGetInteger(POSITION_MAGIC);
      if(magic == MagicBeli || magic == MagicJual)
         total += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return total;
}

// Match the chart panel's Profit row: closed deals only. Open-position P/L is reported separately as Running.
double PilotDailyProfit() {
   double total = 0.0;
   if(HistorySelect(ResetTime, TimeCurrent())) {
      for(int i = HistoryDealsTotal() - 1; i >= 0; i--) {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0 || HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
         int magic = (int)HistoryDealGetInteger(deal, DEAL_MAGIC);
         if(magic == MagicBeli || magic == MagicJual)
            total += HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_SWAP);
      }
   }
   return total;
}

void PilotSendTelemetry() {
   PilotSampleAutoSafety();
   UpdateFloatingStats();
   double floating = PilotFloatingProfit();
   string mode = PilotUserSelectedAuto ? "auto" : "manual";
   string eaStatus = "ACTIVE";
   if(IsStoppedByTarget) eaStatus = "TARGET HIT";
   else if(IsStopLossCooldownActive()) eaStatus = "SL COOLDOWN";
   else if(ModeTrailing == MODE_GLOBAL_PER_ARAH && (VSL_BuyPrice > 0 || VSL_SellPrice > 0)) eaStatus = "TS PER ARAH";
   else if(ModeTrailing == MODE_GLOBAL_SEMUA_ARAH && MaxCombinedProfitPoints > 0) eaStatus = StringFormat("TS ALL (%.0f Pts)", MaxCombinedProfitPoints);
   int openPositions = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int magic = (int)PositionGetInteger(POSITION_MAGIC);
      if(magic == MagicBeli || magic == MagicJual) openPositions++;
   }
   string activeConfig = PilotConfigJson(false);
   string body = "{\"accountName\":\"" + PilotJsonEscape(AccountInfoString(ACCOUNT_NAME)) +
      "\",\"login\":" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) +
      ",\"serverName\":\"" + PilotJsonEscape(AccountInfoString(ACCOUNT_SERVER)) +
      "\",\"balance\":" + PilotNumberJson(AccountInfoDouble(ACCOUNT_BALANCE), 2) +
      ",\"equity\":" + PilotNumberJson(AccountInfoDouble(ACCOUNT_EQUITY), 2) +
      ",\"maxDdBuy\":" + DoubleToString(MathAbs(MaxDrawdownBuy), 2) +
      ",\"maxDdSell\":" + DoubleToString(MathAbs(MaxDrawdownSell), 2) +
      ",\"basketSlSet\":" + DoubleToString(BatasKerugian, 2) +
      ",\"basketSlType\":\"" + (JenisBatasRugi == CL_NILAI_UANG ? "money" : "percent") + "\"" +
      ",\"dailyTargetSet\":" + DoubleToString(TargetHarian, 2) +
      ",\"maxFloatBuy\":" + DoubleToString(MaxFloatBuy, 2) +
      ",\"maxFloatSell\":" + DoubleToString(MaxFloatSell, 2) +
      ",\"runningFloat\":" + DoubleToString(floating, 2) +
      ",\"openPositions\":" + IntegerToString(openPositions) +
      ",\"eaPanel\":\"grid-by-capik\"" +
      ",\"eaStatus\":\"" + PilotJsonEscape(eaStatus) + "\"" +
      ",\"profit\":" + DoubleToString(PilotDailyProfit(), 2) +
      ",\"floatingProfit\":" + DoubleToString(floating, 2) +
      ",\"running\":" + (isAutoTradingActive && !IsStoppedByTarget ? "true" : "false") +
      ",\"isCentAccount\":" + (IsCentAccount() ? "true" : "false") +
      ",\"displayCurrency\":\"" + (CurrentCurrencyMode == 1 ? "CENT" : CurrentCurrencyMode == 2 ? "IDR" : "USD") + "\"" +
      ",\"displayRate\":" + DoubleToString(InpUsdToIdr, 2) +
      ",\"eaMode\":\"" + mode + "\",\"userSelectedMode\":\"" + mode + "\",\"autoSafetyStatus\":\"" + (PilotAutoSafetyBlocked ? "blocked" : (PilotAutoSafetyFailureCount > 0 ? "warning" : "healthy")) + "\",\"autoSafetyFailureCount\":" + IntegerToString(PilotAutoSafetyFailureCount) + ",\"currency\":\"" + PilotJsonEscape(AccountInfoString(ACCOUNT_CURRENCY)) +
      "\",\"latencyMs\":" + IntegerToString(LastPilotLatencyMs) +
      ",\"eaConfig\":" + activeConfig + "}";
   string response = "";
   uint started = GetTickCount();
   int code = PilotHttp("POST", "/telemetry", body, response);
   uint elapsed = GetTickCount() - started;
   if(code >= 200 && code < 300) {
      LastPilotLatencyMs = (int)MathMin(elapsed, 60000);
      PilotApplyServerMode(response);
   }
   else if(code >= 400) PrintFormat("MT5 Pilot: telemetri ditolak (HTTP %d).", code);
}

bool PilotCloseMagic(const int magic, int &closedCount, string &details) {
   closedCount = 0;
   int failures = 0;
   trade.SetAsyncMode(false);
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || (int)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      bool sent = trade.PositionClose(ticket);
      uint retcode = trade.ResultRetcode();
      if(sent && (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_DONE_PARTIAL)) closedCount++;
      else {
         failures++;
         PrintFormat("MT5 Pilot: close ticket %I64u gagal: %u %s", ticket, retcode, trade.ResultRetcodeDescription());
      }
   }
   if(magic == MagicBeli) { VSL_BuyPrice = 0; PendingTrail_BuyPrice = 0; MaxFloatBuy = 0; ObjectDelete(0, UIPrefix + "LineBuyTS"); ObjectDelete(0, UIPrefix + "LinePendingBuy"); }
   if(magic == MagicJual) { VSL_SellPrice = 0; PendingTrail_SellPrice = 0; MaxFloatSell = 0; ObjectDelete(0, UIPrefix + "LineSellTS"); ObjectDelete(0, UIPrefix + "LinePendingSell"); }
   details = StringFormat("Posisi ditutup: %d; gagal: %d. Entry otomatis dinonaktifkan ke Manual.", closedCount, failures);
   return failures == 0;
}

bool PilotCloseProfit(int &closedCount, int &failureCount, string &details) {
   closedCount = 0;
   failureCount = 0;
   trade.SetAsyncMode(false);
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int magic = (int)PositionGetInteger(POSITION_MAGIC);
      if(magic != MagicBeli && magic != MagicJual) continue;
      double netFloating = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(netFloating <= 0.0) continue;

      bool sent = trade.PositionClose(ticket);
      uint retcode = trade.ResultRetcode();
      if(sent && retcode == TRADE_RETCODE_DONE)
         closedCount++;
      else {
         failureCount++;
         PrintFormat("MT5 Pilot: close-profit ticket %I64u gagal: %u %s", ticket, retcode, trade.ResultRetcodeDescription());
      }
   }
   details = StringFormat("Posisi profit ditutup: %d; gagal: %d.", closedCount, failureCount);
   return failureCount == 0;
}

int PilotNormalizeTelemetryInterval(const int value) {
   if(value == 500 || value == 1000 || value == 2000) return value;
   return 1000;
}

int PilotNormalizePollingInterval(const int value) {
   if(value == 500 || value == 1000 || value == 2000) return value;
   return 1000;
}

string PilotIntervalInputKey() {
   string tokenHint = StringSubstr(EAConnectionToken, 0, (int)MathMin(8, StringLen(EAConnectionToken)));
   StringReplace(tokenHint, "-", "X");
   StringReplace(tokenHint, "_", "Y");
   return StringFormat("MTP_I_%I64d_%d_%d_%s", AccountInfoInteger(ACCOUNT_LOGIN), MagicBeli, MagicJual, tokenHint);
}

bool PilotIntervalInputsStored() {
   string key = PilotIntervalInputKey();
   return GlobalVariableCheck(key + "_T") && GlobalVariableCheck(key + "_P");
}

bool PilotIntervalInputsChanged() {
   string key = PilotIntervalInputKey();
   if(!GlobalVariableCheck(key + "_T") || !GlobalVariableCheck(key + "_P"))
      return PilotNormalizeTelemetryInterval(InputPengirimanInfoKePilotMs) != 1000 ||
         PilotNormalizePollingInterval(InputPengecekanPerintahPilotMs) != 1000;
   return (int)GlobalVariableGet(key + "_T") != PilotNormalizeTelemetryInterval(InputPengirimanInfoKePilotMs) ||
      (int)GlobalVariableGet(key + "_P") != PilotNormalizePollingInterval(InputPengecekanPerintahPilotMs);
}

void PilotRememberIntervalInputs() {
   string key = PilotIntervalInputKey();
   GlobalVariableSet(key + "_T", (double)PilotNormalizeTelemetryInterval(InputPengirimanInfoKePilotMs));
   GlobalVariableSet(key + "_P", (double)PilotNormalizePollingInterval(InputPengecekanPerintahPilotMs));
   GlobalVariablesFlush();
}

void PilotPollCommands() {
   string response = "";
   int inputTelemetryInterval = PilotNormalizeTelemetryInterval(InputPengirimanInfoKePilotMs);
   int inputPollingInterval = PilotNormalizePollingInterval(InputPengecekanPerintahPilotMs);
   string timingBody = "{\"telemetryIntervalMs\":" + IntegerToString(inputTelemetryInterval) +
      ",\"pollIntervalMs\":" + IntegerToString(inputPollingInterval) +
      ",\"applyInputIntervals\":" + (PilotInputIntervalsPending ? "true" : "false") + "}";
   int code = PilotHttp("POST", "/commands/next", timingBody, response);
   if(code == 204 || code == 200 && response == "") return;
   if(code != 200) {
      if(code >= 400) PrintFormat("MT5 Pilot: polling perintah gagal (HTTP %d).", code);
      return;
   }
   PilotApplyServerMode(response);
   int requestedTelemetryInterval = (int)PilotJsonNumber(response, "telemetryIntervalMs", PilotTelemetryIntervalMs);
   if(requestedTelemetryInterval == 500 || requestedTelemetryInterval == 1000 || requestedTelemetryInterval == 2000)
      PilotTelemetryIntervalMs = requestedTelemetryInterval;
   int requestedInterval = (int)PilotJsonNumber(response, "pollIntervalMs", PilotPollingIntervalMs);
   if(requestedInterval == 500 || requestedInterval == 1000 || requestedInterval == 2000)
      PilotPollingIntervalMs = requestedInterval;
   if(PilotShouldStoreIntervalInputs &&
      (!PilotInputIntervalsPending || (requestedTelemetryInterval == inputTelemetryInterval && requestedInterval == inputPollingInterval))) {
      PilotRememberIntervalInputs();
      PilotInputIntervalsPending = false;
      PilotShouldStoreIntervalInputs = false;
   }
   string commandId = PilotJsonString(response, "commandId");
   string action = PilotJsonString(response, "action");
   string payload = PilotJsonObject(response, "payload");
   bool pendingModeOverride = commandId != "" && (action == "auto" || action == "manual" || action == "close_buy" || action == "close_sell" || action == "close_all" || action == "close_profit");
   if(!PilotModeSynced && !pendingModeOverride) {
      string serverMode = PilotJsonString(response, "eaMode");
      if(serverMode != "auto" && serverMode != "manual") return;
      PilotUserSelectedAuto = (serverMode == "auto");
      PilotUpdateEffectiveMode();
      PilotModeSynced = true;
      RefreshDashboardUI();
      Print("MT5 Pilot: mode remote dipulihkan dari server: ", PilotUserSelectedAuto ? "auto" : "manual");
   }
   if(commandId == "" || action == "") return;
   string dedupeKey = "MTP_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + commandId;
   if(GlobalVariableCheck(dedupeKey)) {
      PilotAck(commandId, "failed", "Perintah duplikat ditahan setelah restart EA; periksa posisi akun secara manual sebelum mengirim ulang.");
      return;
   }
   if(!PilotAck(commandId, "accepted", "Perintah diterima EA.")) return;
   GlobalVariableSet(dedupeKey, (double)TimeCurrent()); // Persist before any trading action to prevent accidental replay.
   string result = "";
   bool success = false;
   if(action == "config") {
      success = payload != "" && PilotApplyConfig(payload);
      result = success ? "Konfigurasi remote diterapkan." : "Payload konfigurasi tidak valid; nilai waktu harus HH:MM yang valid dan JamTrading harus boolean JSON.";
   } else if(action == "manual") {
      PilotUserSelectedAuto = false;
      isAutoTradingActive = false;
      PilotModeSynced = true;
      success = true;
      result = "Mode Manual aktif. Entry baru berhenti; pengaman SL/trailing tetap berjalan.";
   } else if(action == "auto") {
      string reason = "";
      success = PilotTryEnableAuto(reason);
      result = success ? "Mode Auto aktif." : "Mode Auto ditolak. " + reason;
   } else if(action == "buy" || action == "sell") {
      bool isBuy = action == "buy";
      success = OpenOrder(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, LotAwal, isBuy ? MagicBeli : MagicJual);
      result = success ? StringFormat("Order %s dikirim dengan lot awal %.2f.", isBuy ? "BUY" : "SELL", LotAwal) : (LastOrderBlockedReason != "" ? LastOrderBlockedReason : "Order ditolak broker; periksa log MT5.");
   } else if(action == "reset") {
      IsStoppedByTarget = false;
      ResetTime = TimeCurrent();
      LastDayReset = (datetime)SeriesInfoInteger(_Symbol, PERIOD_D1, SERIES_LASTBAR_DATE);
      MaxFloatBuy = 0;
      MaxFloatSell = 0;
      MaxCombinedProfitPoints = 0;
      VSL_BuyPrice = 0;
      VSL_SellPrice = 0;
      PendingTrail_BuyPrice = 0;
      PendingTrail_SellPrice = 0;
      DeleteTrailingOrders();
      ObjectDelete(0, UIPrefix + "LineBuyTS");
      ObjectDelete(0, UIPrefix + "LineSellTS");
      ObjectDelete(0, UIPrefix + "LinePendingBuy");
      ObjectDelete(0, UIPrefix + "LinePendingSell");
      if(isAutoTradingActive) CheckInitialEntry();
      success = true;
      result = "Statistik harian dan state trailing direset.";
   } else if(action == "close_buy" || action == "close_sell" || action == "close_all" || action == "close_profit") {
      PilotUserSelectedAuto = false;
      isAutoTradingActive = false;
      PilotModeSynced = true;
      int closedBuy = 0, closedSell = 0;
      string detailBuy = "", detailSell = "";
      if(action == "close_buy") success = PilotCloseMagic(MagicBeli, closedBuy, result);
      else if(action == "close_sell") success = PilotCloseMagic(MagicJual, closedSell, result);
      else if(action == "close_profit") {
         int failureCount = 0;
         success = PilotCloseProfit(closedBuy, failureCount, result);
      }
      else {
         bool buyOk = PilotCloseMagic(MagicBeli, closedBuy, detailBuy);
         bool sellOk = PilotCloseMagic(MagicJual, closedSell, detailSell);
         success = buyOk && sellOk;
         result = StringFormat("BUY ditutup %d posisi; SELL ditutup %d posisi. %s", closedBuy, closedSell, success ? "" : "Sebagian penutupan gagal.");
         DeleteTrailingOrders();
      }
   } else {
      result = "Aksi tidak dikenal; tidak ada order dikirim.";
   }
   RefreshDashboardUI();
   bool ackConfirmed = PilotAck(commandId, success ? "succeeded" : "failed", result);
   if(action == "auto" && success && !ackConfirmed) {
      PilotUpdateEffectiveMode();
      success = false;
      result = "AUTO tetap dipilih; server belum mengonfirmasi hasil perintah.";
      RefreshDashboardUI();
   }
   Print("MT5 Pilot: ", result);
}
void OnTick() {
   PilotEnforceAutoBalance();
   datetime currentDay = (datetime)SeriesInfoInteger(_Symbol, PERIOD_D1, SERIES_LASTBAR_DATE);

   if(currentDay > LastDayReset) {
      ResetTime = currentDay; LastDayReset = currentDay;
      IsStoppedByTarget = false; MaxFloatBuy = 0; MaxFloatSell = 0; MaxCombinedProfitPoints = 0;
   }

   if(!IsStoppedByTarget && CheckDailyTarget()) {
      IsStoppedByTarget = true;
      BulkCloseAll();
   }

   if(IsStoppedByTarget) {
      if(HasOpenPositions()) {
         BulkCloseAll();
      }
      DeleteTrailingOrders();
      RefreshDashboardUI();
      if(SetelahTargetTercapai == SETELAH_STOP_HARI_INI) return;
   }

   CheckStopLossPerDirection();

   if(!IsStoppedByTarget && !IsStopLossCooldownActive() && isAutoTradingActive) {
      string hoursReason = "";
      if(!PilotTradingHoursAllows(hoursReason)) {
         if(hoursReason != LastTradingHoursBlockLogReason) Print("MT5 Pilot: ", hoursReason);
         LastTradingHoursBlockLogReason = hoursReason;
      } else {
         LastTradingHoursBlockLogReason = "";
         // Start a completely new basket when there are no positions.
         if(!HasOpenPositions()) {
            CheckInitialEntry();
         }
         else {
            // IMPORTANT: manage each direction independently. If BUY has
            // closed while SELL remains open (or vice versa), immediately
            // re-enter the closed direction instead of waiting for the whole
            // basket to become empty.
            bool reentered = CheckDirectionReEntry();

            // Do not layer on the same tick that a closed direction is
            // re-entered. The fresh position must get a full grid cycle first.
            if(!reentered)
               CheckAndLayer();
         }
      }
   }

   ApplyGlobalTrailingPoints();
   RefreshDashboardUI();
   ManageTrailingVisualLines();
}

bool IsStopLossCooldownActive() {
   return StopLossCooldownUntil > TimeCurrent();
}

void StartStopLossCooldown() {
   if(JedaSetelahSLMenit <= 0) return;
   StopLossCooldownUntil = TimeCurrent() + (JedaSetelahSLMenit * 60);
   PrintFormat("MT5 Pilot: jeda setelah SL aktif selama %d menit.", JedaSetelahSLMenit);
}

bool HasOpenPositions() {
   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionSelectByTicket(ticket) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
         int m = (int)PositionGetInteger(POSITION_MAGIC);
         if(m == MagicBeli || m == MagicJual) return true;
      }
   }
   return false;
}

// Re-entry is handled per direction. If one side of a BUY+SELL cycle
// has been completely closed while the other side is still running,
// immediately start a new cycle for the closed direction.
bool CheckDirectionReEntry() {
   if(!PilotEnforceAutoBalance() || !isAutoTradingActive) return false;
   int buyCount = 0;
   int sellCount = 0;
   bool reentered = false;

   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      int magic = (int)PositionGetInteger(POSITION_MAGIC);
      if(magic == MagicBeli)
         buyCount++;
      else if(magic == MagicJual)
         sellCount++;
   }

   // BUY side was closed: re-enter BUY immediately when BUY is enabled.
   if((ModePerdagangan == MODE_BELI_JUAL || ModePerdagangan == MODE_BELI_SAJA) && buyCount == 0) {
      OpenOrder(ORDER_TYPE_BUY, LotAwal, MagicBeli);
      reentered = true;
   }

   // SELL side was closed: re-enter SELL immediately when SELL is enabled.
   if((ModePerdagangan == MODE_BELI_JUAL || ModePerdagangan == MODE_JUAL_SAJA) && sellCount == 0) {
      OpenOrder(ORDER_TYPE_SELL, LotAwal, MagicJual);
      reentered = true;
   }

   return reentered;
}

double CalculateNextLot(double currentLot, double multiplier) {
   double volStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double targetLot = currentLot * multiplier;

   if(volStep > 0.0) {
      targetLot = MathFloor(targetLot / volStep + 0.5) * volStep;
      if(multiplier > 1.0 && targetLot <= currentLot)
         targetLot = currentLot + volStep;
   }

   if(targetLot > LotMaksimal)
      targetLot = LotMaksimal;

   return NormalizeDouble(targetLot, 2);
}

void CheckInitialEntry() {
   if(!PilotEnforceAutoBalance() || !isAutoTradingActive) return;
   if(HasOpenPositions()) return;

   if(ModePerdagangan == MODE_BELI_JUAL || ModePerdagangan == MODE_BELI_SAJA)
      OpenOrder(ORDER_TYPE_BUY, LotAwal, MagicBeli);

   if(ModePerdagangan == MODE_BELI_JUAL || ModePerdagangan == MODE_JUAL_SAJA)
      OpenOrder(ORDER_TYPE_SELL, LotAwal, MagicJual);
}

void CheckAndLayer() {
   if(!PilotEnforceAutoBalance() || !isAutoTradingActive) return;
   // Trailing-pending grid logic:
   // JarakGrid is the full grid distance and JarakTrailingPending is the
   // retracement distance. The pending mechanism starts at
   // (JarakGrid - JarakTrailingPending).
   // Example BUY: Distance=500, Trailing=50 -> pending line appears at
   // 450 points from the anchor. If price continues to 1000 points away,
   // the line follows at 950 points. When price retraces to that line,
   // a BUY is opened. The SELL side is the mirror image.
   if(JarakGrid <= 0) {
      PendingTrail_BuyPrice = 0;
      PendingTrail_SellPrice = 0;
      return;
   }

   // Trailing-pending is valid only when the trailing distance is smaller
   // than the full grid distance. Otherwise use the normal grid entry.
   bool useTrailingPending = (JarakTrailingPending > 0 &&
                              JarakTrailingPending < JarakGrid);

   int bC=0, sC=0;
   double lbp=0, lsp=0;
   double lLotBuy=LotAwal, lLotSell=LotAwal;

   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionSelectByTicket(ticket) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
         int m = (int)PositionGetInteger(POSITION_MAGIC);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);

         if(m == MagicBeli) {
            // BUY grid anchor = lowest BUY open price.
            if(lbp == 0 || openPrice < lbp) {
               lbp = openPrice;
               lLotBuy = PositionGetDouble(POSITION_VOLUME);
            }
            bC++;
         }
         else if(m == MagicJual) {
            // SELL grid anchor = highest SELL open price.
            if(lsp == 0 || openPrice > lsp) {
               lsp = openPrice;
               lLotSell = PositionGetDouble(POSITION_VOLUME);
            }
            sC++;
         }
      }
   }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int layerStep = MathMax(1, LangkahLayer);

   // ================================================================
   // BUY SIDE
   // ================================================================
   if(bC > 0) {
      // A pending BUY already exists. Keep following the new low and
      // never move the pending level backwards. The order is triggered
      // when price retraces upward to the pending level.
      if(JarakTrailingPending > 0 && PendingTrail_BuyPrice > 0) {
         double calculatedTrail = ask + JarakTrailingPending * _Point;

         // Price continues lower -> move the pending BUY lower as well.
         if(calculatedTrail < PendingTrail_BuyPrice)
            PendingTrail_BuyPrice = calculatedTrail;

         // Price retraces upward and touches the pending level -> entry.
         if(ask >= PendingTrail_BuyPrice) {
            double nL = (bC % layerStep == 0)
                        ? CalculateNextLot(lLotBuy, PenggandaLot)
                        : lLotBuy;
            OpenOrder(ORDER_TYPE_BUY, nL, MagicBeli);
            PendingTrail_BuyPrice = 0;
         }
      }
      // No pending BUY yet: activate when price reaches the effective
      // trigger = JarakGrid - JarakTrailingPending. The first pending
      // level is exactly that distance from the anchor. After activation,
      // it follows the lowest price by JarakTrailingPending points.
      else if(useTrailingPending &&
              ask <= (lbp - (JarakGrid - JarakTrailingPending) * _Point)) {
         double firstPending = lbp - (JarakGrid - JarakTrailingPending) * _Point;
         double trailingPending = ask + JarakTrailingPending * _Point;

         // If price moved farther than the trigger in a single tick, keep
         // the pending line at the proper trailing distance from that low.
         PendingTrail_BuyPrice = MathMin(firstPending, trailingPending);
      }
      // Traditional grid mode when trailing-pending is disabled.
      else if(!useTrailingPending &&
              ask <= (lbp - JarakGrid * _Point)) {
         double nL = (bC % layerStep == 0)
                     ? CalculateNextLot(lLotBuy, PenggandaLot)
                     : lLotBuy;
         OpenOrder(ORDER_TYPE_BUY, nL, MagicBeli);
      }
   }
   else {
      PendingTrail_BuyPrice = 0;
   }

   // ================================================================
   // SELL SIDE
   // ================================================================
   if(sC > 0) {
      // A pending SELL already exists. Keep following the new high and
      // never move the pending level backwards. The order is triggered
      // when price retraces downward to the pending level.
      if(JarakTrailingPending > 0 && PendingTrail_SellPrice > 0) {
         double calculatedTrail = bid - JarakTrailingPending * _Point;

         // Price continues higher -> move the pending SELL higher too.
         if(calculatedTrail > PendingTrail_SellPrice)
            PendingTrail_SellPrice = calculatedTrail;

         // Price retraces downward and touches the pending level -> entry.
         if(bid <= PendingTrail_SellPrice) {
            double nL = (sC % layerStep == 0)
                        ? CalculateNextLot(lLotSell, PenggandaLot)
                        : lLotSell;
            OpenOrder(ORDER_TYPE_SELL, nL, MagicJual);
            PendingTrail_SellPrice = 0;
         }
      }
      // No pending SELL yet: activate when price reaches the effective
      // trigger = JarakGrid - JarakTrailingPending. The first pending
      // level is exactly that distance from the anchor. After activation,
      // it follows the highest price by JarakTrailingPending points.
      else if(useTrailingPending &&
              bid >= (lsp + (JarakGrid - JarakTrailingPending) * _Point)) {
         double firstPending = lsp + (JarakGrid - JarakTrailingPending) * _Point;
         double trailingPending = bid - JarakTrailingPending * _Point;

         // If price moved farther than the trigger in a single tick, keep
         // the pending line at the proper trailing distance from that high.
         PendingTrail_SellPrice = MathMax(firstPending, trailingPending);
      }
      // Traditional grid mode when trailing-pending is disabled.
      else if(!useTrailingPending &&
              bid >= (lsp + JarakGrid * _Point)) {
         double nL = (sC % layerStep == 0)
                     ? CalculateNextLot(lLotSell, PenggandaLot)
                     : lLotSell;
         OpenOrder(ORDER_TYPE_SELL, nL, MagicJual);
      }
   }
   else {
      PendingTrail_SellPrice = 0;
   }
}

void BulkCloseAll() {
   // Closing must be synchronous here. Async close requests can still be in
   // flight when the trailing state is reset, leaving part of the basket open.
   trade.SetAsyncMode(false);

   for(int pass=0; pass<3; pass++) {
      bool foundPosition = false;
      for(int i=PositionsTotal()-1; i>=0; i--) {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         int m = (int)PositionGetInteger(POSITION_MAGIC);
         if(m != MagicBeli && m != MagicJual) continue;

         foundPosition = true;
         bool closed = trade.PositionClose(ticket);
         uint retcode = trade.ResultRetcode();
         if(!closed || (retcode != TRADE_RETCODE_DONE && retcode != TRADE_RETCODE_DONE_PARTIAL)) {
            PrintFormat("Martiangle: close-all failed. ticket=%I64u retcode=%u (%s)",
                        ticket, retcode, trade.ResultRetcodeDescription());
         }
      }
      if(!foundPosition) break;
      Sleep(50);
   }

   VSL_BuyPrice = 0;
   VSL_SellPrice = 0;
   PendingTrail_BuyPrice = 0;
   PendingTrail_SellPrice = 0;
   MaxCombinedProfitPoints = 0;

   ObjectDelete(0, UIPrefix + "LineBuyTS");
   ObjectDelete(0, UIPrefix + "LineSellTS");
   ObjectDelete(0, UIPrefix + "LinePendingBuy");
   ObjectDelete(0, UIPrefix + "LinePendingSell");

   DeleteTrailingOrders();
}

void BulkCloseDirection(int m) {
   trade.SetAsyncMode(true);

   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket) && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == m) {
         trade.PositionClose(ticket);
      }
   }

   trade.SetAsyncMode(false);
   Sleep(10);

   if(m == MagicBeli) {
      VSL_BuyPrice = 0;
      PendingTrail_BuyPrice = 0;
      ObjectDelete(0, UIPrefix + "LineBuyTS");
      ObjectDelete(0, UIPrefix + "LinePendingBuy");
   }
   if(m == MagicJual) {
      VSL_SellPrice = 0;
      PendingTrail_SellPrice = 0;
      ObjectDelete(0, UIPrefix + "LineSellTS");
      ObjectDelete(0, UIPrefix + "LinePendingSell");
   }
   DeleteTrailingOrders();
}

bool OpenOrder(ENUM_ORDER_TYPE type, double lot, int magic) {
   LastOrderBlockedReason = "";
   string hoursReason = "";
   if(!PilotTradingHoursAllows(hoursReason)) {
      LastOrderBlockedReason = hoursReason;
      if(hoursReason != LastTradingHoursBlockLogReason) Print("MT5 Pilot: ", hoursReason);
      LastTradingHoursBlockLogReason = hoursReason;
      return false;
   }
   LastTradingHoursBlockLogReason = "";
   double p = (type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);

   lot = NormalizeDouble(MathMax(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), MathMin(LotMaksimal, MathMin(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), lot))), 2);

   trade.SetExpertMagicNumber(magic);
   bool sent = trade.PositionOpen(_Symbol, type, lot, p, 0, 0);
   if(!sent) {
      PrintFormat("Martiangle: order failed. type=%d magic=%d retcode=%d (%s)",
                  (int)type, magic, trade.ResultRetcode(), trade.ResultRetcodeDescription());
      return false;
   }
   return trade.ResultRetcode() == TRADE_RETCODE_DONE || trade.ResultRetcode() == TRADE_RETCODE_PLACED;
}

void UpdateFloatingStats() {
   double currentBuyFloat = 0.0;
   double currentSellFloat = 0.0;
   bool hasBuy = false;
   bool hasSell = false;

   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      int m = (int)PositionGetInteger(POSITION_MAGIC);
      double fp = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

      if(m == MagicBeli) {
         currentBuyFloat += fp;
         hasBuy = true;
      }
      else if(m == MagicJual) {
         currentSellFloat += fp;
         hasSell = true;
      }
   }

   // Max Float is the highest absolute floating value reached during the
   // current cycle. The sign follows the current floating direction.
   if(hasBuy) {
      if(MathAbs(currentBuyFloat) > MathAbs(MaxFloatBuy))
         MaxFloatBuy = currentBuyFloat;
      if(currentBuyFloat < MaxDrawdownBuy) MaxDrawdownBuy = currentBuyFloat;
   }
   if(hasSell) {
      if(MathAbs(currentSellFloat) > MathAbs(MaxFloatSell))
         MaxFloatSell = currentSellFloat;
      if(currentSellFloat < MaxDrawdownSell) MaxDrawdownSell = currentSellFloat;
   }
}

void CheckStopLossPerDirection() {
   double pB = 0, pS = 0;

   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket) || PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      int m = (int)PositionGetInteger(POSITION_MAGIC);
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(m == MagicBeli) pB += profit;
      else if(m == MagicJual) pS += profit;
   }

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double stopAmount = (JenisBatasRugi == CL_NILAI_UANG) ? BatasKerugian : (balance * BatasKerugian / 100.0);

   if(pB <= -stopAmount && pB != 0) {
      BulkCloseDirection(MagicBeli);
      StartStopLossCooldown();
      MaxFloatBuy = 0;
   }
   if(pS <= -stopAmount && pS != 0) {
      BulkCloseDirection(MagicJual);
      StartStopLossCooldown();
      MaxFloatSell = 0;
   }
}

bool CheckDailyTarget() {
   // Target harian dihitung dari HASIL BERSIH hari berjalan:
   // profit/realisasi yang sudah ditutup + floating profit/loss posisi yang masih terbuka.
   // Dengan demikian, target tidak dianggap tercapai ketika total hasil hari ini
   // masih minus hanya karena sebelumnya ada profit yang sudah direalisasi.

   double realizedProfit = 0.0;

   if(HistorySelect(ResetTime, TimeCurrent())) {
      for(int i=HistoryDealsTotal()-1; i>=0; i--) {
         ulong t = HistoryDealGetTicket(i);
         if(t == 0) continue;
         if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;

         int m = (int)HistoryDealGetInteger(t, DEAL_MAGIC);
         if(m == MagicBeli || m == MagicJual) {
            realizedProfit += HistoryDealGetDouble(t, DEAL_PROFIT) +
                              HistoryDealGetDouble(t, DEAL_COMMISSION) +
                              HistoryDealGetDouble(t, DEAL_SWAP);
         }
      }
   }

   double floatingProfit = 0.0;

   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      int m = (int)PositionGetInteger(POSITION_MAGIC);
      if(m == MagicBeli || m == MagicJual) {
         floatingProfit += PositionGetDouble(POSITION_PROFIT) +
                           PositionGetDouble(POSITION_SWAP);
      }
   }

   double dailyNetProfit = realizedProfit + floatingProfit;

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double targetAmount = (JenisBatasRugi == CL_NILAI_UANG)
                         ? TargetHarian
                         : (balance * TargetHarian / 100.0);

   // Target hanya boleh aktif jika HASIL BERSIH hari ini benar-benar
   // sudah mencapai target. Posisi floating minus ikut mengurangi hasil.
   return (dailyNetProfit >= targetAmount);
}

void ApplyGlobalTrailingPoints() {
   double bL=0, bO=0, sL=0, sO=0;
   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionSelectByTicket(ticket) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
         int m = (int)PositionGetInteger(POSITION_MAGIC);
         double vol = PositionGetDouble(POSITION_VOLUME);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         if(m == MagicBeli) {
            bL += vol;
            bO += openPrice * vol;
         }
         else if(m == MagicJual) {
            sL += vol;
            sO += openPrice * vol;
         }
      }
   }
   if(ModeTrailing == MODE_GLOBAL_PER_ARAH) {
      if(bL > 0) {
         double avgPrice = bO / bL;
         double curPrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(curPrice > avgPrice + MulaiTrailingPoin * _Point) {
            double newSL = curPrice - LangkahTrailingPoin * _Point;
            double lockSL = avgPrice + KunciProfitPoin * _Point;
            if(newSL > VSL_BuyPrice) VSL_BuyPrice = MathMax(newSL, lockSL);
         }
         if(VSL_BuyPrice > 0 && curPrice <= VSL_BuyPrice) {
            BulkCloseDirection(MagicBeli);
            VSL_BuyPrice = 0;
         }
      } else {
         VSL_BuyPrice = 0;
         ObjectDelete(0, UIPrefix + "LineBuyTS");
      }

      if(sL > 0) {
         double avgPrice = sO / sL;
         double curPrice = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if(curPrice < avgPrice - MulaiTrailingPoin * _Point) {
            double newSL = curPrice + LangkahTrailingPoin * _Point;
            double lockSL = avgPrice - KunciProfitPoin * _Point;
            if(VSL_SellPrice == 0 || newSL < VSL_SellPrice) VSL_SellPrice = MathMin(newSL, lockSL);
         }
         if(VSL_SellPrice > 0 && curPrice >= VSL_SellPrice) {
            BulkCloseDirection(MagicJual);
            VSL_SellPrice = 0;
         }
      } else {
         VSL_SellPrice = 0;
         ObjectDelete(0, UIPrefix + "LineSellTS");
      }
   }
   else if(ModeTrailing == MODE_GLOBAL_SEMUA_ARAH) {
      double totalLot = bL + sL;
      if(totalLot > 0) {
         double avgBuy  = (bL > 0) ? (bO / bL) : 0;
         double avgSell = (sL > 0) ? (sO / sL) : 0;
         double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

         double buyPoints  = (bL > 0) ? ((bid - avgBuy) / _Point) * bL : 0;
         double sellPoints = (sL > 0) ? ((avgSell - ask) / _Point) * sL : 0;
         double combinedPoints = (buyPoints + sellPoints) / totalLot;

         if(combinedPoints >= MulaiTrailingPoin) {
            if(MaxCombinedProfitPoints == 0 || combinedPoints > MaxCombinedProfitPoints) {
               MaxCombinedProfitPoints = combinedPoints;
            }
         }

         if(MaxCombinedProfitPoints >= MulaiTrailingPoin) {
            double targetStopPoints = MathMax((double)KunciProfitPoin, MaxCombinedProfitPoints - LangkahTrailingPoin);
            // Close only after the combined profit has actually retraced from
            // its peak; do not close immediately on the tick that arms TS ALL.
            if(combinedPoints < MaxCombinedProfitPoints && combinedPoints <= targetStopPoints) {
               BulkCloseAll();
               MaxCombinedProfitPoints = 0;
            }
         }
      } else {
         MaxCombinedProfitPoints = 0;
      }
   }
}

void ManageTrailingVisualLines() {
   if(IsStoppedByTarget) {
      DeleteTrailingOrders();
      ObjectDelete(0, UIPrefix + "LineBuyTS");
      ObjectDelete(0, UIPrefix + "LineSellTS");
      ObjectDelete(0, UIPrefix + "LinePendingBuy");
      ObjectDelete(0, UIPrefix + "LinePendingSell");
      return;
   }

   double bL=0, sL=0;
   for(int i=PositionsTotal()-1; i>=0; i--) {
      if(PositionSelectByTicket(PositionGetTicket(i)) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
         int m = (int)PositionGetInteger(POSITION_MAGIC);
         if(m == MagicBeli)  bL += PositionGetDouble(POSITION_VOLUME);
         if(m == MagicJual) sL += PositionGetDouble(POSITION_VOLUME);
      }
   }

   string lineBuyName  = UIPrefix + "LineBuyTS";
   string lineSellName = UIPrefix + "LineSellTS";
   string linePendBuy  = UIPrefix + "LinePendingBuy";
   string linePendSell = UIPrefix + "LinePendingSell";

   if(bL > 0 && PendingTrail_BuyPrice > 0) {
      if(ObjectFind(0, linePendBuy) < 0) {
         ObjectCreate(0, linePendBuy, OBJ_HLINE, 0, 0, PendingTrail_BuyPrice);
         ObjectSetInteger(0, linePendBuy, OBJPROP_COLOR, clrDodgerBlue);
         ObjectSetInteger(0, linePendBuy, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, linePendBuy, OBJPROP_WIDTH, 1);
         ObjectSetString(0, linePendBuy, OBJPROP_TEXT, "Trailing Pending Buy");
         ObjectSetInteger(0, linePendBuy, OBJPROP_SELECTABLE, false);
      } else {
         ObjectSetDouble(0, linePendBuy, OBJPROP_PRICE, PendingTrail_BuyPrice);
      }
   } else {
      ObjectDelete(0, linePendBuy);
   }

   if(sL > 0 && PendingTrail_SellPrice > 0) {
      if(ObjectFind(0, linePendSell) < 0) {
         ObjectCreate(0, linePendSell, OBJ_HLINE, 0, 0, PendingTrail_SellPrice);
         ObjectSetInteger(0, linePendSell, OBJPROP_COLOR, clrOrangeRed);
         ObjectSetInteger(0, linePendSell, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, linePendSell, OBJPROP_WIDTH, 1);
         ObjectSetString(0, linePendSell, OBJPROP_TEXT, "Trailing Pending Sell");
         ObjectSetInteger(0, linePendSell, OBJPROP_SELECTABLE, false);
      } else {
         ObjectSetDouble(0, linePendSell, OBJPROP_PRICE, PendingTrail_SellPrice);
      }
   } else {
      ObjectDelete(0, linePendSell);
   }

   if(ModeTrailing == MODE_GLOBAL_PER_ARAH) {
      if(bL > 0 && VSL_BuyPrice > 0) {
         if(ObjectFind(0, lineBuyName) < 0) {
            ObjectCreate(0, lineBuyName, OBJ_HLINE, 0, 0, VSL_BuyPrice);
            ObjectSetInteger(0, lineBuyName, OBJPROP_COLOR, clrLime);
            ObjectSetInteger(0, lineBuyName, OBJPROP_STYLE, STYLE_SOLID);
            ObjectSetInteger(0, lineBuyName, OBJPROP_WIDTH, 2);
            ObjectSetString(0, lineBuyName, OBJPROP_TEXT, "Trailing Buy Level");
            ObjectSetInteger(0, lineBuyName, OBJPROP_SELECTABLE, false);
         } else {
            ObjectSetDouble(0, lineBuyName, OBJPROP_PRICE, VSL_BuyPrice);
         }
      } else {
         VSL_BuyPrice = 0;
         ObjectDelete(0, lineBuyName);
      }

      if(sL > 0 && VSL_SellPrice > 0) {
         if(ObjectFind(0, lineSellName) < 0) {
            ObjectCreate(0, lineSellName, OBJ_HLINE, 0, 0, VSL_SellPrice);
            ObjectSetInteger(0, lineSellName, OBJPROP_COLOR, clrRed);
            ObjectSetInteger(0, lineSellName, OBJPROP_STYLE, STYLE_SOLID);
            ObjectSetInteger(0, lineSellName, OBJPROP_WIDTH, 2);
            ObjectSetString(0, lineSellName, OBJPROP_TEXT, "Trailing Sell Level");
            ObjectSetInteger(0, lineSellName, OBJPROP_SELECTABLE, false);
         } else {
            ObjectSetDouble(0, lineSellName, OBJPROP_PRICE, VSL_SellPrice);
         }
      } else {
         VSL_SellPrice = 0;
         ObjectDelete(0, lineSellName);
      }
   }
   else if(ModeTrailing == MODE_GLOBAL_SEMUA_ARAH) {
      double bO=0, sO=0;
      for(int i=PositionsTotal()-1; i>=0; i--) {
         if(PositionSelectByTicket(PositionGetTicket(i)) && PositionGetString(POSITION_SYMBOL) == _Symbol) {
            int m = (int)PositionGetInteger(POSITION_MAGIC);
            if(m == MagicBeli)  bO += PositionGetDouble(POSITION_PRICE_OPEN) * PositionGetDouble(POSITION_VOLUME);
            if(m == MagicJual) sO += PositionGetDouble(POSITION_PRICE_OPEN) * PositionGetDouble(POSITION_VOLUME);
         }
      }

      if((bL + sL > 0) && MaxCombinedProfitPoints > 0) {
         double targetStopPts = MathMax((double)KunciProfitPoin, MaxCombinedProfitPoints - LangkahTrailingPoin);

         if(bL > 0 && sL == 0) {
            double avgBuy = bO / bL;
            double vslPrice = avgBuy + targetStopPts * _Point;
            if(ObjectFind(0, lineBuyName) < 0) {
               ObjectCreate(0, lineBuyName, OBJ_HLINE, 0, 0, vslPrice);
               ObjectSetInteger(0, lineBuyName, OBJPROP_COLOR, clrLime);
               ObjectSetInteger(0, lineBuyName, OBJPROP_STYLE, STYLE_SOLID);
               ObjectSetInteger(0, lineBuyName, OBJPROP_WIDTH, 2);
               ObjectSetString(0, lineBuyName, OBJPROP_TEXT, "Trailing All (Buy) Level");
               ObjectSetInteger(0, lineBuyName, OBJPROP_SELECTABLE, false);
            } else {
               ObjectSetDouble(0, lineBuyName, OBJPROP_PRICE, vslPrice);
            }
            ObjectDelete(0, lineSellName);
         }
         else if(sL > 0 && bL == 0) {
            double avgSell = sO / sL;
            double vslPrice = avgSell - targetStopPts * _Point;
            if(ObjectFind(0, lineSellName) < 0) {
               ObjectCreate(0, lineSellName, OBJ_HLINE, 0, 0, vslPrice);
               ObjectSetInteger(0, lineSellName, OBJPROP_COLOR, clrRed);
               ObjectSetInteger(0, lineSellName, OBJPROP_STYLE, STYLE_SOLID);
               ObjectSetInteger(0, lineSellName, OBJPROP_WIDTH, 2);
               ObjectSetString(0, lineSellName, OBJPROP_TEXT, "Trailing All (Sell) Level");
               ObjectSetInteger(0, lineSellName, OBJPROP_SELECTABLE, false);
            } else {
               ObjectSetDouble(0, lineSellName, OBJPROP_PRICE, vslPrice);
            }
            ObjectDelete(0, lineBuyName);
         }
         else {
            ObjectDelete(0, lineBuyName);
            ObjectDelete(0, lineSellName);
         }
      } else {
         ObjectDelete(0, lineBuyName);
         ObjectDelete(0, lineSellName);
      }
   }

   // Force the pending/trailing lines to refresh immediately on the chart.
   ChartRedraw();
}

void DeleteTrailingOrders() {
   for(int i=OrdersTotal()-1; i>=0; i--) {
      ulong ticket = OrderGetTicket(i);
      if(OrderSelect(ticket) && OrderGetString(ORDER_SYMBOL) == _Symbol) {
         string comment = OrderGetString(ORDER_COMMENT);
         if(comment == "TS Trigger Buy" || comment == "TS Trigger Sell") {
            trade.OrderDelete(ticket);
         }
      }
   }
}
