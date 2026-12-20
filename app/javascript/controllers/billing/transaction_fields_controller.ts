import {Controller} from "@hotwired/stimulus";

/*
 * On the transaction form, shows quantity and unit price for a type that's priced per unit (its option has
 * a data-unit), and the amount field for any other type.
 */
export default class extends Controller<HTMLElement> {
  static targets = ["type", "priced", "amount", "unit"];

  declare readonly typeTarget: HTMLSelectElement;
  declare readonly pricedTarget: HTMLElement;
  declare readonly amountTarget: HTMLElement;
  declare readonly unitTargets: HTMLElement[];

  connect(): void {
    this.update();
  }

  update(): void {
    const unit = this.typeTarget.selectedOptions[0]?.dataset.unit ?? "";
    this.pricedTarget.hidden = unit === "";
    this.amountTarget.hidden = unit !== "";
    this.unitTargets.forEach((el) => {
      el.textContent = unit;
    });
  }
}
