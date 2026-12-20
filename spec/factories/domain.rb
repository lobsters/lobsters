FactoryBot.define do
  factory :domain do
    sequence(:domain) { |n| Faker::Internet.domain_name }

    trait(:github_with_selector) do
      domain { "github.com" }
      selector { "\\Ahttps?://github.com/+([^/]+).*\\z" }
      replacement { "github.com/\\1" }
    end
  end
end
