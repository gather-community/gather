import {Controller} from "@hotwired/stimulus";

/*
 * On the announcement form:
 * - "All users" in To works as a select-all: checking or unchecking it does the same to every role, and
 *   unchecking a role unchecks it. (The server treats "All users" as covering every role anyway.)
 * - Shows the text the email adds below the body for the chosen kind. The server renders one block per
 *   kind; this shows the one that matches the Type choice.
 */
export default class extends Controller<HTMLElement> {
  static targets = ["footer", "role"];

  declare readonly footerTargets: HTMLElement[];
  declare readonly roleTargets: HTMLInputElement[];

  toggleRole(event: Event): void {
    const box = event.target as HTMLInputElement;
    if (box.value === "all_users") {
      this.roleTargets.forEach((role) => (role.checked = box.checked));
    } else if (!box.checked) {
      const allUsers = this.roleTargets.find((role) => role.value === "all_users");
      if (allUsers) {
        allUsers.checked = false;
      }
    }
  }

  showFooter(event: Event): void {
    const kind = (event.target as HTMLInputElement).value;
    this.footerTargets.forEach((footer) => footer.classList.toggle("hidden", footer.dataset.kind !== kind));
  }
}
