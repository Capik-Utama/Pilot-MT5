export type EaPanel = "trend-by-capik" | "hedgingtrap";
export type EaConfigValue = number | string | boolean;
export type EaConfig = Record<string, EaConfigValue>;
export type EaConfigField = readonly [
  key: string,
  label: string,
  kind: "number" | "select" | "text" | "toggle" | "time",
  options?: readonly (readonly [number, string])[],
];
type ConfigContract = {
  defaults: EaConfig;
  fields: readonly EaConfigField[];
  ranges: Record<string, readonly [number, number]>;
  integerKeys: readonly string[];
};
const entryIntervalOptions = [
  [0, "Selalu"], [1, "M1"], [2, "M2"], [3, "M3"], [5, "M5"], [10, "M10"],
  [15, "M15"], [30, "M30"], [60, "H1"], [120, "H2"], [240, "H4"],
  [360, "H6"], [480, "H8"], [720, "H12"], [1440, "D1"],
] as const;
const entryTimeoutOptions = [
  [0, "Tanpa batas"], [1, "M1"], [2, "M2"], [3, "M3"], [5, "M5"], [10, "M10"],
  [15, "M15"], [30, "M30"], [60, "H1"], [120, "H2"], [240, "H4"],
  [360, "H6"], [480, "H8"], [720, "H12"], [1440, "D1"],
] as const;
const currencyOptions = [
  [0, "USD"],
  [1, "CENT"],
  [2, "IDR"],
] as const;
const numberField = (key: string, label: string): EaConfigField => [
  key,
  label,
  "number",
];
const selectField = (
  key: string,
  label: string,
  options: readonly (readonly [number, string])[]
): EaConfigField => [key, label, "select", options];
const toggleField = (key: string, label: string): EaConfigField => [
  key,
  label,
  "toggle",
];
const timeField = (key: string, label: string): EaConfigField => [
  key,
  label,
  "time",
];

