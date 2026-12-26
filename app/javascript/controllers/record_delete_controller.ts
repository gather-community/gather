import {Controller} from "@hotwired/stimulus";
import i18n from "../utils/i18n";
import {promptModal} from "../utils/modal";
import {submitHiddenForm} from "../utils/hidden_form";

const HTML_ESCAPES: Record<string, string> = {
  "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;",
};
const escapeHtml = (value: string): string => value.replace(/[&<>"']/g, (ch) => HTML_ESCAPES[ch]);

/*
 * Generic "type a token to confirm, then POST a DELETE form" flow, shared by user, household,
 * community, and billing account permanent-deletion buttons. The typed value is submitted as
 * `confirmation` and re-validated server-side (the modal is UX only). Replaces the old
 * community_delete_controller.
 */
const PROMPTS: Record<string, {title: string; message: (token: string) => string}> = {
  user: {
    title: "Delete Account",
    message: (token) => "This permanently deletes this account and cannot be undone. " +
      `To confirm, type the person's full name or email: <strong>${escapeHtml(token)}</strong>`,
  },
  household: {
    title: "Delete Household",
    message: (token) => "This permanently deletes this household and everyone in it, and cannot be undone. " +
      `To confirm, type the household name: <strong>${escapeHtml(token)}</strong>`,
  },
  community: {
    title: "Delete Community",
    message: (token) => "To permanently delete this community, type its slug: " +
      `<strong>${escapeHtml(token)}</strong>`,
  },
  billingAccounts: {
    title: i18n.t("billing.settings.destroy_accounts.prompt_title"),
    message: (token) => i18n.t(
      "billing.settings.destroy_accounts.prompt_message",
      {token: escapeHtml(token)}
    ),
  },
};

export default class extends Controller {
  static values = {url: String, confirmToken: String, kind: String};

  declare readonly urlValue: string;
  declare readonly confirmTokenValue: string;
  declare readonly kindValue: string;

  async confirm(event: Event) {
    event.preventDefault();
    event.stopImmediatePropagation();

    const config = PROMPTS[this.kindValue] || PROMPTS.user;
    const typed = await promptModal(config.message(this.confirmTokenValue), {
      title: config.title,
      confirmVariant: "danger",
    });
    if (typed === null) {
      return;
    }

    submitHiddenForm(this.urlValue, "delete", {confirmation: typed});
  }
}
