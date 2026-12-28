import {Controller} from "@hotwired/stimulus";

/*
 * The texting setup form. Shows what's due today for the chosen package (each package radio carries
 * its total and payment sentence in data-total and data-summary, written by the server), and
 * rewrites the sample texts as the admin types a message prefix, so they show what members will
 * actually get.
 */
export default class extends Controller {
  static targets = ["total", "summary", "message", "prefixInput"];
  static values = {prefix: String};

  declare readonly totalTarget: HTMLElement;
  declare readonly summaryTarget: HTMLElement;
  declare readonly messageTargets: HTMLElement[];
  declare readonly prefixInputTarget: HTMLInputElement;
  declare prefixValue: string;

  // The prefix the texts were rendered with, used as the fallback when the field is empty.
  private defaultPrefix = "";

  connect(): void {
    this.defaultPrefix = this.prefixValue;
  }

  updateTotal(event: Event): void {
    const {total, summary} = (event.target as HTMLInputElement).dataset;
    if (total) {
      this.totalTarget.textContent = total;
    }
    if (summary) {
      this.summaryTarget.textContent = summary;
    }
  }

  /*
   * Matches Messaging::SetupForm's normalization: Gather adds the brackets, so typed ones and a trailing
   * colon are dropped.
   */
  updatePrefix(): void {
    const typed = this.prefixInputTarget.value.replace(/[[\]]/g, "").trim().replace(/\s*:+$/, "");
    const prefix = typed || this.defaultPrefix;
    if (prefix === this.prefixValue) {
      return;
    }
    const current = `[${this.prefixValue}]`;
    this.messageTargets.forEach((el) => {
      el.textContent = (el.textContent || "").split(current).join(`[${prefix}]`);
    });
    this.prefixValue = prefix;
  }
}
