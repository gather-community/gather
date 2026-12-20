# frozen_string_literal: true

require "rails_helper"

describe Billing::BuiltInTransactionType do
  it "lists manually addable types, leaving out automatic-only ones" do
    expect(described_class.all.select(&:manual).map(&:code))
      .to eq(%w[meal payout othchg payment reimb othcrd])
  end

  it "has a label for every type" do
    described_class::TYPES.each do |type|
      expect(I18n.exists?("transaction_codes.#{type.code}", :en)).to be(true), "No label for #{type.code}"
    end
  end

  it "gives meal a translated unit and no other type a unit" do
    expect(described_class.all.select(&:unit?).map(&:code)).to eq(%w[meal])
    expect(described_class["meal"].unit).to eq("each")
    expect(I18n.with_locale(:fr) { described_class["meal"].unit }).to eq("unité")
  end

  it "translates its display code but not its stored code" do
    type = described_class["meal"]
    expect(I18n.with_locale(:fr) { [type.code, type.display_code] }).to eq(%w[meal repas])
  end

  # Translated codes appear in CSV exports in place of the stored code, so they must look like codes, fit
  # the column, and be distinct within a locale. Custom types can't take any of them (reserved_codes).
  describe "translated codes" do
    Gather::Locales::TRANSLATED.each do |locale|
      it "are valid codes in #{locale}" do
        codes = described_class::CODES.map { |c| I18n.t("transaction_type_codes.#{c}", locale: locale) }
        codes.each do |code|
          expect(code).to match(Billing::TransactionType::CODE_FORMAT),
            "#{locale}: '#{code}' isn't a valid code"
          expect(code.length).to be <= Billing::TransactionType::CODE_MAX_LENGTH,
            "#{locale}: '#{code}' is too long"
        end
        expect(codes.uniq.size).to eq(codes.size), "#{locale} has duplicate codes: #{codes}"
      end
    end

    # English exports must keep the codes they had before types became translatable.
    it "are the stored codes in English, so English CSV exports are unchanged" do
      I18n.with_locale(:en) do
        expect(described_class.all.map(&:display_code)).to eq(described_class::CODES)
      end
      expect(I18n.t("starter_content.transaction_types.dues.code", locale: :en)).to eq("dues")
    end

    it "don't include any community's starter dues code" do
      dues = Gather::Locales::TRANSLATED.map { |l| I18n.t("starter_content.transaction_types.dues.code", locale: l) }
      expect(described_class.reserved_codes & dues).to be_empty
    end
  end
end
