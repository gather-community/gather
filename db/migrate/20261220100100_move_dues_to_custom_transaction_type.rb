# frozen_string_literal: true

# Membership Dues stops being a built-in transaction type. Each community that has dues transactions or
# templates gets its own "dues" custom type, named in the community's language, and they move onto it.
# Communities that never used dues get no type.
#
# The code and label come from starter_content.transaction_types.dues, the same strings a new community's
# type is created from (Utils::Generators::StatementGenerator).
class MoveDuesToCustomTransactionType < ActiveRecord::Migration[8.1]
  def up
    communities(using_dues: true).each do |id, cluster_id, locale|
      code = I18n.t("starter_content.transaction_types.dues.code", locale: locale)
      label = I18n.t("starter_content.transaction_types.dues.label", locale: locale)
      type_id = insert(<<~SQL.squish)
        INSERT INTO billing_transaction_types
          (cluster_id, community_id, code, label, effect, manual, created_at, updated_at)
        VALUES (#{cluster_id}, #{id}, #{quote(code)}, #{quote(label)}, 'increase', true, NOW(), NOW())
      SQL
      execute(<<~SQL.squish)
        UPDATE transactions SET type_id = #{type_id}, built_in_type_id = NULL
        FROM accounts WHERE accounts.id = transactions.account_id
          AND accounts.community_id = #{id} AND transactions.built_in_type_id = 'dues'
      SQL
      execute(<<~SQL.squish)
        UPDATE billing_templates SET type_id = #{type_id}, built_in_type_id = NULL
        WHERE community_id = #{id} AND built_in_type_id = 'dues'
      SQL
    end
  end

  def down
    communities.each do |id, _cluster_id, locale|
      code = I18n.t("starter_content.transaction_types.dues.code", locale: locale)
      type_ids = "SELECT id FROM billing_transaction_types " \
        "WHERE community_id = #{id} AND code = #{quote(code)}"
      %w[transactions billing_templates].each do |table|
        execute("UPDATE #{table} SET built_in_type_id = 'dues', type_id = NULL " \
          "WHERE type_id IN (#{type_ids})")
      end
      execute("DELETE FROM billing_transaction_types WHERE id IN (#{type_ids})")
    end
  end

  private

  # [id, cluster_id, locale] for every community, or with using_dues only those with a dues transaction or
  # template. The locale is the community's `locale` setting when it's one Gather has, else the default
  # (as in Gather::Locales.community_default).
  def communities(using_dues: false)
    sql = "SELECT id, cluster_id, settings->>'locale' FROM communities"
    if using_dues
      sql += " " + <<~SQL.squish
        WHERE EXISTS (SELECT 1 FROM transactions JOIN accounts ON accounts.id = transactions.account_id
            WHERE accounts.community_id = communities.id AND transactions.built_in_type_id = 'dues')
          OR EXISTS (SELECT 1 FROM billing_templates
            WHERE billing_templates.community_id = communities.id AND billing_templates.built_in_type_id = 'dues')
      SQL
    end
    select_rows(sql).map do |id, cluster_id, locale|
      locale = locale.presence&.to_sym
      locale = I18n.default_locale unless I18n.available_locales.include?(locale)
      [id, cluster_id, locale]
    end
  end

  def quote(value)
    connection.quote(value)
  end
end
