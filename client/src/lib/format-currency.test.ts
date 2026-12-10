import { describe, expect, it } from "vitest";
import { formatCurrency } from "./format-currency";

describe("formatCurrency", () => {
  it("does not divide IDC profit by 100 when EA reports a non-cent account", () => {
    expect(formatCurrency(140.707, "IDC", "USD", 18000, false)).toBe(
      "140,71 USD"
    );
  });

  it("still converts IDC values when EA explicitly reports a cent account", () => {
    expect(formatCurrency(140.707, "IDC", "USD", 18000, true)).toBe(
      "1,41 USD"
    );
    expect(formatCurrency(140.707, "IDC", "CENT", 18000, true)).toBe(
      "140,71 USC"
    );
  });

  it("preserves cent-currency inference for USC accounts", () => {
    expect(formatCurrency(140.707, "USC", "USD", 18000, false)).toBe(
      "1,41 USD"
    );
  });
});
