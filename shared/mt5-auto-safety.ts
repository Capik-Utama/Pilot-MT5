export type AutoBalanceUnit = "USD" | "USC" | "IDC";
export type AutoBalanceRejectionReason =
  | "unsupported_currency"
  | "invalid_balance"
  | "unhealthy_account";

export type AutoBalanceCheck = {
  allowed: boolean;
  reason: AutoBalanceRejectionReason | null;
  unit: AutoBalanceUnit | null;
};

/** AUTO is allowed only for a supported account with finite, positive balance and equity. */
export function checkAutoAccountHealth(
  balance: number,
  equity: number,
  currency: string,
  isCentAccount: boolean
): AutoBalanceCheck {
  const normalizedCurrency = currency.trim().toUpperCase();
  const isIdrCent =
    normalizedCurrency === "IDC" ||
    (normalizedCurrency === "IDR" && isCentAccount);
  const isCent =
    isIdrCent ||
    normalizedCurrency.includes("USC") ||
    normalizedCurrency.includes("CENT");
  const unit: AutoBalanceUnit | null = isIdrCent
    ? "IDC"
    : isCent
      ? "USC"
      : normalizedCurrency === "USD"
        ? "USD"
        : null;

  if (normalizedCurrency === "USD" && isCentAccount) {
    return { allowed: false, reason: "unsupported_currency", unit: null };
  }
  if (!unit || (normalizedCurrency !== "USD" && !isCent)) {
    return { allowed: false, reason: "unsupported_currency", unit: null };
  }
  if (!Number.isFinite(balance) || !Number.isFinite(equity)) {
    return { allowed: false, reason: "invalid_balance", unit };
  }
  if (balance <= 0 || equity <= 0) {
    return { allowed: false, reason: "unhealthy_account", unit };
  }
  return { allowed: true, reason: null, unit };
}

export function autoBalanceRejectionMessage(
  check: AutoBalanceCheck,
  balance: number,
  equity: number,
  currency: string,
  isCentAccount: boolean
): string {
  if (check.reason === "unsupported_currency") {
    return `AUTO requires an account denominated in USD or a supported cent currency (USC/IDC); currency "${currency}"${isCentAccount ? " conflicts with cent-account detection" : " is unsupported"}.`;
  }
  if (check.reason === "invalid_balance") {
    return "AUTO requires valid balance and equity telemetry before activation.";
  }
  if (check.reason === "unhealthy_account") {
    return `AUTO dikunci ke MANUAL: saldo (${Number.isFinite(balance) ? balance.toFixed(2) : "invalid"}) dan equity (${Number.isFinite(equity) ? equity.toFixed(2) : "invalid"}) harus lebih besar dari 0.`;
  }
  return "AUTO ditolak oleh pengaman akun.";
}