export const EA_CONFIG_CONTRACTS: Record<EaPanel, ConfigContract> = {
  "trend-by-capik": {
    defaults: {
      GridDistance: 1000,
      MaxLevels: 50,
      StartLot: 0.03,
      LotMultiplier: 1.2,
      MagicNumber: 888123,
      BasketSL_USD: 10000,
      TargetProfitUSD: 2000,
      UseTrailing: 1,
      TrailingStartUSD: 2,
      TrailingStepUSD: 1,
      DisplayCurrency: 2,
      USDIDRRate: 18000,
      JamTrading: true,
      JamMulai: "01:00",
      JamSelesai: "23:00",
    },
    fields: [
      numberField("GridDistance", "Jarak grid (poin)"),
      numberField("MaxLevels", "Maksimum level per sisi"),
      numberField("StartLot", "Lot awal"),
      numberField("LotMultiplier", "Pengganda lot"),
      numberField("MagicNumber", "Magic number"),
      numberField("BasketSL_USD", "Target SL (mata uang)"),
      numberField("TargetProfitUSD", "Target profit (mata uang)"),
      selectField("UseTrailing", "Trailing basket", [
        [0, "Nonaktif"],
        [1, "Aktif"],
      ]),
      numberField("TrailingStartUSD", "Trailing basket (point)"),
      numberField("TrailingStepUSD", "Jarak trailing (point; 0 = TP global)"),
      selectField("DisplayCurrency", "Mata uang tampilan", currencyOptions),
      numberField("USDIDRRate", "Kurs USD / IDR"),
      toggleField("JamTrading", "Jam trading"),
      timeField("JamMulai", "Jam mulai"),
      timeField("JamSelesai", "Jam selesai"),
    ],
    ranges: {
      GridDistance: [0, 1000000],
      MaxLevels: [1, 10000],
      StartLot: [0.000001, 1000],
      LotMultiplier: [0.000001, 100],
      MagicNumber: [0, 2147483647],
      BasketSL_USD: [0, 1e12],
      TargetProfitUSD: [0, 1e12],
      UseTrailing: [0, 1],
      TrailingStartUSD: [0, 1e12],
      TrailingStepUSD: [0, 1e12],
      DisplayCurrency: [0, 2],
      USDIDRRate: [0.0001, 1e9],
    },
    integerKeys: [
      "GridDistance",
      "MaxLevels",
      "MagicNumber",
      "UseTrailing",
      "DisplayCurrency",
    ],
  },
  hedgingtrap: {
    defaults: {
      TradeComment: "HedgingTrap",
      MagicNumber: 888123,
      InitialPendingDistance: 250,
      StartLot: 0.01,
      LotMultiplier: 2.5,
      HedgingDistance: 2500,
      EntryIntervalMinutes: 0,
      EntryTimeoutMinutes: 0,
      TrailingAwal: 1250,
      TrailingAwalLock: 250,
      BasketSL_USD: 10000,
      TargetProfitUSD: 0,
      DisplayCurrency: 2,
      USDIDRRate: 18000,
      JamTrading: true,
      JamMulai: "01:00",
      JamSelesai: "23:00",
    },
    fields: [
      ["TradeComment", "Komentar order", "text"],
      selectField("EntryIntervalMinutes", "Entry tiap", entryIntervalOptions),
      selectField("EntryTimeoutMinutes", "Batas waktu entry", entryTimeoutOptions),
      numberField("MagicNumber", "Magic number"),
      numberField("InitialPendingDistance", "Jarak trigger awal (poin)"),
      numberField("StartLot", "Lot awal"),
      numberField("LotMultiplier", "Pengganda lot hedging"),
      numberField("HedgingDistance", "Jarak hedging (poin)"),
      numberField("TrailingAwal", "Trailing awal (USD/USC)"),
      numberField(
        "TrailingAwalLock",
        "Trailing awal lock dari puncak profit (USD/USC; 0 = TP)"
      ),
      numberField("BasketSL_USD", "Basket SL (USD/USC)"),
      numberField("TargetProfitUSD", "Target profit basket (USD/USC)"),
      selectField("DisplayCurrency", "Mata uang tampilan", currencyOptions),
      numberField("USDIDRRate", "Kurs USD / IDR"),
      toggleField("JamTrading", "Jam trading"),
      timeField("JamMulai", "Jam mulai"),
      timeField("JamSelesai", "Jam selesai"),
    ],
    ranges: {
      MagicNumber: [0, 2147483647],
      InitialPendingDistance: [0, 1000000],
      StartLot: [0.000001, 1000],
      LotMultiplier: [0.000001, 100],
      HedgingDistance: [0, 1000000],
      EntryIntervalMinutes: [0, 1440],
      EntryTimeoutMinutes: [0, 1440],
      TrailingAwal: [0, 1e12],
      TrailingAwalLock: [0, 1e12],
      BasketSL_USD: [0, 1e12],
      TargetProfitUSD: [0, 1e12],
      DisplayCurrency: [0, 2],
      USDIDRRate: [0.0001, 1e9],
    },
    integerKeys: [
      "MagicNumber",
      "InitialPendingDistance",
      "HedgingDistance",
      "EntryIntervalMinutes",
      "EntryTimeoutMinutes",
      "DisplayCurrency",
    ],
  },
};

