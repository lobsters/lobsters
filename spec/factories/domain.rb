FactoryBot.define do
  factory :domain do
    sequence(:domain_name) { |n| Faker::Internet.domain_name }

    trait(:github) do
      domain_name { "github.com" }
      selector { "\\Ahttps?://github.com/+([^/]+).*\\z" }
      replacement { "github.com/\\1" }
    end

    trait(:github_pages) do
      domain_name { "foo.github.io" }
      selector { "\\Ahttps?://foo.github.io.*\\z" }
      replacement { "github.com/foo" }
    end

    trait(:medium) do
      domain_name { "medium.com" }
      selector { "\\Ahttps?://medium.com/+([^/]+).*\\z" }
      replacement { "medium.com/\\1" }
    end
  end
end
