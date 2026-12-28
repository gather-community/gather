import {Controller} from "@hotwired/stimulus";
import i18n from "../../utils/i18n";

/*
 * On the transaction form, shows quantity and unit price for a type that's priced per unit (its option has
 * a data-unit), and the amount field for any other type. For a priced type, it shows the amount, quantity
 * times unit price, as they're typed, and stops either having more decimal places than the server keeps.
 */
export default class extends Controller<HTMLElement> {
  static targets = ["type", "priced", "amount", "unit", "quantity", "unitPrice", "computedValue"];

  declare readonly typeTarget: HTMLSelectElement;
  declare readonly pricedTarget: HTMLElement;
  declare readonly amountTarget: HTMLElement;
  declare readonly unitTargets: HTMLElement[];
  declare readonly hasPricedTarget: boolean;
  declare readonly quantityTarget: HTMLInputElement;
  declare readonly unitPriceTarget: HTMLInputElement;
  declare readonly computedValueTarget: HTMLElement;

  connect(): void {
    this.update();
    // The form has browser validation turned off (simple_form's default), so check on submit ourselves.
    this.element.closest("form")?.addEventListener("submit", this.checkOnSubmit);
  }

  disconnect(): void {
    this.element.closest("form")?.removeEventListener("submit", this.checkOnSubmit);
  }

  update(): void {
    const unit = this.typeTarget.selectedOptions[0]?.dataset.unit ?? "";
    // Templates hold only an amount, so their form has no priced fields.
    if (this.hasPricedTarget) {
      this.pricedTarget.hidden = unit === "";
    }
    this.amountTarget.hidden = unit !== "";
    this.unitTargets.forEach((el) => {
      el.textContent = unit;
    });
    if (this.hasPricedTarget) {
      this.calculate();
    }
  }

  /* Shows quantity × unit price, rounded to cents as the server stores it. Blank until both are positive. */
  calculate(): void {
    this.checkDecimals(this.quantityTarget);
    this.checkDecimals(this.unitPriceTarget);
    const quantity = this.parse(this.quantityTarget.value);
    const unitPrice = this.parse(this.unitPriceTarget.value);
    if (quantity === null || unitPrice === null || quantity <= 0 || unitPrice <= 0) {
      this.computedValueTarget.textContent = "";
      return;
    }
    const {locale, currency} = this.pricedTarget.dataset;
    // TypeScript's lib here predates narrowSymbol, which gives "$" rather than "CA$", as format_money does.
    const options: Record<string, string> = {
      style: "currency",
      currency: (currency ?? "").toUpperCase(),
      currencyDisplay: "narrowSymbol",
    };
    const formatter = new Intl.NumberFormat(locale, options as Intl.NumberFormatOptions);
    this.computedValueTarget.textContent = formatter.format(Math.round(quantity * unitPrice * 100) / 100);
  }

  private checkOnSubmit = (event: Event): void => {
    if (!this.hasPricedTarget || this.pricedTarget.hidden) {
      return;
    }
    const invalid = [this.quantityTarget, this.unitPriceTarget].find((input) => !this.checkDecimals(input));
    if (invalid) {
      event.preventDefault();
      event.stopImmediatePropagation();
      invalid.reportValidity();
    }
  };

  // Marks the input invalid if it has more decimal places than its data-max-decimals. True if it's ok.
  private checkDecimals(input: HTMLInputElement): boolean {
    const max = Number(input.dataset.maxDecimals);
    const normalized = this.normalize(input.value);
    const places = normalized?.split(".")[1]?.length ?? 0;
    const ok = places <= max;
    input.setCustomValidity(ok ? "" : i18n.t("billing.transaction_fields.too_many_decimals", {count: max}));
    return ok;
  }

  /*
   * Reads a number typed in the page locale's style ("12,50" in French), the way Gather::LocalizedNumber
   * does on the server, so the amount shown is the one that will be saved.
   */
  private parse(value: string): number | null {
    const str = this.normalize(value);
    if (str === null) {
      return null;
    }
    const num = Number(str);
    return Number.isFinite(num) ? num : null;
  }

  // Puts a number typed in the page locale's style into "1234.50" style, or returns null if it isn't one.
  private normalize(value: string): string | null {
    let str = value.replace(/\s/g, "");
    if (!/^[-+]?[\d.,]+$/.test(str)) {
      return null;
    }
    const separator = this.pricedTarget.dataset.separator ?? ".";
    const delimiter = this.pricedTarget.dataset.delimiter ?? ",";
    const escaped = delimiter.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const grouped = new RegExp(`^[-+]?\\d{1,3}(${escaped}\\d{3})+$`);
    if (str.includes(separator)) {
      str = str.split(delimiter).join("").replace(separator, ".");
    } else if ([".", ","].indexOf(delimiter) !== -1 && grouped.test(str)) {
      str = str.split(delimiter).join("");
    } else if ((str.match(/[.,]/g) ?? []).length === 1) {
      str = str.replace(",", ".");
    }
    return Number.isFinite(Number(str)) ? str : null;
  }
}
