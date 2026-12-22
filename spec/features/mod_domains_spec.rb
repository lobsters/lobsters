require "rails_helper"

RSpec.feature "Domains" do
  let(:admin) { create(:user, :admin) }

  before(:each) { stub_login_as admin }

  context "create" do
    it "creates domains with selectors" do
      visit "/mod/domains/nogweii.net/edit"
      fill_in "selector", with: "\\Ahttps?://nogweii.net/+([^/]+).*\\z"
      fill_in "replacement", with: "nogweii.net/\\1"
      click_on "Save"
      expect(page).to have_text("Domain created")
      expect(Domain.last.domain_name).to eq("nogweii.net")
    end

    it "updates domains with selectors" do
      domain = create(:domain)
      visit "/mod/domains/#{domain.domain_name}/edit"
      fill_in "selector", with: "\\Ahttps?://nogweii.net/+([^/]+).*\\z"
      fill_in "replacement", with: "nogweii.net/\\1"
      click_on "Save"
      expect(page).to have_text("Domain edited")
    end
  end

  context "edit" do
    it "shows the ban of the domain and links to the origin to change it" do
      domain = create(:domain, domain_name: "example.com")
      create(:origin, :banned, identifier: "example.com", banned_reason: "link shortener")

      visit "/mod/domains/#{domain.domain_name}/edit"

      expect(page).to have_text("link shortener")
      expect(page).to have_link("ban the origin example.com", href: "/mod/origins/example.com/edit")
    end
  end
end