export function validateEaConfig(
  panel: EaPanel,
  value: unknown,
  requireAll = false
): value is EaConfig {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const contract = EA_CONFIG_CONTRACTS[panel];
  const entries = Object.entries(value as Record<string, unknown>);
  const legacyTrendTimeRanges: Record<string, readonly [number, number]> = {
    UseTimer: [0, 1],
    StartHour: [0, 23],
    StartMinute: [0, 59],
    EndHour: [0, 23],
    EndMinute: [0, 59],
  };
  const acceptsLegacyTrendTime =
    panel === "trend-by-capik" &&
    !requireAll &&
    entries.some(([key]) => Object.hasOwn(legacyTrendTimeRanges, key));
  const isHHMM = (field: unknown) =>
    typeof field === "string" && /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(field);
  const isValidField = (key: string, field: unknown): boolean => {
    if (
      key === "TradeComment" &&
      panel === "hedgingtrap" &&
      key in contract.defaults
    )
      return (
        typeof field === "string" && field.length >= 1 && field.length <= 64
      );
    if (key === "JamTrading" && key in contract.defaults)
      return typeof field === "boolean";
    if (
      (key === "JamMulai" || key === "JamSelesai") &&
      key in contract.defaults
    )
      return isHHMM(field);
    if (typeof field !== "number" || !Number.isFinite(field)) return false;
    const isLegacyTrendTimeKey =
      acceptsLegacyTrendTime && Object.hasOwn(legacyTrendTimeRanges, key);
    const isLegacyHedgingTrailKey =
      panel === "hedgingtrap" &&
      (key === "TrailingHedging" || key === "TrailingHedgingLock");
    const range = isLegacyTrendTimeKey
      ? legacyTrendTimeRanges[key]
      : isLegacyHedgingTrailKey
        ? ([0, 1e12] as const)
        : contract.ranges[key];
    const isInteger = contract.integerKeys.includes(key) || isLegacyTrendTimeKey;
    const selectOptions = contract.fields.find(([fieldKey]) => fieldKey === key)?.[3];
    return Boolean(
      (key in contract.defaults ||
        isLegacyTrendTimeKey ||
        isLegacyHedgingTrailKey) &&
        range &&
        field >= range[0] &&
        field <= range[1] &&
        (!isInteger || Number.isInteger(field)) &&
        (!selectOptions || selectOptions.some(([option]) => option === field))
    );
  };
  if (
    entries.length === 0 ||
    entries.length >
      Object.keys(contract.defaults).length +
        (acceptsLegacyTrendTime ? 5 : 0) +
        (panel === "hedgingtrap" ? 2 : 0) ||
    entries.some(([key, field]) => !isValidField(key, field))
  )
    return false;
  return (
    !requireAll ||
    Object.keys(contract.defaults).every(key => Object.hasOwn(value, key))
  );
}

export function panelConfig(panel: EaPanel, saved?: EaConfig | null): EaConfig {
  const legacyTime = (hour?: EaConfigValue, minute?: EaConfigValue) =>
    typeof hour === "number" &&
    typeof minute === "number" &&
    Number.isInteger(hour) &&
    Number.isInteger(minute) &&
    hour >= 0 &&
    hour <= 23 &&
    minute >= 0 &&
    minute <= 59
      ? `${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}`
      : undefined;
  const legacyTrendValues: EaConfig =
    panel === "trend-by-capik" && saved
      ? {
          GridDistance: saved.GridDistance ?? saved.JarakGrid,
          StartLot: saved.StartLot ?? saved.LotAwal,
          LotMultiplier: saved.LotMultiplier ?? saved.PenggandaLot,
          MagicNumber: saved.MagicNumber ?? saved.MagicBeli ?? saved.MagicJual,
          BasketSL_USD: saved.BasketSL_USD ?? saved.BatasKerugian,
          TargetProfitUSD: saved.TargetProfitUSD ?? saved.TargetHarian,
          UseTrailing: saved.UseTrailing ?? saved.ModeTrailing,
          DisplayCurrency: saved.DisplayCurrency ?? saved.MataUangTampilan,
          USDIDRRate: saved.USDIDRRate ?? saved.KursUSD_IDR,
          JamTrading:
            saved.JamTrading ??
            (saved.UseTimer === undefined
              ? undefined
              : saved.UseTimer === true || saved.UseTimer === 1),
          JamMulai:
            saved.JamMulai ?? legacyTime(saved.StartHour, saved.StartMinute),
          JamSelesai:
            saved.JamSelesai ?? legacyTime(saved.EndHour, saved.EndMinute),
        }
      : {};
  const legacyHedgingTrailValues: EaConfig =
    panel === "hedgingtrap" && saved
      ? {
          TrailingAwal: saved.TrailingAwal ?? saved.TrailingHedging,
          TrailingAwalLock:
            saved.TrailingAwalLock ?? saved.TrailingHedgingLock,
        }
      : {};
  return Object.fromEntries(
    Object.entries(EA_CONFIG_CONTRACTS[panel].defaults).map(
      ([key, fallback]) => [
        key,
        saved?.[key] ??
          legacyHedgingTrailValues[key] ??
          legacyTrendValues[key] ??
          fallback,
      ]
    )
  );
}
