export type AutoBalanceUnit = "USD" | "USC" | "IDC";
export type AutoBalanceRejectionReason =
  | "unsupported_currency"
  | "invalid_balance"
  | "unhealthy_account";
export type AutoSafetyStatus = "unknown" | "healthy" | "warning" | "blocked";

export const AUTO_SAFETY_FAILURE_THRESHOLD = 3;

export type AutoBalanceCheck = {
  allowed: boolean;
  reason: AutoBalanceRejectionReason | null;
  unit: AutoBalanceUnit | null;
};

export type AutoSafetyState = {
  consecutiveFailures: number;
  status: AutoSafetyStatus;
};

export type UserSelectedMode = "auto" | "manual";

/** Keep the user's saved choice on unhealthy samples unless the EA explicitly reports the selected mode. */
export function resolveTelemetryUserMode(
  explicitSelectedMode: unknown,
  legacyTelemetryMode: unknown,
  persistedMode: UserSelectedMode,
  accountHealthy: boolean,
  preservePersistedMode = false
): UserSelectedMode {
  if (preservePersistedMode) return persistedMode;
  if (explicitSelectedMode === "auto" || explicitSelectedMode === "manual")
    return explicitSelectedMode;
  if (accountHealthy && (legacyTelemetryMode === "auto" || legacyTelemetryMode === "manual"))
    return legacyTelemetryMode;
  return persistedMode;
}

/** AUTO execution requires supported account metadata and finite, positive balance/equity. */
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

/** Count each telemetry sample once; lock AUTO only after consecutive failed samples. */
export function advanceAutoSafetyState(
  previousFailures: number,
  check: AutoBalanceCheck
): AutoSafetyState {
  if (check.allowed) return { consecutiveFailures: 0, status: "healthy" };

  const failures =
    Number.isSafeInteger(previousFailures) && previousFailures >= 0
      ? previousFailures + 1
      : 1;
  return {
    consecutiveFailures: failures,
    status:
      failures >= AUTO_SAFETY_FAILURE_THRESHOLD ? "blocked" : "warning",
  };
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
    return "AUTO requires valid balance and equity telemetry before execution.";
  }
  if (check.reason === "unhealthy_account") {
    return `Pengaman AUTO menunggu saldo (${Number.isFinite(balance) ? balance.toFixed(2) : "invalid"}) dan equity (${Number.isFinite(equity) ? equity.toFixed(2) : "invalid"}) lebih besar dari 0.`;
  }
  return "AUTO dibatasi oleh pengaman akun.";
}
