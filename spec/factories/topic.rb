FactoryBot.define do
  factory :topic do
    transient do
      stories_count { 1 }
      story_attributes { {} }
    end

    headline { association(:story, strategy: :create, **story_attributes) }

    # a story creates its own topic
    initialize_with { headline.topic }

    after(:create) do |topic, evaluator|
      create_list(:story, evaluator.stories_count - 1, :merged, merged_into: topic.headline, **evaluator.story_attributes)
      topic.reload
    end
  end
end
