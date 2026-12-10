export type DisplayCurrency = "USD" | "CENT" | "IDR";

export function formatCurrency(
  value: number,
  accountCurrency: string,
  mode: DisplayCurrency = "USD",
  displayRate = 18000,
  isCentAccount = false
) {
  // BreakTrend's EA flag also accounts for cent symbols; IDC alone is not
  // sufficient evidence because the EA treats it as cent only when flagged.
  const centsAccount = isCentAccount || /USC|CENT/i.test(accountCurrency);
  const usdValue = centsAccount ? value / 100 : value;
  if (mode === "CENT")
    return `${new Intl.NumberFormat("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(usdValue * 100)} USC`;
  if (mode === "IDR")
    return `${new Intl.NumberFormat("id-ID", { maximumFractionDigits: 0 }).format(usdValue * displayRate)} IDR`;
  return `${new Intl.NumberFormat("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(usdValue)} USD`;
}
