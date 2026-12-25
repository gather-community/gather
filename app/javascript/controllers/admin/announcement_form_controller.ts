import {Controller} from "@hotwired/stimulus";

/*
 * On the announcement form, shows the text that will be added below the body for the chosen kind of
 * announcement. The server renders one block per kind; this shows the one that matches the Type choice.
 */
export default class extends Controller<HTMLElement> {
  static targets = ["footer"];

  declare readonly footerTargets: HTMLElement[];

  showFooter(event: Event): void {
    const kind = (event.target as HTMLInputElement).value;
    this.footerTargets.forEach((footer) => footer.classList.toggle("hidden", footer.dataset.kind !== kind));
  }
}
