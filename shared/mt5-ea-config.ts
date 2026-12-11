export type EaPanel = "grid-by-capik" | "trend-by-capik" | "hedgingtrap";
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
  "grid-by-capik": {
    defaults: {
      ModePerdagangan: 0,
      MataUangTampilan: 2,
      KursUSD_IDR: 18000,
      MagicBeli: 2864384,
      MagicJual: 2864385,
      LotAwal: 0.01,
      PenggandaLot: 1.5,
      LotMaksimal: 15,
      LangkahLayer: 5,
      JarakGrid: 1500,
      JarakTrailingPending: 500,
      JenisBatasRugi: 0,
      BatasKerugian: 10000,
      JedaSetelahSLMenit: 15,
      TargetHarian: 100000,
      SetelahTargetTercapai: 0,
      ModeTrailing: 0,
      MulaiTrailingPoin: 1500,
      KunciProfitPoin: 1000,
      LangkahTrailingPoin: 500,
      JamTrading: true,
      JamMulai: "01:00",
      JamSelesai: "23:00",
    },
    fields: [
      selectField("ModePerdagangan", "Mode perdagangan", [
        [0, "Beli + Jual"],
        [1, "Beli saja"],
        [2, "Jual saja"],
      ]),
      selectField("MataUangTampilan", "Mata uang tampilan", currencyOptions),
      numberField("KursUSD_IDR", "Kurs USD / IDR"),
      numberField("MagicBeli", "Magic BUY"),
      numberField("MagicJual", "Magic SELL"),
      numberField("LotAwal", "Lot awal"),
      numberField("PenggandaLot", "Pengganda lot"),
      numberField("LotMaksimal", "Lot maksimal"),
      numberField("LangkahLayer", "Langkah layer"),
      numberField("JarakGrid", "Jarak grid (poin)"),
      numberField("JarakTrailingPending", "Jarak trailing pending"),
      selectField("JenisBatasRugi", "Jenis batas rugi", [
        [0, "Nilai uang"],
        [1, "Persen"],
      ]),
      numberField("BatasKerugian", "Batas kerugian"),
      numberField("JedaSetelahSLMenit", "Jeda setelah SL (menit)"),
      numberField("TargetHarian", "Target harian"),
      selectField("SetelahTargetTercapai", "Setelah target tercapai", [
        [0, "Stop hari ini"],
        [1, "Lanjut"],
      ]),
      selectField("ModeTrailing", "Mode trailing", [
        [0, "Per arah"],
        [1, "Semua arah"],
      ]),
      numberField("MulaiTrailingPoin", "Mulai trailing (poin)"),
      numberField("KunciProfitPoin", "Kunci profit (poin)"),
      numberField("LangkahTrailingPoin", "Langkah trailing (poin)"),
      toggleField("JamTrading", "Jam trading"),
      timeField("JamMulai", "Jam mulai"),
      timeField("JamSelesai", "Jam selesai"),
    ],
    ranges: {
      ModePerdagangan: [0, 2],
      MataUangTampilan: [0, 2],
      KursUSD_IDR: [0.0001, 1e9],
      MagicBeli: [0, 2147483647],
      MagicJual: [0, 2147483647],
      LotAwal: [0.000001, 1000],
      PenggandaLot: [0.000001, 100],
      LotMaksimal: [0.000001, 1000],
      LangkahLayer: [1, 100000],
      JarakGrid: [0, 1000000],
      JarakTrailingPending: [0, 1000000],
      JenisBatasRugi: [0, 1],
      BatasKerugian: [0, 1e12],
      JedaSetelahSLMenit: [0, 1000000],
      TargetHarian: [0, 1e12],
      SetelahTargetTercapai: [0, 1],
      ModeTrailing: [0, 1],
      MulaiTrailingPoin: [0, 1000000],
      KunciProfitPoin: [0, 1000000],
      LangkahTrailingPoin: [0, 1000000],
    },
    integerKeys: [
      "ModePerdagangan",
      "MataUangTampilan",
      "MagicBeli",
      "MagicJual",
      "LangkahLayer",
      "JarakGrid",
      "JarakTrailingPending",
      "JenisBatasRugi",
      "JedaSetelahSLMenit",
      "SetelahTargetTercapai",
      "ModeTrailing",
      "MulaiTrailingPoin",
      "KunciProfitPoin",
      "LangkahTrailingPoin",
    ],
  },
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
      TrailingAwal: 1000,
      TrailingAwalLock: 5000,
      TrailingHedging: 1000,
      TrailingHedgingLock: 500,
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
      numberField("MagicNumber", "Magic number"),
      numberField("InitialPendingDistance", "Jarak trigger awal (poin)"),
      numberField("StartLot", "Lot awal"),
      numberField("LotMultiplier", "Pengganda lot hedging"),
      numberField("HedgingDistance", "Jarak hedging (poin)"),
      numberField("TrailingAwal", "Trailing awal (poin)"),
      numberField("TrailingAwalLock", "Trailing awal lock (poin)"),
      numberField("TrailingHedging", "Trailing hedging (poin)"),
      numberField("TrailingHedgingLock", "Trailing hedging lock (poin)"),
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
      TrailingAwal: [0, 1000000],
      TrailingAwalLock: [0, 1000000],
      TrailingHedging: [0, 1000000],
      TrailingHedgingLock: [0, 1000000],
      BasketSL_USD: [0, 1e12],
      TargetProfitUSD: [0, 1e12],
      DisplayCurrency: [0, 2],
      USDIDRRate: [0.0001, 1e9],
    },
    integerKeys: [
      "MagicNumber",
      "InitialPendingDistance",
      "HedgingDistance",
      "TrailingAwal",
      "TrailingAwalLock",
      "TrailingHedging",
      "TrailingHedgingLock",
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
    const isLegacyKey =
      acceptsLegacyTrendTime && Object.hasOwn(legacyTrendTimeRanges, key);
    const range = isLegacyKey
      ? legacyTrendTimeRanges[key]
      : contract.ranges[key];
    const isInteger = contract.integerKeys.includes(key) || isLegacyKey;
    return Boolean(
      (key in contract.defaults || isLegacyKey) &&
        range &&
        field >= range[0] &&
        field <= range[1] &&
        (!isInteger || Number.isInteger(field))
    );
  };
  if (
    entries.length === 0 ||
    entries.length >
      Object.keys(contract.defaults).length +
        (acceptsLegacyTrendTime ? 5 : 0) ||
    entries.some(([key, field]) => !isValidField(key, field))
  )
    return false;
  return (
    !requireAll ||
    Object.keys(contract.defaults).every(key => Object.hasOwn(value, key))
  );
}

export function isLegacyTrendConfig(value: unknown): value is EaConfig {
  if (!validateEaConfig("grid-by-capik", value, false)) return false;
  const config = value as EaConfig;
  return (
    config.MagicBeli === config.MagicJual && config.JarakTrailingPending === 0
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
  return Object.fromEntries(
    Object.entries(EA_CONFIG_CONTRACTS[panel].defaults).map(
      ([key, fallback]) => [
        key,
        saved?.[key] ?? legacyTrendValues[key] ?? fallback,
      ]
    )
  );
}
