FactoryBot.define do
  factory :origin do
    identifier { Faker::Internet.unique.domain_name }

    trait(:banned) do
      banned_by_user { association(:user) }
      banned_at { Time.current }
      banned_reason { "some reason" }
    end
  end
end
