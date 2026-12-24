FactoryBot.define do
  factory :domain do
    sequence(:domain_name) { |n| Faker::Internet.domain_name }
    selector { "\\Ahttps?://#{Regexp.escape(domain_name)}/+([^/]+).*\\z" }
    replacement { "#{domain_name}/\\1" }

    trait(:github) do
      domain_name { "github.com" }
    end

    trait(:github_pages) do
      domain_name { "foo.github.io" }
      selector { "\\Ahttps?://foo.github.io.*\\z" }
      replacement { "github.com/foo" }
    end

    trait(:medium) do
      domain_name { "medium.com" }
    end
  end
end
